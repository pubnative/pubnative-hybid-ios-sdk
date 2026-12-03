//
// HyBid SDK License
//
// https://github.com/pubnative/pubnative-hybid-ios-sdk/blob/main/LICENSE
//

#import <UIKit/UIKit.h>

@class HyBidAd;

@interface HyBidVASTPlayerPresentation : NSObject

// Resolves the view controller showPlayer:onTopWithAd: presents from. nil falls back to the app's top view controller.
@property (class, nonatomic, copy) UIViewController * (^topViewControllerProvider)(void);

+ (void)showPlayer:(UIViewController *)player onTopWithAd:(HyBidAd *)ad;
+ (void)showPlayer:(UIViewController *)player fromViewController:(UIViewController *)viewController withAd:(HyBidAd *)ad;
// notShownOverVASTAd runs instead of the present when a VAST full-screen ad is already up under the view controller.
+ (void)showPlayer:(UIViewController *)player onTopWithAd:(HyBidAd *)ad notShownOverVASTAd:(void (^)(void))notShownOverVASTAd;
+ (void)showPlayer:(UIViewController *)player fromViewController:(UIViewController *)viewController withAd:(HyBidAd *)ad notShownOverVASTAd:(void (^)(void))notShownOverVASTAd;

@end
