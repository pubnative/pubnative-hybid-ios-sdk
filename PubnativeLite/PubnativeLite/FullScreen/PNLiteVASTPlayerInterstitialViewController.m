// 
// HyBid SDK License
//
// https://github.com/pubnative/pubnative-hybid-ios-sdk/blob/main/LICENSE
//

#import "PNLiteVASTPlayerInterstitialViewController.h"
#import "PNLiteVASTPlayerViewController.h"
#import "HyBidVideoAdCacheItem.h"
#import "HyBidSKAdNetworkParameter.h"

#if __has_include(<HyBid/HyBid-Swift.h>)
    #import <UIKit/UIKit.h>
    #import <HyBid/HyBid-Swift.h>
#else
    #import <UIKit/UIKit.h>
    #import "HyBid-Swift.h"
#endif

@interface PNLiteVASTPlayerInterstitialViewController () <PNLiteVASTPlayerViewControllerDelegate>

@property (weak, nonatomic) IBOutlet UIView *playerContainer;
@property (nonatomic, strong) PNLiteVASTPlayerViewController *player;
@property (nonatomic, strong) HyBidInterstitialPresenter *presenter;
@property (nonatomic, strong) HyBidAd *adModel;
@property (nonatomic, strong) HyBidSkAdNetworkModel *skAdModel;
@property (nonatomic, strong) HyBidVideoAdCacheItem *videoAdCacheItem;
// Set before the ad dismisses itself, so a dismissal without it is one the app made (VMI-1946)
@property (nonatomic, assign) BOOL isClosingFromAd;
// The ad was on screen at least once. UIKit can take the player off together with the app's screen it was presented on
// before it ever appeared (the app dismisses that screen while the present is queued, VMI-1995). That is not a dismiss of
// a shown ad, and the player hasn't started, so it is not stopped either: viewDidDisappear shows the ad again on the
// screen that is on top now (or fails there, e.g. over another VAST ad).
@property (nonatomic, assign) BOOL hasAppeared;

@end

@implementation PNLiteVASTPlayerInterstitialViewController

- (void)dealloc {
    [self.player stop];
    self.player = nil;
    self.presenter = nil;
    self.adModel = nil;
    self.skAdModel = nil;
    self.videoAdCacheItem = nil;
}

- (instancetype)init {
    NSBundle *currentBundle = [NSBundle bundleForClass:[self class]];
    self = [super initWithNibName:[self nameForResource:@"PNLiteVASTPlayerInterstitialViewController": @"nib"] bundle:currentBundle];
    self.view = [currentBundle loadNibNamed:[self nameForResource:@"PNLiteVASTPlayerInterstitialViewController":@"nib"]
                                      owner:self
                                    options:nil][0];;
    return self;
}

- (BOOL)prefersStatusBarHidden {
    return YES;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    
}

- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    self.hasAppeared = YES;
    [self.player hostViewControllerDidAppear:self];
}

- (void)viewDidDisappear:(BOOL)animated {
    [super viewDidDisappear:animated];
    BOOL isDismissedByApp = self.isBeingDismissed && !self.isClosingFromAd;
    if (isDismissedByApp && !self.hasAppeared) { [self.presenter show]; return; }
    [self.player hostViewControllerDidDisappear:self];
    if (isDismissedByApp) {
        // The app removed the ad without its close button, so the ad only learns about it here (VMI-1825 for MRAID)
        [self.presenter.delegate interstitialPresenterDidDismiss:self.presenter];
    }
}

// The app presents its own screens (consent, login, in-app message) on the view controller on top, which is this one
- (void)presentViewController:(UIViewController *)viewControllerToPresent animated:(BOOL)flag completion:(void (^)(void))completion {
    void (^completionForPlayer)(void) = [self.player hostViewController:self willPresentViewController:viewControllerToPresent completion:completion];
    [super presentViewController:viewControllerToPresent animated:flag completion:completionForPlayer ?: completion];
    [self.player hostViewController:self didAskToPresentViewController:viewControllerToPresent];
}

- (void)loadFullScreenPlayerWithPresenter:(HyBidInterstitialPresenter *)interstitialPresenter withAd:(HyBidAd *)ad withSkipOffset:(HyBidSkipOffset *)skipOffset {
    self.presenter = interstitialPresenter;
    self.presenter.customCTADelegate = self.player.customCTADelegate;
    self.presenter.skOverlayDelegate = self.player.skOverlayDelegate;
    self.adModel = ad;
    self.player = [[PNLiteVASTPlayerViewController alloc] initPlayerWithAdModel:self.adModel withAdFormat:HyBidAdFormatInterstitial];
    self.player.delegate = self;
    self.player.skipOffset = skipOffset;
    self.player.closeOnFinish = self.closeOnFinish;
    self.videoAdCacheItem = [self.player loadAdModel];
}

#pragma mark PNLiteVASTPlayerViewControllerDelegate

- (void)vastPlayerDidFinishLoading:(PNLiteVASTPlayerViewController *)vastPlayer {
    self.player = vastPlayer;
    [self.player embedInParentViewController:self containerView:self.playerContainer];
    self.presenter.customCTADelegate = self.player.customCTADelegate;
    self.presenter.skOverlayDelegate = self.player.skOverlayDelegate;
    [self.presenter.delegate interstitialPresenterDidLoad:self.presenter viewController: self];
}

- (void)vastPlayer:(PNLiteVASTPlayerViewController *)vastPlayer didFailLoadingWithError:(NSError *)error {
    [self.presenter.delegate interstitialPresenter:self.presenter didFailWithError:error];
}

- (void)vastPlayerDidStartPlaying:(PNLiteVASTPlayerViewController *)vastPlayer {
    [self.presenter.delegate interstitialPresenterDidShow:self.presenter];
}

