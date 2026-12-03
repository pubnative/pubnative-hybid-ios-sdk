#import <XCTest/XCTest.h>
#import <UIKit/UIKit.h>
#import "PNLiteVASTInterstitialPresenter.h"
#import "PNLiteVASTRewardedPresenter.h"
#import "HyBidAd.h"
#import "HyBidAdModel.h"
#import "HyBidVASTPlayerPresentation.h"
#import "PNLiteVASTPlayerInterstitialViewController.h"
#import "PNLiteVASTPlayerRewardedViewController.h"
#import "PNLiteMRAIDModalViewController.h"
#import "HyBidError.h"

#if __has_include(<HyBid/HyBid-Swift.h>)
    #import <HyBid/HyBid-Swift.h>
#else
    #import "HyBid-Swift.h"
#endif

static NSString *const kSDKEventBeaconURL = @"https://sdkevent.test/rtb?eventtype=[EVENTTYPE]";
static NSString *const kSDKEventShowURL = @"https://sdkevent.test/rtb?eventtype=2";

@interface PNLiteVASTInterstitialPresenter (TestExpose)
- (void)setVastViewController:(UIViewController *)vastViewController;
@end

@interface PNLiteVASTRewardedPresenter (TestExpose)
- (void)setVastViewController:(UIViewController *)vastViewController;
@end

@interface PNLiteVASTPresentedPlayerStubViewController : UIViewController
@property (nonatomic, strong) UIViewController *stubbedPresentingViewController;
@end

@implementation PNLiteVASTPresentedPlayerStubViewController

- (UIViewController *)presentingViewController {
    return self.stubbedPresentingViewController;
}

@end

// Stands in for the coordinator of a running app transition: it keeps the completions (and the presents the host
// queued) until the test ends the transition, and is no longer reported from then on.
@interface PNLiteVASTTransitionCoordinatorStub : NSObject
@property (nonatomic, assign) BOOL ended;
// A dismissal the user drives with a gesture, and whether the user let go to cancel it.
@property (nonatomic, assign) BOOL initiallyInteractive;
@property (nonatomic, assign) BOOL cancelled;
@property (nonatomic, strong) NSMutableArray<void (^)(id<UIViewControllerTransitionCoordinatorContext>)> *completions;
- (void)endTransition;
@end

@implementation PNLiteVASTTransitionCoordinatorStub

- (instancetype)init {
    self = [super init];
    if (self) { _completions = [NSMutableArray new]; }
    return self;
}

- (BOOL)animateAlongsideTransition:(void (^)(id<UIViewControllerTransitionCoordinatorContext>))animation
                        completion:(void (^)(id<UIViewControllerTransitionCoordinatorContext>))completion {
    if (completion) { [self.completions addObject:completion]; }
    return YES;
}

- (void)endTransition {
    NSArray *completions = [self.completions copy];
    [self.completions removeAllObjects];
    self.ended = YES;
    for (void (^completion)(id<UIViewControllerTransitionCoordinatorContext>) in completions) {
        completion((id<UIViewControllerTransitionCoordinatorContext>)self);
    }
}

- (BOOL)isCancelled {
    return self.cancelled;
}

@end

@interface PNLiteVASTPresentingSpyViewController : UIViewController
@property (nonatomic, strong) PNLiteVASTTransitionCoordinatorStub *stubbedTransitionCoordinator;
@property (nonatomic, assign) BOOL refusesPresent;
@property (nonatomic, assign) BOOL defersPresent;
@property (nonatomic, assign) NSUInteger presentCount;
@property (nonatomic, weak) UIViewController *lastPresentedViewController;
@property (nonatomic, assign) BOOL stubbedBeingDismissed;
@end

@implementation PNLiteVASTPresentingSpyViewController

- (BOOL)isBeingDismissed {
    return self.stubbedBeingDismissed;
}

- (id<UIViewControllerTransitionCoordinator>)transitionCoordinator {
    PNLiteVASTTransitionCoordinatorStub *transition = self.stubbedTransitionCoordinator;
    return transition && !transition.ended ? (id<UIViewControllerTransitionCoordinator>)transition : [super transitionCoordinator];
}

- (void)presentViewController:(UIViewController *)viewControllerToPresent
                     animated:(BOOL)flag
                   completion:(void (^)(void))completion {
    self.presentCount += 1;
    self.lastPresentedViewController = viewControllerToPresent;
    // UIKit queues a present asked for during a transition and runs it when the transition ends, with no check whether
    // the view controller is already being presented.
    PNLiteVASTTransitionCoordinatorStub *transition = self.stubbedTransitionCoordinator;
    if (transition && !transition.ended) {
        __weak typeof(self) weakSelf = self;
        [transition.completions addObject:^(id<UIViewControllerTransitionCoordinatorContext> context) {
            if (weakSelf.refusesPresent) { return; }
            [weakSelf completePresentOf:viewControllerToPresent completion:completion];
        }];
        return;
    }
    // UIKit leaves presentingViewController nil and skips the completion when it refuses a present.
    if (self.refusesPresent) { return; }
    // A host that is still being presented makes UIKit accept the present but run it on a later pass,
    // so presentingViewController stays nil until then.
    if (self.defersPresent) {
        dispatch_async(dispatch_get_main_queue(), ^{
            [self completePresentOf:viewControllerToPresent completion:completion];
        });
        return;
    }
    [self completePresentOf:viewControllerToPresent completion:completion];
}

- (void)completePresentOf:(UIViewController *)viewControllerToPresent completion:(void (^)(void))completion {
    if ([viewControllerToPresent isKindOfClass:[PNLiteVASTPresentedPlayerStubViewController class]]) {
        ((PNLiteVASTPresentedPlayerStubViewController *)viewControllerToPresent).stubbedPresentingViewController = self;
    }
    if (completion) { completion(); }
}

@end

// Records the errors a VAST interstitial / rewarded presenter reports.
@interface PNLiteVASTPresenterDelegateSpy : NSObject <HyBidInterstitialPresenterDelegate, HyBidRewardedPresenterDelegate>
@property (nonatomic, strong) NSMutableArray<NSError *> *errors;
@end

@implementation PNLiteVASTPresenterDelegateSpy
- (instancetype)init { self = [super init]; if (self) { _errors = [NSMutableArray new]; } return self; }
- (void)interstitialPresenterDidLoad:(HyBidInterstitialPresenter *)interstitialPresenter {}
- (void)interstitialPresenterDidShow:(HyBidInterstitialPresenter *)interstitialPresenter {}
- (void)interstitialPresenterDidClick:(HyBidInterstitialPresenter *)interstitialPresenter {}
- (void)interstitialPresenterDidDismiss:(HyBidInterstitialPresenter *)interstitialPresenter {}
- (void)interstitialPresenter:(HyBidInterstitialPresenter *)interstitialPresenter didFailWithError:(NSError *)error { [self.errors addObject:error]; }
- (void)rewardedPresenterDidLoad:(HyBidRewardedPresenter *)rewardedPresenter {}
- (void)rewardedPresenterDidShow:(HyBidRewardedPresenter *)rewardedPresenter {}
- (void)rewardedPresenterDidClick:(HyBidRewardedPresenter *)rewardedPresenter {}
- (void)rewardedPresenterDidDismiss:(HyBidRewardedPresenter *)rewardedPresenter {}
- (void)rewardedPresenterDidFinish:(HyBidRewardedPresenter *)rewardedPresenter {}
- (void)rewardedPresenter:(HyBidRewardedPresenter *)rewardedPresenter didFailWithError:(NSError *)error { [self.errors addObject:error]; }
@end

// A screen the app shows over an ad (e.g. StoreKit opened from it): presented by that ad.
@interface PNLiteVASTPresentingSpyOverAdViewController : PNLiteVASTPresentingSpyViewController
@property (nonatomic, strong) UIViewController *stubbedPresentingViewController;
@end

@implementation PNLiteVASTPresentingSpyOverAdViewController
- (UIViewController *)presentingViewController { return self.stubbedPresentingViewController; }
@end

// An app screen that is already presenting something (an ad shown from it).
@interface PNLiteVASTPresentingSpyAlreadyPresentingViewController : PNLiteVASTPresentingSpyViewController
@property (nonatomic, strong) UIViewController *stubbedPresentedViewController;
@end

@implementation PNLiteVASTPresentingSpyAlreadyPresentingViewController
- (UIViewController *)presentedViewController { return self.stubbedPresentedViewController; }
@end

