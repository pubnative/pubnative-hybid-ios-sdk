// 
// HyBid SDK License
//
// https://github.com/pubnative/pubnative-hybid-ios-sdk/blob/main/LICENSE
//

#import "HyBidVASTAd.h"
#import "HyBidVASTAdCategory.h"
#import "HyBidXMLEx.h"
#import "HyBidVASTMediaFilePicker.h"
#import "HyBidVASTEventProcessor.h"

@interface HyBidVASTAd ()

@property (nonatomic, strong)HyBidXMLElementEx *xmlElement;

@property (nonatomic, copy)NSString *vastVersion;

- (BOOL)hasSupportedMediaFile;

@end

@implementation HyBidVASTAd

- (instancetype)initWithXMLElement:(HyBidXMLElementEx *)xmlElement vastVersion:(NSString *)vastVersion
{
    self = [super init];
    if (self) {
        self.xmlElement = xmlElement;
        self.vastVersion = vastVersion;
    }
    return self;
}

- (BOOL)isVAST4OrLater
{
    return [self.vastVersion integerValue] >= 4;
}

+ (HyBidVASTAd *)playedAdFromAds:(NSArray<HyBidVASTAd *> *)ads
{
    NSUInteger index = [self indexOfPlayedAdInAds:ads];
    return index == NSNotFound ? nil : ads[index];
}

+ (NSUInteger)indexOfPlayedAdInAds:(NSArray<HyBidVASTAd *> *)ads
{
    return [self indexOfPlayedAdInAds:ads skippedAdIndexes:nil];
}

+ (NSArray<HyBidVASTAd *> *)unplayableAdsSkippedForPlayedAdInAds:(NSArray<HyBidVASTAd *> *)ads
{
    NSMutableOrderedSet<NSNumber *> *skippedAdIndexes = [[NSMutableOrderedSet alloc] init];
    [self indexOfPlayedAdInAds:ads skippedAdIndexes:skippedAdIndexes];
    NSMutableArray<HyBidVASTAd *> *skippedAds = [[NSMutableArray alloc] init];
    for (NSNumber *index in skippedAdIndexes) {
        [skippedAds addObject:ads[index.unsignedIntegerValue]];
    }
    return skippedAds;
}

// Collects in skippedAdIndexes the InLine Ads without a supported MediaFile that were tried before the played Ad.
+ (NSUInteger)indexOfPlayedAdInAds:(NSArray<HyBidVASTAd *> *)ads skippedAdIndexes:(NSMutableOrderedSet<NSNumber *> *)skippedAdIndexes
{
    NSMutableArray<NSNumber *> *podIndexes = [[NSMutableArray alloc] init];
    NSMutableArray<NSNumber *> *standAloneIndexes = [[NSMutableArray alloc] init];
    for (NSUInteger i = 0; i < ads.count; i++) {
        // Stand-alone Ads have no sequence.
        if ([[ads[i] sequence] integerValue] > 0) {
            [podIndexes addObject:@(i)];
        } else {
            [standAloneIndexes addObject:@(i)];
        }
    }
    // The stable sort keeps Pod Ads with the same sequence in response order.
    [podIndexes sortWithOptions:NSSortStable usingComparator:^NSComparisonResult(NSNumber *index1, NSNumber *index2) {
        return [@([[ads[index1.unsignedIntegerValue] sequence] integerValue]) compare:@([[ads[index2.unsignedIntegerValue] sequence] integerValue])];
    }];
    
    // VAST 4.2, 3.3.1: Pod Ads play in sequence. One that can't be played is replaced by a stand-alone Ad,
    // and only without one the next Pod Ad is tried. A Pod Wrapper keeps its place, its Ad is only known after the fetch.
    for (NSNumber *index in podIndexes) {
        HyBidVASTAd *ad = ads[index.unsignedIntegerValue];
        if ([ad wrapper] || [ad hasSupportedMediaFile]) {
            return index.unsignedIntegerValue;
        }
        if ([ad inLine]) {
            [skippedAdIndexes addObject:index];
        }
        NSUInteger standAloneIndex = [self indexOfPlayedStandAloneAdAtIndexes:standAloneIndexes inAds:ads skippedAdIndexes:skippedAdIndexes];
        if (standAloneIndex != NSNotFound) {
            return standAloneIndex;
        }
    }
    NSUInteger standAloneIndex = [self indexOfPlayedStandAloneAdAtIndexes:standAloneIndexes inAds:ads skippedAdIndexes:skippedAdIndexes];
    if (standAloneIndex != NSNotFound) {
        return standAloneIndex;
    }
    // No Ad can be played, so none is skipped: the first one gets the errors when the load fails.
    [skippedAdIndexes removeAllObjects];
    NSNumber *firstIndex = podIndexes.firstObject ?: standAloneIndexes.firstObject;
    return firstIndex ? firstIndex.unsignedIntegerValue : NSNotFound;
}

// Among stand-alone Ads a playable InLine wins over a Wrapper, whose Ad is only known after the fetch.
+ (NSUInteger)indexOfPlayedStandAloneAdAtIndexes:(NSArray<NSNumber *> *)indexes inAds:(NSArray<HyBidVASTAd *> *)ads skippedAdIndexes:(NSMutableOrderedSet<NSNumber *> *)skippedAdIndexes
{
    for (NSNumber *index in indexes) {
        HyBidVASTAd *ad = ads[index.unsignedIntegerValue];
        if ([ad hasSupportedMediaFile]) {
            return index.unsignedIntegerValue;
        }
        if ([ad inLine]) {
            [skippedAdIndexes addObject:index];
        }
    }
    for (NSNumber *index in indexes) {
        if ([ads[index.unsignedIntegerValue] wrapper]) {
            return index.unsignedIntegerValue;
        }
    }
    return NSNotFound;
}

