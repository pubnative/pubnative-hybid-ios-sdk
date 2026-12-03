//
// HyBid SDK License
//
// https://github.com/pubnative/pubnative-hybid-ios-sdk/blob/main/LICENSE
//

#import <objc/runtime.h>
#import <objc/message.h>
#import <XCTest/XCTest.h>
#import <OCMockito/OCMockito.h>
#import <OCHamcrest/OCHamcrest.h>
#import "PNLiteVASTPlayerViewController.h"
#import "HyBidSkipOverlay.h"
#import "HyBidSKOverlayPresentationObserver.h"
#import "HyBidCloseButton.h"
#import "PNLiteVASTPlayerInterstitialViewController.h"
#import "PNLiteVASTPlayerRewardedViewController.h"
#import "HyBidInterstitialPresenter.h"
#import "HyBidRewardedPresenter.h"
#import "HyBidEndCardView.h"
#import "HyBidEndCardView+Testing.h"
#import "HyBidMRAIDView.h"
#import "HyBidAd.h"
#import "HyBidAdModel.h"
#if __has_include(<HyBid/HyBid-Swift.h>)
    #import <HyBid/HyBid-Swift.h>
#else
    #import "HyBid-Swift.h"
#endif

// The X is drawn when it is not hidden and not masked out. During an SKOverlay presentation it is not drawn,
// but it still takes the tap, so a tap where it is does not reach the ad under it (VMI-1930)
static BOOL HyBidIsDrawn(UIView *view) { return !view.hidden && view.layer.mask == nil && view.alpha > 0.01; }

// A tap on a control. The hostless test runner has no UIApplication, so UIControl's own sendAction:to:forEvent:
// delivers nothing. For this one tap it hands the action straight to the target, as UIApplication would,
// so the control's own sendAction:to:forEvent: still runs first, as for a real touch.
static void HyBidTapControl(UIControl *control) {
    Method send = class_getInstanceMethod([UIControl class], @selector(sendAction:to:forEvent:));
    IMP original = method_getImplementation(send);
    IMP deliver = imp_implementationWithBlock(^(UIControl *sender, SEL action, id target, UIEvent *event) {
        ((void (*)(id, SEL, id))objc_msgSend)(target, action, sender);
    });
    method_setImplementation(send, deliver);
    for (id target in control.allTargets) {
        for (NSString *action in [control actionsForTarget:target forControlEvent:UIControlEventTouchUpInside]) {
            [control sendAction:NSSelectorFromString(action) to:target forEvent:nil];
        }
    }
    method_setImplementation(send, original);
    imp_removeBlock(deliver);
}

// The player keeps its close button in a global, so each test starts and ends without one
extern HyBidCloseButton *closeButton;

@interface PNLiteVASTPlayerViewController (SKOverlayTesting)
- (void)addCloseButton;
- (void)hideUserInterfaceVideoElementsWith:(HyBidAd *)ad hideByDefault:(BOOL)hideByDefault isOnClick:(BOOL)onClick;
- (void)invokeDidClose;
- (void)invokeDidComplete;
- (void)triggerAutoStorekitPage;
- (void)triggerClickFlowWith:(NSDictionary *)trackersDictionary;
- (void)invokeDidClickCustomCTAOnEndCard:(BOOL)onEndCard;
- (void)trackClickWithAAKCustomClickAd:(HyBidAdAttributionCustomClickAdsWrapper *)aakCustomClickAd;
@end

// A player whose click has trackers without VAST data, so a click reaches the custom marketplace branch
@interface HyBidClickTrackersTestPlayer : PNLiteVASTPlayerViewController
@end

@implementation HyBidClickTrackersTestPlayer
- (NSDictionary *)gettingTrackingAndThroughClickURL { return @{@"throughClickURL": @"https://example.com/offer"}; }
@end

@interface PNLiteVASTPlayerInterstitialViewController (SKOverlayTesting)
- (void)vastPlayerDidComplete:(PNLiteVASTPlayerViewController *)vastPlayer;
@end

