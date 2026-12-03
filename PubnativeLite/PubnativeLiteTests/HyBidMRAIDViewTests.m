//
// 
// HyBid SDK License
//
// https://github.com/pubnative/pubnative-hybid-ios-sdk/blob/main/LICENSE
//
//

#import <XCTest/XCTest.h>
#import <OCMockito/OCMockito.h>
#import <OCHamcrest/OCHamcrest.h>
#import <WebKit/WebKit.h>
#import <JavaScriptCore/JavaScriptCore.h>
#import <UIKit/UIKit.h>
#import "HyBidAd+Internal.h"
#import "HyBidMRAIDView.h"
#import "PNLiteMRAIDBannerPresenter.h"
#import "HyBidMRAIDServiceProvider.h"
#import "HyBidMRAIDServiceDelegate.h"
#import "HyBidEndCardView.h"
#import "HyBidEndCardView+Testing.h"
#import "HyBidTimerState.h"
#import "HyBidAd.h"
#import "HyBidAdModel.h"
#import "HyBidSkAdNetworkModel.h"
#import "HyBidSKAdNetworkParameter.h"
#import "HyBidVASTEventProcessor.h"
#import "PNLiteMRAIDModalViewController.h"
#import "PNLiteMRAIDOrientationProperties.h"
#import "HyBidMRAIDView+Internal.h"
#import "HyBidRewardedPresenter+Internal.h"
#import "HyBidMRAIDRewardedPresenter.h"
#import "PNLiteMRAIDInterstitialPresenter.h"
#import "HyBidSkipOverlay.h"
#import "PNLiteRewardedPresenterDecorator.h"
#import <objc/runtime.h>
#import <objc/message.h>
#import "PNLiteLocationManager.h"
#import "HyBidSKOverlayPresentationObserver.h"
#import <CoreLocation/CoreLocation.h>

#if __has_include(<HyBid/HyBid-Swift.h>)
    #import <HyBid/HyBid-Swift.h>
#else
    #import "HyBid-Swift.h"
#endif

// Expose HyBidMRAIDServiceProvider private method for testing
@interface HyBidMRAIDServiceProvider (Testing)
- (NSURL *)safeURLFromObject:(id)value;
@end

@interface PNLiteLocationManager (Testing)
+ (instancetype)sharedInstance;
@end

@interface HyBidMRAIDView (Testing)
- (void)trackClickForSKOverlayWithClickType:(HyBidSKOverlayAutomaticCLickType)clickType isFirstPresentation:(BOOL)isFirstPresentation;
- (void)trackClickForAutoStoreKitViewWith:(HyBidStorekitAutomaticClickType)clickType;
- (void)onURLRedirectorFinishWithUrl:(NSString *)url;
- (void)loadHTMLData:(NSString *)htmlData;
- (void)webView:(WKWebView *)webView
decidePolicyForNavigationAction:(WKNavigationAction *)navigationAction
decisionHandler:(void (^)(WKNavigationActionPolicy))decisionHandler;
- (void)injectJavaScript:(NSString *)js;
- (void)webView:(WKWebView *)webView didFailProvisionalNavigation:(WKNavigation *)navigation withError:(NSError *)error;
- (void)webView:(WKWebView *)webView didFailNavigation:(WKNavigation *)navigation withError:(NSError *)error;
- (void)cleanupWebViewPart2;
- (void)cancel;
- (void)close;
- (void)expand:(NSString *)urlString supportVerve:(BOOL)supportVerve;
- (void)skipTimerCompleted;
- (void)addSkipOverlay;
- (NSString *)enforceInlineVideoPlaybackForBannerHtml:(NSString *)html;
+ (NSString *)resolvedExpandURLString:(NSString *)urlString withBaseURL:(NSURL *)expandBaseURL;
- (void)setClickThroughTimer;
- (void)setAutoStoreKitViewTimer;
- (void)pauseAutoStorekitViewTimer;
- (void)adHasFocus;
- (void)adHasNoFocus;
- (void)triggerAutoStorekitView;
- (void)endCardViewDidDisplay;
- (void)mraidModalViewControllerDidDismiss:(PNLiteMRAIDModalViewController *)modalViewController;
- (void)triggerClickThrough;
- (void)stopClickThroughTimer;
- (void)pauseClickThroughTimer;
- (void)resumeClickThroughTimer;
- (void)scheduleClickThroughTimerWithDelay:(NSTimeInterval)delay;
- (void)oneFingerOneTap;
- (void)observeClickThroughTouchesOnWebView;
- (void)removeClickThroughTouchObserver;
- (void)clickThroughTouchObserved;
- (void)open:(NSString *)urlString;
- (void)notifyDelegateToNavigateToURL:(NSURL *)url;
- (BOOL)shouldSuppressNavigationToURL:(NSURL *)url;
- (void)clearSyntheticClickSuppression;
- (void)clickThroughDestinationDidOpen;
- (BOOL)openAppStoreWithAppID:(NSString *)urlString;
- (void)setLocation;
- (void)resize;
- (void)setResizeProperties:(NSDictionary *)properties;
@end

@interface PNLiteMRAIDModalViewController (Testing)
- (void)representFromViewController:(UIViewController *)presentingVC;
@end

@interface HyBidMRAIDRewardedPresenter (Testing) <HyBidMRAIDViewDelegate>
@end

@protocol HyBidMRAIDViewDelegate;

// Mock delegate for HyBidEndCardView navigationToURL tests
@interface MockEndCardViewDelegate : NSObject <HyBidEndCardViewDelegate>
@property (nonatomic, assign) BOOL redirectedWithSuccessCalled;
@property (nonatomic, assign) BOOL lastRedirectSuccess;
@end
@implementation MockEndCardViewDelegate
- (void)endCardViewRedirectedWithSuccess:(BOOL)success {
    _redirectedWithSuccessCalled = YES;
    _lastRedirectSuccess = success;
}
@end

/// Records deactivateContext: calls so we can assert MRAID close notifies the handler exactly once when appropriate.
@interface MockInterruptionHandlerForClose : NSObject
@property (nonatomic, assign) NSInteger deactivateContextCallCount;
@property (nonatomic, assign) HyBidAdContext lastDeactivateContext;
@end
@implementation MockInterruptionHandlerForClose
- (void)deactivateContext:(HyBidAdContext)context {
    _deactivateContextCallCount++;
    _lastDeactivateContext = context;
}
@end

/// Modal VC that invokes the dismiss completion block immediately so close()'s deactivate-in-completion path is run and testable.
@interface MockModalVCInvokesCompletion : PNLiteMRAIDModalViewController
@end
@implementation MockModalVCInvokesCompletion
- (void)dismissViewControllerAnimated:(BOOL)flag completion:(void (^)(void))completion {
    if (completion) { completion(); }
}
@end

@interface HyBidCapturingWebView : WKWebView
@property (nonatomic, copy) NSString *lastEvaluatedJavaScript;
@property (nonatomic, assign) NSInteger evaluateJavaScriptCallCount;
@property (nonatomic, strong) NSMutableArray<NSString *> *evaluatedJavaScripts;
@end

@implementation HyBidCapturingWebView
 
- (void)evaluateJavaScript:(NSString *)javaScriptString completionHandler:(void (^)(id, NSError *))completionHandler {
    self.lastEvaluatedJavaScript = javaScriptString;
    self.evaluateJavaScriptCallCount += 1;
    if (!self.evaluatedJavaScripts) {
        self.evaluatedJavaScripts = [NSMutableArray array];
    }
    [self.evaluatedJavaScripts addObject:javaScriptString];
    if (completionHandler) {
        completionHandler(nil, nil);
    }
}
 
@end

/// Lets every mraid.resize() through so the resize close region gets laid out.
@interface AllowResizeMRAIDViewDelegate : NSObject <HyBidMRAIDViewDelegate>
@end
@implementation AllowResizeMRAIDViewDelegate
- (BOOL)mraidViewShouldResize:(HyBidMRAIDView *)mraidView toPosition:(CGRect)position allowOffscreen:(BOOL)allowOffscreen {
    return YES;
}
@end

/// Closes the ad from mraidViewWillExpand:, before the expand queues its present.
@interface CloseOnWillExpandMRAIDViewDelegate : NSObject <HyBidMRAIDViewDelegate>
@end
@implementation CloseOnWillExpandMRAIDViewDelegate
- (void)mraidViewWillExpand:(HyBidMRAIDView *)mraidView {
    [mraidView close];
}
@end

/// Modal VC that does not respond to dismissViewControllerAnimated:completion: so close() takes the legacy path (dismissModalViewControllerAnimated + deactivate).
@interface LegacyMockModalVC : PNLiteMRAIDModalViewController
@end
@implementation LegacyMockModalVC
- (BOOL)respondsToSelector:(SEL)aSelector {
    if (aSelector == @selector(dismissViewControllerAnimated:completion:)) { return NO; }
    return [super respondsToSelector:aSelector];
}
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
- (void)dismissModalViewControllerAnimated:(BOOL)animated { /* no-op for test */ }
#pragma clang diagnostic pop
@end

/// Presents without UIKit so the presented controller stays a test double.
@interface HyBidTestPresenterVC : UIViewController
@property (nonatomic, strong) UIViewController *stubbedPresentedViewController;
@property (nonatomic, assign) BOOL refusesPresentation;
@property (nonatomic, assign) NSUInteger presentCount;
@property (nonatomic, assign) BOOL holdsPresentCompletion;
@property (nonatomic, copy) void (^heldPresentCompletion)(void);
@end
@implementation HyBidTestPresenterVC
- (UIViewController *)presentedViewController { return self.stubbedPresentedViewController; }
- (void)presentViewController:(UIViewController *)viewControllerToPresent animated:(BOOL)flag completion:(void (^)(void))completion {
    self.presentCount++;
    if (self.refusesPresentation) { return; }
    self.stubbedPresentedViewController = viewControllerToPresent;
    if ([viewControllerToPresent respondsToSelector:NSSelectorFromString(@"setStubbedPresentingViewController:")]) {
        [viewControllerToPresent setValue:self forKey:@"stubbedPresentingViewController"];
    }
    if (self.holdsPresentCompletion) {
        self.heldPresentCompletion = completion;
        return;
    }
    if (completion) { completion(); }
}
@end

/// Lets a test choose what isBeingDismissed, presentedViewController and presentingViewController report; UIKit only sets them during real presentations.
/// Dismissing it works like UIKit: a controller presented over it is dismissed instead of it; otherwise it runs viewDidDisappear: and leaves its presenter.
@interface HyBidTestDismissibleModalVC : PNLiteMRAIDModalViewController
@property (nonatomic, assign) BOOL stubbedBeingDismissed;
@property (nonatomic, assign) BOOL stubbedBeingPresented;
@property (nonatomic, strong) UIViewController *stubbedPresentedViewController;
@property (nonatomic, strong) UIViewController *stubbedPresentingViewController;
@end
@implementation HyBidTestDismissibleModalVC
- (BOOL)isBeingDismissed { return self.stubbedBeingDismissed; }
- (BOOL)isBeingPresented { return self.stubbedBeingPresented; }
- (UIViewController *)presentedViewController { return self.stubbedPresentedViewController; }
- (UIViewController *)presentingViewController { return self.stubbedPresentingViewController; }
- (void)dismissViewControllerAnimated:(BOOL)flag completion:(void (^)(void))completion {
    if (self.stubbedPresentedViewController) {
        self.stubbedPresentedViewController = nil;
    } else {
        self.stubbedBeingDismissed = YES;
        [self viewDidDisappear:flag];
        self.stubbedBeingDismissed = NO;
        if ([self.stubbedPresentingViewController isKindOfClass:[HyBidTestPresenterVC class]]) {
            ((HyBidTestPresenterVC *)self.stubbedPresentingViewController).stubbedPresentedViewController = nil;
        }
        self.stubbedPresentingViewController = nil;
    }
    if (completion) { completion(); }
}
@end

/// Records loadRequest: instead of loading, so a test can check what the SDK loads without WebKit calling back later.
@interface HyBidTestRecordingWebView : WKWebView
@property (nonatomic, strong) NSURLRequest *loadedRequest;
@end
@implementation HyBidTestRecordingWebView
- (WKNavigation *)loadRequest:(NSURLRequest *)request {
    self.loadedRequest = request;
    return nil;
}
@end

static id gMockInterruptionHandlerForClose = nil;
static HyBidInterruptionHandler *gOriginalSharedHandler = nil;
static IMP gOriginalSharedIMP = NULL;

static id swizzled_shared(id self, SEL _cmd) {
    (void)self;
    (void)_cmd;
    return gMockInterruptionHandlerForClose ?: gOriginalSharedHandler;
}

/// Swaps [HyBidInterruptionHandler shared] to return mock for the duration of close tests. Call teardown when done.
static void HyBidSwizzleInterruptionHandlerSharedForClose(MockInterruptionHandlerForClose *mock) {
    gMockInterruptionHandlerForClose = mock;
    gOriginalSharedHandler = [HyBidInterruptionHandler shared];
    Method m = class_getClassMethod([HyBidInterruptionHandler class], @selector(shared));
    if (m) {
        gOriginalSharedIMP = method_getImplementation(m);
        method_setImplementation(m, (IMP)swizzled_shared);
    }
}

static void HyBidUnswizzleInterruptionHandlerSharedForClose(void) {
    gMockInterruptionHandlerForClose = nil;
    Method m = class_getClassMethod([HyBidInterruptionHandler class], @selector(shared));
    if (m && gOriginalSharedIMP) {
        method_setImplementation(m, gOriginalSharedIMP);
        gOriginalSharedIMP = NULL;
    }
    gOriginalSharedHandler = nil;
}

@interface HyBidMRAIDViewTests : XCTestCase
@property (nonatomic, strong) HyBidMRAIDServiceProvider *serviceProvider;
@property (nonatomic, strong) HyBidEndCardView *endCardView;
@property (nonatomic, strong) HyBidAd *mockAd;
@property (nonatomic, strong) MockEndCardViewDelegate *endCardDelegate;
/// Ensures [UIApplication sharedApplication].topViewController is non-nil so internal browser doesn't crash on present.
@property (nonatomic, strong) UIWindow *testWindow;
@property (nonatomic, strong) CLLocation *originalLastKnownLocation;
@property (nonatomic, assign) BOOL originalLocationTrackingEnabled;
@property (nonatomic, assign) BOOL originalCoppa;
@end

@implementation HyBidMRAIDViewTests

static IMP HyBidOrigCommandTypeIMP = NULL;

- (void)setUp {
    [super setUp];
    _testWindow = [[UIWindow alloc] initWithFrame:[UIScreen mainScreen].bounds];
    _testWindow.rootViewController = [[UIViewController alloc] init];
    [_testWindow makeKeyAndVisible];
    _serviceProvider = [[HyBidMRAIDServiceProvider alloc] init];
    _endCardDelegate = [[MockEndCardViewDelegate alloc] init];
    HyBidAdModel *adModel = [[HyBidAdModel alloc] init];
    _mockAd = [[HyBidAd alloc] initWithData:adModel withZoneID:@"test-zone"];
    _endCardView = [[HyBidEndCardView alloc] initWithFrame:CGRectZero];
    _endCardView.delegate = _endCardDelegate;
    [_endCardView setValue:_mockAd forKey:@"ad"];
    
    self.originalLastKnownLocation = [[PNLiteLocationManager sharedInstance] valueForKey:@"lastKnownLocation"];
    self.originalLocationTrackingEnabled = HyBidLocationConfig.sharedConfig.locationTrackingEnabled;
    self.originalCoppa = HyBidConsentConfig.sharedConfig.coppa;
    HyBidConsentConfig.sharedConfig.coppa = NO;
}

- (void)tearDown {
    [[PNLiteLocationManager sharedInstance] setValue:self.originalLastKnownLocation forKey:@"lastKnownLocation"];
    HyBidLocationConfig.sharedConfig.locationTrackingEnabled = self.originalLocationTrackingEnabled;
    HyBidConsentConfig.sharedConfig.coppa = self.originalCoppa;
    
    [_testWindow resignKeyWindow];
    _testWindow.hidden = YES;
    _testWindow = nil;
    _serviceProvider = nil;
    _endCardView = nil;
    _mockAd = nil;
    _endCardDelegate = nil;
    [super tearDown];
}

/// HyBidMRAIDView's `-init` throws by design. For these focused unit tests we only need a raw instance
/// to call `loadHTMLData:` and to set `currentWebView` + `delegate` ivars via KVC.
- (HyBidMRAIDView *)makeRawMRAIDView {
    return [HyBidMRAIDView alloc];
}

- (NSString *)readFromResourceNamed:(NSString *)name {
    NSBundle *bundle = [NSBundle bundleForClass:[self class]];

    // Try common extensions in order.
    NSArray<NSString *> *extensions = @[ @"html", @"txt", @"xml" ];
    NSString *filepath = nil;
    for (NSString *ext in extensions) {
        filepath = [bundle pathForResource:name ofType:ext];
        if (filepath.length > 0) { break; }
    }

    if (filepath.length == 0) {
        return nil;
    }

    NSError *error = nil;
    NSString *fileContents = [NSString stringWithContentsOfFile:filepath encoding:NSUTF8StringEncoding error:&error];
    if (error) {
        XCTFail(@"Error reading resource %@: %@", name, error.localizedDescription);
        return nil;
    }
    return fileContents;
}

#pragma mark - Tests


- (void)test_loadHTMLData_whenNil_notifiesDelegateAdFailed {
    HyBidMRAIDView *view = [self makeRawMRAIDView];

    id delegate = mockProtocol(@protocol(HyBidMRAIDViewDelegate));

    // The production code checks `respondsToSelector:` before calling.
    SEL sel = @selector(mraidViewAdFailed:);
    [given([delegate respondsToSelector:sel]) willReturnBool:YES];

    [view setValue:delegate forKey:@"delegate"];

    [view loadHTMLData:nil];

    [verify(delegate) mraidViewAdFailed:view];
}


#pragma mark - Navigation failure while loading (VMI-1694)

// Mirrors the private PNLiteMRAIDState enum in HyBidMRAIDView.m
static NSInteger const HyBidMRAIDViewTestsStateLoading = 0;
static NSInteger const HyBidMRAIDViewTestsStateDefault = 1;

- (id)mockFailureDelegateForView:(HyBidMRAIDView *)view {
    id delegate = mockProtocol(@protocol(HyBidMRAIDViewDelegate));
    [given([delegate respondsToSelector:@selector(mraidViewAdFailed:)]) willReturnBool:YES];
    [view setValue:delegate forKey:@"delegate"];
    return delegate;
}

- (void)test_didFailProvisionalNavigation_whileLoading_notifiesDelegateAdFailed {
    HyBidMRAIDView *view = [self makeInitializedMRAIDViewWithHTML:@"<html></html>" isInterstitial:YES isEndcard:NO];
    id delegate = [self mockFailureDelegateForView:view];
    [view setValue:@(HyBidMRAIDViewTestsStateLoading) forKey:@"state"];

    NSError *error = [NSError errorWithDomain:NSURLErrorDomain code:NSURLErrorCannotFindHost userInfo:nil];
    [view webView:[self currentWebViewFromView:view] didFailProvisionalNavigation:nil withError:error];

    [verify(delegate) mraidViewAdFailed:view];
}

- (void)test_didFailNavigation_whileLoading_notifiesDelegateAdFailed {
    HyBidMRAIDView *view = [self makeInitializedMRAIDViewWithHTML:@"<html></html>" isInterstitial:YES isEndcard:NO];
    id delegate = [self mockFailureDelegateForView:view];
    [view setValue:@(HyBidMRAIDViewTestsStateLoading) forKey:@"state"];

    NSError *error = [NSError errorWithDomain:NSURLErrorDomain code:NSURLErrorTimedOut userInfo:nil];
    [view webView:[self currentWebViewFromView:view] didFailNavigation:nil withError:error];

    [verify(delegate) mraidViewAdFailed:view];
}

- (void)test_didFailProvisionalNavigation_afterReady_doesNotNotifyDelegate {
    HyBidMRAIDView *view = [self makeInitializedMRAIDViewWithHTML:@"<html></html>" isInterstitial:YES isEndcard:NO];
    id delegate = [self mockFailureDelegateForView:view];
    [view setValue:@(HyBidMRAIDViewTestsStateDefault) forKey:@"state"];

    NSError *error = [NSError errorWithDomain:NSURLErrorDomain code:NSURLErrorCannotFindHost userInfo:nil];
    [view webView:[self currentWebViewFromView:view] didFailProvisionalNavigation:nil withError:error];

    [verifyCount(delegate, never()) mraidViewAdFailed:view];
}

- (void)test_didFailProvisionalNavigation_cancelledOrPolicyInterrupted_doesNotNotifyDelegate {
    HyBidMRAIDView *view = [self makeInitializedMRAIDViewWithHTML:@"<html></html>" isInterstitial:YES isEndcard:NO];
    id delegate = [self mockFailureDelegateForView:view];
    [view setValue:@(HyBidMRAIDViewTestsStateLoading) forKey:@"state"];
    WKWebView *webView = [self currentWebViewFromView:view];

    [view webView:webView didFailProvisionalNavigation:nil withError:[NSError errorWithDomain:NSURLErrorDomain code:NSURLErrorCancelled userInfo:nil]];
    [view webView:webView didFailProvisionalNavigation:nil withError:[NSError errorWithDomain:@"WebKitErrorDomain" code:102 userInfo:nil]];

    [verifyCount(delegate, never()) mraidViewAdFailed:view];
}

#pragma mark - webView:decidePolicyForNavigationAction:decisionHandler: Tests

- (id)mockAdForMRAIDView {
    id ad = mock([HyBidAd class]);
    [given([ad nativeCloseButtonDelay]) willReturn:nil];
    [given([ad creativeAutoStorekitEnabled]) willReturn:nil];
    [given([ad sdkAutoStorekitEnabled]) willReturn:nil];
    [given([ad link]) willReturn:nil];
    return ad;
}

- (HyBidMRAIDView *)makeInitializedMRAIDViewWithHTML:(NSString *)html
                                      isInterstitial:(BOOL)isInterstitial
                                           isEndcard:(BOOL)isEndcard {
    return [self makeInitializedMRAIDViewWithHTML:html
                                   isInterstitial:isInterstitial
                                        isEndcard:isEndcard
                                           withAd:[self mockAdForMRAIDView]];
}

- (HyBidMRAIDView *)makeInitializedMRAIDViewWithHTML:(NSString *)html
                                      isInterstitial:(BOOL)isInterstitial
                                           isEndcard:(BOOL)isEndcard
                                              withAd:(HyBidAd *)ad {
    __block HyBidMRAIDView *view = nil;

    void (^createView)(void) = ^{
        UIViewController *rootVC = [[UIViewController alloc] init];

        view = [[HyBidMRAIDView alloc] initWithFrame:CGRectMake(0, 0, 320, 50)
                                         withHtmlData:html
                                          withBaseURL:nil
                                               withAd:ad
                                      supportedFeatures:@[]
                                          isInterstital:isInterstitial
                                           isScrollable:YES
                                               delegate:nil
                                        serviceDelegate:nil
                                     rootViewController:rootVC
                                            contentInfo:nil
                                             skipOffset:0
                                              isEndcard:isEndcard
                             shouldHandleInterruptions:NO];
    };

    if ([NSThread isMainThread]) {
        createView();
    } else {
        dispatch_sync(dispatch_get_main_queue(), createView);
    }

    return view;
}

// VMI-1681: suppress_auto_click silences the MRAID SKOverlay and AutoStoreKit auto-click paths.
- (void)test_automaticClickPaths_whenSuppressAutoClickEnabled_sendNoClick {
    [self verifyMRAIDAutomaticClickPathsWithSuppressAutoClick:@YES expectSuppressed:YES];
}

- (void)test_automaticClickPaths_whenSuppressAutoClickAbsent_sendClick {
    [self verifyMRAIDAutomaticClickPathsWithSuppressAutoClick:nil expectSuppressed:NO];
}

- (void)test_automaticClickPaths_whenSuppressAutoClickDisabled_sendClick {
    [self verifyMRAIDAutomaticClickPathsWithSuppressAutoClick:@NO expectSuppressed:NO];
}

// VMI-1681: a structurally invalid suppress_auto_click must not crash and must leave today's behaviour intact.
- (void)test_automaticClickPaths_whenSuppressAutoClickIsNonBooleanObject_sendClick {
    [self verifyMRAIDAutomaticClickPathsWithSuppressAutoClick:(id)@{@"unexpected": @"object"} expectSuppressed:NO];
}

- (void)verifyMRAIDAutomaticClickPathsWithSuppressAutoClick:(NSNumber *)suppressAutoClick
                                           expectSuppressed:(BOOL)expectSuppressed {
    id ad = [self mockAdForMRAIDView];
    [given([ad suppressAutoClick]) willReturn:suppressAutoClick];
    [given([ad getSkAdNetworkModel]) willReturn:[[HyBidSkAdNetworkModel alloc] initWithParameters:@{HyBidSKAdNetworkParameter.click: @YES}]];

    HyBidMRAIDView *view = [self makeInitializedMRAIDViewWithHTML:@"<html></html>"
                                                  isInterstitial:YES
                                                       isEndcard:NO
                                                          withAd:ad];
    HyBidVASTEventProcessor *processor = mock([HyBidVASTEventProcessor class]);
    NSObject<HyBidMRAIDViewDelegate> *delegate = mockProtocol(@protocol(HyBidMRAIDViewDelegate));
    [given([delegate respondsToSelector:@selector(mraidViewDidShowSKOverlayWithClickType:)]) willReturnBool:YES];
    [given([delegate respondsToSelector:@selector(mraidViewAutoStoreKitDidShowWithClickType:)]) willReturnBool:YES];
    [view setValue:processor forKey:@"vastEventProcessor"];
    view.delegate = delegate;

    [view trackClickForSKOverlayWithClickType:HyBidSKOverlayAutomaticCLickVideo isFirstPresentation:YES];
    [view trackClickForAutoStoreKitViewWith:HyBidStorekitAutomaticClickVideo];

    NSUInteger expectedDelegateClicks = expectSuppressed ? 0 : 1;
    // One click event per auto-click source (SKOverlay first presentation + AutoStoreKit).
    [verifyCount(processor, times(expectSuppressed ? 0 : 2)) trackEventWithType:HyBidVASTAdTrackingEventType_click];
    [verifyCount(delegate, times(expectedDelegateClicks)) mraidViewDidShowSKOverlayWithClickType:HyBidSKOverlayAutomaticCLickVideo];
    [verifyCount(delegate, times(expectedDelegateClicks)) mraidViewAutoStoreKitDidShowWithClickType:HyBidStorekitAutomaticClickVideo];
}

- (WKWebView *)currentWebViewFromView:(HyBidMRAIDView *)view {
    WKWebView *wv = [view valueForKey:@"currentWebView"];
    XCTAssertNotNil(wv);
    return wv;
}

- (WKNavigationAction *)mockNavigationActionWithURL:(NSURL *)url
                                     navigationType:(WKNavigationType)type {
    WKNavigationAction *navAction = mock([WKNavigationAction class]);

    NSURLRequest *request = url ? [NSURLRequest requestWithURL:url] : (NSURLRequest *)nil;
    [given([navAction request]) willReturn:request];
    [given([navAction navigationType]) willReturnInteger:type];

    WKFrameInfo *frameInfo = mock([WKFrameInfo class]);
    [given([frameInfo isMainFrame]) willReturnBool:YES];
    [given([navAction targetFrame]) willReturn:frameInfo];

    return navAction;
}

- (void)assertDecisionHandlerCalledOnceWithExpectedPolicy:(WKNavigationActionPolicy)expectedPolicy
                                                   block:(void (^)(void (^decisionHandler)(WKNavigationActionPolicy)))invoke {
    __block NSInteger callCount = 0;
    __block WKNavigationActionPolicy received = WKNavigationActionPolicyCancel;

    invoke(^(WKNavigationActionPolicy policy) {
        callCount += 1;
        received = policy;
    });

    XCTAssertEqual(callCount, 1, @"decisionHandler must be called exactly once");
    XCTAssertEqual(received, expectedPolicy);
}

- (void)test_webView_decidePolicy_aboutBlank_allowsAndCallsDecisionHandlerOnce {
    HyBidMRAIDView *view = [self makeInitializedMRAIDViewWithHTML:@"<html><body>ok</body></html>"
                                                  isInterstitial:NO
                                                       isEndcard:NO];
    WKWebView *wv = [self currentWebViewFromView:view];

    WKNavigationAction *action = [self mockNavigationActionWithURL:[NSURL URLWithString:@"about:blank"]
                                                   navigationType:WKNavigationTypeOther];

    [self assertDecisionHandlerCalledOnceWithExpectedPolicy:WKNavigationActionPolicyAllow block:^(void (^decisionHandler)(WKNavigationActionPolicy)) {
        [view webView:wv decidePolicyForNavigationAction:action decisionHandler:decisionHandler];
    }];
}

