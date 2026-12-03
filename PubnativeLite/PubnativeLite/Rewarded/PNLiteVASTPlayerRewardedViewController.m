// 
// HyBid SDK License
//
// https://github.com/pubnative/pubnative-hybid-ios-sdk/blob/main/LICENSE
//

#import "PNLiteVASTPlayerRewardedViewController.h"
#import "PNLiteVASTPlayerViewController.h"
#import "HyBidRewardedPresenter+Internal.h"
#import "HyBidVideoAdCacheItem.h"
#import "HyBidSKAdNetworkParameter.h"

@interface PNLiteVASTPlayerRewardedViewController () <PNLiteVASTPlayerViewControllerDelegate>

@property (weak, nonatomic) IBOutlet UIView *playerContainer;
@property (nonatomic, strong) PNLiteVASTPlayerViewController *player;
@property (nonatomic, strong) HyBidRewardedPresenter *presenter;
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

@implementation PNLiteVASTPlayerRewardedViewController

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
    self = [super initWithNibName:[self nameForResource:@"PNLiteVASTPlayerRewardedViewController": @"nib"] bundle:currentBundle];
    self.view = [currentBundle loadNibNamed:[self nameForResource:@"PNLiteVASTPlayerRewardedViewController":@"nib"]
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
        // The app removed the ad without its close button, so the ad only learns about it here, without a reward (VMI-1825 for MRAID)
        if ([self.presenter.delegate respondsToSelector:@selector(rewardedPresenterDidDismissWithoutReward:)]) {
            [(id<HyBidRewardedPresenterInternalDelegate>)self.presenter.delegate rewardedPresenterDidDismissWithoutReward:self.presenter];
        } else {
            [self.presenter.delegate rewardedPresenterDidDismiss:self.presenter];
        }
    }
}

// The app presents its own screens (consent, login, in-app message) on the view controller on top, which is this one
- (void)presentViewController:(UIViewController *)viewControllerToPresent animated:(BOOL)flag completion:(void (^)(void))completion {
    void (^completionForPlayer)(void) = [self.player hostViewController:self willPresentViewController:viewControllerToPresent completion:completion];
    [super presentViewController:viewControllerToPresent animated:flag completion:completionForPlayer ?: completion];
    [self.player hostViewController:self didAskToPresentViewController:viewControllerToPresent];
}

- (void)loadFullScreenPlayerWithPresenter:(HyBidRewardedPresenter *)rewardedPresenter withAd:(HyBidAd *)ad {
    self.presenter = rewardedPresenter;
    self.presenter.customCTADelegate = self.player.customCTADelegate;
    self.presenter.skOverlayDelegate = self.player.skOverlayDelegate;
    self.adModel = ad;
    self.player = [[PNLiteVASTPlayerViewController alloc] initPlayerWithAdModel:self.adModel withAdFormat:HyBidAdFormatRewarded];
    self.player.delegate = self;
    self.player.closeOnFinish = self.closeOnFinish;
    self.videoAdCacheItem = [self.player loadAdModel];
}

#pragma mark PNLiteVASTPlayerViewControllerDelegate

- (void)vastPlayerDidFinishLoading:(PNLiteVASTPlayerViewController *)vastPlayer {
    self.player = vastPlayer;
    [self.player embedInParentViewController:self containerView:self.playerContainer];
    self.presenter.customCTADelegate = self.player.customCTADelegate;
    self.presenter.skOverlayDelegate = self.player.skOverlayDelegate;
    [self.presenter.delegate rewardedPresenterDidLoad:self.presenter viewController:self];
}

- (void)vastPlayer:(PNLiteVASTPlayerViewController *)vastPlayer didFailLoadingWithError:(NSError *)error {
    [self.presenter.delegate rewardedPresenter:self.presenter didFailWithError:error];
}

- (void)vastPlayerDidStartPlaying:(PNLiteVASTPlayerViewController *)vastPlayer {
    [self.presenter.delegate rewardedPresenterDidShow:self.presenter];
}

- (void)vastPlayerDidPause:(PNLiteVASTPlayerViewController *)vastPlayer {
    
}

- (void)vastPlayerDidComplete:(PNLiteVASTPlayerViewController *)vastPlayer {
    // With close on finish the player closes the ad right after this, through vastPlayerDidClose. That close waits
    // while an SKOverlay opens, so the ad must not leave the screen here (VMI-1930)
    [self.presenter.delegate rewardedPresenterDidFinish:self.presenter];
}

