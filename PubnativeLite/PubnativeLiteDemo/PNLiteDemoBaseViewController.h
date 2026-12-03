// 
// HyBid SDK License
//
// https://github.com/pubnative/pubnative-hybid-ios-sdk/blob/main/LICENSE
//

#import <UIKit/UIKit.h>
#import <HyBid/HyBid.h>

@interface PNLiteDemoBaseViewController : UIViewController

- (void)clearDebugTools;
- (void)clearTextFrom:(UITextView *)textView;
- (void)requestAd;
- (void)showAlertControllerWithMessage:(NSString *)message;
- (void)reportEvent:(NSString *)eventType adFormat:(NSString *)adFormat properties:(NSDictionary<NSString *,NSString *> *)properties;

// "Show Store Product" (showStoreProductButton): opens the loaded ad's App Store page the same way an ad click does.
- (void)addShowStoreProductButtonBelowView:(UIView *)view;
- (void)addShowStoreProductButtonAboveView:(UIView *)view;
// Enables the button for this ad, or disables it when the ad is nil.
- (void)setStoreProductAd:(HyBidAd *)ad adFormat:(NSString *)adFormat;

@end