// A VAST interstitial with the screen that presented it; closing = the user closed it and it is still being dismissed.
@interface PNLiteVASTShownInterstitialStubViewController : PNLiteVASTPlayerInterstitialViewController
@property (nonatomic, strong) UIViewController *stubbedPresentingViewController;
@property (nonatomic, assign) BOOL closing;
@end

@implementation PNLiteVASTShownInterstitialStubViewController
// The ad's own init loads its nib from the bundle of the class, which is the test bundle for this subclass.
- (instancetype)init { return [super initWithNibName:nil bundle:nil]; }
- (UIViewController *)presentingViewController { return self.stubbedPresentingViewController; }
- (BOOL)isBeingDismissed { return self.closing; }
@end

// An app screen being dismissed by the app.
@interface PNLiteVASTDismissedAppScreenStubViewController : PNLiteVASTPresentingSpyViewController
@property (nonatomic, strong) UIViewController *stubbedPresentingViewController;
@end

@implementation PNLiteVASTDismissedAppScreenStubViewController
- (UIViewController *)presentingViewController { return self.stubbedPresentingViewController; }
- (BOOL)isBeingDismissed { return YES; }
@end

@interface PNLiteVASTPresenterPresentationTests : XCTestCase
@end

@implementation PNLiteVASTPresenterPresentationTests

- (void)setUp {
    [super setUp];
    [HyBidVASTTracker cleanTriggeredTrackersList];
}

- (void)tearDown {
    HyBidVASTPlayerPresentation.topViewControllerProvider = nil;
    [HyBidVASTTracker cleanTriggeredTrackersList];
    [super tearDown];
}

- (void)drainMainQueue {
    XCTestExpectation *drained = [self expectationWithDescription:@"main queue drained"];
    dispatch_async(dispatch_get_main_queue(), ^{
        [drained fulfill];
    });
    [self waitForExpectations:@[drained] timeout:30];
}

- (HyBidAd *)vastAdWithSDKEventBeacon {
    NSDictionary *adDictionary = @{
        @"assetgroupid": @15,
        @"assets": @[],
        @"beacons": @[ @{@"type": @"sdk_event", @"data": @{@"url": kSDKEventBeaconURL}} ]
    };
    HyBidAdModel *adModel = [[HyBidAdModel alloc] initWithDictionary:adDictionary];
    return [[HyBidAd alloc] initWithData:adModel withZoneID:@"1"];
}

- (BOOL)sdkEventShowWasSent {
    HyBidVASTTracker *show = [[HyBidVASTTracker alloc] initWithType:@"sdk_event" url:kSDKEventShowURL beaconName:HyBidReportingEventType.SHOW];
    return ![show shouldBeTriggered];
}

// SHOW is reported from the present completion on the main queue, but HyBidVASTEventProcessor records
// the tracker on a background queue, so keep spinning the run loop until it shows up. A SHOW that was
// sent shows up within milliseconds, so the cases that expect none only wait briefly before deciding.
- (void)assertSDKEventShowSent:(BOOL)sent {
    NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:sent ? 1.0 : 0.1];
    while (![self sdkEventShowWasSent] && deadline.timeIntervalSinceNow > 0) {
        [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.01]];
    }
    XCTAssertEqual([self sdkEventShowWasSent], sent);
}

// MARK: - VMI-1668
// A repeated show resolves the already-presented VAST player as the "top" view controller,
// so presenting it again would ask UIKit to present that player on itself and crash with
// NSInvalidArgumentException.

- (void)test_interstitialShowFromViewController_whenTargetIsTheVideoPlayerItself_doesNotPresent {
    PNLiteVASTInterstitialPresenter *presenter = [[PNLiteVASTInterstitialPresenter alloc] initWithAd:nil
                                                                                      withSkipOffset:nil
                                                                                   withCloseOnFinish:NO];
    PNLiteVASTPresentingSpyViewController *player = [PNLiteVASTPresentingSpyViewController new];
    [presenter setVastViewController:player];

    [presenter showFromViewController:player];
    [self drainMainQueue];

    XCTAssertEqual(player.presentCount, 0);
}

- (void)test_interstitialShowFromViewController_whenVideoPlayerIsAlreadyPresented_doesNotPresent {
    PNLiteVASTInterstitialPresenter *presenter = [[PNLiteVASTInterstitialPresenter alloc] initWithAd:nil
                                                                                      withSkipOffset:nil
                                                                                   withCloseOnFinish:NO];
    PNLiteVASTPresentedPlayerStubViewController *player = [PNLiteVASTPresentedPlayerStubViewController new];
    player.stubbedPresentingViewController = [UIViewController new];
    [presenter setVastViewController:player];
    PNLiteVASTPresentingSpyViewController *host = [PNLiteVASTPresentingSpyViewController new];

    [presenter showFromViewController:host];
    [self drainMainQueue];

    XCTAssertEqual(host.presentCount, 0);
}

- (void)test_interstitialShowFromViewController_whenVideoPlayerIsNotPresented_presentsOnce {
    PNLiteVASTInterstitialPresenter *presenter = [[PNLiteVASTInterstitialPresenter alloc] initWithAd:nil
                                                                                      withSkipOffset:nil
                                                                                   withCloseOnFinish:NO];
    UIViewController *player = [UIViewController new];
    [presenter setVastViewController:player];
    PNLiteVASTPresentingSpyViewController *host = [PNLiteVASTPresentingSpyViewController new];

    [presenter showFromViewController:host];
    [self drainMainQueue];

    XCTAssertEqual(host.presentCount, 1);
    XCTAssertEqualObjects(host.lastPresentedViewController, player);
}

- (void)test_rewardedShowFromViewController_whenTargetIsTheVideoPlayerItself_doesNotPresent {
    PNLiteVASTRewardedPresenter *presenter = [[PNLiteVASTRewardedPresenter alloc] initWithAd:nil
                                                                           withCloseOnFinish:NO];
    PNLiteVASTPresentingSpyViewController *player = [PNLiteVASTPresentingSpyViewController new];
    [presenter setVastViewController:player];

    [presenter showFromViewController:player];
    [self drainMainQueue];

    XCTAssertEqual(player.presentCount, 0);
}

- (void)test_rewardedShowFromViewController_whenVideoPlayerIsAlreadyPresented_doesNotPresent {
    PNLiteVASTRewardedPresenter *presenter = [[PNLiteVASTRewardedPresenter alloc] initWithAd:nil
                                                                           withCloseOnFinish:NO];
    PNLiteVASTPresentedPlayerStubViewController *player = [PNLiteVASTPresentedPlayerStubViewController new];
    player.stubbedPresentingViewController = [UIViewController new];
    [presenter setVastViewController:player];
    PNLiteVASTPresentingSpyViewController *host = [PNLiteVASTPresentingSpyViewController new];

    [presenter showFromViewController:host];
    [self drainMainQueue];

    XCTAssertEqual(host.presentCount, 0);
}

- (void)test_rewardedShowFromViewController_whenVideoPlayerIsNotPresented_presentsOnce {
    PNLiteVASTRewardedPresenter *presenter = [[PNLiteVASTRewardedPresenter alloc] initWithAd:nil
                                                                           withCloseOnFinish:NO];
    UIViewController *player = [UIViewController new];
    [presenter setVastViewController:player];
    PNLiteVASTPresentingSpyViewController *host = [PNLiteVASTPresentingSpyViewController new];

    [presenter showFromViewController:host];
    [self drainMainQueue];

    XCTAssertEqual(host.presentCount, 1);
    XCTAssertEqualObjects(host.lastPresentedViewController, player);
}

// MARK: - VMI-1827
// showFromViewController: (the path the MAX adapter uses) presented the player without
// reporting sdk_event SHOW, so iOS VAST shows never reached the reporting funnel.

- (void)test_interstitialShowFromViewController_whenPresented_sendsSDKEventShow {
    PNLiteVASTInterstitialPresenter *presenter = [[PNLiteVASTInterstitialPresenter alloc] initWithAd:[self vastAdWithSDKEventBeacon]
                                                                                      withSkipOffset:nil
                                                                                   withCloseOnFinish:NO];
    [presenter setVastViewController:[PNLiteVASTPresentedPlayerStubViewController new]];

    [presenter showFromViewController:[PNLiteVASTPresentingSpyViewController new]];

    [self assertSDKEventShowSent:YES];
}

