// 
// HyBid SDK License
//
// https://github.com/pubnative/pubnative-hybid-ios-sdk/blob/main/LICENSE
//

#import "HyBidVASTParser.h"
#import "PNLiteVASTXMLUtil.h"
#import "HyBidVASTModel.h"
#import "HyBidVASTSchema.h"
#import "HyBidXMLEx.h"
#import "HyBidVASTParserError.h"
#import "HyBidStringUtils.h"

#if __has_include(<HyBid/HyBid-Swift.h>)
    #import <HyBid/HyBid-Swift.h>
#else
    #import "HyBid-Swift.h"
#endif

NSInteger const HyBidVASTModel_MaxRecursiveDepth = 5;
// Below the VAST player's 20s load timeout, so a Wrapper whose target doesn't answer gets its 301 before the player
// gives up. It bounds the whole request, not only idle time, so a target that drips bytes can't hold the parse open.
NSTimeInterval const HyBidVASTParser_FetchTimeout = 10;
// All the requests of one parse together, the VAST player's load timeout. Full-screen ads are parsed before the player
// exists, so nothing else stops a chain of slow Wrappers there. A player parsing itself sets less, see loadTimeout.
NSTimeInterval const HyBidVASTParser_LoadTimeout = 20;
BOOL const HyBidVASTModel_ValidateWithSchema = NO;

// An XPath step that matches the element name in any case, the way the VAST models (HyBidXML) match it.
static NSString *HyBidVASTAnyCaseXPathStep(NSString *name) {
    return [NSString stringWithFormat:@"*[translate(name(), '%@', '%@') = '%@']", name.uppercaseString, name.lowercaseString, name.lowercaseString];
}

@interface HyBidVASTModel ()

- (void)addVASTDocument:(NSData *)vastDocument;
- (void)addVASTString:(NSData *)vastString;
- (void)addFailedWrapperErrorURLs:(HyBidVASTErrorTagURLs)errorURLs errorCode:(NSInteger)errorCode;
- (BOOL)hasFailedWrapper;

@end

@interface HyBidVASTPodWithoutAdError ()

// The code of the Pod's last failed Ad, for the Wrapper above the Pod.
@property (nonatomic, assign) NSInteger podErrorCode;
// The Error URLs of the Ad the failed load reports on in that Pod. A Wrapper above that falls back to its next Ad
// passes this Ad over too, so it gets reportedAdErrorCode then, and at the end of a failed load otherwise.
@property (nonatomic, strong) NSArray<NSString *> *reportedAdErrorURLs;
// The code of that Ad, see -[HyBidVASTAd errorCodeWhenUnplayable].
@property (nonatomic, assign) NSInteger reportedAdErrorCode;
// The Error URLs of the stand-alone Wrappers above the Pod, which fail with it and get podErrorCode. A Pod Wrapper
// above them collects them itself with the rest of its chain.
@property (nonatomic, strong) NSMutableArray<NSString *> *standAloneWrapperErrorURLs;

@end

@implementation HyBidVASTPodWithoutAdError
@end

@interface HyBidVASTAd ()

- (BOOL)hasSupportedMediaFile;

@end

@interface HyBidVASTParser ()

@property (nonatomic, strong) HyBidVASTModel *vastModel;
// systemUptime by which every request of the current parse has to be done.
@property (nonatomic, assign) NSTimeInterval loadDeadline;

- (HyBidVASTParserError *)parseRecursivelyWithData:(NSData *)vastData depth:(int)depth;


@end

@implementation HyBidVASTParser

static NSURLSessionConfiguration *HyBidVASTParserSessionConfiguration;
static NSURLSession *HyBidVASTParserSession;

+ (NSURLSessionConfiguration *)sessionConfiguration {
    @synchronized ([HyBidVASTParser class]) {
        if (!HyBidVASTParserSessionConfiguration) {
            HyBidVASTParserSessionConfiguration = [NSURLSessionConfiguration defaultSessionConfiguration];
        }
        return [HyBidVASTParserSessionConfiguration copy];
    }
}

+ (void)setSessionConfiguration:(NSURLSessionConfiguration *)configuration {
    @synchronized ([HyBidVASTParser class]) {
        HyBidVASTParserSessionConfiguration = [configuration copy];
        [HyBidVASTParserSession finishTasksAndInvalidate];
        HyBidVASTParserSession = nil;
    }
}

