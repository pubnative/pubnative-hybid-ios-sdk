// 
// HyBid SDK License
//
// https://github.com/pubnative/pubnative-hybid-ios-sdk/blob/main/LICENSE
//

#import <Foundation/Foundation.h>
#import "HyBidVASTAd.h"

typedef NSArray<NSString *> * HyBidVASTErrorTagURLs;
@interface HyBidVASTModel : NSObject

- (instancetype)initWithData:(NSData *)data;

/**
 A string that identifies the version of VAST.
 */
- (NSString *)version;

- (NSString *)rootElementName;

/**
 An array of ads.
 */
- (NSArray<HyBidVASTAd *> *)ads;

/**
 The Ad the player plays, see +[HyBidVASTAd playedAdFromAds:].
 */
- (HyBidVASTAd *)playedAd;

/**
 An array of errors.
 */
- (HyBidVASTErrorTagURLs)errors;

- (NSString *)vastString;

- (NSMutableArray<NSData *> *)vastArray;

/**
 The Error URLs of the Pod Ads whose Wrapper chain can't be played, which the parser passed over for the next Ad, by the
 VAST error code they get: every Wrapper in the chain, the Ad it ended in and the root Error of a response without an Ad.
 */
- (NSDictionary<NSNumber *, HyBidVASTErrorTagURLs> *)failedWrapperErrorURLsByErrorCode;

/**
 The Error URLs of the Ads passed over in each document for having nothing to play, see
 +[HyBidVASTAd unplayableAdsSkippedForPlayedAdInAds:], by the code each Ad gets, see -[HyBidVASTAd errorCodeWhenUnplayable].
 */
- (NSDictionary<NSNumber *, HyBidVASTErrorTagURLs> *)skippedAdErrorURLsByErrorCode;

/**
 Set by the player once it sent the errors of the passed over Ads, so a cached response sends them once.
 */
@property (nonatomic, assign) BOOL didSendSkippedAdErrors;

@end