@interface PNLiteVASTPlayerRewardedViewController (SKOverlayTesting)
- (void)vastPlayerDidComplete:(PNLiteVASTPlayerViewController *)vastPlayer;
@end

@interface HyBidSkipOverlay (SKOverlayTesting)
- (void)addCloseOverlayButton;
@end

// A host the app is dismissing, as UIKit reports it in viewDidDisappear
@interface PNLiteVASTPlayerSKOverlayTestsDismissedHost : UIViewController
@end

@implementation PNLiteVASTPlayerSKOverlayTestsDismissedHost
- (BOOL)isBeingDismissed { return YES; }
@end

// StoreKit cannot cancel an SKOverlay presentation it accepted, so the video's X waits for StoreKit's answer (VMI-1930)
@interface PNLiteVASTPlayerSKOverlayTests : XCTestCase
@end

@implementation PNLiteVASTPlayerSKOverlayTests

- (void)setUp {
    [super setUp];
    closeButton = nil;
}

- (void)tearDown {
    [closeButton removeFromSuperview];
    closeButton = nil;
    [super tearDown];
}

- (HyBidSkipOverlay *)addCountdownToPlayer:(PNLiteVASTPlayerViewController *)player {
    HyBidSkipOverlay *countdown = [[HyBidSkipOverlay alloc] initWithSkipOffset:5 withCountdownStyle:HyBidCountdownSimple withContentInfoPositionTopLeft:NO withShouldShowSkipButton:NO ad:nil];
    [player.view addSubview:countdown];
    [player setValue:countdown forKey:@"skipOverlay"];
    return countdown;
}

- (void)tellPlayer:(PNLiteVASTPlayerViewController *)player skOverlayPresentationIsInFlight:(BOOL)isInFlight {
    XCTAssertTrue([player respondsToSelector:@selector(skOverlayPresentationInFlightDidChange:)],
                  @"The VAST player must follow the SKOverlay presentation to hide its close button");
    if ([player respondsToSelector:@selector(skOverlayPresentationInFlightDidChange:)]) {
        [(id<HyBidSKOverlayPresentationObserver>)player skOverlayPresentationInFlightDidChange:isInFlight];
    }
}

- (void)test_skOverlayInFlight_hidesCountdown {
    PNLiteVASTPlayerViewController *player = [[PNLiteVASTPlayerViewController alloc] init];
    HyBidSkipOverlay *countdown = [self addCountdownToPlayer:player];

    [self tellPlayer:player skOverlayPresentationIsInFlight:YES];

    XCTAssertFalse(HyBidIsDrawn(countdown), @"A tap on the X during the presentation would leave the overlay over the app");
}

- (void)test_skOverlayNoLongerInFlight_showsCountdownAgain {
    PNLiteVASTPlayerViewController *player = [[PNLiteVASTPlayerViewController alloc] init];
    HyBidSkipOverlay *countdown = [self addCountdownToPlayer:player];
    [self tellPlayer:player skOverlayPresentationIsInFlight:YES];

    [self tellPlayer:player skOverlayPresentationIsInFlight:NO];

    XCTAssertTrue(HyBidIsDrawn(countdown), @"The X must come back once StoreKit answered");
}

- (void)test_skOverlayNoLongerInFlight_keepsHiddenCountdownHidden {
    PNLiteVASTPlayerViewController *player = [[PNLiteVASTPlayerViewController alloc] init];
    HyBidSkipOverlay *countdown = [self addCountdownToPlayer:player];
    // A brand ad can hide its video controls
    [countdown setHidden:YES];
    [self tellPlayer:player skOverlayPresentationIsInFlight:YES];

    [self tellPlayer:player skOverlayPresentationIsInFlight:NO];

    XCTAssertTrue(countdown.hidden, @"The end of the presentation must not show controls the ad hid");
}