// One session for every parse, built on the first fetch, with a connection pool of its own, apart from the app's.
// The task is made under the lock: a session the setter invalidated in between would throw on dataTaskWithRequest:.
+ (NSURLSessionDataTask *)dataTaskWithRequest:(NSURLRequest *)request
                            completionHandler:(void (^)(NSData *, NSURLResponse *, NSError *))completionHandler {
    @synchronized ([HyBidVASTParser class]) {
        if (!HyBidVASTParserSession) {
            HyBidVASTParserSession = [NSURLSession sessionWithConfiguration:self.sessionConfiguration];
        }
        return [HyBidVASTParserSession dataTaskWithRequest:request completionHandler:completionHandler];
    }
}

- (id)init {
    self = [super init];
    if (self) {
        self.vastModel = [[HyBidVASTModel alloc] init];
    }
    if (self) {
        self.vastArray = [NSMutableArray array];
        self.loadTimeout = HyBidVASTParser_LoadTimeout;
        self.fetchTimeout = HyBidVASTParser_FetchTimeout;
    }
    return self;
}

- (void)dealloc {
    self.vastModel = nil;
}

#pragma mark - "public" methods

- (void)parseWithUrl:(NSURL *)url completion:(HyBidVastParserCompletionBlock)block {
    [self startLoadDeadline];
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
        [self resetForNewParse];
        // A response that can't be loaded has no Wrappers to report to, the load fails with the timeout or request error.
        HyBidVASTParserErrorType fetchFailure = HyBidVASTParserError_None;
        NSData *vastData = [self dataAtURL:url failure:&fetchFailure];
        HyBidVASTParserError *vastError = vastData
            ? [self errorOfParsedLoad:[self parseRecursivelyWithData:vastData depth:0]]
            : [self chainFailureWithType:fetchFailure includingCurrentDocument:NO];
        dispatch_async(dispatch_get_main_queue(), ^{
            block(self.vastModel, vastError);
        });
    });
}

- (void)parseWithData:(NSData *)vastData completion:(HyBidVastParserCompletionBlock)block {
    [self startLoadDeadline];
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
        [self resetForNewParse];
        HyBidVASTParserError *vastError = [self errorOfParsedLoad:[self parseRecursivelyWithData:vastData depth:0]];
        dispatch_async(dispatch_get_main_queue(), ^{
            block(self.vastModel, vastError);
        });
    });
}

// A Pod emptied by a failed Wrapper that no Ad above it could play. Nothing is left to play, so the load fails
// with every Wrapper's pixel, each with its own code, instead of loading an Ad that fails on show.
- (HyBidVASTParserError *)errorOfParsedLoad:(HyBidVASTParserError *)vastError {
    if ([vastError isKindOfClass:[HyBidVASTPodWithoutAdError class]]) {
        return [self failureWithoutPlayableAdWithPodError:(HyBidVASTPodWithoutAdError *)vastError];
    }
    return vastError;
}

// Ends the load when nothing playable is left in the chain after an earlier Wrapper failed. The model is dropped, so the
// error has to carry the Error URLs of every failed Wrapper, each with its own code.
- (HyBidVASTParserError *)failureWithoutPlayableAdWithPodError:(HyBidVASTPodWithoutAdError *)podError {
    NSMutableArray<NSString *> *errorURLs = [NSMutableArray array];
    NSDictionary<NSNumber *, HyBidVASTErrorTagURLs> *failedWrapperErrorURLs = [self.vastModel failedWrapperErrorURLsByErrorCode];
    for (NSNumber *code in [failedWrapperErrorURLs.allKeys sortedArrayUsingSelector:@selector(compare:)]) {
        for (NSString *url in failedWrapperErrorURLs[code]) {
            [errorURLs addObject:[HyBidStringUtils errorURLByReplacingErrorCodeMacro:url withCode:code.integerValue]];
        }
    }
    for (NSString *url in podError.standAloneWrapperErrorURLs ?: @[]) {
        [errorURLs addObject:[HyBidStringUtils errorURLByReplacingErrorCodeMacro:url withCode:podError.podErrorCode]];
    }
    for (NSString *url in podError.reportedAdErrorURLs ?: @[]) {
        [errorURLs addObject:[HyBidStringUtils errorURLByReplacingErrorCodeMacro:url withCode:podError.reportedAdErrorCode]];
    }
    self.vastModel = nil;
    return [HyBidVASTPodWithoutAdError initWithParserErrorType:HyBidVASTParserError_NoAdResponse
                                                  errorTagURLs:[[NSOrderedSet orderedSetWithArray:errorURLs] array]];
}