- (void)test_interstitialShowFromViewController_whenNotPresented_doesNotSendSDKEventShow {
    PNLiteVASTInterstitialPresenter *presenter = [[PNLiteVASTInterstitialPresenter alloc] initWithAd:[self vastAdWithSDKEventBeacon]
                                                                                      withSkipOffset:nil
                                                                                   withCloseOnFinish:NO];
    PNLiteVASTPresentingSpyViewController *player = [PNLiteVASTPresentingSpyViewController new];
    [presenter setVastViewController:player];

    [presenter showFromViewController:player];

    [self assertSDKEventShowSent:NO];
}

- (void)test_interstitialShowFromViewController_whenPresentIsRefused_doesNotSendSDKEventShow {
    PNLiteVASTInterstitialPresenter *presenter = [[PNLiteVASTInterstitialPresenter alloc] initWithAd:[self vastAdWithSDKEventBeacon]
                                                                                      withSkipOffset:nil
                                                                                   withCloseOnFinish:NO];
    [presenter setVastViewController:[PNLiteVASTPresentedPlayerStubViewController new]];
    PNLiteVASTPresentingSpyViewController *host = [PNLiteVASTPresentingSpyViewController new];
    host.refusesPresent = YES;

    [presenter showFromViewController:host];

    [self assertSDKEventShowSent:NO];
    XCTAssertEqual(host.presentCount, 1);
}

- (void)test_interstitialShowFromViewController_whenPresentIsDeferred_sendsSDKEventShow {
    PNLiteVASTInterstitialPresenter *presenter = [[PNLiteVASTInterstitialPresenter alloc] initWithAd:[self vastAdWithSDKEventBeacon]
                                                                                      withSkipOffset:nil
                                                                                   withCloseOnFinish:NO];
    PNLiteVASTPresentedPlayerStubViewController *player = [PNLiteVASTPresentedPlayerStubViewController new];
    [presenter setVastViewController:player];
    PNLiteVASTPresentingSpyViewController *host = [PNLiteVASTPresentingSpyViewController new];
    host.defersPresent = YES;

    [presenter showFromViewController:host];
    [self drainMainQueue];
    XCTAssertNil(player.presentingViewController);

    [self assertSDKEventShowSent:YES];
}

- (void)test_rewardedShowFromViewController_whenPresented_sendsSDKEventShow {
    PNLiteVASTRewardedPresenter *presenter = [[PNLiteVASTRewardedPresenter alloc] initWithAd:[self vastAdWithSDKEventBeacon]
                                                                           withCloseOnFinish:NO];
    [presenter setVastViewController:[PNLiteVASTPresentedPlayerStubViewController new]];

    [presenter showFromViewController:[PNLiteVASTPresentingSpyViewController new]];

    [self assertSDKEventShowSent:YES];
}

- (void)test_rewardedShowFromViewController_whenNotPresented_doesNotSendSDKEventShow {
    PNLiteVASTRewardedPresenter *presenter = [[PNLiteVASTRewardedPresenter alloc] initWithAd:[self vastAdWithSDKEventBeacon]
                                                                           withCloseOnFinish:NO];
    PNLiteVASTPresentingSpyViewController *player = [PNLiteVASTPresentingSpyViewController new];
    [presenter setVastViewController:player];

    [presenter showFromViewController:player];

    [self assertSDKEventShowSent:NO];
}

- (void)test_rewardedShowFromViewController_whenPresentIsRefused_doesNotSendSDKEventShow {
    PNLiteVASTRewardedPresenter *presenter = [[PNLiteVASTRewardedPresenter alloc] initWithAd:[self vastAdWithSDKEventBeacon]
                                                                           withCloseOnFinish:NO];
    [presenter setVastViewController:[PNLiteVASTPresentedPlayerStubViewController new]];
    PNLiteVASTPresentingSpyViewController *host = [PNLiteVASTPresentingSpyViewController new];
    host.refusesPresent = YES;

    [presenter showFromViewController:host];

    [self assertSDKEventShowSent:NO];
    XCTAssertEqual(host.presentCount, 1);
}

- (void)test_rewardedShowFromViewController_whenPresentIsDeferred_sendsSDKEventShow {
    PNLiteVASTRewardedPresenter *presenter = [[PNLiteVASTRewardedPresenter alloc] initWithAd:[self vastAdWithSDKEventBeacon]
                                                                           withCloseOnFinish:NO];
    PNLiteVASTPresentedPlayerStubViewController *player = [PNLiteVASTPresentedPlayerStubViewController new];
    [presenter setVastViewController:player];
    PNLiteVASTPresentingSpyViewController *host = [PNLiteVASTPresentingSpyViewController new];
    host.defersPresent = YES;

    [presenter showFromViewController:host];
    [self drainMainQueue];
    XCTAssertNil(player.presentingViewController);

    [self assertSDKEventShowSent:YES];
}

- (void)test_interstitialShowFromViewController_whenVideoPlayerIsAlreadyPresented_doesNotSendSDKEventShow {
    PNLiteVASTInterstitialPresenter *presenter = [[PNLiteVASTInterstitialPresenter alloc] initWithAd:[self vastAdWithSDKEventBeacon]
                                                                                      withSkipOffset:nil
                                                                                   withCloseOnFinish:NO];
    PNLiteVASTPresentedPlayerStubViewController *player = [PNLiteVASTPresentedPlayerStubViewController new];
    player.stubbedPresentingViewController = [UIViewController new];
    [presenter setVastViewController:player];

    [presenter showFromViewController:[PNLiteVASTPresentingSpyViewController new]];

    [self assertSDKEventShowSent:NO];
}

- (void)test_rewardedShowFromViewController_whenVideoPlayerIsAlreadyPresented_doesNotSendSDKEventShow {
    PNLiteVASTRewardedPresenter *presenter = [[PNLiteVASTRewardedPresenter alloc] initWithAd:[self vastAdWithSDKEventBeacon]
                                                                           withCloseOnFinish:NO];
    PNLiteVASTPresentedPlayerStubViewController *player = [PNLiteVASTPresentedPlayerStubViewController new];
    player.stubbedPresentingViewController = [UIViewController new];
    [presenter setVastViewController:player];

    [presenter showFromViewController:[PNLiteVASTPresentingSpyViewController new]];

    [self assertSDKEventShowSent:NO];
}

// show goes through showPlayer:onTopWithAd:, which presents from the top view controller.

- (void)test_interstitialShow_whenPresentedOnTop_sendsSDKEventShow {
    PNLiteVASTInterstitialPresenter *presenter = [[PNLiteVASTInterstitialPresenter alloc] initWithAd:[self vastAdWithSDKEventBeacon]
                                                                                      withSkipOffset:nil
                                                                                   withCloseOnFinish:NO];
    PNLiteVASTPresentedPlayerStubViewController *player = [PNLiteVASTPresentedPlayerStubViewController new];
    [presenter setVastViewController:player];
    PNLiteVASTPresentingSpyViewController *top = [PNLiteVASTPresentingSpyViewController new];
    HyBidVASTPlayerPresentation.topViewControllerProvider = ^UIViewController *{ return top; };

    [presenter show];

    [self assertSDKEventShowSent:YES];
    XCTAssertEqual(top.presentCount, 1);
    XCTAssertEqualObjects(top.lastPresentedViewController, player);
}

- (void)test_interstitialShow_whenThereIsNoTopViewController_doesNotSendSDKEventShow {
    PNLiteVASTInterstitialPresenter *presenter = [[PNLiteVASTInterstitialPresenter alloc] initWithAd:[self vastAdWithSDKEventBeacon]
                                                                                      withSkipOffset:nil
                                                                                   withCloseOnFinish:NO];
    [presenter setVastViewController:[PNLiteVASTPresentedPlayerStubViewController new]];
    HyBidVASTPlayerPresentation.topViewControllerProvider = ^UIViewController *{ return nil; };

    [presenter show];

    [self assertSDKEventShowSent:NO];
}

- (void)test_rewardedShow_whenPresentedOnTop_sendsSDKEventShow {
    PNLiteVASTRewardedPresenter *presenter = [[PNLiteVASTRewardedPresenter alloc] initWithAd:[self vastAdWithSDKEventBeacon]
                                                                           withCloseOnFinish:NO];
    PNLiteVASTPresentedPlayerStubViewController *player = [PNLiteVASTPresentedPlayerStubViewController new];
    [presenter setVastViewController:player];
    PNLiteVASTPresentingSpyViewController *top = [PNLiteVASTPresentingSpyViewController new];
    HyBidVASTPlayerPresentation.topViewControllerProvider = ^UIViewController *{ return top; };

    [presenter show];

    [self assertSDKEventShowSent:YES];
    XCTAssertEqual(top.presentCount, 1);
    XCTAssertEqualObjects(top.lastPresentedViewController, player);
}