- (void)test_skOverlayInFlight_hidesCloseButtonOnScreen {
    PNLiteVASTPlayerViewController *player = [[PNLiteVASTPlayerViewController alloc] init];
    [player addCloseButton];
    XCTAssertTrue([closeButton isDescendantOfView:player.view], @"precondition: the close button is on screen");

    [self tellPlayer:player skOverlayPresentationIsInFlight:YES];

    XCTAssertFalse(HyBidIsDrawn(closeButton), @"A tap on the X during the presentation would leave the overlay over the app");
}


- (void)test_skOverlayInFlight_closeButtonAddedDuringPresentation_isHidden {
    PNLiteVASTPlayerViewController *player = [[PNLiteVASTPlayerViewController alloc] init];
    [self tellPlayer:player skOverlayPresentationIsInFlight:YES];

    [player addCloseButton];

    XCTAssertTrue([closeButton isDescendantOfView:player.view], @"precondition: the close button is added");
    XCTAssertFalse(HyBidIsDrawn(closeButton), @"An X added during the presentation could close the ad under the overlay");
}


- (void)test_skOverlayInFlight_videoControlsShown_keepsCountdownHidden {
    PNLiteVASTPlayerViewController *player = [[PNLiteVASTPlayerViewController alloc] init];
    HyBidSkipOverlay *countdown = [self addCountdownToPlayer:player];
    [self tellPlayer:player skOverlayPresentationIsInFlight:YES];

    // As when the countdown is added at the start of the video
    [player hideUserInterfaceVideoElementsWith:nil hideByDefault:NO isOnClick:NO];

    XCTAssertFalse(HyBidIsDrawn(countdown), @"A countdown shown during the presentation could turn into an X under the overlay");
}


- (PNLiteVASTPlayerViewController *)laidOutPlayer {
    PNLiteVASTPlayerViewController *player = [[PNLiteVASTPlayerViewController alloc] init];
    player.view.frame = CGRectMake(0, 0, 390, 844);
    return player;
}

- (CGPoint)centerOf:(UIView *)view inView:(UIView *)root {
    [root layoutIfNeeded];
    return [view convertPoint:CGPointMake(CGRectGetMidX(view.bounds), CGRectGetMidY(view.bounds)) toView:root];
}

- (void)test_skOverlayInFlight_tapOnX_staysOnTheX {
    PNLiteVASTPlayerViewController *player = [self laidOutPlayer];
    [player addCloseButton];
    [self tellPlayer:player skOverlayPresentationIsInFlight:YES];

    UIView *tapped = [player.view hitTest:[self centerOf:closeButton inView:player.view] withEvent:nil];

    XCTAssertEqual(tapped, closeButton, @"A tap where the X is would reach the video and open the offer");
}

- (void)test_skOverlayInFlight_tapOnX_closesNothing {
    PNLiteVASTPlayerViewController *player = [self laidOutPlayer];
    NSObject<PNLiteVASTPlayerViewControllerDelegate> *delegate = mockProtocol(@protocol(PNLiteVASTPlayerViewControllerDelegate));
    player.delegate = delegate;
    [player addCloseButton];
    [self tellPlayer:player skOverlayPresentationIsInFlight:YES];

    HyBidTapControl((UIControl *)closeButton);
    [self tellPlayer:player skOverlayPresentationIsInFlight:NO];

    [verifyCount(delegate, never()) vastPlayerDidClose:player];
}

- (void)test_skOverlayNoLongerInFlight_tapOnX_closes {
    PNLiteVASTPlayerViewController *player = [self laidOutPlayer];
    NSObject<PNLiteVASTPlayerViewControllerDelegate> *delegate = mockProtocol(@protocol(PNLiteVASTPlayerViewControllerDelegate));
    player.delegate = delegate;
    [player addCloseButton];
    [self tellPlayer:player skOverlayPresentationIsInFlight:YES];
    [self tellPlayer:player skOverlayPresentationIsInFlight:NO];

    HyBidTapControl((UIControl *)closeButton);

    [verifyCount(delegate, times(1)) vastPlayerDidClose:player];
}