#pragma mark - "private" method

// A parser can be reused (the player keeps one). Documents and the model of an earlier response must not leak into
// this one, the Wrapper error pixels are read from them. A failed parse also left the model nil.
- (void)resetForNewParse {
    @synchronized (self.vastArray) {
        [self.vastArray removeAllObjects];
    }
    self.vastModel = [[HyBidVASTModel alloc] init];
}

// Set on the caller's queue, where a player has just started its load timer, not later on the background queue.
- (void)startLoadDeadline {
    self.loadDeadline = [NSProcessInfo processInfo].systemUptime + self.loadTimeout;
}

- (HyBidVASTParserError *)parseRecursivelyWithData:(NSData *)vastData depth:(int)depth {
    NSString *vastDataString = nil;
    // What this document starts from, for when its played Ad has to be passed over after the Wrapper fetch.
    HyBidVASTModel *vastModel = self.vastModel;
    NSUInteger modelVASTArrayCount = vastModel.vastArray.count;
    NSUInteger vastArrayCount = 0;
    @synchronized (self.vastArray) {
        vastArrayCount = self.vastArray.count;
    }
    
    @try {
        if (vastData) {
            vastDataString = [[NSString alloc] initWithData:vastData encoding:NSUTF8StringEncoding];
        }
    } @catch (NSException *exception) {
        [HyBidLogger errorLogFromClass:NSStringFromClass([self class])
                            fromMethod:NSStringFromSelector(_cmd)
                           withMessage:[NSString stringWithFormat:@"Parsing VAST data failed with error: %@", exception.reason]];
    }
    
    if (!vastDataString) {
        return [HyBidVASTParserError initWithParserErrorType:HyBidVASTParserError_XMLParse];
    }
    
    vastData = [HyBidVASTParser removingVastFirstLineParamsFrom:vastDataString];
    @synchronized (self.vastArray) {
        [self.vastArray addObject:vastData];
    }
    
    if (depth > HyBidVASTModel_MaxRecursiveDepth) {
        // The over-limit document is not syntax-checked yet. The helper only reads it through HyBidXML, which finds
        // no Wrapper in broken XML, so a malformed over-limit document adds no URL and the Wrappers before it still get 302.
        return [self chainFailureWithType:HyBidVASTParserError_TooManyWrappers includingCurrentDocument:YES];
    }
    
    BOOL isValid = validateXMLDocSyntax(vastData);
    if (!isValid) {
        return [self chainFailureWithType:HyBidVASTParserError_XMLParse includingCurrentDocument:NO];
    }
    
    if (HyBidVASTModel_ValidateWithSchema) {
        NSData *HyBidVASTSchemaData = [NSData dataWithBytesNoCopy:hybid_vast_2_0_1_xsd
                                                           length:hybid_vast_2_0_1_xsd_len
                                                     freeWhenDone:NO];
        isValid = validateXMLDocAgainstSchema(vastData, HyBidVASTSchemaData);
        if (!isValid) {
            return [self chainFailureWithType:HyBidVASTParserError_SchemaValidation includingCurrentDocument:NO];
        }
    }
    
    [self.vastModel addVASTDocument:vastData];
    [self.vastModel addVASTString:vastData];
    
    if ([self.vastModel errors].count > 0) {
        if (self.vastModel.ads.count > 0) {
            // VAST 4.2 3.2.1: a response has either <Error> or <Ad>, not both, so it fails schema validation (101).
            self.vastModel = nil;
            return [HyBidVASTParserError initWithParserErrorType:HyBidVASTParserError_BothAdAndErrorPresentInRootResponse
                                                    errorTagURLs:[self wrapperErrorURLsIncludingCurrentDocument:YES]];
        } else {
            NSArray<NSString *> *errorTagURLs = [self.vastModel.errors arrayByAddingObjectsFromArray:[self wrapperErrorURLsIncludingCurrentDocument:NO]];
            HyBidVASTParserError *error = [HyBidVASTParserError initWithParserErrorType:HyBidVASTParserError_NoAdResponse
                                                                           errorTagURLs:errorTagURLs];
            self.vastModel = nil;
            return error;
        }
    }
    
    NSData *documentData = vastData;
    
    // Only the played Ad is followed. A stand-alone Wrapper next to a playable stand-alone InLine Ad is not, the InLine Ad is played instead.
    NSArray<HyBidVASTAd *> *ads = [self.vastModel ads];
    if (depth > 0 && ads.count == 0) {
        // VAST 4.x No Ad Response: a Wrapper target with neither Ad nor Error is a no-fill like one with only an Error,
        // so the load fails here with 303 to the Wrappers instead of loading and failing in the player.
        return [self chainFailureWithType:HyBidVASTParserError_NoAdResponse includingCurrentDocument:NO];
    }
    NSUInteger playedAdIndex = [HyBidVASTAd indexOfPlayedAdInAds:ads];
    if (playedAdIndex != NSNotFound && [ads[playedAdIndex] wrapper]) {
        // The models count <ad> as an Ad too, so a case-sensitive Ad[n] could point to another Ad.
        NSString *query = [NSString stringWithFormat:@"/*/%@[%lu]/%@/%@",
                           HyBidVASTAnyCaseXPathStep(@"Ad"), (unsigned long)(playedAdIndex + 1),
                           HyBidVASTAnyCaseXPathStep(@"Wrapper"), HyBidVASTAnyCaseXPathStep(@"VASTAdTagURI")];
        NSArray *results = performXMLXPathQuery(vastData, query);
        HyBidVASTParserError *wrappedError = [results count] > 0
            ? [self parseTargetOfWrapperNode:results[0] depth:depth]
            : [HyBidVASTParserError initWithParserErrorType:HyBidVASTParserError_None];
        NSInteger errorCode = [self errorCodeOfWrapperChainWithError:wrappedError];
        if (errorCode != 0 && [self hasPodAds:ads]) {
            return [self parseDocument:documentData
                 withoutWrapperAdAtIndex:playedAdIndex
                          wrappedError:wrappedError
                             errorCode:errorCode
                             vastModel:vastModel
                   modelVASTArrayCount:modelVASTArrayCount
                        vastArrayCount:vastArrayCount
                                 depth:depth];
        }
        if ([wrappedError isKindOfClass:[HyBidVASTPodWithoutAdError class]]) {
            // A stand-alone Wrapper above the emptied Pod fails with it, so it gets the Pod's code with the others.
            [((HyBidVASTPodWithoutAdError *)wrappedError).standAloneWrapperErrorURLs addObjectsFromArray:[self errorURLsOfAd:ads[playedAdIndex]]];
        }
        return wrappedError;
    }
    
    return [HyBidVASTParserError initWithParserErrorType:HyBidVASTParserError_None];
}

