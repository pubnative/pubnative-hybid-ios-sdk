// 
// HyBid SDK License
//
// https://github.com/pubnative/pubnative-hybid-ios-sdk/blob/main/LICENSE
//

#import "HyBidMRAIDView.h"
#import "HyBidMRAIDView+Internal.h"
#import "HyBidAd+Internal.h"
#import "PNLiteMRAIDOrientationProperties.h"
#import "PNLiteMRAIDResizeProperties.h"
#import "PNLiteMRAIDParser.h"
#import "PNLiteMRAIDModalViewController.h"
#import "HyBidMRAIDServiceDelegate.h"
#import "PNLiteMRAIDUtil.h"
#import "PNLiteMRAIDSettings.h"
#import "HyBidStringUtils.h"
#import "HyBidViewabilityWebAdSession.h"
#import "HyBidNavigatorGeolocation.h"
#import "HyBidCloseButton.h"

#import <WebKit/WebKit.h>
#import <AVFoundation/AVFoundation.h>

#if __has_include(<HyBid/HyBid-Swift.h>)
    #import <UIKit/UIKit.h>
    #import <HyBid/HyBid-Swift.h>
#else
    #import <UIKit/UIKit.h>
    #import "HyBid-Swift.h"
#endif

#import "HyBidSkipOverlay.h"
#import "HyBidTimerState.h"
#import "UIApplication+PNLiteTopViewController.h"
#import "HyBidEndCardView.h"
#import "HyBidEndCardView+Internal.h"
#import "HyBidStoreKitUtils.h"
#import "HyBidCustomClickUtil.h"
#import "HyBidAutomaticClickTrackingUtil.h"
#import "HyBidURLDriller.h"
#import "HyBidOMIDAdSessionWrapper.h"
#import "HyBidSKOverlayPresentationObserver.h"

#define SYSTEM_VERSION_LESS_THAN(v)  ([[[UIDevice currentDevice] systemVersion] compare:v options:NSNumericSearch] == NSOrderedAscending)

#define HYBID_MRAID_CLOSE_BUTTON_TAG 1001
#define kMRAIDCloseEventRegionSize 50

CGFloat const kContentInfoViewHeight = 15.0f;
CGFloat const kContentInfoViewWidth = 15.0f;
CGFloat const landingPageJSInjectionDelay = 2.0f;
CGFloat const landingPageSecondsToCloseAdDelay = 30.0f;

typedef enum {
    PNLiteMRAIDStateLoading,
    PNLiteMRAIDStateDefault,
    PNLiteMRAIDStateExpanded,
    PNLiteMRAIDStateResized,
    PNLiteMRAIDStateHidden
} PNLiteMRAIDState;

// Sized to the root view, so UIKit lays it out after every root view size change (rotation, split view).
// UIDeviceOrientationDidChangeNotification comes before that layout, so the root view still has its old size there.
@interface HyBidMRAIDRootViewLayoutObserver : UIView

@property (nonatomic, copy) void (^onLayout)(void);

@end

@implementation HyBidMRAIDRootViewLayoutObserver

- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        self.userInteractionEnabled = NO;
        self.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    }
    return self;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    if (self.onLayout) {
        self.onLayout();
    }
}

@end

@interface HyBidMRAIDView () <WKNavigationDelegate, WKUIDelegate, PNLiteMRAIDModalViewControllerDelegate, UIGestureRecognizerDelegate, HyBidContentInfoViewDelegate, HyBidSkipOverlayDelegate, HyBidInterruptionDelegate, HyBidURLRedirectorDelegate, HyBidEndCardViewDelegate, HyBidURLDrillerDelegate, HyBidSKOverlayPresentationObserver>
{
    PNLiteMRAIDState state;
    // This corresponds to the MRAID placement type.
    BOOL isInterstitial;
    BOOL isEndcard;
    BOOL isAdSessionCreated;
    BOOL isScrollable;
    BOOL isExpanded;

    HyBidOMIDAdSessionWrapper *adSession;
    
    // The only property of the MRAID expandProperties we need to keep track of
    // on the native side is the useCustomClose property.
    // The width, height, and isModal properties are not used in MRAID v2.0.
    // @Deprecated as from MRAID v3.0
    BOOL useCustomClose;
    
    NSInteger _skipOffset;
    
    PNLiteMRAIDOrientationProperties *orientationProperties;
    PNLiteMRAIDResizeProperties *resizeProperties;
    
    PNLiteMRAIDParser *mraidParser;
    PNLiteMRAIDModalViewController *modalVC;
    // YES from an interstitial expand until UIKit refuses its present, so a later show() can present the ad again.
    BOOL modalVCPresentRequested;
    
    NSURL *baseURL;
    
    NSArray *mraidFeatures;
    NSArray *supportedFeatures;
    
    WKWebView *webView;
    WKWebView *webViewPart2;
    WKWebView *currentWebView;
    
    HyBidNavigatorGeolocation* navigatorGeolocation;
    
    HyBidCloseButton *closeButton;

    UIView *resizeView;
    HyBidMRAIDRootViewLayoutObserver *resizeLayoutObserver;
    UIButton *resizeCloseRegion;
    
    UIView *contentInfoViewContainer;
    HyBidContentInfoView *contentInfoView;
    
    CGSize previousMaxSize;
    CGSize previousScreenSize;
    
    UITapGestureRecognizer *tapGestureRecognizer;
    BOOL bonafideTapObserved; //supressing redirect from banners
    BOOL tapObserved; // observing taps on MRAID (specifically for taps on endcard)
    BOOL hasBeenTouched; // user touched the creative since the click-through timer was armed; gates the synthetic click
    BOOL startedFromTap;
    BOOL redirectorResolvedFromUserClick; // YES while re-entering open: with a URL the redirector resolved for a real tap
    
    NSString* urlFromMraidOpen;

    CGFloat adWidth;
    CGFloat adHeight;

    // The delay the native close timer counts down, kept across pauses. useCustomClose can change after the timer started.
    BOOL closeTimerStarted;
    NSInteger closeTimerDelay;
    
    // Params for exposedChange introduced with MRAID 3.0
    CGFloat exposedPercentage;
    CGRect visibleRect;
    
    BOOL adNeedsCloseButton;
    BOOL adNeedsSkipOverlay;
    BOOL obtainedUseCustomCloseValue;
    CGSize buttonSize;
    BOOL landingPageFlowActive;
    BOOL firstLinkActiveRedirected;
    BOOL hideCountdownForLandingPage;
    BOOL isSkipTimerCompleted;
}

- (void)deviceOrientationDidChange:(NSNotification *)notification;

- (void)addCloseEventRegion;
- (void)showResizeCloseRegion;
- (void)removeResizeCloseRegion;
- (void)removeResizeView;
- (void)restoreDefaultFromResize;
- (void)rootViewDidLayoutWhileResized;
- (void)setResizeViewPosition;
- (CGRect)resizeFrameInRootView;
- (void)addContentInfoViewToView:(UIView *)view;


// convenience methods to fire MRAID events
- (void)fireErrorEventWithAction:(NSString *)action message:(NSString *)message;
- (void)fireReadyEvent;
- (void)fireSizeChangeEvent;
- (void)fireStateChangeEvent;
- (void)fireViewableChangeEvent; // DEPRECATED: ViewableChangeEvent is deprecated as from MRAID 3.0
- (void)fireExposureChange;
// setters
- (void)setDefaultPosition;
- (void)setMaxSize;
- (void)setScreenSize;

// internal helper methods
- (void)initWebView:(WKWebView *)wv;
- (void)parseCommandUrl:(NSString *)commandUrlString prefixToRemove:(NSString *)prefixToRemove;
- (NSString *)enforceInlineVideoPlaybackForBannerHtml:(NSString *)html;

@property (nonatomic, strong) NSTimer *closeButtonOffsetTimer;
@property (nonatomic, assign) NSTimeInterval closeButtonTimeElapsed;
@property (nonatomic, strong) HyBidSkipOverlay *skipOverlay;
@property (nonatomic, assign) BOOL isSKOverlayPresentationInFlight;
@property (nonatomic, assign) BOOL isCloseHeldForSKOverlayPresentation;
@property (nonatomic, assign) HyBidCountdownStyle countdownStyle;
@property (nonatomic, strong) HyBidAd *ad;
@property (nonatomic, assign) BOOL willShowFeedbackScreen;
@property (nonatomic, strong) HyBidSkipOffset *nativeCloseButtonDelay;
@property (nonatomic, assign) BOOL creativeAutoStorekitEnabled;
@property (nonatomic, strong) NSString *landingPageTemplateScript;
@property (nonatomic, assign) int landingpageCloseDelay;
@property (nonatomic, strong) NSTimer *landingpageTimer;
@property (nonatomic, assign) int landingpageTimeElapsed;
@property (nonatomic, assign) BOOL landingpageTimerShouldPause;
@property (nonatomic, assign) HyBidLandingBehaviourType landingpageBehaviour;
@property (nonatomic, strong) HyBidEndCardView *endCardView;
@property (nonatomic, strong) NSURL * _Nullable clickThrough;
@property (nonatomic, strong) NSTimer *autoStoreKitDelayTimer;
@property (nonatomic, assign) NSTimeInterval storekitDelayTimeElapsed;
@property (nonatomic, strong) NSDate *storekitDelayTimerStartDate;
@property (nonatomic, assign) BOOL isTimerPaused;
@property (nonatomic, assign) NSUInteger autoStoreKitTimerGeneration;
@property (nonatomic, assign) BOOL isAutoStoreKit;
@property (nonatomic, strong) NSTimer *clickThroughTimer;
@property (nonatomic, assign) NSTimeInterval clickThroughTimerDelay;
@property (nonatomic, assign) NSTimeInterval clickThroughTimerElapsed;
@property (nonatomic, strong) NSDate *clickThroughTimerStartDate;
@property (nonatomic, assign) BOOL isClickThroughTimerPaused;
@property (nonatomic, assign) BOOL clickThroughDestinationOpened;
@property (nonatomic, strong) UITapGestureRecognizer *clickThroughTouchRecognizer;
@property (nonatomic, strong) NSURL *syntheticClickURL;
@property (nonatomic, strong) HyBidVASTEventProcessor *vastEventProcessor;
@property (nonatomic, assign) BOOL shouldHandleInterruptions;
@property (nonatomic, strong) UIView *watermarkView;

@end

@implementation HyBidMRAIDView

@synthesize isViewable=_isViewable;
@synthesize rootViewController = _rootViewController;
CGFloat secondsToWaitForCustomCloseValue = 0.5;

- (id)init {
    @throw [NSException exceptionWithName:NSInternalInconsistencyException
                                   reason:@"-init is not a valid initializer for the class MRAIDView"
                                 userInfo:nil];
    return nil;
}

- (id)initWithFrame:(CGRect)frame {
    @throw [NSException exceptionWithName:NSInternalInconsistencyException
                                   reason:@"-initWithFrame is not a valid initializer for the class MRAIDView"
                                 userInfo:nil];
    return nil;
}

- (id)initWithCoder:(NSCoder *)aDecoder {
    @throw [NSException exceptionWithName:NSInternalInconsistencyException
                                   reason:@"-initWithCoder is not a valid initializer for the class MRAIDView"
                                 userInfo:nil];
    return nil;
}

- (id)initWithFrame:(CGRect)frame
       withHtmlData:(NSString *)htmlData
        withBaseURL:(NSURL *)bsURL
             withAd:(HyBidAd *)ad
  supportedFeatures:(NSArray *)features
      isInterstital:(BOOL)isInterstitial
       isScrollable:(BOOL)isScrollable
           delegate:(id<HyBidMRAIDViewDelegate>)delegate
    serviceDelegate:(id<HyBidMRAIDServiceDelegate>)serviceDelegate
 rootViewController:(UIViewController *)rootViewController
        contentInfo:(HyBidContentInfoView *)contentInfo
         skipOffset:(NSInteger)skipOffset
          isEndcard:(BOOL)isEndcardPresented
shouldHandleInterruptions:(BOOL)shouldHandleInterruptions {
    return [self initWithFrame:frame
                  withHtmlData:htmlData
                   withBaseURL:bsURL
                        withAd:ad
                asInterstitial:isInterstitial
                  isScrollable:isScrollable
             supportedFeatures:features
                      delegate:delegate
               serviceDelegate:serviceDelegate
            rootViewController:rootViewController
                   contentInfo:contentInfo
                    skipOffset:skipOffset
                     isEndcard:isEndcardPresented
     shouldHandleInterruptions:shouldHandleInterruptions];
}

// designated initializer
- (id)initWithFrame:(CGRect)frame
       withHtmlData:(NSString *)htmlData
        withBaseURL:(NSURL *)bsURL
             withAd:(HyBidAd *)ad
     asInterstitial:(BOOL)isInter
       isScrollable:(BOOL)canScroll
  supportedFeatures:(NSArray *)currentFeatures
           delegate:(id<HyBidMRAIDViewDelegate>)delegate
    serviceDelegate:(id<HyBidMRAIDServiceDelegate>)serviceDelegate
 rootViewController:(UIViewController *)rootViewController
        contentInfo:(HyBidContentInfoView *)contentInfo
         skipOffset:(NSInteger)skipOffset
          isEndcard:(BOOL)isEndcardPresented
shouldHandleInterruptions:(BOOL)shouldHandleInterruptions {
    self = [super initWithFrame:frame];
    if (self) {
        [self determineNativeCloseButtonDelayForAd:ad];
        [self determineCreativeAutoStorekitEnabledForAd:ad];
        isInterstitial = isInter;
        isEndcard = isEndcardPresented;
        isScrollable = canScroll;
        adWidth = frame.size.width;
        adHeight = frame.size.height;

        // Prevent CSS transform overflow for banner ads.
        // Clipping the view to its bounds closes that escape hatch for non-interstitial ads.
        if (!isInter) {
            self.clipsToBounds = YES;
        }
        _delegate = delegate;
        _serviceDelegate = serviceDelegate;
        _rootViewController = rootViewController;
        
        state = PNLiteMRAIDStateLoading;
        _isViewable = NO;
        useCustomClose = NO;
        tapObserved = NO;
        hasBeenTouched = NO;
        _skipOffset = skipOffset;
        isExpanded = NO;

        orientationProperties = [[PNLiteMRAIDOrientationProperties alloc] init];
        resizeProperties = [[PNLiteMRAIDResizeProperties alloc] init];
        
        contentInfoView = contentInfo;
        
        mraidParser = [[PNLiteMRAIDParser alloc] init];
        
        mraidFeatures = @[
                          PNLiteMRAIDSupportsSMS,
                          PNLiteMRAIDSupportsTel,
                          PNLiteMRAIDSupportsStorePicture,
                          PNLiteMRAIDSupportsInlineVideo,
                          PNLiteMRAIDSupportsLocation,
                          ];
        
        self.shouldHandleInterruptions = shouldHandleInterruptions;
        
        if([self isValidFeatureSet:currentFeatures] && serviceDelegate) {
            supportedFeatures=currentFeatures;
        }
        self.ad = ad;
        navigatorGeolocation = [[HyBidNavigatorGeolocation alloc] init];
        if ([NSThread isMainThread]) {
            webView = [[WKWebView alloc] initWithFrame:CGRectMake(0, 0, self.bounds.size.width, self.bounds.size.height) configuration:[self createConfiguration]];
        } else {
            dispatch_sync(dispatch_get_main_queue(), ^{
                webView = [[WKWebView alloc] initWithFrame:CGRectMake(0, 0, self.bounds.size.width, self.bounds.size.height) configuration:[self createConfiguration]];
            });
        }
        [self initWebView:webView];
        currentWebView = webView;
        [navigatorGeolocation assignWebView:currentWebView];
        [self addSubview:currentWebView];
        
        [self setWebViewConstraintsInRelationWithView:self];
        
        if (!isEndcard) {
            [self addMediationWatermarkView:self];
        }
        
        previousMaxSize = CGSizeZero;
        previousScreenSize = CGSizeZero;
        
        [self addObserver:self forKeyPath:@"frame" options:NSKeyValueObservingOptionOld context:NULL];
       
        baseURL = bsURL;
        state = PNLiteMRAIDStateLoading;
        
        [self setUpTapGestureRecognizer];
        if (baseURL != nil && [[baseURL absoluteString] length]!= 0) {
            __block NSString *htmlData = htmlData;
            [self htmlFromUrl:baseURL handler:^(NSString *html, NSError *error) {
                if(html && !error){
                    htmlData = [PNLiteMRAIDUtil processRawHtml:html];
                    htmlData = [self enforceInlineVideoPlaybackForBannerHtml:htmlData];
                    [self loadHTMLDataWithBaseURL:htmlData];
                } else {
                    [HyBidLogger errorLogFromClass:NSStringFromClass([self class]) fromMethod:NSStringFromSelector(_cmd) withMessage:error.localizedDescription];
                    
                    if (isEndcard && [self.delegate respondsToSelector:@selector(mraidViewAdFailed:withError:)]) {
                        [self.delegate mraidViewAdFailed:self withError:error];
                    } else if ([self.delegate respondsToSelector:@selector(mraidViewAdFailed:)]) {
                        [self.delegate mraidViewAdFailed:self];
                    }
                }
            }];
        } else {
            htmlData = [PNLiteMRAIDUtil processRawHtml:htmlData];
            htmlData = [self enforceInlineVideoPlaybackForBannerHtml:htmlData];
            [self loadHTMLData:htmlData];
        }
        
        if (isInter) {
            bonafideTapObserved = YES;  // no autoRedirect suppression for Interstitials
        }
        
        buttonSize = [HyBidCloseButton buttonDefaultSize];
        
        self.landingpageBehaviour = HyBidLandingBehaviourTypeCountdown;
        self.landingpageCloseDelay = landingPageSecondsToCloseAdDelay;
        
        self.vastEventProcessor = [[HyBidVASTEventProcessor alloc] initWithEventsDictionary:nil
                                                                   progressEventsDictionary:nil
                                                                                   delegate:nil];
        if (![self hasValidSkanObject] && ad.link && [ad.link isKindOfClass:[NSString class]]) {
            NSString *link = [ad.link stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
            if (link.length > 0 && ad.link == link) {
                NSURL *url = [[NSURL alloc] initWithString:link];
                self.clickThrough = url;
            }
        }
    }
    return self;
}

- (UIEdgeInsets)safeAreaInsets {
    UIEdgeInsets safeArea = [super safeAreaInsets];
    safeArea.bottom = 0;
    return safeArea;
}

- (nullable UIView *)modalView {
    if (modalVC && modalVC.view) { return modalVC.view; }
    return nil;
}

- (void)determineNativeCloseButtonDelayForAd:(HyBidAd *)ad {
    if (ad.nativeCloseButtonDelay) {
        if([ad.nativeCloseButtonDelay integerValue] >= 0 && [ad.nativeCloseButtonDelay integerValue] < HyBidSkipOffset.DEFAULT_NATIVE_CLOSE_BUTTON_OFFSET){
            self.nativeCloseButtonDelay = [[HyBidSkipOffset alloc] initWithOffset:ad.nativeCloseButtonDelay isCustom:YES];
        } else {
            self.nativeCloseButtonDelay = HyBidConstants.nativeCloseButtonOffset;
        }
    } else {
        self.nativeCloseButtonDelay = HyBidConstants.nativeCloseButtonOffset;
    }
}

- (void)determineCreativeAutoStorekitEnabledForAd:(HyBidAd *)ad {
    if ([ad.creativeAutoStorekitEnabled boolValue] && ![ad.sdkAutoStorekitEnabled boolValue]) {
        self.creativeAutoStorekitEnabled = YES;
    } else {
        self.creativeAutoStorekitEnabled = HyBidConstants.creativeAutoStorekitEnabled;
    }
}

- (void)playCountdownView {
    self.landingpageTimerShouldPause = NO;
    [self playLandingpageTimer];
    if (!self.skipOverlay) { return; }
    NSInteger remainingSeconds = [self.skipOverlay getRemainingTime];
    [self.skipOverlay updateTimerStateWithRemainingSeconds: remainingSeconds withTimerState:HyBidTimerState_Start];
}

- (void)pauseCountdownView {
    self.landingpageTimerShouldPause = YES;
    [self pauseLandingpageTimer];
    if (!self.skipOverlay) { return; }
    NSInteger remainingSeconds = [self.skipOverlay getRemainingTime];
    [self.skipOverlay updateTimerStateWithRemainingSeconds:(remainingSeconds) withTimerState:HyBidTimerState_Pause];
}

- (void)playCloseButtonDelay {
    self.landingpageTimerShouldPause = NO;
    [self playLandingpageTimer];
    if(!self.skipOverlay){
        [self determineUseCustomCloseBehaviourWith:self.nativeCloseButtonDelay showSkipOverlay:NO];
    }
}

- (void)pauseCloseButtonDelay {
    self.landingpageTimerShouldPause = YES;
    [self pauseLandingpageTimer];
    if(!self.skipOverlay && [self.closeButtonOffsetTimer isValid]){
        [self invalidateCloseButtonOffsetTimer];
    }
}

- (void)htmlFromUrl:(NSURL *)url handler:(void (^)(NSString *html, NSError *error))handler {
    NSMutableURLRequest *urlRequest = [[NSMutableURLRequest alloc] initWithURL: url];
    [urlRequest setHTTPMethod:@"GET"];
    NSURLSession *session = [NSURLSession sharedSession];
    NSURLSessionDataTask *dataTask = [session dataTaskWithRequest:urlRequest completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        NSHTTPURLResponse *httpResponse = (NSHTTPURLResponse *)response;
        if(httpResponse.statusCode == 200) {
            NSString *dataString = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
            NSString *mimeType = [httpResponse.MIMEType lowercaseString];
            if ([mimeType isEqualToString:@"text/html"] ||
                [mimeType isEqualToString:@"text/plain"]) {
                dispatch_async(dispatch_get_main_queue(), ^(void) {
                    if (handler)
                        handler(dataString, error);
                });
            } else {
                dispatch_async(dispatch_get_main_queue(), ^(void) {
                    if(handler){
                        handler(nil, [NSError hyBidInvalidHTML]);
                    }
                });
            }
        } else {
            dispatch_async(dispatch_get_main_queue(), ^(void) {
                if(handler){
                    handler(nil, error);
                }
            });
        }
    }];
    dataTask.priority = DISPATCH_QUEUE_PRIORITY_DEFAULT;
    [dataTask resume];
}