- (void)test_skOverlayInFlight_tapOnCountdownX_staysOnTheX_andSkipsNothing {
    PNLiteVASTPlayerViewController *player = [self laidOutPlayer];
    HyBidSkipOverlay *countdown = [self addCountdownToPlayer:player];
    countdown.frame = CGRectMake(20, 60, 60, 60);
    // The countdown ended and turned into the X
    [countdown addCloseOverlayButton];
    id<HyBidSkipOverlayDelegate> countdownDelegate = mockProtocol(@protocol(HyBidSkipOverlayDelegate));
    countdown.delegate = (NSObject<HyBidSkipOverlayDelegate> *)countdownDelegate;
    UIButton *x = [countdown valueForKey:@"closeButton"];
    [self tellPlayer:player skOverlayPresentationIsInFlight:YES];

    UIView *tapped = [player.view hitTest:[self centerOf:x inView:player.view] withEvent:nil];
    HyBidTapControl((UIControl *)x);

    XCTAssertEqual(tapped, x, @"A tap where the X is would reach the video and open the offer");
    [verifyCount(countdownDelegate, never()) skipButtonTapped];
}

- (void)test_skOverlayInFlight_close_waitsForStoreKit {
    PNLiteVASTPlayerViewController *player = [[PNLiteVASTPlayerViewController alloc] init];
    NSObject<PNLiteVASTPlayerViewControllerDelegate> *delegate = mockProtocol(@protocol(PNLiteVASTPlayerViewControllerDelegate));
    player.delegate = delegate;
    [self tellPlayer:player skOverlayPresentationIsInFlight:YES];

    [player invokeDidClose];

    [verifyCount(delegate, never()) vastPlayerDidClose:player];
}


- (void)test_skOverlayNoLongerInFlight_runsHeldClose {
    PNLiteVASTPlayerViewController *player = [[PNLiteVASTPlayerViewController alloc] init];
    NSObject<PNLiteVASTPlayerViewControllerDelegate> *delegate = mockProtocol(@protocol(PNLiteVASTPlayerViewControllerDelegate));
    player.delegate = delegate;
    [self tellPlayer:player skOverlayPresentationIsInFlight:YES];
    [player invokeDidClose];

    [self tellPlayer:player skOverlayPresentationIsInFlight:NO];

    [verifyCount(delegate, times(1)) vastPlayerDidClose:player];
}


- (void)test_skOverlayNoLongerInFlight_afterAppDismissedHost_dropsHeldClose {
    PNLiteVASTPlayerViewController *player = [[PNLiteVASTPlayerViewController alloc] init];
    NSObject<PNLiteVASTPlayerViewControllerDelegate> *delegate = mockProtocol(@protocol(PNLiteVASTPlayerViewControllerDelegate));
    player.delegate = delegate;
    [self tellPlayer:player skOverlayPresentationIsInFlight:YES];
    [player invokeDidClose];
    // The host already told the publisher about this dismiss
    PNLiteVASTPlayerSKOverlayTestsDismissedHost *host = [[PNLiteVASTPlayerSKOverlayTestsDismissedHost alloc] init];
    [player hostViewControllerDidDisappear:host];

    [self tellPlayer:player skOverlayPresentationIsInFlight:NO];

    [verifyCount(delegate, never()) vastPlayerDidClose:player];
}

- (PNLiteVASTPlayerViewController *)playerWithHeldCloseAndDelegate:(NSObject<PNLiteVASTPlayerViewControllerDelegate> *)delegate {
    PNLiteVASTPlayerViewController *player = [[PNLiteVASTPlayerViewController alloc] init];
    player.delegate = delegate;
    [self tellPlayer:player skOverlayPresentationIsInFlight:YES];
    [player invokeDidClose];
    XCTAssertTrue([[player valueForKey:@"isCloseHeldForSKOverlayPresentation"] boolValue], @"precondition: the close waits for StoreKit");
    return player;
}