- (void)vastPlayerDidOpenOffer:(PNLiteVASTPlayerViewController *)vastPlayer {
    [self.presenter.delegate rewardedPresenterDidClick:self.presenter];
    [self.presenter.delegate rewardedPresenterDidDisappear:self.presenter];
}

- (void)vastPlayerDidShowSKOverlayWithClickType:(HyBidSKOverlayAutomaticCLickType)clickType {
    [self.presenter.delegate rewardedPresenterDidSKOverlayAutomaticClick:self.presenter clickType:clickType];
}

- (void)vastPlayerDidShowStorekitWithClickType:(HyBidStorekitAutomaticClickType)clickType {
    [self.presenter.delegate rewardedPresenterDidStorekitAutomaticClick:self.presenter clickType:clickType];
}

- (void)vastPlayerDidShowAutoStorekit {
    [self.presenter.delegate rewardedPresenterDidClick:self.presenter];
}

- (void)vastPlayerDidClose:(PNLiteVASTPlayerViewController *)vastPlayer {
    self.isClosingFromAd = YES;
    [self.presenter hideFromViewController:self];
    [self.presenter.delegate rewardedPresenterDidDismiss:self.presenter];
}

- (void)vastPlayerDidCloseOffer:(PNLiteVASTPlayerViewController *)vastPlayer {
    [self.presenter.delegate rewardedPresenterDidAppear:self.presenter];
}

- (void)vastPlayerWillShowEndCard:(PNLiteVASTPlayerViewController *)vastPlayer
                  isCustomEndCard:(BOOL)isCustomEndCard
                skOverlayDelegate:(id<HyBidSKOverlayDelegate>)skOverlayDelegate
                customCTADelegate:(id<HyBidCustomCTAViewDelegate>)customCTADelegate {
    if (self.presenter.delegate && [self.presenter.delegate respondsToSelector:@selector(rewardedPresenteWillPresentEndCard:skOverlayDelegate:customCTADelegate:)]) {
        [self.presenter.delegate rewardedPresenteWillPresentEndCard:self.presenter
                                                  skOverlayDelegate:skOverlayDelegate
                                                  customCTADelegate:customCTADelegate];
    }
    
    self.skAdModel = self.adModel.isUsingOpenRTB ? self.adModel.getOpenRTBSkAdNetworkModel : self.adModel.getSkAdNetworkModel;
    if ([self.skAdModel.productParameters objectForKey:HyBidSKAdNetworkParameter.endcardDelay] != [NSNull null] && [self.skAdModel.productParameters objectForKey:HyBidSKAdNetworkParameter.endcardDelay] && [[self.skAdModel.productParameters objectForKey:HyBidSKAdNetworkParameter.endcardDelay] intValue] == -1) {
        if (self.presenter.delegate && [self.presenter.delegate respondsToSelector:@selector(rewardedPresenterDismissesSKOverlay:)]) {
            [self.presenter.delegate rewardedPresenterDismissesSKOverlay:self.presenter];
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
    if (self.presenter.delegate && [self.presenter.delegate respondsToSelector:@selector(rewardedPresenterDismissesCustomCTA:)] && endcard.isCustomEndCard) {
        [self.presenter.delegate rewardedPresenterDismissesCustomCTA:self.presenter];
    }
    if (self.presenter.delegate && [self.presenter.delegate respondsToSelector:@selector(rewardedPresenterDidPresentCustomEndCard:)] && endcard.isCustomEndCard) {
        [self.presenter.delegate rewardedPresenterDidPresentCustomEndCard:self.presenter];
    }
}

- (void)vastPlayerDidShowCustomCTA {
    if (self.presenter.delegate && [self.presenter.delegate respondsToSelector:@selector(rewardedPresenterDidPresentsCustomCTA)]) {
        [self.presenter.delegate rewardedPresenterDidPresentsCustomCTA];
    }
}

- (void)vastPlayerDidClickCustomCTAOnEndCard:(BOOL)onEndCard {
    if (self.presenter.delegate && [self.presenter.delegate respondsToSelector:@selector(rewardedPresenterDidClickCustomCTAOnEndCard:)]) {
        [self.presenter.delegate rewardedPresenterDidClickCustomCTAOnEndCard:onEndCard];
    }
}

- (void)vastPlayerDidReplay {
    if (self.presenter.delegate && [self.presenter.delegate respondsToSelector:@selector(rewardedPresenterDidReplay:viewController:)]) {
        [self.presenter.delegate rewardedPresenterDidReplay:self.presenter viewController:self];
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