- (void)loadHTMLData:(NSString *)htmlData {
    if (htmlData) {
        [currentWebView loadHTMLString:htmlData baseURL:[NSURL URLWithString:@"https://example.com"]];
    } else {
        [HyBidLogger errorLogFromClass:NSStringFromClass([self class]) fromMethod:NSStringFromSelector(_cmd) withMessage:@"Ad HTML is invalid, cannot load."];
        if ([self.delegate respondsToSelector:@selector(mraidViewAdFailed:)]) {
            [self.delegate mraidViewAdFailed:self];
        }
    }
}

- (void)loadHTMLDataWithBaseURL:(NSString *)htmlData {
    if (htmlData) {
        [currentWebView loadHTMLString:htmlData baseURL:baseURL];
    } else {
        [HyBidLogger errorLogFromClass:NSStringFromClass([self class]) fromMethod:NSStringFromSelector(_cmd) withMessage:@"Ad HTML is invalid, cannot load."];
        if ([self.delegate respondsToSelector:@selector(mraidViewAdFailed:)]) {
            [self.delegate mraidViewAdFailed:self];
        }
    }
}

- (void)cancel {
    [HyBidLogger debugLogFromClass:NSStringFromClass([self class]) fromMethod:NSStringFromSelector(_cmd) withMessage:@"cancel"];
    [self stopClickThroughTimer];
    [self removingAutoStoreKitViewTimer];
    [self removeClickThroughTouchObserver];

    // Clean up webView to prevent callbacks to deallocated object
    if (currentWebView) {
        [currentWebView stopLoading];
        currentWebView.navigationDelegate = nil;
        currentWebView.UIDelegate = nil;
        currentWebView = nil;
    }
    
    [[UIDevice currentDevice] endGeneratingDeviceOrientationNotifications];
}

- (void)dealloc {
    [HyBidLogger debugLogFromClass:NSStringFromClass([self class]) fromMethod:NSStringFromSelector(_cmd) withMessage:[NSString stringWithFormat: @"%@ %@", [self.class description], NSStringFromSelector(_cmd)]];
    [self stopClickThroughTimer];
    [self removeClickThroughTouchObserver];

    // Clean up WKWebView delegates before deallocation to prevent bmalloc crash
    if (webView) {
        [webView stopLoading];
        webView.navigationDelegate = nil;
        webView.UIDelegate = nil;
        webView = nil;
    }
    
    if (webViewPart2) {
        [webViewPart2 stopLoading];
        webViewPart2.navigationDelegate = nil;
        webViewPart2.UIDelegate = nil;
        webViewPart2 = nil;
    }
    
    if (currentWebView && currentWebView != webView && currentWebView != webViewPart2) {
        [currentWebView stopLoading];
        currentWebView.navigationDelegate = nil;
        currentWebView.UIDelegate = nil;
    }
    currentWebView = nil;
    
    @try {
        [self removeObserver:self forKeyPath:@"frame"];
    } @catch (NSException *exception) {
        [HyBidLogger debugLogFromClass:NSStringFromClass([self class]) fromMethod:NSStringFromSelector(_cmd) withMessage:[NSString stringWithFormat:@"Exception removing observer: %@", exception]];
    }
    
    [[NSNotificationCenter defaultCenter] removeObserver:self];
    [[UIDevice currentDevice] endGeneratingDeviceOrientationNotifications];
    
    navigatorGeolocation = nil;
    
    mraidParser = nil;
    modalVC = nil;
    
    orientationProperties = nil;
    resizeProperties = nil;
    
    mraidFeatures = nil;
    supportedFeatures = nil;
    
    closeButton = nil;
    resizeView = nil;
    [resizeLayoutObserver removeFromSuperview];
    resizeLayoutObserver = nil;
    resizeCloseRegion = nil;
    
    contentInfoViewContainer = nil;
    contentInfoView = nil;
        
    self.delegate = nil;
    self.serviceDelegate = nil;
    self.ad = nil;
    self.skipOverlay = nil;
    self.nativeCloseButtonDelay = nil;
    self.urlStringForEndCardTracking = nil;
    [self invalidateCloseButtonOffsetTimer];
    self.landingPageTemplateScript = nil;
    self.landingpageTimer = nil;
    [[NSNotificationCenter defaultCenter] removeObserver:self];
    self.endCardView = nil;
    self.clickThrough = nil;
    [self removingAutoStoreKitViewTimer];
    self.vastEventProcessor = nil;
    [self removeView:self.watermarkView];
    self.watermarkView = nil;
}

- (BOOL)isValidFeatureSet:(NSArray *)features {
    NSArray *kFeatures = @[
                           PNLiteMRAIDSupportsSMS,
                           PNLiteMRAIDSupportsTel,
                           PNLiteMRAIDSupportsStorePicture,
                           PNLiteMRAIDSupportsInlineVideo,
                           PNLiteMRAIDSupportsLocation,
                           ];
    
    // Validate the features set by the user
    for (id feature in features) {
        if (![kFeatures containsObject:feature]) {
            [HyBidLogger warningLogFromClass:NSStringFromClass([self class]) fromMethod:NSStringFromSelector(_cmd) withMessage:[NSString stringWithFormat:@"feature %@ is unknown, no supports set.", feature]];
            return NO;
        }
    }
    return YES;
}

- (void)setIsViewable:(BOOL)newIsViewable {
    if(newIsViewable!=_isViewable) {
        _isViewable=newIsViewable;
        [self fireViewableChangeEvent];
    }
    [HyBidLogger debugLogFromClass:NSStringFromClass([self class]) fromMethod:NSStringFromSelector(_cmd) withMessage:[NSString stringWithFormat:@"isViewable: %@", _isViewable?@"YES":@"NO"]];
}

- (BOOL)isViewable {
    [HyBidLogger debugLogFromClass:NSStringFromClass([self class]) fromMethod:NSStringFromSelector(_cmd) withMessage:[NSString stringWithFormat: @"%@ %@", [self.class description], NSStringFromSelector(_cmd)]];
    return _isViewable;
}

- (CGFloat)exposedPercent{
    CGFloat exposedPrecentage = 0;
    if(_isViewable){
        CGRect normalizedSelfRect = [currentWebView convertRect:currentWebView.bounds toView:nil];
        CGRect intersection = CGRectIntersection(self.frame, normalizedSelfRect);
        CGFloat intersectionArea = intersection.size.width  * intersection.size.height;
        int totalArea = normalizedSelfRect.size.width *normalizedSelfRect.size.height;
        exposedPrecentage  = (intersectionArea * 100)/(totalArea);
    }
    return exposedPrecentage;
}

- (CGRect)visibleRect{
    CGRect visibleRectangle =  CGRectMake(0,0,0,0);
    if(_isViewable){
        CGRect parentFrame = currentWebView.frame;
        // We need to call convertRect:toView: on this view's superview rather than on this view itself.
        CGRect viewFrameInWindowCoordinates = [currentWebView.superview convertRect:currentWebView.frame toView:currentWebView];
        visibleRectangle = CGRectIntersection(viewFrameInWindowCoordinates, parentFrame);
    }
    return visibleRectangle;
}

- (void)setRootViewController:(UIViewController *)newRootViewController {
    if(newRootViewController!=_rootViewController) {
        _rootViewController=newRootViewController;
    }
    [HyBidLogger debugLogFromClass:NSStringFromClass([self class]) fromMethod:NSStringFromSelector(_cmd) withMessage:[NSString stringWithFormat:@"setRootViewController: %@", _rootViewController]];
}

- (void)deviceOrientationDidChange:(NSNotification *)notification {
    [HyBidLogger debugLogFromClass:NSStringFromClass([self class]) fromMethod:NSStringFromSelector(_cmd) withMessage:[NSString stringWithFormat: @"%@ %@", [self.class description], NSStringFromSelector(_cmd)]];
    @synchronized (self) {
        [self setScreenSize];
        [self setMaxSize];
        [self setDefaultPosition];
    }
}

- (void)observeValueForKeyPath:(NSString *)keyPath ofObject:(id)object change:(NSDictionary *)change context:(void *)context {
    if ([keyPath isEqualToString:@"frame"]) {
        [HyBidLogger debugLogFromClass:NSStringFromClass([self class]) fromMethod:NSStringFromSelector(_cmd) withMessage:@"frame has changed."];
        
        CGRect oldFrame = CGRectNull;
        CGRect newFrame = CGRectNull;
        if (change[@"old"] != [NSNull null]) {
            oldFrame = [change[@"old"] CGRectValue];
        }
        if ([object valueForKeyPath:keyPath] != [NSNull null]) {
            newFrame = [[object valueForKeyPath:keyPath] CGRectValue];
        }
        
        [HyBidLogger debugLogFromClass:NSStringFromClass([self class]) fromMethod:NSStringFromSelector(_cmd) withMessage:[NSString stringWithFormat:@"old %@", NSStringFromCGRect(oldFrame)]];
        [HyBidLogger debugLogFromClass:NSStringFromClass([self class]) fromMethod:NSStringFromSelector(_cmd) withMessage:[NSString stringWithFormat:@"new %@", NSStringFromCGRect(newFrame)]];
        
        if (state == PNLiteMRAIDStateResized) {
            [self setResizeViewPosition];
        }
        [self setDefaultPosition];
        [self setMaxSize];
        [self fireSizeChangeEvent];
    }
}

- (void)setBackgroundColor:(UIColor *)backgroundColor {
    [super setBackgroundColor:backgroundColor];
    currentWebView.backgroundColor = backgroundColor;
}

#pragma mark - SkipOverlay Delegate helpers

- (void)skipOverlayStarts {
    if (self.landingpageTimerShouldPause) {
        dispatch_async(dispatch_get_main_queue(), ^{
            [self pauseCountdownView];
        });
    }
}

- (void)skipButtonTapped
{
    [self stopClickThroughTimer];
    if ([self isValidToCreateCustomEndCardForAd:self.ad]) {
        [self showCustomEndCard];
    } else {
        [self removeView:self.skipOverlay];
        [self close];
    }
}

- (void)skipTimerCompleted
{
    isSkipTimerCompleted = YES;
    buttonSize = [HyBidCloseButton buttonSizeBasedOn:self.ad];
    if(isInterstitial && self.countdownStyle == HyBidCountdownSimple){
        if (hideCountdownForLandingPage && [self.skipOverlay isHidden]) { [self.skipOverlay setHidden:NO]; }
        if([modalVC.view.subviews containsObject:self.skipOverlay]){
            [self setCloseButtonPosition: self.skipOverlay];
        }
    }
}

- (void)showCustomEndCard {
    HyBidEndCard *customEndCard = [[HyBidEndCard alloc] init];
    [customEndCard setType:HyBidEndCardType_HTML];
    [customEndCard setContent:self.ad.customEndCardData];
    [customEndCard setClickThrough:self.clickThrough.absoluteString];
    [customEndCard setIsCustomEndCard:YES];
    self.ad.customEndCard = customEndCard;
    
    NSString *iconXposition = contentInfoView.horizontalPosition == HyBidContentInfoHorizontalPositionLeft ? @"left" : @"right";
    NSString *iconYposition = contentInfoView.verticalPosition == HyBidContentInfoVerticalPositionTop ? @"top" : @"bottom";
    self.endCardView = [[HyBidEndCardView alloc] initWithDelegate:self
                                                   withViewController:modalVC
                                                               withAd:self.ad
                                                           withVASTAd:nil
                                                       isInterstitial:isInterstitial
                                                        iconXposition:iconXposition
                                                        iconYposition:iconYposition
                                                       withSkipButton:NO
                                          vastCompanionsClicksThrough:nil
                                         vastCompanionsClicksTracking:nil
                                              vastVideoClicksTracking:nil
    ];
    
    if (self.delegate && [self.delegate respondsToSelector:@selector(mraidViewWillShowEndCard:isCustomEndCard:skOverlayDelegate:)]){
        [self.delegate mraidViewWillShowEndCard:self isCustomEndCard:YES skOverlayDelegate:self.endCardView];
    }
    
    if(self.skipOverlay){ [self.skipOverlay removeFromSuperview]; }
    [self.endCardView setAutoStoreKitPresentationAllowed:NO];
    [self.endCardView displayEndCard:customEndCard withCTAButton:nil withViewController:modalVC];
    self.ad.shouldReportCustomEndcardImpression = YES;
    [contentInfoViewContainer setHidden: YES];
        
    [modalVC.view addSubview:self.endCardView];
    self.endCardView.frame = modalVC.view.frame;
    [self addingConstrainsForEndcard];
}

- (void)addingConstrainsForEndcard {
    if (self.endCardView == nil) {return;}
    [self.endCardView setTranslatesAutoresizingMaskIntoConstraints:NO];
    [[self.endCardView.topAnchor constraintEqualToAnchor:modalVC.view.topAnchor] setActive:YES];
    [[self.endCardView.bottomAnchor constraintEqualToAnchor:modalVC.view.bottomAnchor] setActive:YES];
    [[self.endCardView.leadingAnchor constraintEqualToAnchor:modalVC.view.leadingAnchor] setActive:YES];
    [[self.endCardView.trailingAnchor constraintEqualToAnchor:modalVC.view.trailingAnchor] setActive:YES];
}

#pragma mark - interstitial support

- (void)showAsInterstitial {
    [HyBidLogger debugLogFromClass:NSStringFromClass([self class]) fromMethod:NSStringFromSelector(_cmd) withMessage:[NSString stringWithFormat: @"%@", NSStringFromSelector(_cmd)]];
    [self expand:nil supportVerve:NO];
    [self setIsViewable:YES];
    if(adNeedsCloseButton){
        [self determineUseCustomCloseBehaviourWith:self.nativeCloseButtonDelay showSkipOverlay:NO];
    }
}

- (void)showAsInterstitialFromViewController:(UIViewController *)viewController {
    [self setRootViewController:viewController];
    [HyBidLogger debugLogFromClass:NSStringFromClass([self class]) fromMethod:NSStringFromSelector(_cmd) withMessage:[NSString stringWithFormat: @"%@", NSStringFromSelector(_cmd)]];
    [self expand:nil supportVerve:NO];
    [self setIsViewable:YES];
    if(adNeedsCloseButton){
        [self determineUseCustomCloseBehaviourWith:self.nativeCloseButtonDelay showSkipOverlay:NO];
    }
}

- (void)hide {
    [self close];
}

#pragma mark - HyBidContentInfoViewDelegate

- (void)contentInfoViewWidthNeedsUpdate:(NSNumber *)width {
    contentInfoViewContainer.layer.frame = CGRectMake(contentInfoViewContainer.frame.origin.x, contentInfoViewContainer.frame.origin.y, [width floatValue], contentInfoViewContainer.frame.size.height);
}

#pragma mark - JavaScript --> native support

// These methods are (indirectly) called by JavaScript code.
// They provide the means for JavaScript code to talk to native code

- (void)unload {
    [HyBidLogger debugLogFromClass:NSStringFromClass([self class]) fromMethod:NSStringFromSelector(_cmd) withMessage:[NSString stringWithFormat: @"JS callback %@", NSStringFromSelector(_cmd)]];
    
    if (self.delegate && [self.delegate respondsToSelector:@selector(mraidViewAdFailed:)]) {
        [self.delegate mraidViewAdFailed:self];
    }
}