- (void)test_noCloseHeld_autoStoreKitPage_readsStoreKitParameters {
    PNLiteVASTPlayerViewController *player = [[PNLiteVASTPlayerViewController alloc] init];
    HyBidAd *ad = mock([HyBidAd class]);
    [player setValue:ad forKey:@"ad"];

    [player triggerAutoStorekitPage];

    [verifyCount(ad, times(1)) getSkAdNetworkModel];
}

// The close waits for StoreKit (VMI-1930), so the SDK's own App Store page must not open
- (void)test_closeHeld_autoStoreKitPage_presentsNothing {
    NSObject<PNLiteVASTPlayerViewControllerDelegate> *delegate = mockProtocol(@protocol(PNLiteVASTPlayerViewControllerDelegate));
    PNLiteVASTPlayerViewController *player = [self playerWithHeldCloseAndDelegate:delegate];
    HyBidAd *ad = mock([HyBidAd class]);
    [player setValue:ad forKey:@"ad"];

    [player triggerAutoStorekitPage];

    // The StoreKit parameters are read first on the way to presenting, so not reading them means nothing was presented
    [verifyCount(ad, never()) getSkAdNetworkModel];
    [verifyCount(ad, never()) getOpenRTBSkAdNetworkModel];
}

- (void)test_noCloseHeld_videoClick_opensOffer {
    NSObject<PNLiteVASTPlayerViewControllerDelegate> *delegate = mockProtocol(@protocol(PNLiteVASTPlayerViewControllerDelegate));
    PNLiteVASTPlayerViewController *player = [[PNLiteVASTPlayerViewController alloc] init];
    player.delegate = delegate;

    [player triggerClickFlowWith:@{@"throughClickURL": @"https://example.com/offer"}];

    [verifyCount(delegate, times(1)) vastPlayerDidOpenOffer:player];
}

- (void)test_closeHeld_videoClick_opensNothing {
    NSObject<PNLiteVASTPlayerViewControllerDelegate> *delegate = mockProtocol(@protocol(PNLiteVASTPlayerViewControllerDelegate));
    PNLiteVASTPlayerViewController *player = [self playerWithHeldCloseAndDelegate:delegate];

    [player triggerClickFlowWith:@{@"throughClickURL": @"https://example.com/offer"}];

    [verifyCount(delegate, never()) vastPlayerDidOpenOffer:player];
}

- (void)test_closeHeld_customCTAClick_opensNothing {
    NSObject<PNLiteVASTPlayerViewControllerDelegate> *delegate = mockProtocol(@protocol(PNLiteVASTPlayerViewControllerDelegate));
    PNLiteVASTPlayerViewController *player = [self playerWithHeldCloseAndDelegate:delegate];

    [player invokeDidClickCustomCTAOnEndCard:NO];

    [verifyCount(delegate, never()) vastPlayerDidClickCustomCTAOnEndCard:NO];
    [verifyCount(delegate, never()) vastPlayerDidOpenOffer:player];
}

// Close on finish: the video ended, and the player's close takes the ad off the screen, so it waits for StoreKit like any close
- (void)test_closeOnFinish_interstitialHost_videoComplete_leavesTheCloseToThePlayer {
    PNLiteVASTPlayerInterstitialViewController *host = [[PNLiteVASTPlayerInterstitialViewController alloc] init];
    HyBidInterstitialPresenter *presenter = mock([HyBidInterstitialPresenter class]);
    [host setValue:presenter forKey:@"presenter"];
    host.closeOnFinish = YES;

    [host vastPlayerDidComplete:nil];

    [verifyCount(presenter, never()) hideFromViewController:anything()];
}