- (void)test_rewardedShow_whenThereIsNoTopViewController_doesNotSendSDKEventShow {
    PNLiteVASTRewardedPresenter *presenter = [[PNLiteVASTRewardedPresenter alloc] initWithAd:[self vastAdWithSDKEventBeacon]
                                                                           withCloseOnFinish:NO];
    [presenter setVastViewController:[PNLiteVASTPresentedPlayerStubViewController new]];
    HyBidVASTPlayerPresentation.topViewControllerProvider = ^UIViewController *{ return nil; };

    [presenter show];

    [self assertSDKEventShowSent:NO];
}

// MARK: - VMI-1982
// UIKit queues a present asked for during an app transition and runs it when the transition ends, without checking
// whether the player is already presented. A second show() during the transition queued a second present of the same
// player, and UIKit threw "already being presented" on iOS 15-17. The SDK hands the first present to UIKit, as on main,
// and ignores a second show() while that present is still queued.

- (void)test_showFromViewController_twiceDuringHostTransition_handsOnePresentToUIKit {
    PNLiteVASTPresentedPlayerStubViewController *player = [PNLiteVASTPresentedPlayerStubViewController new];
    PNLiteVASTPresentingSpyViewController *host = [PNLiteVASTPresentingSpyViewController new];
    PNLiteVASTTransitionCoordinatorStub *transition = [PNLiteVASTTransitionCoordinatorStub new];
    host.stubbedTransitionCoordinator = transition;

    [HyBidVASTPlayerPresentation showPlayer:player fromViewController:host withAd:nil];
    [self drainMainQueue];
    [HyBidVASTPlayerPresentation showPlayer:player fromViewController:host withAd:nil];
    [self drainMainQueue];
    XCTAssertEqual(host.presentCount, 1);

    [transition endTransition];
    [self drainMainQueue];

    XCTAssertEqual(host.presentCount, 1);
    XCTAssertEqualObjects(player.presentingViewController, host);
}

- (void)test_showOnTop_twiceDuringTopTransition_handsOnePresentToUIKit {
    PNLiteVASTPresentedPlayerStubViewController *player = [PNLiteVASTPresentedPlayerStubViewController new];
    PNLiteVASTPresentingSpyViewController *top = [PNLiteVASTPresentingSpyViewController new];
    PNLiteVASTTransitionCoordinatorStub *transition = [PNLiteVASTTransitionCoordinatorStub new];
    top.stubbedTransitionCoordinator = transition;
    HyBidVASTPlayerPresentation.topViewControllerProvider = ^UIViewController *{ return top; };

    [HyBidVASTPlayerPresentation showPlayer:player onTopWithAd:nil];
    [self drainMainQueue];
    [HyBidVASTPlayerPresentation showPlayer:player onTopWithAd:nil];
    [self drainMainQueue];
    [transition endTransition];
    [self drainMainQueue];

    XCTAssertEqual(top.presentCount, 1);
    XCTAssertEqualObjects(player.presentingViewController, top);
}

// The second show() can resolve another top (the app pushed a screen in between): the first present is still queued.
- (void)test_showFromViewController_againOnAnotherHostWhileTheFirstIsQueued_isIgnored {
    PNLiteVASTPresentedPlayerStubViewController *player = [PNLiteVASTPresentedPlayerStubViewController new];
    PNLiteVASTPresentingSpyViewController *host = [PNLiteVASTPresentingSpyViewController new];
    PNLiteVASTPresentingSpyViewController *otherHost = [PNLiteVASTPresentingSpyViewController new];
    PNLiteVASTTransitionCoordinatorStub *transition = [PNLiteVASTTransitionCoordinatorStub new];
    host.stubbedTransitionCoordinator = transition;

    [HyBidVASTPlayerPresentation showPlayer:player fromViewController:host withAd:nil];
    [self drainMainQueue];
    [HyBidVASTPlayerPresentation showPlayer:player fromViewController:otherHost withAd:nil];
    [self drainMainQueue];

    XCTAssertEqual(otherHost.presentCount, 0);
}

// QA row vdismfromretry: show() from a screen the app is dismissing, retry from the screen under it. UIKit drops the
// first present with the dismissed screen, so the retry must not be taken for a second queued present.
- (void)test_showFromViewController_retryOnAnotherHostWhileTheFirstHostIsDismissed_presentsThere {
    PNLiteVASTPresentedPlayerStubViewController *player = [PNLiteVASTPresentedPlayerStubViewController new];
    PNLiteVASTPresentingSpyViewController *dismissedHost = [PNLiteVASTPresentingSpyViewController new];
    PNLiteVASTPresentingSpyViewController *host = [PNLiteVASTPresentingSpyViewController new];
    PNLiteVASTTransitionCoordinatorStub *transition = [PNLiteVASTTransitionCoordinatorStub new];
    dismissedHost.stubbedTransitionCoordinator = transition;
    dismissedHost.stubbedBeingDismissed = YES;

    [HyBidVASTPlayerPresentation showPlayer:player fromViewController:dismissedHost withAd:nil];
    [self drainMainQueue];
    [HyBidVASTPlayerPresentation showPlayer:player fromViewController:host withAd:nil];
    [self drainMainQueue];

    XCTAssertEqual(host.presentCount, 1);
    XCTAssertEqualObjects(player.presentingViewController, host);
}

// Mahendra F4 on #1608: the app presents a screen or an alert from its own present completion. UIKit runs the queued
// present ahead of that completion, so the present has to be handed to UIKit at show() time, not after the transition.
- (void)test_showFromViewController_duringHostTransition_handsThePresentToUIKitRightAway {
    PNLiteVASTPresentedPlayerStubViewController *player = [PNLiteVASTPresentedPlayerStubViewController new];
    PNLiteVASTPresentingSpyViewController *host = [PNLiteVASTPresentingSpyViewController new];
    PNLiteVASTTransitionCoordinatorStub *transition = [PNLiteVASTTransitionCoordinatorStub new];
    host.stubbedTransitionCoordinator = transition;

    [HyBidVASTPlayerPresentation showPlayer:player fromViewController:host withAd:nil];
    [self drainMainQueue];

    XCTAssertEqual(host.presentCount, 1);
    XCTAssertNil(player.presentingViewController, @"UIKit holds it until the transition ends");
}

// Mahendra F1 on #1608: two different ads show()n during one app transition both go to the app's screen, as on main;
// UIKit shows the first and drops the second. Neither goes onto the other ad's player.
- (void)test_showOnTop_twoAdsDuringOneTransition_bothGoToTheAppsScreen {
    PNLiteVASTPresentingSpyViewController *firstPlayer = [PNLiteVASTPresentingSpyViewController new];
    PNLiteVASTPresentedPlayerStubViewController *secondPlayer = [PNLiteVASTPresentedPlayerStubViewController new];
    PNLiteVASTPresentingSpyViewController *top = [PNLiteVASTPresentingSpyViewController new];
    PNLiteVASTTransitionCoordinatorStub *transition = [PNLiteVASTTransitionCoordinatorStub new];
    top.stubbedTransitionCoordinator = transition;
    HyBidVASTPlayerPresentation.topViewControllerProvider = ^UIViewController *{ return top; };

    [HyBidVASTPlayerPresentation showPlayer:firstPlayer onTopWithAd:nil];
    [HyBidVASTPlayerPresentation showPlayer:secondPlayer onTopWithAd:nil];
    [self drainMainQueue];

    XCTAssertEqual(firstPlayer.presentCount, 0);
    XCTAssertEqual(top.presentCount, 2);
}