// Ends the parse: no model, so the load fails, and the error carries the Error URLs of the Wrappers that led here.
- (HyBidVASTParserError *)chainFailureWithType:(HyBidVASTParserErrorType)type includingCurrentDocument:(BOOL)includeCurrentDocument {
    self.vastModel = nil;
    return [HyBidVASTParserError initWithParserErrorType:type
                                            errorTagURLs:[self wrapperErrorURLsIncludingCurrentDocument:includeCurrentDocument]];
}

// A Wrapper target that can't be loaded is a Wrapper error, not an XML error: 301 for a timeout, 300 for anything else
// (no connection, HTTP error status). Runs on the parser's background queue, so waiting here blocks nothing else.
// Each request gets at most fetchTimeout and never more than what is left of the whole load.
- (NSData *)dataAtURL:(NSURL *)url failure:(HyBidVASTParserErrorType *)failure {
    NSTimeInterval timeout = MIN(self.fetchTimeout, self.loadDeadline - [NSProcessInfo processInfo].systemUptime);
    if (timeout <= 0) {
        *failure = HyBidVASTParserError_WrapperTimeout;
        return nil;
    }
    __block NSData *data = nil;
    __block HyBidVASTParserErrorType result = HyBidVASTParserError_None;
    dispatch_semaphore_t finished = dispatch_semaphore_create(0);
    NSURLRequest *request = [NSURLRequest requestWithURL:url
                                             cachePolicy:NSURLRequestUseProtocolCachePolicy
                                         timeoutInterval:timeout];
    NSURLSessionDataTask *task = [HyBidVASTParser dataTaskWithRequest:request completionHandler:^(NSData *body, NSURLResponse *response, NSError *error) {
        NSInteger statusCode = [response isKindOfClass:[NSHTTPURLResponse class]] ? ((NSHTTPURLResponse *)response).statusCode : 200;
        if ([error.domain isEqualToString:NSURLErrorDomain] && error.code == NSURLErrorTimedOut) {
            result = HyBidVASTParserError_WrapperTimeout;
        } else if (error || statusCode < 200 || statusCode >= 300) {
            result = HyBidVASTParserError_WrapperRequestFailed;
        } else {
            // NSURLSession hands back empty data for a 204 or an empty 200, the caller sends 303 for it. ?: only guards nil.
            data = body ?: [NSData data];
        }
        dispatch_semaphore_signal(finished);
    }];
    [task resume];
    // The request timeout only covers idle time, this bounds the whole request.
    if (dispatch_semaphore_wait(finished, dispatch_time(DISPATCH_TIME_NOW, (int64_t)(timeout * NSEC_PER_SEC))) != 0) {
        [task cancel];
        dispatch_semaphore_wait(finished, DISPATCH_TIME_FOREVER);
        data = nil;
        result = HyBidVASTParserError_WrapperTimeout;
    }
    *failure = result;
    return data;
}