- (void)close {
    [HyBidLogger debugLogFromClass:NSStringFromClass([self class]) fromMethod:NSStringFromSelector(_cmd) withMessage:[NSString stringWithFormat: @"JS callback %@", NSStringFromSelector(_cmd)]];
    [self stopClickThroughTimer];
    [self removingAutoStoreKitViewTimer];

    if (modalVC.isPresentingForOrientation) {
        __weak typeof(self) weakSelf = self;
        modalVC.afterOrientationRepresent = ^{ [weakSelf close]; };
        return;
    }

    if (self.shouldHandleInterruptions && !modalVC) {
        [[HyBidInterruptionHandler shared] deactivateContext:HyBidAdContextMraidView];
    }

    if (state == PNLiteMRAIDStateLoading ||
        (state == PNLiteMRAIDStateDefault && !isInterstitial) ||
        state == PNLiteMRAIDStateHidden) {
        return;
    }
    
    if (state == PNLiteMRAIDStateResized) {
        [self closeFromResize];
        return;
    }
    
    if (state != PNLiteMRAIDStateExpanded) {
        [currentWebView stopLoading];
        [currentWebView loadRequest:[NSURLRequest requestWithURL:[NSURL URLWithString:@"about:blank"]]];
        [currentWebView removeFromSuperview];
        currentWebView.navigationDelegate = nil;
        currentWebView.UIDelegate = nil;
        currentWebView = nil;
    }

    if (modalVC) {
        modalVC.delegate = nil;
        [self removeView: closeButton];
        [currentWebView removeFromSuperview];
        __weak typeof(self) weakSelf = self;
        if ([modalVC respondsToSelector:@selector(dismissViewControllerAnimated:completion:)]) {
            [modalVC dismissViewControllerAnimated:NO completion:^{
                if (weakSelf.shouldHandleInterruptions) {
                    [[HyBidInterruptionHandler shared] deactivateContext:HyBidAdContextMraidView];
                }
            }];
        } else {
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
            [modalVC dismissModalViewControllerAnimated:NO];
#pragma clang diagnostic pop
            if (self.shouldHandleInterruptions) {
                [[HyBidInterruptionHandler shared] deactivateContext:HyBidAdContextMraidView];
            }
        }
    }
    
    modalVC = nil;
    
    if (webViewPart2) {
        // Clean up webViewPart2 if returning from 2-part expansion.
        webViewPart2.navigationDelegate = nil;
        webViewPart2.UIDelegate = nil;
        currentWebView = webView;
        webViewPart2 = nil;
    } else {
        // Reset frame of webView if returning from 1-part expansion.
        webView.frame = CGRectMake(0, 0, self.bounds.size.width, self.bounds.size.height);
    }
    
    if (!isInterstitial) {
        [self addContentInfoViewToView:webView];
    }
    
    [self addSubview:webView];
    [self setWebViewConstraintsInRelationWithView:self];

    // An ad expanded from the resized state leaves its resize container in the root view, where it would keep catching taps over the app.
    [self removeResizeView];

    if (!isInterstitial) {
        [self fireSizeChangeEvent];
    } else {
        self.isViewable = NO;
        [self fireViewableChangeEvent];
    }
    
    if (state == PNLiteMRAIDStateDefault && isInterstitial) {
        state = PNLiteMRAIDStateHidden;
    } else if (state == PNLiteMRAIDStateExpanded || state == PNLiteMRAIDStateResized) {
        state = PNLiteMRAIDStateDefault;
    }
    [self fireStateChangeEvent];
    
    if ([self.delegate respondsToSelector:@selector(mraidViewDidClose:)]) {
        [self.delegate mraidViewDidClose:self];
    }
    self.skipOverlay = nil;
    [self invalidateCloseButtonOffsetTimer];
    [HyBidVASTTracker cleanTriggeredTrackersList];
}

// This is a helper method which is not part of the official MRAID API.
- (void)closeFromResize {
    [HyBidLogger debugLogFromClass:NSStringFromClass([self class]) fromMethod:NSStringFromSelector(_cmd) withMessage:[NSString stringWithFormat: @"JS callback helper %@", NSStringFromSelector(_cmd)]];
    [self restoreDefaultFromResize];
    if ([self.delegate respondsToSelector:@selector(mraidViewDidClose:)]) {
        [self.delegate mraidViewDidClose:self];
    }
}

- (void)restoreDefaultFromResize {
    state = PNLiteMRAIDStateDefault;
    [self fireStateChangeEvent];
    [webView removeFromSuperview];
    webView.frame = CGRectMake(0, 0, self.bounds.size.width, self.bounds.size.height);
    [self addSubview:webView];
    [self removeResizeView];
    [self fireSizeChangeEvent];
    [self setWebViewConstraintsInRelationWithView:self];
}

// Note: This method is also used to present an interstitial ad.
- (void)expand:(NSString *)urlString supportVerve:(BOOL)supportVerve {
    if (self.ad.mraidExpand) {
        [self decideMRAIDExpand:[self.ad.mraidExpand boolValue] withURL:urlString supportVerve:supportVerve];
    } else {
        [self decideMRAIDExpand:HyBidConstants.mraidExpand withURL:urlString supportVerve:supportVerve];
    }
}

- (void)decideMRAIDExpand:(BOOL)mraidExpand withURL:(NSString *)urlString supportVerve:(BOOL)supportVerve {
    if (!mraidExpand) {
        if (!isInterstitial) {
            [HyBidLogger infoLogFromClass:NSStringFromClass([self class]) fromMethod:NSStringFromSelector(_cmd) withMessage:[NSString stringWithFormat: @"JS callback %@ expand disabled by the developer", NSStringFromSelector(_cmd)]];
        } else {
            [self expandCreative:urlString supportVerve:supportVerve];
        }
    } else {
        [self expandCreative:urlString supportVerve:supportVerve];
    }
}

+ (NSString *)resolvedExpandURLString:(NSString *)urlString withBaseURL:(NSURL *)expandBaseURL {
    NSString *decodedURLString = [urlString stringByRemovingPercentEncoding];
    if (decodedURLString) {
        urlString = decodedURLString;
    }
    if (urlString && ![[NSURL URLWithString:urlString] scheme]) {
        NSString *baseURLString = [expandBaseURL absoluteString];
        NSString *decodedBaseURLString = [baseURLString stringByRemovingPercentEncoding] ?: baseURLString;
        if (decodedBaseURLString) {
            urlString = [decodedBaseURLString stringByAppendingString:urlString];
        }
    }

    NSString *encodedURLString = [urlString stringByAddingPercentEncodingWithAllowedCharacters:[NSCharacterSet URLFragmentAllowedCharacterSet]];
    return encodedURLString ?: urlString;
}

- (void)expandCreative:(NSString *)urlString supportVerve:(BOOL)supportVerve {
    // A shown interstitial stays in the default state, so a second expand would replace the modalVC on screen
    // (show() twice, or a creative calling expand on a shown interstitial): the same controller presented twice, or the
    // shown one left without a close button. The Verve expandable link opens in the shown ad's web view and gets its
    // close button there. Checked first, so the skipped expand changes nothing, not even the size swap below.
    // If UIKit refused the earlier present, nothing is on screen: let this show() build a new controller and present the ad.
    if (isInterstitial && modalVC && (modalVCPresentRequested || modalVC.presentingViewController || modalVC.isBeingPresented)) {
        [HyBidLogger debugLogFromClass:NSStringFromClass([self class]) fromMethod:NSStringFromSelector(_cmd) withMessage:@"Ignoring expand: the interstitial is already shown."];
        return;
    }

    UIInterfaceOrientation currentOrientation = [[UIApplication sharedApplication] statusBarOrientation];
    
    BOOL isLandscape = (currentOrientation == UIInterfaceOrientationLandscapeLeft) || (currentOrientation == UIInterfaceOrientationLandscapeRight);
    BOOL isPortrait = (currentOrientation == UIInterfaceOrientationPortrait) || (currentOrientation == UIInterfaceOrientationPortraitUpsideDown);
    
    // Checking here if the orientation was changed after requesting ad
    // and if the aspect ration is not matching
    if ((isPortrait && adWidth > adHeight) ||
        (isLandscape && adHeight > adWidth)) {
        CGFloat tmpHeight = adHeight;
        
        adHeight = adWidth;
        adWidth = tmpHeight;
    }
    
    if(!bonafideTapObserved && PNLite_SUPPRESS_BANNER_AUTO_REDIRECT) {
        [HyBidLogger infoLogFromClass:NSStringFromClass([self class]) fromMethod:NSStringFromSelector(_cmd) withMessage:@"Suppressing an attempt to programmatically call mraid.expand() when no UI touch event exists."];
        return;  // ignore programmatic touches (taps)
    }
    
    [HyBidLogger debugLogFromClass:NSStringFromClass([self class]) fromMethod:NSStringFromSelector(_cmd) withMessage:[NSString stringWithFormat: @"JS callback %@ %@", NSStringFromSelector(_cmd), (urlString ? urlString : @"1-part")]];
    
    // The only time it is valid to call expand is when the ad is currently in either default or resized state.
    if (state != PNLiteMRAIDStateDefault && state != PNLiteMRAIDStateResized) {
        // do nothing
        return;
    }

    modalVC =[[PNLiteMRAIDModalViewController alloc] initWithOrientationProperties:orientationProperties];
    CGRect frame = self.frame;
    modalVC.view.frame = frame;
    modalVC.delegate = self;
    modalVC.willShowFeedbackScreen = self.willShowFeedbackScreen;
    
    if (!urlString) {
        // 1-part expansion
        webView.frame = CGRectMake(frame.size.width/2 - adWidth/2, frame.size.height/2 - adHeight/2, adWidth, adHeight);
        [webView removeFromSuperview];
    } else {
        // 2-part expansion
        if ([NSThread isMainThread]) {
            webViewPart2 = [[WKWebView alloc] initWithFrame:frame configuration:[self createConfiguration]];
        } else {
            dispatch_sync(dispatch_get_main_queue(), ^{
                webViewPart2 = [[WKWebView alloc] initWithFrame:frame configuration:[self createConfiguration]];
            });
        }
        [self initWebView:webViewPart2];
        currentWebView = webViewPart2;
        [navigatorGeolocation assignWebView:webViewPart2];
        bonafideTapObserved = YES; // by definition for 2 part expand a valid tap has occurred
        
        // Check to see whether we've been given an absolute or relative URL.
        // If it's relative, prepend the base URL.
        if (!supportVerve) {
            urlString = [HyBidMRAIDView resolvedExpandURLString:urlString withBaseURL:baseURL];
        }

        NSError *error;
        NSString *content = [NSString stringWithContentsOfURL:[NSURL URLWithString:urlString] encoding:NSUTF8StringEncoding error:&error];
        if (!error) {
            if (!supportVerve) {
                isExpanded = true;
                [webViewPart2 loadRequest:[[NSURLRequest alloc]initWithURL:[NSURL URLWithString:urlString]]];
            } else {
                [webViewPart2 loadRequest:[[NSURLRequest alloc]initWithURL:[NSURL URLWithString:urlString]]];
            }
        } else {
            // Error! Clean up and return.
            [HyBidLogger errorLogFromClass:NSStringFromClass([self class]) fromMethod:NSStringFromSelector(_cmd) withMessage:[NSString stringWithFormat:@"Could not load part 2 expanded content for URL: %@" ,urlString]];
            currentWebView = webView;
            webViewPart2.navigationDelegate = nil;
            webViewPart2.UIDelegate = nil;
            webViewPart2 = nil;
            modalVC = nil;
            return;
        }
    }
    
    PNLiteMRAIDModalViewController *expandingVC = modalVC;
    if ([self.delegate respondsToSelector:@selector(mraidViewWillExpand:)]) {
        [self.delegate mraidViewWillExpand:self];
    }
    if (modalVC != expandingVC) {
        // The app closed the ad from mraidViewWillExpand: (close() cleared modalVC): don't expand a closed ad.
        [HyBidLogger debugLogFromClass:NSStringFromClass([self class]) fromMethod:NSStringFromSelector(_cmd) withMessage:@"Ignoring expand: the ad was closed from mraidViewWillExpand:."];
        return;
    }

    [modalVC.view addSubview:currentWebView];
    
    if (modalVC.view != nil) {
        [self setWebViewConstraintsInRelationWithView:modalVC.view];
    }
    
    if ([self.rootViewController respondsToSelector:@selector(presentViewController:animated:completion:)]) {
        // used if running >= iOS 6
        if (SYSTEM_VERSION_LESS_THAN(@"8.0")) {  // respect clear backgroundColor
            self.rootViewController.navigationController.modalPresentationStyle = UIModalPresentationCurrentContext;
        } else {
            modalVC.modalPresentationStyle = UIModalPresentationFullScreen;
        }
        // Capture the controller now: close() can clear modalVC (or a new expand can replace it) before this block runs,
        // and presenting nil or an already presented controller throws NSInvalidArgumentException.
        PNLiteMRAIDModalViewController *modalVCToPresent = modalVC;
        UIViewController *presenter = self.rootViewController;
        modalVCPresentRequested = isInterstitial;
        __weak typeof(self) weakSelf = self;
        dispatch_async(dispatch_get_main_queue(), ^{
            __strong typeof(weakSelf) strongSelf = weakSelf;
            if (!strongSelf || !modalVCToPresent || modalVCToPresent != strongSelf->modalVC || !presenter || presenter == modalVCToPresent ||
                modalVCToPresent.presentingViewController || modalVCToPresent.isBeingPresented) {
                [HyBidLogger debugLogFromClass:NSStringFromClass([HyBidMRAIDView class]) fromMethod:@"expandCreative:supportVerve:" withMessage:@"Skipping present: the ad was closed or is already presented."];
                return;
            }
            // UIKit refuses a present at once when the presenter already shows another controller (the app presented its
            // own screen first) or is not in a window. It can also hold a present until a running transition ends: that
            // present still lands, so a retry in the meantime must stay ignored.
            UIViewController *alreadyPresented = presenter.presentedViewController;
            BOOL presenterRefuses = (alreadyPresented && alreadyPresented != modalVCToPresent) || !presenter.viewIfLoaded.window;
            __block BOOL presented = NO;
            [presenter presentViewController:modalVCToPresent animated:NO completion:^{ presented = YES; }];
            if (presenterRefuses && !presented && !modalVCToPresent.presentingViewController && !modalVCToPresent.isBeingPresented &&
                modalVCToPresent == strongSelf->modalVC) {
                [HyBidLogger debugLogFromClass:NSStringFromClass([HyBidMRAIDView class]) fromMethod:@"expandCreative:supportVerve:" withMessage:@"The present was refused: a later show() can present the ad again."];
                strongSelf->modalVCPresentRequested = NO;
            }
        });
    } else {
        // Turn off the warning about using a deprecated method.
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
        [self.rootViewController presentModalViewController:modalVC animated:NO];
#pragma clang diagnostic pop
    }
    
    [self addMediationWatermarkView:modalVC.view];
    
    if (!isInterstitial) {
        [self addContentInfoViewToView:modalVC.view];
        state = PNLiteMRAIDStateExpanded;
        [self fireStateChangeEvent];
    }

    if (isInterstitial) {
        [self addContentInfoViewToView:modalVC.view ];
        [self determineUseCustomCloseBehaviourWith:self.nativeCloseButtonDelay showSkipOverlay:YES];
    }
    
    if (self.shouldHandleInterruptions) {
        [[HyBidInterruptionHandler shared] activateContext:HyBidAdContextMraidView with:self];
    }
    
    if(state == PNLiteMRAIDStateExpanded){
        [self determineUseCustomCloseBehaviourWith:self.nativeCloseButtonDelay showSkipOverlay:YES];
    }
    
    [self fireSizeChangeEvent];
    self.isViewable = YES;
    
    [self setAutoStoreKitViewTimer];
    [self setClickThroughTimer];
}

- (void)addSkipOverlay
{
    if (modalVC && modalVC.view ) {
        self.skipOverlay = [[HyBidSkipOverlay alloc] initWithSkipOffset:self->_skipOffset
                                                     withCountdownStyle:HyBidCountdownSimple
                                         withContentInfoPositionTopLeft:[self isContentInfoInTopLeftPosition]
                                               withShouldShowSkipButton:[self isValidToCreateCustomEndCardForAd:self.ad] ? YES : NO
                                                                     ad:self.ad];
        self.skipOverlay.touchSize = [self closeEventRegionTouchSize];
        [self.skipOverlay addSkipOverlayViewIn:modalVC.view delegate:self];
        if (hideCountdownForLandingPage) { [self.skipOverlay setHidden:YES]; }
        // The countdown turns into the X, so during an SKOverlay presentation it is not drawn and does nothing
        self.skipOverlay.inert = self.isSKOverlayPresentationInFlight;
    }
}

- (void)setWebViewConstraintsInRelationWithView:(UIView *)view
{
    [currentWebView setTranslatesAutoresizingMaskIntoConstraints:NO];
    
    if (@available(iOS 11.0, *)) {
        
        UILayoutGuide *safeArea = view.safeAreaLayoutGuide;
        [currentWebView.topAnchor constraintEqualToAnchor:safeArea.topAnchor].active = YES;
        [currentWebView.bottomAnchor constraintEqualToAnchor:safeArea.bottomAnchor].active = YES;
        [currentWebView.leadingAnchor constraintEqualToAnchor:safeArea.leadingAnchor].active = YES;
        [currentWebView.trailingAnchor constraintEqualToAnchor:safeArea.trailingAnchor].active = YES;
    } else {
        [currentWebView.topAnchor constraintEqualToAnchor:view.topAnchor].active = YES;
        [currentWebView.bottomAnchor constraintEqualToAnchor:view.bottomAnchor].active = YES;
        [currentWebView.leadingAnchor constraintEqualToAnchor:view.leadingAnchor].active = YES;
        [currentWebView.trailingAnchor constraintEqualToAnchor:view.trailingAnchor].active = YES;
    }

    [currentWebView layoutIfNeeded];
}

- (void)openBrowserForUserClick:(NSString *)urlString {
    if (![self openBrowserWithURLString:urlString]) {
        return;
    }
    [self clickThroughDestinationDidOpen];
}

- (void)notifyDelegateToNavigateToURL:(NSURL *)url {
    if ([self isCreativeClickIgnoredWhileCloseIsHeld]) { return; }
    if (![self.delegate respondsToSelector:@selector(mraidViewNavigate:withURL:)]) {
        return;
    }
    [self clickThroughDestinationDidOpen];
    [self.delegate mraidViewNavigate:self withURL:url];
}

- (void)open:(NSString *)urlString {
    if ([self isCreativeClickIgnoredWhileCloseIsHeld]) {
        startedFromTap = NO;
        return;
    }
    if(!bonafideTapObserved && PNLite_SUPPRESS_BANNER_AUTO_REDIRECT) {
        [HyBidLogger infoLogFromClass:NSStringFromClass([self class]) fromMethod:NSStringFromSelector(_cmd) withMessage:@"Suppressing an attempt to programmatically call mraid.open() when no UI touch event exists."];
        return;  // ignore programmatic touches (taps)
    }

    if (urlString == nil) {
        [HyBidLogger infoLogFromClass:NSStringFromClass([self class]) fromMethod:NSStringFromSelector(_cmd) withMessage:@"Ignoring an mraid.open() with a nil URL."];
        startedFromTap = NO;
        return;
    }
    urlString = [urlString stringByRemovingPercentEncoding] ?: urlString;

    if ([self shouldSuppressNavigationToURL:[NSURL URLWithString:urlString]]) {
        [HyBidLogger infoLogFromClass:NSStringFromClass([self class]) fromMethod:NSStringFromSelector(_cmd) withMessage:@"Suppressing navigation already handled by the click-through timer."];
        startedFromTap = NO;
        return;
    }

    if (!isEndcard) {
        urlFromMraidOpen = urlString;
        [self openBrowserForUserClick:urlString];
        return;
    }
    
    if (!self.creativeAutoStorekitEnabled && !startedFromTap) {
        [HyBidLogger infoLogFromClass:NSStringFromClass([self class]) fromMethod:NSStringFromSelector(_cmd) withMessage:@"Suppressing an attempt to auto click while feature is disabled"];
        return;
    }
    
    // Avoid opening multiple Store ViewControllers
    if ([HyBidSKAdNetworkViewController.shared isSKProductViewControllerPresented]) {
        [HyBidLogger infoLogFromClass:NSStringFromClass([self class]) fromMethod:NSStringFromSelector(_cmd) withMessage:@"Suppressing an attempt to manual/auto click when task is not finished yet"];
        // Same values as the request openAppStoreWithAppID: sends for this click
        [HyBidSKAdNetworkViewController.shared reportSuppressedClickWithAdFormat:isInterstitial ? HyBidReportingAdFormat.FULLSCREEN : HyBidReportingAdFormat.BANNER
                                                              isAutoStoreKitView:NO
                                                                              ad:self.ad];
        startedFromTap = NO;
        return;
    }

    // Deliberately keeps startedFromTap set: the redirector re-enters open: with the
    // resolved URL, and that second pass still needs to pass the auto-storekit gate above.
    if(tapObserved) {
        HyBidURLRedirector *redirector = [[HyBidURLRedirector alloc] init];
        redirector.delegate = self;
        HyBidSkAdNetworkModel* skanModel = nil;
        if (self.ad && [self.ad getSkAdNetworkModel]) {
            skanModel = [self.ad getSkAdNetworkModel];
        }
        [self clickThroughDestinationDidOpen];
        [redirector drillWithUrl:urlString skanModel:skanModel];
        
        // Report Endcard click (DEFAULT_ENDCARD_CLICK)
        if ([HyBidSDKConfig sharedConfig].reporting) {
            HyBidReportingEvent* reportingEvent = [[HyBidReportingEvent alloc]initWith:HyBidReportingEventType.DEFAULT_ENDCARD_CLICK adFormat:isInterstitial ? HyBidReportingAdFormat.FULLSCREEN : HyBidReportingAdFormat.REWARDED properties:nil];
            [[HyBid reportingManager] reportEventFor:reportingEvent];
        }
        
        [[HyBidVASTEventBeaconsManager shared] reportVASTEventWithType:HyBidReportingEventType.DEFAULT_ENDCARD_CLICK
                                                                    ad:self.ad];
        return;
    }

    [HyBidLogger debugLogFromClass:NSStringFromClass([self class]) fromMethod:NSStringFromSelector(_cmd) withMessage:[NSString stringWithFormat: @"JS callback %@ %@", NSStringFromSelector(_cmd), urlString]];

    if([urlString containsString:@"sms"]){
        if ([self.serviceDelegate respondsToSelector:@selector(mraidServiceSendSMSWithUrlString:)]) {
            [self clickThroughDestinationDidOpen];
            [self.serviceDelegate mraidServiceSendSMSWithUrlString:urlString];
        }
    } else if ([urlString containsString:@"tel"]) {
        if ([self.serviceDelegate respondsToSelector:@selector(mraidServiceCallNumberWithUrlString:)]) {
            [self clickThroughDestinationDidOpen];
            [self.serviceDelegate mraidServiceCallNumberWithUrlString:urlString];
        }
    } else if ([[urlString lowercaseString] containsString:@"apps.apple.com"]) {
        [HyBidLogger debugLogFromClass:NSStringFromClass([self class]) fromMethod:NSStringFromSelector(_cmd) withMessage:[NSString stringWithFormat: @"Trying to present StoreViewController with url: %@", urlString]];
        if ([self openAppStoreWithAppID:urlString]) {
            [self clickThroughDestinationDidOpen];
        }
    } else if (tapObserved || redirectorResolvedFromUserClick) {
        [self openBrowserForUserClick:urlString];
    }
    startedFromTap = NO;
}

