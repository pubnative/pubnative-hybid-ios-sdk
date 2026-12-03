//
// HyBid SDK License
//
// https://github.com/pubnative/pubnative-hybid-ios-sdk/blob/main/LICENSE
//

#import "HyBidAdPresenter.h"

@interface HyBidAdPresenter ()

/// Ends the ad for good when it is replaced or released. Unlike stopTracking, it is not followed by startTracking.
- (void)tearDown;

@end