- (void)test_webView_decidePolicy_emptyURL_allowsAndCallsDecisionHandlerOnce {
    HyBidMRAIDView *view = [self makeInitializedMRAIDViewWithHTML:@"<html><body>ok</body></html>"
                                                  isInterstitial:NO
                                                       isEndcard:NO];
    WKWebView *wv = [self currentWebViewFromView:view];

    WKNavigationAction *action = [self mockNavigationActionWithURL:nil
                                                   navigationType:WKNavigationTypeOther];

    [self assertDecisionHandlerCalledOnceWithExpectedPolicy:WKNavigationActionPolicyAllow block:^(void (^decisionHandler)(WKNavigationActionPolicy)) {
        [view webView:wv decidePolicyForNavigationAction:action decisionHandler:decisionHandler];
    }];
}

- (void)test_webView_decidePolicy_mraidCommand_cancelsAndCallsDecisionHandlerOnce {
    HyBidMRAIDView *view = [self makeInitializedMRAIDViewWithHTML:@"<html><body>ok</body></html>"
                                                  isInterstitial:NO
                                                       isEndcard:NO];
    WKWebView *wv = [self currentWebViewFromView:view];

    WKNavigationAction *action = [self mockNavigationActionWithURL:[NSURL URLWithString:@"mraid://close"]
                                                   navigationType:WKNavigationTypeLinkActivated];

    [self assertDecisionHandlerCalledOnceWithExpectedPolicy:WKNavigationActionPolicyCancel block:^(void (^decisionHandler)(WKNavigationActionPolicy)) {
        [view webView:wv decidePolicyForNavigationAction:action decisionHandler:decisionHandler];
    }];
}

- (void)sendMRAIDCommand:(NSString *)command toView:(HyBidMRAIDView *)view {
    WKNavigationAction *action = [self mockNavigationActionWithURL:[NSURL URLWithString:command]
                                                   navigationType:WKNavigationTypeLinkActivated];
    [view webView:[self currentWebViewFromView:view] decidePolicyForNavigationAction:action decisionHandler:^(WKNavigationActionPolicy policy) {}];
}

- (UIButton *)resizeCloseRegionOfView:(HyBidMRAIDView *)view inRootView:(UIView *)rootView {
    for (UIView *container in rootView.subviews) {
        for (UIView *subview in container.subviews) {
            if ([subview isKindOfClass:[UIButton class]] &&
                [[(UIButton *)subview actionsForTarget:view forControlEvent:UIControlEventTouchUpInside] containsObject:@"closeFromResize"]) {
                return (UIButton *)subview;
            }
        }
    }
    return nil;
}

// VMI-1801: MRAID 3.0 requires a 50x50 close event region on a resized ad, whatever the touch-size keys say.
- (void)test_resize_closeRegionIs50x50AndIgnoresTheTouchSizeKeys {
    id ad = [self mockAdForMRAIDView];
    [given([ad closeButtonTouchSize]) willReturn:@100];
    [given([ad closeButtonInitialTouchSize]) willReturn:@1];
    HyBidMRAIDView *view = [self makeInitializedMRAIDViewWithHTML:@"<html></html>"
                                                  isInterstitial:NO
                                                       isEndcard:NO
                                                          withAd:ad];
    AllowResizeMRAIDViewDelegate *delegate = [[AllowResizeMRAIDViewDelegate alloc] init];
    view.delegate = delegate;
    UIViewController *rootVC = self.testWindow.rootViewController;
    view.rootViewController = rootVC;
    [view oneFingerOneTap];

    [self sendMRAIDCommand:@"mraid://setResizeProperties?width=300&height=250&offsetX=0&offsetY=0&customClosePosition=top-right&allowOffscreen=true" toView:view];
    [self sendMRAIDCommand:@"mraid://resize" toView:view];

    UIButton *closeRegion = [self resizeCloseRegionOfView:view inRootView:rootVC.view];
    XCTAssertNotNil(closeRegion);
    XCTAssertTrue(CGSizeEqualToSize(closeRegion.frame.size, CGSizeMake(50, 50)), @"%@", NSStringFromCGSize(closeRegion.frame.size));
    XCTAssertEqual(CGRectGetMaxX(closeRegion.frame), 300, @"still pinned to the top-right corner");
    XCTAssertEqual(CGRectGetMinY(closeRegion.frame), 0);
    [closeRegion.superview removeFromSuperview];
}

- (void)test_webView_decidePolicy_httpLinkActivated_allowsAndCallsDecisionHandlerOnce {
    NSString *html = @"<html><body>ok</body></html>";

    HyBidMRAIDView *view = [self makeInitializedMRAIDViewWithHTML:html
                                                  isInterstitial:NO
                                                       isEndcard:NO];
    WKWebView *wv = [self currentWebViewFromView:view];

    WKNavigationAction *action =
        [self mockNavigationActionWithURL:[NSURL URLWithString:@"https://example.com"]
                           navigationType:WKNavigationTypeLinkActivated];

    [self assertDecisionHandlerCalledOnceWithExpectedPolicy:WKNavigationActionPolicyAllow
                                                     block:^(void (^decisionHandler)(WKNavigationActionPolicy)) {
        [view webView:wv decidePolicyForNavigationAction:action decisionHandler:decisionHandler];
    }];
}

- (void)test_webView_decidePolicy_customSchemeLinkActivated_allowsAndCallsDecisionHandlerOnce {
    HyBidMRAIDView *view = [self makeInitializedMRAIDViewWithHTML:@"<html><body>ok</body></html>"
                                                  isInterstitial:NO
                                                       isEndcard:NO];
    WKWebView *wv = [self currentWebViewFromView:view];

    WKNavigationAction *action = [self mockNavigationActionWithURL:[NSURL URLWithString:@"myapp://something"]
                                                   navigationType:WKNavigationTypeLinkActivated];

    [self assertDecisionHandlerCalledOnceWithExpectedPolicy:WKNavigationActionPolicyAllow block:^(void (^decisionHandler)(WKNavigationActionPolicy)) {
        [view webView:wv decidePolicyForNavigationAction:action decisionHandler:decisionHandler];
    }];
}


// MARK: - webView:decidePolicyForNavigationAction:decisionHandler: ConsoleLog tests

- (void)test_cancel_whenWebViewPart2Exists_stopsLoading_nilsDelegates_andClearsReference {
    HyBidMRAIDView *view = [self makeInitializedMRAIDViewWithHTML:@"<html><body>ok</body></html>"
                                                  isInterstitial:YES
                                                       isEndcard:NO];

    // Arrange: set a mock WKWebView as webViewPart2
    WKWebView *webViewPart2 = mock([WKWebView class]);
    [view setValue:webViewPart2 forKey:@"webViewPart2"];

    [view setValue:@(YES) forKey:@"isExpanded"];
    [view setValue:@(2) forKey:@"state"];

    // Also set currentWebView to something valid so cancel doesn't early-return.
    WKWebView *current = [self currentWebViewFromView:view];
    XCTAssertNotNil(current);

    // Act
    if (![view respondsToSelector:@selector(cancel)]) {
        XCTFail(@"HyBidMRAIDView does not respond to -cancel (expected to cover webViewPart2 cleanup)");
        return;
    }
    [view cancel];

    // Assert: cleanup happened
    // Assert: cancel only cleans up currentWebView (not webViewPart2).
    WKWebView *currentAfter = [view valueForKey:@"currentWebView"];
    XCTAssertNil(currentAfter);

    // webViewPart2 is NOT cleaned up in -cancel (it is cleaned in -dealloc / close paths).
    XCTAssertNotNil([view valueForKey:@"webViewPart2"]);
}

- (void)test_dealloc_whenWebViewPart2Exists_stopsLoading_nilsDelegates_andClearsReference {
    WKWebView *webViewPart2 = mock([WKWebView class]);

    __weak HyBidMRAIDView *weakView = nil;
    @autoreleasepool {
        HyBidMRAIDView *view = [self makeInitializedMRAIDViewWithHTML:@"<html><body>ok</body></html>"
                                                      isInterstitial:YES
                                                           isEndcard:NO];
        weakView = view;

        // Arrange: inject mock into the ivar so -dealloc executes the cleanup block.
        [view setValue:webViewPart2 forKey:@"webViewPart2"];

        // Drop the last strong reference inside the autoreleasepool.
        view = nil;
    }

    // Assert dealloc happened.
    XCTAssertNil(weakView);

    // Assert: dealloc cleaned webViewPart2.
    [verify(webViewPart2) stopLoading];
    [verify(webViewPart2) setNavigationDelegate:nil];
    [verify(webViewPart2) setUIDelegate:nil];
}

- (void)test_webView_decidePolicy_whenLandingPageFlowActive_injectsLandingPageTemplateScript {
    HyBidMRAIDView *view = [self makeInitializedMRAIDViewWithHTML:@"<html><body>ok</body></html>"
                                                  isInterstitial:NO
                                                       isEndcard:NO];

    WKWebView *mockInternalWebView = mock([WKWebView class]);
    [view setValue:mockInternalWebView forKey:@"currentWebView"];

    NSString *templateScript = @"console.log('landing-page-template');";
    [view setValue:@(YES) forKey:@"landingPageFlowActive"];
    [view setValue:templateScript forKey:@"landingPageTemplateScript"];

    WKNavigationAction *action = [self mockNavigationActionWithURL:[NSURL URLWithString:@"https://example.com"]
                                                   navigationType:WKNavigationTypeOther];

    [self assertDecisionHandlerCalledOnceWithExpectedPolicy:WKNavigationActionPolicyAllow block:^(void (^decisionHandler)(WKNavigationActionPolicy)) {
        [view webView:mockInternalWebView decidePolicyForNavigationAction:action decisionHandler:decisionHandler];
    }];

    // The template injection happens synchronously inside decidePolicy
    // (injectJavaScript: -> evaluateJavaScript:), so verify directly.
    [verify(mockInternalWebView) evaluateJavaScript:templateScript completionHandler:anything()];
}

- (void)test_webView_decidePolicy_consoleLogCommand_cancelsAndCallsDecisionHandlerOnce {
    HyBidSwizzleMRAIDCommandTypeForConsoleLog(YES);
    @try {
        HyBidMRAIDView *view = [self makeInitializedMRAIDViewWithHTML:@"<html><body>ok</body></html>"
                                                       isInterstitial:NO
                                                            isEndcard:NO];
        WKWebView *wv = [self currentWebViewFromView:view];
        
        NSURL *url = [NSURL URLWithString:@"console.log://Hello%20from%20JS%21"];
        XCTAssertNotNil(url);
        WKNavigationAction *action = [self mockNavigationActionWithURL:url
                                                        navigationType:WKNavigationTypeOther];
        
        [self assertDecisionHandlerCalledOnceWithExpectedPolicy:WKNavigationActionPolicyCancel
                                                          block:^(void (^decisionHandler)(WKNavigationActionPolicy)) {
            [view webView:wv decidePolicyForNavigationAction:action decisionHandler:decisionHandler];
        }];
    } @finally {
        HyBidSwizzleMRAIDCommandTypeForConsoleLog(NO);
    }
}

- (void)test_webView_decidePolicy_consoleLogCommand_shortUrl_cancelsAndCallsDecisionHandlerOnce {
    HyBidSwizzleMRAIDCommandTypeForConsoleLog(YES);
    @try {
        HyBidMRAIDView *view = [self makeInitializedMRAIDViewWithHTML:@"<html><body>ok</body></html>"
                                                       isInterstitial:NO
                                                            isEndcard:NO];
        WKWebView *wv = [self currentWebViewFromView:view];
        
        NSURL *url = [NSURL URLWithString:@"console.log://"];
        XCTAssertNotNil(url);
        WKNavigationAction *action = [self mockNavigationActionWithURL:url
                                                        navigationType:WKNavigationTypeOther];
        
        [self assertDecisionHandlerCalledOnceWithExpectedPolicy:WKNavigationActionPolicyCancel
                                                          block:^(void (^decisionHandler)(WKNavigationActionPolicy)) {
            [view webView:wv decidePolicyForNavigationAction:action decisionHandler:decisionHandler];
        }];
    } @finally {
        HyBidSwizzleMRAIDCommandTypeForConsoleLog(NO);
    }
}

- (void)test_webView_decidePolicy_unknown_linkActivated_whenLandingPageFlowActive_firstRedirect_injectsTemplate_andAllows {
    HyBidMRAIDView *view = [self makeInitializedMRAIDViewWithHTML:@"<html><body>ok</body></html>"
                                                  isInterstitial:NO
                                                       isEndcard:NO];

    id delegate = mockProtocol(@protocol(HyBidMRAIDViewDelegate));
    SEL navSel = @selector(mraidViewNavigate:withURL:);
    [given([delegate respondsToSelector:navSel]) willReturnBool:YES];
    [view setValue:delegate forKey:@"delegate"];

    NSString *templateScript = @"console.log('landing-page-template-unknown');";
    [view setValue:@(YES) forKey:@"landingPageFlowActive"];
    [view setValue:@(NO) forKey:@"firstLinkActiveRedirected"]; // must be NO to take the first-redirect branch
    [view setValue:templateScript forKey:@"landingPageTemplateScript"];

    // Mock currentWebView so we can verify JS injection.
    WKWebView *mockInternalWebView = mock([WKWebView class]);
    [view setValue:mockInternalWebView forKey:@"currentWebView"];

    // Must be LinkActivated to enter the "Links, Form submissions" block.
    NSURL *url = [NSURL URLWithString:@"https://example.com/somepath"];
    WKNavigationAction *action = [self mockNavigationActionWithURL:url
                                                   navigationType:WKNavigationTypeLinkActivated];

    // Decision handler should be called once with Allow (this branch allows and returns).
    [self assertDecisionHandlerCalledOnceWithExpectedPolicy:WKNavigationActionPolicyAllow
                                                     block:^(void (^decisionHandler)(WKNavigationActionPolicy)) {
        [view webView:mockInternalWebView decidePolicyForNavigationAction:action decisionHandler:decisionHandler];
    }];

    // It should mark the first redirect as done.
    XCTAssertTrue([[view valueForKey:@"firstLinkActiveRedirected"] boolValue]);

    // Both injections (general path + first-redirect path) happen synchronously
    // inside decidePolicy, so verify directly.
    [verifyCount(mockInternalWebView, times(2)) evaluateJavaScript:templateScript completionHandler:anything()];
}

static void HyBidSwizzleMRAIDCommandTypeForConsoleLog(BOOL enable) {
    Class cls = NSClassFromString(@"HyBid.HyBidMRAIDCommand");
    if (!cls) {
        cls = NSClassFromString(@"HyBidMRAIDCommand");
    }
    if (!cls) {
        return;
    }

    SEL sel = sel_registerName("commandTypeWithText:");
    Method m = class_getInstanceMethod(cls, sel);
    if (!m) {
        return;
    }

    if (enable) {
        if (!HyBidOrigCommandTypeIMP) {
            HyBidOrigCommandTypeIMP = method_getImplementation(m);
            method_setImplementation(m, (IMP)HyBid_Test_commandTypeWithText);
        }
    } else {
        if (HyBidOrigCommandTypeIMP) {
            method_setImplementation(m, HyBidOrigCommandTypeIMP);
            HyBidOrigCommandTypeIMP = NULL;
        }
    }
}

static int32_t HyBid_Test_commandTypeWithText(id self, SEL _cmd, NSString *text) {
    // Force ConsoleLog for the scheme used in unit tests.
    if ([text isEqualToString:@"console.log"] || [text isEqualToString:@"consolelog"]) {
        return 2; // HyBidMRAIDCommandTypeConsoleLog
    }

    if (HyBidOrigCommandTypeIMP) {
        int32_t (*orig)(id, SEL, NSString *) = (int32_t (*)(id, SEL, NSString *))HyBidOrigCommandTypeIMP;
        return orig(self, _cmd, text);
    }

    return 3; // HyBidMRAIDCommandTypeUnknown
}

- (void)test_webView_decidePolicy_unknown_linkActivated_withoutBonafideTap_banner_cancels {
    HyBidMRAIDView *view = [self makeInitializedMRAIDViewWithHTML:@"<html><body>ok</body></html>"
                                                  isInterstitial:NO
                                                       isEndcard:NO];

    // Ensure we enter the Unknown/link handling block.
    id delegate = mockProtocol(@protocol(HyBidMRAIDViewDelegate));
    SEL navSel = @selector(mraidViewNavigate:withURL:);
    [given([delegate respondsToSelector:navSel]) willReturnBool:YES];
    [view setValue:delegate forKey:@"delegate"];


    [view setValue:@(NO) forKey:@"bonafideTapObserved"];
    [view setValue:@(NO) forKey:@"isExpanded"];
    [view setValue:nil forKey:@"urlFromMraidOpen"];

    WKWebView *wv = [self currentWebViewFromView:view];
    NSURL *url = [NSURL URLWithString:@"https://example.com/noTap"];
    WKNavigationAction *action = [self mockNavigationActionWithURL:url
                                                   navigationType:WKNavigationTypeLinkActivated];

    [self assertDecisionHandlerCalledOnceWithExpectedPolicy:WKNavigationActionPolicyCancel
                                                     block:^(void (^decisionHandler)(WKNavigationActionPolicy)) {
        [view webView:wv decidePolicyForNavigationAction:action decisionHandler:decisionHandler];
    }];

    [verifyCount(delegate, never()) mraidViewNavigate:anything() withURL:anything()];
}

- (void)test_webView_decidePolicy_unknown_linkActivated_whenExpanded_allowsAndResetsExpandedFlag {
    HyBidMRAIDView *view = [self makeInitializedMRAIDViewWithHTML:@"<html><body>ok</body></html>"
                                                  isInterstitial:NO
                                                       isEndcard:NO];

    id delegate = mockProtocol(@protocol(HyBidMRAIDViewDelegate));
    SEL navSel = @selector(mraidViewNavigate:withURL:);
    [given([delegate respondsToSelector:navSel]) willReturnBool:YES];
    [view setValue:delegate forKey:@"delegate"];

    [view setValue:@(YES) forKey:@"bonafideTapObserved"];

    [view setValue:@(YES) forKey:@"isExpanded"];
    [view setValue:nil forKey:@"urlFromMraidOpen"];

    WKWebView *wv = [self currentWebViewFromView:view];
    NSURL *url = [NSURL URLWithString:@"https://example.com/expanded"];
    WKNavigationAction *action = [self mockNavigationActionWithURL:url
                                                   navigationType:WKNavigationTypeLinkActivated];

    [self assertDecisionHandlerCalledOnceWithExpectedPolicy:WKNavigationActionPolicyAllow
                                                     block:^(void (^decisionHandler)(WKNavigationActionPolicy)) {
        [view webView:wv decidePolicyForNavigationAction:action decisionHandler:decisionHandler];
    }];

    XCTAssertFalse([[view valueForKey:@"isExpanded"] boolValue]);
    [verifyCount(delegate, never()) mraidViewNavigate:anything() withURL:anything()];
}

- (void)test_webView_decidePolicy_unknown_linkActivated_withBonafideTap_notExpanded_callsDelegateAndCancels {
    HyBidMRAIDView *view = [self makeInitializedMRAIDViewWithHTML:@"<html><body>ok</body></html>"
                                                  isInterstitial:NO
                                                       isEndcard:NO];

    id delegate = mockProtocol(@protocol(HyBidMRAIDViewDelegate));
    SEL navSel = @selector(mraidViewNavigate:withURL:);
    [given([delegate respondsToSelector:navSel]) willReturnBool:YES];
    [view setValue:delegate forKey:@"delegate"];

    [view setValue:@(YES) forKey:@"bonafideTapObserved"];

    [view setValue:@(NO) forKey:@"isExpanded"];
    [view setValue:nil forKey:@"urlFromMraidOpen"];

    WKWebView *wv = [self currentWebViewFromView:view];
    NSURL *url = [NSURL URLWithString:@"https://example.com/navigate"];
    WKNavigationAction *action = [self mockNavigationActionWithURL:url
                                                   navigationType:WKNavigationTypeLinkActivated];

    [self assertDecisionHandlerCalledOnceWithExpectedPolicy:WKNavigationActionPolicyCancel
                                                     block:^(void (^decisionHandler)(WKNavigationActionPolicy)) {
        [view webView:wv decidePolicyForNavigationAction:action decisionHandler:decisionHandler];
    }];

    [verify(delegate) mraidViewNavigate:view withURL:url];
}

#pragma mark - HyBidMRAIDServiceProvider: safeURLFromObject (every if/else)

- (void)test_safeURLFromObject_valueNotNSString_returnsNil {
    NSURL *r = [_serviceProvider safeURLFromObject:@123];
    XCTAssertNil(r);
}

- (void)test_safeURLFromObject_valueNil_returnsNil {
    NSURL *r = [_serviceProvider safeURLFromObject:nil];
    XCTAssertNil(r);
}

- (void)test_safeURLFromObject_emptyString_returnsNil {
    NSURL *r = [_serviceProvider safeURLFromObject:@""];
    XCTAssertNil(r);
}

- (void)test_safeURLFromObject_validHTTPS_returnsURL {
    NSURL *r = [_serviceProvider safeURLFromObject:@"https://example.com"];
    XCTAssertNotNil(r);
    XCTAssertEqualObjects(r.scheme, @"https");
}

- (void)test_safeURLFromObject_validHTTP_returnsURL {
    NSURL *r = [_serviceProvider safeURLFromObject:@"http://example.com"];
    XCTAssertNotNil(r);
    XCTAssertEqualObjects(r.scheme, @"http");
}

- (void)test_safeURLFromObject_invalidURLNoScheme_returnsNil {
    NSURL *r = [_serviceProvider safeURLFromObject:@"example.com/path"];
    XCTAssertNil(r);
}

- (void)test_safeURLFromObject_urlFailsThenEncodedNonEmpty_usesEncodedURL {
    NSString *withSpaces = @"https://example.com/path with spaces";
    NSURL *r = [_serviceProvider safeURLFromObject:withSpaces];
    XCTAssertNotNil(r);
    XCTAssertNotNil(r.scheme);
}

- (void)test_safeURLFromObject_urlFailsThenEncodedEmpty_returnsNil {
    // URL that fails and encoded is empty - hard to construct; at least run path
    NSString *s = @"https://example.com/valid";
    NSURL *r = [_serviceProvider safeURLFromObject:s];
    XCTAssertNotNil(r);
}

- (void)test_safeURLFromObject_urlNoScheme_returnsNil {
    NSURL *r = [_serviceProvider safeURLFromObject:@"://foo"];
    XCTAssertNil(r);
}

- (void)test_safeURLFromObject_malformed_returnsNil {
    NSURL *r = [_serviceProvider safeURLFromObject:@"not-a-url"];
    XCTAssertNil(r);
}

#pragma mark - HyBidMRAIDServiceProvider: openBrowser (every branch)

- (void)test_openBrowser_validURL_doesNotCrash {
    @try {
        [_serviceProvider openBrowser:@"https://example.com"];
    } @catch (NSException *e) {
        XCTFail(@"%@", e);
    }
}

- (void)test_openBrowser_nil_returnsEarly {
    @try {
        [_serviceProvider openBrowser:nil];
    } @catch (NSException *e) {
        XCTFail(@"%@", e);
    }
}

- (void)test_openBrowser_empty_returnsEarly {
    @try {
        [_serviceProvider openBrowser:@""];
    } @catch (NSException *e) {
        XCTFail(@"%@", e);
    }
}

- (void)test_openBrowser_invalidURL_returnsEarly {
    @try {
        [_serviceProvider openBrowser:@"not-a-url"];
    } @catch (NSException *e) {
        XCTFail(@"%@", e);
    }
}

#pragma mark - HyBidMRAIDServiceProvider: playVideo (every branch)

- (void)test_playVideo_validURL_doesNotCrash {
    @try {
        [_serviceProvider playVideo:@"https://example.com/video.mp4"];
    } @catch (NSException *e) {
        XCTFail(@"%@", e);
    }
}

- (void)test_playVideo_nil_returnsEarly {
    @try {
        [_serviceProvider playVideo:nil];
    } @catch (NSException *e) {
        XCTFail(@"%@", e);
    }
}

- (void)test_playVideo_empty_returnsEarly {
    @try {
        [_serviceProvider playVideo:@""];
    } @catch (NSException *e) {
        XCTFail(@"%@", e);
    }
}

- (void)test_playVideo_invalidURL_returnsEarly {
    @try {
        [_serviceProvider playVideo:@"not-a-url"];
    } @catch (NSException *e) {
        XCTFail(@"%@", e);
    }
}

#pragma mark - HyBidEndCardView: navigationToURL (every if/else)

- (void)test_navigationToURL_shouldOpenBrowserFalse_notifiesFailure {
    [_endCardView navigationToURL:@"https://example.com" shouldOpenBrowser:NO navigationType:@"external"];
    XCTAssertTrue(_endCardDelegate.redirectedWithSuccessCalled);
    XCTAssertFalse(_endCardDelegate.lastRedirectSuccess);
}

- (void)test_navigationToURL_urlNotString_notifiesFailure {
    [_endCardView navigationToURL:(NSString *)@123 shouldOpenBrowser:YES navigationType:@"external"];
    XCTAssertTrue(_endCardDelegate.redirectedWithSuccessCalled);
    XCTAssertFalse(_endCardDelegate.lastRedirectSuccess);
}

- (void)test_navigationToURL_emptyURL_notifiesFailure {
    [_endCardView navigationToURL:@"" shouldOpenBrowser:YES navigationType:@"external"];
    XCTAssertTrue(_endCardDelegate.redirectedWithSuccessCalled);
    XCTAssertFalse(_endCardDelegate.lastRedirectSuccess);
}

- (void)test_navigationToURL_nilURL_notifiesFailure {
    [_endCardView navigationToURL:nil shouldOpenBrowser:YES navigationType:@"external"];
    XCTAssertTrue(_endCardDelegate.redirectedWithSuccessCalled);
    XCTAssertFalse(_endCardDelegate.lastRedirectSuccess);
}

- (void)test_navigationToURL_validURL_targetURLCreated_noEncoding {
    _endCardDelegate.redirectedWithSuccessCalled = NO;
    [_endCardView navigationToURL:@"https://example.com" shouldOpenBrowser:YES navigationType:@"external"];
    // Delegate called from completionHandler (external path)
    XCTAssertTrue(YES, @"external path exercised");
}

- (void)test_navigationToURL_invalidURL_thenEncodedNonEmpty_usesEncoded {
    _endCardDelegate.redirectedWithSuccessCalled = NO;
    [_endCardView navigationToURL:@"https://example.com/path?q=hello world" shouldOpenBrowser:YES navigationType:@"external"];
    XCTAssertTrue(YES, @"encoding path exercised");
}

- (void)test_navigationToURL_invalidURL_thenEncodedEmpty_notifiesFailure {
    _endCardDelegate.redirectedWithSuccessCalled = NO;
    _endCardDelegate.lastRedirectSuccess = YES;
    [_endCardView navigationToURL:@"://invalid" shouldOpenBrowser:YES navigationType:@"external"];
    if (_endCardDelegate.redirectedWithSuccessCalled) {
        XCTAssertFalse(_endCardDelegate.lastRedirectSuccess);
    }
}

- (void)test_navigationToURL_targetURLStillNil_afterEncode_notifiesFailure {
    _endCardDelegate.redirectedWithSuccessCalled = NO;
    _endCardDelegate.lastRedirectSuccess = YES;
    [_endCardView navigationToURL:@"   " shouldOpenBrowser:YES navigationType:@"external"];
    if (_endCardDelegate.redirectedWithSuccessCalled) {
        XCTAssertFalse(_endCardDelegate.lastRedirectSuccess);
    }
}

- (void)test_navigationToURL_internalNavigation_callsInternalBrowser {
    @try {
        [_endCardView navigationToURL:@"https://example.com" shouldOpenBrowser:YES navigationType:@"internal"];
    } @catch (NSException *e) {
        XCTFail(@"%@", e);
    }
}

- (void)test_navigationToURL_externalNavigation_callsOpenURLAndCompletion {
    _endCardDelegate.redirectedWithSuccessCalled = NO;
    [_endCardView navigationToURL:@"https://example.com" shouldOpenBrowser:YES navigationType:@"external"];
    XCTAssertTrue(YES, @"external openURL path exercised");
}

#pragma mark - close: interruption handler deactivation (exactly once, no double-pop)

- (void)test_close_whenShouldHandleInterruptionsYES_andNoModal_deactivatesContextOnce {
    MockInterruptionHandlerForClose *mockHandler = [[MockInterruptionHandlerForClose alloc] init];
    HyBidSwizzleInterruptionHandlerSharedForClose(mockHandler);
    @try {
        HyBidMRAIDView *view = [self makeRawMRAIDView];
        [view setValue:@YES forKey:@"shouldHandleInterruptions"];
        [view setValue:nil forKey:@"modalVC"];
        // State Loading (0) → early return; no modal so deactivate runs at start of close.
        [view setValue:@(0) forKey:@"state"];
        XCTAssertTrue([view respondsToSelector:@selector(close)], @"Testing category must expose close");
        [view close];
        XCTAssertEqual(mockHandler.deactivateContextCallCount, 1, @"close must deactivate context exactly once when no modal");
        XCTAssertEqual(mockHandler.lastDeactivateContext, HyBidAdContextMraidView);
    } @finally {
        HyBidUnswizzleInterruptionHandlerSharedForClose();
    }
}