// VAST 4.2 2.3.6.2: a failure after a chain of Wrappers is reported to every Wrapper in the chain as well.
// The Error URLs of the followed Wrapper in each parsed document. The document being parsed is the last one, a Wrapper
// that goes over the Wrapper limit is still in the chain, a document that failed for its own content is not a Wrapper.
- (NSArray<NSString *> *)wrapperErrorURLsIncludingCurrentDocument:(BOOL)includeCurrentDocument {
    NSArray<NSData *> *documents;
    // A fetched Wrapper target is added twice, once after the fetch and once by the recursion. Both copies went through
    // removingVastFirstLineParamsFrom:, which gives the same bytes when run again, so the ordered set keeps one of them
    // and the last entry really is the current document.
    @synchronized (self.vastArray) {
        documents = [[NSOrderedSet orderedSetWithArray:self.vastArray] array];
    }
    if (!includeCurrentDocument && documents.count > 0) {
        documents = [documents subarrayWithRange:NSMakeRange(0, documents.count - 1)];
    }
    NSMutableArray<NSString *> *urls = [[NSMutableArray alloc] init];
    for (NSData *document in documents) {
        for (HyBidVASTError *error in [[HyBidVASTAd playedAdFromVASTDocument:document] wrapper].errors) {
            if (error.content) {
                [urls addObject:error.content];
            }
        }
    }
    return urls;
}