- (void)clickThroughDestinationDidOpen {
    self.clickThroughDestinationOpened = YES;
    [self stopClickThroughTimer];
    [self removeClickThroughTouchObserver];
}

- (void)playVideo:(NSString *)urlString {
    if(!bonafideTapObserved && PNLite_SUPPRESS_BANNER_AUTO_REDIRECT) {
        [HyBidLogger infoLogFromClass:NSStringFromClass([self class]) fromMethod:NSStringFromSelector(_cmd) withMessage:@"Suppressing an attempt to programmatically call mraid.playVideo() when no UI touch event exists."];
        return;  // ignore programmatic touches (taps)
    }
    
    urlString = [urlString stringByRemovingPercentEncoding];
    [HyBidLogger debugLogFromClass:NSStringFromClass([self class]) fromMethod:NSStringFromSelector(_cmd) withMessage:[NSString stringWithFormat: @"JS callback %@ %@", NSStringFromSelector(_cmd), urlString]];
    if ([self.serviceDelegate respondsToSelector:@selector(mraidServicePlayVideoWithUrlString:)]) {
        [self.serviceDelegate mraidServicePlayVideoWithUrlString:urlString];
    }
}

- (void)sendSMS:(NSString *)urlString {
    if(!bonafideTapObserved && PNLite_SUPPRESS_BANNER_AUTO_REDIRECT) {
        [HyBidLogger infoLogFromClass:NSStringFromClass([self class]) fromMethod:NSStringFromSelector(_cmd) withMessage:@"Suppressing an attempt to programmatically call mraid.sendSMS() when no UI touch event exists."];
        return;  // ignore programmatic touches (taps)
    }
    
    urlString = [urlString stringByRemovingPercentEncoding];
    [HyBidLogger debugLogFromClass:NSStringFromClass([self class]) fromMethod:NSStringFromSelector(_cmd) withMessage:[NSString stringWithFormat: @"JS callback %@ %@", NSStringFromSelector(_cmd), urlString]];
    if ([self.serviceDelegate respondsToSelector:@selector(mraidServiceSendSMSWithUrlString:)]) {
        [self.serviceDelegate mraidServiceSendSMSWithUrlString:urlString];
    }
}

- (void)callNumber:(NSString *)urlString {
    if(!bonafideTapObserved && PNLite_SUPPRESS_BANNER_AUTO_REDIRECT) {
        [HyBidLogger infoLogFromClass:NSStringFromClass([self class]) fromMethod:NSStringFromSelector(_cmd) withMessage:@"Suppressing an attempt to programmatically call mraid.callNumber() when no UI touch event exists."];
        return;  // ignore programmatic touches (taps)
    }
    
    urlString = [urlString stringByRemovingPercentEncoding];
    [HyBidLogger debugLogFromClass:NSStringFromClass([self class]) fromMethod:NSStringFromSelector(_cmd) withMessage:[NSString stringWithFormat: @"JS callback %@ %@", NSStringFromSelector(_cmd), urlString]];
    if ([self.serviceDelegate respondsToSelector:@selector(mraidServiceCallNumberWithUrlString:)]) {
        [self.serviceDelegate mraidServiceCallNumberWithUrlString:urlString];
    }
}

- (void)resize {
    if(!bonafideTapObserved && PNLite_SUPPRESS_BANNER_AUTO_REDIRECT) {
        [HyBidLogger infoLogFromClass:NSStringFromClass([self class]) fromMethod:NSStringFromSelector(_cmd) withMessage:@"Suppressing an attempt to programmatically call mraid.resize when no UI touch event exists."];
        return;  // ignore programmatic touches (taps)
    }
    
    [HyBidLogger debugLogFromClass:NSStringFromClass([self class]) fromMethod:NSStringFromSelector(_cmd) withMessage:[NSString stringWithFormat: @"JS callback %@", NSStringFromSelector(_cmd)]];
    // If our delegate doesn't respond to the mraidViewShouldResizeToPosition:allowOffscreen: message,
    // then we can't do anything. We need help from the app here.
    if (![self.delegate respondsToSelector:@selector(mraidViewShouldResize:toPosition:allowOffscreen:)]) {
        [self fireErrorEventWithAction:@"resize" message:@"Resize is not supported by this container."];
        return;
    }
    
    CGRect resizeFrame = [self resizeFrameInRootView];

    if (![self.delegate mraidViewShouldResize:self toPosition:resizeFrame allowOffscreen:resizeProperties.allowOffscreen]) {
        [self fireErrorEventWithAction:@"resize" message:@"Resize was refused by the container."];
        return;
    }
    
    // resize here
    state = PNLiteMRAIDStateResized;
    [self fireStateChangeEvent];
    
    if (!resizeView) {
        resizeView = [[UIView alloc] initWithFrame:resizeFrame];
        [webView removeFromSuperview];
        [resizeView addSubview:webView];
        [self addMediationWatermarkView:resizeView];
        [self addContentInfoViewToView:webView];
        [self.rootViewController.view addSubview:resizeView];

        resizeLayoutObserver = [[HyBidMRAIDRootViewLayoutObserver alloc] initWithFrame:self.rootViewController.view.bounds];
        __weak typeof(self) weakSelf = self;
        resizeLayoutObserver.onLayout = ^{
            [weakSelf rootViewDidLayoutWhileResized];
        };
        [self.rootViewController.view insertSubview:resizeLayoutObserver belowSubview:resizeView];
    }
    
    resizeView.frame = resizeFrame;
    webView.frame = resizeView.bounds;
    [self showResizeCloseRegion];
    [self fireSizeChangeEvent];
    [self setWebViewConstraintsInRelationWithView:resizeView];
}

- (CGRect)resizeFrameInRootView {
    CGRect frame = CGRectMake(resizeProperties.offsetX, resizeProperties.offsetY, resizeProperties.width, resizeProperties.height);
    // The offset of the resize frame is relative to the origin of the default banner.
    CGPoint bannerOriginInRootView = [self.rootViewController.view convertPoint:CGPointZero fromView:self];
    frame.origin.x += bannerOriginInRootView.x;
    frame.origin.y += bannerOriginInRootView.y;
    // With allowOffscreen false MRAID wants the container to move the ad on screen, not refuse it.
    // The webview is pinned to the resize view's safe area, so the frame is moved inside the root view's
    // safe area; under the home indicator or status bar the creative would be cut while told its full size.
    // A frame bigger than that area can't be moved, so it is returned as is and the delegate decides.
    // This also runs on relayout, where setResizeViewPosition goes back to default if the frame no longer fits.
    UIView *rootView = self.rootViewController.view;
    CGRect area = UIEdgeInsetsInsetRect(rootView.bounds, rootView.safeAreaInsets);
    if (resizeProperties.allowOffscreen || CGRectGetWidth(frame) > CGRectGetWidth(area) || CGRectGetHeight(frame) > CGRectGetHeight(area)) {
        return frame;
    }
    frame.origin.x = MIN(MAX(CGRectGetMinX(frame), CGRectGetMinX(area)), CGRectGetMaxX(area) - CGRectGetWidth(frame));
    frame.origin.y = MIN(MAX(CGRectGetMinY(frame), CGRectGetMinY(area)), CGRectGetMaxY(area) - CGRectGetHeight(frame));
    return frame;
}

- (void)setOrientationProperties:(NSDictionary *)properties; {
    BOOL allowOrientationChange = [[properties valueForKey:@"allowOrientationChange"] boolValue];
    NSString *forceOrientation = [properties valueForKey:@"forceOrientation"];
    [HyBidLogger debugLogFromClass:NSStringFromClass([self class]) fromMethod:NSStringFromSelector(_cmd) withMessage:[NSString stringWithFormat: @"JS callback %@ %@ %@", NSStringFromSelector(_cmd), (allowOrientationChange ? @"YES" : @"NO"), forceOrientation]];
    orientationProperties.allowOrientationChange = allowOrientationChange;
    orientationProperties.forceOrientation = [PNLiteMRAIDOrientationProperties MRAIDForceOrientationFromString:forceOrientation];
    [modalVC forceToOrientation:orientationProperties];
}

- (void)setResizeProperties:(NSDictionary *)properties; {
    int width = [[properties valueForKey:@"width"] intValue];
    int height = [[properties valueForKey:@"height"] intValue];
    int offsetX = [[properties valueForKey:@"offsetX"] intValue];
    int offsetY = [[properties valueForKey:@"offsetY"] intValue];
    NSString *customClosePosition = [properties valueForKey:@"customClosePosition"];
    BOOL allowOffscreen = [[properties valueForKey:@"allowOffscreen"] boolValue];
    [HyBidLogger debugLogFromClass:NSStringFromClass([self class]) fromMethod:NSStringFromSelector(_cmd) withMessage:[NSString stringWithFormat: @"JS callback %@ %d %d %d %d %@ %@", NSStringFromSelector(_cmd), width, height, offsetX, offsetY, customClosePosition, (allowOffscreen ? @"YES" : @"NO")]];
    resizeProperties.width = width;
    resizeProperties.height = height;
    resizeProperties.offsetX = offsetX;
    resizeProperties.offsetY = offsetY;
    resizeProperties.customClosePosition = [PNLiteMRAIDResizeProperties MRAIDCustomClosePositionFromString:customClosePosition];
    resizeProperties.allowOffscreen = allowOffscreen;
}

- (void)storePicture:(NSString *)urlString {
    if(!bonafideTapObserved && PNLite_SUPPRESS_BANNER_AUTO_REDIRECT) {
        [HyBidLogger infoLogFromClass:NSStringFromClass([self class]) fromMethod:NSStringFromSelector(_cmd) withMessage:@"Suppressing an attempt to programmatically call mraid.storePicture when no UI touch event exists."];
        return;  // ignore programmatic touches (taps)
    }
    
    urlString=[urlString stringByRemovingPercentEncoding];
    [HyBidLogger debugLogFromClass:NSStringFromClass([self class]) fromMethod:NSStringFromSelector(_cmd) withMessage:[NSString stringWithFormat: @"JS callback %@ %@", NSStringFromSelector(_cmd), urlString]];
    
    if ([supportedFeatures containsObject:PNLiteMRAIDSupportsStorePicture]) {
        if ([self.serviceDelegate respondsToSelector:@selector(mraidServiceStorePictureWithUrlString:)]) {
            [self.serviceDelegate mraidServiceStorePictureWithUrlString:urlString];
        }
    } else {
        [HyBidLogger warningLogFromClass:NSStringFromClass([self class]) fromMethod:NSStringFromSelector(_cmd) withMessage:[NSString stringWithFormat:@"No PNLiteMRAIDSupportsStorePicture feature has been included"]];
    }
}

// DEPRECATED: useCustomClose is deprecated as from MRAID 3.0
- (void)useCustomClose:(NSString *)isCustomCloseString {
    if (self.landingpageBehaviour != HyBidLandingBehaviourTypeUnknown && landingPageFlowActive) { return; }
    BOOL isCustomClose = [isCustomCloseString boolValue];
    [HyBidLogger debugLogFromClass:NSStringFromClass([self class]) fromMethod:NSStringFromSelector(_cmd) withMessage:[NSString stringWithFormat: @"JS callback %@ %@", NSStringFromSelector(_cmd), (isCustomClose ? @"YES" : @"NO")]];
    useCustomClose = isCustomClose;
    obtainedUseCustomCloseValue = YES;
}

- (void)setcustomisation:(NSString *)text {
    if (!self.ad.landingPage) { return; }
    NSString *templateScript = [self convertBase64ToStringWith:text];
    if (!templateScript) { return; }
    self.landingPageTemplateScript = templateScript;
    landingPageFlowActive = YES;
    
    [self playLandingpageTimer];
    useCustomClose = NO;
    hideCountdownForLandingPage = YES;
    self.nativeCloseButtonDelay = [[HyBidSkipOffset alloc] initWithOffset:[[NSNumber alloc] initWithFloat:self.landingpageCloseDelay] isCustom:YES];
    self->_skipOffset = [[NSNumber numberWithFloat:self.landingpageCloseDelay] integerValue];
    [self determineUseCustomCloseBehaviourWith:self.nativeCloseButtonDelay showSkipOverlay:YES];
}

- (void)landingbehaviour:(NSString *)text {
    
    if (!self.ad.landingPage) { return; }
    NSString *templateLandingBehaviour = [self convertBase64ToStringWith:text];
    if (!templateLandingBehaviour) {
        self.landingpageBehaviour = HyBidLandingBehaviourTypeCountdown;
        return;
    }
    
    hideCountdownForLandingPage = YES;
    HyBidLandingBehaviourType behaviourType = [[[HyBidLandingBehaviour alloc] init] convertStringWithValue:templateLandingBehaviour];
    self.landingpageBehaviour = behaviourType;
    switch (behaviourType) {
        case HyBidLandingBehaviourTypeInstantCloseButton:
            useCustomClose = NO;
            obtainedUseCustomCloseValue = YES;
            [self invalidateCloseButtonOffsetTimer];
            [self pauseLandingpageTimer];
            break;
        case HyBidLandingBehaviourTypeCountdown: {
            useCustomClose = NO;
            obtainedUseCustomCloseValue = YES;
            self.landingpageCloseDelay = self.landingpageCloseDelay ? self.landingpageCloseDelay : landingPageSecondsToCloseAdDelay;
            self->_skipOffset = self.landingpageCloseDelay - self.landingpageTimeElapsed;
            self.landingpageTimeElapsed = 0;
            HyBidSkipOffset *remainingSkipOffset = [[HyBidSkipOffset alloc] initWithOffset:[[NSNumber alloc] initWithFloat:self->_skipOffset] isCustom:YES];
            [self invalidateCloseButtonOffsetTimer];
            [self determineUseCustomCloseBehaviourWith:remainingSkipOffset showSkipOverlay:YES];
            break;
        }
        case HyBidLandingBehaviourTypeNoCountdown:{
            useCustomClose = YES;
            obtainedUseCustomCloseValue = YES;
            break;
        }
        default:
            break;
    }
}

- (void)closedelay:(NSString *)text {
    if (!self.ad.landingPage || self.landingpageBehaviour == HyBidLandingBehaviourTypeInstantCloseButton) { return; }
    NSString *templateDelay = [self convertBase64ToStringWith:text];
    if (!templateDelay) { return; }
    
    hideCountdownForLandingPage = YES;
    NSNumberFormatter *numberFormatter = [[NSNumberFormatter alloc] init];
    NSNumber *milliseconds = [numberFormatter numberFromString:templateDelay];
    float delaySeconds = [milliseconds floatValue] / 1000;
    if (delaySeconds < 0.0) { return; }
    delaySeconds = delaySeconds <= landingPageSecondsToCloseAdDelay ? delaySeconds : landingPageSecondsToCloseAdDelay;
    self.landingpageCloseDelay = delaySeconds;
    
    float remaningSeconds = self.landingpageCloseDelay - self.landingpageTimeElapsed;
    self.landingpageTimeElapsed = 0;
    if (self.landingpageBehaviour == HyBidLandingBehaviourTypeCountdown) {
        self->_skipOffset = [[NSNumber numberWithFloat:remaningSeconds] integerValue];
    } else {
        self.nativeCloseButtonDelay = [[HyBidSkipOffset alloc] initWithOffset:[[NSNumber alloc] initWithFloat:remaningSeconds] isCustom:YES];
        self.closeButtonTimeElapsed = 0;
        closeTimerStarted = NO;
    }
    [self invalidateCloseButtonOffsetTimer];
    [self.skipOverlay removeFromSuperview];
    self.skipOverlay = nil;
    [self determineUseCustomCloseBehaviourWith:self.nativeCloseButtonDelay showSkipOverlay:YES];
}

- (void)setFinalPage {
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 1 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
        switch (self.landingpageBehaviour) {
            case HyBidLandingBehaviourTypeInstantCloseButton:
                [self showCloseButtonForLandingPage];
                break;
            case HyBidLandingBehaviourTypeCountdown:{
                float remaningSeconds = self.landingpageCloseDelay - self.landingpageTimeElapsed;
                self.landingpageTimeElapsed = 0;
                self->_skipOffset = [[NSNumber numberWithFloat:remaningSeconds] integerValue];
                [self invalidateCloseButtonOffsetTimer];
                [self.skipOverlay removeFromSuperview];
                self.skipOverlay = nil;
                hideCountdownForLandingPage = NO;
                [self determineUseCustomCloseBehaviourWith:self.nativeCloseButtonDelay showSkipOverlay:YES];
                break;
            }
            default:
                break;
        }
    });
}

// The Verve expandable page replaces the creative, so its own close is gone and the host must supply one (MRAID 3.0 §5.8).
// A rewarded ad keeps the rest of its skip countdown, the page neither restarts nor skips it. A close already on screen stays.
// The overlay stays even after its countdown has ended (remaining time -1), it then shows the skip or close button, not a plain X.
// With useCustomClose the timer that runs is the native close delay (15 s by default), not the rewarded skip offset, so the
// page keeps the rest of that one. A Verve tap never makes the user wait longer than the plain ad.
- (void)showCloseButtonForVervePage {
    BOOL nativeCloseDelayRuns = useCustomClose;
    useCustomClose = NO;
    obtainedUseCustomCloseValue = YES;
    // A landing-page ad hides its countdown, the Verve page shows it.
    hideCountdownForLandingPage = NO;
    if (self.isRewarded && closeButton.superview == nil) {
        if (self.skipOverlay.superview != nil) {
            [self.skipOverlay setHidden:NO];
            return;
        }
        NSInteger delayInForce = self->_skipOffset;
        if (closeTimerStarted) {
            delayInForce = closeTimerDelay;
        } else if (nativeCloseDelayRuns) {
            // The show() close setup hasn't started the native close timer yet.
            delayInForce = [self.nativeCloseButtonDelay.offset integerValue];
        }
        // The close timer adds whole seconds, so the cast drops nothing.
        NSInteger remainingSeconds = delayInForce - (NSInteger)self.closeButtonTimeElapsed;
        if (remainingSeconds > 0) {
            // useCustomClose took the countdown off the screen, the rest of it runs on the page.
            [self invalidateCloseButtonOffsetTimer];
            self->_skipOffset = remainingSeconds;
            self.skipOverlay = nil;
            [self addSkipOverlay];
            return;
        }
    }
    // The show() close setup can still be waiting for the useCustomClose value, it would put a countdown over this X.
    adNeedsSkipOverlay = NO;
    [self invalidateCloseButtonOffsetTimer];
    [self addCloseEventRegion];
}