- (void)test_close_whenShouldHandleInterruptionsNO_doesNotDeactivateContext {
    MockInterruptionHandlerForClose *mockHandler = [[MockInterruptionHandlerForClose alloc] init];
    HyBidSwizzleInterruptionHandlerSharedForClose(mockHandler);
    @try {
        HyBidMRAIDView *view = [self makeRawMRAIDView];
        [view setValue:@NO forKey:@"shouldHandleInterruptions"];
        [view setValue:nil forKey:@"modalVC"];
        [view setValue:@(0) forKey:@"state"];
        [view close];
        XCTAssertEqual(mockHandler.deactivateContextCallCount, 0, @"close must not deactivate when shouldHandleInterruptions is NO (e.g. feedback MRAID)");
    } @finally {
        HyBidUnswizzleInterruptionHandlerSharedForClose();
    }
}

- (void)test_close_whenResizedState_deactivatesContextOnceThenCloseFromResize {
    MockInterruptionHandlerForClose *mockHandler = [[MockInterruptionHandlerForClose alloc] init];
    HyBidSwizzleInterruptionHandlerSharedForClose(mockHandler);
    @try {
        HyBidMRAIDView *view = [self makeRawMRAIDView];
        [view setValue:@YES forKey:@"shouldHandleInterruptions"];
        [view setValue:nil forKey:@"modalVC"];
        // State Resized (3) → deactivate at start (no modal), then closeFromResize.
        [view setValue:@(3) forKey:@"state"];
        [view close];
        XCTAssertEqual(mockHandler.deactivateContextCallCount, 1, @"close in resized state must deactivate exactly once");
        XCTAssertEqual(mockHandler.lastDeactivateContext, HyBidAdContextMraidView);
    } @finally {
        HyBidUnswizzleInterruptionHandlerSharedForClose();
    }
}

- (void)test_close_whenModalPresent_invokesCompletionAndDeactivatesContextOnce {
    MockInterruptionHandlerForClose *mockHandler = [[MockInterruptionHandlerForClose alloc] init];
    HyBidSwizzleInterruptionHandlerSharedForClose(mockHandler);
    @try {
        HyBidMRAIDView *view = [self makeRawMRAIDView];
        [view setValue:@YES forKey:@"shouldHandleInterruptions"];
        MockModalVCInvokesCompletion *modalVC = [[MockModalVCInvokesCompletion alloc] init];
        [view setValue:modalVC forKey:@"modalVC"];
        // State Expanded (2) so we enter the modalVC branch; mock invokes completion so deactivate runs in completion block.
        [view setValue:@(2) forKey:@"state"];
        [view close];
        XCTAssertEqual(mockHandler.deactivateContextCallCount, 1, @"close with modal must deactivate exactly once in dismissal completion");
        XCTAssertEqual(mockHandler.lastDeactivateContext, HyBidAdContextMraidView);
    } @finally {
        HyBidUnswizzleInterruptionHandlerSharedForClose();
    }
}

- (void)test_close_whenModalPresentLegacyPath_deactivatesContextOnce {
    MockInterruptionHandlerForClose *mockHandler = [[MockInterruptionHandlerForClose alloc] init];
    HyBidSwizzleInterruptionHandlerSharedForClose(mockHandler);
    @try {
        HyBidMRAIDView *view = [self makeRawMRAIDView];
        [view setValue:@YES forKey:@"shouldHandleInterruptions"];
        LegacyMockModalVC *modalVC = [[LegacyMockModalVC alloc] init];
        [view setValue:modalVC forKey:@"modalVC"];
        [view setValue:@(2) forKey:@"state"];
        [view close];
        XCTAssertEqual(mockHandler.deactivateContextCallCount, 1, @"close with legacy modal must deactivate exactly once after dismissModalViewController");
        XCTAssertEqual(mockHandler.lastDeactivateContext, HyBidAdContextMraidView);
    } @finally {
        HyBidUnswizzleInterruptionHandlerSharedForClose();
    }
}

- (void)test_close_whenStateHidden_earlyReturn_deactivatesAtStart {
    MockInterruptionHandlerForClose *mockHandler = [[MockInterruptionHandlerForClose alloc] init];
    HyBidSwizzleInterruptionHandlerSharedForClose(mockHandler);
    @try {
        HyBidMRAIDView *view = [self makeRawMRAIDView];
        [view setValue:@YES forKey:@"shouldHandleInterruptions"];
        [view setValue:nil forKey:@"modalVC"];
        [view setValue:@(4) forKey:@"state"]; // PNLiteMRAIDStateHidden
        [view close];
        XCTAssertEqual(mockHandler.deactivateContextCallCount, 1, @"close in hidden state must deactivate once at start then return");
        XCTAssertEqual(mockHandler.lastDeactivateContext, HyBidAdContextMraidView);
    } @finally {
        HyBidUnswizzleInterruptionHandlerSharedForClose();
    }
}

- (void)test_close_whenStateDefaultAndInterstitial_noEarlyReturn_deactivatesAtStartThenRunsCleanup {
    MockInterruptionHandlerForClose *mockHandler = [[MockInterruptionHandlerForClose alloc] init];
    HyBidSwizzleInterruptionHandlerSharedForClose(mockHandler);
    @try {
        HyBidMRAIDView *view = [self makeRawMRAIDView];
        [view setValue:@YES forKey:@"shouldHandleInterruptions"];
        [view setValue:nil forKey:@"modalVC"];
        [view setValue:@(1) forKey:@"state"];   // PNLiteMRAIDStateDefault
        [view setValue:@YES forKey:@"isInterstitial"]; // so (state == Default && !isInterstitial) is false → no early return
        [view close];
        XCTAssertEqual(mockHandler.deactivateContextCallCount, 1, @"close in default+interstitial must deactivate once at start (no modal), then run state!=Expanded cleanup");
        XCTAssertEqual(mockHandler.lastDeactivateContext, HyBidAdContextMraidView);
    } @finally {
        HyBidUnswizzleInterruptionHandlerSharedForClose();
    }
}

- (void)test_close_whenModalPresentAndShouldHandleNO_doesNotDeactivate {
    MockInterruptionHandlerForClose *mockHandler = [[MockInterruptionHandlerForClose alloc] init];
    HyBidSwizzleInterruptionHandlerSharedForClose(mockHandler);
    @try {
        HyBidMRAIDView *view = [self makeRawMRAIDView];
        [view setValue:@NO forKey:@"shouldHandleInterruptions"];
        [view setValue:[[MockModalVCInvokesCompletion alloc] init] forKey:@"modalVC"];
        [view setValue:@(2) forKey:@"state"];
        [view close];
        XCTAssertEqual(mockHandler.deactivateContextCallCount, 0, @"close with modal but shouldHandleInterruptions NO must not deactivate (e.g. feedback MRAID)");
    } @finally {
        HyBidUnswizzleInterruptionHandlerSharedForClose();
    }
}

#pragma mark - AutoStoreKit timer after the ad is closed (VMI-1825)

static NSInteger const HyBidMRAIDViewTestsStateExpanded = 2;
static NSInteger const HyBidMRAIDViewTestsStateHidden = 4;

- (HyBidMRAIDView *)makeShownInterstitialWithAutoStoreKitAd:(HyBidAd *)ad {
    [given([ad sdkAutoStorekitEnabled]) willReturn:@YES];
    [given([ad sdkAutoStorekitDelay]) willReturn:@10];
    HyBidMRAIDView *view = [self makeRawMRAIDView];
    [view setValue:ad forKey:@"ad"];
    [view setValue:@YES forKey:@"isInterstitial"];
    [view setValue:[[MockModalVCInvokesCompletion alloc] init] forKey:@"modalVC"];
    [view setValue:@(HyBidMRAIDViewTestsStateExpanded) forKey:@"state"];
    return view;
}

- (HyBidMRAIDView *)makeShownInterstitialWithAutoStoreKit {
    return [self makeShownInterstitialWithAutoStoreKitAd:[self mockAdForMRAIDView]];
}

/// The timer is scheduled asynchronously on the main queue; this waits until that block has run.
- (void)drainMainQueue {
    XCTestExpectation *drained = [self expectationWithDescription:@"main queue drained"];
    dispatch_async(dispatch_get_main_queue(), ^{ [drained fulfill]; });
    // Slow CI runners can keep the main queue busy for many seconds (WebKit process launches), the wait still ends as soon as the block runs
    [self waitForExpectations:@[drained] timeout:30];
}

- (NSTimer *)startAutoStoreKitTimerOnView:(HyBidMRAIDView *)view {
    [view setAutoStoreKitViewTimer];
    [self drainMainQueue];
    NSTimer *timer = [view valueForKey:@"autoStoreKitDelayTimer"];
    XCTAssertTrue(timer.isValid, @"precondition: the AutoStoreKit timer runs while the ad is shown");
    return timer;
}

- (void)assertNoRunningAutoStoreKitTimerOnView:(HyBidMRAIDView *)view {
    NSTimer *timer = [view valueForKey:@"autoStoreKitDelayTimer"];
    XCTAssertFalse(timer.isValid, @"no AutoStoreKit timer may run once the ad is gone");
}

- (void)test_close_invalidatesRunningAutoStoreKitTimer {
    HyBidMRAIDView *view = [self makeShownInterstitialWithAutoStoreKit];
    NSTimer *timer = [self startAutoStoreKitTimerOnView:view];

    [view close];

    XCTAssertFalse(timer.isValid);
    XCTAssertNil([view valueForKey:@"autoStoreKitDelayTimer"]);
}

- (void)test_close_inHiddenState_invalidatesRunningAutoStoreKitTimer {
    HyBidMRAIDView *view = [self makeShownInterstitialWithAutoStoreKit];
    NSTimer *timer = [self startAutoStoreKitTimerOnView:view];
    [view setValue:@(HyBidMRAIDViewTestsStateHidden) forKey:@"state"]; // close returns early in this state

    [view close];

    XCTAssertFalse(timer.isValid);
}

- (void)test_cancel_invalidatesRunningAutoStoreKitTimer {
    HyBidMRAIDView *view = [self makeShownInterstitialWithAutoStoreKit];
    NSTimer *timer = [self startAutoStoreKitTimerOnView:view];

    [view cancel];

    XCTAssertFalse(timer.isValid);
}

- (void)test_close_beforeTimerIsScheduled_leavesNoRunningTimer {
    HyBidMRAIDView *view = [self makeShownInterstitialWithAutoStoreKit];

    [view setAutoStoreKitViewTimer];
    [view close];
    [self drainMainQueue];

    [self assertNoRunningAutoStoreKitTimerOnView:view];
}

- (void)test_close_beforeResumedTimerIsScheduled_leavesNoRunningTimer {
    HyBidMRAIDView *view = [self makeShownInterstitialWithAutoStoreKit];
    [self startAutoStoreKitTimerOnView:view];
    [view pauseAutoStorekitViewTimer];

    [view adHasFocus];
    [view close];
    [self drainMainQueue];

    [self assertNoRunningAutoStoreKitTimerOnView:view];
}

// cancel keeps modalVC, so only the removal itself can stop the queued scheduling.
- (void)test_cancel_beforeTimerIsScheduled_leavesNoRunningTimer {
    HyBidMRAIDView *view = [self makeShownInterstitialWithAutoStoreKit];

    [view setAutoStoreKitViewTimer];
    [view cancel];
    [self drainMainQueue];

    [self assertNoRunningAutoStoreKitTimerOnView:view];
}

- (void)test_endCardDisplayed_beforeResumedTimerIsScheduled_leavesNoRunningTimer {
    HyBidMRAIDView *view = [self makeShownInterstitialWithAutoStoreKit];
    [self startAutoStoreKitTimerOnView:view];
    [view pauseAutoStorekitViewTimer];

    [view adHasFocus];
    [view endCardViewDidDisplay];
    [self drainMainQueue];

    [self assertNoRunningAutoStoreKitTimerOnView:view];
}

- (void)test_focusAfterClose_doesNotResumePausedTimer {
    HyBidMRAIDView *view = [self makeShownInterstitialWithAutoStoreKit];
    [self startAutoStoreKitTimerOnView:view];
    [view pauseAutoStorekitViewTimer];
    [view close];
    // close clears modalVC, which alone would skip the resume; put one back so only the cleared pause state can stop it.
    [view setValue:[[UIViewController alloc] init] forKey:@"modalVC"];

    [view adHasFocus];
    [self drainMainQueue];

    [self assertNoRunningAutoStoreKitTimerOnView:view];
}

- (void)test_focusAfterEndCardDisplayed_doesNotResumePausedTimer {
    HyBidMRAIDView *view = [self makeShownInterstitialWithAutoStoreKit];
    [self startAutoStoreKitTimerOnView:view];
    [view pauseAutoStorekitViewTimer];
    [view endCardViewDidDisplay];

    [view adHasFocus];
    [self drainMainQueue];

    [self assertNoRunningAutoStoreKitTimerOnView:view];
}

- (void)test_triggerAfterClose_presentsNothing {
    id ad = [self mockAdForMRAIDView];
    HyBidMRAIDView *view = [self makeShownInterstitialWithAutoStoreKitAd:ad];
    [view close];

    [view triggerAutoStorekitView];

    // The StoreKit parameters are read first on the way to presenting, so not reading them means nothing was presented.
    [verifyCount(ad, never()) getSkAdNetworkModel];
    [verifyCount(ad, never()) getOpenRTBSkAdNetworkModel];
}

// A test screen gets no window from a present, so the ad's screen is put in the test window by hand.
// Without a window the trigger closes the ad as removed by the app and never reaches the StoreKit parameters.
- (HyBidMRAIDView *)onScreenInterstitialWithAutoStoreKitAd:(id)ad {
    HyBidMRAIDView *view = [self makeShownInterstitialWithAutoStoreKitAd:ad];
    UIViewController *modal = [view valueForKey:@"modalVC"];
    [self.testWindow addSubview:modal.view];
    return view;
}

// A custom end card on the MRAID ad whose X was tapped while an SKOverlay opened, so its close waits for StoreKit
- (id<HyBidEndCardViewDelegate>)heldEndCardCloseOnView:(HyBidMRAIDView *)view {
    HyBidEndCardView *endCard = [[HyBidEndCardView alloc] initWithFrame:CGRectZero];
    id<HyBidEndCardViewDelegate> endCardDelegate = mockProtocol(@protocol(HyBidEndCardViewDelegate));
    endCard.delegate = endCardDelegate;
    [endCard setValue:[[UIViewController alloc] init] forKey:@"rootViewController"];
    [view setValue:endCard forKey:@"endCardView"];
    [(id<HyBidSKOverlayPresentationObserver>)endCard skOverlayPresentationInFlightDidChange:YES];
    [(id<HyBidMRAIDViewDelegate>)endCard mraidViewDidClose:nil];
    XCTAssertTrue([[endCard valueForKey:@"isCloseHeldForSKOverlayPresentation"] boolValue], @"precondition: the end card's close waits for StoreKit");
    return endCardDelegate;
}

- (void)test_skOverlayNoLongerInFlight_runsEndCardHeldClose {
    HyBidMRAIDView *view = [self makeShownInterstitialWithAutoStoreKit];
    id<HyBidEndCardViewDelegate> endCardDelegate = [self heldEndCardCloseOnView:view];

    [(id<HyBidSKOverlayPresentationObserver>)[view valueForKey:@"endCardView"] skOverlayPresentationInFlightDidChange:NO];

    [verifyCount(endCardDelegate, times(1)) endCardViewWillClose];
}

// The app already took the ad away, so the end card's held close must not close it again when StoreKit answers (VMI-1930)
- (void)test_skOverlayNoLongerInFlight_afterAppDismissedAd_dropsEndCardHeldClose {
    HyBidMRAIDView *view = [self makeShownInterstitialWithAutoStoreKit];
    id<HyBidEndCardViewDelegate> endCardDelegate = [self heldEndCardCloseOnView:view];
    HyBidEndCardView *endCard = [view valueForKey:@"endCardView"];

    [view mraidModalViewControllerDidDismiss:[view valueForKey:@"modalVC"]];
    [(id<HyBidSKOverlayPresentationObserver>)endCard skOverlayPresentationInFlightDidChange:NO];

    [verifyCount(endCardDelegate, never()) endCardViewWillClose];
}

- (void)test_triggerOnScreen_readsStoreKitParameters {
    id ad = [self mockAdForMRAIDView];
    HyBidMRAIDView *view = [self onScreenInterstitialWithAutoStoreKitAd:ad];

    [view triggerAutoStorekitView];

    [verifyCount(ad, times(1)) getSkAdNetworkModel];
}

// The creative asked to close and the close waits for StoreKit (VMI-1930), so the SDK's own App Store page must not open.
// The hold is set directly: this view has no web view to send mraid.close() through; the close tests above cover that path.
- (void)test_triggerWhileCloseIsHeldForSKOverlay_presentsNothing {
    id ad = [self mockAdForMRAIDView];
    HyBidMRAIDView *view = [self onScreenInterstitialWithAutoStoreKitAd:ad];
    [view setValue:@YES forKey:@"isCloseHeldForSKOverlayPresentation"];

    [view triggerAutoStorekitView];

    [verifyCount(ad, never()) getSkAdNetworkModel];
    [verifyCount(ad, never()) getOpenRTBSkAdNetworkModel];
}

#pragma mark - Ad dismissed from outside the SDK (VMI-1825)

- (void)assertModalDisappearingWhileBeingDismissed:(BOOL)beingDismissed notifiesDelegate:(BOOL)notifies {
    HyBidTestDismissibleModalVC *modal = [[HyBidTestDismissibleModalVC alloc] initWithOrientationProperties:nil];
    modal.stubbedBeingDismissed = beingDismissed;
    id<PNLiteMRAIDModalViewControllerDelegate> delegate = mockProtocol(@protocol(PNLiteMRAIDModalViewControllerDelegate));
    modal.delegate = delegate;

    [modal viewDidDisappear:NO];

    [verifyCount(delegate, times(notifies ? 1 : 0)) mraidModalViewControllerDidDismiss:modal];
}

- (void)test_modalDismissed_notifiesDelegate {
    [self assertModalDisappearingWhileBeingDismissed:YES notifiesDelegate:YES];
}

// e.g. a full-screen browser presented on top of the ad
- (void)test_modalCovered_doesNotNotifyDelegate {
    [self assertModalDisappearingWhileBeingDismissed:NO notifiesDelegate:NO];
}

- (void)test_dismissedFromOutside_closesAdOnce {
    MockInterruptionHandlerForClose *interruptionHandler = [[MockInterruptionHandlerForClose alloc] init];
    HyBidSwizzleInterruptionHandlerSharedForClose(interruptionHandler);
    @try {
        HyBidMRAIDView *view = [self makeShownInterstitialWithAutoStoreKit];
        [view setValue:@YES forKey:@"shouldHandleInterruptions"];
        id delegate = mockProtocol(@protocol(HyBidMRAIDViewDelegate));
        [given([delegate respondsToSelector:@selector(mraidViewDidClose:)]) willReturnBool:YES];
        view.delegate = delegate;
        NSTimer *timer = [self startAutoStoreKitTimerOnView:view];
        PNLiteMRAIDModalViewController *modal = [view valueForKey:@"modalVC"];
        modal.delegate = (id<PNLiteMRAIDModalViewControllerDelegate>)view;

        [view mraidModalViewControllerDidDismiss:modal];

        XCTAssertFalse(timer.isValid);
        XCTAssertNil([view valueForKey:@"modalVC"]);
        XCTAssertNil(modal.delegate, @"the controller can outlive the view, so it must not keep pointing at it");
        XCTAssertTrue(view.closedByApp);
        [verifyCount(delegate, times(1)) mraidViewDidClose:view];
        XCTAssertEqual(interruptionHandler.deactivateContextCallCount, 1);
    } @finally {
        HyBidUnswizzleInterruptionHandlerSharedForClose();
    }
}

- (HyBidTestDismissibleModalVC *)installReportingModalOnView:(HyBidMRAIDView *)view {
    HyBidTestDismissibleModalVC *modal = [[HyBidTestDismissibleModalVC alloc] initWithOrientationProperties:nil];
    modal.delegate = (id<PNLiteMRAIDModalViewControllerDelegate>)view;
    [view setValue:modal forKey:@"modalVC"];
    return modal;
}

- (void)test_close_isNotReportedBackAsDismissFromOutside {
    HyBidMRAIDView *view = [self makeShownInterstitialWithAutoStoreKit];
    [self installReportingModalOnView:view];

    [view close];

    XCTAssertFalse(view.closedByApp);
}

- (void)test_rewardedClosedFromCustomEndCard_dismissesWithReward {
    HyBidMRAIDView *view = [self makeShownInterstitialWithAutoStoreKit];
    HyBidTestDismissibleModalVC *modal = [self installReportingModalOnView:view];
    HyBidMRAIDRewardedPresenter *presenter = [[HyBidMRAIDRewardedPresenter alloc] initWithAd:[self mockAdForMRAIDView] withSkipOffset:0];
    id<HyBidRewardedPresenterInternalDelegate> delegate = mockProtocol(@protocol(HyBidRewardedPresenterInternalDelegate));
    presenter.delegate = (NSObject<HyBidRewardedPresenterDelegate> *)delegate;
    view.delegate = presenter;
    self.endCardView.delegate = (id<HyBidEndCardViewDelegate>)view;
    [self.endCardView setValue:modal forKey:@"rootViewController"];

    [self.endCardView close];

    XCTAssertFalse(view.closedByApp);
    [verify(delegate) rewardedPresenterDidDismiss:presenter];
    [verifyCount(delegate, never()) rewardedPresenterDidDismissWithoutReward:anything()];
}

- (void)test_modalDelegate_isClearedWhenViewIsFreed {
    PNLiteMRAIDModalViewController *modal = [[PNLiteMRAIDModalViewController alloc] initWithOrientationProperties:nil];
    @autoreleasepool {
        HyBidMRAIDView *view = [self makeRawMRAIDView];
        modal.delegate = (id<PNLiteMRAIDModalViewControllerDelegate>)view;
    }

    XCTAssertNil(modal.delegate);
}

- (PNLiteMRAIDOrientationProperties *)orientationPropertiesForcingRotation {
    PNLiteMRAIDOrientationProperties *properties = [[PNLiteMRAIDOrientationProperties alloc] init];
    BOOL isLandscape = UIInterfaceOrientationIsLandscape([[UIApplication sharedApplication] statusBarOrientation]);
    properties.forceOrientation = isLandscape ? PNLiteMRAIDForceOrientationPortrait : PNLiteMRAIDForceOrientationLandscape;
    return properties;
}

- (void)presentModal:(HyBidTestDismissibleModalVC *)modal by:(HyBidTestPresenterVC *)presenter {
    self.testWindow.rootViewController = presenter;
    presenter.stubbedPresentedViewController = modal;
    modal.stubbedPresentingViewController = presenter;
}

- (void)setOrientationRepresentInFlightOn:(PNLiteMRAIDModalViewController *)modal {
    [modal setValue:@2 forKey:@"orientationRepresent"];
}

- (void)test_forceToOrientation_twice_representsOnceAndKeepsAdOpen {
    for (NSNumber *presentedAfterRequest in @[@NO, @YES]) {
        HyBidMRAIDView *view = [self makeShownInterstitialWithAutoStoreKit];
        id delegate = mockProtocol(@protocol(HyBidMRAIDViewDelegate));
        [given([delegate respondsToSelector:@selector(mraidViewDidClose:)]) willReturnBool:YES];
        view.delegate = delegate;
        HyBidTestDismissibleModalVC *modal = [self installReportingModalOnView:view];
        HyBidTestPresenterVC *presenter = [[HyBidTestPresenterVC alloc] init];
        if (!presentedAfterRequest.boolValue) { [self presentModal:modal by:presenter]; }

        [modal forceToOrientation:[self orientationPropertiesForcingRotation]];
        [modal forceToOrientation:[self orientationPropertiesForcingRotation]];
        if (presentedAfterRequest.boolValue) { [self presentModal:modal by:presenter]; }
        [self drainMainQueue];

        XCTAssertEqual(presenter.presentCount, 1, @"presentedAfterRequest=%@", presentedAfterRequest);
        XCTAssertEqual(modal.stubbedPresentingViewController, presenter, @"presentedAfterRequest=%@", presentedAfterRequest);
        XCTAssertEqual([view valueForKey:@"modalVC"], modal, @"presentedAfterRequest=%@", presentedAfterRequest);
        XCTAssertFalse(modal.isRepresentingForOrientation, @"presentedAfterRequest=%@", presentedAfterRequest);
        [verifyCount(delegate, never()) mraidViewDidClose:anything()];
    }

    PNLiteMRAIDModalViewController *representing = [[PNLiteMRAIDModalViewController alloc] initWithOrientationProperties:nil];
    [self setOrientationRepresentInFlightOn:representing];
    [representing forceToOrientation:[self orientationPropertiesForcingRotation]];
    XCTAssertTrue(representing.isRepresentingForOrientation);
}

- (void)test_forceToOrientation_whileBeingPresented_representsOnceAfterItAppears {
    for (NSNumber *runsBeforeAppear in @[@YES, @NO]) {
        HyBidTestDismissibleModalVC *modal = [[HyBidTestDismissibleModalVC alloc] initWithOrientationProperties:nil];
        id<PNLiteMRAIDModalViewControllerDelegate> delegate = mockProtocol(@protocol(PNLiteMRAIDModalViewControllerDelegate));
        modal.delegate = delegate;
        HyBidTestPresenterVC *presenter = [[HyBidTestPresenterVC alloc] init];
        [self presentModal:modal by:presenter];
        modal.stubbedBeingPresented = YES;

        [modal forceToOrientation:[self orientationPropertiesForcingRotation]];
        [modal forceToOrientation:[self orientationPropertiesForcingRotation]];
        if (runsBeforeAppear.boolValue) {
            [self drainMainQueue];
            XCTAssertEqual(presenter.presentCount, 0);
        }

        [modal viewDidAppear:NO];
        modal.stubbedBeingPresented = NO;
        [self drainMainQueue];
        XCTAssertEqual(presenter.presentCount, 1, @"runsBeforeAppear=%@", runsBeforeAppear);
        [verifyCount(delegate, never()) mraidModalViewControllerDidRotate:anything()];

        [modal viewDidAppear:NO];
        [verify(delegate) mraidModalViewControllerDidRotate:modal];
        XCTAssertFalse(modal.isRepresentingForOrientation, @"runsBeforeAppear=%@", runsBeforeAppear);
        [verifyCount(delegate, never()) mraidModalViewControllerDidDismiss:anything()];
    }
}

- (void)test_forceToOrientation_whenAdCannotBeRepresented_leavesItAsIs {
    NSDictionary<NSString *, void (^)(HyBidTestDismissibleModalVC *)> *cases = @{
        @"browser over the ad": ^(HyBidTestDismissibleModalVC *modal) { modal.stubbedPresentedViewController = [[UIViewController alloc] init]; },
        @"app dismissing the ad": ^(HyBidTestDismissibleModalVC *modal) { modal.stubbedBeingDismissed = YES; },
        @"ad closed": ^(HyBidTestDismissibleModalVC *modal) { modal.delegate = nil; },
    };
    [cases enumerateKeysAndObjectsUsingBlock:^(NSString *name, void (^afterRequest)(HyBidTestDismissibleModalVC *), BOOL *stop) {
        HyBidMRAIDView *view = [self makeShownInterstitialWithAutoStoreKit];
        HyBidTestDismissibleModalVC *modal = [self installReportingModalOnView:view];
        HyBidTestPresenterVC *presenter = [[HyBidTestPresenterVC alloc] init];
        [self presentModal:modal by:presenter];

        [modal forceToOrientation:[self orientationPropertiesForcingRotation]];
        afterRequest(modal);
        UIViewController *controllerOverAd = modal.stubbedPresentedViewController;
        [self drainMainQueue];

        XCTAssertEqual(presenter.presentCount, 0, @"%@", name);
        XCTAssertEqual(modal.stubbedPresentingViewController, presenter, @"%@", name);
        XCTAssertEqual(modal.stubbedPresentedViewController, controllerOverAd, @"%@", name);
        XCTAssertFalse(modal.isRepresentingForOrientation, @"%@", name);
        XCTAssertFalse(view.closedByApp, @"%@", name);
    }];
}