// Fetches and parses the response a played Wrapper points to.
- (HyBidVASTParserError *)parseTargetOfWrapperNode:(NSDictionary *)node depth:(int)depth {
    NSString *vastDataString = nil;
    NSData *vastData = nil;
    NSString *url = nil;
    
    if ([node[@"nodeContent"] length] > 0 && [node[@"nodeChildArray"] count] == 0) {
        url = node[@"nodeContent"];
    } else {
        NSArray *childArray = node[@"nodeChildArray"];
        if ([childArray count] > 0) {
            url = ((NSDictionary *)childArray[0])[@"nodeContent"];
            url = [url stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
        }
    }
    
    if (!url || [url isEqualToString:@""]) {
        [HyBidLogger errorLogFromClass:NSStringFromClass([self class])
                            fromMethod:NSStringFromSelector(_cmd)
                           withMessage:@"URL is nil or empty, skipping request"];
        return [self chainFailureWithType:HyBidVASTParserError_XMLParse includingCurrentDocument:YES];
    }
    
    NSURL *vastURL = [NSURL URLWithString:[url stringByAddingPercentEncodingWithAllowedCharacters:[NSCharacterSet URLQueryAllowedCharacterSet]]];
    
    // NSURL accepts relative strings such as "not-a-url", without a scheme the request could only fail as a Wrapper error.
    if (!vastURL || vastURL.scheme.length == 0) {
        [HyBidLogger errorLogFromClass:NSStringFromClass([self class])
                            fromMethod:NSStringFromSelector(_cmd)
                           withMessage:[NSString stringWithFormat:@"Invalid URL format: %@", url]];
        return [self chainFailureWithType:HyBidVASTParserError_XMLParse includingCurrentDocument:YES];
    }

    HyBidVASTParserErrorType fetchFailure = HyBidVASTParserError_None;
    vastData = [self dataAtURL:vastURL failure:&fetchFailure];
    
    // An empty body (HTTP 204, or 200 with no content) is no VAST response at all, not broken XML.
    // Past the Wrapper limit it is 302 like any other target there, the depth check in the parse never sees it.
    if (vastData && vastData.length == 0) {
        HyBidVASTParserErrorType type = depth + 1 > HyBidVASTModel_MaxRecursiveDepth
            ? HyBidVASTParserError_TooManyWrappers
            : HyBidVASTParserError_NoAdResponse;
        return [self chainFailureWithType:type includingCurrentDocument:YES];
    }
    
    if (vastData) {
        vastDataString = [[NSString alloc] initWithData:vastData encoding:NSUTF8StringEncoding];
        // A broken answer is not fetched again, a second request would count as a second ad request on the ad server.
        // The parse below fails with 100 for it.
        vastData = [HyBidVASTParser removingVastFirstLineParamsFrom:vastDataString];
    }
    
    if (!vastData) {
        [HyBidLogger errorLogFromClass:NSStringFromClass([self class])
                            fromMethod:NSStringFromSelector(_cmd)
                           withMessage:[NSString stringWithFormat:@"Failed to fetch VAST data from URL: %@", vastURL.absoluteString]];
        return [self chainFailureWithType:fetchFailure includingCurrentDocument:YES];
    }
    
    @synchronized (self.vastArray) {
        [self.vastArray addObject:vastData];
    }
    [self.vastModel addVASTString:vastData];
    
    return [self parseRecursivelyWithData:vastData depth:(depth + 1)];
}

- (BOOL)hasPodAds:(NSArray<HyBidVASTAd *> *)ads {
    for (HyBidVASTAd *ad in ads) {
        if ([[ad sequence] integerValue] > 0) {
            return YES;
        }
    }
    return NO;
}

// The VAST error code for a played Wrapper whose chain can't be played, 0 when it ends in an InLine Ad with a supported MediaFile.
- (NSInteger)errorCodeOfWrapperChainWithError:(HyBidVASTParserError *)error {
    // A Pod in the chain whose Ads all failed keeps the code of its last failed Ad.
    if ([error isKindOfClass:[HyBidVASTPodWithoutAdError class]]) {
        return ((HyBidVASTPodWithoutAdError *)error).podErrorCode;
    }
    if (error.parserErrorType != HyBidVASTParserError_None) {
        return error.vastErrorCode;
    }
    // The chain was parsed, so the model holds its last document.
    HyBidVASTAd *ad = [self.vastModel playedAd];
    if (!ad) {
        return HyBidVASTErrorCodeNoAdsAfterWrapper;
    }
    if ([ad wrapper]) {
        // A Wrapper without a VASTAdTagURI to follow.
        return HyBidVASTErrorCodeXMLParse;
    }
    if (![ad hasSupportedMediaFile]) {
        // The same code the played Ad gets from the player, e.g. 101 for an <Ad> without InLine or Wrapper.
        return [ad errorCodeWhenUnplayable];
    }
    return 0;
}

// VAST 4.2, 3.3.1: an Ad in a Pod that fails is replaced by a stand-alone Ad, else by the next Ad in the Pod.
// Its Wrappers and the Ad they ended in get errorCode and the document is parsed again with the Ad left empty,
// so the player, trackers and errors pick the next Ad from the same document.
- (HyBidVASTParserError *)parseDocument:(NSData *)documentData
                withoutWrapperAdAtIndex:(NSUInteger)adIndex
                           wrappedError:(HyBidVASTParserError *)wrappedError
                              errorCode:(NSInteger)errorCode
                              vastModel:(HyBidVASTModel *)vastModel
                    modelVASTArrayCount:(NSUInteger)modelVASTArrayCount
                         vastArrayCount:(NSUInteger)vastArrayCount
                                  depth:(int)depth {
    NSString *query = [NSString stringWithFormat:@"/*/%@[%lu]/%@",
                       HyBidVASTAnyCaseXPathStep(@"Ad"), (unsigned long)(adIndex + 1), HyBidVASTAnyCaseXPathStep(@"Wrapper")];
    NSData *fallbackData = removeXMLXPathNodes(documentData, query);
    HyBidVASTAd *nextAd = fallbackData ? [HyBidVASTAd playedAdFromVASTDocument:fallbackData] : nil;
    // Without another Ad to play the load fails the way it does without a Pod.
    // After an earlier Pod Wrapper failed it fails with the model kept, so that Wrapper still gets its error.
    BOOL hasNextAd = [nextAd wrapper] || [nextAd hasSupportedMediaFile];
    BOOL hasEarlierFailedWrapper = [vastModel hasFailedWrapper];
    if (!vastModel || (!hasNextAd && !hasEarlierFailedWrapper)) {
        return wrappedError;
    }
    
    // A chain failure carries the Error URLs of every Wrapper so far, the ones above this document too. Their Ad still
    // plays here, and the Wrappers of the passed over Ad are added below, so only the other URLs are kept.
    NSMutableArray<NSString *> *errorURLs = [NSMutableArray arrayWithArray:wrappedError.errorTagURLs ?: @[]];
    [errorURLs removeObjectsInArray:[self wrapperErrorURLsIncludingCurrentDocument:YES]];
    NSArray<NSData *> *wrapperChain = nil;
    @synchronized (self.vastArray) {
        wrapperChain = [self.vastArray subarrayWithRange:NSMakeRange(vastArrayCount, self.vastArray.count - vastArrayCount)];
        [self.vastArray removeObjectsInRange:NSMakeRange(vastArrayCount, self.vastArray.count - vastArrayCount)];
        [self replaceData:documentData withData:fallbackData inArray:self.vastArray];
    }
    // The fetched documents leave the model, so the Ads passed over in them get their errors from here.
    NSMutableDictionary<NSNumber *, NSMutableArray<NSString *> *> *skippedAdErrorURLs = [NSMutableDictionary dictionary];
    for (NSData *vastDocument in [[NSOrderedSet orderedSetWithArray:wrapperChain] array]) {
        HyBidVASTAd *chainAd = [HyBidVASTAd playedAdFromVASTDocument:vastDocument];
        [errorURLs addObjectsFromArray:[self errorURLsOfAd:chainAd]];
        if ([vastDocument isEqualToData:documentData]) { continue; }
        for (HyBidVASTAd *skippedAd in [HyBidVASTAd unplayableAdsSkippedForPlayedAdInAds:[[[HyBidVASTModel alloc] initWithData:vastDocument] ads]]) {
            [self addErrorURLs:[self errorURLsOfAd:skippedAd] errorCode:[skippedAd errorCodeWhenUnplayable] toErrorURLsByCode:skippedAdErrorURLs];
        }
    }
    // A Pod below that was left without an Ad reports on one of its passed over Ads, which is passed over here too.
    if ([wrappedError isKindOfClass:[HyBidVASTPodWithoutAdError class]]) {
        HyBidVASTPodWithoutAdError *podError = (HyBidVASTPodWithoutAdError *)wrappedError;
        NSArray<NSString *> *podReportedAdErrorURLs = podError.reportedAdErrorURLs ?: @[];
        [errorURLs removeObjectsInArray:podReportedAdErrorURLs];
        [self addErrorURLs:podReportedAdErrorURLs errorCode:podError.reportedAdErrorCode toErrorURLsByCode:skippedAdErrorURLs];
    }
    
    // The first Ad passed over, the one the failed load reports on. Its error goes out only if the load fails in the end.
    NSMutableArray<NSString *> *reportedAdErrorURLs = [NSMutableArray array];
    NSInteger reportedAdErrorCode = HyBidVASTErrorCodeNoSupportedMediaFile;
    if (!hasNextAd) {
        // With nothing left to play the Ads passed over for this Wrapper aren't skipped in the document any more,
        // apart from the first one, which gets the error of the failed load.
        NSArray<HyBidVASTAd *> *ads = [[[HyBidVASTModel alloc] initWithData:documentData] ads];
        NSUInteger reportedAdIndex = [HyBidVASTAd indexOfPlayedAdInAds:[[[HyBidVASTModel alloc] initWithData:fallbackData] ads]];
        for (HyBidVASTAd *skippedAd in [HyBidVASTAd unplayableAdsSkippedForPlayedAdInAds:ads]) {
            if ([ads indexOfObjectIdenticalTo:skippedAd] == reportedAdIndex) {
                [reportedAdErrorURLs addObjectsFromArray:[self errorURLsOfAd:skippedAd]];
                reportedAdErrorCode = [skippedAd errorCodeWhenUnplayable];
            } else {
                [self addErrorURLs:[self errorURLsOfAd:skippedAd] errorCode:[skippedAd errorCodeWhenUnplayable] toErrorURLsByCode:skippedAdErrorURLs];
            }
        }
    }
    
    [vastModel.vastArray removeObjectsInRange:NSMakeRange(modelVASTArrayCount, vastModel.vastArray.count - modelVASTArrayCount)];
    [self replaceData:documentData withData:fallbackData inArray:vastModel.vastArray];
    [vastModel addFailedWrapperErrorURLs:errorURLs errorCode:errorCode];
    for (NSNumber *skippedAdErrorCode in [skippedAdErrorURLs.allKeys sortedArrayUsingSelector:@selector(compare:)]) {
        [vastModel addFailedWrapperErrorURLs:[[NSOrderedSet orderedSetWithArray:skippedAdErrorURLs[skippedAdErrorCode]] array] errorCode:skippedAdErrorCode.integerValue];
    }
    self.vastModel = vastModel;
    
    HyBidVASTParserError *fallbackError = [self parseRecursivelyWithData:fallbackData depth:depth];
    if (!hasNextAd && fallbackError.parserErrorType == HyBidVASTParserError_None) {
        // Returned rather than kept on the parser, so it reaches only the Wrappers above and ends with this load.
        HyBidVASTPodWithoutAdError *podError = [HyBidVASTPodWithoutAdError initWithParserErrorType:HyBidVASTParserError_NoAdResponse];
        podError.podErrorCode = errorCode;
        podError.reportedAdErrorURLs = reportedAdErrorURLs;
        podError.reportedAdErrorCode = reportedAdErrorCode;
        podError.standAloneWrapperErrorURLs = [NSMutableArray array];
        return podError;
    }
    return fallbackError;
}

- (NSArray<NSString *> *)errorURLsOfAd:(HyBidVASTAd *)ad {
    NSMutableArray<NSString *> *errorURLs = [NSMutableArray array];
    for (HyBidVASTError *error in [[ad wrapper] errors] ?: [[ad inLine] errors]) {
        if (error.content) {
            [errorURLs addObject:error.content];
        }
    }
    return errorURLs;
}

- (void)addErrorURLs:(NSArray<NSString *> *)errorURLs errorCode:(NSInteger)errorCode toErrorURLsByCode:(NSMutableDictionary<NSNumber *, NSMutableArray<NSString *> *> *)errorURLsByCode {
    if (errorURLs.count == 0) { return; }
    if (!errorURLsByCode[@(errorCode)]) {
        errorURLsByCode[@(errorCode)] = [NSMutableArray array];
    }
    [errorURLsByCode[@(errorCode)] addObjectsFromArray:errorURLs];
}

// The Wrapper above this document stored it too.
- (void)replaceData:(NSData *)data withData:(NSData *)newData inArray:(NSMutableArray<NSData *> *)array {
    if (!data || !newData) { return; }
    for (NSUInteger i = 0; i < array.count; i++) {
        if ([array[i] isEqualToData:data]) {
            array[i] = newData;
        }
    }
}

+ (NSData *)removingVastFirstLineParamsFrom:(NSString *)vastDataString {
    // having XML namespace in the XML causes parsing issues
    // therefore we are replacing the starting <VAST> line
    NSString *regexExp = @"<VAST .*?(/?)>";
    NSError *error = NULL;
    if (vastDataString == nil) {
        return [@"" dataUsingEncoding:NSUTF8StringEncoding];
    }
    NSRegularExpression *regex = [NSRegularExpression regularExpressionWithPattern:regexExp options:NSRegularExpressionCaseInsensitive error:&error];
    NSTextCheckingResult *match = [regex firstMatchInString:vastDataString options:0 range: NSMakeRange(0, [vastDataString length])];

    NSString *newXmlString = vastDataString;

    if ([match numberOfRanges] > 0) {
        NSString *matchedString = [vastDataString substringWithRange:[match rangeAtIndex:0]];

        HyBidXMLEx *parser = [HyBidXMLEx parserWithXML:vastDataString];
        NSString *vastVersion = [[parser rootElement] attribute:@"version"];

        if (vastVersion != nil) {
            NSString *customVASTLine = [[NSString alloc] initWithFormat:@"<VAST version=\"%@\"%@>", vastVersion, [vastDataString substringWithRange:[match rangeAtIndex:1]]];
            NSString *safeXmlString = [HyBidStringUtils safeReplaceInValue:vastDataString target:matchedString replacement:customVASTLine];
            if (safeXmlString) {
                newXmlString = safeXmlString;
            }
        }
    }

    return [newXmlString dataUsingEncoding:NSUTF8StringEncoding];
}

- (NSString *)content:(NSDictionary *)node {
    // this is for string data
    if ([node[@"nodeContent"] length] > 0) {
        return node[@"nodeContent"];
    }
    
    // this is for CDATA
    NSArray *childArray = node[@"nodeChildArray"];
    if ([childArray count] > 0) {
        // we assume that there's only one element in the array
        return ((NSDictionary *)childArray[0])[@"nodeContent"];
    }
    
    return nil;
}

@end
