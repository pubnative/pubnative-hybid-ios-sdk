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
#import "HyBidMRAIDView.h"
#import "HyBidEndCardView.h"
#import "HyBidEndCardView+Testing.h"
#import "HyBidAd.h"
#import "HyBidAdModel.h"
#import "HyBidSKOverlayPresentationObserver.h"
#import "HyBidSkipOverlay.h"
#import "HyBidMRAIDServiceDelegate.h"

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

// StoreKit cannot cancel an SKOverlay presentation it accepted, so the end card's X waits for StoreKit's answer (VMI-1930)
@interface HyBidEndCardView (SKOverlayAutoStoreKitTesting)
- (void)triggerShowStorekitPage;
@end

@interface HyBidEndCardViewSKOverlayTests : XCTestCase
@property (nonatomic, strong) HyBidEndCardView *endCardView;
@property (nonatomic, strong) UIViewController *rootViewController;
@end

@implementation HyBidEndCardViewSKOverlayTests

- (void)setUp {
    [super setUp];
    self.rootViewController = [[UIViewController alloc] init];
    self.endCardView = [[HyBidEndCardView alloc] initWithFrame:CGRectZero];
    [self.endCardView setValue:[[HyBidAd alloc] initWithData:[[HyBidAdModel alloc] init] withZoneID:@"test-zone"] forKey:@"ad"];
    [self.endCardView setValue:self.rootViewController forKey:@"rootViewController"];
}

- (void)drainMainQueue {
    XCTestExpectation *drained = [self expectationWithDescription:@"main queue drained"];
    dispatch_async(dispatch_get_main_queue(), ^{ [drained fulfill]; });
    [self waitForExpectations:@[drained] timeout:5];
}

- (UIView *)closeButton {
    return [self.endCardView valueForKey:@"closeButton"];
}

- (void)tellEndCardSKOverlayPresentationIsInFlight:(BOOL)isInFlight {
    XCTAssertTrue([self.endCardView respondsToSelector:@selector(skOverlayPresentationInFlightDidChange:)],
                  @"The end card must follow the SKOverlay presentation to hide its close button");
    if ([self.endCardView respondsToSelector:@selector(skOverlayPresentationInFlightDidChange:)]) {
        [(id<HyBidSKOverlayPresentationObserver>)self.endCardView skOverlayPresentationInFlightDidChange:isInFlight];
    }
}

- (void)test_skOverlayInFlight_hidesCloseButtonOnScreen {
    [self.endCardView addCloseButton];
    [self drainMainQueue];
    XCTAssertTrue([[self closeButton] isDescendantOfView:self.rootViewController.view], @"precondition: the close button is on screen");

    [self tellEndCardSKOverlayPresentationIsInFlight:YES];

    XCTAssertFalse(HyBidIsDrawn([self closeButton]), @"A tap on the X during the presentation would leave the overlay over the app");
}

- (void)test_skOverlayNoLongerInFlight_showsCloseButtonAgain {
    [self.endCardView addCloseButton];
    [self drainMainQueue];
    [self tellEndCardSKOverlayPresentationIsInFlight:YES];

    [self tellEndCardSKOverlayPresentationIsInFlight:NO];

    XCTAssertTrue(HyBidIsDrawn([self closeButton]), @"The X must come back once StoreKit answered");
}


- (void)test_skOverlayInFlight_closeButtonAddedDuringPresentation_isHidden {
    [self tellEndCardSKOverlayPresentationIsInFlight:YES];

    [self.endCardView addCloseButton];
    [self drainMainQueue];

    XCTAssertTrue([[self closeButton] isDescendantOfView:self.rootViewController.view], @"precondition: the close button is added");
    XCTAssertFalse(HyBidIsDrawn([self closeButton]), @"An X added during the presentation could close the ad under the overlay");
}


- (CGPoint)centerOfCloseButtonInRootView {
    UIView *root = self.rootViewController.view;
    root.frame = CGRectMake(0, 0, 390, 844);
    [root layoutIfNeeded];
    UIView *x = [self closeButton];
    return [x convertPoint:CGPointMake(CGRectGetMidX(x.bounds), CGRectGetMidY(x.bounds)) toView:root];
}

