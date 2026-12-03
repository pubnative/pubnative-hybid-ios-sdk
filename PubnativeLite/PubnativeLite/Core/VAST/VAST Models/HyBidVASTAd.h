// 
// HyBid SDK License
//
// https://github.com/pubnative/pubnative-hybid-ios-sdk/blob/main/LICENSE
//

#import <Foundation/Foundation.h>
#import "HyBidVASTAdType.h"
#import "HyBidXMLElementEx.h"
#import "HyBidVASTAdInline.h"
#import "HyBidVASTAdWrapper.h"

@interface HyBidVASTAd : NSObject

- (instancetype)init NS_UNAVAILABLE;

/**
 vastVersion is the version attribute of the <VAST> document that holds the Ad. Error codes for invalid VAST depend on it.
 */
- (instancetype)initWithXMLElement:(HyBidXMLElementEx *)xmlElement vastVersion:(NSString *)vastVersion;

/**
 The version attribute of the <VAST> document that holds this Ad, nil when it has none.
 */
- (NSString *)vastVersion;

/**
 Whether the document that holds this Ad is VAST 4 or later. A missing or non-numeric version is not.
 */
- (BOOL)isVAST4OrLater;

/**
 The one Ad the SDK uses from a VAST response that has several Ads.
 The first Pod Ad in sequence order is played when it is a Wrapper (the parser follows it) or an InLine with a supported MediaFile.
 When it can't be played, a stand-alone Ad replaces it, and only without one the next Pod Ad is tried.
 The stand-alone Ad is the first InLine with a supported MediaFile in response order, else the first Wrapper.
 Without any of these, the first Pod Ad, else the first Ad, gets the errors.
 The choice only looks at the response: an Ad whose MediaFile fails while loading is not replaced by another Ad.
 A Pod Wrapper whose chain can't be played (fetch or parse error, no Ad, no supported MediaFile) is taken out of the
 response by the parser, so the Ad after it is chosen.
 The player, the parser, errors, trackers, clicks, companions and icons all use this Ad. Of the other Ads only the ones
 in unplayableAdsSkippedForPlayedAdInAds: get a pixel, with their errorCodeWhenUnplayable.
 */
+ (HyBidVASTAd *)playedAdFromAds:(NSArray<HyBidVASTAd *> *)ads;

/**
 The position of playedAdFromAds: in ads, NSNotFound when there are no ads.
 */
+ (NSUInteger)indexOfPlayedAdInAds:(NSArray<HyBidVASTAd *> *)ads;

/**
 The InLine Ads without a supported MediaFile that playedAdFromAds: tried and passed over before the played Ad.
 Empty when no Ad can be played, then the first Ad gets the errors.
 */
+ (NSArray<HyBidVASTAd *> *)unplayableAdsSkippedForPlayedAdInAds:(NSArray<HyBidVASTAd *> *)ads;

/**
 The played Ad of one VAST document, see playedAdFromAds:.
 */
+ (HyBidVASTAd *)playedAdFromVASTDocument:(NSData *)vastDocument;

/**
 The Linear the player plays from creatives: the one of the first creative that has a Linear.
 */
+ (HyBidVASTLinear *)firstLinearInCreatives:(NSArray<HyBidVASTCreative *> *)creatives;

/**
 The Linear the player plays from this Ad, nil when it isn't an InLine Ad. playedAdFromAds: checks its MediaFiles.
 */
- (HyBidVASTLinear *)inLineLinear;

/**
 The VAST error code of this Ad when it gives the player nothing to play. Invalid VAST is 101: an Ad without InLine or
 Wrapper, an InLine without Creatives, a Linear without MediaFile, and an InLine where no Creative has Linear or
 NonLinearAds (VAST 4 on) or Linear, NonLinear or CompanionAds (before VAST 4). An InLine without Linear has nothing the
 player can play, it only plays Linear (201). Otherwise none of its MediaFiles is supported (403).
 */
- (NSInteger)errorCodeWhenUnplayable;

/**
 An optional string that identifies the type of ad
 */
- (HyBidVASTAdType)adType;

/**
 An ad server-defined identifier string for the ad
 */
- (NSString *)id;

/**
 A integer greater than zero (0) that identifies the sequence in which an ad should
 */
- (NSString *)sequence;

/**
 A Boolean that identifies a conditional ad
 [Deprecated in VAST 4.1, along with apiFramework]
 */
- (BOOL)isConditionalAd;

/**
 Within the nested elements of an <InLine> ad are all the files and URIs necessary to play and track the ad.
 */
- (HyBidVASTAdInline *)inLine;

/**
 VAST Wrappers are used to redirect the media player to another server for either an additional <Wrapper> or the VAST <InLine> ad.
 */
- (HyBidVASTAdWrapper *)wrapper;

@end