// UIKit drops a queued present when the screen it was asked on is gone. Nothing stays remembered: the next show()
// hands the present to UIKit again.
- (void)test_showFromViewController_afterAQueuedPresentWasDropped_presentsOnRetry {
    PNLiteVASTPresentedPlayerStubViewController *player = [PNLiteVASTPresentedPlayerStubViewController new];
    PNLiteVASTPresentingSpyViewController *host = [PNLiteVASTPresentingSpyViewController new];
    PNLiteVASTTransitionCoordinatorStub *transition = [PNLiteVASTTransitionCoordinatorStub new];
    host.stubbedTransitionCoordinator = transition;
    [HyBidVASTPlayerPresentation showPlayer:player fromViewController:host withAd:nil];
    [self drainMainQueue];
    host.refusesPresent = YES;
    [transition endTransition];
    XCTAssertNil(player.presentingViewController);

    host.refusesPresent = NO;
    [HyBidVASTPlayerPresentation showPlayer:player fromViewController:host withAd:nil];
    [self drainMainQueue];

    XCTAssertEqual(host.presentCount, 2);
    XCTAssertEqualObjects(player.presentingViewController, host);
}

// Nothing is remembered from a refused present, so a later show() can still put the ad on screen.
- (void)test_showFromViewController_afterRefusedPresent_presentsOnRetry {
    PNLiteVASTPresentedPlayerStubViewController *player = [PNLiteVASTPresentedPlayerStubViewController new];
    PNLiteVASTPresentingSpyViewController *refusingHost = [PNLiteVASTPresentingSpyViewController new];
    refusingHost.refusesPresent = YES;
    PNLiteVASTPresentingSpyViewController *host = [PNLiteVASTPresentingSpyViewController new];

    [HyBidVASTPlayerPresentation showPlayer:player fromViewController:refusingHost withAd:nil];
    [self drainMainQueue];
    [HyBidVASTPlayerPresentation showPlayer:player fromViewController:host withAd:nil];
    [self drainMainQueue];

    XCTAssertEqual(refusingHost.presentCount, 1);
    XCTAssertEqual(host.presentCount, 1);
    XCTAssertEqualObjects(player.presentingViewController, host);
}

- (void)test_showFromViewController_whenPresentedDuringTransition_sendsSDKEventShowAfterTransition {
    PNLiteVASTPresentedPlayerStubViewController *player = [PNLiteVASTPresentedPlayerStubViewController new];
    PNLiteVASTPresentingSpyViewController *host = [PNLiteVASTPresentingSpyViewController new];
    PNLiteVASTTransitionCoordinatorStub *transition = [PNLiteVASTTransitionCoordinatorStub new];
    host.stubbedTransitionCoordinator = transition;

    [HyBidVASTPlayerPresentation showPlayer:player fromViewController:host withAd:[self vastAdWithSDKEventBeacon]];
    [self drainMainQueue];
    [self assertSDKEventShowSent:NO];

    [transition endTransition];
    [self drainMainQueue];

    [self assertSDKEventShowSent:YES];
}

// MARK: - VMI-1994
// A VAST player presented over another VAST full-screen ad never starts playing and has no close button, while the ad
// under it keeps playing. show() resolves the top view controller to the shown ad's embedded player, so a second VAST
// ad was presented there and the user got stuck. It is refused with a rendering error now; MRAID ads under
// it are left alone, a VAST ad over them plays and closes on main.

- (void)test_interstitialShow_whenTopIsInsideAShownVASTInterstitial_doesNotPresentAndFailsWithRenderingInterstitial {
    PNLiteVASTInterstitialPresenter *presenter = [[PNLiteVASTInterstitialPresenter alloc] initWithAd:nil withSkipOffset:nil withCloseOnFinish:NO];
    PNLiteVASTPresenterDelegateSpy *delegate = [PNLiteVASTPresenterDelegateSpy new];
    presenter.delegate = delegate;
    PNLiteVASTPresentedPlayerStubViewController *player = [PNLiteVASTPresentedPlayerStubViewController new];
    [presenter setVastViewController:player];
    PNLiteVASTPlayerInterstitialViewController *shownAd = [PNLiteVASTPlayerInterstitialViewController new];
    PNLiteVASTPresentingSpyViewController *shownAdPlayer = [PNLiteVASTPresentingSpyViewController new];
    [shownAd addChildViewController:shownAdPlayer];
    HyBidVASTPlayerPresentation.topViewControllerProvider = ^UIViewController *{ return shownAdPlayer; };

    [presenter show];
    [self drainMainQueue];

    XCTAssertEqual(shownAdPlayer.presentCount, 0);
    XCTAssertNil(player.presentingViewController);
    XCTAssertEqual(delegate.errors.count, 1);
    XCTAssertEqual(delegate.errors.firstObject.code, HyBidErrorCodeRenderingInterstitial);
}

- (void)test_rewardedShowFromViewController_whenViewControllerIsInsideAShownVASTRewarded_doesNotPresentAndFailsWithRenderingRewarded {
    PNLiteVASTRewardedPresenter *presenter = [[PNLiteVASTRewardedPresenter alloc] initWithAd:nil withCloseOnFinish:NO];
    PNLiteVASTPresenterDelegateSpy *delegate = [PNLiteVASTPresenterDelegateSpy new];
    presenter.delegate = delegate;
    [presenter setVastViewController:[PNLiteVASTPresentedPlayerStubViewController new]];
    PNLiteVASTPlayerRewardedViewController *shownAd = [PNLiteVASTPlayerRewardedViewController new];
    PNLiteVASTPresentingSpyViewController *shownAdPlayer = [PNLiteVASTPresentingSpyViewController new];
    [shownAd addChildViewController:shownAdPlayer];

    [presenter showFromViewController:shownAdPlayer];
    [self drainMainQueue];

    XCTAssertEqual(shownAdPlayer.presentCount, 0);
    XCTAssertEqual(delegate.errors.count, 1);
    XCTAssertEqual(delegate.errors.firstObject.code, HyBidErrorCodeRenderingRewarded);
}

- (void)test_showOnTop_whenTopIsAScreenPresentedByAShownVASTAd_doesNotPresent {
    PNLiteVASTPresentedPlayerStubViewController *player = [PNLiteVASTPresentedPlayerStubViewController new];
    PNLiteVASTPresentingSpyOverAdViewController *screenOverAd = [PNLiteVASTPresentingSpyOverAdViewController new];
    screenOverAd.stubbedPresentingViewController = [PNLiteVASTPlayerInterstitialViewController new];
    HyBidVASTPlayerPresentation.topViewControllerProvider = ^UIViewController *{ return screenOverAd; };
    __block NSUInteger notShown = 0;

    [HyBidVASTPlayerPresentation showPlayer:player onTopWithAd:nil notShownOverVASTAd:^{ notShown += 1; }];
    [self drainMainQueue];

    XCTAssertEqual(screenOverAd.presentCount, 0);
    XCTAssertEqual(notShown, 1);
}

// The app presents its own screen over a shown VAST ad and calls show() in the same turn: refused at show() time, with
// the callback, also while that screen's transition runs.
- (void)test_showOnTop_whenTopIsAScreenOverAVASTAdDuringItsTransition_isRefused {
    PNLiteVASTPresentedPlayerStubViewController *player = [PNLiteVASTPresentedPlayerStubViewController new];
    PNLiteVASTPresentingSpyOverAdViewController *screenOverAd = [PNLiteVASTPresentingSpyOverAdViewController new];
    screenOverAd.stubbedPresentingViewController = [PNLiteVASTPlayerInterstitialViewController new];
    PNLiteVASTTransitionCoordinatorStub *transition = [PNLiteVASTTransitionCoordinatorStub new];
    screenOverAd.stubbedTransitionCoordinator = transition;
    HyBidVASTPlayerPresentation.topViewControllerProvider = ^UIViewController *{ return screenOverAd; };
    __block NSUInteger notShown = 0;

    [HyBidVASTPlayerPresentation showPlayer:player onTopWithAd:nil notShownOverVASTAd:^{ notShown += 1; }];
    [self drainMainQueue];
    [transition endTransition];
    [self drainMainQueue];

    XCTAssertEqual(screenOverAd.presentCount, 0);
    XCTAssertEqual(notShown, 1);
}

- (void)test_showOnTop_whenTopIsInsideAShownMRAIDAd_presents {
    PNLiteVASTPresentedPlayerStubViewController *player = [PNLiteVASTPresentedPlayerStubViewController new];
    PNLiteMRAIDModalViewController *shownMRAIDAd = [PNLiteMRAIDModalViewController new];
    PNLiteVASTPresentingSpyViewController *insideMRAIDAd = [PNLiteVASTPresentingSpyViewController new];
    [shownMRAIDAd addChildViewController:insideMRAIDAd];
    HyBidVASTPlayerPresentation.topViewControllerProvider = ^UIViewController *{ return insideMRAIDAd; };
    __block NSUInteger notShown = 0;

    [HyBidVASTPlayerPresentation showPlayer:player onTopWithAd:nil notShownOverVASTAd:^{ notShown += 1; }];
    [self drainMainQueue];

    XCTAssertEqual(insideMRAIDAd.presentCount, 1);
    XCTAssertEqual(notShown, 0);
}