- (void)showCloseButtonForLandingPage {
    if (!self.ad.landingPage) { return; }
    self.nativeCloseButtonDelay = [[HyBidSkipOffset alloc] initWithOffset:[[NSNumber alloc] initWithInt:0] isCustom:YES];
    [self determineUseCustomCloseBehaviourWith:self.nativeCloseButtonDelay showSkipOverlay:NO];
}

- (NSString *)convertBase64ToStringWith:(NSString *)text {
    if (text == nil || text.length == 0 || [text isEqualToString:@""]) { return nil; }
    NSData *data = [[NSData alloc] initWithBase64EncodedString:text options:0];
    if(data == nil) { return nil; }
    
    NSString *stringData = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
    if(stringData == nil || stringData.length == 0 || [stringData isEqualToString:@""]){ return nil; }
    
    return stringData;
}

- (void)playLandingpageTimer {
    if (!self.landingpageTimer) {
        self.landingpageTimer = [NSTimer scheduledTimerWithTimeInterval: 1 repeats:YES block:^(NSTimer * _Nonnull timer) {
            self.landingpageTimeElapsed += 1;
        }];
    }
}

- (void)pauseLandingpageTimer {
    if (self.landingpageTimer && [self.landingpageTimer isValid]) {
        [self.landingpageTimer invalidate];
        self.landingpageTimer = nil;
    }
}

- (void)setRedirectionUrl:(NSString *)text {
    if ([self hasValidSkanObject] || self.clickThrough) { return; }
    NSString *urlString = [self convertBase64ToStringWith:text];
    if (!urlString || urlString.length == 0) { return; }
    NSURL *url = [[NSURL alloc] initWithString:urlString];
    if (!url || isSkipTimerCompleted) { return; }
    self.clickThrough = url;
    if ([self isValidToCreateCustomEndCardForAd:self.ad]) {
        // Show the skip button only when a valid custom end card is created.
        // This ensures the skip button is displayed appropriately during the redirection flow.
        [self.skipOverlay setShouldShowSkipButton: YES];
    }
}

#pragma mark - JavaScript --> native support helpers

// These methods are helper methods for the ones above.
- (void)addContentInfoViewToView:(UIView *)view {
    
    if (!view || !contentInfoView) { return; }
    
    if (!contentInfoViewContainer) {
        contentInfoViewContainer = [[UIView alloc] init];
        [contentInfoViewContainer setIsAccessibilityElement:NO];
        contentInfoView.delegate = self;
    }
    
    [view addSubview:contentInfoViewContainer];
    [contentInfoViewContainer addSubview:contentInfoView];
    
    [[HyBidViewabilityWebAdSession sharedInstance] addFriendlyObstruction:contentInfoViewContainer toOMIDAdSession:adSession withReason:@"This view is related to Content Info" isInterstitial:isInterstitial];
    
    contentInfoViewContainer.translatesAutoresizingMaskIntoConstraints = NO;
    NSMutableArray<NSLayoutConstraint *> *constraints = [NSMutableArray arrayWithObjects:
        [NSLayoutConstraint constraintWithItem:contentInfoViewContainer attribute:NSLayoutAttributeWidth relatedBy:NSLayoutRelationEqual toItem:nil attribute:NSLayoutAttributeNotAnAttribute multiplier:1.f constant:kContentInfoViewWidth],
        [NSLayoutConstraint constraintWithItem:contentInfoViewContainer attribute:NSLayoutAttributeHeight relatedBy:NSLayoutRelationEqual toItem:nil attribute:NSLayoutAttributeNotAnAttribute multiplier:1.f constant:kContentInfoViewHeight], nil];
    
    if (@available(iOS 11.0, *)) {
        contentInfoView.verticalPosition == HyBidContentInfoVerticalPositionTop ?
        [constraints addObject:[NSLayoutConstraint constraintWithItem:contentInfoViewContainer attribute:NSLayoutAttributeTop relatedBy:NSLayoutRelationEqual toItem:view.safeAreaLayoutGuide attribute:NSLayoutAttributeTop multiplier:1.f constant:0.f]] :
        [constraints addObject:[NSLayoutConstraint constraintWithItem:contentInfoViewContainer attribute:NSLayoutAttributeBottom relatedBy:NSLayoutRelationEqual toItem:view.safeAreaLayoutGuide attribute:NSLayoutAttributeBottom multiplier:1.f constant:0.f]];
        
        contentInfoView.horizontalPosition == HyBidContentInfoHorizontalPositionLeft ?
        [constraints addObject:[NSLayoutConstraint constraintWithItem:contentInfoViewContainer attribute:NSLayoutAttributeLeading relatedBy:NSLayoutRelationEqual toItem:view.safeAreaLayoutGuide attribute:NSLayoutAttributeLeading multiplier:1.f constant:0.f]] :
        [constraints addObject:[NSLayoutConstraint constraintWithItem:contentInfoViewContainer attribute:NSLayoutAttributeTrailing relatedBy:NSLayoutRelationEqual toItem:view.safeAreaLayoutGuide attribute:NSLayoutAttributeTrailing multiplier:1.f constant:0.f]];
    } else {
        contentInfoView.verticalPosition == HyBidContentInfoVerticalPositionTop ?
        [constraints addObject:[NSLayoutConstraint constraintWithItem:contentInfoViewContainer attribute:NSLayoutAttributeTop relatedBy:NSLayoutRelationEqual toItem:view attribute:NSLayoutAttributeTop multiplier:1.f constant:0.f]] :
        [constraints addObject:[NSLayoutConstraint constraintWithItem:contentInfoViewContainer attribute:NSLayoutAttributeBottom relatedBy:NSLayoutRelationEqual toItem:view attribute:NSLayoutAttributeBottom multiplier:1.f constant:0.f]];

        contentInfoView.horizontalPosition == HyBidContentInfoHorizontalPositionLeft ?
        [constraints addObject:[NSLayoutConstraint constraintWithItem:contentInfoViewContainer attribute:NSLayoutAttributeLeading relatedBy:NSLayoutRelationEqual toItem:view attribute:NSLayoutAttributeLeading multiplier:1.f constant:0.f]] :
        [constraints addObject:[NSLayoutConstraint constraintWithItem:contentInfoViewContainer attribute:NSLayoutAttributeTrailing relatedBy:NSLayoutRelationEqual toItem:view attribute:NSLayoutAttributeTrailing multiplier:1.f constant:0.f]];
    }
    [NSLayoutConstraint activateConstraints:constraints];
}

- (void)addCloseEventRegion {
    for (UIView *view in modalVC.view.subviews) {
        if ([view tag] == HYBID_MRAID_CLOSE_BUTTON_TAG) {
            return;
        }
    }
    
    [self removeView:self.skipOverlay];
    
    if(modalVC.view){
        closeButton = [[HyBidCloseButton alloc] initWithRootView:modalVC.view action:@selector(close) target:self ad:self.ad];
        closeButton.touchSize = [self closeEventRegionTouchSize];
        [closeButton setTag:HYBID_MRAID_CLOSE_BUTTON_TAG];
        closeButton.inert = self.isSKOverlayPresentationInFlight;
    }
}

- (NSNumber *)closeEventRegionTouchSize {
    return isInterstitial ? nil : @(kMRAIDCloseEventRegionSize);
}

- (BOOL)isContentInfoInTopLeftPosition {
    BOOL isLeftPosition = contentInfoView.horizontalPosition == HyBidContentInfoHorizontalPositionLeft ? YES : NO;
    BOOL isTopPosition = contentInfoView.verticalPosition == HyBidContentInfoVerticalPositionTop ? YES : NO;
    
    return isLeftPosition && isTopPosition ? YES : NO;
}

- (void)setCloseButtonPosition:(UIView *) closeButtonView {
    
    BOOL isCloseViewShown = [modalVC.view.subviews containsObject:closeButtonView];
    
    if(!isCloseViewShown){ return; }
    
    closeButtonView.translatesAutoresizingMaskIntoConstraints = NO;
    
    [closeButtonView.superview.constraints enumerateObjectsUsingBlock:^(id obj, NSUInteger idx, BOOL *stop) {
        NSLayoutConstraint *constraint = (NSLayoutConstraint *)obj;
        if (constraint.firstItem == closeButtonView || constraint.secondItem == closeButtonView) {
            [closeButtonView.superview removeConstraint:constraint];
        }
    }];
    
    [closeButtonView removeConstraints:closeButtonView.constraints];
    
    NSMutableArray<NSLayoutConstraint *> *constraints = [NSMutableArray arrayWithObjects:
                                                         [NSLayoutConstraint constraintWithItem:closeButtonView attribute:NSLayoutAttributeWidth relatedBy:NSLayoutRelationEqual toItem:nil attribute:NSLayoutAttributeNotAnAttribute multiplier:1.f constant:buttonSize.width],
                                                         [NSLayoutConstraint constraintWithItem:closeButtonView attribute:NSLayoutAttributeHeight relatedBy:NSLayoutRelationEqual toItem:nil attribute:NSLayoutAttributeNotAnAttribute multiplier:1.f constant:buttonSize.height], nil];
    
    if([self isContentInfoInTopLeftPosition]){
        if (modalVC != nil) {
            if (@available(iOS 11.0, *)) {
                [constraints addObjectsFromArray: @[
                    [NSLayoutConstraint constraintWithItem:closeButtonView attribute:NSLayoutAttributeTop relatedBy:NSLayoutRelationEqual toItem:modalVC.view.safeAreaLayoutGuide attribute:NSLayoutAttributeTop multiplier:1.f constant:0.f],
                    [NSLayoutConstraint constraintWithItem:closeButtonView attribute:NSLayoutAttributeTrailing relatedBy:NSLayoutRelationEqual toItem:modalVC.view.safeAreaLayoutGuide attribute:NSLayoutAttributeTrailing multiplier:1.f constant:0.f]
                ]];
            } else {
                [constraints addObjectsFromArray: @[
                    [NSLayoutConstraint constraintWithItem:closeButtonView attribute:NSLayoutAttributeTop relatedBy:NSLayoutRelationEqual toItem:modalVC.view attribute:NSLayoutAttributeTop multiplier:1.f constant:0.f],
                    [NSLayoutConstraint constraintWithItem:closeButtonView attribute:NSLayoutAttributeTrailing relatedBy:NSLayoutRelationEqual toItem:modalVC.view attribute:NSLayoutAttributeTrailing multiplier:1.f constant:0.f]]];
            }
        }
    } else {
        if (modalVC != nil) {
            if (@available(iOS 11.0, *)) {
                [constraints addObjectsFromArray: @[
                    [NSLayoutConstraint constraintWithItem:closeButtonView attribute:NSLayoutAttributeTop relatedBy:NSLayoutRelationEqual toItem:modalVC.view.safeAreaLayoutGuide attribute:NSLayoutAttributeTop multiplier:1.f constant:0.f],
                    [NSLayoutConstraint constraintWithItem:closeButtonView attribute:NSLayoutAttributeLeading relatedBy:NSLayoutRelationEqual toItem:modalVC.view.safeAreaLayoutGuide attribute:NSLayoutAttributeLeading multiplier:1.f constant:0.f]
                ]];
            } else {
                [constraints addObjectsFromArray: @[
                    [NSLayoutConstraint constraintWithItem:closeButtonView attribute:NSLayoutAttributeTop relatedBy:NSLayoutRelationEqual toItem:modalVC.view attribute:NSLayoutAttributeTop multiplier:1.f constant:0.f],
                    [NSLayoutConstraint constraintWithItem:closeButtonView attribute:NSLayoutAttributeLeading relatedBy:NSLayoutRelationEqual toItem:modalVC.view attribute:NSLayoutAttributeLeading multiplier:1.f constant:0.f]]];
            }
        }
    }
    [NSLayoutConstraint activateConstraints: constraints];
}

- (void)showResizeCloseRegion {
    if (!resizeCloseRegion) {
        resizeCloseRegion = [UIButton buttonWithType:UIButtonTypeCustom];
        resizeCloseRegion.frame = CGRectMake(0, 0, kMRAIDCloseEventRegionSize, kMRAIDCloseEventRegionSize);
        resizeCloseRegion.backgroundColor = [UIColor clearColor];
        [resizeCloseRegion addTarget:self action:@selector(closeFromResize) forControlEvents:UIControlEventTouchUpInside];
        [resizeView addSubview:resizeCloseRegion];
    }
    
    // align appropriately
    int x;
    int y;
    UIViewAutoresizing autoresizingMask = UIViewAutoresizingNone;
    
    switch (resizeProperties.customClosePosition) {
        case PNLiteMRAIDCustomClosePositionTopLeft:
        case PNLiteMRAIDCustomClosePositionBottomLeft:
            x = 0;
            break;
        case PNLiteMRAIDCustomClosePositionTopCenter:
        case PNLiteMRAIDCustomClosePositionCenter:
        case PNLiteMRAIDCustomClosePositionBottomCenter:
            x = (CGRectGetWidth(resizeView.frame) - CGRectGetWidth(resizeCloseRegion.frame)) / 2;
            autoresizingMask = UIViewAutoresizingFlexibleLeftMargin | UIViewAutoresizingFlexibleRightMargin;
            break;
        case PNLiteMRAIDCustomClosePositionTopRight:
        case PNLiteMRAIDCustomClosePositionBottomRight:
            x = CGRectGetWidth(resizeView.frame) - CGRectGetWidth(resizeCloseRegion.frame);
            autoresizingMask = UIViewAutoresizingFlexibleLeftMargin;
            break;
    }
    
    switch (resizeProperties.customClosePosition) {
        case PNLiteMRAIDCustomClosePositionTopLeft:
        case PNLiteMRAIDCustomClosePositionTopCenter:
        case PNLiteMRAIDCustomClosePositionTopRight:
            y = 0;
            break;
        case PNLiteMRAIDCustomClosePositionCenter:
            y = (CGRectGetHeight(resizeView.frame) - CGRectGetHeight(resizeCloseRegion.frame)) / 2;
            autoresizingMask |= UIViewAutoresizingFlexibleTopMargin | UIViewAutoresizingFlexibleBottomMargin;
            break;
        case PNLiteMRAIDCustomClosePositionBottomLeft:
        case PNLiteMRAIDCustomClosePositionBottomCenter:
        case PNLiteMRAIDCustomClosePositionBottomRight:
            y = CGRectGetHeight(resizeView.frame) - CGRectGetHeight(resizeCloseRegion.frame);
            autoresizingMask |= UIViewAutoresizingFlexibleTopMargin;
            break;
    }
    
    CGRect resizeCloseRegionFrame = resizeCloseRegion.frame;
    resizeCloseRegionFrame.origin = CGPointMake(x, y);
    resizeCloseRegion.frame = resizeCloseRegionFrame;
    resizeCloseRegion.autoresizingMask = autoresizingMask;
}

- (void)removeResizeCloseRegion {
    if (resizeCloseRegion) {
        [resizeCloseRegion removeFromSuperview];
        resizeCloseRegion = nil;
    }
}

- (void)removeResizeView {
    [self removeResizeCloseRegion];
    [resizeView removeFromSuperview];
    resizeView = nil;
    [resizeLayoutObserver removeFromSuperview];
    resizeLayoutObserver = nil;
}

- (void)removeView: (UIView*) view {
    if(view){
        [view removeFromSuperview];
        view = nil;
    }
}

- (void)invalidateCloseButtonOffsetTimer
{
    if([self.closeButtonOffsetTimer isValid]){
        [self.closeButtonOffsetTimer invalidate];
    }
    self.closeButtonOffsetTimer = nil;
}

- (void)setResizeViewPosition {
    [HyBidLogger debugLogFromClass:NSStringFromClass([self class]) fromMethod:NSStringFromSelector(_cmd) withMessage:[NSString stringWithFormat: @"%@", NSStringFromSelector(_cmd)]];
    CGRect oldResizeFrame = resizeView.frame;
    CGRect newResizeFrame = [self resizeFrameInRootView];
    // After a rotation the frame may no longer fit. With allowOffscreen false the ad and its close region
    // would end up off screen, so the delegate is asked again and a refused frame goes back to default.
    if ([self.delegate respondsToSelector:@selector(mraidViewShouldResize:toPosition:allowOffscreen:)] &&
        ![self.delegate mraidViewShouldResize:self toPosition:newResizeFrame allowOffscreen:resizeProperties.allowOffscreen]) {
        [self restoreDefaultFromResize];
        [self fireErrorEventWithAction:@"resize" message:@"Resize was refused by the container."];
        return;
    }
    if (!CGRectEqualToRect(oldResizeFrame, newResizeFrame)) {
        resizeView.frame = newResizeFrame;
    }
}

- (void)rootViewDidLayoutWhileResized {
    if (state != PNLiteMRAIDStateResized) {
        return;
    }
    [self setMaxSize];
    [self setResizeViewPosition];
    // A refused frame has already gone back to default and fired its own events.
    if (state == PNLiteMRAIDStateResized) {
        [self fireSizeChangeEvent];
    }
}

- (void)determineUseCustomCloseBehaviourWith:(HyBidSkipOffset*) closeButtonDelay showSkipOverlay:(BOOL) showSkipOverlay {
    adNeedsSkipOverlay = showSkipOverlay;
    //adding delay (0.5) to wait for get useCustomClose value
    CGFloat delay = obtainedUseCustomCloseValue ? 0.0 : secondsToWaitForCustomCloseValue;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, delay * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
        if (landingPageFlowActive && [self.closeButtonOffsetTimer isValid]) { return; }
        
        if(useCustomClose){
            [self removeView:self.skipOverlay];
            [self invalidateCloseButtonOffsetTimer];
            [self removeView:closeButton];
            if(closeButtonDelay){
                [self startCloseButtonTimerWith:closeButtonDelay];
            }
        } else {
            if(adNeedsSkipOverlay){
                if(!self.skipOverlay){
                    [self addSkipOverlay];
                }
            } else {
                [self addCloseEventRegion];
            }
        }
    });
}

- (void)startCloseButtonTimerWith:(HyBidSkipOffset*) closeButtonDelay
{
    [self removeView:self.skipOverlay];
    for (UIView *view in modalVC.view.subviews) {
        if ([view tag] == HYBID_MRAID_CLOSE_BUTTON_TAG) {
            [view removeFromSuperview];
        }
    }
    
    closeTimerStarted = YES;
    closeTimerDelay = [closeButtonDelay.offset integerValue];
    if(([closeButtonDelay.offset intValue] - self.closeButtonTimeElapsed) <= 0){
        [self addCloseEventRegion];
        return;
    }
    
    if(![self.closeButtonOffsetTimer isValid]){
        self.closeButtonOffsetTimer = [NSTimer scheduledTimerWithTimeInterval: 1 repeats:YES block:^(NSTimer * _Nonnull timer) {
            self.closeButtonTimeElapsed += 1;
            NSInteger remaningCloseButtonDelayTime = [closeButtonDelay.offset intValue] - self.closeButtonTimeElapsed;
            if(remaningCloseButtonDelayTime <= 0){
                [self addCloseEventRegion];
                [self invalidateCloseButtonOffsetTimer];
            }
        }];
    }
}