- (void)vastPlayerDidPause:(PNLiteVASTPlayerViewController *)vastPlayer {
    
}

- (void)vastPlayerDidComplete:(PNLiteVASTPlayerViewController *)vastPlayer {
    // With close on finish the player closes the ad right after this, through vastPlayerDidClose. That close waits
    // while an SKOverlay opens, so the ad must not leave the screen here (VMI-1930)
    [self.presenter.delegate interstitialPresenterDidFinish:self.presenter];
}

- (void)vastPlayerDidOpenOffer:(PNLiteVASTPlayerViewController *)vastPlayer {
    [self.presenter.delegate interstitialPresenterDidClick:self.presenter];
    [self.presenter.delegate interstitialPresenterDidDisappear:self.presenter];
}

- (void)vastPlayerDidShowSKOverlayWithClickType:(HyBidSKOverlayAutomaticCLickType)clickType {
    [self.presenter.delegate interstitialPresenterDidSKOverlayAutomaticClick:self.presenter clickType:clickType];
}

- (void)vastPlayerDidShowStorekitWithClickType:(HyBidStorekitAutomaticClickType)clickType {
    [self.presenter.delegate interstitialPresenterDidStorekitAutomaticClick:self.presenter clickType:clickType];
}

- (void)vastPlayerDidClose:(PNLiteVASTPlayerViewController *)vastPlayer {
    self.isClosingFromAd = YES;
    [self.presenter hideFromViewController:self];
    [self.presenter.delegate interstitialPresenterDidDismiss:self.presenter];
}

- (void)vastPlayerDidCloseOffer:(PNLiteVASTPlayerViewController *)vastPlayer {
    [self.presenter.delegate interstitialPresenterDidAppear:self.presenter];
}

- (void)vastPlayerWillShowEndCard:(PNLiteVASTPlayerViewController *)vastPlayer
                  isCustomEndCard:(BOOL)isCustomEndCard
                skOverlayDelegate:(id<HyBidSKOverlayDelegate>)skOverlayDelegate
                customCTADelegate:(id<HyBidCustomCTAViewDelegate>)customCTADelegate {
    if (self.presenter.delegate && [self.presenter.delegate respondsToSelector:@selector(interstitialPresenterWillPresentEndCard:skOverlayDelegate:customCTADelegate:)]) {
        [self.presenter.delegate interstitialPresenterWillPresentEndCard:self.presenter skOverlayDelegate:skOverlayDelegate customCTADelegate:customCTADelegate];
    }
    
    self.skAdModel = self.adModel.isUsingOpenRTB ? self.adModel.getOpenRTBSkAdNetworkModel : self.adModel.getSkAdNetworkModel;
    if ([self.skAdModel.productParameters objectForKey:HyBidSKAdNetworkParameter.endcardDelay] != [NSNull null] && [self.skAdModel.productParameters objectForKey:HyBidSKAdNetworkParameter.endcardDelay] && [[self.skAdModel.productParameters objectForKey:HyBidSKAdNetworkParameter.endcardDelay] intValue] == -1) {
        if (self.presenter.delegate && [self.presenter.delegate respondsToSelector:@selector(interstitialPresenterDismissesSKOverlay:)]) {
            [self.presenter.delegate interstitialPresenterDismissesSKOverlay:self.presenter];
        }
    } else {
        if (isCustomEndCard) {
            [HyBidInterruptionHandler.shared customEndCardWillShow];
        } else {
            [HyBidInterruptionHandler.shared endCardWillShow];
        }
    }
}

- (void)vastPlayerDidShowEndCard:(PNLiteVASTPlayerViewController *)vastPlayer endcard:(HyBidEndCard *)endcard {
    if (self.presenter.delegate && [self.presenter.delegate respondsToSelector:@selector(interstitialPresenterDismissesCustomCTA:)] && endcard.isCustomEndCard) {
        [self.presenter.delegate interstitialPresenterDismissesCustomCTA:self.presenter];
    }
    if (self.presenter.delegate && [self.presenter.delegate respondsToSelector:@selector(interstitialPresenterDidPresentCustomEndCard:)] && endcard.isCustomEndCard) {
        [self.presenter.delegate interstitialPresenterDidPresentCustomEndCard:self.presenter];
    }
}

- (void)vastPlayerDidShowCustomCTA {
    if (self.presenter.delegate && [self.presenter.delegate respondsToSelector:@selector(interstitialPresenterDidPresentCustomCTA)]) {
        [self.presenter.delegate interstitialPresenterDidPresentCustomCTA];
    }
}

- (void)vastPlayerDidClickCustomCTAOnEndCard:(BOOL)onEndCard {
    if (self.presenter.delegate && [self.presenter.delegate respondsToSelector:@selector(interstitialPresenterDidClickCustomCTAOnEndCard:)]) {
        [self.presenter.delegate interstitialPresenterDidClickCustomCTAOnEndCard:onEndCard];
    }
}

- (void)vastPlayerDidReplay {
    if (self.presenter.delegate && [self.presenter.delegate respondsToSelector:@selector(interstitialPresenterDidReplay:viewController:)]) {
        [self.presenter.delegate interstitialPresenterDidReplay:self.presenter viewController:self];
    }
}

#pragma mark - Utils: check for bundle resource existance.

- (NSString*)nameForResource:(NSString*)name :(NSString*)type {
    NSString* resourceName = [NSString stringWithFormat:@"iqv.bundle/%@", name];
    NSString *path = [[NSBundle bundleForClass:[self class]] pathForResource:resourceName ofType:type];
    if (!path) {
        resourceName = name;
    }
    return resourceName;
}

@end
