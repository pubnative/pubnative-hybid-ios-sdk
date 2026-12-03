// 
// HyBid SDK License
//
// https://github.com/pubnative/pubnative-hybid-ios-sdk/blob/main/LICENSE
//

#import "PNLiteVASTInterstitialPresenter.h"
#import "PNLiteVASTPlayerInterstitialViewController.h"
#import "HyBidVASTPlayerPresentation.h"
#import "HyBidError.h"

@interface PNLiteVASTInterstitialPresenter()

@property (nonatomic, strong) HyBidAd *adModel;
@property (nonatomic, strong) PNLiteVASTPlayerInterstitialViewController *vastViewController;

@end

@implementation PNLiteVASTInterstitialPresenter

- (void)dealloc {
    self.adModel = nil;
    self.vastViewController = nil;
}

- (instancetype)initWithAd:(HyBidAd *)ad
            withSkipOffset:(HyBidSkipOffset *)skipOffset
         withCloseOnFinish:(BOOL)closeOnFinish {
    self = [super init];
    if (self) {
        self.adModel = ad;
        self.skipOffset = skipOffset;
        self.closeOnFinish = closeOnFinish;
    }
    return self;
}

- (HyBidAd *)ad {
    return self.adModel;
}

- (void)load {
    self.vastViewController = [PNLiteVASTPlayerInterstitialViewController new];
    self.vastViewController.closeOnFinish = self.closeOnFinish;
    [self.vastViewController setModalPresentationStyle: UIModalPresentationFullScreen];
    [self.vastViewController loadFullScreenPlayerWithPresenter:self withAd:self.adModel withSkipOffset:self.skipOffset];
}

- (void (^)(void))notShownOverVASTAd {
    __weak typeof(self) weakSelf = self;
    return ^{
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (!strongSelf) { return; }
        [strongSelf.delegate interstitialPresenter:strongSelf didFailWithError:[NSError hyBidRenderingInterstitial]];
    };
}

- (void)show {
    [HyBidVASTPlayerPresentation showPlayer:self.vastViewController onTopWithAd:self.ad notShownOverVASTAd:[self notShownOverVASTAd]];
}

- (void)showFromViewController:(UIViewController *)viewController {
    [HyBidVASTPlayerPresentation showPlayer:self.vastViewController fromViewController:viewController withAd:self.ad notShownOverVASTAd:[self notShownOverVASTAd]];
}

- (void)hideFromViewController:(UIViewController *)viewController
{
    [viewController dismissViewControllerAnimated:NO completion:nil];
}

@end
