//
// HyBid SDK License
//
// https://github.com/pubnative/pubnative-hybid-ios-sdk/blob/main/LICENSE
//

#import "HyBidNativeAd.h"
#import "HyBidViewabilityNativeAdSession.h"
#import "HyBidOMIDAdSessionWrapper.h"

NS_ASSUME_NONNULL_BEGIN

@interface HyBidNativeAd ()

@property (nonatomic, strong) HyBidViewabilityNativeAdSession *viewabilityAdSession;
@property (nonatomic, strong, nullable) HyBidOMIDAdSessionWrapper *omidAdSession;

/// Verification script resources (OMID `VerificationScriptResource` objects) for the native display OM session.
/// Empty by default: the native ad response carries no verification scripts, and OM SDK refuses a native session without one.
/// Set before `startTrackingView:` to measure the ad, for example with the IAB compliance script in a certification build.
@property (nonatomic, copy, nullable) NSArray *omidVerificationScriptResources;

@end

NS_ASSUME_NONNULL_END