- (void)test_showOnTopWithoutCallback_whenTopIsInsideAShownVASTAd_doesNotPresent {
    PNLiteVASTPresentedPlayerStubViewController *player = [PNLiteVASTPresentedPlayerStubViewController new];
    PNLiteVASTPlayerInterstitialViewController *shownAd = [PNLiteVASTPlayerInterstitialViewController new];
    PNLiteVASTPresentingSpyViewController *shownAdPlayer = [PNLiteVASTPresentingSpyViewController new];
    [shownAd addChildViewController:shownAdPlayer];
    HyBidVASTPlayerPresentation.topViewControllerProvider = ^UIViewController *{ return shownAdPlayer; };

    [HyBidVASTPlayerPresentation showPlayer:player onTopWithAd:nil];
    [self drainMainQueue];

    XCTAssertEqual(shownAdPlayer.presentCount, 0);
}

// UIKit refuses a present from a view controller that is already presenting, and nothing gets stuck (same as main,
// and the case #1608 keeps for two ads shown during one app transition). The SDK leaves it to UIKit.
- (void)test_showFromViewController_whenHostIsAlreadyPresentingAVASTAd_leavesThePresentToUIKit {
    PNLiteVASTPresentedPlayerStubViewController *player = [PNLiteVASTPresentedPlayerStubViewController new];
    PNLiteVASTPresentingSpyAlreadyPresentingViewController *host = [PNLiteVASTPresentingSpyAlreadyPresentingViewController new];
    host.stubbedPresentedViewController = [PNLiteVASTPlayerInterstitialViewController new];
    __block NSUInteger notShown = 0;

    [HyBidVASTPlayerPresentation showPlayer:player fromViewController:host withAd:nil notShownOverVASTAd:^{ notShown += 1; }];
    [self drainMainQueue];

    XCTAssertEqual(host.presentCount, 1);
    XCTAssertEqual(notShown, 0);
}

// MARK: - VMI-1994: the next ad shown from didDismiss
// An app that shows its next ad from didDismiss calls show() while the closed VAST ad is still being dismissed, so the top
// view controller is that ad's player (seen on iOS 17.5 and 27 sims). The new ad is presented from the screen that showed
// the closed one, after the dismissal: from the player it was lost on main and refused as over a VAST ad.

- (void)test_interstitialShow_whenTopIsInsideAVASTAdBeingClosed_presentsFromTheScreenThatShowedItAfterTheDismissal {
    PNLiteVASTInterstitialPresenter *presenter = [[PNLiteVASTInterstitialPresenter alloc] initWithAd:nil withSkipOffset:nil withCloseOnFinish:NO];
    PNLiteVASTPresenterDelegateSpy *delegate = [PNLiteVASTPresenterDelegateSpy new];
    presenter.delegate = delegate;
    PNLiteVASTPresentedPlayerStubViewController *player = [PNLiteVASTPresentedPlayerStubViewController new];
    [presenter setVastViewController:player];
    PNLiteVASTPresentingSpyViewController *appScreen = [PNLiteVASTPresentingSpyViewController new];
    appScreen.stubbedTransitionCoordinator = [PNLiteVASTTransitionCoordinatorStub new];
    PNLiteVASTShownInterstitialStubViewController *closedAd = [PNLiteVASTShownInterstitialStubViewController new];
    closedAd.stubbedPresentingViewController = appScreen;
    closedAd.closing = YES;
    PNLiteVASTPresentingSpyViewController *closedAdPlayer = [PNLiteVASTPresentingSpyViewController new];
    [closedAd addChildViewController:closedAdPlayer];
    HyBidVASTPlayerPresentation.topViewControllerProvider = ^UIViewController *{ return closedAdPlayer; };

    [presenter show];
    [self drainMainQueue];
    XCTAssertEqual(appScreen.presentCount, 1, @"handed to UIKit, which runs it after the dismissal");
    XCTAssertNil(player.presentingViewController);

    [appScreen.stubbedTransitionCoordinator endTransition];
    [self drainMainQueue];

    XCTAssertEqual(appScreen.presentCount, 1);
    XCTAssertEqual(player.presentingViewController, appScreen);
    XCTAssertEqual(closedAdPlayer.presentCount, 0);
    XCTAssertEqual(delegate.errors.count, 0);
}

- (void)test_showOnTop_whenTopIsInsideAVASTAdOnScreen_doesNotPresentFromTheScreenUnderIt {
    PNLiteVASTPresentedPlayerStubViewController *player = [PNLiteVASTPresentedPlayerStubViewController new];
    PNLiteVASTPresentingSpyViewController *appScreen = [PNLiteVASTPresentingSpyViewController new];
    PNLiteVASTShownInterstitialStubViewController *shownAd = [PNLiteVASTShownInterstitialStubViewController new];
    shownAd.stubbedPresentingViewController = appScreen;
    PNLiteVASTPresentingSpyViewController *shownAdPlayer = [PNLiteVASTPresentingSpyViewController new];
    [shownAd addChildViewController:shownAdPlayer];
    HyBidVASTPlayerPresentation.topViewControllerProvider = ^UIViewController *{ return shownAdPlayer; };
    __block NSUInteger notShown = 0;

    [HyBidVASTPlayerPresentation showPlayer:player onTopWithAd:nil notShownOverVASTAd:^{ notShown += 1; }];
    [self drainMainQueue];

    XCTAssertEqual(appScreen.presentCount, 0);
    XCTAssertEqual(shownAdPlayer.presentCount, 0);
    XCTAssertEqual(notShown, 1);
}

// UIKit always has a presenting screen for an ad it dismisses; without one the player is not sent to nil and lost silently.
- (void)test_showOnTop_whenAClosingVASTAdHasNoPresentingScreen_isRefusedOverIt {
    PNLiteVASTPresentedPlayerStubViewController *player = [PNLiteVASTPresentedPlayerStubViewController new];
    PNLiteVASTShownInterstitialStubViewController *closedAd = [PNLiteVASTShownInterstitialStubViewController new];
    closedAd.closing = YES;
    PNLiteVASTPresentingSpyViewController *closedAdPlayer = [PNLiteVASTPresentingSpyViewController new];
    [closedAd addChildViewController:closedAdPlayer];
    HyBidVASTPlayerPresentation.topViewControllerProvider = ^UIViewController *{ return closedAdPlayer; };
    __block NSUInteger notShown = 0;

    [HyBidVASTPlayerPresentation showPlayer:player onTopWithAd:nil notShownOverVASTAd:^{ notShown += 1; }];
    [self drainMainQueue];

    XCTAssertEqual(closedAdPlayer.presentCount, 0);
    XCTAssertEqual(notShown, 1);
}

// Copilot on #1615: the app dismisses a whole stack (root > A > B). The screen under B is closing too, so the player goes
// to the root, the screen that stays.
- (void)test_showFromViewController_whenTheAppDismissesAWholeStack_presentsFromTheScreenThatStays {
    PNLiteVASTPresentedPlayerStubViewController *player = [PNLiteVASTPresentedPlayerStubViewController new];
    PNLiteVASTPresentingSpyViewController *rootScreen = [PNLiteVASTPresentingSpyViewController new];
    PNLiteVASTDismissedAppScreenStubViewController *screenA = [PNLiteVASTDismissedAppScreenStubViewController new];
    screenA.stubbedPresentingViewController = rootScreen;
    PNLiteVASTDismissedAppScreenStubViewController *screenB = [PNLiteVASTDismissedAppScreenStubViewController new];
    screenB.stubbedPresentingViewController = screenA;

    [HyBidVASTPlayerPresentation showPlayer:player fromViewController:screenB withAd:nil notShownOverVASTAd:nil];
    [self drainMainQueue];

    XCTAssertEqual(screenA.presentCount, 0);
    XCTAssertEqual(screenB.presentCount, 0);
    XCTAssertEqual(rootScreen.presentCount, 1);
}

