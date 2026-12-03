// 
// HyBid SDK License
//
// https://github.com/pubnative/pubnative-hybid-ios-sdk/blob/main/LICENSE
//

#import "HyBidVASTModel.h"
#import "HyBidXMLEx.h"

#if __has_include(<HyBid/HyBid-Swift.h>)
    #import <UIKit/UIKit.h>
    #import <HyBid/HyBid-Swift.h>
#else
    #import <UIKit/UIKit.h>
    #import "HyBid-Swift.h"
#endif

@interface HyBidVASTModel ()

@property (nonatomic, strong)NSMutableArray *vastDocumentArray;

@property (nonatomic, strong)NSMutableArray *vastArray;

@property (nonatomic, strong)HyBidXMLEx *parser;

@property (nonatomic, strong)NSMutableDictionary<NSNumber *, NSMutableArray<NSString *> *> *failedWrapperErrorURLs;

// Set for every failed Wrapper, also one without an Error URL.
@property (nonatomic, assign)BOOL hasFailedWrapper;

@end

@implementation HyBidVASTModel

- (instancetype)initWithData:(NSData *)data {
    self = [super init];
    if (self) {
        [self addVASTDocument:data];
    }
    return self;
}

- (NSString *)version
{
    return [[self.parser rootElement] attribute:@"version"];
}

- (NSString *)rootElementName
{
    return [[self.parser rootElement] name];
}

- (NSArray<HyBidVASTAd *> *)ads
{
    NSMutableArray *ads = [[NSMutableArray alloc] init];
    
    NSArray *result = [[self.parser rootElement] query:@"Ad"];
    for (int i = 0; i < [result count]; i++) {
        HyBidVASTAd *ad = [[HyBidVASTAd alloc] initWithXMLElement:result[i] vastVersion:[self version]];
        [ads addObject:ad];
    }
    return ads;
}

- (HyBidVASTAd *)playedAd
{
    return [HyBidVASTAd playedAdFromAds:[self ads]];
}

- (HyBidVASTErrorTagURLs)errors
{
    NSMutableArray *errors = [[NSMutableArray alloc] init];
    
    for (HyBidXMLElementEx *element in [[self.parser rootElement] query:@"Error"]) {
        if (element.value != nil) {
            [errors addObject:element.value];
        }
    }
    return errors;
}

// We deliberately do not declare this method in the header file in order to hide it.
// It should be used only be the VAST2Parser to build the model.
// It should not be used by anybody else receiving the model object.
- (void)addVASTDocument:(NSData *)vastDocument {
    if (!self.vastDocumentArray) {
        self.vastDocumentArray = [NSMutableArray array];
    }
    
    [self.vastDocumentArray removeAllObjects];
    [self.vastDocumentArray addObject:vastDocument];
    
    NSString *xml = [[NSString alloc] initWithData:self.vastDocumentArray[0] encoding:NSUTF8StringEncoding];
    self.parser = [HyBidXMLEx parserWithXML:xml];
}

- (void)addVASTString:(NSData *)vastString {
    if (!self.vastArray) {
        self.vastArray = [NSMutableArray array];
    }
    [self.vastArray addObject: vastString];
}

// Hidden like addVASTDocument:, only the parser adds them.
- (void)addFailedWrapperErrorURLs:(HyBidVASTErrorTagURLs)errorURLs errorCode:(NSInteger)errorCode {
    self.hasFailedWrapper = YES;
    if (errorURLs.count == 0) { return; }
    if (!self.failedWrapperErrorURLs) {
        self.failedWrapperErrorURLs = [NSMutableDictionary dictionary];
    }
    NSMutableArray<NSString *> *codeErrorURLs = self.failedWrapperErrorURLs[@(errorCode)];
    if (!codeErrorURLs) {
        codeErrorURLs = [NSMutableArray array];
        self.failedWrapperErrorURLs[@(errorCode)] = codeErrorURLs;
    }
    [codeErrorURLs addObjectsFromArray:errorURLs];
}

- (NSDictionary<NSNumber *, HyBidVASTErrorTagURLs> *)failedWrapperErrorURLsByErrorCode {
    return self.failedWrapperErrorURLs ?: @{};
}

- (NSDictionary<NSNumber *, HyBidVASTErrorTagURLs> *)skippedAdErrorURLsByErrorCode {
    NSMutableDictionary<NSNumber *, NSMutableArray<NSString *> *> *errorURLs = [NSMutableDictionary dictionary];
    for (NSData *vastDocument in [[NSOrderedSet orderedSetWithArray:self.vastArray ?: @[]] array]) {
        NSString *xml = [[NSString alloc] initWithData:vastDocument encoding:NSUTF8StringEncoding];
        NSMutableArray<HyBidVASTAd *> *ads = [NSMutableArray array];
        HyBidXMLElementEx *rootElement = [[HyBidXMLEx parserWithXML:xml] rootElement];
        for (HyBidXMLElementEx *adElement in [rootElement query:@"Ad"]) {
            [ads addObject:[[HyBidVASTAd alloc] initWithXMLElement:adElement vastVersion:[rootElement attribute:@"version"]]];
        }
        for (HyBidVASTAd *ad in [HyBidVASTAd unplayableAdsSkippedForPlayedAdInAds:ads]) {
            NSNumber *errorCode = @([ad errorCodeWhenUnplayable]);
            for (HyBidVASTError *error in [[ad inLine] errors]) {
                if (error.content) {
                    if (!errorURLs[errorCode]) {
                        errorURLs[errorCode] = [NSMutableArray array];
                    }
                    [errorURLs[errorCode] addObject:error.content];
                }
            }
        }
    }
    return errorURLs;
}

- (NSString *)vastString
{
    if (self.vastDocumentArray != nil && [self.vastDocumentArray count] > 0) {
        return [[NSString alloc] initWithData: self.vastDocumentArray[0] encoding:NSUTF8StringEncoding] ;
    }
    return nil;
}

- (void)dealloc {
    self.vastDocumentArray = nil;
    self.parser = nil;
}

@end