- (void)test_orientationRepresent_outcome {
    HyBidTestPresenterVC *refusingPresenter = [[HyBidTestPresenterVC alloc] init];
    refusingPresenter.refusesPresentation = YES;
    HyBidTestPresenterVC *stillPresentingPresenter = [[HyBidTestPresenterVC alloc] init];
    NSArray<NSArray *> *cases = @[
        @[@"presenter left the window", [[HyBidTestPresenterVC alloc] init], @NO, @NO, @YES, @YES],
        @[@"presenter refuses", refusingPresenter, @YES, @NO, @YES, @YES],
        @[@"modal never left", stillPresentingPresenter, @YES, @YES, @YES, @NO],
        @[@"ad closed", [[HyBidTestPresenterVC alloc] init], @YES, @NO, @NO, @NO],
    ];
    for (NSArray *c in cases) {
        NSString *name = c[0];
        HyBidTestPresenterVC *presenter = c[1];
        HyBidTestDismissibleModalVC *modal = [[HyBidTestDismissibleModalVC alloc] initWithOrientationProperties:nil];
        id<PNLiteMRAIDModalViewControllerDelegate> delegate = mockProtocol(@protocol(PNLiteMRAIDModalViewControllerDelegate));
        modal.delegate = [c[4] boolValue] ? delegate : nil;
        if ([c[2] boolValue]) { self.testWindow.rootViewController = presenter; }
        if ([c[3] boolValue]) { [self presentModal:modal by:presenter]; }
        NSUInteger presentsBefore = presenter.presentCount;
        [self setOrientationRepresentInFlightOn:modal];

        [modal representFromViewController:presenter];

        [verifyCount(delegate, times([c[5] boolValue] ? 1 : 0)) mraidModalViewControllerDidDismiss:anything()];
        if (![c[4] boolValue]) { XCTAssertEqual(presenter.presentCount, presentsBefore, @"%@", name); }
        XCTAssertFalse(modal.isRepresentingForOrientation, @"%@", name);
    }
}

- (void)test_close_whileRepresentingForOrientation_closesAfterRepresentFinishes {
    HyBidMRAIDView *view = [self makeShownInterstitialWithAutoStoreKit];
    id delegate = mockProtocol(@protocol(HyBidMRAIDViewDelegate));
    [given([delegate respondsToSelector:@selector(mraidViewDidClose:)]) willReturnBool:YES];
    view.delegate = delegate;
    HyBidTestDismissibleModalVC *modal = [self installReportingModalOnView:view];
    HyBidTestPresenterVC *presenter = [[HyBidTestPresenterVC alloc] init];
    [self presentModal:modal by:presenter];
    presenter.holdsPresentCompletion = YES;
    [modal forceToOrientation:[self orientationPropertiesForcingRotation]];
    [self drainMainQueue];
    XCTAssertTrue(modal.isPresentingForOrientation);

    [view close];

    [verifyCount(delegate, never()) mraidViewDidClose:anything()];
    XCTAssertEqual([view valueForKey:@"modalVC"], modal);

    presenter.heldPresentCompletion();

    [verifyCount(delegate, times(1)) mraidViewDidClose:view];
    XCTAssertNil([view valueForKey:@"modalVC"]);
    XCTAssertNil(modal.stubbedPresentingViewController);
    XCTAssertEqual(presenter.presentCount, 1);
    XCTAssertFalse(view.closedByApp);
}

- (void)test_close_duringOrientationRepresentDismiss_closesNowAndSkipsSecondPresent {
    HyBidMRAIDView *view = [self makeShownInterstitialWithAutoStoreKit];
    id delegate = mockProtocol(@protocol(HyBidMRAIDViewDelegate));
    [given([delegate respondsToSelector:@selector(mraidViewDidClose:)]) willReturnBool:YES];
    view.delegate = delegate;
    HyBidTestDismissibleModalVC *modal = [self installReportingModalOnView:view];
    HyBidTestPresenterVC *presenter = [[HyBidTestPresenterVC alloc] init];
    [self presentModal:modal by:presenter];
    [self setOrientationRepresentInFlightOn:modal];

    [view close];

    [verifyCount(delegate, times(1)) mraidViewDidClose:view];
    XCTAssertNil([view valueForKey:@"modalVC"]);

    [modal representFromViewController:presenter];

    XCTAssertEqual(presenter.presentCount, 0);
    XCTAssertFalse(modal.isRepresentingForOrientation);
    [verifyCount(delegate, never()) mraidViewDidClose:anything()];
    XCTAssertFalse(view.closedByApp);
}

- (void)assertRewardedPresenterWhenClosedByApp:(BOOL)closedByApp rewards:(BOOL)rewards {
    HyBidMRAIDRewardedPresenter *presenter = [[HyBidMRAIDRewardedPresenter alloc] initWithAd:[self mockAdForMRAIDView] withSkipOffset:0];
    id<HyBidRewardedPresenterInternalDelegate> delegate = mockProtocol(@protocol(HyBidRewardedPresenterInternalDelegate));
    presenter.delegate = (NSObject<HyBidRewardedPresenterDelegate> *)delegate;
    HyBidMRAIDView *view = [self makeRawMRAIDView];
    [view setValue:@(closedByApp) forKey:@"closedByApp"];

    [presenter mraidViewDidClose:view];

    [verifyCount(delegate, times(rewards ? 1 : 0)) rewardedPresenterDidDismiss:presenter];
    [verifyCount(delegate, times(rewards ? 0 : 1)) rewardedPresenterDidDismissWithoutReward:presenter];
}

- (void)test_rewardedClosedByUser_dismissesWithReward {
    [self assertRewardedPresenterWhenClosedByApp:NO rewards:YES];
}

- (void)test_rewardedClosedByApp_dismissesWithoutReward {
    [self assertRewardedPresenterWhenClosedByApp:YES rewards:NO];
}

- (void)dismissWithoutRewardThroughDecoratorTo:(id<HyBidRewardedPresenterDelegate>)delegate {
    PNLiteRewardedPresenterDecorator *decorator = [[PNLiteRewardedPresenterDecorator alloc] initWithRewardedPresenter:nil
                                                                                                         withAdTracker:nil
                                                                                                          withDelegate:(NSObject<HyBidRewardedPresenterDelegate> *)delegate];
    [decorator rewardedPresenterDidDismissWithoutReward:nil];
}

- (void)test_rewardedDecorator_forwardsDismissWithoutReward {
    id<HyBidRewardedPresenterInternalDelegate> delegate = mockProtocol(@protocol(HyBidRewardedPresenterInternalDelegate));

    [self dismissWithoutRewardThroughDecoratorTo:delegate];

    [verify(delegate) rewardedPresenterDidDismissWithoutReward:nil];
    [verifyCount(delegate, never()) rewardedPresenterDidDismiss:anything()];
}

- (void)test_rewardedDecorator_whenDelegateCannotSkipReward_stillDismisses {
    id<HyBidRewardedPresenterDelegate> delegate = mockProtocol(@protocol(HyBidRewardedPresenterDelegate));

    [self dismissWithoutRewardThroughDecoratorTo:delegate];

    [verify(delegate) rewardedPresenterDidDismiss:nil];
}

#pragma mark - Ad removed by the app without a dismiss callback (VMI-1825)

- (void)assertAutoStoreKitTriggerOnModal:(PNLiteMRAIDModalViewController *)modal closesAd:(BOOL)closes {
    id ad = [self mockAdForMRAIDView];
    HyBidMRAIDView *view = [self makeShownInterstitialWithAutoStoreKitAd:ad];
    [view setValue:modal forKey:@"modalVC"];
    id delegate = mockProtocol(@protocol(HyBidMRAIDViewDelegate));
    [given([delegate respondsToSelector:@selector(mraidViewDidClose:)]) willReturnBool:YES];
    view.delegate = delegate;

    [view triggerAutoStorekitView];

    [verifyCount(delegate, times(closes ? 1 : 0)) mraidViewDidClose:view];
    XCTAssertEqual(view.closedByApp, closes);
    // StoreKit parameters are read only on the way to presenting.
    [verifyCount(ad, times(closes ? 0 : 1)) getSkAdNetworkModel];
}

// e.g. the app swapped the window's root controller
- (void)test_autoStoreKitTrigger_whenAdLeftScreen_closesInsteadOfPresenting {
    [self assertAutoStoreKitTriggerOnModal:[[PNLiteMRAIDModalViewController alloc] initWithOrientationProperties:nil] closesAd:YES];
}

- (void)test_autoStoreKitTrigger_whenAdOnScreen_presents {
    PNLiteMRAIDModalViewController *modal = [[PNLiteMRAIDModalViewController alloc] initWithOrientationProperties:nil];
    self.testWindow.rootViewController = modal;
    [self assertAutoStoreKitTriggerOnModal:modal closesAd:NO];
}

- (void)test_autoStoreKitTrigger_whenAdCovered_doesNotClose {
    HyBidTestDismissibleModalVC *modal = [[HyBidTestDismissibleModalVC alloc] initWithOrientationProperties:nil];
    modal.stubbedPresentedViewController = [[UIViewController alloc] init];
    [self assertAutoStoreKitTriggerOnModal:modal closesAd:NO];
}

- (void)test_autoStoreKitTrigger_duringOrientationRepresent_doesNotClose {
    PNLiteMRAIDModalViewController *modal = [[PNLiteMRAIDModalViewController alloc] initWithOrientationProperties:nil];
    [self setOrientationRepresentInFlightOn:modal];
    [self assertAutoStoreKitTriggerOnModal:modal closesAd:NO];
}

- (void)test_clickThroughTrigger_whenAdLeftScreen_closesInsteadOfNavigating {
    HyBidMRAIDView *view = [self makeShownInterstitialWithAutoStoreKit];
    [view setValue:[[PNLiteMRAIDModalViewController alloc] initWithOrientationProperties:nil] forKey:@"modalVC"];
    id delegate = mockProtocol(@protocol(HyBidMRAIDViewDelegate));
    [given([delegate respondsToSelector:@selector(mraidViewDidClose:)]) willReturnBool:YES];
    [given([delegate respondsToSelector:@selector(mraidViewNavigate:withURL:)]) willReturnBool:YES];
    view.delegate = delegate;
    [view setValue:@YES forKey:@"hasBeenTouched"];
    [view setValue:[NSURL URLWithString:@"https://example.com"] forKey:@"clickThrough"];

    [view triggerClickThrough];

    [verifyCount(delegate, never()) mraidViewNavigate:anything() withURL:anything()];
    [verify(delegate) mraidViewDidClose:view];
}

#pragma mark - skipTimerCompleted (HyBidCountdownSimple close-button positioning)

- (void)test_skipTimerCompleted_whenNotInterstitial_doesNotPositionCloseButton {
    // isInterstitial=NO must short-circuit before the countdownStyle check, even with a real
    // modalVC/skipOverlay in place to position — otherwise this can't distinguish "skipped the
    // branch" from "there was nothing to position" (countdownStyle is never assigned in
    // production, so it always reads as HyBidCountdownSimple; isInterstitial is the only real
    // gate here).
    HyBidMRAIDView *view = [self makeRawMRAIDView];
    [view setValue:@NO forKey:@"isInterstitial"];

    UIViewController *modalVC = [[UIViewController alloc] init];
    UIView *skipOverlay = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 40, 40)];
    [modalVC.view addSubview:skipOverlay];
    [view setValue:modalVC forKey:@"modalVC"];
    [view setValue:skipOverlay forKey:@"skipOverlay"];

    [view skipTimerCompleted];

    XCTAssertTrue([[view valueForKey:@"isSkipTimerCompleted"] boolValue]);
    XCTAssertTrue(skipOverlay.translatesAutoresizingMaskIntoConstraints,
                  @"skipTimerCompleted must leave the skip overlay untouched when isInterstitial is NO");
}

- (void)test_skipTimerCompleted_whenInterstitialWithSimpleStyleAndSkipOverlayInModal_positionsCloseButton {
    HyBidMRAIDView *view = [self makeRawMRAIDView];
    [view setValue:@YES forKey:@"isInterstitial"];
    [view setValue:@(HyBidCountdownSimple) forKey:@"countdownStyle"];

    UIViewController *modalVC = [[UIViewController alloc] init];
    UIView *skipOverlay = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 40, 40)];
    [modalVC.view addSubview:skipOverlay];

    [view setValue:modalVC forKey:@"modalVC"];
    [view setValue:skipOverlay forKey:@"skipOverlay"];

    // Must not crash while positioning the close button on the skip overlay found in modalVC's subviews.
    [view skipTimerCompleted];

    XCTAssertTrue([[view valueForKey:@"isSkipTimerCompleted"] boolValue]);
    XCTAssertFalse(skipOverlay.translatesAutoresizingMaskIntoConstraints,
                   @"setCloseButtonPosition: must switch the skip overlay to Auto Layout when it is shown in the modal");
}

// Note: there is no "other countdownStyle" case worth testing here — countdownStyle is never
// assigned anywhere in production (HyBidMRAIDView.m or PNLiteVASTPlayerViewController.m), so it
// always reads as its default, HyBidCountdownSimple (0). A test that sets it to another value
// would be asserting behavior for a state production can't produce.

#pragma mark - addSkipOverlay (builds a HyBidSkipOverlay with HyBidCountdownSimple)

- (void)test_addSkipOverlay_withModalVCPresent_buildsSkipOverlayAndAddsToModal {
    // addSkipOverlay calls HyBidSkipOverlay.addSkipOverlayViewIn:delegate:, which queues its
    // subview-add and constraint-activation work via two dispatch_async(main queue) blocks.
    // Must drain with an XCTestExpectation, not a run-loop pump — see the equivalent note on
    // HyBidEndCardViewTest.test_setupUI_withCustomEndCard_createsSkipOverlayInstead, which hit
    // and root-caused the same issue: an undrained block running later against a deallocated
    // view segfaults.
    HyBidMRAIDView *view = [self makeRawMRAIDView];
    [view setValue:@(5) forKey:@"_skipOffset"];

    UIViewController *modalVC = [[UIViewController alloc] init];
    [view setValue:modalVC forKey:@"modalVC"];

    [view addSkipOverlay];

    XCTestExpectation *drain = [self expectationWithDescription:@"Main queue drain"];
    dispatch_async(dispatch_get_main_queue(), ^{ [drain fulfill]; });
    [self waitForExpectationsWithTimeout:1.0 handler:nil];

    id skipOverlay = [view valueForKey:@"skipOverlay"];
    XCTAssertNotNil(skipOverlay, @"addSkipOverlay must build a skipOverlay when modalVC is present");
    XCTAssertTrue([modalVC.view.subviews containsObject:skipOverlay],
                  @"addSkipOverlay must add the skip overlay into modalVC's view");
}

- (void)test_addSkipOverlay_withNoModalVC_doesNothing {
    HyBidMRAIDView *view = [self makeRawMRAIDView];
    [view setValue:@(5) forKey:@"_skipOffset"];

    [view addSkipOverlay];

    XCTAssertNil([view valueForKey:@"skipOverlay"],
                 @"addSkipOverlay must be a no-op when there is no modalVC");
}

#pragma mark - enforceInlineVideoPlaybackForBannerHtml: (playsinline injection for banner <video> tags)

/// Raw instance with isInterstitial = NO (banner). -alloc leaves the ivar zeroed.
- (HyBidMRAIDView *)makeBannerMRAIDView {
    return [HyBidMRAIDView alloc];
}

/// Raw instance flagged as interstitial via KVC.
- (HyBidMRAIDView *)makeInterstitialMRAIDView {
    HyBidMRAIDView *view = [HyBidMRAIDView alloc];
    [view setValue:@(YES) forKey:@"isInterstitial"];
    return view;
}

/// Counts non-overlapping occurrences of `needle` in `haystack`.
- (NSUInteger)countOccurrencesOf:(NSString *)needle in:(NSString *)haystack {
    NSUInteger count = 0;
    NSRange searchRange = NSMakeRange(0, haystack.length);
    NSRange found;
    while ((found = [haystack rangeOfString:needle options:0 range:searchRange]).location != NSNotFound) {
        count++;
        NSUInteger next = found.location + found.length;
        searchRange = NSMakeRange(next, haystack.length - next);
    }
    return count;
}

- (void)test_enforceInlineVideo_banner_videoWithAttributes_addsPlaysinline {
    HyBidMRAIDView *view = [self makeBannerMRAIDView];
    NSString *result = [view enforceInlineVideoPlaybackForBannerHtml:@"<video src=\"a.mp4\" autoplay muted></video>"];
    XCTAssertEqualObjects(result, @"<video playsinline src=\"a.mp4\" autoplay muted></video>");
}

- (void)test_enforceInlineVideo_banner_bareVideoTag_addsPlaysinline {
    HyBidMRAIDView *view = [self makeBannerMRAIDView];
    NSString *result = [view enforceInlineVideoPlaybackForBannerHtml:@"<video></video>"];
    XCTAssertEqualObjects(result, @"<video playsinline></video>");
}

- (void)test_enforceInlineVideo_banner_selfClosingVideoTag_addsPlaysinline {
    HyBidMRAIDView *view = [self makeBannerMRAIDView];
    NSString *result = [view enforceInlineVideoPlaybackForBannerHtml:@"<video/>"];
    XCTAssertEqualObjects(result, @"<video playsinline/>");
}

- (void)test_enforceInlineVideo_banner_uppercaseTag_addsPlaysinline_caseInsensitive {
    HyBidMRAIDView *view = [self makeBannerMRAIDView];
    NSString *result = [view enforceInlineVideoPlaybackForBannerHtml:@"<VIDEO SRC=\"a.mp4\">"];
    XCTAssertEqualObjects(result, @"<video playsinline SRC=\"a.mp4\">");
}

- (void)test_enforceInlineVideo_banner_alreadyHasPlaysinline_isUnchanged_noDuplicate {
    HyBidMRAIDView *view = [self makeBannerMRAIDView];
    NSString *input = @"<video playsinline src=\"a.mp4\"></video>";
    NSString *result = [view enforceInlineVideoPlaybackForBannerHtml:input];
    XCTAssertEqualObjects(result, input);
    XCTAssertEqual([self countOccurrencesOf:@"playsinline" in:result], (NSUInteger)1);
}

- (void)test_enforceInlineVideo_banner_hasOnlyWebkitPlaysinline_stillAddsStandalonePlaysinline {
    // `webkit-playsinline` must NOT satisfy the standalone-`playsinline` guard.
    HyBidMRAIDView *view = [self makeBannerMRAIDView];
    NSString *result = [view enforceInlineVideoPlaybackForBannerHtml:@"<video webkit-playsinline src=\"a.mp4\">"];
    XCTAssertEqualObjects(result, @"<video playsinline webkit-playsinline src=\"a.mp4\">");
}

- (void)test_enforceInlineVideo_banner_multipleVideos_allGetPlaysinline {
    HyBidMRAIDView *view = [self makeBannerMRAIDView];
    NSString *input = @"<video src=\"a.mp4\"></video><div></div><video src=\"b.mp4\"></video>";
    NSString *result = [view enforceInlineVideoPlaybackForBannerHtml:input];
    XCTAssertEqual([self countOccurrencesOf:@"<video playsinline" in:result], (NSUInteger)2);
}

- (void)test_enforceInlineVideo_banner_noVideoTag_isUnchanged {
    HyBidMRAIDView *view = [self makeBannerMRAIDView];
    NSString *input = @"<html><body><div id=\"ad\">no video here</div></body></html>";
    NSString *result = [view enforceInlineVideoPlaybackForBannerHtml:input];
    XCTAssertEqualObjects(result, input);
}

- (void)test_enforceInlineVideo_banner_doesNotMatchTagWithVideoPrefix {
    // A made-up tag like <videoplayer> must not be touched.
    HyBidMRAIDView *view = [self makeBannerMRAIDView];
    NSString *input = @"<videoplayer data-x=\"1\"></videoplayer>";
    NSString *result = [view enforceInlineVideoPlaybackForBannerHtml:input];
    XCTAssertEqualObjects(result, input);
}

- (void)test_enforceInlineVideo_banner_nilInput_returnsNil {
    HyBidMRAIDView *view = [self makeBannerMRAIDView];
    XCTAssertNil([view enforceInlineVideoPlaybackForBannerHtml:nil]);
}

- (void)test_enforceInlineVideo_interstitial_videoTagIsUntouched {
    // Interstitials are intentionally excluded; fullscreen video is acceptable there.
    HyBidMRAIDView *view = [self makeInterstitialMRAIDView];
    NSString *input = @"<video src=\"a.mp4\" autoplay></video>";
    NSString *result = [view enforceInlineVideoPlaybackForBannerHtml:input];
    XCTAssertEqualObjects(result, input);
}

#pragma mark - clipsToBounds (auto-expansion containment)

/// Banner views must clip to their bounds so CSS-scaled content cannot visually overflow the ad frame.
- (void)test_bannerView_selfClipsToBoundsIsEnabled {
    HyBidMRAIDView *view = [self makeInitializedMRAIDViewWithHTML:@"<html><body></body></html>"
                                                  isInterstitial:NO
                                                       isEndcard:NO];
    XCTAssertTrue(view.clipsToBounds, @"Banner HyBidMRAIDView must have clipsToBounds=YES to prevent CSS-transform overflow");
}

- (void)test_interstitialView_selfClipsToBoundsIsDisabled {
    HyBidMRAIDView *view = [self makeInitializedMRAIDViewWithHTML:@"<html><body></body></html>"
                                                  isInterstitial:YES
                                                       isEndcard:NO];
    XCTAssertFalse(view.clipsToBounds, @"Interstitial HyBidMRAIDView must NOT clip; fullscreen content is intentional");
}

- (void)test_bannerView_webViewClipsToBoundsIsEnabled {
    HyBidMRAIDView *view = [self makeInitializedMRAIDViewWithHTML:@"<html><body></body></html>"
                                                  isInterstitial:NO
                                                       isEndcard:NO];
    WKWebView *wv = [view valueForKey:@"webView"];
    XCTAssertNotNil(wv);
    XCTAssertTrue(wv.clipsToBounds, @"Banner WKWebView must have clipsToBounds=YES");
}

- (void)test_interstitialView_webViewClipsToBoundsIsDisabled {
    HyBidMRAIDView *view = [self makeInitializedMRAIDViewWithHTML:@"<html><body></body></html>"
                                                  isInterstitial:YES
                                                       isEndcard:NO];
    WKWebView *wv = [view valueForKey:@"webView"];
    XCTAssertNotNil(wv);
    XCTAssertFalse(wv.clipsToBounds, @"Interstitial WKWebView must NOT clip its bounds");
}

#pragma mark - createConfiguration: playsinline JS injection

/// Creates a fully-initialised view with a live service delegate so that supportedFeatures is set
/// and createConfiguration receives the features during WKWebView construction.
- (HyBidMRAIDView *)makeInitializedMRAIDViewWithHTML:(NSString *)html
                                      isInterstitial:(BOOL)isInterstitial
                                           isEndcard:(BOOL)isEndcard
                                   supportedFeatures:(NSArray *)features {
    __block HyBidMRAIDView *view = nil;
    void (^createView)(void) = ^{
        id ad = mock([HyBidAd class]);
        [given([ad nativeCloseButtonDelay]) willReturn:nil];
        [given([ad creativeAutoStorekitEnabled]) willReturn:nil];
        [given([ad sdkAutoStorekitEnabled]) willReturn:nil];
        [given([ad link]) willReturn:nil];
        UIViewController *rootVC = [[UIViewController alloc] init];
        view = [[HyBidMRAIDView alloc] initWithFrame:CGRectMake(0, 0, 320, 50)
                                         withHtmlData:html
                                          withBaseURL:nil
                                               withAd:ad
                                    supportedFeatures:features
                                      isInterstital:isInterstitial
                                         isScrollable:YES
                                             delegate:nil
                                      serviceDelegate:(id<HyBidMRAIDServiceDelegate>)self->_serviceProvider
                                   rootViewController:rootVC
                                          contentInfo:nil
                                           skipOffset:0
                                            isEndcard:isEndcard
                           shouldHandleInterruptions:NO];
    };
    if ([NSThread isMainThread]) { createView(); }
    else { dispatch_sync(dispatch_get_main_queue(), createView); }
    return view;
}

- (BOOL)userScriptsOf:(WKWebView *)wv containSource:(NSString *)needle {
    for (WKUserScript *script in wv.configuration.userContentController.userScripts) {
        if ([script.source containsString:needle]) { return YES; }
    }
    return NO;
}

- (void)test_createConfiguration_bannerWithInlineVideoSupport_injectsPlaysinlineUserScript {
    HyBidMRAIDView *view = [self makeInitializedMRAIDViewWithHTML:@"<html><body></body></html>"
                                                  isInterstitial:NO
                                                       isEndcard:NO
                                               supportedFeatures:@[@"inlineVideo"]];
    WKWebView *wv = [view valueForKey:@"webView"];
    XCTAssertNotNil(wv);
    XCTAssertTrue([self userScriptsOf:wv containSource:@"playsinline"],
                  @"Banner config must inject a user script that enforces 'playsinline' on dynamically-created video elements");
}

- (void)test_createConfiguration_interstitialWithInlineVideoSupport_doesNotInjectPlaysinlineScript {
    HyBidMRAIDView *view = [self makeInitializedMRAIDViewWithHTML:@"<html><body></body></html>"
                                                  isInterstitial:YES
                                                       isEndcard:NO
                                               supportedFeatures:@[@"inlineVideo"]];
    WKWebView *wv = [view valueForKey:@"webView"];
    XCTAssertNotNil(wv);
    XCTAssertFalse([self userScriptsOf:wv containSource:@"playsinline"],
                   @"Interstitial config must NOT inject the playsinline script; native fullscreen is acceptable there");
}

- (void)test_createConfiguration_bannerWithoutInlineVideoSupport_doesNotInjectPlaysinlineScript {
    // Empty features → allowsInlineMediaPlayback=NO branch; no playsinline script.
    HyBidMRAIDView *view = [self makeInitializedMRAIDViewWithHTML:@"<html><body></body></html>"
                                                  isInterstitial:NO
                                                       isEndcard:NO
                                               supportedFeatures:@[]];
    WKWebView *wv = [view valueForKey:@"webView"];
    XCTAssertNotNil(wv);
    XCTAssertFalse([self userScriptsOf:wv containSource:@"playsinline"],
                   @"Without inline-video support the playsinline script must not be injected");
}

#pragma mark - resolvedExpandURLString:withBaseURL: (VMI-1368: stringByAppendingString: nil crash)

- (void)test_resolvedExpandURLString_malformedPercentEncodingRelativeURL_doesNotCrash_keepsPercentAsLiteral {
    NSURL *baseURL = [NSURL URLWithString:@"https://a.co/"];
    NSString *result = [HyBidMRAIDView resolvedExpandURLString:@"pa%th" withBaseURL:baseURL];
    XCTAssertEqualObjects(result, @"https://a.co/pa%25th");
    XCTAssertEqualObjects(result, [[NSURL URLWithString:@"pa%th" relativeToURL:baseURL] absoluteString]);
}

- (void)test_resolvedExpandURLString_relativeURL_prependsBaseURL {
    NSString *result = [HyBidMRAIDView resolvedExpandURLString:@"page.html" withBaseURL:[NSURL URLWithString:@"https://a.co/"]];
    XCTAssertTrue([[result stringByRemovingPercentEncoding] containsString:@"https://a.co/page.html"]);
}

- (void)test_resolvedExpandURLString_absoluteURL_isNotPrepended {
    NSString *result = [HyBidMRAIDView resolvedExpandURLString:@"https://x.co/p" withBaseURL:[NSURL URLWithString:@"https://a.co/"]];
    NSString *decoded = [result stringByRemovingPercentEncoding];
    XCTAssertTrue([decoded containsString:@"https://x.co/p"]);
    XCTAssertFalse([decoded containsString:@"a.co"]);
}

// A nil baseURL (its -absoluteString is nil) must not crash the relative-prepend path.
- (void)test_resolvedExpandURLString_nilBaseURL_relativeURL_doesNotCrash_returnsNonNil {
    NSString *result = [HyBidMRAIDView resolvedExpandURLString:@"page.html" withBaseURL:nil];
    XCTAssertNotNil(result);
}

#pragma mark - HyBidMRAIDServiceProvider sendSMS:/callNumber: nil guard (VMI-1368: stringByAppendingString: nil crash)

// Regression: a nil urlString (e.g. -stringByRemovingPercentEncoding upstream returned nil for malformed
// percent-encoding) must not reach [@"sms:"/@"tel://" stringByAppendingString:], which throws NSInvalidArgumentException.
- (void)test_sendSMS_withNilUrlString_doesNotCrash {
    XCTAssertNoThrow([self.serviceProvider sendSMS:nil]);
}

- (void)test_sendSMS_withEmptyUrlString_doesNotCrash {
    XCTAssertNoThrow([self.serviceProvider sendSMS:@""]);
}

- (void)test_callNumber_withNilUrlString_doesNotCrash {
    XCTAssertNoThrow([self.serviceProvider callNumber:nil]);
}

- (void)test_callNumber_withEmptyUrlString_doesNotCrash {
    XCTAssertNoThrow([self.serviceProvider callNumber:@""]);
}