// Configuration-only check: the end card may still not present if no click-through/SKAN
// object ever arrives (see isValidToCreateCustomEndCardForAd:). The click-through timer
// deliberately arms on this weaker predicate because clickThrough can be delivered late
// via setRedirectionUrl:, after expandCreative: has already run.
- (BOOL)isCustomEndCardConfiguredForAd:(HyBidAd *)ad {
    if (!isInterstitial ||
        ad.customEndcardEnabled == nil ||
        ad.customEndcardEnabled.boolValue != YES ||
        ad.customEndCardData == nil ||
        ad.customEndCardData.length == 0 ||
        ad.landingPage == YES ||
        landingPageFlowActive == YES) {
        return NO;
    }
    return YES;
}

- (BOOL)isValidToCreateCustomEndCardForAd:(HyBidAd *)ad {
    BOOL hasValidClickThrough = ((self.clickThrough != nil) || [self hasValidSkanObject]);
    return [self isCustomEndCardConfiguredForAd:ad] && hasValidClickThrough;
}

#pragma mark - native -->  JavaScript support

- (void)injectJavaScript:(NSString *)js {
    [currentWebView evaluateJavaScript:js completionHandler:^(id result, NSError *error) {}];
}

// convenience methods
- (void)fireErrorEventWithAction:(NSString *)action message:(NSString *)message {
    [self injectJavaScript:[NSString stringWithFormat:@"mraid.fireErrorEvent('%@','%@');", message, action]];
}

- (void)fireReadyEvent {
    [self injectJavaScript:@"mraid.fireReadyEvent()"];
}

- (void)fireSizeChangeEvent {
    @synchronized(self) {
        int x;
        int y;
        int width;
        int height;
        if (state == PNLiteMRAIDStateExpanded || isInterstitial) {
            x = (int)currentWebView.frame.origin.x;
            y = (int)currentWebView.frame.origin.y;
            width = (int)currentWebView.frame.size.width;
            height = (int)currentWebView.frame.size.height;
        } else if (state == PNLiteMRAIDStateResized) {
            x = (int)resizeView.frame.origin.x;
            y = (int)resizeView.frame.origin.y;
            width = (int)resizeView.frame.size.width;
            height = (int)resizeView.frame.size.height;
        } else {
            // Per the MRAID spec, the current or default position is relative to the rectangle defined by the getMaxSize method,
            // that is, the largest size that the ad can resize to.
            CGPoint originInRootView = [self.rootViewController.view convertPoint:CGPointZero fromView:self];
            x = originInRootView.x;
            y = originInRootView.y;
            width = (int)self.frame.size.width;
            height = (int)self.frame.size.height;
        }
        
        UIInterfaceOrientation interfaceOrientation = [UIApplication sharedApplication].statusBarOrientation;
        BOOL isLandscape = UIInterfaceOrientationIsLandscape(interfaceOrientation);
        BOOL adjustOrientationForIOS8 = isInterstitial &&  isLandscape && !SYSTEM_VERSION_LESS_THAN(@"8.0");
        [self injectJavaScript:[NSString stringWithFormat:@"mraid.setCurrentPosition(%d,%d,%d,%d);", x, y, adjustOrientationForIOS8?height:width, adjustOrientationForIOS8?width:height]];
    }
}

- (void)fireStateChangeEvent {
    @synchronized(self) {
        NSArray *stateNames = @[
                                @"loading",
                                @"default",
                                @"expanded",
                                @"resized",
                                @"hidden",
                                ];
        
        NSString *stateName = stateNames[state];
        [self injectJavaScript:[NSString stringWithFormat:@"mraid.fireStateChangeEvent('%@');", stateName]];
    }
}

- (void)fireViewableChangeEvent {
    [self injectJavaScript:[NSString stringWithFormat:@"mraid.fireViewableChangeEvent(%@);", (self.isViewable ? @"true" : @"false")]];
    [self fireExposureChange];
}

- (void)fireExposureChange {
    
    CGFloat updatedExposedPercentage = [self exposedPercent];
    CGRect updatedVisibleRectangle = [self visibleRect];
    
    // Send exposureChange Event only when there is an update from the previous.
    if(exposedPercentage != updatedExposedPercentage || !CGRectEqualToRect(visibleRect,updatedVisibleRectangle)) {
        exposedPercentage = updatedExposedPercentage;
        visibleRect = updatedVisibleRectangle;
        
        NSString* jsonExposureChange = @"";
        if (exposedPercentage <= 0) {
            // If exposure percentage is 0 then send visibleRectangle as null.
            exposedPercentage = 0;
            jsonExposureChange = [NSString stringWithFormat:@"null"];
        } else {
            int offsetX = (visibleRect.origin.x > 0) ? floorf(visibleRect.origin.x) : ceilf(visibleRect.origin.x);
            int offsetY = (visibleRect.origin.y > 0) ? floorf(visibleRect.origin.y) : ceilf(visibleRect.origin.y);
            int width = floorf(visibleRect.size.width);
            int height = floorf(visibleRect.size.height);
            
            jsonExposureChange = [NSString stringWithFormat:@"{\"x\":%i,\"y\":%i,\"width\":%i,\"height\":%i}",offsetX,offsetY,width,height];
        }

        [self injectJavaScript:[NSString stringWithFormat:@"mraid.fireExposureChangeEvent(%0.1f,%@,null);", exposedPercentage, jsonExposureChange]];
    }
}

- (void)fireAudioVolumeChangeEvent {
    [self injectJavaScript:[NSString stringWithFormat:@"mraid.fireAudioVolumeChangeEvent(%@);", [HyBidSettings sharedInstance].audioVolumePercentage]];
}

- (void)setDefaultPosition {
    if (isInterstitial) {
        // For interstitials, we define defaultPosition to be the same as screen size, so set the value there.
        return;
    }
    
    // getDefault position from the parent frame if we are not directly added to the rootview
    if(self.superview != self.rootViewController.view) {
        [self injectJavaScript:[NSString stringWithFormat:@"mraid.setDefaultPosition(%f,%f,%f,%f);", self.superview.frame.origin.x, self.superview.frame.origin.y, self.superview.frame.size.width, self.superview.frame.size.height]];
    } else {
        [self injectJavaScript:[NSString stringWithFormat:@"mraid.setDefaultPosition(%f,%f,%f,%f);", self.frame.origin.x, self.frame.origin.y, self.frame.size.width, self.frame.size.height]];
    }
}

- (void)setMaxSize {
    if (isInterstitial) {
        // For interstitials, we define maxSize to be the same as screen size, so set the value there.
        return;
    }
    CGSize maxSize = self.rootViewController.view.bounds.size;
    if (!CGSizeEqualToSize(maxSize, previousMaxSize)) {
        [self injectJavaScript:[NSString stringWithFormat:@"mraid.setMaxSize(%d,%d);",
                                (int)maxSize.width,
                                (int)maxSize.height]];
        previousMaxSize = CGSizeMake(maxSize.width, maxSize.height);
    }
}


- (void)setScreenSize {
    CGSize screenSize = self.bounds.size;

    UIWindow *win = self.window ?: UIApplication.sharedApplication.keyWindow ?: UIApplication.sharedApplication.windows.firstObject;
    CGFloat topInset = 0, bottomInset = 0;
    if (@available(iOS 11.0, *)) {
        topInset = win.safeAreaInsets.top;
        bottomInset = win.safeAreaInsets.bottom;
    }

    // Height that matches visualViewport.height
    CGFloat usableH = screenSize.height - topInset - bottomInset;

    if (!CGSizeEqualToSize(CGSizeMake(screenSize.width, usableH), previousScreenSize)) {
        [self injectJavaScript:[NSString stringWithFormat:@"mraid.setScreenSize(%d,%d);",
                                (int)screenSize.width, (int)usableH]];
        previousScreenSize = CGSizeMake(screenSize.width, usableH);

        if (isInterstitial) {
            [self injectJavaScript:[NSString stringWithFormat:@"mraid.setMaxSize(%d,%d);",(int)screenSize.width,(int)usableH]];
            [self injectJavaScript:[NSString stringWithFormat:@"mraid.setDefaultPosition(0,0,%d,%d);",(int)screenSize.width,(int)usableH]];
        }
    }
}

- (void)setSupports:(NSArray *)currentFeatures {
    for (id aFeature in mraidFeatures) {
        [self injectJavaScript:[NSString stringWithFormat:@"mraid.setSupports('%@',%@);", aFeature,[currentFeatures containsObject:aFeature]?@"true":@"false"]];
    }
}

-(void)setLocation {
    if ([HyBidLocationConfig sharedConfig].locationTrackingEnabled) {
        CLLocation* location = [HyBidSettings sharedInstance].location;
        if (location) {
            double roundedLatitude = [HyBidLocationHelper roundedCoordinate:location.coordinate.latitude];
            double roundedLongitude = [HyBidLocationHelper roundedCoordinate:location.coordinate.longitude];
            
            NSArray *objects = [[NSArray alloc] initWithObjects:
                                [NSNumber numberWithDouble:roundedLatitude],
                                [NSNumber numberWithDouble:roundedLongitude],
                                [NSNumber numberWithInt:1],
                                [NSNumber numberWithDouble:[location horizontalAccuracy]],
                                [NSNumber numberWithDouble:[[NSDate date] timeIntervalSinceDate:location.timestamp]], nil];
            NSArray *keys = [[NSArray alloc] initWithObjects:@"lat", @"lon", @"type", @"accuracy", @"lastfix", nil];
            NSDictionary *dictionary = [NSDictionary dictionaryWithObjects:objects forKeys:keys];
            NSError *error;
            NSData *jsonData = [NSJSONSerialization dataWithJSONObject:dictionary options:NSJSONWritingPrettyPrinted error:&error];
            if (!error) {
                NSString *jsonString = [[NSString alloc] initWithData:jsonData encoding:NSUTF8StringEncoding];
                [self injectJavaScript:[NSString stringWithFormat:@"mraid.setLocation(%@);", jsonString]];
            } else {
                [HyBidLogger errorLogFromClass:NSStringFromClass([self class]) fromMethod:NSStringFromSelector(_cmd) withMessage:@"Error creating the JSON location object."];
                [self injectJavaScript:@"mraid.setLocation(-1);"];
            }
        } else {
            [self injectJavaScript:@"mraid.setLocation(-1);"];
        }
    } else {
        [HyBidLogger debugLogFromClass:NSStringFromClass([self class]) fromMethod:NSStringFromSelector(_cmd) withMessage:@"Location tracking is not enabled."];
        [self injectJavaScript:@"mraid.setLocation(-1);"];
    }
}

#pragma mark - WKNavigationDelegate

- (void)webView:(WKWebView *)webView didCommitNavigation:(WKNavigation *)navigation {
    [HyBidLogger debugLogFromClass:NSStringFromClass([self class]) fromMethod:NSStringFromSelector(_cmd) withMessage:[NSString stringWithFormat: @"JS callback %@", NSStringFromSelector(_cmd)]];
}

- (void)webView:(WKWebView *)webView didFinishNavigation:(WKNavigation *)navigation {
    @synchronized(self) {
        [HyBidLogger debugLogFromClass:NSStringFromClass([self class]) fromMethod:NSStringFromSelector(_cmd) withMessage:[NSString stringWithFormat: @"JS callback %@", NSStringFromSelector(_cmd)]];
        
        if (webView.frame.size.height == CGSizeZero.height && webView.frame.size.width == CGSizeZero.width) {
            self.frame = CGRectMake(0, 0, webView.scrollView.contentSize.width, webView.scrollView.contentSize.height);
            CGRect frame = webView.frame;
            frame.size = self.frame.size;
            frame.origin = self.frame.origin;
            webView.frame = frame;
        }
        
        // If wv is webViewPart2, that means the part 2 expanded web view has just loaded.
        // In this case, state should already be PNLiteMRAIDStateExpanded and should not be changed.
        // if (wv != webViewPart2) {
        
        if (PNLite_ENABLE_JS_LOG) {
            [webView evaluateJavaScript:@"var enableLog = true" completionHandler:^(id result, NSError *error) {}];
        }
        
        if (PNLite_SUPPRESS_JS_ALERT) {
            [webView evaluateJavaScript:@"function alert(){}; function prompt(){}; function confirm(){}" completionHandler:^(id result, NSError *error) {}];
        }
        
        [webView evaluateJavaScript:[navigatorGeolocation getJavaScriptToEvaluate] completionHandler:^(id result, NSError *error) {}];
        
        if (state == PNLiteMRAIDStateLoading) {
            state = PNLiteMRAIDStateDefault;
            [self injectJavaScript:[NSString stringWithFormat:@"mraid.setPlacementType('%@');", (isInterstitial ? @"interstitial" : @"inline")]];
            [self setSupports:supportedFeatures];
            [self setLocation];
            [self setDefaultPosition];
            [self setMaxSize];
            [self setScreenSize];
            [self fireStateChangeEvent];
            [self fireSizeChangeEvent];
            [self fireReadyEvent];
            
            if ([self.delegate respondsToSelector:@selector(mraidViewAdReady:)]) {
                // Interstitials isViewable flag will be fired only when they are showing.
                if (!isInterstitial) {
                    self.isViewable = YES;
                }
                [self.delegate mraidViewAdReady:self];
            }
            
            if (!isInterstitial) {
                [self addContentInfoViewToView:self];
            }
            
            // Start monitoring device orientation so we can reset max Size and screenSize if needed.
            [[UIDevice currentDevice] beginGeneratingDeviceOrientationNotifications];
            [[NSNotificationCenter defaultCenter] addObserver:self
                                                     selector:@selector(deviceOrientationDidChange:)
                                                         name:UIDeviceOrientationDidChangeNotification
                                                       object:nil];
        }
    }
}

- (void)webView:(WKWebView *)webView didFailNavigation:(WKNavigation *)navigation withError:(NSError *)error {
    [HyBidLogger debugLogFromClass:NSStringFromClass([self class]) fromMethod:NSStringFromSelector(_cmd) withMessage:[NSString stringWithFormat: @"JS callback %@", NSStringFromSelector(_cmd)]];
    [self handleLoadingNavigationFailureWithError:error];
}

- (void)webView:(WKWebView *)webView didFailProvisionalNavigation:(WKNavigation *)navigation withError:(NSError *)error {
    [HyBidLogger debugLogFromClass:NSStringFromClass([self class]) fromMethod:NSStringFromSelector(_cmd) withMessage:[NSString stringWithFormat: @"JS callback %@ %@", NSStringFromSelector(_cmd), error.localizedDescription]];
    [self handleLoadingNavigationFailureWithError:error];
}

// A navigation that fails before the ad became ready would otherwise leave the delegate with neither ready nor failed.
- (void)handleLoadingNavigationFailureWithError:(NSError *)error {
    if (state != PNLiteMRAIDStateLoading) {
        return;
    }
    // Navigations cancelled by decidePolicyForNavigationAction (mraid:// commands, redirects) are not load failures.
    BOOL isCancelled = [error.domain isEqualToString:NSURLErrorDomain] && error.code == NSURLErrorCancelled;
    BOOL isPolicyInterruption = [error.domain isEqualToString:@"WebKitErrorDomain"] && error.code == 102;
    if (isCancelled || isPolicyInterruption) {
        return;
    }
    if (isEndcard && [self.delegate respondsToSelector:@selector(mraidViewAdFailed:withError:)]) {
        [self.delegate mraidViewAdFailed:self withError:error];
    } else if ([self.delegate respondsToSelector:@selector(mraidViewAdFailed:)]) {
        [self.delegate mraidViewAdFailed:self];
    }
}

- (void)webView:(WKWebView *)webView decidePolicyForNavigationAction:(WKNavigationAction *)navigationAction decisionHandler:(void (^)(WKNavigationActionPolicy))decisionHandler {
    NSURL *url = [navigationAction.request URL];
    NSString *scheme = [url scheme];
    NSString *absUrlString = [url absoluteString];
    
    if (landingPageFlowActive && self.landingPageTemplateScript) { [self injectJavaScript:self.landingPageTemplateScript]; }
    
    HyBidMRAIDCommandType command = [[HyBidMRAIDCommand alloc] commandTypeWithText:scheme];
    switch(command){
        case HyBidMRAIDCommandTypeMraid:
            [self parseCommandUrl:absUrlString prefixToRemove:@"mraid://"];
            decisionHandler(WKNavigationActionPolicyCancel);
            return;
        case HyBidMRAIDCommandTypeVerveAdExperience:
            [self parseCommandUrl:absUrlString prefixToRemove:@"verveadexperience://"];
            decisionHandler(WKNavigationActionPolicyCancel);
            return;
        case HyBidMRAIDCommandTypeConsoleLog:
            [HyBidLogger debugLogFromClass:NSStringFromClass([self class]) fromMethod:NSStringFromSelector(_cmd) withMessage:[NSString stringWithFormat:@"JS console: %@",
                                                                                                                              [[absUrlString substringFromIndex:14] stringByRemovingPercentEncoding ]]];
            decisionHandler(WKNavigationActionPolicyCancel);
            return;
        case HyBidMRAIDCommandTypeUnknown:
            [HyBidLogger infoLogFromClass:NSStringFromClass([self class]) fromMethod:NSStringFromSelector(_cmd) withMessage:[NSString stringWithFormat:@"Found URL %@ with type %@", absUrlString, @(navigationAction.navigationType)]];
            
            // Links, Form submissions
            if (navigationAction.navigationType == WKNavigationTypeLinkActivated
                || (navigationAction.navigationType == WKNavigationTypeOther && tapObserved)) {
                tapObserved = NO;
                // For banner views
                if ([self.delegate respondsToSelector:@selector(mraidViewNavigate:withURL:)]) {
                    [HyBidLogger debugLogFromClass:NSStringFromClass([self class]) fromMethod:NSStringFromSelector(_cmd) withMessage:[NSString stringWithFormat:@"JS webview load: %@",
                                                                                                                                      [absUrlString stringByRemovingPercentEncoding]]];
                    if ([absUrlString containsString:@"vrvm.com"]
                        && [absUrlString containsString:@"type=expandable"]
                        && self.isViewable) {
                        [self expand:absUrlString supportVerve:YES];
                        if(isInterstitial){
                            [self showCloseButtonForVervePage];
                            // A target="_blank" link would go to createWebViewWithConfiguration:, which hands it to the browser.
                            if (!navigationAction.targetFrame.isMainFrame) {
                                [currentWebView loadRequest:navigationAction.request];
                                decisionHandler(WKNavigationActionPolicyCancel);
                                return;
                            }
                        }
                    } else if ([absUrlString containsString:@"https://feedback.verve.com"]){
                        if ([absUrlString containsString:@"close"]) {
                            [self close];
                        }
                    } else {
                        if (landingPageFlowActive && navigationAction.navigationType == WKNavigationTypeLinkActivated) {
                            if (!firstLinkActiveRedirected) {
                                firstLinkActiveRedirected = YES;
                                if (self.landingPageTemplateScript) {[self injectJavaScript:self.landingPageTemplateScript];}
                                [self setFinalPage];
                                decisionHandler(WKNavigationActionPolicyAllow);
                                return;
                            } else {
                                landingPageFlowActive = NO;
                                self.landingPageTemplateScript = nil;
                                
                                __weak typeof(self) weakSelf = self;
                                dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 0.5 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
                                    [weakSelf showCloseButtonForLandingPage];
                                });
                            }
                        }
                        
                        if (urlFromMraidOpen && [urlFromMraidOpen isEqualToString:absUrlString]) {
                            urlFromMraidOpen = nil;
                        } else {
                            if(!isInterstitial && !bonafideTapObserved){
                                decisionHandler(WKNavigationActionPolicyCancel);
                                return;
                            }
                            
                            if (isExpanded) {
                                isExpanded = NO;
                                decisionHandler(WKNavigationActionPolicyAllow);
                                return;
                            } else {
                                if ([self shouldSuppressNavigationToURL:url]) {
                                    decisionHandler(WKNavigationActionPolicyCancel);
                                    return;
                                }
                                [self notifyDelegateToNavigateToURL:url];
                                decisionHandler(WKNavigationActionPolicyCancel);
                                return;
                            }
                        }
                    }
                }
                // Allow external links
                decisionHandler(WKNavigationActionPolicyAllow);
                return;
                
            } else {
                // Need to let browser to handle rendering and other things
                decisionHandler(WKNavigationActionPolicyAllow);
                return;
            }
            break;
    }
}

