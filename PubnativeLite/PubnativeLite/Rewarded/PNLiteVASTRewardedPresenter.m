// 
// HyBid SDK License
//
// https://github.com/pubnative/pubnative-hybid-ios-sdk/blob/main/LICENSE
//

#import "PNLiteVASTRewardedPresenter.h"
#import "PNLiteVASTPlayerRewardedViewController.h"
#import "HyBidVASTPlayerPresentation.h"
#import "HyBidError.h"
#if __has_include(<HyBid/HyBid-Swift.h>)
    #import <UIKit/UIKit.h>
    #import <HyBid/HyBid-Swift.h>
#else
    #import <UIKit/UIKit.h>
    #import "HyBid-Swift.h"
#endif

@interface PNLiteVASTRewardedPresenter()

@property (nonatomic, strong) HyBidAd *adModel;
@property (nonatomic, strong) PNLiteVASTPlayerRewardedViewController *vastViewController;

@end

@implementation PNLiteVASTRewardedPresenter

- (void)dealloc {
    self.adModel = nil;
    self.vastViewController = nil;
}

- (instancetype)initWithAd:(HyBidAd *)ad
         withCloseOnFinish:(BOOL)closeOnFinish{
    self = [super init];
    if (self) {
        self.adModel = ad;
        self.closeOnFinish = closeOnFinish;
    }
    return self;
}

- (HyBidAd *)ad {
    return self.adModel;
}

- (void)load {
    self.vastViewController = [PNLiteVASTPlayerRewardedViewController new];
    self.vastViewController.closeOnFinish = self.closeOnFinish;
    [self.vastViewController setModalPresentationStyle: UIModalPresentationFullScreen];
    [self.vastViewController loadFullScreenPlayerWithPresenter:self withAd:self.adModel];
}

- (void (^)(void))notShownOverVASTAd {
    __weak typeof(self) weakSelf = self;
    return ^{
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (!strongSelf) { return; }
        [strongSelf.delegate rewardedPresenter:strongSelf didFailWithError:[NSError hyBidRenderingRewarded]];
    };
}

- (void)show {
    [HyBidVASTPlayerPresentation showPlayer:self.vastViewController onTopWithAd:self.ad notShownOverVASTAd:[self notShownOverVASTAd]];
}

- (void)showFromViewController:(UIViewController *)viewController {
    [HyBidVASTPlayerPresentation showPlayer:self.vastViewController fromViewController:viewController withAd:self.ad notShownOverVASTAd:[self notShownOverVASTAd]];
}

- (void)hideFromViewController:(UIViewController *)viewController {
    [viewController dismissViewControllerAnimated:NO completion:nil];
}

@end