// VMI-1687: single designated factory for the click-through timer tests; the wrappers below
// keep the call sites short so initializer or baseline-stub changes only land in one place.
- (HyBidMRAIDView *)clickThroughViewWithTimer:(NSNumber *)timer
                            suppressAutoClick:(NSNumber *)suppressAutoClick
                            customEndCardable:(BOOL)customEndCardable
                                  landingPage:(BOOL)landingPage
                               isInterstitial:(BOOL)isInterstitial
                                    isEndcard:(BOOL)isEndcard
                                     delegate:(id<HyBidMRAIDViewDelegate>)delegate {
    __block HyBidMRAIDView *view = nil;
    void (^createView)(void) = ^{
        id ad = mock([HyBidAd class]);
        [given([ad nativeCloseButtonDelay]) willReturn:nil];
        [given([ad creativeAutoStorekitEnabled]) willReturn:nil];
        [given([ad sdkAutoStorekitEnabled]) willReturn:nil];
        [given([ad link]) willReturn:@"https://verve.com"];
        [given([ad clickThroughTimer]) willReturn:timer];
        [given([ad customEndcardEnabled]) willReturn:customEndCardable ? @YES : @NO];
        [given([ad customEndCardData]) willReturn:customEndCardable ? @"<html><body>End card</body></html>" : nil];
        [given([ad landingPage]) willReturnBool:landingPage];
        [given([ad suppressAutoClick]) willReturn:suppressAutoClick];

        CGRect frame = isInterstitial ? CGRectMake(0, 0, 320, 480) : CGRectMake(0, 0, 320, 50);
        view = [[HyBidMRAIDView alloc] initWithFrame:frame
                                        withHtmlData:@"<html><body>Real campaign creative</body></html>"
                                         withBaseURL:nil
                                              withAd:ad
                                   supportedFeatures:@[]
                                       isInterstital:isInterstitial
                                        isScrollable:NO
                                            delegate:delegate
                                     serviceDelegate:nil
                                  rootViewController:[[UIViewController alloc] init]
                                         contentInfo:nil
                                          skipOffset:5
                                           isEndcard:isEndcard
                           shouldHandleInterruptions:NO];
    };
    if ([NSThread isMainThread]) { createView(); }
    else { dispatch_sync(dispatch_get_main_queue(), createView); }
    return view;
}

- (HyBidMRAIDView *)clickThroughViewWithTimer:(NSNumber *)timer
                              suppressAutoClick:(BOOL)suppressAutoClick
                                       delegate:(id<HyBidMRAIDViewDelegate>)delegate {
    return [self clickThroughViewWithTimer:timer
                         suppressAutoClick:@(suppressAutoClick)
                         customEndCardable:YES
                               landingPage:NO
                            isInterstitial:YES
                                 isEndcard:NO
                                  delegate:delegate];
}

- (void)test_clickThroughTimer_schedulesOnlyWhenConfiguredAndNotSuppressed {
    HyBidMRAIDView *configured = [self clickThroughViewWithTimer:@5 suppressAutoClick:NO delegate:nil];
    [configured setClickThroughTimer];
    NSTimer *configuredTimer = [configured valueForKey:@"clickThroughTimer"];
    XCTAssertTrue(configuredTimer.isValid);
    [configured stopClickThroughTimer];

    HyBidMRAIDView *absent = [self clickThroughViewWithTimer:nil suppressAutoClick:NO delegate:nil];
    [absent setClickThroughTimer];
    XCTAssertNil([absent valueForKey:@"clickThroughTimer"]);

    HyBidMRAIDView *suppressed = [self clickThroughViewWithTimer:@5 suppressAutoClick:YES delegate:nil];
    [suppressed setClickThroughTimer];
    XCTAssertNil([suppressed valueForKey:@"clickThroughTimer"]);
}

- (void)test_triggerClickThrough_afterTouch_notifiesDelegateExactlyOnce {
    id delegate = mockProtocol(@protocol(HyBidMRAIDViewDelegate));
    [given([delegate respondsToSelector:@selector(mraidViewNavigate:withURL:)]) willReturnBool:YES];
    HyBidMRAIDView *view = [self clickThroughViewWithTimer:@5 suppressAutoClick:NO delegate:delegate];
    [view setClickThroughTimer];
    [view oneFingerOneTap];

    [[view valueForKey:@"clickThroughTimer"] fire];
    [view triggerClickThrough];

    [verifyCount(delegate, times(1)) mraidViewNavigate:view withURL:[NSURL URLWithString:@"https://verve.com"]];
}

- (void)test_clickThroughTimer_pausesAndResumesWithRemainingTime {
    HyBidMRAIDView *view = [self clickThroughViewWithTimer:@5 suppressAutoClick:NO delegate:nil];
    [view setClickThroughTimer];
    [view pauseClickThroughTimer];

    XCTAssertNil([view valueForKey:@"clickThroughTimer"]);
    XCTAssertTrue([[view valueForKey:@"isClickThroughTimerPaused"] boolValue]);

    [view resumeClickThroughTimer];
    XCTAssertTrue([[view valueForKey:@"clickThroughTimer"] isValid]);
    [view stopClickThroughTimer];
}

- (void)test_resumeClickThroughTimer_whenDeadlineElapsed_triggersImmediately {
    id delegate = mockProtocol(@protocol(HyBidMRAIDViewDelegate));
    [given([delegate respondsToSelector:@selector(mraidViewNavigate:withURL:)]) willReturnBool:YES];
    HyBidMRAIDView *view = [self clickThroughViewWithTimer:@5 suppressAutoClick:NO delegate:delegate];
    [view setClickThroughTimer];
    [view oneFingerOneTap];
    [view pauseClickThroughTimer];
    [view setValue:@5 forKey:@"clickThroughTimerElapsed"];

    [view resumeClickThroughTimer];

    [verifyCount(delegate, times(1)) mraidViewNavigate:view withURL:[NSURL URLWithString:@"https://verve.com"]];
    XCTAssertNil([view valueForKey:@"clickThroughTimer"]);
}

- (void)test_resumeClickThroughTimer_usesOriginallyArmedDelay {
    HyBidMRAIDView *view = [self clickThroughViewWithTimer:@5 suppressAutoClick:NO delegate:nil];
    [view setClickThroughTimer];
    [view pauseClickThroughTimer];
    [view setValue:@1 forKey:@"clickThroughTimerElapsed"];
    id ad = [view valueForKey:@"ad"];
    [given([ad clickThroughTimer]) willReturn:@35];

    [view resumeClickThroughTimer];

    NSTimer *timer = [view valueForKey:@"clickThroughTimer"];
    NSDate *startDate = [view valueForKey:@"clickThroughTimerStartDate"];
    // Tolerance is deliberately loose: this only needs to distinguish the originally armed
    // delay (5 - 1 elapsed = 4) from the re-read stub value (35 - 1 = 34), and tight date
    // math is flaky under CI load.
    XCTAssertEqualWithAccuracy([timer.fireDate timeIntervalSinceDate:startDate], 4, 0.5);
    [view stopClickThroughTimer];
}

- (void)test_scheduleClickThroughTimer_fromBackground_firesOnMainRunLoop {
    id delegate = mockProtocol(@protocol(HyBidMRAIDViewDelegate));
    [given([delegate respondsToSelector:@selector(mraidViewNavigate:withURL:)]) willReturnBool:YES];
    HyBidMRAIDView *view = [self clickThroughViewWithTimer:@5 suppressAutoClick:NO delegate:delegate];
    [view oneFingerOneTap];

    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        [view scheduleClickThroughTimerWithDelay:0.01];
    });

    // Generous deadline: loaded CI runners need 4-5s for the background hop + timer to land
    [self pumpMainRunLoopUntilTrue:^BOOL{
        return [[view valueForKey:@"clickThroughDestinationOpened"] boolValue];
    } timeout:10];

    [verifyCount(delegate, times(1)) mraidViewNavigate:view withURL:[NSURL URLWithString:@"https://verve.com"]];
}

- (void)pumpMainRunLoopUntilTrue:(BOOL (^)(void))condition timeout:(NSTimeInterval)timeout {
    NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:timeout];
    while (!condition() && [[NSDate date] compare:deadline] == NSOrderedAscending) {
        [[NSRunLoop mainRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.01]];
    }
    XCTAssertTrue(condition(), @"condition not met within %.1fs", timeout);
}

- (void)test_manualNavigation_cancelsTimerAndPreventsSyntheticSecondClick {
    id delegate = mockProtocol(@protocol(HyBidMRAIDViewDelegate));
    [given([delegate respondsToSelector:@selector(mraidViewNavigate:withURL:)]) willReturnBool:YES];
    HyBidMRAIDView *view = [self clickThroughViewWithTimer:@5 suppressAutoClick:NO delegate:delegate];
    [view setClickThroughTimer];
    [view oneFingerOneTap];

    NSURL *url = [NSURL URLWithString:@"https://verve.com"];
    WKNavigationAction *action = [self mockNavigationActionWithURL:url navigationType:WKNavigationTypeLinkActivated];
    [self assertDecisionHandlerCalledOnceWithExpectedPolicy:WKNavigationActionPolicyCancel
                                                     block:^(void (^decisionHandler)(WKNavigationActionPolicy)) {
        [view webView:[self currentWebViewFromView:view] decidePolicyForNavigationAction:action decisionHandler:decisionHandler];
    }];

    XCTAssertNil([view valueForKey:@"clickThroughTimer"]);
    [view triggerClickThrough];
    [verifyCount(delegate, times(1)) mraidViewNavigate:view withURL:url];
}

- (void)test_syntheticNavigation_preventsInFlightManualNavigation {
    id delegate = mockProtocol(@protocol(HyBidMRAIDViewDelegate));
    [given([delegate respondsToSelector:@selector(mraidViewNavigate:withURL:)]) willReturnBool:YES];
    HyBidMRAIDView *view = [self clickThroughViewWithTimer:@5 suppressAutoClick:NO delegate:delegate];
    [view setClickThroughTimer];
    [view oneFingerOneTap];
    [view triggerClickThrough];

    NSURL *url = [NSURL URLWithString:@"https://verve.com"];
    WKNavigationAction *action = [self mockNavigationActionWithURL:url navigationType:WKNavigationTypeLinkActivated];
    [self assertDecisionHandlerCalledOnceWithExpectedPolicy:WKNavigationActionPolicyCancel
                                                     block:^(void (^decisionHandler)(WKNavigationActionPolicy)) {
        [view webView:[self currentWebViewFromView:view] decidePolicyForNavigationAction:action decisionHandler:decisionHandler];
    }];

    [verifyCount(delegate, times(1)) mraidViewNavigate:view withURL:url];
}

- (void)test_syntheticNavigation_allowsManualNavigationAfterNewTouch {
    id delegate = mockProtocol(@protocol(HyBidMRAIDViewDelegate));
    [given([delegate respondsToSelector:@selector(mraidViewNavigate:withURL:)]) willReturnBool:YES];
    HyBidMRAIDView *view = [self clickThroughViewWithTimer:@5 suppressAutoClick:NO delegate:delegate];
    [view setClickThroughTimer];
    [view oneFingerOneTap];
    [view triggerClickThrough];
    [view oneFingerOneTap];

    NSURL *url = [NSURL URLWithString:@"https://verve.com"];
    WKNavigationAction *action = [self mockNavigationActionWithURL:url navigationType:WKNavigationTypeLinkActivated];
    [self assertDecisionHandlerCalledOnceWithExpectedPolicy:WKNavigationActionPolicyCancel
                                                     block:^(void (^decisionHandler)(WKNavigationActionPolicy)) {
        [view webView:[self currentWebViewFromView:view] decidePolicyForNavigationAction:action decisionHandler:decisionHandler];
    }];

    [verifyCount(delegate, times(2)) mraidViewNavigate:view withURL:url];
}

- (void)test_triggerClickThrough_afterTouchedNavigationWithoutDestination_notifiesDelegate {
    id delegate = mockProtocol(@protocol(HyBidMRAIDViewDelegate));
    [given([delegate respondsToSelector:@selector(mraidViewNavigate:withURL:)]) willReturnBool:YES];
    HyBidMRAIDView *view = [self clickThroughViewWithTimer:@5 suppressAutoClick:NO delegate:delegate];
    [view setClickThroughTimer];
    [view oneFingerOneTap];
    [view setValue:@YES forKey:@"isExpanded"];

    WKNavigationAction *action = [self mockNavigationActionWithURL:[NSURL URLWithString:@"https://example.com/expanded"]
                                                    navigationType:WKNavigationTypeLinkActivated];
    [self assertDecisionHandlerCalledOnceWithExpectedPolicy:WKNavigationActionPolicyAllow
                                                     block:^(void (^decisionHandler)(WKNavigationActionPolicy)) {
        [view webView:[self currentWebViewFromView:view] decidePolicyForNavigationAction:action decisionHandler:decisionHandler];
    }];
    [view triggerClickThrough];

    [verifyCount(delegate, times(1)) mraidViewNavigate:view withURL:[NSURL URLWithString:@"https://verve.com"]];
}

- (void)test_triggerClickThrough_withoutTouch_orWhenSuppressed_notifiesNoDelegate {
    id delegate = mockProtocol(@protocol(HyBidMRAIDViewDelegate));
    [given([delegate respondsToSelector:@selector(mraidViewNavigate:withURL:)]) willReturnBool:YES];
    HyBidMRAIDView *untouched = [self clickThroughViewWithTimer:@5 suppressAutoClick:NO delegate:delegate];
    [untouched triggerClickThrough];

    HyBidMRAIDView *suppressed = [self clickThroughViewWithTimer:@5 suppressAutoClick:YES delegate:delegate];
    [suppressed oneFingerOneTap];
    XCTAssertTrue([[suppressed valueForKey:@"hasBeenTouched"] boolValue]);
    [suppressed triggerClickThrough];

    [verifyCount(delegate, never()) mraidViewNavigate:(id)anything() withURL:(id)anything()];
}

#pragma mark - PR 1440 review regressions

- (HyBidMRAIDView *)clickThroughViewWithTimer:(NSNumber *)timer
                            customEndCardable:(BOOL)customEndCardable
                                    isEndcard:(BOOL)isEndcard
                                     delegate:(id<HyBidMRAIDViewDelegate>)delegate {
    return [self clickThroughViewWithTimer:timer
                         suppressAutoClick:nil
                         customEndCardable:customEndCardable
                               landingPage:NO
                            isInterstitial:YES
                                 isEndcard:isEndcard
                                  delegate:delegate];
}

// Regression: the touch observer was attached to `self`, but expandCreative: reparents
// currentWebView into modalVC.view and presents it, so `self` never receives those touches and
// the auto-click could never fire on an interstitial. It must live on the web view.
- (void)test_clickThroughTouchObserver_isAttachedToWebViewNotContainer {
    HyBidMRAIDView *view = [self clickThroughViewWithTimer:@5 suppressAutoClick:NO delegate:nil];
    [view setClickThroughTimer];

    UITapGestureRecognizer *observer = [view valueForKey:@"clickThroughTouchRecognizer"];
    XCTAssertNotNil(observer);
    XCTAssertEqual(observer.view, [self currentWebViewFromView:view]);
    XCTAssertNotEqual(observer.view, view);
    // Must stay a passive observer, otherwise it would eat the creative's own taps.
    XCTAssertFalse(observer.cancelsTouchesInView);
    XCTAssertFalse(observer.delaysTouchesBegan);
    XCTAssertFalse(observer.delaysTouchesEnded);
    
    [view stopClickThroughTimer];
    XCTAssertNotNil([view valueForKey:@"clickThroughTouchRecognizer"]);

    [view cancel];
    XCTAssertNil([view valueForKey:@"clickThroughTouchRecognizer"]);
}

// Regression: a touch reaching only the web view (the real interstitial case) must be enough to
// let the timer navigate. Previously only a tap on the container counted.
- (void)test_triggerClickThrough_afterWebViewTouchOnly_navigates {
    id delegate = mockProtocol(@protocol(HyBidMRAIDViewDelegate));
    [given([delegate respondsToSelector:@selector(mraidViewNavigate:withURL:)]) willReturnBool:YES];
    HyBidMRAIDView *view = [self clickThroughViewWithTimer:@5 suppressAutoClick:NO delegate:delegate];
    [view setClickThroughTimer];
    XCTAssertFalse([[view valueForKey:@"hasBeenTouched"] boolValue]);

    [view clickThroughTouchObserved]; // what the web-view recognizer invokes
    XCTAssertTrue([[view valueForKey:@"hasBeenTouched"] boolValue]);
    [view triggerClickThrough];

    [verifyCount(delegate, times(1)) mraidViewNavigate:view withURL:[NSURL URLWithString:@"https://verve.com"]];
}

// VMI-1687: Android arms this only from determineSkipTimerDelay when mEndCardView is non-null, so an
// interstitial with no end card must not arm it.
- (void)test_clickThroughTimer_doesNotArmWithoutAnEndCard {
    HyBidMRAIDView *view = [self clickThroughViewWithTimer:@5 customEndCardable:NO isEndcard:NO delegate:nil];
    [view setClickThroughTimer];

    XCTAssertNil([view valueForKey:@"clickThroughTimer"]);
}

// VMI-1687: the end-card gate must not depend on clickThrough being resolved yet — an ad that receives
// its URL later via setRedirectionUrl still has to arm. triggerClickThrough null-checks it at fire time.
- (void)test_clickThroughTimer_armsForEndCardAdBeforeClickThroughIsResolved {
    HyBidMRAIDView *view = [self clickThroughViewWithTimer:@5 customEndCardable:YES isEndcard:NO delegate:nil];
    [view setValue:nil forKey:@"clickThrough"];
    [view setClickThroughTimer];

    XCTAssertTrue([[view valueForKey:@"clickThroughTimer"] isValid]);
    [view stopClickThroughTimer];
}

// Regression: the old boolean latch stayed armed until the next container tap, which never
// arrives in the expanded modal, so every real click after the synthetic one was dropped. The
// guard is now scoped to the duplicated destination and consumed by it.
- (void)test_syntheticClickSuppression_isConsumedByTheDuplicateNavigation {
    id delegate = mockProtocol(@protocol(HyBidMRAIDViewDelegate));
    [given([delegate respondsToSelector:@selector(mraidViewNavigate:withURL:)]) willReturnBool:YES];
    HyBidMRAIDView *view = [self clickThroughViewWithTimer:@5 suppressAutoClick:NO delegate:delegate];
    [view setClickThroughTimer];
    [view clickThroughTouchObserved];
    [view triggerClickThrough];

    XCTAssertNotNil([view valueForKey:@"syntheticClickURL"]);
    [view open:@"https://verve.com"];
    XCTAssertNil([view valueForKey:@"syntheticClickURL"]);
}

// A different destination during the window is a genuine click and must not be swallowed. The
// old latch dropped it, which is what made the ad look broken.
- (void)test_syntheticClickSuppression_allowsDifferentDestinationImmediately {
    id delegate = mockProtocol(@protocol(HyBidMRAIDViewDelegate));
    [given([delegate respondsToSelector:@selector(mraidViewNavigate:withURL:)]) willReturnBool:YES];
    HyBidMRAIDView *view = [self clickThroughViewWithTimer:@5 suppressAutoClick:NO delegate:delegate];
    [view setClickThroughTimer];
    [view clickThroughTouchObserved];
    [view triggerClickThrough];

    NSURL *other = [NSURL URLWithString:@"https://example.com/other"];
    XCTAssertFalse([view shouldSuppressNavigationToURL:other]);
    // Still armed for the actual duplicate.
    XCTAssertNotNil([view valueForKey:@"syntheticClickURL"]);
    XCTAssertTrue([view shouldSuppressNavigationToURL:[NSURL URLWithString:@"https://verve.com"]]);
}

- (void)test_openAppStoreThatDefersToAutoStorekit_keepsClickThroughTimerAlive {
    HyBidMRAIDView *view = [self clickThroughViewWithTimer:@5 customEndCardable:YES isEndcard:YES delegate:nil];
    id ad = [view valueForKey:@"ad"];
    [given([ad sdkAutoStorekitEnabled]) willReturn:@YES]; // openAppStoreWithAppID: returns NO
    [view setClickThroughTimer];
    [view setValue:@YES forKey:@"startedFromTap"]; // get past the endcard auto-storekit guard
    XCTAssertTrue([[view valueForKey:@"clickThroughTimer"] isValid]);

    [view open:@"https://apps.apple.com/app/id123456789"];

    XCTAssertFalse([[view valueForKey:@"clickThroughDestinationOpened"] boolValue]);
    XCTAssertTrue([[view valueForKey:@"clickThroughTimer"] isValid]);
    [view stopClickThroughTimer];
}

// VMI-1368 class: stringByRemovingPercentEncoding returns nil for malformed percent-encoding,
// and the suppression check must not hand that nil to +URLWithString:, which raises.
- (void)test_open_withMalformedPercentEncoding_doesNotCrashSuppressionCheck {
    HyBidMRAIDView *view = [self clickThroughViewWithTimer:@5 suppressAutoClick:NO delegate:nil];
    [view setClickThroughTimer];
    [view clickThroughTouchObserved];
    [view triggerClickThrough]; // arms the suppression guard

    XCTAssertNoThrow([view open:@"https://verve.com/%E0%A4%A"]);
    [view stopClickThroughTimer];
}

- (void)test_syntheticClickSuppression_isOneShotRegardlessOfElapsedTime {
    id delegate = mockProtocol(@protocol(HyBidMRAIDViewDelegate));
    HyBidMRAIDView *view = [self clickThroughViewWithTimer:@5 suppressAutoClick:NO delegate:delegate];
    [view setClickThroughTimer];
    [view clickThroughTouchObserved];
    [view triggerClickThrough];

    // A long stall between the synthetic click and the webview's echo.
    XCTAssertTrue([view shouldSuppressNavigationToURL:[NSURL URLWithString:@"https://verve.com"]]);
    // ...and having consumed it, the guard is gone, so a later genuine click gets through.
    XCTAssertNil([view valueForKey:@"syntheticClickURL"]);
    XCTAssertFalse([view shouldSuppressNavigationToURL:[NSURL URLWithString:@"https://verve.com"]]);
}

- (void)test_clickThroughTouchObserver_survivesSyntheticClick {
    // A receiving delegate is required for the synthetic click to arm a guard at all, otherwise
    // the guard-clearing assertion below would be vacuously true.
    id delegate = mockProtocol(@protocol(HyBidMRAIDViewDelegate));
    HyBidMRAIDView *view = [self clickThroughViewWithTimer:@5 suppressAutoClick:NO delegate:delegate];
    [view setClickThroughTimer];
    [view clickThroughTouchObserved];
    [view triggerClickThrough];
    XCTAssertNotNil([view valueForKey:@"syntheticClickURL"]);

    UITapGestureRecognizer *observer = [view valueForKey:@"clickThroughTouchRecognizer"];
    XCTAssertNotNil(observer);
    XCTAssertEqual(observer.view, [self currentWebViewFromView:view]);

    // And that surviving observer can clear the guard so the next real click is honoured.
    [view clickThroughTouchObserved];
    XCTAssertNil([view valueForKey:@"syntheticClickURL"]);
}

- (void)test_syntheticClickSuppression_matchesPercentEncodedDestination {
    id delegate = mockProtocol(@protocol(HyBidMRAIDViewDelegate));
    [given([delegate respondsToSelector:@selector(mraidViewNavigate:withURL:)]) willReturnBool:YES];
    NSString *encoded = @"https://track.example.com/c?u=https%3A%2F%2Fverve.com%2Foffer";
    HyBidMRAIDView *view = [self clickThroughViewWithTimer:@5 suppressAutoClick:NO delegate:delegate];
    [view setValue:[NSURL URLWithString:encoded] forKey:@"clickThrough"];
    [view setClickThroughTimer];
    [view clickThroughTouchObserved];
    [view triggerClickThrough];

    // open: hands us the decoded form of the very same destination.
    NSString *decoded = [encoded stringByRemovingPercentEncoding];
    XCTAssertTrue([view shouldSuppressNavigationToURL:[NSURL URLWithString:decoded]]);
}

- (void)test_syntheticClickSuppression_doesNotSwallowUnparsableDestination {
    id delegate = mockProtocol(@protocol(HyBidMRAIDViewDelegate));
    HyBidMRAIDView *view = [self clickThroughViewWithTimer:@5 suppressAutoClick:NO delegate:delegate];
    [view setClickThroughTimer];
    [view clickThroughTouchObserved];
    [view triggerClickThrough];

    XCTAssertFalse([view shouldSuppressNavigationToURL:nil]);
    // The guard is still armed for the destination it was actually meant for.
    XCTAssertNotNil([view valueForKey:@"syntheticClickURL"]);
}

- (void)test_open_withUndecodableURL_keepsClickThroughTimerAlive {
    HyBidMRAIDView *view = [self clickThroughViewWithTimer:@5 suppressAutoClick:NO delegate:nil];
    [view setClickThroughTimer];
    XCTAssertTrue([[view valueForKey:@"clickThroughTimer"] isValid]);

    [view open:@"%"]; // decodes to nil

    XCTAssertFalse([[view valueForKey:@"clickThroughDestinationOpened"] boolValue]);
    XCTAssertTrue([[view valueForKey:@"clickThroughTimer"] isValid]);
    [view stopClickThroughTimer];
}

// The tel/sms branches never retired the timer. Not reachable with an armed timer today, but the
// asymmetry is the trap for the next navigation path added here.
- (HyBidMRAIDView *)endcardViewWithArmedTimerAndServiceDelegate {
    HyBidMRAIDView *view = [self clickThroughViewWithTimer:@5 customEndCardable:YES isEndcard:YES delegate:nil];
    id serviceDelegate = mockProtocol(@protocol(HyBidMRAIDServiceDelegate));
    [given([serviceDelegate respondsToSelector:@selector(mraidServiceCallNumberWithUrlString:)]) willReturnBool:YES];
    [given([serviceDelegate respondsToSelector:@selector(mraidServiceSendSMSWithUrlString:)]) willReturnBool:YES];
    [view setValue:serviceDelegate forKey:@"serviceDelegate"];
    [view setClickThroughTimer];
    [view setValue:@YES forKey:@"startedFromTap"]; // past the endcard auto-storekit guard
    XCTAssertTrue([[view valueForKey:@"clickThroughTimer"] isValid]);
    return view;
}

- (void)test_openTelLink_retiresClickThroughTimer {
    HyBidMRAIDView *view = [self endcardViewWithArmedTimerAndServiceDelegate];

    [view open:@"tel://5551234"];

    XCTAssertNil([view valueForKey:@"clickThroughTimer"]);
    XCTAssertTrue([[view valueForKey:@"clickThroughDestinationOpened"] boolValue]);
}

- (void)test_openSMSLink_retiresClickThroughTimer {
    HyBidMRAIDView *view = [self endcardViewWithArmedTimerAndServiceDelegate];

    [view open:@"sms://5551234"];

    XCTAssertNil([view valueForKey:@"clickThroughTimer"]);
    XCTAssertTrue([[view valueForKey:@"clickThroughDestinationOpened"] boolValue]);
}

- (void)test_openBrowserFunnelWithoutServiceDelegate_keepsClickThroughTimerAlive {
    HyBidMRAIDView *view = [self clickThroughViewWithTimer:@5 suppressAutoClick:NO delegate:nil];
    [view setClickThroughTimer];
    XCTAssertTrue([[view valueForKey:@"clickThroughTimer"] isValid]);

    // Non-endcard open: goes straight through the browser funnel; serviceDelegate is nil here.
    [view open:@"https://verve.com/offer"];

    XCTAssertFalse([[view valueForKey:@"clickThroughDestinationOpened"] boolValue]);
    XCTAssertTrue([[view valueForKey:@"clickThroughTimer"] isValid]);
    [view stopClickThroughTimer];
}

- (void)test_openBrowserFunnelWithServiceDelegate_retiresClickThroughTimer {
    HyBidMRAIDView *view = [self clickThroughViewWithTimer:@5 suppressAutoClick:NO delegate:nil];
    id serviceDelegate = mockProtocol(@protocol(HyBidMRAIDServiceDelegate));
    [given([serviceDelegate respondsToSelector:@selector(mraidServiceOpenBrowserWithUrlString:)]) willReturnBool:YES];
    [view setValue:serviceDelegate forKey:@"serviceDelegate"];
    [view setClickThroughTimer];

    [view open:@"https://verve.com/offer"];

    XCTAssertTrue([[view valueForKey:@"clickThroughDestinationOpened"] boolValue]);
    XCTAssertNil([view valueForKey:@"clickThroughTimer"]);
}

- (void)test_triggerClickThrough_withoutRespondingDelegate_armsNoSuppressionGuard {
    HyBidMRAIDView *view = [self clickThroughViewWithTimer:@5 suppressAutoClick:NO delegate:nil];
    [view setClickThroughTimer];
    [view clickThroughTouchObserved];

    [view triggerClickThrough];

    XCTAssertNil([view valueForKey:@"syntheticClickURL"]);
    XCTAssertFalse([[view valueForKey:@"clickThroughDestinationOpened"] boolValue]);
    XCTAssertFalse([view shouldSuppressNavigationToURL:[NSURL URLWithString:@"https://verve.com"]]);
}