#pragma mark - OM SDK Viewability

- (void)startAdSession {
    
    if (!isAdSessionCreated) {
        
        adSession = [[HyBidViewabilityWebAdSession sharedInstance] createOMIDAdSessionforWebView:currentWebView isVideoAd:NO];

        if (isInterstitial) {
            [[HyBidViewabilityWebAdSession sharedInstance] addFriendlyObstruction:closeButton toOMIDAdSession:adSession withReason:@"" isInterstitial:isInterstitial];
            [[HyBidViewabilityWebAdSession sharedInstance] addFriendlyObstruction:self.skipOverlay toOMIDAdSession:adSession withReason:@"" isInterstitial:isInterstitial];
        }
        [[HyBidViewabilityWebAdSession sharedInstance] startOMIDAdSession:adSession];
        isAdSessionCreated = YES;
        [[HyBidViewabilityWebAdSession sharedInstance] fireOMIDAdLoadEvent:adSession];
        [[HyBidViewabilityWebAdSession sharedInstance] fireOMIDImpressionOccuredEvent:adSession];
    }
     
}

- (void)stopAdSession {
    if (isAdSessionCreated) {
        [[HyBidViewabilityWebAdSession sharedInstance] stopOMIDAdSession:adSession];
        isAdSessionCreated = NO;
    }
}

#pragma mark - WKUIDelegate

- (WKWebView *)webView:(WKWebView *)webView
createWebViewWithConfiguration:(WKWebViewConfiguration *)configuration
   forNavigationAction:(WKNavigationAction *)navigationAction
        windowFeatures:(WKWindowFeatures *)windowFeatures {
    // Open any links to new windows in the current WKWebView rather than create a new one
    if (!navigationAction.targetFrame.isMainFrame) {
        if ([self shouldSuppressNavigationToURL:[navigationAction.request URL]]) {
            return nil;
        }
        [UIApplication sharedApplication].networkActivityIndicatorVisible = YES;
        if ([self.delegate respondsToSelector:@selector(mraidViewNavigate:withURL:)]) {
            [HyBidLogger debugLogFromClass:NSStringFromClass([self class]) fromMethod:NSStringFromSelector(_cmd) withMessage:[NSString stringWithFormat:@"JS webview load: %@",
                                                                                                                              [[[navigationAction.request URL] absoluteString] stringByRemovingPercentEncoding]]];
            [self notifyDelegateToNavigateToURL:[navigationAction.request URL]];
        }
    }
    
    return nil;
}

#pragma mark - MRAIDModalViewControllerDelegate

- (void)mraidModalViewControllerDidRotate:(PNLiteMRAIDModalViewController *)modalViewController {
    [HyBidLogger debugLogFromClass:NSStringFromClass([self class]) fromMethod:NSStringFromSelector(_cmd) withMessage:[NSString stringWithFormat: @"%@", NSStringFromSelector(_cmd)]];
    [self setScreenSize];
    [self fireSizeChangeEvent];
}

- (void)mraidModalViewControllerDidDismiss:(PNLiteMRAIDModalViewController *)modalViewController {
    if (modalViewController != modalVC) { return; }
    [HyBidLogger debugLogFromClass:NSStringFromClass([self class]) fromMethod:NSStringFromSelector(_cmd) withMessage:@"Ad dismissed from outside the SDK, closing it."];
    [self closeAdRemovedByApp];
}

- (void)closeAdRemovedByApp {
    modalVC.delegate = nil;
    modalVC = nil;
    _closedByApp = YES;
    // The app already took the ad away, so no close held for the SKOverlay presentation may run when StoreKit answers (VMI-1930)
    self.isCloseHeldForSKOverlayPresentation = NO;
    [self.endCardView dropCloseHeldForSKOverlayPresentation];
    [self close];
}

- (BOOL)hasAdLeftScreen {
    if (!modalVC || modalVC.isRepresentingForOrientation) { return NO; }
    return modalVC.viewIfLoaded.window == nil && modalVC.presentedViewController == nil;
}

- (BOOL)closeIfAdLeftScreen {
    if (![self hasAdLeftScreen]) { return NO; }
    [HyBidLogger debugLogFromClass:NSStringFromClass([self class]) fromMethod:NSStringFromSelector(_cmd) withMessage:@"Ad is no longer on screen, closing it."];
    PNLiteMRAIDModalViewController *removedVC = modalVC;
    [self closeAdRemovedByApp];
    [removedVC.presentingViewController dismissViewControllerAnimated:NO completion:nil];
    return YES;
}

#pragma mark - internal helper methods

- (BOOL)hasValidSkanObject {
    HyBidSkAdNetworkModel *skanModel = self.ad.isUsingOpenRTB ? [self.ad getOpenRTBSkAdNetworkModel] : [self.ad getSkAdNetworkModel];
    return (skanModel.productParameters[HyBidSKAdNetworkParameter.itunesitem] != nil && [skanModel.productParameters[HyBidSKAdNetworkParameter.itunesitem] isKindOfClass:[NSString class]]);
}

// Keeps banner videos playing inline instead of taking over the screen in the native player.
// Adds `playsinline` to any <video> already in the markup. Videos added later by JS are handled
// in createConfiguration. The lookahead skips tags that already have it.
- (NSString *)enforceInlineVideoPlaybackForBannerHtml:(NSString *)html {
    if (isInterstitial || html == nil) {
        return html;
    }
    return [HyBidStringUtils safeRegexReplaceInValue:html
                                             pattern:@"<video(?![^>]*\\splaysinline)(\\s|>|/)"
                                        withTemplate:@"<video playsinline$1"
                                             options:NSRegularExpressionCaseInsensitive];
}

- (WKWebViewConfiguration *)createConfiguration {
    WKUserContentController *wkUController = [[WKUserContentController alloc] init];
    WKWebViewConfiguration *webConfiguration = [[WKWebViewConfiguration alloc] init];
    webConfiguration.userContentController = wkUController;

    if ([supportedFeatures containsObject:PNLiteMRAIDSupportsInlineVideo]) {
        webConfiguration.allowsInlineMediaPlayback = YES;
        webConfiguration.mediaTypesRequiringUserActionForPlayback = WKAudiovisualMediaTypeNone;

        // For banner ads only: without `playsinline` on a <video> element, iOS launches
        // the native AVKit fullscreen player when autoplay fires, regardless of
        // allowsInlineMediaPlayback = YES. Injected at AtDocumentStart so the
        // MutationObserver is in place before any page script (e.g. Video.js) runs
        // and creates <video> elements. forMainFrameOnly:NO covers nested iframes.
        if (!isInterstitial) {
            NSString *playsinlineJS =
                @"(function() {"
                @"  function enforcePlaysinline(node) {"
                @"    if (node.nodeName === 'VIDEO') {"
                @"      node.setAttribute('playsinline', '');"
                @"      node.setAttribute('webkit-playsinline', '');"
                @"    }"
                @"  }"
                @"  document.querySelectorAll('video').forEach(enforcePlaysinline);"
                @"  new MutationObserver(function(mutations) {"
                @"    mutations.forEach(function(m) {"
                @"      m.addedNodes.forEach(function(n) {"
                @"        if (n.nodeType === 1) {"
                @"          enforcePlaysinline(n);"
                @"          n.querySelectorAll && n.querySelectorAll('video').forEach(enforcePlaysinline);"
                @"        }"
                @"      });"
                @"    });"
                @"  }).observe(document.documentElement, { childList: true, subtree: true });"
                @"})();";
            WKUserScript *playsinlineScript = [[WKUserScript alloc]
                initWithSource:playsinlineJS
                 injectionTime:WKUserScriptInjectionTimeAtDocumentStart
              forMainFrameOnly:NO];
            [wkUController addUserScript:playsinlineScript];
        }
    } else {
        webConfiguration.allowsInlineMediaPlayback = NO;
        webConfiguration.mediaTypesRequiringUserActionForPlayback = WKAudiovisualMediaTypeAll;
        [HyBidLogger warningLogFromClass:NSStringFromClass([self class]) fromMethod:NSStringFromSelector(_cmd) withMessage:[NSString stringWithFormat:@"No inline video support has been included, videos will play full screen without autoplay."]];
    }

    return webConfiguration;
}


- (void)initWebView:(WKWebView *)wv {
    wv.navigationDelegate = self;
    wv.UIDelegate = self;
    wv.opaque = NO;

    // For banner ads, clip the webview so that CSS-transformed content cannot visually overflow the declared ad bounds.
    if (!isInterstitial) {
        wv.clipsToBounds = YES;
    }
    
#if DEBUG
    if (@available(iOS 16.4, *)) {
        [wv setInspectable: YES];
    }
#endif
    
    // disable scrolling
    UIScrollView *scrollView;
    if ([wv respondsToSelector:@selector(scrollView)]) {
        scrollView = [wv scrollView];
    } else {
        for (id subview in [self subviews]) {
            if ([subview isKindOfClass:[UIScrollView class]]) {
                scrollView = subview;
                break;
            }
        }
    }
    scrollView.scrollEnabled = isScrollable;
    
    // disable selection
    NSString *js = @"window.getSelection().removeAllRanges();";
    [wv evaluateJavaScript:js completionHandler:^(id result, NSError *error) {}];
    
    // Alert suppression
    if (PNLite_SUPPRESS_JS_ALERT)
        [wv evaluateJavaScript:@"function alert(){}; function prompt(){}; function confirm(){}" completionHandler:^(id result, NSError *error) {}];
}

- (void)parseCommandUrl:(NSString *)commandUrlString prefixToRemove:(NSString *)prefixToRemove {
    NSDictionary *commandDict = [mraidParser parseCommandUrl:commandUrlString prefixToRemove:prefixToRemove];
    if (!commandDict) {
        [HyBidLogger warningLogFromClass:NSStringFromClass([self class]) fromMethod:NSStringFromSelector(_cmd) withMessage:[NSString stringWithFormat:@"invalid command URL: %@", commandUrlString]];
        return;
    }
    
    NSString *command = [commandDict valueForKey:@"command"];
    NSObject *paramObj = [commandDict valueForKey:@"paramObj"];
    
    // The ad is closing, so open, playVideo, storePicture and the like must not run
    if ([self isCreativeClickIgnoredWhileCloseIsHeld]) { return; }
    if ([command isEqualToString:@"expand:"]) {
        // MRAID expand is for inline ads and mraid.js drops it on interstitials. A raw mraid://expand from an interstitial
        // would put the ad on screen before show(). Called directly because performSelector: has no argument for supportVerve.
        if (!isInterstitial) {
            [self expand:(NSString *)paramObj supportVerve:NO];
        }
        return;
    }
    // StoreKit cannot cancel the overlay it is presenting, so the ad closes once StoreKit answered
    if ([command isEqualToString:@"close"] && self.isSKOverlayPresentationInFlight) {
        self.isCloseHeldForSKOverlayPresentation = YES;
        // A page still loading would open over the app while the close waits
        [HyBidSKAdNetworkViewController.shared cancelStoreKitRequestForAd:self.ad];
        return;
    }
    SEL selector = NSSelectorFromString(command);
    
    // Turn off the warning "PerformSelector may cause a leak because its selector is unknown".
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Warc-performSelector-leaks"
    
    [self performSelector:selector withObject:paramObj];
    
#pragma clang diagnostic pop
}

#pragma mark - Gesture Methods

- (void)setUpTapGestureRecognizer {
    if(!PNLite_SUPPRESS_BANNER_AUTO_REDIRECT) {
        return;  // return without adding the GestureRecognizer if the feature is not enabled
    }
    // One finger, one tap
    tapGestureRecognizer = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(oneFingerOneTap)];
    
    // Set up
    [tapGestureRecognizer setNumberOfTapsRequired:1];
    [tapGestureRecognizer setNumberOfTouchesRequired:1];
    [tapGestureRecognizer setDelegate:self];
    
    // Add the gesture to the view
    [self addGestureRecognizer:tapGestureRecognizer];
}

- (BOOL)gestureRecognizer:(UIGestureRecognizer *)gestureRecognizer shouldRecognizeSimultaneouslyWithGestureRecognizer:(UIGestureRecognizer *)otherGestureRecognizer {
    return YES;
}

- (void)observeClickThroughTouchesOnWebView {
    if (self.clickThroughTouchRecognizer != nil && self.clickThroughTouchRecognizer.view == currentWebView) {
        return;
    }
    [self removeClickThroughTouchObserver];
    if (currentWebView == nil) {
        return;
    }
    UITapGestureRecognizer *recognizer = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(clickThroughTouchObserved)];
    [recognizer setNumberOfTapsRequired:1];
    [recognizer setNumberOfTouchesRequired:1];
    // Purely an observer: it must never swallow or delay the creative's own touch handling.
    recognizer.cancelsTouchesInView = NO;
    recognizer.delaysTouchesBegan = NO;
    recognizer.delaysTouchesEnded = NO;
    [recognizer setDelegate:self];
    [currentWebView addGestureRecognizer:recognizer];
    self.clickThroughTouchRecognizer = recognizer;
}

- (void)removeClickThroughTouchObserver {
    if (self.clickThroughTouchRecognizer == nil) {
        return;
    }
    [self.clickThroughTouchRecognizer.view removeGestureRecognizer:self.clickThroughTouchRecognizer];
    self.clickThroughTouchRecognizer = nil;
}

+ (NSString *)normalizedDestinationForURL:(NSURL *)url {
    NSString *absolute = url.absoluteString;
    if (absolute == nil) {
        return nil;
    }
    return [absolute stringByRemovingPercentEncoding] ?: absolute;
}

- (BOOL)shouldSuppressNavigationToURL:(NSURL *)url {
    if (self.syntheticClickURL == nil) {
        return NO;
    }

    if (url == nil) {
        return NO;
    }
    NSString *candidate = [HyBidMRAIDView normalizedDestinationForURL:url];
    NSString *expected = [HyBidMRAIDView normalizedDestinationForURL:self.syntheticClickURL];
    if (candidate == nil || expected == nil || ![candidate isEqualToString:expected]) {
        return NO;
    }
    [self clearSyntheticClickSuppression];
    return YES;
}

- (void)clearSyntheticClickSuppression {
    self.syntheticClickURL = nil;
}

- (void)clickThroughTouchObserved {
    hasBeenTouched = YES;
    // A fresh touch means the user is deliberately acting: never let a pending guard eat it.
    [self clearSyntheticClickSuppression];
    [HyBidLogger debugLogFromClass:NSStringFromClass([self class]) fromMethod:NSStringFromSelector(_cmd) withMessage:@"click-through timer observed a touch on the creative"];
}

- (void)oneFingerOneTap {
    [self clearSyntheticClickSuppression];
    bonafideTapObserved = YES;
    tapObserved = YES;
    hasBeenTouched = YES;
    startedFromTap = YES;
    [HyBidLogger debugLogFromClass:NSStringFromClass([self class]) fromMethod:NSStringFromSelector(_cmd) withMessage:@"tapGesture oneFingerTap observed"];
}

- (BOOL)gestureRecognizer:(UIGestureRecognizer *)gestureRecognizer shouldReceiveTouch:(UITouch *)touch {
    if (touch.view == resizeCloseRegion || touch.view == closeButton) {
        [HyBidLogger debugLogFromClass:NSStringFromClass([self class]) fromMethod:NSStringFromSelector(_cmd) withMessage:@"tapGesture 'shouldReceiveTouch'=NO"];
        return NO;
    }
    [HyBidLogger debugLogFromClass:NSStringFromClass([self class]) fromMethod:NSStringFromSelector(_cmd) withMessage:@"tapGesture 'shouldReceiveTouch'=YES"];
    return YES;
}

#pragma mark Handling Auto/Manual taps

- (void)doTrackingEndcardWithUrlString:(NSString *)urlString {
    if (self.serviceDelegate != nil && [self.serviceDelegate respondsToSelector:@selector(mraidServiceTrackingEndcardWithUrlString:)]){
        [self.serviceDelegate mraidServiceTrackingEndcardWithUrlString:urlString];
    }
}

// Returns whether a destination was actually opened, so the caller does not retire the
// click-through fallback timer on a path that bailed out without opening anything.
- (BOOL)openAppStoreWithAppID:(NSString *)urlString {
    if ([HyBidSKAdNetworkViewController.shared isSKProductViewControllerPresented]) {
        return NO; // Return early if the Store VC is already being presented
    }
    if ([self.ad.sdkAutoStorekitEnabled boolValue]){
        [self doTrackingEndcardWithUrlString:urlString];
        return NO;
    }

    NSString* appID = [self extractAppIDFromAppStoreURL:urlString];
    if (appID) {
        NSDictionary *parameters = @{SKStoreProductParameterITunesItemIdentifier: appID};
        self.isAutoStoreKit = NO;
        [HyBidSKAdNetworkViewController.shared presentStoreKitViewWithProductParameters:parameters adFormat:isInterstitial ? HyBidReportingAdFormat.FULLSCREEN : HyBidReportingAdFormat.BANNER isAutoStoreKitView:self.isAutoStoreKit ad:self.ad];
        self.urlStringForEndCardTracking = urlString;
    } else {
        return [self openBrowserWithURLString:urlString];
    }
    return YES;
}

- (NSString *)extractAppIDFromAppStoreURL:(NSString *)urlString {
    NSError *error = nil;
    NSRegularExpression *regex = [NSRegularExpression regularExpressionWithPattern:@"\\/id(\\d+)" options:0 error:&error];
    
    if (!error) {
        NSTextCheckingResult *result = [regex firstMatchInString:urlString options:0 range:NSMakeRange(0, urlString.length)];
        if (result && result.range.location != NSNotFound) {
            NSRange idRange = [result rangeAtIndex:1];
            NSString *appID = [urlString substringWithRange:idRange];
            return appID;
        }
    }
    
    return nil;
}

- (void)setAutoStoreKitViewTimer {
    
    if (![HyBidSKAdNetworkViewController isAutoStorekitEnabledForAd:self.ad]) { return; }
    
    if (self.autoStoreKitDelayTimer && [self.autoStoreKitDelayTimer isValid]) {
        [self.autoStoreKitDelayTimer invalidate];
        self.autoStoreKitDelayTimer = nil;
    }
    
    NSUInteger generation = self.autoStoreKitTimerGeneration;
    dispatch_async(dispatch_get_main_queue(), ^{
        if (generation != self.autoStoreKitTimerGeneration) { return; }
        NSInteger delay = [HyBidSKAdNetworkViewController getStorekitAutoCloseDelayWithAd:self.ad];
        self.autoStoreKitDelayTimer = [NSTimer scheduledTimerWithTimeInterval:delay
                                                                       target:self
                                                                     selector:@selector(triggerAutoStorekitView)
                                                                     userInfo:nil
                                                                      repeats:NO];
    });
    self.storekitDelayTimerStartDate = [NSDate date];
    self.storekitDelayTimeElapsed = 0.0;
}

