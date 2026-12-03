//
// HyBid SDK License
//
// https://github.com/pubnative/pubnative-hybid-ios-sdk/blob/main/LICENSE
//

#import "HyBidAd.h"

@class HyBidVideoAdCacheItem;

@interface HyBidAd ()

@property (nonatomic, readonly, nullable) NSNumber *clickThroughTimer;
@property (nonatomic, readonly, nullable) NSNumber *closeButtonTouchSize;
@property (nonatomic, readonly, nullable) NSNumber *closeButtonInitialTouchSize;
@property (nonatomic, assign) BOOL hasRegisteredClick;
// Parsed VAST of an ad that has no zone (markup and raw VAST responses). Keeps the whole wrapper chain for this ad only.
@property (nonatomic, strong, nullable) HyBidVideoAdCacheItem *videoAdCacheItem;

@end