// VMI-1995: show() while the app dismisses that screen. UIKit would queue the present there and drop it with the screen,
// losing the ad without a callback, so the player goes to the screen that presented it, which stays.
- (void)test_showFromViewController_whenTheAppIsDismissingThatScreen_presentsFromTheScreenUnderIt {
    PNLiteVASTPresentedPlayerStubViewController *player = [PNLiteVASTPresentedPlayerStubViewController new];
    PNLiteVASTPresentingSpyViewController *rootScreen = [PNLiteVASTPresentingSpyViewController new];
    PNLiteVASTDismissedAppScreenStubViewController *dismissedScreen = [PNLiteVASTDismissedAppScreenStubViewController new];
    dismissedScreen.stubbedPresentingViewController = rootScreen;

    [HyBidVASTPlayerPresentation showPlayer:player fromViewController:dismissedScreen withAd:nil notShownOverVASTAd:nil];
    [self drainMainQueue];

    XCTAssertEqual(dismissedScreen.presentCount, 0);
    XCTAssertEqual(rootScreen.presentCount, 1);
    XCTAssertEqualObjects(player.presentingViewController, rootScreen);
}

// A swipe-to-dismiss of the app's screen with show() during the gesture. The user can still cancel it, and the screen
// under it keeps presenting that screen, so nothing is presented until the transition ends.
- (PNLiteVASTPresentingSpyOverAdViewController *)swipedScreenOver:(UIViewController *)rootScreen
                                                       transition:(PNLiteVASTTransitionCoordinatorStub *)transition {
    PNLiteVASTPresentingSpyOverAdViewController *swipedScreen = [PNLiteVASTPresentingSpyOverAdViewController new];
    swipedScreen.stubbedPresentingViewController = rootScreen;
    swipedScreen.stubbedBeingDismissed = YES;
    swipedScreen.stubbedTransitionCoordinator = transition;
    transition.initiallyInteractive = YES;
    return swipedScreen;
}

- (void)test_showFromViewController_whenTheUserCancelsTheSwipeOfThatScreen_presentsFromThatScreenAfterTheSwipe {
    PNLiteVASTPresentedPlayerStubViewController *player = [PNLiteVASTPresentedPlayerStubViewController new];
    PNLiteVASTPresentingSpyViewController *rootScreen = [PNLiteVASTPresentingSpyViewController new];
    PNLiteVASTTransitionCoordinatorStub *transition = [PNLiteVASTTransitionCoordinatorStub new];
    PNLiteVASTPresentingSpyOverAdViewController *swipedScreen = [self swipedScreenOver:rootScreen transition:transition];

    [HyBidVASTPlayerPresentation showPlayer:player fromViewController:swipedScreen withAd:nil notShownOverVASTAd:nil];
    [self drainMainQueue];
    XCTAssertEqual(rootScreen.presentCount, 0);
    XCTAssertEqual(swipedScreen.presentCount, 0);

    transition.cancelled = YES;
    swipedScreen.stubbedBeingDismissed = NO;
    [transition endTransition];
    [self drainMainQueue];

    XCTAssertEqual(rootScreen.presentCount, 0);
    XCTAssertEqual(swipedScreen.presentCount, 1);
    XCTAssertEqualObjects(player.presentingViewController, swipedScreen);
}

- (void)test_showFromViewController_whenTheSwipeOfThatScreenFinishes_presentsFromTheScreenUnderItAfterTheSwipe {
    PNLiteVASTPresentedPlayerStubViewController *player = [PNLiteVASTPresentedPlayerStubViewController new];
    PNLiteVASTPresentingSpyViewController *rootScreen = [PNLiteVASTPresentingSpyViewController new];
    PNLiteVASTTransitionCoordinatorStub *transition = [PNLiteVASTTransitionCoordinatorStub new];
    PNLiteVASTPresentingSpyOverAdViewController *swipedScreen = [self swipedScreenOver:rootScreen transition:transition];

    [HyBidVASTPlayerPresentation showPlayer:player fromViewController:swipedScreen withAd:nil notShownOverVASTAd:nil];
    [self drainMainQueue];
    XCTAssertEqual(rootScreen.presentCount, 0);

    swipedScreen.stubbedBeingDismissed = NO;
    swipedScreen.stubbedPresentingViewController = nil;
    [transition endTransition];
    [self drainMainQueue];

    XCTAssertEqual(swipedScreen.presentCount, 0);
    XCTAssertEqual(rootScreen.presentCount, 1);
    XCTAssertEqualObjects(player.presentingViewController, rootScreen);
}

- (void)test_showFromViewController_twiceDuringTheSwipeOfThatScreen_presentsOnceAfterTheSwipe {
    PNLiteVASTPresentedPlayerStubViewController *player = [PNLiteVASTPresentedPlayerStubViewController new];
    PNLiteVASTPresentingSpyViewController *rootScreen = [PNLiteVASTPresentingSpyViewController new];
    PNLiteVASTTransitionCoordinatorStub *transition = [PNLiteVASTTransitionCoordinatorStub new];
    PNLiteVASTPresentingSpyOverAdViewController *swipedScreen = [self swipedScreenOver:rootScreen transition:transition];

    [HyBidVASTPlayerPresentation showPlayer:player fromViewController:swipedScreen withAd:nil notShownOverVASTAd:nil];
    [HyBidVASTPlayerPresentation showPlayer:player fromViewController:swipedScreen withAd:nil notShownOverVASTAd:nil];
    [self drainMainQueue];

    transition.cancelled = YES;
    swipedScreen.stubbedBeingDismissed = NO;
    // UIKit can run the present on a later pass: the player isn't presented yet when a second waiting show() would go.
    swipedScreen.defersPresent = YES;
    [transition endTransition];
    [self drainMainQueue];
    [self drainMainQueue];

    XCTAssertEqual(swipedScreen.presentCount + rootScreen.presentCount, 1);
    XCTAssertEqualObjects(player.presentingViewController, swipedScreen);
}

// The swipe has ended but the retry is still on its way: the screen no longer reports the transition, so a show() that
// runs first must still wait, or it and the retry both present the player before UIKit has run either present.
- (void)test_showFromViewController_againAfterTheSwipeBeforeTheRetry_presentsOnce {
    PNLiteVASTPresentedPlayerStubViewController *player = [PNLiteVASTPresentedPlayerStubViewController new];
    PNLiteVASTPresentingSpyViewController *rootScreen = [PNLiteVASTPresentingSpyViewController new];
    PNLiteVASTTransitionCoordinatorStub *transition = [PNLiteVASTTransitionCoordinatorStub new];
    PNLiteVASTPresentingSpyOverAdViewController *swipedScreen = [self swipedScreenOver:rootScreen transition:transition];

    [HyBidVASTPlayerPresentation showPlayer:player fromViewController:swipedScreen withAd:nil notShownOverVASTAd:nil];
    [self drainMainQueue];

    transition.cancelled = YES;
    swipedScreen.stubbedBeingDismissed = NO;
    swipedScreen.defersPresent = YES;
    // Queued before the swipe ends, so it runs after the swipe and before the retry.
    [HyBidVASTPlayerPresentation showPlayer:player fromViewController:swipedScreen withAd:nil notShownOverVASTAd:nil];
    [transition endTransition];
    [self drainMainQueue];
    [self drainMainQueue];

    XCTAssertEqual(swipedScreen.presentCount + rootScreen.presentCount, 1);
    XCTAssertEqualObjects(player.presentingViewController, swipedScreen);
}

// show() on top during the swipe, and the app presents another screen when the swipe ends: the screen under the swiped
// one already presents it, so the player goes to the top screen of that moment.
- (void)test_showOnTop_whenTheAppPresentsAScreenWhenTheSwipeFinishes_presentsFromThatScreen {
    PNLiteVASTPresentedPlayerStubViewController *player = [PNLiteVASTPresentedPlayerStubViewController new];
    PNLiteVASTPresentingSpyViewController *rootScreen = [PNLiteVASTPresentingSpyViewController new];
    PNLiteVASTTransitionCoordinatorStub *transition = [PNLiteVASTTransitionCoordinatorStub new];
    PNLiteVASTPresentingSpyOverAdViewController *swipedScreen = [self swipedScreenOver:rootScreen transition:transition];
    __block UIViewController *top = swipedScreen;
    HyBidVASTPlayerPresentation.topViewControllerProvider = ^UIViewController *{ return top; };

    [HyBidVASTPlayerPresentation showPlayer:player onTopWithAd:nil notShownOverVASTAd:nil];
    [self drainMainQueue];

    swipedScreen.stubbedBeingDismissed = NO;
    swipedScreen.stubbedPresentingViewController = nil;
    PNLiteVASTPresentingSpyOverAdViewController *nextScreen = [PNLiteVASTPresentingSpyOverAdViewController new];
    nextScreen.stubbedPresentingViewController = rootScreen;
    top = nextScreen;
    [transition endTransition];
    [self drainMainQueue];

    XCTAssertEqual(rootScreen.presentCount, 0);
    XCTAssertEqual(swipedScreen.presentCount, 0);
    XCTAssertEqual(nextScreen.presentCount, 1);
    XCTAssertEqualObjects(player.presentingViewController, nextScreen);
}

