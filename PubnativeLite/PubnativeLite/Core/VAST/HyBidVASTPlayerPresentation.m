//
// HyBid SDK License
//
// https://github.com/pubnative/pubnative-hybid-ios-sdk/blob/main/LICENSE
//

#import "HyBidVASTPlayerPresentation.h"
#import "UIApplication+PNLiteTopViewController.h"

#if __has_include(<HyBid/HyBid-Swift.h>)
    #import <HyBid/HyBid-Swift.h>
#else
    #import "HyBid-Swift.h"
#endif

#import <objc/runtime.h>

@interface HyBidVASTQueuedPresent : NSObject
@property (nonatomic, weak) UIViewController *host;
@property (nonatomic, weak) id<UIViewControllerTransitionCoordinator> transition;
// Waiting for a swipe: the swipe has ended and the retry is on its way to the main queue.
@property (nonatomic, assign) BOOL retryScheduled;
@end

@implementation HyBidVASTQueuedPresent
@end

static char HyBidVASTQueuedPresentKey;
static char HyBidVASTWaitingForInteractiveDismissalKey;

@interface HyBidVASTPlayerPresentation()

+ (void)presentPlayer:(UIViewController *)player
   fromViewController:(UIViewController *)viewController
                onTop:(BOOL)onTop
               withAd:(HyBidAd *)ad
   notShownOverVASTAd:(void (^)(void))notShownOverVASTAd;

@end

@implementation HyBidVASTPlayerPresentation

static UIViewController * (^_topViewControllerProvider)(void);

+ (UIViewController * (^)(void))topViewControllerProvider {
    return _topViewControllerProvider;
}

+ (void)setTopViewControllerProvider:(UIViewController * (^)(void))topViewControllerProvider {
    _topViewControllerProvider = [topViewControllerProvider copy];
}

+ (void)showPlayer:(UIViewController *)player onTopWithAd:(HyBidAd *)ad {
    [self showPlayer:player onTopWithAd:ad notShownOverVASTAd:nil];
}

+ (void)showPlayer:(UIViewController *)player fromViewController:(UIViewController *)viewController withAd:(HyBidAd *)ad {
    [self showPlayer:player fromViewController:viewController withAd:ad notShownOverVASTAd:nil];
}

+ (void)showPlayer:(UIViewController *)player onTopWithAd:(HyBidAd *)ad notShownOverVASTAd:(void (^)(void))notShownOverVASTAd {
    dispatch_async(dispatch_get_main_queue(), ^{
        [self presentPlayer:player fromViewController:[self topViewController] onTop:YES withAd:ad notShownOverVASTAd:notShownOverVASTAd];
    });
}

+ (UIViewController *)topViewController {
    return self.topViewControllerProvider ? self.topViewControllerProvider() : [UIApplication sharedApplication].topViewController;
}

+ (void)showPlayer:(UIViewController *)player fromViewController:(UIViewController *)viewController withAd:(HyBidAd *)ad notShownOverVASTAd:(void (^)(void))notShownOverVASTAd {
    dispatch_async(dispatch_get_main_queue(), ^{
        [self presentPlayer:player fromViewController:viewController onTop:NO withAd:ad notShownOverVASTAd:notShownOverVASTAd];
    });
}

// Interstitial and rewarded live in the optional FullScreen and RewardedVideo subspecs, so Core looks them up by name.
+ (NSArray<Class> *)vastFullScreenAdClasses {
    static NSArray<Class> *classes;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        NSMutableArray<Class> *found = [NSMutableArray new];
        for (NSString *name in @[@"PNLiteVASTPlayerInterstitialViewController", @"PNLiteVASTPlayerRewardedViewController"]) {
            Class adClass = NSClassFromString(name);
            if (adClass) { [found addObject:adClass]; }
        }
        classes = [found copy];
    });
    return classes;
}

+ (BOOL)isVASTFullScreenAd:(UIViewController *)viewController {
    for (Class adClass in [self vastFullScreenAdClasses]) {
        if ([viewController isKindOfClass:adClass]) { return YES; }
    }
    return NO;
}