+ (HyBidVASTAd *)playedAdFromVASTDocument:(NSData *)vastDocument
{
    NSString *xml = [[NSString alloc] initWithData:vastDocument encoding:NSUTF8StringEncoding];
    NSMutableArray<HyBidVASTAd *> *ads = [[NSMutableArray alloc] init];
    HyBidXMLElementEx *rootElement = [[HyBidXMLEx parserWithXML:xml] rootElement];
    NSString *vastVersion = [rootElement attribute:@"version"];
    for (HyBidXMLElementEx *adElement in [rootElement query:@"Ad"]) {
        [ads addObject:[[HyBidVASTAd alloc] initWithXMLElement:adElement vastVersion:vastVersion]];
    }
    return [self playedAdFromAds:ads];
}

+ (HyBidVASTLinear *)firstLinearInCreatives:(NSArray<HyBidVASTCreative *> *)creatives
{
    for (HyBidVASTCreative *creative in creatives) {
        if ([creative linear] != nil) {
            return [creative linear];
        }
    }
    return nil;
}

- (HyBidVASTLinear *)inLineLinear
{
    return [HyBidVASTAd firstLinearInCreatives:[[self inLine] creatives]];
}

- (NSInteger)errorCodeWhenUnplayable
{
    if ([self inLine] == nil && [self wrapper] == nil) {
        return HyBidVASTErrorCodeSchemaValidation;
    }
    if ([self inLine] == nil) {
        return HyBidVASTErrorCodeNoSupportedMediaFile;
    }
    NSArray<HyBidVASTCreative *> *creatives = [[self inLine] creatives];
    if (creatives.count == 0) {
        return HyBidVASTErrorCodeSchemaValidation;
    }
    // A Creative needs Linear or NonLinearAds from VAST 4 on (4.2 3.12), also CompanionAds before (3.0 2.2.6, 2.0 gets
    // the same). Checked once per InLine Ad in every version.
    BOOL isVAST4OrLater = [self isVAST4OrLater];
    NSUInteger creativeWithAdIndex = [creatives indexOfObjectPassingTest:^BOOL(HyBidVASTCreative *creative, NSUInteger idx, BOOL *stop) {
        return [creative hasLinearOrNonLinearAds] || (!isVAST4OrLater && [creative companionAds] != nil);
    }];
    if (creativeWithAdIndex == NSNotFound) {
        return HyBidVASTErrorCodeSchemaValidation;
    }
    HyBidVASTLinear *linear = [self inLineLinear];
    if (linear == nil) {
        return HyBidVASTErrorCodeUnexpectedLinearity;
    }
    // Every VAST version requires MediaFiles in a Linear (spec text, the 2.0.1 / 3.0 XSDs are looser).
    if ([[[linear mediaFiles] mediaFiles] count] == 0) {
        return HyBidVASTErrorCodeSchemaValidation;
    }
    return HyBidVASTErrorCodeNoSupportedMediaFile;
}

// The same Linear the player takes the MediaFile from.
- (BOOL)hasSupportedMediaFile
{
    HyBidVASTLinear *linear = [self inLineLinear];
    return linear != nil && [HyBidVASTMediaFilePicker hasCompatibleMediaFile:[[linear mediaFiles] mediaFiles]];
}

- (HyBidVASTAdType)adType
{
    HyBidVASTAdType adType = HyBidVASTAdType_NONE;
    NSString *inlineQuery = @"/InLine";
    NSString *wrapperQuery = @"/Wrapper";
        
    if ([[self.xmlElement query:inlineQuery] count] != 0) {
        return HyBidVASTAdType_INLINE;
    } else if ([[self.xmlElement query:wrapperQuery] count] != 0) {
        return HyBidVASTAdType_WRAPPER;
    }
    
    return adType;
}

// MARK: - Attributes

- (NSString *)id
{
    return [self.xmlElement attribute:@"id"];
}

- (NSString *)sequence
{
    return [self.xmlElement attribute:@"sequence"];
}

- (BOOL)isConditionalAd
{
    return [[self.xmlElement attribute:@"conditionalAd"] isEqualToString:@"true"] ? YES : NO;
}

// MARK: - Elements

/**
 The Ad element requires exactly one child, which can either be an <InLine> or <Wrapper> element.
 */
- (HyBidVASTAdInline *)inLine
{
    if ([[self.xmlElement query:@"/InLine"] count] > 0) {
        return [[HyBidVASTAdInline alloc] initWithInLineXMLElement:[[self.xmlElement query:@"/InLine"] firstObject]];
    }
    return nil;
}

/**
 The Ad element requires exactly one child, which can either be an <InLine> or <Wrapper> element.
 */
- (HyBidVASTAdWrapper *)wrapper
{
    if ([[self.xmlElement query:@"/Wrapper"] count] > 0) {
        return [[HyBidVASTAdWrapper alloc] initWithWrapperXMLElement:[[self.xmlElement query:@"/Wrapper"] firstObject]];
    }
    return nil;
}

@end