- (void)test_skOverlayInFlight_tapOnX_staysOnTheX {
    [self.endCardView addCloseButton];
    [self drainMainQueue];
    [self tellEndCardSKOverlayPresentationIsInFlight:YES];

    UIView *tapped = [self.rootViewController.view hitTest:[self centerOfCloseButtonInRootView] withEvent:nil];

    XCTAssertEqual(tapped, [self closeButton], @"A tap where the X is would reach the end card and count a click");
}

- (void)test_skOverlayInFlight_tapOnX_closesNothing {
    id<HyBidEndCardViewDelegate> delegate = mockProtocol(@protocol(HyBidEndCardViewDelegate));
    [given([(NSObject *)delegate respondsToSelector:@selector(endCardViewWillClose)]) willReturnBool:YES];
    self.endCardView.delegate = delegate;
    [self.endCardView addCloseButton];
    [self drainMainQueue];
    [self tellEndCardSKOverlayPresentationIsInFlight:YES];

    HyBidTapControl((UIControl *)[self closeButton]);
    [self tellEndCardSKOverlayPresentationIsInFlight:NO];

    [verifyCount(delegate, never()) endCardViewWillClose];
}

- (void)test_skOverlayNoLongerInFlight_tapOnX_closes {
    id<HyBidEndCardViewDelegate> delegate = mockProtocol(@protocol(HyBidEndCardViewDelegate));
    [given([(NSObject *)delegate respondsToSelector:@selector(endCardViewWillClose)]) willReturnBool:YES];
    self.endCardView.delegate = delegate;
    [self.endCardView addCloseButton];
    [self drainMainQueue];
    [self tellEndCardSKOverlayPresentationIsInFlight:YES];
    [self tellEndCardSKOverlayPresentationIsInFlight:NO];

    HyBidTapControl((UIControl *)[self closeButton]);

    [verifyCount(delegate, times(1)) endCardViewWillClose];
}

- (HyBidSkipOverlay *)addCountdownToEndCard {
    HyBidSkipOverlay *countdown = [[HyBidSkipOverlay alloc] initWithSkipOffset:5 withCountdownStyle:HyBidCountdownSimple withContentInfoPositionTopLeft:NO withShouldShowSkipButton:NO ad:nil];
    [self.endCardView addSubview:countdown];
    [self.endCardView setValue:countdown forKey:@"skipOverlay"];
    return countdown;
}

- (void)test_skOverlayInFlight_hidesCustomEndCardCountdown {
    HyBidSkipOverlay *countdown = [self addCountdownToEndCard];

    [self tellEndCardSKOverlayPresentationIsInFlight:YES];

    XCTAssertFalse(HyBidIsDrawn(countdown), @"The custom end card countdown turns into the X, so it hides during the presentation");
}


- (void)test_skOverlayInFlight_customEndCardCountdownAddedDuringPresentation_isHidden {
    HyBidEndCard *customEndCard = [[HyBidEndCard alloc] init];
    [customEndCard setIsCustomEndCard:YES];
    self.endCardView.endCard = customEndCard;
    [self.endCardView setValue:@YES forKey:@"isInterstitial"];
    [self tellEndCardSKOverlayPresentationIsInFlight:YES];

    [self.endCardView setupUI];
    [self drainMainQueue];

    HyBidSkipOverlay *countdown = [self.endCardView valueForKey:@"skipOverlay"];
    XCTAssertNotNil(countdown.superview, @"precondition: the custom end card countdown is added");
    XCTAssertFalse(HyBidIsDrawn(countdown), @"A countdown added during the presentation could turn into an X under the overlay");
}


- (void)test_skOverlayInFlight_mraidClose_waitsForStoreKit {
    id<HyBidEndCardViewDelegate> delegate = mockProtocol(@protocol(HyBidEndCardViewDelegate));
    self.endCardView.delegate = delegate;
    [self tellEndCardSKOverlayPresentationIsInFlight:YES];

    // An HTML end card closes through mraid.close()
    [(id<HyBidMRAIDViewDelegate>)self.endCardView mraidViewDidClose:nil];

    [verifyCount(delegate, never()) endCardViewWillClose];
}