// The view controller, its parents and the screens that present them: a VAST interstitial or rewarded among them is on screen.
+ (BOOL)isVASTFullScreenAdUnderViewController:(UIViewController *)viewController {
    for (UIViewController *current = viewController; current; current = current.parentViewController ?: current.presentingViewController) {
        if ([self isVASTFullScreenAd:current]) { return YES; }
    }
    return NO;
}

// A show() while the screen it would go to is being dismissed: UIKit queues the present there and drops it with that
// screen, so the ad is lost without a callback (VMI-1995: the app closing its own screen, or the next ad shown from a
// closed VAST ad's didDismiss, VMI-1994). The screen that presented the closing one stays, so the player goes there.
+ (UIViewController *)viewControllerStayingAfterDismissal:(UIViewController *)viewController {
    // The app can dismiss a whole stack (root > A > B): the screen under the closing one can be closing too, so keep going
    // up to the screen under the last one that is being dismissed.
    UIViewController *staying = viewController;
    for (UIViewController *current = viewController; current; current = current.parentViewController ?: current.presentingViewController) {
        if (current.isBeingDismissed && current.presentingViewController) {
            staying = current.presentingViewController;
        }
    }
    return staying;
}

// A present UIKit queued behind a transition: the screen it was asked on and that transition. Both weak, so nothing has to
// be cleared: the present counts as queued only while that screen still reports that transition. Not when the app is
// dismissing that screen: UIKit drops the present with it, so a retry on another screen must go through.
+ (BOOL)isPresentOfPlayerQueued:(UIViewController *)player {
    HyBidVASTQueuedPresent *queued = objc_getAssociatedObject(player, &HyBidVASTQueuedPresentKey);
    id<UIViewControllerTransitionCoordinator> transition = queued.transition;
    UIViewController *host = queued.host;
    return transition && host.transitionCoordinator == transition && !host.isBeingDismissed;
}

// The screen and the screens it presents, one over the other: the top one. A screen being dismissed up there is handled
// by presentPlayer, as for any show().
+ (UIViewController *)topOfScreensPresentedBy:(UIViewController *)viewController {
    UIViewController *top = viewController;
    while (top.presentedViewController) { top = top.presentedViewController; }
    return top;
}

// The screen, or one it is in or presented by, that the user is dismissing with a gesture (it can still be cancelled).
+ (UIViewController *)viewControllerInInteractiveDismissal:(UIViewController *)viewController {
    for (UIViewController *current = viewController; current; current = current.parentViewController ?: current.presentingViewController) {
        if (current.isBeingDismissed && current.transitionCoordinator.initiallyInteractive) { return current; }
    }
    return nil;
}