- (void)test_closeOnFinish_rewardedHost_videoComplete_leavesTheCloseToThePlayer {
    PNLiteVASTPlayerRewardedViewController *host = [[PNLiteVASTPlayerRewardedViewController alloc] init];
    HyBidRewardedPresenter *presenter = mock([HyBidRewardedPresenter class]);
    [host setValue:presenter forKey:@"presenter"];
    host.closeOnFinish = YES;

    [host vastPlayerDidComplete:nil];

    [verifyCount(presenter, never()) hideFromViewController:anything()];
}

- (void)test_closeOnFinish_videoCompleteDuringPresentation_closesOnceStoreKitAnswered {
    PNLiteVASTPlayerViewController *player = [[PNLiteVASTPlayerViewController alloc] init];
    NSObject<PNLiteVASTPlayerViewControllerDelegate> *delegate = mockProtocol(@protocol(PNLiteVASTPlayerViewControllerDelegate));
    player.delegate = delegate;
    player.closeOnFinish = YES;
    [self tellPlayer:player skOverlayPresentationIsInFlight:YES];

    [player invokeDidComplete];
    [verifyCount(delegate, never()) vastPlayerDidClose:player];
    [self tellPlayer:player skOverlayPresentationIsInFlight:NO];

    [verifyCount(delegate, times(1)) vastPlayerDidClose:player];
}

// The end card on the player asked to close (an HTML end card's mraid.close()) and its close waits for StoreKit
- (HyBidEndCardView *)endCardWithHeldCloseOnPlayer:(PNLiteVASTPlayerViewController *)player {
    HyBidEndCardView *endCard = [[HyBidEndCardView alloc] initWithFrame:CGRectZero];
    [endCard setValue:[[HyBidAd alloc] initWithData:[[HyBidAdModel alloc] init] withZoneID:@"test-zone"] forKey:@"ad"];
    [endCard setValue:[[UIViewController alloc] init] forKey:@"rootViewController"];
    endCard.delegate = (id<HyBidEndCardViewDelegate>)player;
    [player setValue:endCard forKey:@"endCardView"];
    // The video ended and the end card is on top, so a host dismiss only pauses the player
    [player setValue:@YES forKey:@"isMoviePlaybackFinished"];
    [(id<HyBidEndCardViewDelegate>)player endCardViewDidDisplay];
    [self tellPlayer:player skOverlayPresentationIsInFlight:YES];
    [(id<HyBidSKOverlayPresentationObserver>)endCard skOverlayPresentationInFlightDidChange:YES];
    [(id<HyBidMRAIDViewDelegate>)endCard mraidViewDidClose:nil];
    XCTAssertTrue([[endCard valueForKey:@"isCloseHeldForSKOverlayPresentation"] boolValue], @"precondition: the end card's close waits for StoreKit");
    return endCard;
}

- (void)tellPlayer:(PNLiteVASTPlayerViewController *)player andEndCard:(HyBidEndCardView *)endCard skOverlayPresentationIsInFlight:(BOOL)isInFlight {
    [self tellPlayer:player skOverlayPresentationIsInFlight:isInFlight];
    [(id<HyBidSKOverlayPresentationObserver>)endCard skOverlayPresentationInFlightDidChange:isInFlight];
}

- (void)test_skOverlayNoLongerInFlight_runsEndCardHeldClose {
    PNLiteVASTPlayerViewController *player = [[PNLiteVASTPlayerViewController alloc] init];
    NSObject<PNLiteVASTPlayerViewControllerDelegate> *delegate = mockProtocol(@protocol(PNLiteVASTPlayerViewControllerDelegate));
    player.delegate = delegate;
    HyBidEndCardView *endCard = [self endCardWithHeldCloseOnPlayer:player];

    [self tellPlayer:player andEndCard:endCard skOverlayPresentationIsInFlight:NO];

    [verifyCount(delegate, times(1)) vastPlayerDidClose:player];
}

