//
// HyBid SDK License
//
// https://github.com/pubnative/pubnative-hybid-ios-sdk/blob/main/LICENSE
//

#import "HyBidMRAIDView.h"

@interface HyBidMRAIDView ()

// A rewarded ad keeps its skip countdown when the Verve expandable page replaces the creative.
@property (nonatomic, assign) BOOL isRewarded;
@property (nonatomic, readonly) BOOL closedByApp;

@end