// A dismissal the user drives with a gesture (swipe down) can still be cancelled: the screen then stays, and the screen
// under it still presents it, so a present there is dropped by UIKit without a callback. Which screen stays is known only
// when that transition ends, so the player waits for it and goes to the screen asked for (cancelled) or to the screen
// under the dismissed ones (finished), or to the top of what that screen presents by then: the app can present another
// screen when the swipe ends, and UIKit refuses a present on a screen that already presents one, without a callback.
// A show() on top goes to the top screen of that moment. One show() waits per player;
// another one meanwhile is ignored, also after the swipe until the retry runs. Like a queued present, the wait counts
// only while that screen still reports that transition or the retry is on its way, so nothing has to be cleared.
+ (BOOL)waitForInteractiveDismissalOfViewController:(UIViewController *)viewController
                                             player:(UIViewController *)player
                                              onTop:(BOOL)onTop
                                             withAd:(HyBidAd *)ad
                                 notShownOverVASTAd:(void (^)(void))notShownOverVASTAd {
    if (!player || !viewController || viewController == player) { return NO; }
    if (player.presentingViewController || player.isBeingPresented) { return NO; }
    HyBidVASTQueuedPresent *waiting = objc_getAssociatedObject(player, &HyBidVASTWaitingForInteractiveDismissalKey);
    if (waiting.retryScheduled || (waiting.transition && waiting.host.transitionCoordinator == waiting.transition)) { return YES; }
    UIViewController *dismissed = [self viewControllerInInteractiveDismissal:viewController];
    if (!dismissed) { return NO; }
    id<UIViewControllerTransitionCoordinator> dismissal = dismissed.transitionCoordinator;
    waiting = [HyBidVASTQueuedPresent new];
    waiting.host = dismissed;
    waiting.transition = dismissal;
    objc_setAssociatedObject(player, &HyBidVASTWaitingForInteractiveDismissalKey, waiting, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    __weak UIViewController *weakPlayer = player;
    __weak UIViewController *weakRequested = viewController;
    __weak UIViewController *weakStaying = [self viewControllerStayingAfterDismissal:viewController];
    // The completion runs also when no animation joins the transition (animateAlongsideTransition returns NO).
    [dismissal animateAlongsideTransition:nil completion:^(id<UIViewControllerTransitionCoordinatorContext> context) {
        BOOL cancelled = context.isCancelled;
        // The screen no longer reports the transition from here on, so the wait is held by this until the retry runs.
        waiting.retryScheduled = YES;
        // A turn later UIKit has finished the transition: the screens no longer report that they are being dismissed.
        dispatch_async(dispatch_get_main_queue(), ^{
            UIViewController *strongPlayer = weakPlayer;
            if (!strongPlayer) { return; }
            objc_setAssociatedObject(strongPlayer, &HyBidVASTWaitingForInteractiveDismissalKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            UIViewController *host;
            if (onTop) {
                host = [self topViewController];
            } else {
                host = [self topOfScreensPresentedBy:(cancelled ? weakRequested : weakStaying)];
            }
            [self presentPlayer:strongPlayer fromViewController:host onTop:onTop withAd:ad notShownOverVASTAd:notShownOverVASTAd];
        });
    }];
    return YES;
}

+ (void)presentPlayer:(UIViewController *)player
   fromViewController:(UIViewController *)viewController
                onTop:(BOOL)onTop
               withAd:(HyBidAd *)ad
   notShownOverVASTAd:(void (^)(void))notShownOverVASTAd {
    if ([self waitForInteractiveDismissalOfViewController:viewController player:player onTop:onTop withAd:ad notShownOverVASTAd:notShownOverVASTAd]) { return; }
    viewController = [self viewControllerStayingAfterDismissal:viewController];
    if (!player || !viewController || viewController == player) { return; }
    if (player.presentingViewController || player.isBeingPresented) { return; }
    // A present asked for during a transition is queued by UIKit and run when the transition ends, and until then the
    // player reports neither of the states above. A second show() in that window queued a second present of the same
    // player and UIKit threw "already being presented" (iOS 15-17, VMI-1982), so it is ignored while the first waits.
    if ([self isPresentOfPlayerQueued:player]) { return; }
    // A VAST player presented over another VAST full-screen ad never starts playing: it stays at 0 s with no close
    // button while the ad under it keeps playing, so the user is stuck (VMI-1994, seen on iOS 17.5 and 27 simulators).
    // Over MRAID ads it plays and closes normally, so only VAST is refused here. A view controller that is
    // already presenting a VAST ad is left to UIKit, which refuses that present and nothing gets stuck, as on main.
    if ([self isVASTFullScreenAdUnderViewController:viewController]) {
        if (notShownOverVASTAd) { notShownOverVASTAd(); }
        return;
    }
    id<UIViewControllerTransitionCoordinator> transition = viewController.transitionCoordinator;
    if (transition) {
        HyBidVASTQueuedPresent *queued = [HyBidVASTQueuedPresent new];
        queued.host = viewController;
        queued.transition = transition;
        objc_setAssociatedObject(player, &HyBidVASTQueuedPresentKey, queued, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    // The present itself is left to UIKit, also during a transition: it runs it at the same moment as before, ahead of
    // the app's own completion, and drops it when the screen is gone.
    // UIKit runs the completion for accepted and deferred presents and skips it for refused ones.
    [viewController presentViewController:player animated:NO completion:^{
        [[HyBidVASTEventBeaconsManager shared] reportVASTEventWithType:HyBidReportingEventType.SHOW ad:ad];
    }];
}

@end