- (void)test_skOverlayNoLongerInFlight_afterAppDismissedHost_dropsEndCardHeldClose {
    PNLiteVASTPlayerViewController *player = [[PNLiteVASTPlayerViewController alloc] init];
    NSObject<PNLiteVASTPlayerViewControllerDelegate> *delegate = mockProtocol(@protocol(PNLiteVASTPlayerViewControllerDelegate));
    player.delegate = delegate;
    HyBidEndCardView *endCard = [self endCardWithHeldCloseOnPlayer:player];
    // The host already told the publisher about this dismiss
    [player hostViewControllerDidDisappear:[[PNLiteVASTPlayerSKOverlayTestsDismissedHost alloc] init]];

    [self tellPlayer:player andEndCard:endCard skOverlayPresentationIsInFlight:NO];

    [verifyCount(delegate, never()) vastPlayerDidClose:player];
}

#pragma mark - Copilot on PR 1622 (VMI-1930)

- (HyBidAdAttributionCustomClickAdsWrapper *)customMarketplace {
    HyBidAdAttributionCustomClickAdsWrapper *marketplace = mock([HyBidAdAttributionCustomClickAdsWrapper class]);
    [given([marketplace adHasCustomMarketPlace]) willReturnBool:YES];
    return marketplace;
}

- (void)test_noCloseHeld_customMarketplaceClick_asksTheMarketplace {
    HyBidClickTrackersTestPlayer *player = [[HyBidClickTrackersTestPlayer alloc] init];
    HyBidAdAttributionCustomClickAdsWrapper *marketplace = [self customMarketplace];

    [player trackClickWithAAKCustomClickAd:marketplace];

    [verifyCount(marketplace, times(1)) handlingCustomMarketPlaceWithCompletion:anything()];
}

// The ad is closing once StoreKit answers, so a click must not open the custom marketplace
- (void)test_closeHeld_customMarketplaceClick_opensNothing {
    HyBidClickTrackersTestPlayer *player = [[HyBidClickTrackersTestPlayer alloc] init];
    [self tellPlayer:player skOverlayPresentationIsInFlight:YES];
    [player invokeDidClose];
    XCTAssertTrue([[player valueForKey:@"isCloseHeldForSKOverlayPresentation"] boolValue], @"precondition: the close waits for StoreKit");
    HyBidAdAttributionCustomClickAdsWrapper *marketplace = [self customMarketplace];

    [player trackClickWithAAKCustomClickAd:marketplace];

    [verifyCount(marketplace, never()) handlingCustomMarketPlaceWithCompletion:anything()];
}

// The X is shared by all players, and a dismissed player can still hear from its overlay after the next ad shows its X
- (void)test_lateInFlightEndOfAnotherPlayer_keepsThisPlayersXHidden {
    PNLiteVASTPlayerViewController *oldPlayer = [self laidOutPlayer];
    [self tellPlayer:oldPlayer skOverlayPresentationIsInFlight:YES];
    closeButton = nil;
    PNLiteVASTPlayerViewController *player = [self laidOutPlayer];
    [player addCloseButton];
    [self tellPlayer:player skOverlayPresentationIsInFlight:YES];

    [self tellPlayer:oldPlayer skOverlayPresentationIsInFlight:NO];

    XCTAssertFalse(HyBidIsDrawn(closeButton), @"Another player's late answer must not bring this player's X back during its opening");
}

// A new player clears the shared X, for example when the app loads the next ad while this one shows
- (void)test_skOverlayInFlight_afterAnotherPlayerClearedTheSharedButton_hidesCloseButton {
    PNLiteVASTPlayerViewController *player = [self laidOutPlayer];
    [player addCloseButton];
    HyBidCloseButton *x = closeButton;
    closeButton = nil;

    [self tellPlayer:player skOverlayPresentationIsInFlight:YES];

    XCTAssertFalse(HyBidIsDrawn(x), @"This player's X must not be drawn during the opening");
    [x removeFromSuperview];
}

@end