- (void)test_skOverlayNoLongerInFlight_runsHeldClose {
    id<HyBidEndCardViewDelegate> delegate = mockProtocol(@protocol(HyBidEndCardViewDelegate));
    [given([(NSObject *)delegate respondsToSelector:@selector(endCardViewWillClose)]) willReturnBool:YES];
    self.endCardView.delegate = delegate;
    [self tellEndCardSKOverlayPresentationIsInFlight:YES];
    [(id<HyBidMRAIDViewDelegate>)self.endCardView mraidViewDidClose:nil];

    [self tellEndCardSKOverlayPresentationIsInFlight:NO];

    [verifyCount(delegate, times(1)) endCardViewWillClose];
}

- (id<HyBidEndCardViewDelegate>)endCardDelegateWithHeldClose:(BOOL)holdClose {
    id<HyBidEndCardViewDelegate> delegate = mockProtocol(@protocol(HyBidEndCardViewDelegate));
    self.endCardView.delegate = delegate;
    if (holdClose) {
        [self tellEndCardSKOverlayPresentationIsInFlight:YES];
        [(id<HyBidMRAIDViewDelegate>)self.endCardView mraidViewDidClose:nil];
        XCTAssertTrue([[self.endCardView valueForKey:@"isCloseHeldForSKOverlayPresentation"] boolValue], @"precondition: the close waits for StoreKit");
    }
    return delegate;
}

- (void)test_noCloseHeld_autoStoreKitPage_readsStoreKitParameters {
    HyBidAd *ad = mock([HyBidAd class]);
    [self.endCardView setValue:ad forKey:@"ad"];
    [self endCardDelegateWithHeldClose:NO];

    [self.endCardView triggerShowStorekitPage];

    [verifyCount(ad, times(1)) getSkAdNetworkModel];
}

// The end card asked to close and the close waits for StoreKit (VMI-1930), so the SDK's own App Store page must not open
- (void)test_closeHeld_autoStoreKitPage_presentsNothing {
    HyBidAd *ad = mock([HyBidAd class]);
    [self.endCardView setValue:ad forKey:@"ad"];
    [self endCardDelegateWithHeldClose:YES];

    [self.endCardView triggerShowStorekitPage];

    // The StoreKit parameters are read first on the way to presenting, so not reading them means nothing was presented
    [verifyCount(ad, never()) getSkAdNetworkModel];
    [verifyCount(ad, never()) getOpenRTBSkAdNetworkModel];
}

- (void)test_noCloseHeld_htmlEndCardLink_countsClick {
    id<HyBidEndCardViewDelegate> delegate = [self endCardDelegateWithHeldClose:NO];

    [(id<HyBidMRAIDViewDelegate>)self.endCardView mraidViewNavigate:nil withURL:[NSURL URLWithString:@"https://example.com/offer"]];

    [verifyCount(delegate, times(1)) endCardViewClicked:NO aakCustomClickAd:anything()];
}

- (void)test_closeHeld_htmlEndCardLink_countsNoClick {
    id<HyBidEndCardViewDelegate> delegate = [self endCardDelegateWithHeldClose:YES];

    [(id<HyBidMRAIDViewDelegate>)self.endCardView mraidViewNavigate:nil withURL:[NSURL URLWithString:@"https://example.com/offer"]];

    [verifyCount(delegate, never()) endCardViewClicked:NO aakCustomClickAd:anything()];
    [verifyCount(delegate, never()) endCardViewClicked:YES aakCustomClickAd:anything()];
}

- (void)test_closeHeld_htmlEndCardMRAIDOpen_countsNoClick {
    id<HyBidEndCardViewDelegate> delegate = [self endCardDelegateWithHeldClose:YES];

    [(id<HyBidMRAIDServiceDelegate>)self.endCardView mraidServiceOpenBrowserWithUrlString:@"https://example.com/offer"];

    [verifyCount(delegate, never()) endCardViewClicked:NO aakCustomClickAd:anything()];
    [verifyCount(delegate, never()) endCardViewClicked:YES aakCustomClickAd:anything()];
}

- (void)test_closeHeld_endCardTap_countsNoClick {
    id<HyBidEndCardViewDelegate> delegate = [self endCardDelegateWithHeldClose:YES];

    [self.endCardView performSelector:@selector(endCardViewClicked)];

    [verifyCount(delegate, never()) endCardViewClicked:NO aakCustomClickAd:anything()];
    [verifyCount(delegate, never()) endCardViewClicked:YES aakCustomClickAd:anything()];
}

@end