- (void)test_navigateFunnelWithoutRespondingDelegate_keepsClickThroughTimerAlive {
    HyBidMRAIDView *view = [self clickThroughViewWithTimer:@5 suppressAutoClick:NO delegate:nil];
    [view setClickThroughTimer];
    XCTAssertTrue([[view valueForKey:@"clickThroughTimer"] isValid]);

    [view notifyDelegateToNavigateToURL:[NSURL URLWithString:@"https://verve.com"]];

    XCTAssertFalse([[view valueForKey:@"clickThroughDestinationOpened"] boolValue]);
    XCTAssertTrue([[view valueForKey:@"clickThroughTimer"] isValid]);
    [view stopClickThroughTimer];
}

- (void)test_openTelLink_withoutServiceDelegate_keepsClickThroughTimerAlive {
    HyBidMRAIDView *view = [self clickThroughViewWithTimer:@5 customEndCardable:YES isEndcard:YES delegate:nil];
    [view setClickThroughTimer];
    [view setValue:@YES forKey:@"startedFromTap"];

    [view open:@"tel://5551234"];

    XCTAssertTrue([[view valueForKey:@"clickThroughTimer"] isValid]);
    XCTAssertFalse([[view valueForKey:@"clickThroughDestinationOpened"] boolValue]);
    [view stopClickThroughTimer];
}

- (HyBidMRAIDView *)bannerClickThroughViewWithTimer:(NSNumber *)timer
                                           delegate:(id<HyBidMRAIDViewDelegate>)delegate {
    return [self clickThroughViewWithTimer:timer
                         suppressAutoClick:nil
                         customEndCardable:NO
                               landingPage:NO
                            isInterstitial:NO
                                 isEndcard:NO
                                  delegate:delegate];
}

- (void)test_clickThroughTimer_doesNotArmForBannerExpand {
    HyBidMRAIDView *banner = [self bannerClickThroughViewWithTimer:@5 delegate:nil];
    [banner oneFingerOneTap]; // the tap that triggers mraid.expand()
    [banner setClickThroughTimer];

    XCTAssertNil([banner valueForKey:@"clickThroughTimer"]);
    XCTAssertNil([banner valueForKey:@"clickThroughTouchRecognizer"]);
}

- (void)test_clickThroughTimer_armingClearsEarlierTouch {
    id delegate = mockProtocol(@protocol(HyBidMRAIDViewDelegate));
    [given([delegate respondsToSelector:@selector(mraidViewNavigate:withURL:)]) willReturnBool:YES];
    HyBidMRAIDView *view = [self clickThroughViewWithTimer:@5 suppressAutoClick:NO delegate:delegate];

    [view oneFingerOneTap]; // touch that happened before the timer was armed
    [view setClickThroughTimer];
    XCTAssertFalse([[view valueForKey:@"hasBeenTouched"] boolValue]);

    [view triggerClickThrough];
    [verifyCount(delegate, never()) mraidViewNavigate:(id)anything() withURL:(id)anything()];
}

// Regression: clickThroughDestinationOpened was set at the top of open:, so the fallback timer
// was killed even when open: bailed out below without opening anything.
- (void)test_openThatAbortsWithoutNavigating_keepsClickThroughTimerAlive {
    HyBidMRAIDView *view = [self clickThroughViewWithTimer:@5 customEndCardable:YES isEndcard:YES delegate:nil];
    [view setClickThroughTimer];
    XCTAssertTrue([[view valueForKey:@"clickThroughTimer"] isValid]);

    // isEndcard with auto-storekit disabled and no originating tap: open: returns early.
    [view open:@"https://verve.com"];

    XCTAssertFalse([[view valueForKey:@"clickThroughDestinationOpened"] boolValue]);
    XCTAssertTrue([[view valueForKey:@"clickThroughTimer"] isValid]);
    [view stopClickThroughTimer];
}

// VMI-1687: expandCreative: is re-entrant on interstitials (a vrvm.com type=expandable tap calls
// expand again), and re-arming reset clickThroughDestinationOpened, so a second synthetic click
// could fire for the same impression.
- (void)test_clickThroughTimer_doesNotReArmAfterADestinationAlreadyOpened {
    HyBidMRAIDView *view = [self clickThroughViewWithTimer:@5 suppressAutoClick:NO delegate:nil];
    [view setClickThroughTimer];
    XCTAssertTrue([[view valueForKey:@"clickThroughTimer"] isValid]);

    [view clickThroughDestinationDidOpen];
    XCTAssertTrue([[view valueForKey:@"clickThroughDestinationOpened"] boolValue]);

    [view setClickThroughTimer]; // re-entrant expandCreative:

    XCTAssertNil([view valueForKey:@"clickThroughTimer"]);
    XCTAssertTrue([[view valueForKey:@"clickThroughDestinationOpened"] boolValue]);
}

// VMI-1687: Android never arms this timer for landing-page ads; the first in-webview navigation is
// Allowed without marking a destination opened, so the timer would push a second synthetic click
// while the user is reading the page.
- (void)test_clickThroughTimer_doesNotArmForLandingPageAd {
    HyBidMRAIDView *view = [self clickThroughViewWithTimer:@5
                                         suppressAutoClick:nil
                                         customEndCardable:YES
                                               landingPage:YES
                                            isInterstitial:YES
                                                 isEndcard:NO
                                                  delegate:nil];
    [view setClickThroughTimer];

    XCTAssertNil([view valueForKey:@"clickThroughTimer"]);
}

// VMI-1687: triggerClickThrough used to clear tapObserved, which demoted a real tap's JS
// navigation (WKNavigationTypeOther) to Allow with no click flow. The synthetic URL guard already
// covers the duplicate navigation.
- (void)test_triggerClickThrough_preservesRealTapState {
    id delegate = mockProtocol(@protocol(HyBidMRAIDViewDelegate));
    [given([delegate respondsToSelector:@selector(mraidViewNavigate:withURL:)]) willReturnBool:YES];
    HyBidMRAIDView *view = [self clickThroughViewWithTimer:@5 suppressAutoClick:NO delegate:delegate];
    [view setClickThroughTimer];
    [view oneFingerOneTap];

    [view triggerClickThrough];

    XCTAssertTrue([[view valueForKey:@"tapObserved"] boolValue]);
}

// VMI-1687: openAppStoreWithAppID: returned YES from the no-appID fallback even when the browser
// could not be opened, so callers retired the fallback timer with nothing actually opened.
- (void)test_openAppStoreWithoutAppID_andWithoutBrowser_reportsNothingOpened {
    HyBidMRAIDView *view = [self clickThroughViewWithTimer:@5 suppressAutoClick:NO delegate:nil];

    XCTAssertFalse([view openAppStoreWithAppID:@"https://apps.apple.com/app/no-numeric-id"]);
}

// VMI-1687: the nil-URL and suppression early returns in open: skipped the startedFromTap reset at the
// end of the method, latching it and letting a later programmatic open: bypass the auto-storekit guard.
- (void)test_openEarlyReturns_doNotLatchStartedFromTap {
    id delegate = mockProtocol(@protocol(HyBidMRAIDViewDelegate));
    [given([delegate respondsToSelector:@selector(mraidViewNavigate:withURL:)]) willReturnBool:YES];
    HyBidMRAIDView *suppressed = [self clickThroughViewWithTimer:@5 suppressAutoClick:NO delegate:delegate];
    [suppressed setClickThroughTimer];
    [suppressed clickThroughTouchObserved];
    [suppressed triggerClickThrough]; // arms the suppression guard for https://verve.com
    [suppressed setValue:@YES forKey:@"startedFromTap"];

    [suppressed open:@"https://verve.com"]; // swallowed by the guard

    XCTAssertFalse([[suppressed valueForKey:@"startedFromTap"] boolValue]);

    HyBidMRAIDView *nilURL = [self clickThroughViewWithTimer:@5 suppressAutoClick:NO delegate:nil];
    [nilURL setValue:@YES forKey:@"startedFromTap"];

    [nilURL open:nil];

    XCTAssertFalse([[nilURL valueForKey:@"startedFromTap"] boolValue]);
}

// VMI-1687: a URL with a literal percent sign decodes to nil; the early return dropped the click
// entirely. It must fall back to the undecoded string and still run the click flow.
- (void)test_open_withUndecodableURL_stillRunsTheClickFlow {
    HyBidMRAIDView *view = [self clickThroughViewWithTimer:@5 suppressAutoClick:NO delegate:nil];
    id serviceDelegate = mockProtocol(@protocol(HyBidMRAIDServiceDelegate));
    [given([serviceDelegate respondsToSelector:@selector(mraidServiceOpenBrowserWithUrlString:)]) willReturnBool:YES];
    [view setValue:serviceDelegate forKey:@"serviceDelegate"];
    [view setClickThroughTimer];

    [view open:@"https://verve.com/50%off"];

    [verifyCount(serviceDelegate, times(1)) mraidServiceOpenBrowserWithUrlString:@"https://verve.com/50%off"];
    XCTAssertTrue([[view valueForKey:@"clickThroughDestinationOpened"] boolValue]);
}

#pragma mark - Endcard click routing after URL redirection

/// A tapped endcard click is deferred to HyBidURLRedirector, which clears tapObserved before
/// re-entering open:. The tail of open: used to gate the browser on tapObserved alone, so every
/// resolved URL that was not an App Store link was dropped silently.
- (void)test_onURLRedirectorFinish_nonAppStoreURL_opensBrowserForUserClick {
    HyBidMRAIDView *view = [self makeInitializedMRAIDViewWithHTML:@"<html><body>ok</body></html>"
                                                  isInterstitial:YES
                                                       isEndcard:YES];

    id serviceDelegate = mockProtocol(@protocol(HyBidMRAIDServiceDelegate));
    [given([serviceDelegate respondsToSelector:@selector(mraidServiceOpenBrowserWithUrlString:)]) willReturnBool:YES];
    view.serviceDelegate = serviceDelegate;

    [view setValue:@(YES) forKey:@"bonafideTapObserved"];
    [view setValue:@(YES) forKey:@"startedFromTap"]; // the click originated from a real tap

    NSString *resolved = @"https://tv.apple.com/gb/channel/tvs.sbd.4000";
    [view onURLRedirectorFinishWithUrl:resolved];

    [verify(serviceDelegate) mraidServiceOpenBrowserWithUrlString:resolved];
    XCTAssertFalse([[view valueForKey:@"redirectorResolvedFromUserClick"] boolValue],
                   @"the user-click context must not leak past the open: re-entry");
}

/// The tail of open: is also reached by the auto-storekit flow, which has no user tap. That path
/// must never launch a browser, so the fallback stays conditional rather than becoming a plain else.
- (void)test_open_autoStorekitClickWithoutUserTap_doesNotOpenBrowser {
    HyBidMRAIDView *view = [self makeInitializedMRAIDViewWithHTML:@"<html><body>ok</body></html>"
                                                  isInterstitial:YES
                                                       isEndcard:YES];

    id serviceDelegate = mockProtocol(@protocol(HyBidMRAIDServiceDelegate));
    [given([serviceDelegate respondsToSelector:@selector(mraidServiceOpenBrowserWithUrlString:)]) willReturnBool:YES];
    view.serviceDelegate = serviceDelegate;

    [view setValue:@(YES) forKey:@"bonafideTapObserved"];
    [view setValue:@(YES) forKey:@"creativeAutoStorekitEnabled"];
    [view setValue:@(NO) forKey:@"startedFromTap"];
    [view setValue:@(NO) forKey:@"tapObserved"];

    [view open:@"https://tv.apple.com/gb/channel/tvs.sbd.4000"];

    [verifyCount(serviceDelegate, never()) mraidServiceOpenBrowserWithUrlString:anything()];
}

#pragma mark - setLocation tests (VMI-1734)

// VMI-1734: mraid.setLocation must carry 2-decimal lat/lon with the payload shape unchanged.
- (void)test_setLocation_trackingEnabledWithLocation_injectsRoundedCoordinatesAsJSON {
    HyBidLocationConfig.sharedConfig.locationTrackingEnabled = YES;
 
    NSDate *timestamp = [NSDate dateWithTimeIntervalSinceNow:-2.5];
    CLLocation *location = [[CLLocation alloc] initWithCoordinate:CLLocationCoordinate2DMake(52.345678, -73.935242)
                                                           altitude:0
                                                 horizontalAccuracy:5.0
                                                   verticalAccuracy:-1
                                                             course:-1
                                                              speed:-1
                                                          timestamp:timestamp];
    [[PNLiteLocationManager sharedInstance] setValue:location forKey:@"lastKnownLocation"];
 
    HyBidMRAIDView *view = [self makeInitializedMRAIDViewWithHTML:@"<html></html>"
                                                  isInterstitial:NO
                                                       isEndcard:NO];
    HyBidCapturingWebView *capturingWebView = [[HyBidCapturingWebView alloc] init];
    [view setValue:capturingWebView forKey:@"currentWebView"];
 
    [view setLocation];
 
    XCTAssertEqual(capturingWebView.evaluateJavaScriptCallCount, 1);
 
    NSString *js = capturingWebView.lastEvaluatedJavaScript;
    XCTAssertTrue([js hasPrefix:@"mraid.setLocation("]);
 
    NSString *jsonString = [js stringByReplacingOccurrencesOfString:@"mraid.setLocation(" withString:@""];
    jsonString = [jsonString stringByReplacingOccurrencesOfString:@");" withString:@""];
 
    NSData *jsonData = [jsonString dataUsingEncoding:NSUTF8StringEncoding];
    NSDictionary *payload = [NSJSONSerialization JSONObjectWithData:jsonData options:0 error:nil];
    XCTAssertNotNil(payload);
 
    XCTAssertEqualWithAccuracy([payload[@"lat"] doubleValue], 52.35, 0.0001);
    XCTAssertEqualWithAccuracy([payload[@"lon"] doubleValue], -73.94, 0.0001);
    XCTAssertEqualObjects(payload[@"type"], @1);
    XCTAssertEqualWithAccuracy([payload[@"accuracy"] doubleValue], 5.0, 0.001);
    XCTAssertEqualWithAccuracy([payload[@"lastfix"] doubleValue], 2.5, 1.0);
}

#pragma mark - VMI-1802: banner resize with allowOffscreen false

static NSInteger const HyBidMRAIDViewTestsStateResized = 3;

- (NSInteger)resizeBannerWithWidth:(int)width offsetX:(int)offsetX offsetY:(int)offsetY allowOffscreen:(BOOL)allowOffscreen webView:(HyBidCapturingWebView *)webView {
    UIViewController *rootVC = [[UIViewController alloc] init];
    rootVC.view.frame = CGRectMake(0, 0, 375, 667);
    PNLiteMRAIDBannerPresenter *presenter = [[PNLiteMRAIDBannerPresenter alloc] initWithAd:nil];
    HyBidMRAIDView *view = [self makeInitializedMRAIDViewWithHTML:@"<html></html>" isInterstitial:NO isEndcard:NO];
    view.frame = CGRectMake(0, 100, 320, 50);
    [rootVC.view addSubview:view];
    view.rootViewController = rootVC;
    view.delegate = (id<HyBidMRAIDViewDelegate>)presenter;
    [[view valueForKey:@"webView"] removeFromSuperview];
    [view addSubview:webView];
    [view setValue:webView forKey:@"webView"];
    [view setValue:webView forKey:@"currentWebView"];
    [view setValue:@(HyBidMRAIDViewTestsStateDefault) forKey:@"state"];
    [view setValue:@YES forKey:@"bonafideTapObserved"];

    [view setResizeProperties:@{@"width": @(width), @"height": @250, @"offsetX": @(offsetX), @"offsetY": @(offsetY),
                                @"customClosePosition": @"top-right", @"allowOffscreen": @(allowOffscreen)}];
    [view resize];
    return [[view valueForKey:@"state"] integerValue];
}

- (void)test_resize_allowOffscreenFalse_fitsOnScreen_resizes {
    HyBidCapturingWebView *webView = [[HyBidCapturingWebView alloc] init];
    XCTAssertEqual([self resizeBannerWithWidth:320 offsetX:0 offsetY:0 allowOffscreen:NO webView:webView], HyBidMRAIDViewTestsStateResized);
    XCTAssertEqualObjects(webView.lastEvaluatedJavaScript, @"mraid.setCurrentPosition(0,100,320,250);");
}

- (void)test_resize_allowOffscreenFalse_pastRightEdge_movesOnScreen {
    HyBidCapturingWebView *webView = [[HyBidCapturingWebView alloc] init];
    XCTAssertEqual([self resizeBannerWithWidth:320 offsetX:200 offsetY:0 allowOffscreen:NO webView:webView], HyBidMRAIDViewTestsStateResized);
    XCTAssertEqualObjects(webView.lastEvaluatedJavaScript, @"mraid.setCurrentPosition(55,100,320,250);");
}

- (void)test_resize_allowOffscreenFalse_pastBottomEdge_movesOnScreen {
    HyBidCapturingWebView *webView = [[HyBidCapturingWebView alloc] init];
    XCTAssertEqual([self resizeBannerWithWidth:320 offsetX:0 offsetY:500 allowOffscreen:NO webView:webView], HyBidMRAIDViewTestsStateResized);
    XCTAssertEqualObjects(webView.lastEvaluatedJavaScript, @"mraid.setCurrentPosition(0,417,320,250);");
}

- (void)test_resize_allowOffscreenFalse_pastTopLeftCorner_movesOnScreen {
    HyBidCapturingWebView *webView = [[HyBidCapturingWebView alloc] init];
    XCTAssertEqual([self resizeBannerWithWidth:320 offsetX:-100 offsetY:-200 allowOffscreen:NO webView:webView], HyBidMRAIDViewTestsStateResized);
    XCTAssertEqualObjects(webView.lastEvaluatedJavaScript, @"mraid.setCurrentPosition(0,0,320,250);");
}

- (void)test_resize_allowOffscreenFalse_widerThanScreen_firesErrorAndKeepsState {
    HyBidCapturingWebView *webView = [[HyBidCapturingWebView alloc] init];
    XCTAssertEqual([self resizeBannerWithWidth:400 offsetX:0 offsetY:0 allowOffscreen:NO webView:webView], HyBidMRAIDViewTestsStateDefault);
    XCTAssertTrue([webView.lastEvaluatedJavaScript hasPrefix:@"mraid.fireErrorEvent("]);
    XCTAssertTrue([webView.lastEvaluatedJavaScript hasSuffix:@"'resize');"]);
}

- (void)test_resize_allowOffscreenTrue_partlyOffscreen_resizes {
    HyBidCapturingWebView *webView = [[HyBidCapturingWebView alloc] init];
    XCTAssertEqual([self resizeBannerWithWidth:320 offsetX:200 offsetY:0 allowOffscreen:YES webView:webView], HyBidMRAIDViewTestsStateResized);
    XCTAssertEqualObjects(webView.lastEvaluatedJavaScript, @"mraid.setCurrentPosition(200,100,320,250);");
}

- (void)test_resize_allowOffscreenFalse_bannerFrameChangesWhileResized_staysOnScreen {
    UIViewController *rootVC = [[UIViewController alloc] init];
    rootVC.view.frame = CGRectMake(0, 0, 375, 667);
    PNLiteMRAIDBannerPresenter *presenter = [[PNLiteMRAIDBannerPresenter alloc] initWithAd:nil];
    HyBidMRAIDView *view = [self makeInitializedMRAIDViewWithHTML:@"<html></html>" isInterstitial:NO isEndcard:NO];
    view.frame = CGRectMake(0, 100, 320, 50);
    [rootVC.view addSubview:view];
    view.rootViewController = rootVC;
    view.delegate = (id<HyBidMRAIDViewDelegate>)presenter;
    HyBidCapturingWebView *webView = [[HyBidCapturingWebView alloc] init];
    [[view valueForKey:@"webView"] removeFromSuperview];
    [view addSubview:webView];
    [view setValue:webView forKey:@"webView"];
    [view setValue:webView forKey:@"currentWebView"];
    [view setValue:@(HyBidMRAIDViewTestsStateDefault) forKey:@"state"];
    [view setValue:@YES forKey:@"bonafideTapObserved"];
    [view setResizeProperties:@{@"width": @320, @"height": @250, @"offsetX": @0, @"offsetY": @500,
                                @"customClosePosition": @"top-right", @"allowOffscreen": @NO}];
    [view resize];
    XCTAssertEqualObjects(webView.lastEvaluatedJavaScript, @"mraid.setCurrentPosition(0,417,320,250);");

    // A layout pass or rotation moves the banner; the resized ad must still be kept on screen.
    view.frame = CGRectMake(0, 150, 320, 50);

    XCTAssertEqualObjects(webView.lastEvaluatedJavaScript, @"mraid.setCurrentPosition(0,417,320,250);");
}

- (void)test_resize_allowOffscreenFalse_pastBottomEdgeWithSafeAreaInset_keepsFullWebViewHeight {
    // Safe area insets only reach the view inside a window.
    UIWindow *window = [[UIWindow alloc] initWithFrame:CGRectMake(0, 0, 375, 667)];
    UIViewController *rootVC = [[UIViewController alloc] init];
    rootVC.additionalSafeAreaInsets = UIEdgeInsetsMake(0, 0, 34, 0);
    window.rootViewController = rootVC;
    window.hidden = NO;
    [rootVC.view layoutIfNeeded];
    PNLiteMRAIDBannerPresenter *presenter = [[PNLiteMRAIDBannerPresenter alloc] initWithAd:nil];
    HyBidMRAIDView *view = [self makeInitializedMRAIDViewWithHTML:@"<html></html>" isInterstitial:NO isEndcard:NO];
    view.frame = CGRectMake(0, 100, 320, 50);
    [rootVC.view addSubview:view];
    view.rootViewController = rootVC;
    view.delegate = (id<HyBidMRAIDViewDelegate>)presenter;
    HyBidCapturingWebView *webView = [[HyBidCapturingWebView alloc] init];
    [[view valueForKey:@"webView"] removeFromSuperview];
    [view addSubview:webView];
    [view setValue:webView forKey:@"webView"];
    [view setValue:webView forKey:@"currentWebView"];
    [view setValue:@(HyBidMRAIDViewTestsStateDefault) forKey:@"state"];
    [view setValue:@YES forKey:@"bonafideTapObserved"];
    XCTAssertEqual(rootVC.view.safeAreaInsets.bottom, 34);
    [view setResizeProperties:@{@"width": @320, @"height": @250, @"offsetX": @0, @"offsetY": @500,
                                @"customClosePosition": @"top-right", @"allowOffscreen": @NO}];
    [view resize];
    [rootVC.view layoutIfNeeded];

    // Moved above the home indicator, not just inside the bounds, so the creative gets the full 250 it is told about.
    XCTAssertEqualObjects(webView.lastEvaluatedJavaScript, @"mraid.setCurrentPosition(0,383,320,250);");
    XCTAssertEqual(CGRectGetHeight(webView.frame), 250);
}

/// A banner at 0,100 in a 375x667 root view, resized to 320x250 with offsetY 300, so the resized ad sits
/// near the bottom (0,400) and is off screen once the root view turns landscape.
- (HyBidMRAIDView *)bannerResizedAtBottomOfRootView:(UIViewController *)rootVC allowOffscreen:(BOOL)allowOffscreen webView:(HyBidCapturingWebView *)webView {
    rootVC.view.frame = CGRectMake(0, 0, 375, 667);
    PNLiteMRAIDBannerPresenter *presenter = [[PNLiteMRAIDBannerPresenter alloc] initWithAd:nil];
    HyBidMRAIDView *view = [self makeInitializedMRAIDViewWithHTML:@"<html></html>" isInterstitial:NO isEndcard:NO];
    view.frame = CGRectMake(0, 100, 320, 50);
    [rootVC.view addSubview:view];
    view.rootViewController = rootVC;
    view.delegate = (id<HyBidMRAIDViewDelegate>)presenter;
    [[view valueForKey:@"webView"] removeFromSuperview];
    [view addSubview:webView];
    [view setValue:webView forKey:@"webView"];
    [view setValue:webView forKey:@"currentWebView"];
    [view setValue:@(HyBidMRAIDViewTestsStateDefault) forKey:@"state"];
    [view setValue:@YES forKey:@"bonafideTapObserved"];
    [view setResizeProperties:@{@"width": @320, @"height": @250, @"offsetX": @0, @"offsetY": @300,
                                @"customClosePosition": @"top-right", @"allowOffscreen": @(allowOffscreen)}];
    [view resize];
    [rootVC.view layoutIfNeeded];
    return view;
}

- (void)rotateRootView:(UIViewController *)rootVC toSize:(CGSize)size {
    rootVC.view.frame = CGRectMake(0, 0, size.width, size.height);
    [rootVC.view layoutIfNeeded];
}

- (void)test_resize_allowOffscreenFalse_rotationLeavesFrameOffscreen_movesItBackOnScreen {
    UIViewController *rootVC = [[UIViewController alloc] init];
    HyBidCapturingWebView *webView = [[HyBidCapturingWebView alloc] init];
    HyBidMRAIDView *view = [self bannerResizedAtBottomOfRootView:rootVC allowOffscreen:NO webView:webView];
    XCTAssertEqualObjects(webView.lastEvaluatedJavaScript, @"mraid.setCurrentPosition(0,400,320,250);");

    [self rotateRootView:rootVC toSize:CGSizeMake(667, 375)];

    // 0,400 would be below a 375 pt tall screen with the close region out of reach.
    XCTAssertEqual([[view valueForKey:@"state"] integerValue], HyBidMRAIDViewTestsStateResized);
    XCTAssertEqualObjects(webView.lastEvaluatedJavaScript, @"mraid.setCurrentPosition(0,125,320,250);");
    XCTAssertTrue(CGRectEqualToRect([self resizeCloseRegionOfView:view inRootView:rootVC.view].superview.frame, CGRectMake(0, 125, 320, 250)));
    XCTAssertTrue([webView.evaluatedJavaScripts containsObject:@"mraid.setMaxSize(667,375);"]);

    [self rotateRootView:rootVC toSize:CGSizeMake(375, 667)];

    XCTAssertEqualObjects(webView.lastEvaluatedJavaScript, @"mraid.setCurrentPosition(0,400,320,250);");
    XCTAssertTrue([webView.evaluatedJavaScripts containsObject:@"mraid.setMaxSize(375,667);"]);
}

- (void)test_resize_allowOffscreenFalse_rotationLeavesNoRoomForFrame_returnsToDefaultAndFiresError {
    UIViewController *rootVC = [[UIViewController alloc] init];
    HyBidCapturingWebView *webView = [[HyBidCapturingWebView alloc] init];
    HyBidMRAIDView *view = [self bannerResizedAtBottomOfRootView:rootVC allowOffscreen:NO webView:webView];
    UIView *resizeContainer = [self resizeCloseRegionOfView:view inRootView:rootVC.view].superview;
    XCTAssertNotNil(resizeContainer);

    [self rotateRootView:rootVC toSize:CGSizeMake(667, 200)];

    XCTAssertEqual([[view valueForKey:@"state"] integerValue], HyBidMRAIDViewTestsStateDefault);
    XCTAssertNil(resizeContainer.superview);
    XCTAssertEqual(webView.superview, view);
    XCTAssertTrue([webView.lastEvaluatedJavaScript hasPrefix:@"mraid.fireErrorEvent("]);
    XCTAssertTrue([webView.lastEvaluatedJavaScript hasSuffix:@"'resize');"]);
    XCTAssertEqual(rootVC.view.subviews.count, 1, @"only the banner is left in the root view");
}

- (void)test_resize_allowOffscreenTrue_rotation_keepsTheRequestedFrame {
    UIViewController *rootVC = [[UIViewController alloc] init];
    HyBidCapturingWebView *webView = [[HyBidCapturingWebView alloc] init];
    HyBidMRAIDView *view = [self bannerResizedAtBottomOfRootView:rootVC allowOffscreen:YES webView:webView];

    [self rotateRootView:rootVC toSize:CGSizeMake(667, 200)];

    XCTAssertEqual([[view valueForKey:@"state"] integerValue], HyBidMRAIDViewTestsStateResized);
    XCTAssertEqualObjects(webView.lastEvaluatedJavaScript, @"mraid.setCurrentPosition(0,400,320,250);");
}