// The same with a VAST ad on top when the swipe ends: refused with the callback, as for a show() over it.
- (void)test_showOnTop_whenAVASTAdIsOnTopWhenTheSwipeFinishes_isRefused {
    PNLiteVASTPresentedPlayerStubViewController *player = [PNLiteVASTPresentedPlayerStubViewController new];
    PNLiteVASTPresentingSpyViewController *rootScreen = [PNLiteVASTPresentingSpyViewController new];
    PNLiteVASTTransitionCoordinatorStub *transition = [PNLiteVASTTransitionCoordinatorStub new];
    PNLiteVASTPresentingSpyOverAdViewController *swipedScreen = [self swipedScreenOver:rootScreen transition:transition];
    __block UIViewController *top = swipedScreen;
    HyBidVASTPlayerPresentation.topViewControllerProvider = ^UIViewController *{ return top; };
    __block NSUInteger notShown = 0;

    [HyBidVASTPlayerPresentation showPlayer:player onTopWithAd:nil notShownOverVASTAd:^{ notShown += 1; }];
    [self drainMainQueue];

    swipedScreen.stubbedBeingDismissed = NO;
    swipedScreen.stubbedPresentingViewController = nil;
    PNLiteVASTShownInterstitialStubViewController *shownAd = [PNLiteVASTShownInterstitialStubViewController new];
    shownAd.stubbedPresentingViewController = rootScreen;
    PNLiteVASTPresentingSpyViewController *shownAdPlayer = [PNLiteVASTPresentingSpyViewController new];
    [shownAd addChildViewController:shownAdPlayer];
    top = shownAdPlayer;
    [transition endTransition];
    [self drainMainQueue];

    XCTAssertEqual(rootScreen.presentCount, 0);
    XCTAssertEqual(shownAdPlayer.presentCount, 0);
    XCTAssertEqual(notShown, 1);
}

// show() from a screen keeps that screen: after the swipe it goes to the screen that stays, not to the top one of
// another window.
- (void)test_showFromViewController_whenTheSwipeFinishes_presentsFromTheScreenThatStaysNotTheTopOne {
    PNLiteVASTPresentedPlayerStubViewController *player = [PNLiteVASTPresentedPlayerStubViewController new];
    PNLiteVASTPresentingSpyViewController *rootScreen = [PNLiteVASTPresentingSpyViewController new];
    PNLiteVASTTransitionCoordinatorStub *transition = [PNLiteVASTTransitionCoordinatorStub new];
    PNLiteVASTPresentingSpyOverAdViewController *swipedScreen = [self swipedScreenOver:rootScreen transition:transition];
    PNLiteVASTPresentingSpyViewController *otherScreen = [PNLiteVASTPresentingSpyViewController new];
    HyBidVASTPlayerPresentation.topViewControllerProvider = ^UIViewController *{ return otherScreen; };

    [HyBidVASTPlayerPresentation showPlayer:player fromViewController:swipedScreen withAd:nil notShownOverVASTAd:nil];
    [self drainMainQueue];

    swipedScreen.stubbedBeingDismissed = NO;
    swipedScreen.stubbedPresentingViewController = nil;
    [transition endTransition];
    [self drainMainQueue];

    XCTAssertEqual(otherScreen.presentCount, 0);
    XCTAssertEqual(rootScreen.presentCount, 1);
}

// The app presents its next screen on the screen that stays when the swipe ends: UIKit refuses a present there without
// a callback, so the player goes on top of that next screen.
- (void)test_showFromViewController_whenTheAppPresentsAScreenWhenTheSwipeFinishes_presentsFromThatScreen {
    PNLiteVASTPresentedPlayerStubViewController *player = [PNLiteVASTPresentedPlayerStubViewController new];
    PNLiteVASTPresentingSpyAlreadyPresentingViewController *rootScreen = [PNLiteVASTPresentingSpyAlreadyPresentingViewController new];
    PNLiteVASTTransitionCoordinatorStub *transition = [PNLiteVASTTransitionCoordinatorStub new];
    PNLiteVASTPresentingSpyOverAdViewController *swipedScreen = [self swipedScreenOver:rootScreen transition:transition];

    [HyBidVASTPlayerPresentation showPlayer:player fromViewController:swipedScreen withAd:nil notShownOverVASTAd:nil];
    [self drainMainQueue];

    swipedScreen.stubbedBeingDismissed = NO;
    swipedScreen.stubbedPresentingViewController = nil;
    PNLiteVASTPresentingSpyOverAdViewController *nextScreen = [PNLiteVASTPresentingSpyOverAdViewController new];
    nextScreen.stubbedPresentingViewController = rootScreen;
    rootScreen.stubbedPresentedViewController = nextScreen;
    rootScreen.refusesPresent = YES;
    [transition endTransition];
    [self drainMainQueue];

    XCTAssertEqual(nextScreen.presentCount, 1);
    XCTAssertEqualObjects(player.presentingViewController, nextScreen);
}

// The same with a VAST ad shown there when the swipe ends: refused with the callback, as for a show() over it.
- (void)test_showFromViewController_whenAVASTAdIsShownOnTheScreenThatStaysWhenTheSwipeFinishes_isRefused {
    PNLiteVASTPresentedPlayerStubViewController *player = [PNLiteVASTPresentedPlayerStubViewController new];
    PNLiteVASTPresentingSpyAlreadyPresentingViewController *rootScreen = [PNLiteVASTPresentingSpyAlreadyPresentingViewController new];
    PNLiteVASTTransitionCoordinatorStub *transition = [PNLiteVASTTransitionCoordinatorStub new];
    PNLiteVASTPresentingSpyOverAdViewController *swipedScreen = [self swipedScreenOver:rootScreen transition:transition];
    __block NSUInteger notShown = 0;

    [HyBidVASTPlayerPresentation showPlayer:player fromViewController:swipedScreen withAd:nil notShownOverVASTAd:^{ notShown += 1; }];
    [self drainMainQueue];

    swipedScreen.stubbedBeingDismissed = NO;
    swipedScreen.stubbedPresentingViewController = nil;
    PNLiteVASTShownInterstitialStubViewController *shownAd = [PNLiteVASTShownInterstitialStubViewController new];
    shownAd.stubbedPresentingViewController = rootScreen;
    rootScreen.stubbedPresentedViewController = shownAd;
    rootScreen.refusesPresent = YES;
    [transition endTransition];
    [self drainMainQueue];

    XCTAssertNil(player.presentingViewController);
    XCTAssertEqual(notShown, 1);
}

// A dismissal without a gesture can't be cancelled: the player goes to the screen that stays right away.
- (void)test_showFromViewController_whenTheAppDismissesThatScreenWithoutAGesture_doesNotWaitForTheTransition {
    PNLiteVASTPresentedPlayerStubViewController *player = [PNLiteVASTPresentedPlayerStubViewController new];
    PNLiteVASTPresentingSpyViewController *rootScreen = [PNLiteVASTPresentingSpyViewController new];
    PNLiteVASTTransitionCoordinatorStub *transition = [PNLiteVASTTransitionCoordinatorStub new];
    PNLiteVASTPresentingSpyOverAdViewController *dismissedScreen = [self swipedScreenOver:rootScreen transition:transition];
    transition.initiallyInteractive = NO;

    [HyBidVASTPlayerPresentation showPlayer:player fromViewController:dismissedScreen withAd:nil notShownOverVASTAd:nil];
    [self drainMainQueue];

    XCTAssertEqual(dismissedScreen.presentCount, 0);
    XCTAssertEqual(rootScreen.presentCount, 1);
    XCTAssertEqualObjects(player.presentingViewController, rootScreen);
}

@end