- (BOOL)isAutoClickSuppressed {
    return [HyBidAutomaticClickTrackingUtil isAutoClickSuppressedForAd:self.ad];
}

- (void)scheduleClickThroughTimerWithDelay:(NSTimeInterval)delay {
    void (^scheduleTimer)(void) = ^{
        __weak typeof(self) weakSelf = self;
        self.clickThroughTimer = [NSTimer scheduledTimerWithTimeInterval:delay repeats:NO block:^(NSTimer *timer) {
            [weakSelf triggerClickThrough];
        }];
        self.clickThroughTimerStartDate = [NSDate date];
    };
    if ([NSThread isMainThread]) {
        scheduleTimer();
    } else {
        dispatch_async(dispatch_get_main_queue(), scheduleTimer);
    }
}

- (void)setClickThroughTimer {
    if (self.clickThroughDestinationOpened) {
        return;
    }

    [self stopClickThroughTimer];
    [self removeClickThroughTouchObserver];
    [self clearSyntheticClickSuppression];

    if (![self isCustomEndCardConfiguredForAd:self.ad]) {
        return;
    }
    NSNumber *delay = self.ad.clickThroughTimer;
    if (!delay || [self isAutoClickSuppressed]) {
        return;
    }

    hasBeenTouched = NO;
    self.clickThroughTimerDelay = delay.doubleValue;
    self.clickThroughTimerElapsed = 0;
    [self observeClickThroughTouchesOnWebView];
    [self scheduleClickThroughTimerWithDelay:self.clickThroughTimerDelay];
}

- (void)resumeClickThroughTimer {
    if (!self.isClickThroughTimerPaused || self.clickThroughDestinationOpened || [self isAutoClickSuppressed]) {
        return;
    }
    NSTimeInterval remaining = self.clickThroughTimerDelay - self.clickThroughTimerElapsed;
    if (remaining > 0) {
        [self scheduleClickThroughTimerWithDelay:remaining];
    } else {
        [self triggerClickThrough];
    }
    self.isClickThroughTimerPaused = NO;
}

- (void)pauseClickThroughTimer {
    if (!self.clickThroughTimer.isValid || self.isClickThroughTimerPaused) {
        return;
    }
    [self.clickThroughTimer invalidate];
    self.clickThroughTimer = nil;
    self.clickThroughTimerElapsed += [[NSDate date] timeIntervalSinceDate:self.clickThroughTimerStartDate];
    self.isClickThroughTimerPaused = YES;
}

- (void)stopClickThroughTimer {
    [self.clickThroughTimer invalidate];
    self.clickThroughTimer = nil;
    self.clickThroughTimerDelay = 0;
    self.clickThroughTimerElapsed = 0;
    self.clickThroughTimerStartDate = nil;
    self.isClickThroughTimerPaused = NO;
}

- (void)triggerClickThrough {
    BOOL shouldNavigate = hasBeenTouched && !self.clickThroughDestinationOpened && ![self isAutoClickSuppressed] && self.clickThrough != nil
        && ![self isCreativeClickIgnoredWhileCloseIsHeld];
    [self stopClickThroughTimer];
    if (!shouldNavigate || [self closeIfAdLeftScreen]) {
        return;
    }

    if (![self.delegate respondsToSelector:@selector(mraidViewNavigate:withURL:)]) {
        return;
    }
    // Not clickThroughDestinationDidOpen: the touch observer must survive the synthetic
    // click so a fresh user touch can still clear the suppression window armed below.
    self.clickThroughDestinationOpened = YES;
    self.syntheticClickURL = self.clickThrough;
    [self.delegate mraidViewNavigate:self withURL:self.clickThrough];
}

- (void)resumeAutoStorekitViewTimer {
    if (!isInterstitial) { return; }
    
    if (self.storekitDelayTimeElapsed > 0 && self.isTimerPaused) {
        NSTimeInterval remainingTime = [HyBidSKAdNetworkViewController getStorekitAutoCloseDelayWithAd:self.ad] - self.storekitDelayTimeElapsed;
        if (remainingTime > 0) {
            NSUInteger generation = self.autoStoreKitTimerGeneration;
            dispatch_async(dispatch_get_main_queue(), ^{
                if (generation != self.autoStoreKitTimerGeneration) { return; }
                self.autoStoreKitDelayTimer = [NSTimer scheduledTimerWithTimeInterval:remainingTime
                                                                               target:self
                                                                             selector:@selector(triggerAutoStorekitView)
                                                                             userInfo:nil
                                                                              repeats:NO];
            });
            self.storekitDelayTimerStartDate = [NSDate date];
        }
        self.isTimerPaused = NO;
    }
}

- (void)pauseAutoStorekitViewTimer {
    if ([self.autoStoreKitDelayTimer isValid] && !self.isTimerPaused) {
        [self.autoStoreKitDelayTimer invalidate];
        self.autoStoreKitDelayTimer = nil;
        self.storekitDelayTimeElapsed += [[NSDate date] timeIntervalSinceDate:self.storekitDelayTimerStartDate];
        self.isTimerPaused = YES;
    }
}

- (void)triggerAutoStorekitView {
    if (!modalVC || [self closeIfAdLeftScreen]) { return; }
    // The ad is closing once StoreKit answers (VMI-1930), so the SDK's own App Store page must not open over the app
    if (self.isCloseHeldForSKOverlayPresentation) {
        [HyBidLogger debugLogFromClass:NSStringFromClass([self class]) fromMethod:NSStringFromSelector(_cmd) withMessage:@"Not opening the App Store page: the ad's close waits for the SKOverlay presentation."];
        return;
    }
    HyBidSkAdNetworkModel *skAdNetworkModel = self.ad.isUsingOpenRTB ? [self.ad getOpenRTBSkAdNetworkModel] : [self.ad getSkAdNetworkModel];
    NSMutableDictionary* productParams = [[skAdNetworkModel getStoreKitParameters] mutableCopy];
    
    if (productParams.count == 0) { return; }
    [HyBidStoreKitUtils insertFidelitiesIntoDictionaryIfNeeded:productParams];
    
    if ([productParams count] > 0 && [skAdNetworkModel isSKAdNetworkIDVisible:productParams]) {
        productParams = [[HyBidStoreKitUtils cleanUpProductParams:productParams] mutableCopy];
        NSLog(@"HyBid SKAN params dictionary: %@", productParams);
        self.isAutoStoreKit = YES;
        [HyBidSKAdNetworkViewController.shared presentStoreKitViewWithProductParameters: productParams
                                                                               adFormat: isInterstitial
                                                                                       ? HyBidReportingAdFormat.FULLSCREEN
                                                                                       : HyBidReportingAdFormat.REWARDED
                                                                     isAutoStoreKitView: self.isAutoStoreKit
                                                                                     ad: self.ad];
    }
}

- (void)removingAutoStoreKitViewTimer {
    if ([self.autoStoreKitDelayTimer isValid]) {
        [self.autoStoreKitDelayTimer invalidate];
    }
    self.autoStoreKitDelayTimer = nil;
    self.autoStoreKitTimerGeneration++;
    self.isTimerPaused = NO;
    self.storekitDelayTimeElapsed = 0;
    self.storekitDelayTimerStartDate = nil;
}

- (void)trackClickForAutoStoreKitViewWith:(HyBidStorekitAutomaticClickType)clickType {
    if ([HyBidAutomaticClickTrackingUtil isAutoClickSuppressedForAd:self.ad]) { return; }

    HyBidSkAdNetworkModel *skAdNetworkModel = self.ad.isUsingOpenRTB
    ? [self.ad getOpenRTBSkAdNetworkModel]
    : [self.ad getSkAdNetworkModel];
    
    if ([skAdNetworkModel.productParameters objectForKey:HyBidSKAdNetworkParameter.click] != [NSNull null] && [[skAdNetworkModel.productParameters objectForKey:HyBidSKAdNetworkParameter.click] boolValue]) {
        [self invokeDidClickForAutoStorekit:clickType];
        [self.vastEventProcessor trackEventWithType:HyBidVASTAdTrackingEventType_click];
        
        NSString *customUrl = [HyBidCustomClickUtil extractPNClickUrl:self.clickThrough.absoluteString];
        if (!customUrl && skAdNetworkModel) {
            NSMutableDictionary* productParams = [[skAdNetworkModel getStoreKitParameters] mutableCopy];
            [HyBidStoreKitUtils insertFidelitiesIntoDictionaryIfNeeded:productParams];
            if (self.clickThrough.absoluteString && [productParams count] > 0) {
                [[HyBidURLDriller alloc] startDrillWithURLString:self.clickThrough.absoluteString delegate:self];
            }
        }
    }
}

- (void)trackClickForSKOverlayWithClickType:(HyBidSKOverlayAutomaticCLickType)clickType isFirstPresentation:(BOOL)isFirstPresentation {
    if ([HyBidAutomaticClickTrackingUtil isAutoClickSuppressedForAd:self.ad]) { return; }

    HyBidSkAdNetworkModel *skAdNetworkModel = self.ad.isUsingOpenRTB
    ? [self.ad getOpenRTBSkAdNetworkModel]
    : [self.ad getSkAdNetworkModel];
    
    [self invokeDidClickForSKOverlayWithClickType:clickType];
    if (isFirstPresentation) {
        [self.vastEventProcessor trackEventWithType:HyBidVASTAdTrackingEventType_click];
    }
    
    NSString *customUrl = [HyBidCustomClickUtil extractPNClickUrl:self.clickThrough.absoluteString];
    if (!customUrl && skAdNetworkModel) {
        NSMutableDictionary* productParams = [[skAdNetworkModel getStoreKitParameters] mutableCopy];
        [HyBidStoreKitUtils insertFidelitiesIntoDictionaryIfNeeded:productParams];
        if (self.clickThrough.absoluteString && [productParams count] > 0) {
            [[HyBidURLDriller alloc] startDrillWithURLString:self.clickThrough.absoluteString delegate:self];
        }
    }
}

- (BOOL)openBrowserWithURLString:(NSString *)urlString {
    if ([self isCreativeClickIgnoredWhileCloseIsHeld]) { return NO; }
    if (![self.serviceDelegate respondsToSelector:@selector(mraidServiceOpenBrowserWithUrlString:)]) {
        return NO;
    }
    [self.serviceDelegate mraidServiceOpenBrowserWithUrlString:urlString];
    return YES;
}

- (void)invokeDidClickForAutoStorekit:(HyBidStorekitAutomaticClickType)clickType {
    if ([self.delegate respondsToSelector:@selector(mraidViewAutoStoreKitDidShowWithClickType:)]) {
        [self.delegate mraidViewAutoStoreKitDidShowWithClickType:clickType];
    }
}

- (void)invokeDidPresentCustomEndCard {
    if ([self.delegate respondsToSelector:@selector(mraidViewDidPresentCustomEndCard:)]) {
        [self.delegate mraidViewDidPresentCustomEndCard:self];
    }
}

- (void)invokeDidClickForSKOverlayWithClickType:(HyBidSKOverlayAutomaticCLickType)clickType {
    if ([self.delegate respondsToSelector:@selector(mraidViewDidShowSKOverlayWithClickType:)]) {
        [self.delegate mraidViewDidShowSKOverlayWithClickType:clickType];
    }
}

#pragma mark HyBidURLRedirectorDelegate

- (void)onURLRedirectorFailWithUrl:(NSString * _Nonnull)url withError:(NSError * _Nonnull)error {
    tapObserved = NO;
    startedFromTap = NO;
    [self openBrowserWithURLString:url];
}

- (void)onURLRedirectorFinishWithUrl:(NSString * _Nonnull)url {
    // tapObserved must be cleared before re-entering open:, otherwise we would drill the
    // same URL again. Carry the user-click context over in a separate flag so the tail of
    // open: still routes the resolved URL instead of silently dropping it.
    tapObserved = NO;
    redirectorResolvedFromUserClick = YES;
    [self open:url];
    redirectorResolvedFromUserClick = NO;
}

- (void)onURLRedirectorRedirectWithUrl:(NSString * _Nonnull)url {
    
}

- (void)onURLRedirectorStartWithUrl:(NSString * _Nonnull)url {
    
}

#pragma mark HyBidInterruptionDelegate

- (void)adHasFocus {
    if (modalVC != nil) {
        [self playCountdownView];
        [self playCloseButtonDelay];
        [self resumeAutoStorekitViewTimer];
        [self resumeClickThroughTimer];
    }
}

- (void)adHasNoFocus {
    if (modalVC != nil) {
        [self pauseCountdownView];
        [self pauseCloseButtonDelay];
        [self pauseAutoStorekitViewTimer];
        [self pauseClickThroughTimer];
    }
}

- (void)feedbackViewWillShow {
    self.willShowFeedbackScreen = YES;
}

- (void)productViewControllerDidShow {
    [self doTrackingEndcardWithUrlString:self.urlStringForEndCardTracking];
    [HyBidLogger debugLogFromClass:NSStringFromClass([self class]) fromMethod:NSStringFromSelector(_cmd) withMessage:[NSString stringWithFormat: @"StoreKit from CREATIVE is presented"]];
    
    if (self.isAutoStoreKit) {
        [self trackClickForAutoStoreKitViewWith:HyBidStorekitAutomaticClickVideo];
        [[HyBidVASTEventBeaconsManager shared] reportVASTEventWithType:HyBidReportingEventType.AUTO_STORE_KIT_IMPRESSION
                                                                    ad:self.ad
                                                               onTopOf:HyBidOnTopOfTypeDISPLAY];
    }
}

- (void)productViewControllerDidFailWithError:(NSError *)error {
    if (self.isAutoStoreKit) {
        [[HyBidVASTEventBeaconsManager shared] reportVASTEventWithType:HyBidReportingEventType.AUTO_STORE_KIT_IMPRESSION_ERROR ad:self.ad onTopOf:HyBidOnTopOfTypeDISPLAY errorCode: error.code];
    }
}

#pragma mark HyBidEndCardViewDelegate

- (void)endCardViewDidDisplay {
    [self invokeDidPresentCustomEndCard];
    [self removingAutoStoreKitViewTimer];
}
- (void)endCardViewWillClose {
    modalVC.delegate = nil;
}

- (void)endCardViewCloseButtonTapped {
    [self close];
}

- (void)endCardViewFailedToLoad {
    [contentInfoViewContainer setHidden: NO];
    if(self.endCardView != nil) {
        [self.endCardView removeFromSuperview];
    }
    [self addCloseEventRegion];
}

- (void)endCardViewClicked:(BOOL)triggerAdClick aakCustomClickAd:(HyBidAdAttributionCustomClickAdsWrapper *)aakCustomClickAd {
    if(triggerAdClick){
        [self.vastEventProcessor trackEventWithType:HyBidVASTAdTrackingEventType_click];
    }
    
    [self openBrowserForUserClick:self.clickThrough.absoluteString];
}
- (void)endCardViewSKOverlayClicked:(BOOL)triggerAdClick
                              clickType:(HyBidSKOverlayAutomaticCLickType)clickType
                    isFirstPresentation:(BOOL)isFirstPresentation {
    if (triggerAdClick) {
        [self trackClickForSKOverlayWithClickType:clickType isFirstPresentation:isFirstPresentation];
    } else {
        [self invokeDidClickForSKOverlayWithClickType:clickType];
    }
}

- (void)endCardViewAutoStorekitClicked:(BOOL)triggerAdClick clickType:(HyBidStorekitAutomaticClickType)clickType {
    if(triggerAdClick){
        [self trackClickForAutoStoreKitViewWith:clickType];
    } else {
        [self invokeDidClickForAutoStorekit:clickType];
    }
}

- (void)endCardViewRedirectedWithSuccess:(BOOL)success {}

#pragma mark - HyBidSKOverlayDelegate

- (void)skOverlayDidShowOnCreative:(BOOL)isFirstPresentation {
    // Rewarded MRAID follows the overlay only to hide its X; it does not count an SKOverlay click (VMI-1944)
    if (self.isRewarded) { return; }
    HyBidSkAdNetworkModel* skAdNetworkModel = [self.ad getSkAdNetworkModel];
    if (!isInterstitial || [skAdNetworkModel.productParameters objectForKey:HyBidSKAdNetworkParameter.click] == [NSNull null] || ![[skAdNetworkModel.productParameters objectForKey:HyBidSKAdNetworkParameter.click] boolValue]) { return; }
    
    [self trackClickForSKOverlayWithClickType: HyBidSKOverlayAutomaticCLickVideo isFirstPresentation:isFirstPresentation];
}

// The creative asked to close and the close waits for StoreKit, so nothing the creative opens counts as a click.
// The SKOverlay automatic click still counts: the close waits so the overlay shows first and keeps that click.
- (BOOL)isCreativeClickIgnoredWhileCloseIsHeld {
    if (!self.isCloseHeldForSKOverlayPresentation) { return NO; }
    [HyBidLogger debugLogFromClass:NSStringFromClass([self class]) fromMethod:NSStringFromSelector(_cmd) withMessage:@"Ignoring a creative click: the creative's close waits for the SKOverlay presentation."];
    return YES;
}

- (void)skOverlayPresentationInFlightDidChange:(BOOL)isInFlight {
    self.isSKOverlayPresentationInFlight = isInFlight;
    // Not drawn and inert rather than hidden: a hidden X lets the tap reach the creative, which can count a click
    closeButton.inert = isInFlight;
    self.skipOverlay.inert = isInFlight;
    if (!isInFlight && self.isCloseHeldForSKOverlayPresentation) {
        self.isCloseHeldForSKOverlayPresentation = NO;
        [self close];
    }
}

#pragma mark - Watermark

- (void)addMediationWatermarkView:(UIView *)view {
    if (!view || !self.ad) {
        return;
    }
    NSData *pngData = self.ad.mediationWatermarkData;
    if (!pngData || pngData.length == 0) {
        return;
    }

    UIImage *patternImage = [UIImage imageWithData:pngData
                                             scale:[UIScreen mainScreen].scale];
    if (!patternImage) return;

    if (!self.watermarkView) {
        UIView *overlay = [[UIView alloc] initWithFrame:CGRectZero];
        overlay.userInteractionEnabled = NO;
        self.watermarkView = overlay;
    }
    self.watermarkView.backgroundColor = [UIColor colorWithPatternImage:patternImage];

    if (self.watermarkView.superview != view) {
        [self.watermarkView removeFromSuperview];

        if (currentWebView && currentWebView.superview == view) {
            [view insertSubview:self.watermarkView aboveSubview:currentWebView];
        } else {
            [view addSubview:self.watermarkView];
        }

        self.watermarkView.translatesAutoresizingMaskIntoConstraints = NO;

        if (@available(iOS 11.0, *)) {
            UILayoutGuide *safe = view.safeAreaLayoutGuide;
            [NSLayoutConstraint activateConstraints:@[
                [self.watermarkView.topAnchor constraintEqualToAnchor:safe.topAnchor],
                [self.watermarkView.bottomAnchor constraintEqualToAnchor:safe.bottomAnchor],
                [self.watermarkView.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor],
                [self.watermarkView.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor]
            ]];
        } else {
            [NSLayoutConstraint activateConstraints:@[
                [self.watermarkView.topAnchor constraintEqualToAnchor:view.topAnchor],
                [self.watermarkView.bottomAnchor constraintEqualToAnchor:view.bottomAnchor],
                [self.watermarkView.leadingAnchor constraintEqualToAnchor:view.leadingAnchor],
                [self.watermarkView.trailingAnchor constraintEqualToAnchor:view.trailingAnchor]
            ]];
        }

        if (adSession) {
            [[HyBidViewabilityWebAdSession sharedInstance] addFriendlyObstruction:self.watermarkView
                                                                 toOMIDAdSession:adSession
                                                                      withReason:@"This view is a non-interactive watermark overlay"
                                                                  isInterstitial:isInterstitial];
        }
    }
}

@end