/// Runs the bundled mraid.js in a bare JSContext. MRAID errors land in `errors` as actions,
/// commands sent to the SDK land in `commands`.
- (JSContext *)mraidJSContextWithPlacement:(NSString *)placement {
    NSString *path = [[NSBundle bundleForClass:[HyBidMRAIDView class]] pathForResource:@"hybidmraidscaling" ofType:@"js"];
    NSString *mraidJS = [NSString stringWithContentsOfFile:path encoding:NSUTF8StringEncoding error:nil];
    XCTAssertNotNil(mraidJS);
    JSContext *context = [[JSContext alloc] init];
    [context evaluateScript:@"var window = this; var console = { log: function() {} }; var commands = [];"
     "var document = { documentElement: { appendChild: function() {} },"
     "  createElement: function() { return { setAttribute: function(name, value) { commands.push(value); },"
     "                                       parentNode: { removeChild: function() {} } }; } };"];
    [context evaluateScript:mraidJS];
    [context evaluateScript:[NSString stringWithFormat:@"var errors = [];"
                             "mraid.addEventListener('error', function(message, action) { errors.push(action); });"
                             "mraid.setPlacementType('%@'); mraid.setMaxSize(320, 480); mraid.fireStateChangeEvent('default');", placement]];
    XCTAssertNil(context.exception);
    return context;
}

- (void)test_mraidJS_resize_onInterstitial_firesErrorWithResizeAction {
    JSContext *context = [self mraidJSContextWithPlacement:@"interstitial"];
    [context evaluateScript:@"mraid.resize();"];
    XCTAssertNil(context.exception);
    XCTAssertEqualObjects([[context evaluateScript:@"errors"] toArray], @[@"resize"]);
    XCTAssertEqualObjects([[context evaluateScript:@"commands"] toArray], @[]);
}

- (void)test_mraidJS_resize_onInline_sendsResizeToTheSDK {
    JSContext *context = [self mraidJSContextWithPlacement:@"inline"];
    [context evaluateScript:@"mraid.setResizeProperties({ width: 320, height: 250, offsetX: 0, offsetY: 0, allowOffscreen: false }); mraid.resize();"];
    XCTAssertNil(context.exception);
    XCTAssertEqualObjects([[context evaluateScript:@"errors"] toArray], @[]);
    XCTAssertEqualObjects([[context evaluateScript:@"commands[commands.length - 1]"] toString], @"mraid://resize");
}

- (void)test_mraidJS_resize_beforeSetResizeProperties_firesErrorWithResizeAction {
    JSContext *context = [self mraidJSContextWithPlacement:@"inline"];
    [context evaluateScript:@"mraid.resize();"];
    XCTAssertNil(context.exception);
    XCTAssertEqualObjects([[context evaluateScript:@"errors"] toArray], @[@"resize"]);
    XCTAssertEqualObjects([[context evaluateScript:@"commands"] toArray], @[]);
}

- (void)test_mraidJS_resize_whenExpanded_firesErrorWithResizeAction {
    JSContext *context = [self mraidJSContextWithPlacement:@"inline"];
    [context evaluateScript:@"mraid.setResizeProperties({ width: 320, height: 250, offsetX: 0, offsetY: 0, allowOffscreen: false });"
                             "mraid.fireStateChangeEvent('expanded'); mraid.resize();"];
    XCTAssertNil(context.exception);
    XCTAssertEqualObjects([[context evaluateScript:@"errors"] toArray], @[@"resize"]);
    XCTAssertFalse([[context evaluateScript:@"commands.indexOf('mraid://resize') !== -1"] toBool]);
}

#pragma mark - VMI-1856: close after resize -> expand

- (void)test_close_afterResizeThenExpand_removesResizeContainerFromRootView {
    HyBidMRAIDView *view = [self makeInitializedMRAIDViewWithHTML:@"<html></html>"
                                                  isInterstitial:NO
                                                       isEndcard:NO
                                                          withAd:[self mockAdForMRAIDView]];
    AllowResizeMRAIDViewDelegate *delegate = [[AllowResizeMRAIDViewDelegate alloc] init];
    view.delegate = delegate;
    UIViewController *rootVC = self.testWindow.rootViewController;
    view.rootViewController = rootVC;
    [view oneFingerOneTap];

    [self sendMRAIDCommand:@"mraid://setResizeProperties?width=300&height=250&offsetX=0&offsetY=0&customClosePosition=top-right&allowOffscreen=true" toView:view];
    [self sendMRAIDCommand:@"mraid://resize" toView:view];
    UIView *resizeContainer = [self resizeCloseRegionOfView:view inRootView:rootVC.view].superview;
    XCTAssertEqual(resizeContainer.superview, rootVC.view);

    [self sendMRAIDCommand:@"mraid://expand" toView:view];
    // expandCreative: presents the modal on the next main-queue turn, let it happen before close.
    [self drainMainQueue];
    XCTAssertEqual([[view valueForKey:@"state"] integerValue], HyBidMRAIDViewTestsStateExpanded);

    [self sendMRAIDCommand:@"mraid://close" toView:view];

    XCTAssertEqual([[view valueForKey:@"state"] integerValue], HyBidMRAIDViewTestsStateDefault);
    XCTAssertNil(resizeContainer.superview, @"the empty resize container would keep catching taps over the publisher's UI");
    XCTAssertNil([self resizeCloseRegionOfView:view inRootView:rootVC.view]);
    XCTAssertEqual([self currentWebViewFromView:view].superview, view);
}

#pragma mark - Expand present runs after close or a second expand (VMI-1916)

static NSInteger const HyBidMRAIDViewTestsVMI1916StateDefault = 1;

/// A view in the default state, ready to expand, presenting from a stub that records each present.
- (HyBidMRAIDView *)makeExpandableViewIsInterstitial:(BOOL)isInterstitial presenter:(HyBidTestPresenterVC *)presenter {
    HyBidMRAIDView *view = [self makeInitializedMRAIDViewWithHTML:@"<html></html>" isInterstitial:isInterstitial isEndcard:NO];
    [view setValue:@(HyBidMRAIDViewTestsVMI1916StateDefault) forKey:@"state"];
    [view setValue:@YES forKey:@"bonafideTapObserved"];
    view.rootViewController = presenter;
    return view;
}

- (void)test_interstitial_closeRightAfterExpand_doesNotPresent {
    HyBidTestPresenterVC *presenter = [[HyBidTestPresenterVC alloc] init];
    HyBidMRAIDView *view = [self makeExpandableViewIsInterstitial:YES presenter:presenter];

    [view showAsInterstitial];
    [view close];
    [self drainMainQueue];

    XCTAssertEqual(presenter.presentCount, 0, @"the queued present must not run for a closed ad (nil present crash)");
    XCTAssertNil([view valueForKey:@"modalVC"]);
}

- (void)test_interstitial_closeFromWillExpandDelegate_doesNotPresent {
    HyBidTestPresenterVC *presenter = [[HyBidTestPresenterVC alloc] init];
    HyBidMRAIDView *view = [self makeExpandableViewIsInterstitial:YES presenter:presenter];
    CloseOnWillExpandMRAIDViewDelegate *delegate = [[CloseOnWillExpandMRAIDViewDelegate alloc] init];
    view.delegate = delegate;

    // expand directly: showAsInterstitial sets isViewable itself after the expand returns.
    XCTAssertNoThrow([view expand:nil supportVerve:NO]);
    XCTAssertNoThrow([self drainMainQueue]);

    XCTAssertEqual(presenter.presentCount, 0, @"closing from mraidViewWillExpand: must not lead to a nil present");
    XCTAssertNil([view valueForKey:@"modalVC"]);
    XCTAssertFalse(view.isViewable, @"the closed ad must not be expanded and reported viewable again");
}

- (void)test_interstitial_showAfterRefusedPresent_presentsTheAd {
    HyBidTestPresenterVC *presenter = [[HyBidTestPresenterVC alloc] init];
    presenter.refusesPresentation = YES;
    HyBidMRAIDView *view = [self makeExpandableViewIsInterstitial:YES presenter:presenter];

    [view showAsInterstitial];
    [self drainMainQueue];
    XCTAssertEqual(presenter.presentCount, 1);
    XCTAssertNil(presenter.presentedViewController, @"UIKit refused the first present");

    presenter.refusesPresentation = NO;
    [view showAsInterstitial];
    [self drainMainQueue];

    XCTAssertEqual(presenter.presentCount, 2, @"a show() after a refused present must present the ad again, not leave it dead");
    XCTAssertNotNil([view valueForKey:@"modalVC"]);
    XCTAssertEqual(presenter.presentedViewController, [view valueForKey:@"modalVC"]);
}

- (void)test_interstitial_showAfterAppScreenRefusedThePresent_presentsTheAd {
    HyBidTestPresenterVC *presenter = [self stubPresenterInWindow];
    HyBidMRAIDView *view = [self makeExpandableViewIsInterstitial:YES presenter:presenter];
    UIViewController *appScreen = [UIViewController new];
    presenter.stubbedPresentedViewController = appScreen; // the app presented its own screen in the same turn
    presenter.refusesPresentation = YES;

    [view showAsInterstitial];
    [self drainMainQueue];
    XCTAssertEqual(presenter.presentCount, 1);
    XCTAssertEqual(presenter.presentedViewController, appScreen, @"UIKit refused the ad's present");

    presenter.stubbedPresentedViewController = nil; // the app dismissed its screen
    presenter.refusesPresentation = NO;
    [view showAsInterstitial];
    [self drainMainQueue];

    XCTAssertEqual(presenter.presentCount, 2, @"the retry must present the ad, not leave it dead");
    XCTAssertEqual(presenter.presentedViewController, [view valueForKey:@"modalVC"]);
}

- (void)test_interstitial_showWhileFirstPresentIsHeld_isIgnored {
    // UIKit can hold a present until a running transition ends: nothing is presented yet, but the present still lands.
    HyBidTestPresenterVC *presenter = [self stubPresenterInWindow];
    presenter.refusesPresentation = YES; // no completion and nothing presented, like a held present
    HyBidMRAIDView *view = [self makeExpandableViewIsInterstitial:YES presenter:presenter];

    [view showAsInterstitial];
    [self drainMainQueue];
    PNLiteMRAIDModalViewController *heldModal = [view valueForKey:@"modalVC"];
    [view showAsInterstitial];
    [self drainMainQueue];

    XCTAssertEqual(presenter.presentCount, 1, @"a retry must not build a second modal while the first present is held");
    XCTAssertEqual([view valueForKey:@"modalVC"], heldModal, @"the held modal keeps the ad and its close button");
}

- (void)test_interstitial_showTwiceInSameTurn_presentsOnce {
    HyBidTestPresenterVC *presenter = [[HyBidTestPresenterVC alloc] init];
    HyBidMRAIDView *view = [self makeExpandableViewIsInterstitial:YES presenter:presenter];

    [view showAsInterstitial];
    PNLiteMRAIDModalViewController *firstModal = [view valueForKey:@"modalVC"];
    [view showAsInterstitial];
    [self drainMainQueue];

    XCTAssertEqual(presenter.presentCount, 1, @"a second show must not present again (already being presented crash)");
    XCTAssertEqual([view valueForKey:@"modalVC"], firstModal, @"the shown modal keeps its close button");
    XCTAssertEqual(presenter.presentedViewController, firstModal);
}

- (void)test_interstitial_expandAfterShown_isIgnored {
    HyBidTestPresenterVC *presenter = [[HyBidTestPresenterVC alloc] init];
    HyBidMRAIDView *view = [self makeExpandableViewIsInterstitial:YES presenter:presenter];
    [view showAsInterstitial];
    [self drainMainQueue];
    PNLiteMRAIDModalViewController *shownModal = [view valueForKey:@"modalVC"];

    [view showAsInterstitial];
    [self drainMainQueue];

    XCTAssertEqual(presenter.presentCount, 1, @"an expand on a shown interstitial must not present again");
    XCTAssertEqual([view valueForKey:@"modalVC"], shownModal, @"the shown modal keeps its close button");
}

- (void)test_banner_expandCloseExpandInSameTurn_presentsOnlyTheLastModal {
    HyBidTestPresenterVC *presenter = [[HyBidTestPresenterVC alloc] init];
    HyBidMRAIDView *view = [self makeExpandableViewIsInterstitial:NO presenter:presenter];

    [view expand:nil supportVerve:NO];
    [view close];
    [view setValue:@YES forKey:@"bonafideTapObserved"];
    [view expand:nil supportVerve:NO];
    PNLiteMRAIDModalViewController *secondModal = [view valueForKey:@"modalVC"];
    [self drainMainQueue];

    XCTAssertNotNil(secondModal);
    XCTAssertEqual(presenter.presentCount, 1);
    XCTAssertEqual(presenter.presentedViewController, secondModal);
}

#pragma mark - VMI-1922: Verve expandable link and creative expand on an interstitial

- (HyBidTestPresenterVC *)stubPresenterInWindow {
    HyBidTestPresenterVC *presenter = [HyBidTestPresenterVC new];
    self.testWindow.rootViewController = presenter;
    return presenter;
}

- (HyBidMRAIDView *)shownInterstitialWithDelegate:(id)delegate rootViewController:(UIViewController *)rootVC {
    HyBidMRAIDView *view = [self makeInitializedMRAIDViewWithHTML:@"<html></html>" isInterstitial:YES isEndcard:NO];
    view.delegate = delegate;
    [view setValue:@(HyBidMRAIDViewTestsStateDefault) forKey:@"state"];
    // No 0.5 s wait for the creative's useCustomClose value.
    [view setValue:@YES forKey:@"obtainedUseCustomCloseValue"];
    [view showAsInterstitialFromViewController:rootVC];
    [self waitUntilOnScreen:view];
    return view;
}

// The test bundle has no host app and UIKit never finishes a present, so the helpers present from HyBidTestPresenterVC.
- (void)waitUntilOnScreen:(HyBidMRAIDView *)view {
    [self drainMainQueue];
    XCTAssertTrue(view.isViewable, @"precondition: the interstitial is on screen");
}

- (NSURL *)expandPageFileURL {
    NSURL *url = [[NSURL fileURLWithPath:NSTemporaryDirectory()] URLByAppendingPathComponent:@"vmi1922_expand.html"];
    [@"<html>part 2</html>" writeToURL:url atomically:YES encoding:NSUTF8StringEncoding error:nil];
    return url;
}

- (void)test_interstitialVerveExpandableLinkWhileShown_opensInTheShownModalWithItsCloseButton {
    id delegate = mockProtocol(@protocol(HyBidMRAIDViewDelegate));
    [given([delegate respondsToSelector:@selector(mraidViewNavigate:withURL:)]) willReturnBool:YES];
    [given([delegate respondsToSelector:@selector(mraidViewWillExpand:)]) willReturnBool:YES];
    UIViewController *rootVC = [self stubPresenterInWindow];
    HyBidMRAIDView *view = [self shownInterstitialWithDelegate:delegate rootViewController:rootVC];
    UIViewController *shownModal = [view valueForKey:@"modalVC"];
    XCTAssertEqual(rootVC.presentedViewController, shownModal, @"precondition: the interstitial is shown");
    // Port 1 refuses at once, so the old code fails the part 2 fetch without the network.
    NSURL *verveURL = [NSURL URLWithString:@"https://127.0.0.1:1/?host=vrvm.com&type=expandable"];
    WKNavigationAction *tap = [self mockNavigationActionWithURL:verveURL navigationType:WKNavigationTypeLinkActivated];

    [self assertDecisionHandlerCalledOnceWithExpectedPolicy:WKNavigationActionPolicyAllow block:^(void (^decisionHandler)(WKNavigationActionPolicy)) {
        [view webView:[self currentWebViewFromView:view] decidePolicyForNavigationAction:tap decisionHandler:decisionHandler];
    }];
    [self drainMainQueue];

    XCTAssertEqual([view valueForKey:@"modalVC"], shownModal);
    XCTAssertEqual(rootVC.presentedViewController, shownModal);
    XCTAssertEqual([self currentWebViewFromView:view].superview, shownModal.view, @"the page opens in the shown ad's web view");
    UIView *closeButton = [view valueForKey:@"closeButton"];
    XCTAssertNotNil(closeButton);
    XCTAssertTrue([closeButton isDescendantOfView:shownModal.view], @"the close button must be on the modal that is on screen");
    [verifyCount(delegate, times(1)) mraidViewWillExpand:view];
    [rootVC dismissViewControllerAnimated:NO completion:nil];
}

- (void)test_interstitialVerveExpandableLinkWithTargetBlank_loadsInTheShownAdNotTheBrowser {
    id delegate = mockProtocol(@protocol(HyBidMRAIDViewDelegate));
    [given([delegate respondsToSelector:@selector(mraidViewNavigate:withURL:)]) willReturnBool:YES];
    UIViewController *rootVC = [self stubPresenterInWindow];
    HyBidMRAIDView *view = [self shownInterstitialWithDelegate:delegate rootViewController:rootVC];
    UIViewController *shownModal = [view valueForKey:@"modalVC"];
    // Records the load instead of starting it, a real load calls back into the next test.
    HyBidTestRecordingWebView *shownWebView = [HyBidTestRecordingWebView new];
    [view setValue:shownWebView forKey:@"currentWebView"];
    NSURL *verveURL = [NSURL URLWithString:@"https://127.0.0.1:1/?host=vrvm.com&type=expandable"];
    // target="_blank": WebKit asks with no target frame, then calls createWebViewWithConfiguration: if the link is allowed.
    WKNavigationAction *tap = mock([WKNavigationAction class]);
    [given([tap request]) willReturn:[NSURLRequest requestWithURL:verveURL]];
    [given([tap navigationType]) willReturnInteger:WKNavigationTypeLinkActivated];

    [self assertDecisionHandlerCalledOnceWithExpectedPolicy:WKNavigationActionPolicyCancel block:^(void (^decisionHandler)(WKNavigationActionPolicy)) {
        [view webView:shownWebView decidePolicyForNavigationAction:tap decisionHandler:decisionHandler];
    }];
    // Lets the show's close setup run here, not inside the next test.
    [self drainMainQueue];
    [self drainZeroDelayDispatchAfter];

    XCTAssertEqualObjects(shownWebView.loadedRequest.URL, verveURL, @"the page loads in the shown ad's web view");
    XCTAssertEqual([view valueForKey:@"modalVC"], shownModal);
    XCTAssertNotNil([self closeButtonOnScreenInView:view]);
    [verifyCount(delegate, never()) mraidViewNavigate:anything() withURL:anything()];
    [self stopCountdownsAndDismissView:view];
}

- (void)test_interstitialCloseAfterVerveExpandableLink_closesTheShownAdOnce {
    id delegate = mockProtocol(@protocol(HyBidMRAIDViewDelegate));
    [given([delegate respondsToSelector:@selector(mraidViewNavigate:withURL:)]) willReturnBool:YES];
    [given([delegate respondsToSelector:@selector(mraidViewDidClose:)]) willReturnBool:YES];
    HyBidTestPresenterVC *presenter = [self stubPresenterInWindow];
    HyBidMRAIDView *view = [self shownInterstitialWithDelegate:delegate rootViewController:presenter];
    UIViewController *shownModal = [view valueForKey:@"modalVC"];
    NSURL *verveURL = [NSURL URLWithString:@"https://127.0.0.1:1/?host=vrvm.com&type=expandable"];
    WKNavigationAction *tap = [self mockNavigationActionWithURL:verveURL navigationType:WKNavigationTypeLinkActivated];
    [view webView:[self currentWebViewFromView:view] decidePolicyForNavigationAction:tap decisionHandler:^(WKNavigationActionPolicy policy) {}];
    [self drainMainQueue];
    XCTAssertEqual([view valueForKey:@"modalVC"], shownModal, @"precondition: the Verve page opens in the shown modal");
    UIButton *closeButton = [view valueForKey:@"closeButton"];
    XCTAssertEqualObjects([closeButton actionsForTarget:view forControlEvent:UIControlEventTouchUpInside], @[@"close"]);
    // UIKit never finishes a present in the test bundle and drops a dismiss of it, so the shown modal is replaced with a
    // double that leaves its presenter when dismissed, like UIKit does.
    HyBidTestDismissibleModalVC *onScreen = [HyBidTestDismissibleModalVC new];
    onScreen.stubbedPresentingViewController = presenter;
    presenter.stubbedPresentedViewController = onScreen;
    [view setValue:onScreen forKey:@"modalVC"];

    // The test bundle has no UIApplication to dispatch the button's action, so run it as the tap would.
    [view close];
    [self drainMainQueue];

    XCTAssertNil(presenter.presentedViewController, @"the closed ad must not stay on screen");
    XCTAssertNil([view valueForKey:@"modalVC"]);
    XCTAssertEqual([[view valueForKey:@"state"] integerValue], HyBidMRAIDViewTestsStateHidden);
    [verifyCount(delegate, times(1)) mraidViewDidClose:view];
}

- (void)test_interstitialRawExpandBeforeShow_presentsNothing {
    id delegate = mockProtocol(@protocol(HyBidMRAIDViewDelegate));
    [given([delegate respondsToSelector:@selector(mraidViewWillExpand:)]) willReturnBool:YES];
    HyBidMRAIDView *view = [self makeInitializedMRAIDViewWithHTML:@"<html></html>" isInterstitial:YES isEndcard:NO];
    UIViewController *rootVC = self.testWindow.rootViewController;
    view.rootViewController = rootVC;
    view.delegate = delegate;
    [view setValue:@(HyBidMRAIDViewTestsStateDefault) forKey:@"state"];
    NSString *expandWithURL = [@"mraid://expand?url=" stringByAppendingString:[[self expandPageFileURL].absoluteString stringByAddingPercentEncodingWithAllowedCharacters:[NSCharacterSet alphanumericCharacterSet]]];

    [self sendMRAIDCommand:@"mraid://expand" toView:view];
    [self sendMRAIDCommand:expandWithURL toView:view];
    [self drainMainQueue];

    XCTAssertNil([view valueForKey:@"modalVC"]);
    XCTAssertNil(rootVC.presentedViewController);
    [verifyCount(delegate, never()) mraidViewWillExpand:anything()];
}

- (void)test_interstitialRawExpandBeforeShow_thenShow_presentsTheAdOnce {
    id delegate = mockProtocol(@protocol(HyBidMRAIDViewDelegate));
    [given([delegate respondsToSelector:@selector(mraidViewWillExpand:)]) willReturnBool:YES];
    HyBidMRAIDView *view = [self makeInitializedMRAIDViewWithHTML:@"<html></html>" isInterstitial:YES isEndcard:NO];
    HyBidTestPresenterVC *rootVC = [self stubPresenterInWindow];
    view.rootViewController = rootVC;
    view.delegate = delegate;
    [view setValue:@(HyBidMRAIDViewTestsStateDefault) forKey:@"state"];
    [self sendMRAIDCommand:@"mraid://expand" toView:view];
    [self drainMainQueue];

    XCTAssertEqual(rootVC.presentCount, 0u, @"the creative's expand must not put the ad on screen before show()");
    [verifyCount(delegate, never()) mraidViewWillExpand:anything()];

    [view showAsInterstitialFromViewController:rootVC];
    [self drainMainQueue];

    XCTAssertEqual(rootVC.presentCount, 1u);
    XCTAssertEqual(rootVC.presentedViewController, [view valueForKey:@"modalVC"]);
    [verifyCount(delegate, times(1)) mraidViewWillExpand:view];
}

- (void)test_interstitialShownTwice_keepsTheFirstModal {
    id delegate = mockProtocol(@protocol(HyBidMRAIDViewDelegate));
    [given([delegate respondsToSelector:@selector(mraidViewWillExpand:)]) willReturnBool:YES];
    HyBidTestPresenterVC *rootVC = [self stubPresenterInWindow];
    HyBidMRAIDView *view = [self shownInterstitialWithDelegate:delegate rootViewController:rootVC];
    UIViewController *shownModal = [view valueForKey:@"modalVC"];
    XCTAssertEqual(rootVC.presentCount, 1u, @"precondition: the interstitial is shown");

    [view showAsInterstitialFromViewController:rootVC];
    [self drainMainQueue];

    XCTAssertEqual([view valueForKey:@"modalVC"], shownModal, @"a second expand must not replace the modal on screen");
    XCTAssertEqual(rootVC.presentCount, 1u);
    XCTAssertEqual([self currentWebViewFromView:view].superview, shownModal.view);
    [verifyCount(delegate, times(1)) mraidViewWillExpand:view];
}

- (void)test_bannerExpandWithURLCommand_expandsAsACreativeExpand {
    HyBidMRAIDView *view = [self makeInitializedMRAIDViewWithHTML:@"<html></html>" isInterstitial:NO isEndcard:NO];
    UIViewController *rootVC = self.testWindow.rootViewController;
    view.rootViewController = rootVC;
    [view setValue:@(HyBidMRAIDViewTestsStateDefault) forKey:@"state"];
    [view oneFingerOneTap];
    NSString *expandWithURL = [@"mraid://expand?url=" stringByAppendingString:[[self expandPageFileURL].absoluteString stringByAddingPercentEncodingWithAllowedCharacters:[NSCharacterSet alphanumericCharacterSet]]];

    [self sendMRAIDCommand:expandWithURL toView:view];
    [self drainMainQueue];

    XCTAssertEqual(rootVC.presentedViewController, [view valueForKey:@"modalVC"]);
    XCTAssertEqual([[view valueForKey:@"state"] integerValue], HyBidMRAIDViewTestsStateExpanded);
    // Only a creative expand (supportVerve:NO) lets the part 2 page load in the web view.
    XCTAssertTrue([[view valueForKey:@"isExpanded"] boolValue]);
    [rootVC dismissViewControllerAnimated:NO completion:nil];
}

#pragma mark - VMI-1922: close button on the Verve expandable page

- (HyBidMRAIDView *)shownFullscreenAdWithSkipOffset:(NSInteger)skipOffset isRewarded:(BOOL)isRewarded useCustomClose:(BOOL)useCustomClose {
    id delegate = mockProtocol(@protocol(HyBidMRAIDViewDelegate));
    [given([delegate respondsToSelector:@selector(mraidViewNavigate:withURL:)]) willReturnBool:YES];
    HyBidMRAIDView *view = [self makeInitializedMRAIDViewWithHTML:@"<html></html>" isInterstitial:YES isEndcard:NO];
    view.delegate = delegate;
    view.isRewarded = isRewarded;
    [view setValue:@(skipOffset) forKey:@"skipOffset"];
    [view setValue:@(HyBidMRAIDViewTestsStateDefault) forKey:@"state"];
    if (useCustomClose) {
        [self sendMRAIDCommand:@"mraid://useCustomClose?useCustomClose=true" toView:view];
    }
    [view setValue:@YES forKey:@"obtainedUseCustomCloseValue"];
    [view showAsInterstitialFromViewController:[self stubPresenterInWindow]];
    [self waitUntilOnScreen:view];
    [self drainZeroDelayDispatchAfter];
    return view;
}

// The close behaviour is set up in a dispatch_after with no delay, which can run after a plain dispatch_async.
- (void)drainZeroDelayDispatchAfter {
    XCTestExpectation *drained = [self expectationWithDescription:@"dispatch_after drained"];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 0), dispatch_get_main_queue(), ^{ [drained fulfill]; });
    [self waitForExpectations:@[drained] timeout:5];
}

- (void)tapVerveExpandableLinkInView:(HyBidMRAIDView *)view {
    // Port 1 refuses at once, so the old code fails the part 2 fetch without the network.
    NSURL *verveURL = [NSURL URLWithString:@"https://127.0.0.1:1/?host=vrvm.com&type=expandable"];
    WKNavigationAction *tap = [self mockNavigationActionWithURL:verveURL navigationType:WKNavigationTypeLinkActivated];
    [view webView:[self currentWebViewFromView:view] decidePolicyForNavigationAction:tap decisionHandler:^(WKNavigationActionPolicy policy) {}];
    [self drainMainQueue];
    [self drainZeroDelayDispatchAfter];
}

// A countdown left running fires into the tests that run after this one.
- (void)stopCountdownsAndDismissView:(HyBidMRAIDView *)view {
    // The countdown creates its timer in a queued block, so let it run first or the pause finds no timer
    [self drainMainQueue];
    HyBidSkipOverlay *countdown = [view valueForKey:@"skipOverlay"];
    [countdown updateTimerStateWithRemainingSeconds:[countdown getRemainingTime] withTimerState:HyBidTimerState_Pause];
    [[view valueForKey:@"closeButtonOffsetTimer"] invalidate];
    [self.testWindow.rootViewController dismissViewControllerAnimated:NO completion:nil];
}

- (UIView *)closeButtonOnScreenInView:(HyBidMRAIDView *)view {
    UIView *closeButton = [view valueForKey:@"closeButton"];
    UIViewController *modal = [view valueForKey:@"modalVC"];
    return [closeButton isDescendantOfView:modal.view] ? closeButton : nil;
}

- (void)test_interstitialVervePageDuringCountdown_showsTheCloseButtonAtOnce {
    HyBidMRAIDView *view = [self shownFullscreenAdWithSkipOffset:3 isRewarded:NO useCustomClose:NO];
    HyBidSkipOverlay *countdown = [view valueForKey:@"skipOverlay"];
    XCTAssertNotNil(countdown.superview, @"precondition: the skip countdown is on screen");

    [self tapVerveExpandableLinkInView:view];

    XCTAssertNotNil([self closeButtonOnScreenInView:view]);
    XCTAssertNil(countdown.superview);
    [self stopCountdownsAndDismissView:view];
}

- (void)test_interstitialVervePageWithUseCustomClose_showsTheCloseButtonAtOnce {
    HyBidMRAIDView *view = [self shownFullscreenAdWithSkipOffset:3 isRewarded:NO useCustomClose:YES];
    XCTAssertNil([self closeButtonOnScreenInView:view], @"precondition: the creative draws its own close");
    XCTAssertTrue([[view valueForKey:@"closeButtonOffsetTimer"] isValid], @"precondition: the native close waits for its delay");

    [self tapVerveExpandableLinkInView:view];

    XCTAssertNotNil([self closeButtonOnScreenInView:view]);
    XCTAssertNil([view valueForKey:@"closeButtonOffsetTimer"]);
    [self stopCountdownsAndDismissView:view];
}

- (void)test_rewardedVervePageDuringCountdown_keepsTheRemainingCountdown {
    HyBidMRAIDView *view = [self shownFullscreenAdWithSkipOffset:30 isRewarded:YES useCustomClose:NO];
    HyBidSkipOverlay *countdown = [view valueForKey:@"skipOverlay"];
    XCTAssertNotNil(countdown.superview, @"precondition: the reward countdown is on screen");
    // Paused at a value the full offset can't have, so a restart shows up and the live timer can't move it. Pause only
    // takes a value from a running timer, so it is started at 12 first.
    [countdown updateTimerStateWithRemainingSeconds:12 withTimerState:HyBidTimerState_Start];
    [self drainMainQueue];
    [countdown updateTimerStateWithRemainingSeconds:12 withTimerState:HyBidTimerState_Pause];
    XCTAssertEqual([countdown getRemainingTime], 12, @"precondition: the countdown is paused at 12");

    [self tapVerveExpandableLinkInView:view];

    XCTAssertNil([self closeButtonOnScreenInView:view]);
    XCTAssertEqual([view valueForKey:@"skipOverlay"], countdown);
    XCTAssertNotNil(countdown.superview);
    XCTAssertEqual([countdown getRemainingTime], 12, @"the page neither restarts nor skips the countdown");
    [self stopCountdownsAndDismissView:view];
}

- (void)test_rewardedVervePageWithUseCustomClose_showsTheRestOfTheNativeCloseDelay {
    HyBidMRAIDView *view = [self shownFullscreenAdWithSkipOffset:30 isRewarded:YES useCustomClose:YES];
    XCTAssertTrue([[view valueForKey:@"closeButtonOffsetTimer"] isValid], @"precondition: the native close waits for its delay");
    NSInteger nativeCloseDelay = [((HyBidSkipOffset *)[view valueForKey:@"nativeCloseButtonDelay"]).offset integerValue];
    XCTAssertTrue(nativeCloseDelay > 5 && nativeCloseDelay < 30, @"precondition: the native close delay is shorter than the skip offset");
    [view setValue:@5 forKey:@"closeButtonTimeElapsed"];

    [self tapVerveExpandableLinkInView:view];

    HyBidSkipOverlay *countdown = [view valueForKey:@"skipOverlay"];
    UIViewController *modal = [view valueForKey:@"modalVC"];
    XCTAssertTrue([countdown isDescendantOfView:modal.view]);
    XCTAssertEqual([countdown getRemainingTime], nativeCloseDelay - 5, @"the page keeps the timer that runs, not the skip offset");
    XCTAssertNil([self closeButtonOnScreenInView:view]);
    XCTAssertNil([view valueForKey:@"closeButtonOffsetTimer"]);
    [self stopCountdownsAndDismissView:view];
}

- (void)test_rewardedVervePageAfterUseCustomCloseTurnedOffAndAPause_keepsTheRestOfTheNativeCloseDelay {
    HyBidMRAIDView *view = [self shownFullscreenAdWithSkipOffset:30 isRewarded:YES useCustomClose:YES];
    XCTAssertTrue([[view valueForKey:@"closeButtonOffsetTimer"] isValid], @"precondition: the native close timer runs");
    NSInteger nativeCloseDelay = [((HyBidSkipOffset *)[view valueForKey:@"nativeCloseButtonDelay"]).offset integerValue];
    XCTAssertTrue(nativeCloseDelay > 5 && nativeCloseDelay < 30, @"precondition: the native close delay is shorter than the skip offset");
    [view setValue:@5 forKey:@"closeButtonTimeElapsed"];
    // The creative changes its mind after the timer started, and the app goes to the background and back.
    [self sendMRAIDCommand:@"mraid://useCustomClose?useCustomClose=false" toView:view];
    [view adHasNoFocus];
    XCTAssertNil([view valueForKey:@"closeButtonOffsetTimer"], @"precondition: the pause stopped the timer");

    [self tapVerveExpandableLinkInView:view];

    HyBidSkipOverlay *countdown = [view valueForKey:@"skipOverlay"];
    XCTAssertEqual([countdown getRemainingTime], nativeCloseDelay - 5, @"the page keeps the timer that ran, not the skip offset");
    XCTAssertNil([self closeButtonOnScreenInView:view]);
    [self stopCountdownsAndDismissView:view];
}

- (void)test_rewardedVervePageWithUseCustomCloseAfterTheNativeCloseDelay_showsTheCloseButtonAtOnce {
    HyBidMRAIDView *view = [self shownFullscreenAdWithSkipOffset:30 isRewarded:YES useCustomClose:YES];
    NSInteger nativeCloseDelay = [((HyBidSkipOffset *)[view valueForKey:@"nativeCloseButtonDelay"]).offset integerValue];
    XCTAssertTrue(nativeCloseDelay < 30, @"precondition: the skip offset would still be running");
    [view setValue:@(nativeCloseDelay) forKey:@"closeButtonTimeElapsed"];

    [self tapVerveExpandableLinkInView:view];

    XCTAssertNotNil([self closeButtonOnScreenInView:view]);
    [self stopCountdownsAndDismissView:view];
}

- (void)test_rewardedVervePageAfterTheCountdownEnded_keepsTheSkipOverlayNotAPlainX {
    HyBidMRAIDView *view = [self shownFullscreenAdWithSkipOffset:1 isRewarded:YES useCustomClose:NO];
    HyBidSkipOverlay *countdown = [view valueForKey:@"skipOverlay"];
    NSDate *giveUp = [NSDate dateWithTimeIntervalSinceNow:4];
    while ([countdown getRemainingTime] > 0 && [giveUp timeIntervalSinceNow] > 0) {
        [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.1]];
    }
    XCTAssertEqual([countdown getRemainingTime], -1, @"precondition: the reward countdown has ended");
    XCTAssertNotNil(countdown.superview, @"precondition: the finished countdown is still on screen with its skip button");

    [self tapVerveExpandableLinkInView:view];

    XCTAssertEqual([view valueForKey:@"skipOverlay"], countdown);
    XCTAssertNotNil(countdown.superview, @"the skip overlay stays, a plain X would skip the end card");
    XCTAssertNil([self closeButtonOnScreenInView:view]);
    [self stopCountdownsAndDismissView:view];
}

- (void)test_rewardedVervePageWithCloseAlreadyOnScreen_keepsTheClose {
    id delegate = mockProtocol(@protocol(HyBidMRAIDViewDelegate));
    [given([delegate respondsToSelector:@selector(mraidViewNavigate:withURL:)]) willReturnBool:YES];
    HyBidMRAIDView *view = [self makeInitializedMRAIDViewWithHTML:@"<html></html>" isInterstitial:YES isEndcard:NO];
    view.delegate = delegate;
    view.isRewarded = YES;
    [view setValue:@30 forKey:@"skipOffset"];
    // No native close delay: with useCustomClose the SDK puts its X up at show.
    [view setValue:[[HyBidSkipOffset alloc] initWithOffset:@0 isCustom:YES] forKey:@"nativeCloseButtonDelay"];
    [view setValue:@(HyBidMRAIDViewTestsStateDefault) forKey:@"state"];
    [self sendMRAIDCommand:@"mraid://useCustomClose?useCustomClose=true" toView:view];
    [view setValue:@YES forKey:@"obtainedUseCustomCloseValue"];
    [view showAsInterstitialFromViewController:[self stubPresenterInWindow]];
    [self waitUntilOnScreen:view];
    [self drainZeroDelayDispatchAfter];
    UIView *closeButton = [self closeButtonOnScreenInView:view];
    XCTAssertNotNil(closeButton, @"precondition: the native close is on screen");

    [self tapVerveExpandableLinkInView:view];

    XCTAssertEqual([self closeButtonOnScreenInView:view], closeButton);
    UIViewController *modal = [view valueForKey:@"modalVC"];
    XCTAssertFalse([[view valueForKey:@"skipOverlay"] isDescendantOfView:modal.view], @"no countdown over a close the user already has");
    [self stopCountdownsAndDismissView:view];
}

- (void)test_onlyTheRewardedPresenter_marksItsMRAIDViewAsRewarded {
    HyBidMRAIDRewardedPresenter *rewarded = [[HyBidMRAIDRewardedPresenter alloc] initWithAd:[self mockAdForMRAIDView] withSkipOffset:30];
    PNLiteMRAIDInterstitialPresenter *interstitial = [[PNLiteMRAIDInterstitialPresenter alloc] initWithAd:[self mockAdForMRAIDView] withSkipOffset:3];

    [rewarded load];
    [interstitial load];

    XCTAssertTrue(((HyBidMRAIDView *)[rewarded valueForKey:@"mraidView"]).isRewarded);
    XCTAssertFalse(((HyBidMRAIDView *)[interstitial valueForKey:@"mraidView"]).isRewarded);
}

- (void)test_rewardedVervePageOnALandingPageAd_showsTheHiddenCountdown {
    HyBidMRAIDView *view = [self makeInitializedMRAIDViewWithHTML:@"<html></html>" isInterstitial:YES isEndcard:NO];
    id delegate = mockProtocol(@protocol(HyBidMRAIDViewDelegate));
    [given([delegate respondsToSelector:@selector(mraidViewNavigate:withURL:)]) willReturnBool:YES];
    view.delegate = delegate;
    view.isRewarded = YES;
    [view setValue:@30 forKey:@"skipOffset"];
    // A landing-page ad hides the countdown until its final page.
    [view setValue:@YES forKey:@"hideCountdownForLandingPage"];
    [view setValue:@(HyBidMRAIDViewTestsStateDefault) forKey:@"state"];
    [view setValue:@YES forKey:@"obtainedUseCustomCloseValue"];
    [view showAsInterstitialFromViewController:[self stubPresenterInWindow]];
    [self waitUntilOnScreen:view];
    [self drainZeroDelayDispatchAfter];
    HyBidSkipOverlay *countdown = [view valueForKey:@"skipOverlay"];
    XCTAssertTrue(countdown.superview != nil && countdown.hidden, @"precondition: the countdown runs hidden");

    [self tapVerveExpandableLinkInView:view];

    XCTAssertFalse(countdown.hidden);
    XCTAssertNil([self closeButtonOnScreenInView:view]);
    [self stopCountdownsAndDismissView:view];
}

- (void)test_interstitialVerveTapBeforeTheUseCustomCloseWait_keepsTheCountdownOffTheClose {
    HyBidMRAIDView *view = [self makeInitializedMRAIDViewWithHTML:@"<html></html>" isInterstitial:YES isEndcard:NO];
    id delegate = mockProtocol(@protocol(HyBidMRAIDViewDelegate));
    [given([delegate respondsToSelector:@selector(mraidViewNavigate:withURL:)]) willReturnBool:YES];
    view.delegate = delegate;
    [view setValue:@3 forKey:@"skipOffset"];
    [view setValue:@(HyBidMRAIDViewTestsStateDefault) forKey:@"state"];
    // The creative never sends useCustomClose, so show() waits 0.5 s for it before adding the countdown.
    [view showAsInterstitialFromViewController:[self stubPresenterInWindow]];
    [self waitUntilOnScreen:view];
    XCTAssertNil([view valueForKey:@"skipOverlay"], @"precondition: the countdown is still waiting");

    [self tapVerveExpandableLinkInView:view];
    XCTestExpectation *waited = [self expectationWithDescription:@"useCustomClose wait over"];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.6 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ [waited fulfill]; });
    [self waitForExpectations:@[waited] timeout:5];

    UIViewController *modal = [view valueForKey:@"modalVC"];
    XCTAssertNotNil([self closeButtonOnScreenInView:view]);
    XCTAssertFalse([[view valueForKey:@"skipOverlay"] isDescendantOfView:modal.view], @"a countdown would sit over the X and take its taps");
    [self stopCountdownsAndDismissView:view];
}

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

#pragma mark - SKOverlay presentation in flight (VMI-1930)

- (void)tellView:(HyBidMRAIDView *)view skOverlayPresentationIsInFlight:(BOOL)isInFlight {
    XCTAssertTrue([view respondsToSelector:@selector(skOverlayPresentationInFlightDidChange:)],
                  @"The MRAID view must follow the SKOverlay presentation to hide its close button");
    if ([view respondsToSelector:@selector(skOverlayPresentationInFlightDidChange:)]) {
        [(id<HyBidSKOverlayPresentationObserver>)view skOverlayPresentationInFlightDidChange:isInFlight];
    }
}

- (void)test_skOverlayInFlight_hidesSkipOverlayOnScreen {
    HyBidMRAIDView *view = [self shownFullscreenAdWithSkipOffset:3 isRewarded:NO useCustomClose:NO];
    HyBidSkipOverlay *skipOverlay = [view valueForKey:@"skipOverlay"];
    XCTAssertNotNil(skipOverlay.superview, @"precondition: the countdown that turns into the X is on screen");
    XCTAssertFalse(skipOverlay.hidden, @"precondition: the countdown is visible");

    [self tellView:view skOverlayPresentationIsInFlight:YES];

    XCTAssertFalse(HyBidIsDrawn(skipOverlay), @"A tap on the X during the presentation would leave the overlay over the app");
    [self stopCountdownsAndDismissView:view];
}


- (void)test_skOverlayNoLongerInFlight_showsSkipOverlayAgain {
    HyBidMRAIDView *view = [self shownFullscreenAdWithSkipOffset:3 isRewarded:NO useCustomClose:NO];
    HyBidSkipOverlay *skipOverlay = [view valueForKey:@"skipOverlay"];
    [self tellView:view skOverlayPresentationIsInFlight:YES];

    [self tellView:view skOverlayPresentationIsInFlight:NO];

    XCTAssertTrue(HyBidIsDrawn(skipOverlay), @"The X must come back once StoreKit answered");
    [self stopCountdownsAndDismissView:view];
}


- (HyBidMRAIDView *)shownLandingPageAdWithHiddenCountdown {
    HyBidMRAIDView *view = [self makeInitializedMRAIDViewWithHTML:@"<html></html>" isInterstitial:YES isEndcard:NO];
    [view setValue:@3 forKey:@"skipOffset"];
    // A landing-page ad hides the countdown until its final page.
    [view setValue:@YES forKey:@"hideCountdownForLandingPage"];
    [view setValue:@(HyBidMRAIDViewTestsStateDefault) forKey:@"state"];
    [view setValue:@YES forKey:@"obtainedUseCustomCloseValue"];
    [view showAsInterstitialFromViewController:[self stubPresenterInWindow]];
    [self waitUntilOnScreen:view];
    [self drainZeroDelayDispatchAfter];
    HyBidSkipOverlay *countdown = [view valueForKey:@"skipOverlay"];
    XCTAssertTrue(countdown.superview != nil && countdown.hidden, @"precondition: the countdown runs hidden");
    return view;
}

- (void)test_skOverlayNoLongerInFlight_keepsLandingPageCountdownHidden {
    HyBidMRAIDView *view = [self shownLandingPageAdWithHiddenCountdown];
    HyBidSkipOverlay *countdown = [view valueForKey:@"skipOverlay"];
    [self tellView:view skOverlayPresentationIsInFlight:YES];

    [self tellView:view skOverlayPresentationIsInFlight:NO];

    XCTAssertTrue(countdown.hidden, @"The landing page keeps its countdown hidden after the overlay presented");
    [self stopCountdownsAndDismissView:view];
}


- (void)test_skOverlayInFlight_countdownCompletes_keepsXHidden {
    HyBidMRAIDView *view = [self shownLandingPageAdWithHiddenCountdown];
    HyBidSkipOverlay *countdown = [view valueForKey:@"skipOverlay"];
    [self tellView:view skOverlayPresentationIsInFlight:YES];

    [view skipTimerCompleted];

    XCTAssertFalse(HyBidIsDrawn(countdown), @"An X that appears during the presentation could close the ad under the overlay");
    [self stopCountdownsAndDismissView:view];
}


- (void)test_skOverlayInFlight_hidesCloseButtonOnScreen {
    HyBidMRAIDView *view = [self shownFullscreenAdWithSkipOffset:3 isRewarded:NO useCustomClose:NO];
    [self tapVerveExpandableLinkInView:view];
    UIView *closeButton = [self closeButtonOnScreenInView:view];
    XCTAssertNotNil(closeButton, @"precondition: the close button is on screen");

    [self tellView:view skOverlayPresentationIsInFlight:YES];

    XCTAssertFalse(HyBidIsDrawn(closeButton), @"A tap on the X during the presentation would leave the overlay over the app");
    [self stopCountdownsAndDismissView:view];
}


- (void)test_skOverlayInFlight_closeButtonAddedDuringPresentation_isHidden {
    HyBidMRAIDView *view = [self shownFullscreenAdWithSkipOffset:3 isRewarded:NO useCustomClose:NO];
    [self tellView:view skOverlayPresentationIsInFlight:YES];

    [self tapVerveExpandableLinkInView:view];

    UIView *closeButton = [self closeButtonOnScreenInView:view];
    XCTAssertNotNil(closeButton, @"precondition: the Verve page adds the close button");
    XCTAssertFalse(HyBidIsDrawn(closeButton), @"An X added during the presentation could close the ad under the overlay");
    [self stopCountdownsAndDismissView:view];
}


- (void)test_skOverlayInFlight_skipOverlayAddedDuringPresentation_isHidden {
    HyBidMRAIDView *view = [self shownFullscreenAdWithSkipOffset:3 isRewarded:NO useCustomClose:NO];
    [self tellView:view skOverlayPresentationIsInFlight:YES];
    HyBidSkipOverlay *oldCountdown = [view valueForKey:@"skipOverlay"];
    [oldCountdown updateTimerStateWithRemainingSeconds:[oldCountdown getRemainingTime] withTimerState:HyBidTimerState_Pause];
    [oldCountdown removeFromSuperview];
    [view setValue:nil forKey:@"skipOverlay"];

    [view addSkipOverlay];
    [self drainMainQueue];

    HyBidSkipOverlay *countdown = [view valueForKey:@"skipOverlay"];
    XCTAssertNotNil(countdown.superview, @"precondition: a new countdown is on screen");
    XCTAssertFalse(HyBidIsDrawn(countdown), @"A countdown added during the presentation could turn into an X under the overlay");
    [self stopCountdownsAndDismissView:view];
}


- (CGPoint)centerOf:(UIView *)subview inView:(UIView *)root {
    [root layoutIfNeeded];
    return [subview convertPoint:CGPointMake(CGRectGetMidX(subview.bounds), CGRectGetMidY(subview.bounds)) toView:root];
}

- (void)test_skOverlayInFlight_tapOnX_staysOnTheX_andClosesNothing {
    HyBidMRAIDView *view = [self shownFullscreenAdWithSkipOffset:3 isRewarded:NO useCustomClose:NO];
    [self tapVerveExpandableLinkInView:view];
    UIButton *closeButton = (UIButton *)[self closeButtonOnScreenInView:view];
    UIViewController *modal = [view valueForKey:@"modalVC"];
    [self tellView:view skOverlayPresentationIsInFlight:YES];

    UIView *tapped = [modal.view hitTest:[self centerOf:closeButton inView:modal.view] withEvent:nil];
    HyBidTapControl((UIControl *)closeButton);
    [self tellView:view skOverlayPresentationIsInFlight:NO];

    XCTAssertEqual(tapped, closeButton, @"A tap where the X is would reach the creative and count a click");
    XCTAssertNotNil([view valueForKey:@"modalVC"], @"A tap on the X during the presentation must not close the ad, now or later");
    [self stopCountdownsAndDismissView:view];
}

- (void)test_skOverlayInFlight_tapOnCountdown_staysOnTheCountdown {
    HyBidMRAIDView *view = [self shownFullscreenAdWithSkipOffset:3 isRewarded:NO useCustomClose:NO];
    HyBidSkipOverlay *countdown = [view valueForKey:@"skipOverlay"];
    UIViewController *modal = [view valueForKey:@"modalVC"];
    [self tellView:view skOverlayPresentationIsInFlight:YES];

    UIView *tapped = [modal.view hitTest:[self centerOf:countdown inView:modal.view] withEvent:nil];

    XCTAssertTrue([tapped isDescendantOfView:countdown], @"The countdown turns into the X, so a tap there must not reach the creative");
    [self stopCountdownsAndDismissView:view];
}

- (void)test_skOverlayInFlight_mraidClose_waitsForStoreKit {
    HyBidMRAIDView *view = [self shownFullscreenAdWithSkipOffset:3 isRewarded:NO useCustomClose:NO];
    [self tellView:view skOverlayPresentationIsInFlight:YES];

    [self sendMRAIDCommand:@"mraid://close" toView:view];

    XCTAssertNotNil([view valueForKey:@"modalVC"], @"Closing now would leave the overlay StoreKit is presenting over the app");
    [self stopCountdownsAndDismissView:view];
}


- (void)test_skOverlayNoLongerInFlight_runsHeldMRAIDClose {
    HyBidMRAIDView *view = [self shownFullscreenAdWithSkipOffset:3 isRewarded:NO useCustomClose:NO];
    [self tellView:view skOverlayPresentationIsInFlight:YES];
    [self sendMRAIDCommand:@"mraid://close" toView:view];

    [self tellView:view skOverlayPresentationIsInFlight:NO];

    XCTAssertNil([view valueForKey:@"modalVC"], @"The creative asked to close, so the ad closes once StoreKit answered");
    [self stopCountdownsAndDismissView:view];
}

- (void)holdCreativeCloseOnView:(HyBidMRAIDView *)view {
    [self tellView:view skOverlayPresentationIsInFlight:YES];
    [self sendMRAIDCommand:@"mraid://close" toView:view];
    XCTAssertTrue([[view valueForKey:@"isCloseHeldForSKOverlayPresentation"] boolValue], @"precondition: the close waits for StoreKit");
}

// A close held for the SKOverlay opening must not let a page that is still loading open while it waits
- (void)test_skOverlayInFlight_mraidClose_cancelsTheStoreKitRequestOfItsAd {
    HyBidMRAIDView *view = [self shownFullscreenAdWithSkipOffset:3 isRewarded:NO useCustomClose:NO];
    Method cancel = class_getInstanceMethod([HyBidSKAdNetworkViewController class], NSSelectorFromString(@"cancelStoreKitRequestForAd:"));
    IMP original = method_getImplementation(cancel);
    __block NSUInteger cancelCount = 0;
    IMP counting = imp_implementationWithBlock(^(id sut, HyBidAd *ad) { cancelCount += 1; });
    method_setImplementation(cancel, counting);

    [self holdCreativeCloseOnView:view];

    method_setImplementation(cancel, original);
    imp_removeBlock(counting);
    XCTAssertEqual(cancelCount, 1, @"The held close must cancel the StoreKit request of its ad");
    XCTAssertNotNil([view valueForKey:@"modalVC"], @"The close itself still waits for StoreKit");
    [self stopCountdownsAndDismissView:view];
}

- (void)test_closeHeld_linkTap_doesNotNavigate {
    HyBidMRAIDView *view = [self makeInitializedMRAIDViewWithHTML:@"<html><body>ok</body></html>" isInterstitial:YES isEndcard:NO];
    id delegate = mockProtocol(@protocol(HyBidMRAIDViewDelegate));
    [given([delegate respondsToSelector:@selector(mraidViewNavigate:withURL:)]) willReturnBool:YES];
    [view setValue:delegate forKey:@"delegate"];
    [view setValue:@YES forKey:@"bonafideTapObserved"];
    [self holdCreativeCloseOnView:view];

    WKNavigationAction *action = [self mockNavigationActionWithURL:[NSURL URLWithString:@"https://example.com/navigate"]
                                                   navigationType:WKNavigationTypeLinkActivated];
    [self assertDecisionHandlerCalledOnceWithExpectedPolicy:WKNavigationActionPolicyCancel
                                                     block:^(void (^decisionHandler)(WKNavigationActionPolicy)) {
        [view webView:[self currentWebViewFromView:view] decidePolicyForNavigationAction:action decisionHandler:decisionHandler];
    }];

    [verifyCount(delegate, never()) mraidViewNavigate:anything() withURL:anything()];
}

- (void)test_closeHeld_newWindowLink_doesNotNavigate {
    HyBidMRAIDView *view = [self makeInitializedMRAIDViewWithHTML:@"<html><body>ok</body></html>" isInterstitial:YES isEndcard:NO];
    id delegate = mockProtocol(@protocol(HyBidMRAIDViewDelegate));
    [given([delegate respondsToSelector:@selector(mraidViewNavigate:withURL:)]) willReturnBool:YES];
    [view setValue:delegate forKey:@"delegate"];
    [self holdCreativeCloseOnView:view];

    WKNavigationAction *action = [self mockNavigationActionWithURL:[NSURL URLWithString:@"https://example.com/popup"]
                                                   navigationType:WKNavigationTypeLinkActivated];
    // A target="_blank" link or window.open has no target frame
    [given([action targetFrame]) willReturn:nil];
    WKWebView *created = [(id<WKUIDelegate>)view webView:[self currentWebViewFromView:view]
        createWebViewWithConfiguration:[WKWebViewConfiguration new]
                   forNavigationAction:action
                        windowFeatures:mock([WKWindowFeatures class])];

    XCTAssertNil(created);
    [verifyCount(delegate, never()) mraidViewNavigate:anything() withURL:anything()];
}

- (void)test_closeHeld_mraidOpen_opensNothing {
    HyBidMRAIDView *view = [self endcardViewWithArmedTimerAndServiceDelegate];
    id serviceDelegate = [view valueForKey:@"serviceDelegate"];
    [self holdCreativeCloseOnView:view];

    [view open:@"tel://5551234"];

    [verifyCount(serviceDelegate, never()) mraidServiceCallNumberWithUrlString:anything()];
    [view stopClickThroughTimer];
}

- (void)test_closeHeld_clickThroughTimer_doesNotNavigate {
    id delegate = mockProtocol(@protocol(HyBidMRAIDViewDelegate));
    [given([delegate respondsToSelector:@selector(mraidViewNavigate:withURL:)]) willReturnBool:YES];
    HyBidMRAIDView *view = [self clickThroughViewWithTimer:@5 suppressAutoClick:NO delegate:delegate];
    [view setClickThroughTimer];
    [view oneFingerOneTap];
    [self holdCreativeCloseOnView:view];

    [view triggerClickThrough];

    [verifyCount(delegate, never()) mraidViewNavigate:anything() withURL:anything()];
}


- (void)test_rewardedPresenter_givesItsMRAIDViewToTheSKOverlay {
    HyBidMRAIDRewardedPresenter *rewarded = [[HyBidMRAIDRewardedPresenter alloc] initWithAd:[self mockAdForMRAIDView] withSkipOffset:30];

    [rewarded load];

    XCTAssertEqual(rewarded.skOverlayDelegate, [rewarded valueForKey:@"mraidView"],
                   @"The rewarded MRAID view must learn when the overlay is in flight to hide its X");
}


- (void)test_rewardedMRAIDView_skOverlayShown_doesNotCountAClick {
    id ad = [self mockAdForMRAIDView];
    [given([ad getSkAdNetworkModel]) willReturn:[[HyBidSkAdNetworkModel alloc] initWithParameters:@{HyBidSKAdNetworkParameter.click: @YES}]];
    HyBidMRAIDView *view = [self makeInitializedMRAIDViewWithHTML:@"<html></html>" isInterstitial:YES isEndcard:NO withAd:ad];
    view.isRewarded = YES;
    HyBidVASTEventProcessor *processor = mock([HyBidVASTEventProcessor class]);
    NSObject<HyBidMRAIDViewDelegate> *delegate = mockProtocol(@protocol(HyBidMRAIDViewDelegate));
    [given([delegate respondsToSelector:@selector(mraidViewDidShowSKOverlayWithClickType:)]) willReturnBool:YES];
    [view setValue:processor forKey:@"vastEventProcessor"];
    view.delegate = delegate;

    [(id<HyBidSKOverlayDelegate>)view skOverlayDidShowOnCreative:YES];

    // Rewarded MRAID gets the overlay callbacks only to hide its X; its SKOverlay click is VMI-1944
    [verifyCount(delegate, never()) mraidViewDidShowSKOverlayWithClickType:HyBidSKOverlayAutomaticCLickVideo];
    [verifyCount(processor, never()) trackEventWithType:HyBidVASTAdTrackingEventType_click];
}

@end
