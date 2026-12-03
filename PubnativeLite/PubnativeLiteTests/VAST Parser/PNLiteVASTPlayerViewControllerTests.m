#import <XCTest/XCTest.h>
#import <UIKit/UIKit.h>
#import <AVFoundation/AVFoundation.h>
#import <objc/runtime.h>
#import <OCMockito/OCMockito.h>
#import <OCHamcrest/OCHamcrest.h>
#import "PNLiteVASTPlayerViewController.h"
#import "HyBidVASTModel.h"
#import "HyBidVASTParser.h"
#import "HyBidXMLEx.h"
#import "HyBidVASTEventProcessor.h"
#import "HyBidEndCardView.h"
#import "HyBidEndCardView+Testing.h"
#import "HyBidEndCard.h"
#import "HyBidCloseButton.h"
#import "HyBidSkipOverlay.h"
#import "HyBidVASTLinear.h"
#import "HyBidXMLElementEx.h"
#import "HyBidAdModel.h"
#import "HyBidSKAdNetworkParameter.h"
#import "PNLiteResponseModel.h"
#import "HyBidVASTTrackingEvents.h"
#import "HyBidAutomaticClickTrackingUtil.h"
#import "HyBidVASTEventProcessor+Internal.h"
#import "HyBidAd.h"
#import "HyBidVASTParserError.h"
#if __has_include(<HyBid/HyBid-Swift.h>)
    #import <HyBid/HyBid-Swift.h>
#else
    #import "HyBid-Swift.h"
#endif
#import "HyBidAdRequest.h"
#import "HyBidAd+Internal.h"
#import "HyBidVideoAdCacheItem.h"
#import "HyBidVASTAdPresenter.h"
#import <StoreKit/StoreKit.h>
#import "PNLiteMRAIDModalViewController.h"
#import "HyBidInterstitialPresenter.h"
#import "HyBidRewardedPresenter+Internal.h"
#import "HyBidVASTIcon.h"
#import "HyBidVideoAdCache.h"
#import "PNLiteVASTPlayerInterstitialViewController.h"
#import "PNLiteVASTPlayerRewardedViewController.h"

// Mirrors the private PNLiteVASTPlayerState bitmask defined in the .m.
static const NSUInteger kPNLiteVASTPlayerStateIdle = 1 << 0;
static const NSUInteger kPNLiteVASTPlayerStateLoad = 1 << 1;
static const NSUInteger kPNLiteVASTPlayerStateReady = 1 << 2;
static const NSUInteger kPNLiteVASTPlayerStatePlay = 1 << 3;
static const NSUInteger kPNLiteVASTPlayerStatePause = 1 << 4;

static NSString * const kSuppressAutoClickConfigKey = @"suppress_auto_click";
static NSString * const kSDKAutoStoreKitConfigKey = @"sdk_autostorekit";
static NSString * const kSKOverlayEnabledConfigKey = @"SKOverlayenabled";

@interface PNLiteVASTPlayerViewController (TestExpose) <HyBidEndCardViewDelegate>
- (NSDictionary *)gettingTrackingAndThroughClickURL;
- (void)startAdSession;
- (void)removeElementsForReplay;
- (void)resetElementsForReplay;
- (void)resumeAd;
- (void)handleAudioSessionInterruption:(NSNotification *)notification;
- (void)settingCTAStyle;
- (void)setViewPositionConstraints:(UIView *)view position:(int)position;
- (void)setState:(NSUInteger)state;
- (void)moviePlayBackDidFinish:(NSNotification *)notification;
- (BOOL)isValidToShowCustomCountdown;
- (void)determineRewardedSkipOffsetForAd:(HyBidAd *)ad;
- (CGFloat)omidSkipOffset;
- (void)applySkipOffsetFromVastArray:(NSArray *)vastArray;
- (HyBidVASTEventProcessor *)createVASTEventProcessor;
- (NSBundle *)getBundle;
- (void)trackClickForSKOverlayWithClickType:(HyBidSKOverlayAutomaticCLickType)clickType isFirstPresentation:(BOOL)isFirstPresentation;
- (void)trackClickForAutoStorekit:(HyBidStorekitAutomaticClickType)clickType;
- (void)showEndCard;
- (NSDictionary<NSString *, NSMutableArray<NSString *> *> *)setTrackingEvents:(NSArray *)vastArray;
- (void)trackErrorWithType:(NSUInteger)errorType errorCode:(HyBidVASTErrorCode)errorCode;
- (HyBidVASTErrorCode)vastErrorCodeForMediaError:(NSError *)error;
- (void)handlePlaybackFailureWithError:(NSError *)error;
- (BOOL)loadedTimeRanges:(NSArray<NSValue *> *)loadedTimeRanges reachEndOfDuration:(CMTime)duration;
- (void)loadTimeoutFired;
- (void)createVideoPlayerWithVideoUrl:(NSURL *)url;
- (void)setupContentInfoView:(HyBidVASTIcon *)icon;
- (void)moviePlayBackDidFailToPlayToEnd:(NSNotification *)notification;
- (void)addingObserverForPlaybackProgress;
- (void)close;
@property (nonatomic, strong) id playbackObserverToken;
@property (nonatomic, strong) NSTimer *loadTimer;
@property (nonatomic, strong) NSMutableArray<HyBidEndCard *> *endCards;
@property (nonatomic, strong) NSDictionary<NSString *, NSMutableArray<NSString *> *> *events;
@property (nonatomic, strong) NSArray *vastArray;
@property (nonatomic, strong) NSArray *vastCachedArray;
@property (nonatomic, strong) HyBidVASTModel *hyBidVastModel;
@property (nonatomic, strong) HyBidEndCardView *endCardView;
@property (nonatomic, strong) HyBidEndCard *currentEndCard;
@property (nonatomic, strong) HyBidVASTEventProcessor *vastEventProcessor;
@property (nonatomic, assign) BOOL hasTrackedVideoClick;
@property (nonatomic, assign) BOOL hasTrackedClickEvent;
@property (nonatomic, assign) BOOL hasTrackedCompanionClick;
@property (nonatomic, assign) BOOL hasTrackedCompanionClickEvent;
@property (nonatomic, strong) NSMutableSet<HyBidEndCard *> *trackedEndCards;
@property (nonatomic, assign) BOOL shown;
@property (nonatomic, assign) NSUInteger currentState;
@property (nonatomic, assign) BOOL isMoviePlaybackFinished;
@property (nonatomic, assign) BOOL hasPlaybackFailed;
@property (nonatomic, strong) AVPlayer *player;
@property (nonatomic, strong) AVPlayerItem *playerItem;
@end

static const NSUInteger kHyBidVASTInLineLevelError = 0;

// VMI-1812: reports fixed loaded ranges and duration, as a progressive download that broke off would.
@interface StubbedLoadedRangesPlayerItem : AVPlayerItem
@property (nonatomic, copy) NSArray<NSValue *> *stubbedLoadedTimeRanges;
@property (nonatomic, assign) CMTime stubbedDuration;
@end

@implementation StubbedLoadedRangesPlayerItem
- (NSArray<NSValue *> *)loadedTimeRanges { return self.stubbedLoadedTimeRanges; }
- (CMTime)duration { return self.stubbedDuration; }
- (void)seekToTime:(CMTime)time toleranceBefore:(CMTime)toleranceBefore toleranceAfter:(CMTime)toleranceAfter completionHandler:(void (^)(BOOL))completionHandler {}
@end

// VMI-1812: reports a fixed error, as an item that failed to load would.
@interface StubbedErrorPlayerItem : AVPlayerItem
@property (nonatomic, strong) NSError *stubbedError;
@end

@implementation StubbedErrorPlayerItem
- (NSError *)error { return self.stubbedError; }
@end

static NSValue *PNLiteTestTimeRange(Float64 start, Float64 end) {
    return [NSValue valueWithCMTimeRange:CMTimeRangeFromTimeToTime(CMTimeMakeWithSeconds(start, NSEC_PER_SEC), CMTimeMakeWithSeconds(end, NSEC_PER_SEC))];
}

// VMI-1678: overrides `duration` (normally read from a live AVPlayerItem) so the
// skip-offset-vs-duration logic can be unit tested without a real video asset.
@interface TestableVASTPlayerViewController : PNLiteVASTPlayerViewController
@property (nonatomic, assign) Float64 stubbedDuration;
@end

@implementation TestableVASTPlayerViewController
- (Float64)duration {
    return self.stubbedDuration;
}
@end

// VMI-1733: skips the MRAID web view, impression reporting and close-button chrome so displayEndCard: can run in a unit test.
@interface DisplayOnlyEndCardView : HyBidEndCardView
@end

@implementation DisplayOnlyEndCardView
- (void)displayMRAIDWithContent:(NSString *)content withBaseURL:(NSURL *)baseURL {}
- (void)trackEndCardImpression {}
- (void)setupUI {}
@end

@interface HyBidEndCardView (MRAIDDelegateTestExpose)
- (void)mraidViewAdReady:(HyBidMRAIDView *)mraidView;
- (void)mraidViewAdFailed:(HyBidMRAIDView *)mraidView withError:(NSError *)error;
@end

// Stands in for the rendered MRAID view handed to mraidViewAdReady:.
@interface RenderedMRAIDViewStub : UIView
@end

@implementation RenderedMRAIDViewStub
- (void)setIsViewable:(BOOL)isViewable {}
- (void)setDelegate:(id)delegate {}
- (void)setServiceDelegate:(id)serviceDelegate {}
@end

@interface HyBidVASTEventProcessor (TestExpose)
- (void)sendTrackingRequest:(NSString *)url trackingType:(NSString *)vastTrackerType;
@end

// VMI-1733: records the URLs the processor would send instead of hitting the network.
@interface RecordingVASTEventProcessor : HyBidVASTEventProcessor
@property (nonatomic, strong) NSMutableArray<NSString *> *sentURLs;
@end

@implementation RecordingVASTEventProcessor
- (void)sendTrackingRequest:(NSString *)url trackingType:(NSString *)vastTrackerType {
    @synchronized (self) {
        if (!self.sentURLs) { self.sentURLs = [NSMutableArray array]; }
        [self.sentURLs addObject:url];
    }
}
@end

@interface RecordingProcessorVASTPlayerViewController : PNLiteVASTPlayerViewController
@property (nonatomic, strong) RecordingVASTEventProcessor *recordingProcessor;
// Every processor this player made, the test keeps it to read pixels sent after the player is gone.
@property (nonatomic, strong) NSMutableArray<RecordingVASTEventProcessor *> *createdProcessors;
@end

@implementation RecordingProcessorVASTPlayerViewController
- (HyBidVASTEventProcessor *)createVASTEventProcessor {
    self.recordingProcessor = [[RecordingVASTEventProcessor alloc] init];
    if (!self.createdProcessors) {
        self.createdProcessors = [NSMutableArray array];
    }
    [self.createdProcessors addObject:self.recordingProcessor];
    return self.recordingProcessor;
}

- (NSBundle *)getBundle {
    return [NSBundle bundleForClass:[PNLiteVASTPlayerViewController class]];
}
@end

// VMI-1860: keeps what the player holds when it reports a failed load, before close clears it.
@interface LoadFailureRecordingDelegate : NSObject <PNLiteVASTPlayerViewControllerDelegate>
@property (nonatomic, copy) NSArray<NSData *> *vastArrayOnFailure;
@property (nonatomic, copy) NSArray<NSData *> *modelVastArrayOnFailure;
@property (nonatomic, copy) NSArray<NSData *> *vastCachedArrayOnFailure;
@property (nonatomic, strong) NSError *error;
@property (nonatomic, assign) NSUInteger failureCount;
@end

@implementation LoadFailureRecordingDelegate
- (void)vastPlayer:(PNLiteVASTPlayerViewController *)vastPlayer didFailLoadingWithError:(NSError *)error {
    self.vastArrayOnFailure = vastPlayer.vastArray;
    self.modelVastArrayOnFailure = vastPlayer.hyBidVastModel.vastArray;
    self.vastCachedArrayOnFailure = vastPlayer.vastCachedArray;
    self.error = error;
    self.failureCount++;
}
- (void)vastPlayerDidFinishLoading:(PNLiteVASTPlayerViewController *)vastPlayer {}
- (void)vastPlayerDidStartPlaying:(PNLiteVASTPlayerViewController *)vastPlayer {}
- (void)vastPlayerDidPause:(PNLiteVASTPlayerViewController *)vastPlayer {}
- (void)vastPlayerDidComplete:(PNLiteVASTPlayerViewController *)vastPlayer {}
- (void)vastPlayerDidOpenOffer:(PNLiteVASTPlayerViewController *)vastPlayer {}
@end

@interface EventTypeRecordingVASTEventProcessor : HyBidVASTEventProcessor
@property (nonatomic, strong) NSMutableArray<HyBidVASTAdTrackingEventType> *trackedTypes;
@end

@implementation EventTypeRecordingVASTEventProcessor
- (void)trackEventWithType:(HyBidVASTAdTrackingEventType)type {
    if (!self.trackedTypes) { self.trackedTypes = [NSMutableArray array]; }
    [self.trackedTypes addObject:type];
}
@end

@interface InstrumentedVASTPlayerViewController : PNLiteVASTPlayerViewController
@property (nonatomic, assign) BOOL interceptsStateChanges;
@property (nonatomic, strong) NSMutableArray<NSNumber *> *requestedStates;
@property (nonatomic, strong) NSMutableArray<HyBidVASTAdTrackingEventType> *trackedTypes;
@property (nonatomic, assign) NSUInteger ctaStyleCount;
@end

@implementation InstrumentedVASTPlayerViewController
- (HyBidVASTEventProcessor *)createVASTEventProcessor {
    if (!self.trackedTypes) { self.trackedTypes = [NSMutableArray array]; }
    EventTypeRecordingVASTEventProcessor *processor = [[EventTypeRecordingVASTEventProcessor alloc] init];
    processor.trackedTypes = self.trackedTypes;
    return processor;
}

- (void)setState:(NSUInteger)state {
    if (!self.requestedStates) { self.requestedStates = [NSMutableArray array]; }
    [self.requestedStates addObject:@(state)];
    if (!self.interceptsStateChanges) { [super setState:state]; }
}

- (void)settingCTAStyle {
    self.ctaStyleCount += 1;
    [super settingCTAStyle];
}

- (NSBundle *)getBundle {
    return [NSBundle bundleForClass:[PNLiteVASTPlayerViewController class]];
}
@end

@interface PresentationStubViewController : UIViewController
@property (nonatomic, assign) BOOL dismissing;
@property (nonatomic, strong) UIViewController *presenter;
@property (nonatomic, strong) UIViewController *screenOnTop;
@property (nonatomic, assign) NSUInteger dismissCount;
@property (nonatomic, copy) void (^pendingDismissCompletion)(void);
@end

@implementation PresentationStubViewController
- (BOOL)isBeingDismissed { return self.dismissing || [super isBeingDismissed]; }
- (UIViewController *)presentingViewController { return self.presenter ?: [super presentingViewController]; }
- (UIViewController *)presentedViewController { return self.screenOnTop ?: [super presentedViewController]; }
- (void)dismissViewControllerAnimated:(BOOL)flag completion:(void (^)(void))completion {
    self.dismissCount += 1;
    if (self.screenOnTop) {
        self.pendingDismissCompletion = completion;
        return;
    }
    if (completion) { completion(); }
}
@end

@interface EndCardCloseRecordingDelegate : NSObject <HyBidEndCardViewDelegate>
@property (nonatomic, assign) NSUInteger closeTappedCount;
@end

@implementation EndCardCloseRecordingDelegate
- (void)endCardViewCloseButtonTapped { self.closeTappedCount += 1; }
@end

static const int kPNLiteVASTButtonPositionTopRight = 1;

@interface HyBidEndCardView (CloseTestExpose)
- (void)close;
@end

// VMI-1860: a video that never gets ready, and the icon the player picks for its content info.
@interface StalledVideoVASTPlayerViewController : RecordingProcessorVASTPlayerViewController
@property (nonatomic, assign) BOOL didSetUpContentInfo;
@property (nonatomic, assign) NSUInteger contentInfoSetupCount;
@property (nonatomic, strong) HyBidVASTIcon *contentInfoIcon;
@property (nonatomic, strong) NSURL *videoURL;
@end

@implementation StalledVideoVASTPlayerViewController
- (void)createVideoPlayerWithVideoUrl:(NSURL *)url {
    self.videoURL = url;
}
- (void)setupContentInfoView:(HyBidVASTIcon *)icon {
    self.contentInfoIcon = icon;
    self.contentInfoSetupCount++;
    self.didSetUpContentInfo = YES;
}
@end

// VMI-1860: keeps the ad a markup request hands back.
@interface LoadedAdRecordingRequestDelegate : NSObject <HyBidAdRequestDelegate>
@property (nonatomic, strong) XCTestExpectation *expectation;
@property (nonatomic, strong) HyBidAd *ad;
@property (nonatomic, strong) NSError *error;
@end

@implementation LoadedAdRecordingRequestDelegate
- (void)requestDidStart:(HyBidAdRequest *)request {}
- (void)request:(HyBidAdRequest *)request didLoadWithAd:(HyBidAd *)ad {
    self.ad = ad;
    [self.expectation fulfill];
}
- (void)request:(HyBidAdRequest *)request didFailWithError:(NSError *)error {
    self.error = error;
    [self.expectation fulfill];
}
@end

// VMI-1860: records which source loadAdModel picked, without loading it.
@interface LoadSourceRecordingVASTPlayerViewController : PNLiteVASTPlayerViewController
@property (nonatomic, strong) HyBidVideoAdCacheItem *loadedCacheItem;
@property (nonatomic, copy) NSString *loadedVastString;
@property (nonatomic, assign) BOOL didLoadVastString;
@end

@implementation LoadSourceRecordingVASTPlayerViewController
- (void)loadWithVideoAdCacheItem:(HyBidVideoAdCacheItem *)videoAdCacheItem {
    self.loadedCacheItem = videoAdCacheItem;
}
- (void)loadWithVastString:(NSString *)vast {
    self.loadedVastString = vast;
    self.didLoadVastString = YES;
}
@end

@interface PNLiteVASTPlayerViewControllerTests : XCTestCase
- (HyBidAd *)automaticClickAdFromTestBundle;
- (HyBidAd *)automaticClickAdFromTestBundleWithRemoteConfigs:(NSDictionary *)remoteConfigs;
- (HyBidVASTAd *)vastAdFromAd:(HyBidAd *)ad;
- (PNLiteVASTPlayerViewController *)automaticClickControllerWithProcessor:(HyBidVASTEventProcessor *)processor
                                                                  delegate:(NSObject<PNLiteVASTPlayerViewControllerDelegate> *)delegate;
- (PNLiteVASTPlayerViewController *)automaticClickControllerWithProcessor:(HyBidVASTEventProcessor *)processor
                                                                  delegate:(NSObject<PNLiteVASTPlayerViewControllerDelegate> *)delegate
                                                             remoteConfigs:(NSDictionary *)remoteConfigs;
- (NSArray<NSString *> *)trackingClickURLsForController:(PNLiteVASTPlayerViewController *)controller;
- (void)verifyAutomaticClickTrackingWithInvocations:(void (^)(PNLiteVASTPlayerViewController *controller))invocations
                               delegateVerification:(void (^)(NSObject<PNLiteVASTPlayerViewControllerDelegate> *delegate))delegateVerification;
- (HyBidEndCardView *)automaticClickEndCardViewWithDelegate:(NSObject<HyBidEndCardViewDelegate> *)delegate
                                                  processor:(HyBidVASTEventProcessor *)processor
                                      shouldTriggerAdClick:(BOOL)shouldTriggerAdClick;
- (HyBidEndCardView *)automaticClickEndCardViewWithDelegate:(NSObject<HyBidEndCardViewDelegate> *)delegate
                                                  processor:(HyBidVASTEventProcessor *)processor
                                      shouldTriggerAdClick:(BOOL)shouldTriggerAdClick
                                    hasTrackedEndCardClick:(BOOL)hasTrackedEndCardClick
                                      hasTrackedVideoClick:(BOOL)hasTrackedVideoClick
                                      hasTrackedCompanionClickEvent:(BOOL)hasTrackedCompanionClickEvent
                                  hasTrackedCompanionClick:(BOOL)hasTrackedCompanionClick;
- (HyBidEndCardView *)automaticClickEndCardViewContinuingFromController:(PNLiteVASTPlayerViewController *)controller
                                                              processor:(HyBidVASTEventProcessor *)processor
                                                  shouldTriggerAdClick:(BOOL)shouldTriggerAdClick
                                                hasTrackedEndCardClick:(BOOL)hasTrackedEndCardClick;
- (HyBidEndCardView *)automaticClickEndCardViewWithAd:(HyBidAd *)ad
                                             delegate:(NSObject<HyBidEndCardViewDelegate> *)delegate
                                            processor:(HyBidVASTEventProcessor *)processor
                                 shouldTriggerAdClick:(BOOL)shouldTriggerAdClick
                               hasTrackedEndCardClick:(BOOL)hasTrackedEndCardClick
                                 hasTrackedVideoClick:(BOOL)hasTrackedVideoClick
                                 hasTrackedCompanionClickEvent:(BOOL)hasTrackedCompanionClickEvent
                             hasTrackedCompanionClick:(BOOL)hasTrackedCompanionClick;
- (HyBidEndCardView *)endCardViewOfClass:(Class)viewClass
                                      ad:(HyBidAd *)ad
                                  vastAd:(HyBidVASTAd *)vastAd
                                delegate:(NSObject<HyBidEndCardViewDelegate> *)delegate
                          viewController:(UIViewController *)viewController
                  hasTrackedEndCardClick:(BOOL)hasTrackedEndCardClick
                    hasTrackedVideoClick:(BOOL)hasTrackedVideoClick
                    hasTrackedCompanionClickEvent:(BOOL)hasTrackedCompanionClickEvent
                hasTrackedCompanionClick:(BOOL)hasTrackedCompanionClick;
- (HyBidEndCardView *)suppressedAutoClickEndCardViewWithDelegate:(NSObject<HyBidEndCardViewDelegate> *)delegate
                                                       processor:(HyBidVASTEventProcessor *)processor;
- (HyBidEndCardView *)endCardViewWithSuppressAutoClickValue:(id)suppressAutoClickValue
                                                   delegate:(NSObject<HyBidEndCardViewDelegate> *)delegate
                                                  processor:(HyBidVASTEventProcessor *)processor;
@end

// Answers every https://wrapped.vmi1893.test request with vast_linear.xml and records the requested URL.
@interface WrappedVASTURLProtocol : NSURLProtocol
@property (class, nonatomic, strong) NSMutableArray<NSString *> *requestedURLs;
@end

@implementation WrappedVASTURLProtocol

static NSMutableArray<NSString *> *wrappedVASTRequestedURLs;

+ (NSMutableArray<NSString *> *)requestedURLs { return wrappedVASTRequestedURLs; }
+ (void)setRequestedURLs:(NSMutableArray<NSString *> *)requestedURLs { wrappedVASTRequestedURLs = requestedURLs; }

+ (BOOL)canInitWithRequest:(NSURLRequest *)request {
    return [request.URL.host isEqualToString:@"wrapped.vmi1893.test"];
}

+ (NSURLRequest *)canonicalRequestForRequest:(NSURLRequest *)request {
    return request;
}

- (void)startLoading {
    [WrappedVASTURLProtocol.requestedURLs addObject:self.request.URL.absoluteString];
    NSString *path = [[NSBundle bundleForClass:[self class]] pathForResource:@"vast_linear" ofType:@"xml"];
    NSHTTPURLResponse *response = [[NSHTTPURLResponse alloc] initWithURL:self.request.URL statusCode:200 HTTPVersion:@"HTTP/1.1" headerFields:nil];
    [self.client URLProtocol:self didReceiveResponse:response cacheStoragePolicy:NSURLCacheStorageNotAllowed];
    [self.client URLProtocol:self didLoadData:[NSData dataWithContentsOfFile:path]];
    [self.client URLProtocolDidFinishLoading:self];
}

- (void)stopLoading {}

@end

// VMI-1946: a host view controller that reports how it disappears, as UIKit does when a screen covers it or it is dismissed
@interface CoverTestHostViewController : UIViewController
@property (nonatomic, assign) BOOL stubbedBeingDismissed;
@property (nonatomic, assign) BOOL stubbedBeingPresented;
@property (nonatomic, strong) UIViewController *stubbedPresentedViewController;
@end

@implementation CoverTestHostViewController
- (BOOL)isBeingDismissed { return self.stubbedBeingDismissed; }
- (BOOL)isBeingPresented { return self.stubbedBeingPresented; }
- (UIViewController *)presentedViewController { return self.stubbedPresentedViewController; }
@end

// VMI-1946: records which VAST events the player tracks, through every processor it creates (close makes a new one)
@interface EventTypeRecordingProcessor : HyBidVASTEventProcessor
@property (nonatomic, weak) NSMutableArray<NSString *> *trackedTypes;
@end

@implementation EventTypeRecordingProcessor
- (void)trackEventWithType:(HyBidVASTAdTrackingEventType)type {
    [self.trackedTypes addObject:type];
}
@end

@interface EventTypeRecordingVASTPlayerViewController : PNLiteVASTPlayerViewController
@property (nonatomic, strong) NSMutableArray<NSString *> *trackedTypes;
@property (nonatomic, assign) NSInteger startAdSessionCount;
@end

@implementation EventTypeRecordingVASTPlayerViewController
- (HyBidVASTEventProcessor *)createVASTEventProcessor {
    if (!self.trackedTypes) { self.trackedTypes = [NSMutableArray array]; }
    EventTypeRecordingProcessor *processor = [[EventTypeRecordingProcessor alloc] init];
    processor.trackedTypes = self.trackedTypes;
    return processor;
}
// The pause tracker is only sent once playback has started
- (Float64)currentPlaybackTime { return 5.0; }
// play starts an OM session each time, a resume must not
- (void)startAdSession {
    self.startAdSessionCount += 1;
    [super startAdSession];
}
- (NSBundle *)getBundle {
    return [NSBundle bundleForClass:[PNLiteVASTPlayerViewController class]];
}
@end

// VMI-1946: counts the focus changes the interruption handler sends to the overlay
@interface FocusCountingInterruptionDelegate : NSObject <HyBidInterruptionDelegate>
@property (nonatomic, assign) NSInteger adHasFocusCount;
@property (nonatomic, assign) NSInteger adHasNoFocusCount;
@end

@implementation FocusCountingInterruptionDelegate
- (void)adHasFocus { self.adHasFocusCount += 1; }
- (void)adHasNoFocus { self.adHasNoFocusCount += 1; }
@end

// VMI-1946: fullscreen ad view controllers that report being dismissed, as UIKit does when the app or the ad dismisses them.
// They add no ivars, so a real view controller (loaded from the SDK bundle's nib) can take the class.
static char kStubbedBeingDismissedKey;
static void PNLiteTestSetBeingDismissed(UIViewController *viewController, BOOL beingDismissed) {
    objc_setAssociatedObject(viewController, &kStubbedBeingDismissedKey, @(beingDismissed), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

@interface DismissReportingInterstitialViewController : PNLiteVASTPlayerInterstitialViewController
@end
@implementation DismissReportingInterstitialViewController
- (BOOL)isBeingDismissed { return [objc_getAssociatedObject(self, &kStubbedBeingDismissedKey) boolValue]; }
@end

@interface DismissReportingRewardedViewController : PNLiteVASTPlayerRewardedViewController
@end
@implementation DismissReportingRewardedViewController
- (BOOL)isBeingDismissed { return [objc_getAssociatedObject(self, &kStubbedBeingDismissedKey) boolValue]; }
@end

// VMI-1842: https://failing.vmi1842.test/<case> answers like a Wrapper target that can't be loaded.
@interface FailingWrapperTargetURLProtocol : NSURLProtocol
@property (atomic, assign) BOOL stopped;
@end

// VMI-1919: requests to /broken-then-offline so far.
static NSInteger FailingWrapperTargetBrokenThenOfflineRequests = 0;

@implementation FailingWrapperTargetURLProtocol

+ (BOOL)canInitWithRequest:(NSURLRequest *)request {
    return [request.URL.host isEqualToString:@"failing.vmi1842.test"];
}

+ (NSURLRequest *)canonicalRequestForRequest:(NSURLRequest *)request {
    return request;
}

- (void)startLoading {
    NSString *failure = self.request.URL.lastPathComponent;
    if ([failure isEqualToString:@"slow-wrapper"]) {
        // Answers late with a Wrapper of its own, whose target then times out.
        NSData *body = [@"<VAST version=\"4.2\"><Ad id=\"w2\"><Wrapper><AdSystem>Test</AdSystem>"
                        "<VASTAdTagURI>https://failing.vmi1842.test/slow-timeout</VASTAdTagURI>"
                        "<Error><![CDATA[https://example.com/w2/error?reason=[ERRORCODE]]]></Error>"
                        "</Wrapper></Ad></VAST>" dataUsingEncoding:NSUTF8StringEncoding];
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.3 * NSEC_PER_SEC)), dispatch_get_global_queue(QOS_CLASS_DEFAULT, 0), ^{
            if (self.stopped) { return; }
            NSHTTPURLResponse *response = [[NSHTTPURLResponse alloc] initWithURL:self.request.URL statusCode:200 HTTPVersion:@"HTTP/1.1" headerFields:nil];
            [self.client URLProtocol:self didReceiveResponse:response cacheStoragePolicy:NSURLCacheStorageNotAllowed];
            [self.client URLProtocol:self didLoadData:body];
            [self.client URLProtocolDidFinishLoading:self];
        });
        return;
    }
    if ([failure isEqualToString:@"slow-timeout"]) {
        // Answers after the player's load timeout.
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.5 * NSEC_PER_SEC)), dispatch_get_global_queue(QOS_CLASS_DEFAULT, 0), ^{
            if (self.stopped) { return; }
            [self.client URLProtocol:self didFailWithError:[NSError errorWithDomain:NSURLErrorDomain code:NSURLErrorTimedOut userInfo:nil]];
        });
        return;
    }
    if ([failure isEqualToString:@"hang"]) {
        // VMI-1919: an ad server that never answers.
        return;
    }
    if ([failure isEqualToString:@"broken-then-offline"]) {
        // VMI-1919: answers broken XML, a second request finds no connection. VMI-1914: there must be no second request.
        NSInteger request;
        @synchronized ([FailingWrapperTargetURLProtocol class]) {
            request = FailingWrapperTargetBrokenThenOfflineRequests++;
        }
        if (request > 0) {
            [self.client URLProtocol:self didFailWithError:[NSError errorWithDomain:NSURLErrorDomain code:NSURLErrorNotConnectedToInternet userInfo:nil]];
            return;
        }
        NSHTTPURLResponse *response = [[NSHTTPURLResponse alloc] initWithURL:self.request.URL statusCode:200 HTTPVersion:@"HTTP/1.1" headerFields:nil];
        [self.client URLProtocol:self didReceiveResponse:response cacheStoragePolicy:NSURLCacheStorageNotAllowed];
        [self.client URLProtocol:self didLoadData:[@"<VAST version=\"4.2\"><Ad>" dataUsingEncoding:NSUTF8StringEncoding]];
        [self.client URLProtocolDidFinishLoading:self];
        return;
    }
    NSArray<NSString *> *pathComponents = self.request.URL.pathComponents;
    if (pathComponents.count == 3 && [pathComponents[1] isEqualToString:@"slow-wrapper"]) {
        // VMI-1919: /slow-wrapper/<n> answers after 0.7s with Wrapper w<n> to /slow-wrapper/<n + 1>, a chain without end.
        NSInteger n = failure.integerValue;
        NSString *vast = [NSString stringWithFormat:@"<VAST version=\"4.2\"><Ad><Wrapper><AdSystem>Test</AdSystem>"
                          "<VASTAdTagURI>https://failing.vmi1842.test/slow-wrapper/%ld</VASTAdTagURI>"
                          "<Error><![CDATA[https://example.com/w%ld/error?reason=[ERRORCODE]]]></Error>"
                          "</Wrapper></Ad></VAST>", (long)(n + 1), (long)n];
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.7 * NSEC_PER_SEC)), dispatch_get_global_queue(QOS_CLASS_DEFAULT, 0), ^{
            if (self.stopped) { return; }
            NSHTTPURLResponse *response = [[NSHTTPURLResponse alloc] initWithURL:self.request.URL statusCode:200 HTTPVersion:@"HTTP/1.1" headerFields:nil];
            [self.client URLProtocol:self didReceiveResponse:response cacheStoragePolicy:NSURLCacheStorageNotAllowed];
            [self.client URLProtocol:self didLoadData:[vast dataUsingEncoding:NSUTF8StringEncoding]];
            [self.client URLProtocolDidFinishLoading:self];
        });
        return;
    }
    NSDictionary<NSString *, NSNumber *> *errorCodes = @{@"timeout": @(NSURLErrorTimedOut), @"offline": @(NSURLErrorNotConnectedToInternet)};
    if (errorCodes[failure]) {
        [self.client URLProtocol:self didFailWithError:[NSError errorWithDomain:NSURLErrorDomain code:errorCodes[failure].integerValue userInfo:nil]];
        return;
    }
    NSInteger statusCode = failure.integerValue;
    NSHTTPURLResponse *response = [[NSHTTPURLResponse alloc] initWithURL:self.request.URL statusCode:statusCode HTTPVersion:@"HTTP/1.1" headerFields:nil];
    [self.client URLProtocol:self didReceiveResponse:response cacheStoragePolicy:NSURLCacheStorageNotAllowed];
    if (statusCode != 204) {
        [self.client URLProtocol:self didLoadData:[@"<html>error</html>" dataUsingEncoding:NSUTF8StringEncoding]];
    }
    [self.client URLProtocolDidFinishLoading:self];
}

- (void)stopLoading {
    self.stopped = YES;
}

@end

// Stands for the app's NSURLSession.sharedSession: answers https://failing.vmi1842.test requests with an Inline ad and
// records them. Registered with NSURLProtocol, so only the shared session sees it.
@interface AppSharedSessionURLProtocol : NSURLProtocol
@property (class, nonatomic, strong) NSMutableArray<NSString *> *requestedURLs;
@end

@implementation AppSharedSessionURLProtocol

static NSMutableArray<NSString *> *appSharedSessionRequestedURLs;

+ (NSMutableArray<NSString *> *)requestedURLs { return appSharedSessionRequestedURLs; }
+ (void)setRequestedURLs:(NSMutableArray<NSString *> *)requestedURLs { appSharedSessionRequestedURLs = requestedURLs; }

+ (BOOL)canInitWithRequest:(NSURLRequest *)request {
    return [request.URL.host isEqualToString:@"failing.vmi1842.test"];
}

+ (NSURLRequest *)canonicalRequestForRequest:(NSURLRequest *)request {
    return request;
}

- (void)startLoading {
    @synchronized ([AppSharedSessionURLProtocol class]) {
        [AppSharedSessionURLProtocol.requestedURLs addObject:self.request.URL.absoluteString];
    }
    NSString *path = [[NSBundle bundleForClass:[self class]] pathForResource:@"vast_linear" ofType:@"xml"];
    NSHTTPURLResponse *response = [[NSHTTPURLResponse alloc] initWithURL:self.request.URL statusCode:200 HTTPVersion:@"HTTP/1.1" headerFields:nil];
    [self.client URLProtocol:self didReceiveResponse:response cacheStoragePolicy:NSURLCacheStorageNotAllowed];
    [self.client URLProtocol:self didLoadData:[NSData dataWithContentsOfFile:path]];
    [self.client URLProtocolDidFinishLoading:self];
}

- (void)stopLoading {}

@end

@implementation PNLiteVASTPlayerViewControllerTests

// MARK: - resumeAd recovery path (VMI-1641)
// Covers the branch that resumes a stalled player when the state machine is
// already in PLAY (app was backgrounded during buffering, so [player play] was a no-op).

- (PNLiteVASTPlayerViewController *)controllerInPlayStateWithPlayer:(AVPlayer *)player shown:(BOOL)shown {
    PNLiteVASTPlayerViewController *controller = [[PNLiteVASTPlayerViewController alloc] init];
    controller.player = player;
    controller.shown = shown;
    controller.currentState = kPNLiteVASTPlayerStatePlay;
    return controller;
}

- (void)test_resumeAd_whenPlayStateStalledAndShown_callsPlay {
    AVPlayer *mockPlayer = mock([AVPlayer class]);
    [given([mockPlayer rate]) willReturnFloat:0.0f];
    PNLiteVASTPlayerViewController *controller = [self controllerInPlayStateWithPlayer:mockPlayer shown:YES];

    [controller resumeAd];
    // Reset before dealloc
    controller.shown = NO;

    [(AVPlayer *)verify(mockPlayer) play];
}

- (void)test_resumeAd_whenAlreadyPlaying_doesNotCallPlay {
    AVPlayer *mockPlayer = mock([AVPlayer class]);
    [given([mockPlayer rate]) willReturnFloat:1.0f];
    PNLiteVASTPlayerViewController *controller = [self controllerInPlayStateWithPlayer:mockPlayer shown:YES];

    [controller resumeAd];
    // Reset before dealloc
    controller.shown = NO;

    [(AVPlayer *)verifyCount(mockPlayer, never()) play];
}

- (void)test_resumeAd_whenNotShown_doesNotCallPlay {
    AVPlayer *mockPlayer = mock([AVPlayer class]);
    [given([mockPlayer rate]) willReturnFloat:0.0f];
    PNLiteVASTPlayerViewController *controller = [self controllerInPlayStateWithPlayer:mockPlayer shown:NO];

    [controller resumeAd];

    [(AVPlayer *)verifyCount(mockPlayer, never()) play];
}

- (void)test_gettingTrackingAndThroughClickURL_decodesClickThroughFromInlineSample {
    // Given: a real sample file with encoded ClickThrough URL
    NSData *vastData = [[self readFromTxtFileNamed:@"vast_4_20_example"] dataUsingEncoding:NSUTF8StringEncoding];
    XCTAssertNotNil(vastData, @"vast_4_20_example.xml must exist in test bundle!");

    PNLiteVASTPlayerViewController *controller = [[PNLiteVASTPlayerViewController alloc] init];
    [controller setValue:@[vastData] forKey:@"vastArray"];
    NSDictionary *result = [controller gettingTrackingAndThroughClickURL];
    NSString *throughClickURL = result[@"throughClickURL"];

    XCTAssertEqualObjects(throughClickURL, @"https://ams.creativecdn.com/ad/clicks?ed_vast-clicked-area=companionAd&tk=UCQADTAsqiLrO6Km0KU90BJ9daAitZRhqz2lrE-8jW2quI0M-3tEngc9em2FnfBeKmRCneTeXrdFxKwx0oKJ5YsozRkRAky8308A_WkGrUYnNRFmevlwVdLTx4LVn2KQQPJ2e8Q0Mb36rFCkJLO463FZOLsgskLaaT-Txuih2o1oj0w_nh6GSuNpn_VzBlt9sjTApyOjSl8fTJW9UvM8W9ABsRPUR8lEkx7K3Xdo0h9Ua-gUE__ijkOHdjH5jfvKwmAKpDvRL9BB5KDlpZAkpVU82sMtDVrT3mVb99SShMC3ccDTDBTZwfHTqcOfT8KdUKsFESuq4BnRAwE78vw-u85Xbq90qNiAmmA-XlAqg46XOJm2Dvtxlge5Vxrdzv9eg27lGexRWP__OOQY9yqDWhV9yk0eTHUSFL6Ljo92qDulpswt72xANHFFIfFz4B5J9kTjU6KpmXY7IGiRzWjdCln9WZRA8c4TmP8xaxSIAh1NHeNG4PBnXSdMxvdj-4B44a3rnkkgb7WQhRTKva2W6Yiw-Xqntkbz_LDhS7KldNAx195i0VZaLoo0VucI15AzNEyUjaDUJQ2DN1DV6Hj4HXB5d5aOWU0wewO3DcFv7hpZgQ_C7nbNqRNXqAel0uLj");
}

- (void)test_gettingTrackingAndThroughClickURL_decodesClickThroughFromWrapperSample {
    // Given: a real sample file with encoded ClickThrough URL
    NSData *vastData = [[self readFromTxtFileNamed:@"vast_wrapper"] dataUsingEncoding:NSUTF8StringEncoding];
    XCTAssertNotNil(vastData, @"vast_4_20_example.xml must exist in test bundle!");

    PNLiteVASTPlayerViewController *controller = [[PNLiteVASTPlayerViewController alloc] init];
    [controller setValue:@[vastData] forKey:@"vastArray"];
    NSDictionary *result = [controller gettingTrackingAndThroughClickURL];
    NSString *throughClickURL = result[@"throughClickURL"];

    XCTAssertEqualObjects(throughClickURL, @"https://ams.creativecdn.com/ad/clicks?ed_vast-clicked-area=companionAd&tk=UCQADTAsqiLrO6Km0KU90BJ9daAitZRhqz2lrE-8jW2quI0M-3tEngc9em2FnfBeKmRCneTeXrdFxKwx0oKJ5YsozRkRAky8308A_WkGrUYnNRFmevlwVdLTx4LVn2KQQPJ2e8Q0Mb36rFCkJLO463FZOLsgskLaaT-Txuih2o1oj0w_nh6GSuNpn_VzBlt9sjTApyOjSl8fTJW9UvM8W9ABsRPUR8lEkx7K3Xdo0h9Ua-gUE__ijkOHdjH5jfvKwmAKpDvRL9BB5KDlpZAkpVU82sMtDVrT3mVb99SShMC3ccDTDBTZwfHTqcOfT8KdUKsFESuq4BnRAwE78vw-u85Xbq90qNiAmmA-XlAqg46XOJm2Dvtxlge5Vxrdzv9eg27lGexRWP__OOQY9yqDWhV9yk0eTHUSFL6Ljo92qDulpswt72xANHFFIfFz4B5J9kTjU6KpmXY7IGiRzWjdCln9WZRA8c4TmP8xaxSIAh1NHeNG4PBnXSdMxvdj-4B44a3rnkkgb7WQhRTKva2W6Yiw-Xqntkbz_LDhS7KldNAx195i0VZaLoo0VucI15AzNEyUjaDUJQ2DN1DV6Hj4HXB5d5aOWU0wewO3DcFv7hpZgQ_C7nbNqRNXqAel0uLj");
}

- (void)test_init_createsController {
    PNLiteVASTPlayerViewController *controller = [[PNLiteVASTPlayerViewController alloc] init];
    XCTAssertNotNil(controller);
}

- (void)test_gettingTrackingAndThroughClickURL_emptyVastArray_doesNotCrash {
    // With empty vastArray, implementation may return nil; we only assert it doesn't crash
    PNLiteVASTPlayerViewController *controller = [[PNLiteVASTPlayerViewController alloc] init];
    [controller setValue:@[] forKey:@"vastArray"];
    NSDictionary *result = [controller gettingTrackingAndThroughClickURL];
    (void)result;
}

- (void)test_gettingTrackingAndThroughClickURL_withVastCachedArray_returnsTrackers {
    // Cover branch that uses vastCachedArray (vs vastArray)
    NSString *vastString = [self readFromTxtFileNamed:@"vast_4_20_example"];
    if (!vastString) { return; }
    NSData *vastData = [vastString dataUsingEncoding:NSUTF8StringEncoding];
    PNLiteVASTPlayerViewController *controller = [[PNLiteVASTPlayerViewController alloc] init];
    [controller setValue:@[vastData] forKey:@"vastCachedArray"];
    NSDictionary *result = [controller gettingTrackingAndThroughClickURL];
    XCTAssertNotNil(result);
    (void)result[@"throughClickURL"];
    (void)result[@"trackingClickURLs"];
}

- (void)test_trackClickForSKOverlay_repeatedPresentation_sendsVASTClickOnce {
    [self verifyAutomaticClickTrackingWithInvocations:^(PNLiteVASTPlayerViewController *controller) {
        [controller trackClickForSKOverlayWithClickType:HyBidSKOverlayAutomaticCLickVideo isFirstPresentation:YES];
        [controller trackClickForSKOverlayWithClickType:HyBidSKOverlayAutomaticCLickVideo isFirstPresentation:NO];
    } delegateVerification:^(NSObject<PNLiteVASTPlayerViewControllerDelegate> *delegate) {
        [verifyCount(delegate, times(2)) vastPlayerDidShowSKOverlayWithClickType:HyBidSKOverlayAutomaticCLickVideo];
    }];
}

- (void)test_trackClickForAutoStorekit_repeatedPresentation_sendsVASTClickOnce {
    [self verifyAutomaticClickTrackingWithInvocations:^(PNLiteVASTPlayerViewController *controller) {
        [controller trackClickForAutoStorekit:HyBidStorekitAutomaticClickVideo];
        [controller trackClickForAutoStorekit:HyBidStorekitAutomaticClickDefaultEndCard];
    } delegateVerification:^(NSObject<PNLiteVASTPlayerViewControllerDelegate> *delegate) {
        [verifyCount(delegate, times(1)) vastPlayerDidShowStorekitWithClickType:HyBidStorekitAutomaticClickVideo];
        [verifyCount(delegate, times(1)) vastPlayerDidShowStorekitWithClickType:HyBidStorekitAutomaticClickDefaultEndCard];
    }];
}

// VMI-1700: AutoStoreKit and SKOverlay share one latch per tracker group, whichever fires first.
- (void)test_autoStorekitThenSKOverlay_sendsVASTClickOnce {
    [self verifyAutomaticClickTrackingWithInvocations:^(PNLiteVASTPlayerViewController *controller) {
        [controller trackClickForAutoStorekit:HyBidStorekitAutomaticClickVideo];
        [controller trackClickForSKOverlayWithClickType:HyBidSKOverlayAutomaticCLickVideo isFirstPresentation:YES];
    } delegateVerification:^(NSObject<PNLiteVASTPlayerViewControllerDelegate> *delegate) {
        [verifyCount(delegate, times(1)) vastPlayerDidShowStorekitWithClickType:HyBidStorekitAutomaticClickVideo];
        [verifyCount(delegate, times(1)) vastPlayerDidShowSKOverlayWithClickType:HyBidSKOverlayAutomaticCLickVideo];
    }];
}

// VMI-1681: suppress_auto_click silences the SKOverlay and AutoStoreKit auto-click paths.

- (void)test_trackClickForSKOverlay_whenSuppressAutoClickEnabled_sendsNoClick {
    [self verifyAutomaticClickTrackingWithRemoteConfigs:@{kSuppressAutoClickConfigKey: @YES}
                                  expectedTrackedClicks:0
                                            invocations:^(PNLiteVASTPlayerViewController *controller) {
        [controller trackClickForSKOverlayWithClickType:HyBidSKOverlayAutomaticCLickVideo isFirstPresentation:YES];
    } delegateVerification:^(NSObject<PNLiteVASTPlayerViewControllerDelegate> *delegate) {
        [verifyCount(delegate, never()) vastPlayerDidShowSKOverlayWithClickType:HyBidSKOverlayAutomaticCLickVideo];
    }];
}

- (void)test_trackClickForAutoStorekit_whenSuppressAutoClickEnabled_sendsNoClick {
    [self verifyAutomaticClickTrackingWithRemoteConfigs:@{kSuppressAutoClickConfigKey: @YES}
                                  expectedTrackedClicks:0
                                            invocations:^(PNLiteVASTPlayerViewController *controller) {
        [controller trackClickForAutoStorekit:HyBidStorekitAutomaticClickVideo];
    } delegateVerification:^(NSObject<PNLiteVASTPlayerViewControllerDelegate> *delegate) {
        [verifyCount(delegate, never()) vastPlayerDidShowStorekitWithClickType:HyBidStorekitAutomaticClickVideo];
    }];
}

- (void)test_trackClickForSKOverlay_whenSuppressAutoClickDisabled_sendsClick {
    [self verifyAutomaticClickTrackingWithRemoteConfigs:@{kSuppressAutoClickConfigKey: @NO}
                                  expectedTrackedClicks:1
                                            invocations:^(PNLiteVASTPlayerViewController *controller) {
        [controller trackClickForSKOverlayWithClickType:HyBidSKOverlayAutomaticCLickVideo isFirstPresentation:YES];
    } delegateVerification:^(NSObject<PNLiteVASTPlayerViewControllerDelegate> *delegate) {
        [verifyCount(delegate, times(1)) vastPlayerDidShowSKOverlayWithClickType:HyBidSKOverlayAutomaticCLickVideo];
    }];
}

- (void)test_endCardAutoStorekit_whenSuppressAutoClickEnabled_sendsNoClick {
    HyBidVASTEventProcessor *processor = mock([HyBidVASTEventProcessor class]);
    NSObject<HyBidEndCardViewDelegate> *delegate = mockProtocol(@protocol(HyBidEndCardViewDelegate));
    HyBidEndCardView *endCardView = [self suppressedAutoClickEndCardViewWithDelegate:delegate processor:processor];

    [endCardView fireClicksForAutoStorekit];

    [verifyCount(processor, never()) sendCompanionClickTrackingURLs:endCardView.endCard.clickTrackings];
    [verifyCount(delegate, never()) endCardViewAutoStorekitClicked:NO
                                                         clickType:HyBidStorekitAutomaticClickDefaultEndCard];
}

- (void)test_endCardSKOverlay_whenSuppressAutoClickEnabled_sendsNoClick {
    HyBidVASTEventProcessor *processor = mock([HyBidVASTEventProcessor class]);
    NSObject<HyBidEndCardViewDelegate> *delegate = mockProtocol(@protocol(HyBidEndCardViewDelegate));
    HyBidEndCardView *endCardView = [self suppressedAutoClickEndCardViewWithDelegate:delegate processor:processor];

    [endCardView skOverlayDidShowOnCreative:YES];

    [verifyCount(processor, never()) sendCompanionClickTrackingURLs:endCardView.endCard.clickTrackings];
    [verifyCount(delegate, never()) endCardViewSKOverlayClicked:NO
                                                      clickType:HyBidSKOverlayAutomaticCLickDefaultEndCard
                                            isFirstPresentation:YES];
}

// VMI-1681: suppression must silence the auto-click only — a real user click still counts.
- (void)test_endCardUserClick_afterSuppressedAutoStorekit_stillTriggersAdClick {
    HyBidVASTEventProcessor *processor = mock([HyBidVASTEventProcessor class]);
    NSObject<HyBidEndCardViewDelegate> *delegate = mockProtocol(@protocol(HyBidEndCardViewDelegate));
    HyBidEndCardView *endCardView = [self automaticClickEndCardViewWithAd:[self automaticClickAdFromTestBundleWithRemoteConfigs:@{kSuppressAutoClickConfigKey: @YES}]
                                                                delegate:delegate
                                                               processor:processor
                                                    shouldTriggerAdClick:YES
                                                  hasTrackedEndCardClick:NO
                                                    hasTrackedVideoClick:NO
                                                    hasTrackedCompanionClickEvent:NO
                                                hasTrackedCompanionClick:NO];

    [endCardView fireClicksForAutoStorekit];
    [endCardView endCardViewClicked];

    [verifyCount(delegate, never()) endCardViewAutoStorekitClicked:YES
                                                         clickType:HyBidStorekitAutomaticClickCustomEndCard];
    [verifyCount(delegate, times(1)) endCardViewClicked:YES aakCustomClickAd:(id)anything()];
}

// VMI-1681: suppression holds across the VMI-1673 AutoStoreKit x SKOverlay toggle matrix (all four combinations).
- (void)test_automaticClickPaths_whenSuppressAutoClickEnabled_sendNoClickAcrossToggleMatrix {
    [self verifyToggleMatrixWithSuppressAutoClickValue:@YES expectedTrackedClicks:0];
}

// VMI-1700: the AutoStoreKit/SKOverlay toggles alone must not suppress — one beacon per ad view across both auto-click sources in every combination.
- (void)test_automaticClickPaths_whenSuppressAutoClickDisabled_sendClickAcrossToggleMatrix {
    [self verifyToggleMatrixWithSuppressAutoClickValue:@NO expectedTrackedClicks:1];
}

- (void)test_trackClickForAutoStorekit_whenSuppressAutoClickDisabled_sendsClick {
    [self verifyAutomaticClickTrackingWithRemoteConfigs:@{kSuppressAutoClickConfigKey: @NO}
                                  expectedTrackedClicks:1
                                            invocations:^(PNLiteVASTPlayerViewController *controller) {
        [controller trackClickForAutoStorekit:HyBidStorekitAutomaticClickVideo];
    } delegateVerification:^(NSObject<PNLiteVASTPlayerViewControllerDelegate> *delegate) {
        [verifyCount(delegate, times(1)) vastPlayerDidShowStorekitWithClickType:HyBidStorekitAutomaticClickVideo];
    }];
}

// VMI-1681: a structurally invalid suppress_auto_click must not crash and must leave today's behaviour intact.
- (void)test_trackClickForAutoStorekit_whenSuppressAutoClickIsNonBooleanObject_sendsClick {
    [self verifyAutomaticClickTrackingWithRemoteConfigs:@{kSuppressAutoClickConfigKey: @{@"unexpected": @"object"}}
                                  expectedTrackedClicks:1
                                            invocations:^(PNLiteVASTPlayerViewController *controller) {
        [controller trackClickForAutoStorekit:HyBidStorekitAutomaticClickVideo];
    } delegateVerification:^(NSObject<PNLiteVASTPlayerViewControllerDelegate> *delegate) {
        [verifyCount(delegate, times(1)) vastPlayerDidShowStorekitWithClickType:HyBidStorekitAutomaticClickVideo];
    }];
}

- (void)test_trackClickForSKOverlay_whenSuppressAutoClickIsNull_sendsClick {
    [self verifyAutomaticClickTrackingWithRemoteConfigs:@{kSuppressAutoClickConfigKey: [NSNull null]}
                                  expectedTrackedClicks:1
                                            invocations:^(PNLiteVASTPlayerViewController *controller) {
        [controller trackClickForSKOverlayWithClickType:HyBidSKOverlayAutomaticCLickVideo isFirstPresentation:YES];
    } delegateVerification:^(NSObject<PNLiteVASTPlayerViewControllerDelegate> *delegate) {
        [verifyCount(delegate, times(1)) vastPlayerDidShowSKOverlayWithClickType:HyBidSKOverlayAutomaticCLickVideo];
    }];
}

// VMI-1681: a string-typed boolean still coerces, so a stringified config value suppresses rather than silently firing.
- (void)test_trackClickForAutoStorekit_whenSuppressAutoClickIsBooleanString_sendsNoClick {
    [self verifyAutomaticClickTrackingWithRemoteConfigs:@{kSuppressAutoClickConfigKey: @"true"}
                                  expectedTrackedClicks:0
                                            invocations:^(PNLiteVASTPlayerViewController *controller) {
        [controller trackClickForAutoStorekit:HyBidStorekitAutomaticClickVideo];
    } delegateVerification:^(NSObject<PNLiteVASTPlayerViewControllerDelegate> *delegate) {
        [verifyCount(delegate, never()) vastPlayerDidShowStorekitWithClickType:HyBidStorekitAutomaticClickVideo];
    }];
}

- (void)test_endCardAutoStorekit_whenSuppressAutoClickDisabled_sendsClick {
    HyBidVASTEventProcessor *processor = mock([HyBidVASTEventProcessor class]);
    NSObject<HyBidEndCardViewDelegate> *delegate = mockProtocol(@protocol(HyBidEndCardViewDelegate));
    HyBidEndCardView *endCardView = [self endCardViewWithSuppressAutoClickValue:@NO delegate:delegate processor:processor];

    [endCardView fireClicksForAutoStorekit];

    [verifyCount(processor, times(1)) sendCompanionClickTrackingURLs:endCardView.endCard.clickTrackings];
    [verifyCount(delegate, times(1)) endCardViewAutoStorekitClicked:NO
                                                          clickType:HyBidStorekitAutomaticClickDefaultEndCard];
}

- (void)test_endCardSKOverlay_whenSuppressAutoClickDisabled_sendsClick {
    HyBidVASTEventProcessor *processor = mock([HyBidVASTEventProcessor class]);
    NSObject<HyBidEndCardViewDelegate> *delegate = mockProtocol(@protocol(HyBidEndCardViewDelegate));
    HyBidEndCardView *endCardView = [self endCardViewWithSuppressAutoClickValue:@NO delegate:delegate processor:processor];

    [endCardView skOverlayDidShowOnCreative:YES];

    [verifyCount(processor, times(1)) sendCompanionClickTrackingURLs:endCardView.endCard.clickTrackings];
    [verifyCount(delegate, times(1)) endCardViewSKOverlayClicked:NO
                                                       clickType:HyBidSKOverlayAutomaticCLickDefaultEndCard
                                             isFirstPresentation:YES];
}

- (void)test_endCardAutoStorekit_whenSuppressAutoClickIsNonBooleanObject_sendsClick {
    HyBidVASTEventProcessor *processor = mock([HyBidVASTEventProcessor class]);
    NSObject<HyBidEndCardViewDelegate> *delegate = mockProtocol(@protocol(HyBidEndCardViewDelegate));
    HyBidEndCardView *endCardView = [self endCardViewWithSuppressAutoClickValue:@[@"unexpected"]
                                                                      delegate:delegate
                                                                     processor:processor];

    [endCardView fireClicksForAutoStorekit];

    [verifyCount(processor, times(1)) sendCompanionClickTrackingURLs:endCardView.endCard.clickTrackings];
    [verifyCount(delegate, times(1)) endCardViewAutoStorekitClicked:NO
                                                          clickType:HyBidStorekitAutomaticClickDefaultEndCard];
}

- (void)test_endCardSKOverlay_afterVideoPresentation_sendsCompanionClickOnce {
    HyBidVASTEventProcessor *processor = mock([HyBidVASTEventProcessor class]);
    NSObject<HyBidEndCardViewDelegate> *delegate = mockProtocol(@protocol(HyBidEndCardViewDelegate));
    HyBidEndCardView *endCardView = [self automaticClickEndCardViewWithDelegate:delegate
                                                                      processor:processor
                                                          shouldTriggerAdClick:NO];
    NSArray *clickTrackings = endCardView.endCard.clickTrackings;

    [endCardView skOverlayDidShowOnCreative:NO];
    [endCardView skOverlayDidShowOnCreative:NO];

    [verifyCount(processor, times(1)) sendCompanionClickTrackingURLs:clickTrackings];
    [verifyCount(delegate, times(2)) endCardViewSKOverlayClicked:NO
                                                     clickType:HyBidSKOverlayAutomaticCLickDefaultEndCard
                                           isFirstPresentation:NO];
}

- (void)test_endCardSKOverlay_emptyFirstPresentation_doesNotSuppressLaterTracking {
    HyBidVASTEventProcessor *processor = mock([HyBidVASTEventProcessor class]);
    NSObject<HyBidEndCardViewDelegate> *delegate = mockProtocol(@protocol(HyBidEndCardViewDelegate));
    HyBidEndCardView *endCardView = [self automaticClickEndCardViewWithDelegate:delegate
                                                                      processor:processor
                                                          shouldTriggerAdClick:NO];
    endCardView.endCard.clickTrackings = @[];

    [endCardView skOverlayDidShowOnCreative:NO];

    NSArray *clickTrackings = @[@"https://companion-click.example"];
    endCardView.endCard.clickTrackings = clickTrackings;
    [endCardView skOverlayDidShowOnCreative:NO];

    [verifyCount(processor, times(1)) sendCompanionClickTrackingURLs:clickTrackings];
}

- (void)test_endCardSKOverlay_invalidTrackingContainerDoesNotSuppressLaterTracking {
    HyBidVASTEventProcessor *processor = mock([HyBidVASTEventProcessor class]);
    NSObject<HyBidEndCardViewDelegate> *delegate = mockProtocol(@protocol(HyBidEndCardViewDelegate));
    HyBidEndCardView *endCardView = [self automaticClickEndCardViewWithDelegate:delegate
                                                                      processor:processor
                                                          shouldTriggerAdClick:NO];
    endCardView.endCard.clickTrackings = (id)@"invalid";

    [endCardView skOverlayDidShowOnCreative:NO];

    NSArray *clickTrackings = @[@"https://companion-click.example"];
    endCardView.endCard.clickTrackings = clickTrackings;
    [endCardView skOverlayDidShowOnCreative:NO];

    [verifyCount(processor, times(1)) sendCompanionClickTrackingURLs:clickTrackings];
}

- (void)test_endCardSKOverlay_invalidTrackingValuesDoNotSuppressLaterTracking {
    HyBidVASTEventProcessor *processor = mock([HyBidVASTEventProcessor class]);
    NSObject<HyBidEndCardViewDelegate> *delegate = mockProtocol(@protocol(HyBidEndCardViewDelegate));
    HyBidEndCardView *endCardView = [self automaticClickEndCardViewWithDelegate:delegate
                                                                      processor:processor
                                                          shouldTriggerAdClick:NO];
    endCardView.endCard.clickTrackings = (id)@[[NSNull null], @"", @42];

    [endCardView skOverlayDidShowOnCreative:NO];

    NSArray *validClickTrackings = @[@"https://first-companion-click.example", @"https://second-companion-click.example"];
    endCardView.endCard.clickTrackings = validClickTrackings;

    [endCardView skOverlayDidShowOnCreative:NO];

    [verifyCount(processor, times(1)) sendCompanionClickTrackingURLs:validClickTrackings];
}

- (void)test_endCardSKOverlay_triggeredAdClick_afterVideoPresentation_sendsEachClickGroupOnce {
    HyBidVASTEventProcessor *processor = mock([HyBidVASTEventProcessor class]);
    NSObject<PNLiteVASTPlayerViewControllerDelegate> *delegate = mockProtocol(@protocol(PNLiteVASTPlayerViewControllerDelegate));
    PNLiteVASTPlayerViewController *controller = [self automaticClickControllerWithProcessor:processor delegate:delegate];
    NSArray *linearClickTrackings = [self trackingClickURLsForController:controller];
    HyBidEndCardView *endCardView = [self automaticClickEndCardViewWithDelegate:controller
                                                                      processor:processor
                                                          shouldTriggerAdClick:YES];
    NSArray *companionClickTrackings = endCardView.endCard.clickTrackings;

    [controller trackClickForSKOverlayWithClickType:HyBidSKOverlayAutomaticCLickVideo isFirstPresentation:YES];
    XCTAssertTrue(controller.hasTrackedVideoClick);
    XCTAssertTrue(controller.hasTrackedClickEvent);
    [endCardView skOverlayDidShowOnCreative:NO];
    [endCardView skOverlayDidShowOnCreative:NO];

    [verifyCount(processor, times(1)) sendCompanionClickTrackingURLs:companionClickTrackings];
    [verifyCount(processor, times(1)) sendVASTUrls:linearClickTrackings withType:HyBidVASTClickTrackingURL];
    [verifyCount(processor, times(1)) trackEventWithType:HyBidVASTAdTrackingEventType_click];
    [verifyCount(delegate, times(2)) vastPlayerDidShowSKOverlayWithClickType:HyBidSKOverlayAutomaticCLickCustomEndCard];
}

- (void)test_endCardAutoStorekit_repeatedPresentation_sendsCompanionClickOnce {
    HyBidVASTEventProcessor *processor = mock([HyBidVASTEventProcessor class]);
    NSObject<HyBidEndCardViewDelegate> *delegate = mockProtocol(@protocol(HyBidEndCardViewDelegate));
    HyBidEndCardView *endCardView = [self automaticClickEndCardViewWithDelegate:delegate
                                                                      processor:processor
                                                          shouldTriggerAdClick:NO];
    NSArray *clickTrackings = endCardView.endCard.clickTrackings;

    [endCardView fireClicksForAutoStorekit];
    [endCardView fireClicksForAutoStorekit];

    [verifyCount(processor, times(1)) sendCompanionClickTrackingURLs:clickTrackings];
    [verifyCount(delegate, times(2)) endCardViewAutoStorekitClicked:NO
                                                        clickType:HyBidStorekitAutomaticClickDefaultEndCard];
}

- (void)test_endCardSKOverlay_withVASTAd_afterVideoPresentation_sendsOnlyCompanionClickOnce {
    HyBidVASTEventProcessor *processor = mock([HyBidVASTEventProcessor class]);
    NSObject<PNLiteVASTPlayerViewControllerDelegate> *delegate = mockProtocol(@protocol(PNLiteVASTPlayerViewControllerDelegate));
    PNLiteVASTPlayerViewController *controller = [self automaticClickControllerWithProcessor:processor delegate:delegate];
    NSArray *videoClickTrackings = [self trackingClickURLsForController:controller];

    [controller trackClickForSKOverlayWithClickType:HyBidSKOverlayAutomaticCLickVideo isFirstPresentation:YES];

    // VMI-1733: the end card owns a processor loaded with the companion list, separate from the player's linear one.
    HyBidVASTEventProcessor *endCardProcessor = mock([HyBidVASTEventProcessor class]);
    HyBidEndCardView *endCardView = [self automaticClickEndCardViewContinuingFromController:controller
                                                                          processor:endCardProcessor
                                                              shouldTriggerAdClick:NO
                                                            hasTrackedEndCardClick:NO];
    NSArray *companionClickTrackings = @[@"https://companion-click.example"];
    endCardView.vastAd = [self vastAdFromAd:[self automaticClickAdFromTestBundle]];
    endCardView.vastCompanionsClicksTracking = companionClickTrackings;
    endCardView.vastVideoClicksTracking = videoClickTrackings;
    controller.endCardView = endCardView;

    [endCardView skOverlayDidShowOnCreative:NO];
    [endCardView skOverlayDidShowOnCreative:NO];

    [verifyCount(endCardProcessor, times(1)) sendCompanionClickTrackingURLs:companionClickTrackings];
    [verifyCount(processor, times(1)) sendVASTUrls:videoClickTrackings withType:HyBidVASTClickTrackingURL];
    [verifyCount(endCardProcessor, never()) sendVASTUrls:videoClickTrackings withType:HyBidVASTClickTrackingURL];
    // Linear and companion click events are separate declared lists; each fires once.
    [verifyCount(processor, times(1)) trackEventWithType:HyBidVASTAdTrackingEventType_click];
    [verifyCount(endCardProcessor, times(1)) trackEventWithType:HyBidVASTAdTrackingEventType_click];
}

- (void)test_endCardSKOverlay_withVASTAd_firstPresentation_sendsVideoAndCompanionClicksOnce {
    HyBidVASTEventProcessor *processor = mock([HyBidVASTEventProcessor class]);
    NSObject<PNLiteVASTPlayerViewControllerDelegate> *delegate = mockProtocol(@protocol(PNLiteVASTPlayerViewControllerDelegate));
    PNLiteVASTPlayerViewController *controller = [self automaticClickControllerWithProcessor:processor delegate:delegate];
    HyBidEndCardView *endCardView = [self automaticClickEndCardViewWithDelegate:controller
                                                                      processor:processor
                                                          shouldTriggerAdClick:NO];
    NSArray *videoClickTrackings = @[@"https://video-click.example"];
    NSArray *companionClickTrackings = @[@"https://companion-click.example"];
    endCardView.vastAd = [self vastAdFromAd:[self automaticClickAdFromTestBundle]];
    endCardView.vastVideoClicksTracking = videoClickTrackings;
    endCardView.vastCompanionsClicksTracking = companionClickTrackings;
    controller.endCardView = endCardView;

    [endCardView skOverlayDidShowOnCreative:YES];
    [endCardView skOverlayDidShowOnCreative:NO];

    [verifyCount(processor, times(1)) sendVASTUrls:videoClickTrackings withType:HyBidVASTClickTrackingURL];
    [verifyCount(processor, times(1)) sendCompanionClickTrackingURLs:companionClickTrackings];
    [verifyCount(processor, times(1)) trackEventWithType:HyBidVASTAdTrackingEventType_click];
    XCTAssertTrue(controller.hasTrackedVideoClick);
    XCTAssertTrue(controller.hasTrackedCompanionClickEvent);
}

- (void)test_endCardSKOverlay_withVASTAd_emptyVideoFirstPresentation_doesNotSuppressLaterTracking {
    HyBidVASTEventProcessor *processor = mock([HyBidVASTEventProcessor class]);
    NSObject<HyBidEndCardViewDelegate> *delegate = mockProtocol(@protocol(HyBidEndCardViewDelegate));
    HyBidEndCardView *endCardView = [self automaticClickEndCardViewWithDelegate:delegate
                                                                      processor:processor
                                                          shouldTriggerAdClick:NO];
    endCardView.vastAd = [self vastAdFromAd:[self automaticClickAdFromTestBundle]];
    endCardView.vastVideoClicksTracking = @[];
    endCardView.vastCompanionsClicksTracking = @[];

    [endCardView skOverlayDidShowOnCreative:YES];

    NSArray *videoClickTrackings = @[@"https://video-click.example"];
    endCardView.vastVideoClicksTracking = videoClickTrackings;
    [endCardView skOverlayDidShowOnCreative:NO];

    [verifyCount(processor, times(1)) sendVASTUrls:videoClickTrackings withType:HyBidVASTClickTrackingURL];
    [verifyCount(processor, times(1)) trackEventWithType:HyBidVASTAdTrackingEventType_click];
}

- (void)test_endCardSKOverlay_withVASTAd_untrackedFirstPresentation_retriesAllTracking {
    HyBidVASTEventProcessor *processor = mock([HyBidVASTEventProcessor class]);
    NSObject<PNLiteVASTPlayerViewControllerDelegate> *delegate = mockProtocol(@protocol(PNLiteVASTPlayerViewControllerDelegate));
    PNLiteVASTPlayerViewController *controller = [self automaticClickControllerWithProcessor:processor delegate:delegate];
    HyBidEndCardView *endCardView = [self automaticClickEndCardViewWithDelegate:controller
                                                                      processor:processor
                                                          shouldTriggerAdClick:NO];
    NSArray *videoClickTrackings = @[@"https://video-click.example"];
    NSArray *companionClickTrackings = @[@"https://companion-click.example"];
    endCardView.vastAd = [self vastAdFromAd:[self automaticClickAdFromTestBundle]];
    endCardView.vastVideoClicksTracking = videoClickTrackings;
    endCardView.vastCompanionsClicksTracking = companionClickTrackings;
    controller.endCardView = endCardView;

    endCardView.vastEventProcessor = nil;
    [endCardView skOverlayDidShowOnCreative:YES];
    endCardView.vastEventProcessor = processor;
    [endCardView skOverlayDidShowOnCreative:NO];
    [endCardView skOverlayDidShowOnCreative:NO];

    [verifyCount(processor, times(1)) sendVASTUrls:videoClickTrackings withType:HyBidVASTClickTrackingURL];
    [verifyCount(processor, times(1)) sendCompanionClickTrackingURLs:companionClickTrackings];
    [verifyCount(processor, times(1)) trackEventWithType:HyBidVASTAdTrackingEventType_click];
    XCTAssertTrue(controller.hasTrackedVideoClick);
    XCTAssertTrue(controller.hasTrackedCompanionClickEvent);
}

- (void)test_endCardSKOverlay_withVASTAd_acrossDistinctEndCards_sendsCompanionAggregateOncePerAdView {
    HyBidVASTEventProcessor *processor = mock([HyBidVASTEventProcessor class]);
    NSObject<PNLiteVASTPlayerViewControllerDelegate> *delegate = mockProtocol(@protocol(PNLiteVASTPlayerViewControllerDelegate));
    PNLiteVASTPlayerViewController *controller = [self automaticClickControllerWithProcessor:processor delegate:delegate];
    NSArray *companionClickTrackings = @[@"https://companion-click.example"];

    HyBidEndCardView *firstEndCardView = [self automaticClickEndCardViewWithDelegate:controller
                                                                          processor:processor
                                                              shouldTriggerAdClick:NO];
    firstEndCardView.vastAd = [self vastAdFromAd:[self automaticClickAdFromTestBundle]];
    firstEndCardView.vastCompanionsClicksTracking = companionClickTrackings;
    controller.endCardView = firstEndCardView;

    [firstEndCardView skOverlayDidShowOnCreative:YES];

    XCTAssertTrue(controller.hasTrackedCompanionClick);

    HyBidEndCardView *secondEndCardView = [self automaticClickEndCardViewContinuingFromController:controller
                                                                          processor:processor
                                                              shouldTriggerAdClick:NO
                                                            hasTrackedEndCardClick:NO];
    secondEndCardView.vastAd = [self vastAdFromAd:[self automaticClickAdFromTestBundle]];
    secondEndCardView.vastCompanionsClicksTracking = companionClickTrackings;
    controller.endCardView = secondEndCardView;

    [secondEndCardView skOverlayDidShowOnCreative:NO];

    [verifyCount(processor, times(1)) sendCompanionClickTrackingURLs:companionClickTrackings];
}

// VMI-1700: the VAST companion branch sends the aggregate list; it must not arm the per-end-card latch.
- (void)test_endCardSKOverlay_withVASTAd_companionBranch_doesNotArmEndCardClickLatch {
    HyBidVASTEventProcessor *processor = mock([HyBidVASTEventProcessor class]);
    PNLiteVASTPlayerViewController *controller = [self automaticClickControllerWithProcessor:processor
                                                                                    delegate:mockProtocol(@protocol(PNLiteVASTPlayerViewControllerDelegate))];
    HyBidEndCardView *endCardView = [self automaticClickEndCardViewWithDelegate:controller
                                                                      processor:processor
                                                          shouldTriggerAdClick:NO];
    endCardView.vastAd = [self vastAdFromAd:[self automaticClickAdFromTestBundle]];
    endCardView.vastCompanionsClicksTracking = @[@"https://companion-click.example"];
    controller.endCardView = endCardView;

    [endCardView skOverlayDidShowOnCreative:YES];

    XCTAssertTrue(controller.hasTrackedCompanionClick);
    XCTAssertFalse([controller.trackedEndCards containsObject:endCardView.endCard]);
}

- (void)test_endCardSKOverlay_acrossEndCardViews_sendsCompanionClickOnce {
    HyBidVASTEventProcessor *processor = mock([HyBidVASTEventProcessor class]);
    NSObject<PNLiteVASTPlayerViewControllerDelegate> *delegate = mockProtocol(@protocol(PNLiteVASTPlayerViewControllerDelegate));
    PNLiteVASTPlayerViewController *controller = [self automaticClickControllerWithProcessor:processor delegate:delegate];
    HyBidEndCardView *firstEndCardView = [self automaticClickEndCardViewWithDelegate:controller
                                                                           processor:processor
                                                               shouldTriggerAdClick:NO];
    controller.endCardView = firstEndCardView;
    NSArray *clickTrackings = firstEndCardView.endCard.clickTrackings;

    [firstEndCardView skOverlayDidShowOnCreative:NO];

    XCTAssertTrue([controller.trackedEndCards containsObject:firstEndCardView.endCard]);
    HyBidEndCardView *secondEndCardView = [self automaticClickEndCardViewContinuingFromController:controller
                                                                          processor:processor
                                                              shouldTriggerAdClick:NO
                                                            hasTrackedEndCardClick:[controller.trackedEndCards containsObject:firstEndCardView.endCard]];
    secondEndCardView.endCard = firstEndCardView.endCard;
    controller.endCardView = secondEndCardView;
    [secondEndCardView skOverlayDidShowOnCreative:NO];

    [verifyCount(processor, times(1)) sendCompanionClickTrackingURLs:clickTrackings];
}

- (void)test_endCardSKOverlay_distinctEndCards_sendEachCreativeClickOnce {
    HyBidVASTEventProcessor *processor = mock([HyBidVASTEventProcessor class]);
    NSObject<PNLiteVASTPlayerViewControllerDelegate> *delegate = mockProtocol(@protocol(PNLiteVASTPlayerViewControllerDelegate));
    PNLiteVASTPlayerViewController *controller = [self automaticClickControllerWithProcessor:processor delegate:delegate];
    HyBidEndCardView *firstEndCardView = [self automaticClickEndCardViewWithDelegate:controller
                                                                           processor:processor
                                                               shouldTriggerAdClick:NO];
    NSArray *firstClickTrackings = @[@"https://first-companion-click.example"];
    firstEndCardView.endCard.clickTrackings = firstClickTrackings;
    controller.endCardView = firstEndCardView;

    [firstEndCardView skOverlayDidShowOnCreative:NO];

    HyBidEndCardView *secondEndCardView = [self automaticClickEndCardViewContinuingFromController:controller
                                                                          processor:processor
                                                              shouldTriggerAdClick:NO
                                                            hasTrackedEndCardClick:NO];
    NSArray *secondClickTrackings = @[@"https://second-companion-click.example"];
    secondEndCardView.endCard.clickTrackings = secondClickTrackings;
    controller.endCardView = secondEndCardView;

    [secondEndCardView skOverlayDidShowOnCreative:NO];
    [secondEndCardView skOverlayDidShowOnCreative:NO];

    [verifyCount(processor, times(1)) sendCompanionClickTrackingURLs:firstClickTrackings];
    [verifyCount(processor, times(1)) sendCompanionClickTrackingURLs:secondClickTrackings];
}

- (void)test_endCardSKOverlay_firstPresentationWithAdClick_sendsEachClickGroupOnce {
    HyBidVASTEventProcessor *processor = mock([HyBidVASTEventProcessor class]);
    NSObject<PNLiteVASTPlayerViewControllerDelegate> *delegate = mockProtocol(@protocol(PNLiteVASTPlayerViewControllerDelegate));
    PNLiteVASTPlayerViewController *controller = [self automaticClickControllerWithProcessor:processor delegate:delegate];
    NSArray *linearClickTrackings = [self trackingClickURLsForController:controller];
    HyBidEndCardView *endCardView = [self automaticClickEndCardViewWithDelegate:controller
                                                                      processor:processor
                                                          shouldTriggerAdClick:YES];
    controller.endCardView = endCardView;
    NSArray *endCardClickTrackings = endCardView.endCard.clickTrackings;

    [endCardView skOverlayDidShowOnCreative:YES];
    [endCardView skOverlayDidShowOnCreative:NO];

    [verifyCount(processor, times(1)) sendCompanionClickTrackingURLs:endCardClickTrackings];
    [verifyCount(processor, times(1)) sendVASTUrls:linearClickTrackings withType:HyBidVASTClickTrackingURL];
    [verifyCount(processor, times(1)) trackEventWithType:HyBidVASTAdTrackingEventType_click];
    XCTAssertTrue(controller.hasTrackedVideoClick);
    XCTAssertTrue(controller.hasTrackedClickEvent);
}

- (void)test_endCardAutoStorekit_withVASTAd_sendsVideoClickOnce {
    HyBidVASTEventProcessor *processor = mock([HyBidVASTEventProcessor class]);
    NSObject<HyBidEndCardViewDelegate> *delegate = mockProtocol(@protocol(HyBidEndCardViewDelegate));
    HyBidEndCardView *endCardView = [self automaticClickEndCardViewWithDelegate:delegate
                                                                      processor:processor
                                                          shouldTriggerAdClick:NO];
    NSArray *videoClickTrackings = @[@"https://video-click.example"];
    endCardView.vastAd = [self vastAdFromAd:[self automaticClickAdFromTestBundle]];
    endCardView.vastVideoClicksTracking = videoClickTrackings;

    [endCardView fireClicksForAutoStorekit];
    [endCardView fireClicksForAutoStorekit];

    [verifyCount(processor, times(1)) sendVASTUrls:videoClickTrackings withType:HyBidVASTClickTrackingURL];
    [verifyCount(processor, times(1)) trackEventWithType:HyBidVASTAdTrackingEventType_click];
}

// VMI-1700: on the end card both auto-click sources share the video and click-event latches, whichever fires first.
- (void)test_endCardSKOverlayThenAutoStorekit_withVASTAd_sendsVideoClickOnce {
    [self verifyEndCardVideoClickSentOnceWithInvocations:^(HyBidEndCardView *endCardView) {
        [endCardView skOverlayDidShowOnCreative:YES];
        [endCardView fireClicksForAutoStorekit];
    }];
}

- (void)test_endCardAutoStorekitThenSKOverlay_withVASTAd_sendsVideoClickOnce {
    [self verifyEndCardVideoClickSentOnceWithInvocations:^(HyBidEndCardView *endCardView) {
        [endCardView fireClicksForAutoStorekit];
        [endCardView skOverlayDidShowOnCreative:YES];
    }];
}

// VMI-1700: the end card's own click trackings share one latch across both auto-click sources.
- (void)test_endCardSKOverlayThenAutoStorekit_sendsEndCardClickOnce {
    [self verifyEndCardClickSentOnceWithInvocations:^(HyBidEndCardView *endCardView) {
        [endCardView skOverlayDidShowOnCreative:NO];
        [endCardView fireClicksForAutoStorekit];
    }];
}

- (void)test_endCardAutoStorekitThenSKOverlay_sendsEndCardClickOnce {
    [self verifyEndCardClickSentOnceWithInvocations:^(HyBidEndCardView *endCardView) {
        [endCardView fireClicksForAutoStorekit];
        [endCardView skOverlayDidShowOnCreative:NO];
    }];
}

// VMI-1700: AutoStoreKit follows the SKOverlay rule — one send per end card, shared across both auto-click sources.
- (void)test_endCardAutoStorekit_acrossEndCardViews_sendsEndCardClickOnce {
    HyBidVASTEventProcessor *processor = mock([HyBidVASTEventProcessor class]);
    NSObject<PNLiteVASTPlayerViewControllerDelegate> *delegate = mockProtocol(@protocol(PNLiteVASTPlayerViewControllerDelegate));
    PNLiteVASTPlayerViewController *controller = [self automaticClickControllerWithProcessor:processor delegate:delegate];
    HyBidEndCardView *firstEndCardView = [self automaticClickEndCardViewWithDelegate:controller
                                                                           processor:processor
                                                               shouldTriggerAdClick:NO];
    NSArray *clickTrackings = firstEndCardView.endCard.clickTrackings;
    controller.endCardView = firstEndCardView;

    [firstEndCardView fireClicksForAutoStorekit];

    XCTAssertTrue([controller.trackedEndCards containsObject:firstEndCardView.endCard]);
    HyBidEndCardView *secondEndCardView = [self automaticClickEndCardViewContinuingFromController:controller
                                                                          processor:processor
                                                              shouldTriggerAdClick:NO
                                                            hasTrackedEndCardClick:[controller.trackedEndCards containsObject:firstEndCardView.endCard]];
    secondEndCardView.endCard = firstEndCardView.endCard;
    controller.endCardView = secondEndCardView;
    [secondEndCardView fireClicksForAutoStorekit];

    [verifyCount(processor, times(1)) sendCompanionClickTrackingURLs:clickTrackings];
    [verifyCount(delegate, times(2)) vastPlayerDidShowStorekitWithClickType:HyBidStorekitAutomaticClickDefaultEndCard];
}

- (void)test_endCardAutoStorekit_emptyFirstEndCard_doesNotSuppressSecondEndCardTracking {
    HyBidVASTEventProcessor *processor = mock([HyBidVASTEventProcessor class]);
    NSObject<PNLiteVASTPlayerViewControllerDelegate> *delegate = mockProtocol(@protocol(PNLiteVASTPlayerViewControllerDelegate));
    PNLiteVASTPlayerViewController *controller = [self automaticClickControllerWithProcessor:processor delegate:delegate];
    HyBidEndCardView *firstEndCardView = [self automaticClickEndCardViewWithDelegate:controller
                                                                           processor:processor
                                                               shouldTriggerAdClick:NO];
    firstEndCardView.endCard.clickTrackings = @[];
    controller.endCardView = firstEndCardView;

    [firstEndCardView fireClicksForAutoStorekit];

    XCTAssertFalse([controller.trackedEndCards containsObject:firstEndCardView.endCard]);
    HyBidEndCardView *secondEndCardView = [self automaticClickEndCardViewContinuingFromController:controller
                                                                          processor:processor
                                                              shouldTriggerAdClick:NO
                                                            hasTrackedEndCardClick:NO];
    controller.endCardView = secondEndCardView;
    NSArray *clickTrackings = secondEndCardView.endCard.clickTrackings;

    [secondEndCardView fireClicksForAutoStorekit];

    [verifyCount(processor, times(1)) sendCompanionClickTrackingURLs:clickTrackings];
    XCTAssertTrue([controller.trackedEndCards containsObject:secondEndCardView.endCard]);
}

- (void)test_endCardAutoStorekit_withVASTAd_emptyFirstEndCard_doesNotSuppressSecondEndCardTracking {
    HyBidVASTEventProcessor *processor = mock([HyBidVASTEventProcessor class]);
    NSObject<PNLiteVASTPlayerViewControllerDelegate> *delegate = mockProtocol(@protocol(PNLiteVASTPlayerViewControllerDelegate));
    PNLiteVASTPlayerViewController *controller = [self automaticClickControllerWithProcessor:processor delegate:delegate];
    HyBidVASTAd *vastAd = [self vastAdFromAd:[self automaticClickAdFromTestBundle]];
    HyBidEndCardView *firstEndCardView = [self automaticClickEndCardViewWithDelegate:controller
                                                                           processor:processor
                                                               shouldTriggerAdClick:NO];
    firstEndCardView.vastAd = vastAd;
    firstEndCardView.vastVideoClicksTracking = @[];
    controller.endCardView = firstEndCardView;

    [firstEndCardView fireClicksForAutoStorekit];

    XCTAssertFalse(controller.hasTrackedVideoClick);
    XCTAssertTrue(controller.hasTrackedCompanionClickEvent);
    HyBidEndCardView *secondEndCardView = [self automaticClickEndCardViewContinuingFromController:controller
                                                                          processor:processor
                                                              shouldTriggerAdClick:NO
                                                            hasTrackedEndCardClick:NO];
    NSArray *videoClickTrackings = @[@"https://video-click.example"];
    secondEndCardView.vastAd = vastAd;
    secondEndCardView.vastVideoClicksTracking = videoClickTrackings;
    controller.endCardView = secondEndCardView;

    [secondEndCardView fireClicksForAutoStorekit];

    [verifyCount(processor, times(1)) sendVASTUrls:videoClickTrackings withType:HyBidVASTClickTrackingURL];
    [verifyCount(processor, times(1)) trackEventWithType:HyBidVASTAdTrackingEventType_click];
    XCTAssertTrue(controller.hasTrackedVideoClick);
    XCTAssertTrue(controller.hasTrackedCompanionClickEvent);
}

- (void)test_endCardAutoStorekit_emptyVideoTracking_doesNotSuppressEndCardTracking {
    HyBidVASTEventProcessor *processor = mock([HyBidVASTEventProcessor class]);
    NSObject<PNLiteVASTPlayerViewControllerDelegate> *delegate = mockProtocol(@protocol(PNLiteVASTPlayerViewControllerDelegate));
    PNLiteVASTPlayerViewController *controller = [self automaticClickControllerWithProcessor:processor delegate:delegate];
    controller.vastArray = @[];

    [controller trackClickForAutoStorekit:HyBidStorekitAutomaticClickVideo];

    XCTAssertFalse(controller.hasTrackedVideoClick);
    HyBidEndCardView *endCardView = [self automaticClickEndCardViewContinuingFromController:controller
                                                                          processor:processor
                                                              shouldTriggerAdClick:NO
                                                            hasTrackedEndCardClick:NO];
    NSArray *videoClickTrackings = @[@"https://video-click.example"];
    endCardView.vastAd = [self vastAdFromAd:[self automaticClickAdFromTestBundle]];
    endCardView.vastVideoClicksTracking = videoClickTrackings;
    controller.endCardView = endCardView;

    [endCardView fireClicksForAutoStorekit];

    [verifyCount(processor, times(1)) sendVASTUrls:videoClickTrackings withType:HyBidVASTClickTrackingURL];
    [verifyCount(processor, times(1)) trackEventWithType:HyBidVASTAdTrackingEventType_click];
    XCTAssertTrue(controller.hasTrackedVideoClick);
}

// MARK: - VMI-1733: companion-scoped click event

static NSString * const kCompanionClickEventURL = @"https://companion-click-event.example";
static NSString * const kCompanionCreativeViewEventURL = @"https://companion-creativeview-event.example";

- (HyBidVASTTrackingEvents *)trackingEventsWithURLsByEvent:(NSDictionary<NSString *, NSString *> *)urlsByEvent {
    NSMutableString *xml = [NSMutableString stringWithString:@"<TrackingEvents>"];
    for (NSString *event in urlsByEvent) {
        [xml appendFormat:@"<Tracking event=\"%@\"><![CDATA[%@]]></Tracking>", event, urlsByEvent[event]];
    }
    [xml appendString:@"</TrackingEvents>"];
    HyBidXMLElementEx *element = [[HyBidXMLEx parserWithXML:xml] rootElement];
    XCTAssertNotNil(element);
    return [[HyBidVASTTrackingEvents alloc] initWithTrackingEventsXMLElement:element];
}

// PR 1456 review: the click event carries the OMID click and VIDEO_AD_CLICKED reporting, so it fires once per
// list even when the list declares no click URL.
- (void)test_trackClickEventWithProcessor_withoutClickURL_stillReportsClickEventOnce {
    HyBidVASTEventProcessor *processor = mock([HyBidVASTEventProcessor class]);

    BOOL tracked = [HyBidAutomaticClickTrackingUtil trackClickEventWithProcessor:processor alreadyTracked:NO];
    [HyBidAutomaticClickTrackingUtil trackClickEventWithProcessor:processor alreadyTracked:tracked];

    XCTAssertTrue(tracked);
    [verifyCount(processor, times(1)) trackEventWithType:HyBidVASTAdTrackingEventType_click];
}

- (HyBidEndCard *)companionEndCardWithURLsByEvent:(NSDictionary<NSString *, NSString *> *)urlsByEvent {
    HyBidEndCard *endCard = [[HyBidEndCard alloc] init];
    endCard.type = HyBidEndCardType_HTML;
    endCard.content = @"<html></html>";
    endCard.events = [self trackingEventsWithURLsByEvent:urlsByEvent];
    return endCard;
}

- (DisplayOnlyEndCardView *)displayOnlyEndCardViewWithViewController:(UIViewController *)viewController {
    return [self displayOnlyEndCardViewWithDelegate:mockProtocol(@protocol(HyBidEndCardViewDelegate))
                                     viewController:viewController
                               hasTrackedCompanionClickEvent:NO];
}

- (DisplayOnlyEndCardView *)displayOnlyEndCardViewWithDelegate:(NSObject<HyBidEndCardViewDelegate> *)delegate
                                                viewController:(UIViewController *)viewController
                                          hasTrackedCompanionClickEvent:(BOOL)hasTrackedCompanionClickEvent {
    HyBidAd *ad = [self automaticClickAdFromTestBundle];
    return (DisplayOnlyEndCardView *)[self endCardViewOfClass:[DisplayOnlyEndCardView class]
                                                            ad:ad
                                                        vastAd:[self vastAdFromAd:ad]
                                                      delegate:delegate
                                                viewController:viewController
                                        hasTrackedEndCardClick:NO
                                          hasTrackedVideoClick:NO
                                          hasTrackedCompanionClickEvent:hasTrackedCompanionClickEvent
                                      hasTrackedCompanionClick:NO];
}

// The displayed companion's TrackingEvents must end up in the end card's own processor.
- (void)test_displayEndCard_loadsCompanionTrackingEventsIntoProcessor {
    UIViewController *viewController = [[UIViewController alloc] init];
    DisplayOnlyEndCardView *endCardView = [self displayOnlyEndCardViewWithViewController:viewController];
    RecordingVASTEventProcessor *processor = [[RecordingVASTEventProcessor alloc] init];
    endCardView.vastEventProcessor = processor;
    HyBidEndCard *endCard = [self companionEndCardWithURLsByEvent:@{ @"click": kCompanionClickEventURL }];

    [endCardView displayEndCard:endCard withCTAButton:nil withViewController:viewController];
    [endCardView.vastEventProcessor trackEventWithType:HyBidVASTAdTrackingEventType_click];

    XCTAssertEqualObjects(processor.sentURLs, @[kCompanionClickEventURL]);
}

// PR 1456 review: an end card without TrackingEvents must not keep the previous companion's events on a reused view.
- (void)test_displayEndCard_withoutTrackingEvents_clearsPreviouslyLoadedEvents {
    UIViewController *viewController = [[UIViewController alloc] init];
    DisplayOnlyEndCardView *endCardView = [self displayOnlyEndCardViewWithViewController:viewController];
    RecordingVASTEventProcessor *processor = [[RecordingVASTEventProcessor alloc] init];
    endCardView.vastEventProcessor = processor;
    [endCardView displayEndCard:[self companionEndCardWithURLsByEvent:@{ @"click": kCompanionClickEventURL }]
                  withCTAButton:nil
             withViewController:viewController];
    HyBidEndCard *endCardWithoutEvents = [[HyBidEndCard alloc] init];
    endCardWithoutEvents.type = HyBidEndCardType_HTML;
    endCardWithoutEvents.content = @"<html></html>";

    [endCardView displayEndCard:endCardWithoutEvents withCTAButton:nil withViewController:viewController];
    [endCardView.vastEventProcessor trackEventWithType:HyBidVASTAdTrackingEventType_click];

    XCTAssertEqual(processor.sentURLs.count, 0);
}

// PR 1456 review: the displayed companion's creativeView fires once, when the creative renders.
- (void)test_endCard_companionCreativeView_firesOnceOnRender {
    UIViewController *viewController = [[UIViewController alloc] init];
    DisplayOnlyEndCardView *endCardView = [self displayOnlyEndCardViewWithViewController:viewController];
    RecordingVASTEventProcessor *processor = [[RecordingVASTEventProcessor alloc] init];
    endCardView.vastEventProcessor = processor;
    [endCardView displayEndCard:[self companionEndCardWithURLsByEvent:@{ @"creativeView": kCompanionCreativeViewEventURL }]
                  withCTAButton:nil
             withViewController:viewController];
    XCTAssertEqual(processor.sentURLs.count, 0);

    [endCardView mraidViewAdReady:(HyBidMRAIDView *)[[RenderedMRAIDViewStub alloc] init]];

    XCTAssertEqualObjects(processor.sentURLs, @[kCompanionCreativeViewEventURL]);
}

// PR 1456 review: a companion that fails to render is never viewed, so its creativeView is not sent.
- (void)test_endCard_companionCreativeView_notSentWhenRenderFails {
    UIViewController *viewController = [[UIViewController alloc] init];
    DisplayOnlyEndCardView *endCardView = [self displayOnlyEndCardViewWithViewController:viewController];
    RecordingVASTEventProcessor *processor = [[RecordingVASTEventProcessor alloc] init];
    endCardView.vastEventProcessor = processor;
    [endCardView displayEndCard:[self companionEndCardWithURLsByEvent:@{ @"creativeView": kCompanionCreativeViewEventURL }]
                  withCTAButton:nil
             withViewController:viewController];

    [endCardView mraidViewAdFailed:nil withError:[NSError errorWithDomain:@"test" code:1 userInfo:nil]];

    XCTAssertEqual(processor.sentURLs.count, 0);
}

// The end card's click-event latch covers the companion list, so the player must keep it apart from the linear one.
- (void)test_endCardSKOverlay_trackedCompanionClickEvent_leavesLinearClickEventLatchOpen {
    PNLiteVASTPlayerViewController *controller = [self automaticClickControllerWithProcessor:mock([HyBidVASTEventProcessor class])
                                                                                    delegate:mockProtocol(@protocol(PNLiteVASTPlayerViewControllerDelegate))];
    HyBidEndCardView *endCardView = [self automaticClickEndCardViewWithDelegate:controller
                                                                      processor:mock([HyBidVASTEventProcessor class])
                                                          shouldTriggerAdClick:NO];
    endCardView.vastAd = [self vastAdFromAd:[self automaticClickAdFromTestBundle]];
    controller.endCardView = endCardView;

    [endCardView skOverlayDidShowOnCreative:YES];

    XCTAssertTrue(endCardView.hasTrackedCompanionClickEvent);
    XCTAssertTrue(controller.hasTrackedCompanionClickEvent);
    XCTAssertFalse(controller.hasTrackedClickEvent);
}

- (void)test_endCardAutoStorekit_trackedCompanionClickEvent_leavesLinearClickEventLatchOpen {
    PNLiteVASTPlayerViewController *controller = [self automaticClickControllerWithProcessor:mock([HyBidVASTEventProcessor class])
                                                                                    delegate:mockProtocol(@protocol(PNLiteVASTPlayerViewControllerDelegate))];
    HyBidEndCardView *endCardView = [self automaticClickEndCardViewWithDelegate:controller
                                                                      processor:mock([HyBidVASTEventProcessor class])
                                                          shouldTriggerAdClick:NO];
    endCardView.vastAd = [self vastAdFromAd:[self automaticClickAdFromTestBundle]];
    controller.endCardView = endCardView;

    [endCardView fireClicksForAutoStorekit];

    XCTAssertTrue(endCardView.hasTrackedCompanionClickEvent);
    XCTAssertTrue(controller.hasTrackedCompanionClickEvent);
    XCTAssertFalse(controller.hasTrackedClickEvent);
}

// showEndCard hands the end card the companion-scoped latch; a linear click event tracked on the video
// surface must not block the companion click event on the end card.
- (void)test_showEndCard_handsCompanionClickEventLatchToEndCard {
    PNLiteVASTPlayerViewController *controller = [self automaticClickControllerWithProcessor:mock([HyBidVASTEventProcessor class])
                                                                                    delegate:mockProtocol(@protocol(PNLiteVASTPlayerViewControllerDelegate))];

    controller.hasTrackedClickEvent = YES;
    controller.hasTrackedCompanionClickEvent = NO;
    controller.endCards = [@[[self companionEndCardWithURLsByEvent:@{ @"click": kCompanionClickEventURL }]] mutableCopy];
    [controller showEndCard];
    XCTAssertFalse(controller.endCardView.hasTrackedCompanionClickEvent);

    controller.hasTrackedClickEvent = NO;
    controller.hasTrackedCompanionClickEvent = YES;
    controller.endCards = [@[[self companionEndCardWithURLsByEvent:@{ @"click": kCompanionClickEventURL }]] mutableCopy];
    [controller showEndCard];
    XCTAssertTrue(controller.endCardView.hasTrackedCompanionClickEvent);
}

// VMI-1751: every replay sets the replay flag, but only an auto StoreKit attempt clears it.
// If nothing is pending, the flag stays on and the next end card loses its own AutoStoreKit.
// So showEndCard has to clear it before the new end card starts its timer.
- (void)test_showEndCard_clearsAutoStoreKitReplayLatch {
    PNLiteVASTPlayerViewController *controller = [self automaticClickControllerWithProcessor:mock([HyBidVASTEventProcessor class])
                                                                                    delegate:mockProtocol(@protocol(PNLiteVASTPlayerViewControllerDelegate))];
    controller.endCards = [@[[self companionEndCardWithURLsByEvent:@{ @"click": kCompanionClickEventURL }]] mutableCopy];
    [self addTeardownBlock:^{ HyBidSKAdNetworkViewController.shared.avoidAutoStoreKitPresentationAfterReplay = NO; }];
    HyBidSKAdNetworkViewController.shared.avoidAutoStoreKitPresentationAfterReplay = YES;

    [controller showEndCard];

    XCTAssertFalse(HyBidSKAdNetworkViewController.shared.avoidAutoStoreKitPresentationAfterReplay);
}

// The player's processor stays linear when a companion end card shows: the companion's TrackingEvents
// (creativeView, click, close) belong to the end card's own processor, which fires them when the creative renders.
- (void)test_showEndCard_withCompanionEndCard_keepsLinearProcessorOnPlayer {
    HyBidVASTEventProcessor *linearProcessor = mock([HyBidVASTEventProcessor class]);
    PNLiteVASTPlayerViewController *controller = [self automaticClickControllerWithProcessor:linearProcessor
                                                                                    delegate:mockProtocol(@protocol(PNLiteVASTPlayerViewControllerDelegate))];
    // Runs the production parse over the fixture, whose four companions each declare a creativeView event.
    controller.events = [controller setTrackingEvents:controller.vastArray];
    controller.endCards = [@[[self companionEndCardWithURLsByEvent:@{ @"creativeView": kCompanionCreativeViewEventURL }]] mutableCopy];

    [controller showEndCard];

    XCTAssertEqual(controller.vastEventProcessor, linearProcessor);
    [verifyCount(linearProcessor, never()) trackEventWithType:HyBidVASTAdTrackingEventType_creativeView];
}

- (DisplayOnlyEndCardView *)displayedEndCardViewWithEndCard:(HyBidEndCard *)endCard
                                                    delegate:(NSObject<HyBidEndCardViewDelegate> *)delegate
                                                   processor:(HyBidVASTEventProcessor *)processor
                                        hasTrackedCompanionClickEvent:(BOOL)hasTrackedCompanionClickEvent {
    UIViewController *viewController = [[UIViewController alloc] init];
    DisplayOnlyEndCardView *endCardView = [self displayOnlyEndCardViewWithDelegate:delegate
                                                                    viewController:viewController
                                                              hasTrackedCompanionClickEvent:hasTrackedCompanionClickEvent];
    endCardView.vastEventProcessor = processor;
    [endCardView displayEndCard:endCard withCTAButton:nil withViewController:viewController];
    return endCardView;
}

// Acceptance for the ticket fixture: the Linear list declares no click event, the SKOverlay presents over the
// video, twice over the companion end card and once over the custom end card. The companion-declared click
// event fires exactly once; the linear list reports its click event once (OMID) and sends nothing.
- (void)test_skOverlay_videoWithoutLinearClickEvent_thenEndCards_sendsCompanionClickEventOnce {
    HyBidVASTEventProcessor *linearProcessor = mock([HyBidVASTEventProcessor class]);
    PNLiteVASTPlayerViewController *controller = [self automaticClickControllerWithProcessor:linearProcessor
                                                                                    delegate:mockProtocol(@protocol(PNLiteVASTPlayerViewControllerDelegate))];

    [controller trackClickForSKOverlayWithClickType:HyBidSKOverlayAutomaticCLickVideo isFirstPresentation:YES];
    XCTAssertTrue(controller.hasTrackedClickEvent);

    RecordingVASTEventProcessor *companionProcessor = [[RecordingVASTEventProcessor alloc] init];
    controller.endCardView = [self displayedEndCardViewWithEndCard:[self companionEndCardWithURLsByEvent:@{ @"click": kCompanionClickEventURL }]
                                                          delegate:controller
                                                         processor:companionProcessor
                                              hasTrackedCompanionClickEvent:controller.hasTrackedCompanionClickEvent];
    [controller.endCardView skOverlayDidShowOnCreative:YES];
    [controller.endCardView skOverlayDidShowOnCreative:NO];
    XCTAssertTrue(controller.hasTrackedCompanionClickEvent);

    HyBidEndCard *customEndCard = [[HyBidEndCard alloc] init];
    customEndCard.type = HyBidEndCardType_HTML;
    customEndCard.content = @"<html></html>";
    customEndCard.isCustomEndCard = YES;
    RecordingVASTEventProcessor *customProcessor = [[RecordingVASTEventProcessor alloc] init];
    controller.endCardView = [self displayedEndCardViewWithEndCard:customEndCard
                                                          delegate:controller
                                                         processor:customProcessor
                                              hasTrackedCompanionClickEvent:controller.hasTrackedCompanionClickEvent];
    [controller.endCardView skOverlayDidShowOnCreative:YES];

    XCTAssertEqualObjects(companionProcessor.sentURLs, @[kCompanionClickEventURL]);
    XCTAssertEqual(customProcessor.sentURLs.count, 0);
    [verifyCount(linearProcessor, times(1)) trackEventWithType:HyBidVASTAdTrackingEventType_click];
}

/// Covers new code: HyBidOMIDVerificationScriptResourceWrapper alloc in startAdSession when VAST has AdVerifications
- (void)testStartAdSession_withVastModelWithVerifications_doesNotCrash {
    NSString *vastString = [self readFromTxtFileNamed:@"vast_4_20_example"];
    if (!vastString) { return; }
    NSData *vastData = [vastString dataUsingEncoding:NSUTF8StringEncoding];
    HyBidVASTParser *parser = [[HyBidVASTParser alloc] init];
    XCTestExpectation *exp = [self expectationWithDescription:@"parse"];
    [parser parseWithData:vastData completion:^(HyBidVASTModel *vastModel, HyBidVASTParserError *error) {
        XCTAssertNotNil(vastModel);
        if ([[vastModel ads] count] == 0) { [exp fulfill]; return; }
        PNLiteVASTPlayerViewController *controller = [[PNLiteVASTPlayerViewController alloc] init];
        [controller loadView];
        [controller setValue:vastModel forKey:@"hyBidVastModel"];
        [controller setValue:@NO forKey:@"isAdSessionCreated"];
        XCTAssertNoThrow([controller startAdSession]);
        [exp fulfill];
    }];
    [self waitForExpectationsWithTimeout:5.0 handler:nil];
}

/// Covers the block: urlString.length != 0 && vendor.length != 0 && params.length != 0 → HyBidOMIDVerificationScriptResourceWrapper alloc.
/// Uses vast_verification_with_params.xml which has one Verification with JavaScriptResource URL, vendor, and VerificationParameters content.
/// Note: Parser completion may pass a non-nil error even on success (HyBidVASTParserError_None maps to unknown error), so we only require model + ads.
- (void)testStartAdSession_withVastVerificationWithUrlVendorAndParams_createsScriptResourceWrapper {
    NSString *vastString = [self readFromTxtFileNamed:@"vast_verification_with_params"];
    if (!vastString) { XCTFail(@"vast_verification_with_params.xml must exist in test bundle"); return; }
    NSData *vastData = [vastString dataUsingEncoding:NSUTF8StringEncoding];
    HyBidVASTParser *parser = [[HyBidVASTParser alloc] init];
    XCTestExpectation *exp = [self expectationWithDescription:@"parse"];
    [parser parseWithData:vastData completion:^(HyBidVASTModel *vastModel, HyBidVASTParserError *error) {
        XCTAssertNotNil(vastModel);
        if ([[vastModel ads] count] == 0) { [exp fulfill]; return; }
        PNLiteVASTPlayerViewController *controller = [[PNLiteVASTPlayerViewController alloc] init];
        [controller loadView];
        [controller setValue:vastModel forKey:@"hyBidVastModel"];
        [controller setValue:@NO forKey:@"isAdSessionCreated"];
        // Exercises: verificationParameters content, and HyBidOMIDVerificationScriptResourceWrapper alloc when url/vendor/params all non-empty
        XCTAssertNoThrow([controller startAdSession]);
        [exp fulfill];
    }];
    [self waitForExpectationsWithTimeout:5.0 handler:nil];
}

// MARK: - removeElementsForReplay tests

- (void)test_removeElementsForReplay_removesEndCardViewSubview {
    PNLiteVASTPlayerViewController *controller = [[PNLiteVASTPlayerViewController alloc] init];
    [controller loadView];

    HyBidEndCardView *endCard = [[HyBidEndCardView alloc] initWithFrame:CGRectZero];
    [controller.view addSubview:endCard];
    controller.endCardView = endCard;

    [controller removeElementsForReplay];

    XCTAssertNil(endCard.superview, "HyBidEndCardView should be removed from superview after removeElementsForReplay");
    XCTAssertNil(controller.endCardView, "endCardView property should be nil after removeElementsForReplay");
}

- (void)test_removeElementsForReplay_removesCloseButtonSubview {
    PNLiteVASTPlayerViewController *controller = [[PNLiteVASTPlayerViewController alloc] init];
    [controller loadView];

    HyBidCloseButton *closeBtn = [[HyBidCloseButton alloc] initWithFrame:CGRectZero];
    [controller.view addSubview:closeBtn];

    [controller removeElementsForReplay];

    XCTAssertNil(closeBtn.superview, "HyBidCloseButton should be removed from superview after removeElementsForReplay");
}

- (void)test_removeElementsForReplay_withBothSubviews_removesAll {
    PNLiteVASTPlayerViewController *controller = [[PNLiteVASTPlayerViewController alloc] init];
    [controller loadView];

    HyBidEndCardView *endCard = [[HyBidEndCardView alloc] initWithFrame:CGRectZero];
    HyBidCloseButton *closeBtn = [[HyBidCloseButton alloc] initWithFrame:CGRectZero];
    [controller.view addSubview:endCard];
    [controller.view addSubview:closeBtn];
    controller.endCardView = endCard;

    [controller removeElementsForReplay];

    XCTAssertNil(endCard.superview);
    XCTAssertNil(closeBtn.superview);
    XCTAssertNil(controller.endCardView);
}

- (void)test_removeElementsForReplay_withNoSubviews_doesNotCrash {
    PNLiteVASTPlayerViewController *controller = [[PNLiteVASTPlayerViewController alloc] init];
    [controller loadView];

    XCTAssertNoThrow([controller removeElementsForReplay]);
    XCTAssertNil(controller.endCardView);
}

- (void)test_removeElementsForReplay_invalidatesEndCardStorekitDelayTimer {
    PNLiteVASTPlayerViewController *controller = [[PNLiteVASTPlayerViewController alloc] init];
    [controller loadView];

    HyBidEndCardView *endCard = [[HyBidEndCardView alloc] initWithFrame:CGRectZero];
    NSTimer *pendingTimer = [NSTimer scheduledTimerWithTimeInterval:60 repeats:NO block:^(NSTimer *t) {}];
    [endCard setValue:pendingTimer forKey:@"delayTimer"];
    [controller.view addSubview:endCard];
    controller.endCardView = endCard;

    [controller removeElementsForReplay];

    XCTAssertNil([endCard valueForKey:@"delayTimer"], "the end card's pending StoreKit delay timer should be invalidated before replay");
    [pendingTimer invalidate];
}

- (void)test_resetElementsForReplay_resetsAutomaticClickTrackingState {
    HyBidVASTEventProcessor *processor = mock([HyBidVASTEventProcessor class]);
    NSObject<PNLiteVASTPlayerViewControllerDelegate> *delegate = mockProtocol(@protocol(PNLiteVASTPlayerViewControllerDelegate));
    PNLiteVASTPlayerViewController *controller = [self automaticClickControllerWithProcessor:processor delegate:delegate];
    controller.currentEndCard = [[HyBidEndCard alloc] init];
    controller.hasTrackedVideoClick = YES;
    controller.hasTrackedClickEvent = YES;
    controller.hasTrackedCompanionClick = YES;
    controller.hasTrackedCompanionClickEvent = YES;
    controller.trackedEndCards = [NSMutableSet setWithObject:controller.currentEndCard];

    [controller resetElementsForReplay];

    XCTAssertFalse(controller.hasTrackedVideoClick);
    XCTAssertFalse(controller.hasTrackedClickEvent);
    XCTAssertFalse(controller.hasTrackedCompanionClick);
    XCTAssertFalse(controller.hasTrackedCompanionClickEvent);
    XCTAssertEqual(controller.trackedEndCards.count, 0);
    controller.shown = NO;
    HyBidSKAdNetworkViewController.shared.avoidAutoStoreKitPresentationAfterReplay = NO;
}

// MARK: - OMSDK main-thread marshaling (VMI-1622)
// The OMSDK sampling timer walks the registered ad view on the main runloop. setState: and
// moviePlayBackDidFinish: fire OMID events and mutate that view, so when they are reached from an
// off-main AVFoundation callback they must hop to the main thread instead of racing the tree walker.

- (void)test_setState_calledOffMainThread_defersTransitionToMainThread {
    PNLiteVASTPlayerViewController *controller = [[PNLiteVASTPlayerViewController alloc] init];
    [controller loadView];
    controller.currentState = kPNLiteVASTPlayerStateLoad;

    dispatch_semaphore_t bgObserved = dispatch_semaphore_create(0);
    __block BOOL calledOffMain = NO;
    __block NSUInteger stateOnCallingThread = 0;
    // A detached thread, not a global-queue block: the main thread is blocked below, and a saturated
    // GCD pool can delay a dispatch_async past the timeout, failing the test for unrelated reasons.
    [NSThread detachNewThreadWithBlock:^{
        calledOffMain = ![NSThread isMainThread];
        [controller setState:kPNLiteVASTPlayerStateReady];
        // The main thread is blocked below, so a correctly-marshaled transition cannot have run yet.
        stateOnCallingThread = controller.currentState;
        dispatch_semaphore_signal(bgObserved);
    }];
    // Block the main runloop until the background thread has observed the state, so the dispatched
    // transition cannot slip in and produce a false pass.
    intptr_t waitResult = dispatch_semaphore_wait(bgObserved, dispatch_time(DISPATCH_TIME_NOW, (int64_t)(2 * NSEC_PER_SEC)));
    XCTAssertEqual(waitResult, (intptr_t)0, @"background thread did not signal within 2s (possible off-main hang or crash)");

    XCTAssertTrue(calledOffMain, @"precondition: setState: must be invoked off the main thread");
    XCTAssertEqual(stateOnCallingThread, kPNLiteVASTPlayerStateLoad,
                   @"setState: off-main must not mutate state synchronously on the calling thread");

    XCTestExpectation *drained = [self expectationWithDescription:@"main queue drained"];
    dispatch_async(dispatch_get_main_queue(), ^{ [drained fulfill]; });
    [self waitForExpectationsWithTimeout:2 handler:nil];
    XCTAssertEqual(controller.currentState, kPNLiteVASTPlayerStateReady,
                   @"the deferred transition must be applied once the main queue runs");

    controller.currentState = kPNLiteVASTPlayerStateIdle; // keep dealloc quiet, mirrors existing tests
}

- (void)test_setState_calledOnMainThread_appliesTransitionSynchronously {
    PNLiteVASTPlayerViewController *controller = [[PNLiteVASTPlayerViewController alloc] init];
    [controller loadView];
    controller.currentState = kPNLiteVASTPlayerStateLoad;

    [controller setState:kPNLiteVASTPlayerStateReady]; // already on the main thread

    XCTAssertEqual(controller.currentState, kPNLiteVASTPlayerStateReady,
                   @"setState: on the main thread must stay synchronous (no behavior change)");

    controller.currentState = kPNLiteVASTPlayerStateIdle;
}

- (void)test_moviePlayBackDidFinish_calledOffMainThread_defersToMainThread {
    PNLiteVASTPlayerViewController *controller = [[PNLiteVASTPlayerViewController alloc] init];
    [controller loadView];
    NSNotification *note = [NSNotification notificationWithName:AVPlayerItemDidPlayToEndTimeNotification object:nil];

    dispatch_semaphore_t bgObserved = dispatch_semaphore_create(0);
    __block BOOL finishedOnCallingThread = YES;
    // A detached thread, not a global-queue block: the main thread is blocked below, and a saturated
    // GCD pool can delay a dispatch_async past the timeout, failing the test for unrelated reasons.
    [NSThread detachNewThreadWithBlock:^{
        [controller moviePlayBackDidFinish:note];
        finishedOnCallingThread = controller.isMoviePlaybackFinished;
        dispatch_semaphore_signal(bgObserved);
    }];
    intptr_t waitResult = dispatch_semaphore_wait(bgObserved, dispatch_time(DISPATCH_TIME_NOW, (int64_t)(2 * NSEC_PER_SEC)));
    XCTAssertEqual(waitResult, (intptr_t)0, @"background thread did not signal within 2s (possible off-main hang or crash)");

    XCTAssertFalse(finishedOnCallingThread,
                   @"moviePlayBackDidFinish: off-main must not run its body on the calling thread");

    XCTestExpectation *drained = [self expectationWithDescription:@"main queue drained"];
    dispatch_async(dispatch_get_main_queue(), ^{ [drained fulfill]; });
    [self waitForExpectationsWithTimeout:2 handler:nil];
    XCTAssertTrue(controller.isMoviePlaybackFinished,
                  @"the handler body must run once marshaled to the main thread");
}

// MARK: - VMI-1678 skip-offset ceiling removal

- (HyBidAd *)adWithRemoteConfigs:(NSDictionary *)jsondata hasEndCard:(BOOL)hasEndCard {
    NSDictionary *adDictionary = @{
        @"assetgroupid": @15,
        @"assets": @[],
        @"meta": @[ @{@"type": @"remoteconfigs", @"data": @{@"jsondata": jsondata}} ]
    };
    HyBidAdModel *adModel = [[HyBidAdModel alloc] initWithDictionary:adDictionary];
    HyBidAd *ad = [[HyBidAd alloc] initWithData:adModel withZoneID:@"1"];
    ad.hasEndCard = hasEndCard;
    return ad;
}

- (void)test_isValidToShowCustomCountdown_durationAboveSkipOffset_returnsYes {
    HyBidAd *ad = [self adWithRemoteConfigs:@{} hasEndCard:NO];
    TestableVASTPlayerViewController *controller = [[TestableVASTPlayerViewController alloc] initPlayerWithAdModel:ad withAdFormat:HyBidAdFormatInterstitial];
    controller.stubbedDuration = 60;
    controller.skipOffset = [[HyBidSkipOffset alloc] initWithOffset:@45 isCustom:YES];

    XCTAssertTrue([controller isValidToShowCustomCountdown]);
}

- (void)test_isValidToShowCustomCountdown_durationAtOrBelowSkipOffset_returnsNo {
    HyBidAd *ad = [self adWithRemoteConfigs:@{} hasEndCard:NO];
    TestableVASTPlayerViewController *controller = [[TestableVASTPlayerViewController alloc] initPlayerWithAdModel:ad withAdFormat:HyBidAdFormatInterstitial];
    controller.stubbedDuration = 60;
    // Skip offset above (or at) the creative duration: no skip control, close reachable only at natural end.
    controller.skipOffset = [[HyBidSkipOffset alloc] initWithOffset:@500 isCustom:YES];

    XCTAssertFalse([controller isValidToShowCustomCountdown]);
}

- (void)test_determineRewardedSkipOffsetForAd_negativeOffset_fallsBackToDefault {
    HyBidAd *ad = [self adWithRemoteConfigs:@{@"rewarded_video_skip_offset": @(-6)} hasEndCard:YES];
    PNLiteVASTPlayerViewController *controller = [[PNLiteVASTPlayerViewController alloc] initPlayerWithAdModel:ad withAdFormat:HyBidAdFormatRewarded];

    [controller determineRewardedSkipOffsetForAd:ad];

    XCTAssertEqual(controller.skipOffset.offset.integerValue, HyBidSkipOffset.DEFAULT_REWARDED_VIDEO_SKIP_OFFSET);
    XCTAssertFalse(controller.skipOffset.isCustom);
}

// MARK: - VMI-1698 OM Loaded event skippable flag
// OM gets the second the player shows its Skip/Close button, -1 when no button appears before the video ends.
// How the offset is resolved is covered by HyBidSkipOffsetResolverTests and the applySkipOffset tests.

- (TestableVASTPlayerViewController *)controllerWithFormat:(HyBidAdFormatForVASTPlayer)adFormat
                                                  duration:(Float64)duration
                                                closeTimer:(HyBidSkipOffset *)closeTimer
                                                vastString:(NSString *)vastString {
    return [self controllerWithFormat:adFormat duration:duration closeTimer:closeTimer vastString:vastString remoteConfigs:@{}];
}

- (TestableVASTPlayerViewController *)controllerWithFormat:(HyBidAdFormatForVASTPlayer)adFormat
                                                  duration:(Float64)duration
                                                closeTimer:(HyBidSkipOffset *)closeTimer
                                                vastString:(NSString *)vastString
                                             remoteConfigs:(NSDictionary *)remoteConfigs {
    HyBidAd *ad = [self adWithRemoteConfigs:remoteConfigs hasEndCard:NO];
    TestableVASTPlayerViewController *controller = [[TestableVASTPlayerViewController alloc] initPlayerWithAdModel:ad withAdFormat:adFormat];
    controller.stubbedDuration = duration;
    if (closeTimer) {
        controller.skipOffset = closeTimer;
    }
    // The fixture VAST (AdResponse.json) has no skipoffset; its remote configs are not used here.
    NSString *vast = vastString ?: [self automaticClickAdFromTestBundleWithRemoteConfigs:@{}].vast;
    [controller applySkipOffsetFromVastArray:@[[vast dataUsingEncoding:NSUTF8StringEncoding]]];
    return controller;
}

- (void)test_omidSkipOffset_rewardedLongerThanCloseTimer_isSkippableAtCloseTimer {
    TestableVASTPlayerViewController *controller = [self controllerWithFormat:HyBidAdFormatRewarded duration:60 closeTimer:nil vastString:nil];

    XCTAssertEqual([controller omidSkipOffset], (CGFloat)HyBidSkipOffset.DEFAULT_REWARDED_VIDEO_SKIP_OFFSET);
}

- (void)test_omidSkipOffset_rewardedNotLongerThanCloseTimer_isNonSkippable {
    TestableVASTPlayerViewController *controller = [self controllerWithFormat:HyBidAdFormatRewarded duration:30 closeTimer:nil vastString:nil];

    // The close timer fires only at the end of the video, so no button is shown before it.
    XCTAssertEqual([controller omidSkipOffset], -1.0);
}

- (void)test_omidSkipOffset_rewardedWithInvalidVASTSkipOffset_isNonSkippable {
    NSString *vastString = [self vastInlineXMLWithSkipOffset:@"abc" duration:@"00:00:30"];
    TestableVASTPlayerViewController *controller = [self controllerWithFormat:HyBidAdFormatRewarded duration:30 closeTimer:nil vastString:vastString];

    XCTAssertEqual([controller omidSkipOffset], -1.0);
}

- (void)test_omidSkipOffset_rewardedWithZeroVASTSkipOffset_isSkippableAtOnce {
    NSString *vastString = [self vastInlineXMLWithSkipOffset:@"00:00:00" duration:@"00:00:20"];
    TestableVASTPlayerViewController *controller = [self controllerWithFormat:HyBidAdFormatRewarded duration:20 closeTimer:nil vastString:vastString];

    XCTAssertEqual([controller omidSkipOffset], 0.0);
}

- (void)test_omidSkipOffset_rewardedWithRemoteSkipOffset_isSkippableAtRemoteOffset {
    TestableVASTPlayerViewController *controller = [self controllerWithFormat:HyBidAdFormatRewarded
                                                                     duration:60
                                                                   closeTimer:nil
                                                                   vastString:nil
                                                                remoteConfigs:@{@"rewarded_video_skip_offset": @10}];

    XCTAssertEqual([controller omidSkipOffset], 10.0);
}

- (void)test_omidSkipOffset_interstitialWithVASTSkipOffset_isSkippableAtVASTOffset {
    HyBidSkipOffset *closeTimer = [[HyBidSkipOffset alloc] initWithOffset:@(HyBidSkipOffset.DEFAULT_SKIP_OFFSET_WITHOUT_ENDCARD) isCustom:YES];
    NSString *vastString = [self vastInlineXMLWithSkipOffset:@"00:00:05" duration:@"00:00:20"];
    TestableVASTPlayerViewController *controller = [self controllerWithFormat:HyBidAdFormatInterstitial duration:20 closeTimer:closeTimer vastString:vastString];

    XCTAssertEqual([controller omidSkipOffset], 5.0);
}

- (void)test_omidSkipOffset_interstitialWithCloseTimer_isSkippableAtCloseTimer {
    // HyBidInterstitialAd passes its close timer to the player before loading, as for a real Interstitial.
    HyBidSkipOffset *closeTimer = [[HyBidSkipOffset alloc] initWithOffset:@(HyBidSkipOffset.DEFAULT_SKIP_OFFSET_WITHOUT_ENDCARD) isCustom:YES];
    TestableVASTPlayerViewController *controller = [self controllerWithFormat:HyBidAdFormatInterstitial duration:30 closeTimer:closeTimer vastString:nil];

    XCTAssertEqual([controller omidSkipOffset], (CGFloat)HyBidSkipOffset.DEFAULT_SKIP_OFFSET_WITHOUT_ENDCARD);
}

- (void)test_omidSkipOffset_banner_isNonSkippable {
    HyBidSkipOffset *skipOffset = [[HyBidSkipOffset alloc] initWithOffset:@5 isCustom:YES];
    TestableVASTPlayerViewController *controller = [self controllerWithFormat:HyBidAdFormatBanner duration:30 closeTimer:skipOffset vastString:nil];

    // Banner and MRect show no skip control.
    XCTAssertEqual([controller omidSkipOffset], -1.0);
}

// MARK: - VMI-1729 percentage skip offset remote config

- (void)test_videoSkipOffsetPercentage_returnsRawPercentString {
    HyBidAd *ad = [self adWithRemoteConfigs:@{@"video_skip_offset": @"20%"} hasEndCard:YES];

    XCTAssertEqualObjects(ad.videoSkipOffsetPercentage, @"20%");
    XCTAssertNil(ad.videoSkipOffset);
}

- (void)test_rewardedVideoSkipOffsetPercentage_returnsRawPercentString {
    HyBidAd *ad = [self adWithRemoteConfigs:@{@"rewarded_video_skip_offset": @"20%"} hasEndCard:YES];

    XCTAssertEqualObjects(ad.rewardedVideoSkipOffsetPercentage, @"20%");
    XCTAssertNil(ad.rewardedVideoSkipOffset);
}

- (void)test_videoSkipOffsetPercentage_absoluteValue_returnsNil {
    HyBidAd *ad = [self adWithRemoteConfigs:@{@"video_skip_offset": @12} hasEndCard:YES];

    XCTAssertNil(ad.videoSkipOffsetPercentage);
    XCTAssertEqualObjects(ad.videoSkipOffset, @12);
}

- (void)test_videoSkipOffsetPercentage_absent_returnsNil {
    HyBidAd *ad = [self adWithRemoteConfigs:@{} hasEndCard:YES];

    XCTAssertNil(ad.videoSkipOffsetPercentage);
    XCTAssertNil(ad.videoSkipOffset);
}

// MARK: - VMI-1729 skip offset chain collection
// The resolution rules are covered by HyBidSkipOffsetResolverTests; these tests cover what the
// controller feeds into the resolver and what it does with the result.

- (PNLiteVASTPlayerViewController *)interstitialControllerWithRemoteConfigs:(NSDictionary *)jsondata {
    HyBidAd *ad = [self adWithRemoteConfigs:jsondata hasEndCard:YES];
    return [[PNLiteVASTPlayerViewController alloc] initPlayerWithAdModel:ad withAdFormat:HyBidAdFormatInterstitial];
}

- (RecordingProcessorVASTPlayerViewController *)recordingInterstitialControllerWithVASTString:(NSString *)vastString {
    HyBidAd *ad = [self adWithRemoteConfigs:@{} hasEndCard:YES];
    RecordingProcessorVASTPlayerViewController *controller = [[RecordingProcessorVASTPlayerViewController alloc] initPlayerWithAdModel:ad withAdFormat:HyBidAdFormatInterstitial];
    controller.vastArray = [self vastChainDocumentsFromXML:vastString];
    [controller setValue:vastString forKey:@"vastString"];
    return controller;
}

// The chain fixtures list each wrapper and the inline as an <Ad> of one file. The parser hands the player
// one document per hop, and the player reads only the first Ad of each document, so split them that way.
- (NSArray<NSData *> *)vastChainDocumentsFromXML:(NSString *)xml {
    NSRegularExpression *adRegex = [NSRegularExpression regularExpressionWithPattern:@"<Ad[\\s>][\\s\\S]*?</Ad>" options:0 error:nil];
    NSMutableArray<NSData *> *documents = [NSMutableArray array];
    for (NSTextCheckingResult *match in [adRegex matchesInString:xml options:0 range:NSMakeRange(0, xml.length)]) {
        NSString *document = [NSString stringWithFormat:@"<VAST version=\"3.0\">%@</VAST>", [xml substringWithRange:match.range]];
        [documents addObject:[document dataUsingEncoding:NSUTF8StringEncoding]];
    }
    return documents;
}

- (NSString *)vastWrapperInlineXMLWithWrapperSkipOffset:(NSString *)wrapperSkipOffset
                                       inlineSkipOffset:(NSString *)inlineSkipOffset
                                        inlineDuration:(NSString *)inlineDuration {
    NSString *template = [self readFromTxtFileNamed:@"vast_wrapper_inline_skipoffset_template"];
    template = [template stringByReplacingOccurrencesOfString:@"__WRAPPER_SKIPOFFSET__" withString:wrapperSkipOffset];
    template = [template stringByReplacingOccurrencesOfString:@"__INLINE_SKIPOFFSET__" withString:inlineSkipOffset];
    template = [template stringByReplacingOccurrencesOfString:@"__INLINE_DURATION__" withString:inlineDuration];
    return template;
}

- (NSString *)vastInlineXMLWithSkipOffset:(NSString *)skipOffset duration:(NSString *)duration {
    NSString *template = [self readFromTxtFileNamed:@"vast_inline_skipoffset_template"];
    template = [template stringByReplacingOccurrencesOfString:@"__SKIPOFFSET__" withString:skipOffset];
    template = [template stringByReplacingOccurrencesOfString:@"__DURATION__" withString:duration];
    return template;
}

- (void)test_applySkipOffset_remoteConfigPercentage_resolvesAgainstVASTDuration {
    // Fixture VAST (AdResponse.json) has <Duration>00:00:14</Duration>; 20% of 14s rounds to 3s.
    HyBidAd *ad = [self automaticClickAdFromTestBundleWithRemoteConfigs:@{@"video_skip_offset": @"20%"}];
    PNLiteVASTPlayerViewController *controller = [[PNLiteVASTPlayerViewController alloc] initPlayerWithAdModel:ad
                                                                                                 withAdFormat:HyBidAdFormatInterstitial];

    [controller applySkipOffsetFromVastArray:@[[ad.vast dataUsingEncoding:NSUTF8StringEncoding]]];

    XCTAssertEqual(controller.skipOffset.offset.integerValue, 3);
    XCTAssertFalse(controller.skipOffset.isCustom);
}

- (void)test_applySkipOffset_rewardedRemoteConfigPercentage_resolvesAgainstVASTDuration {
    HyBidAd *ad = [self automaticClickAdFromTestBundleWithRemoteConfigs:@{@"rewarded_video_skip_offset": @"20%"}];
    PNLiteVASTPlayerViewController *controller = [[PNLiteVASTPlayerViewController alloc] initPlayerWithAdModel:ad
                                                                                                 withAdFormat:HyBidAdFormatRewarded];

    [controller applySkipOffsetFromVastArray:@[[ad.vast dataUsingEncoding:NSUTF8StringEncoding]]];

    XCTAssertEqual(controller.skipOffset.offset.integerValue, 3);
    XCTAssertFalse(controller.skipOffset.isCustom);
}

- (void)test_applySkipOffset_rewardedRemoteConfigPercentageBelowVASTPercentage_remoteConfigWins {
    NSString *vastString = [self vastInlineXMLWithSkipOffset:@"50%" duration:@"00:00:20"];
    HyBidAd *ad = [self adWithRemoteConfigs:@{@"rewarded_video_skip_offset": @"20%"} hasEndCard:YES];
    PNLiteVASTPlayerViewController *controller = [[PNLiteVASTPlayerViewController alloc] initPlayerWithAdModel:ad
                                                                                                 withAdFormat:HyBidAdFormatRewarded];

    [controller applySkipOffsetFromVastArray:@[[vastString dataUsingEncoding:NSUTF8StringEncoding]]];

    XCTAssertEqual(controller.skipOffset.offset.integerValue, 4);
    XCTAssertFalse(controller.skipOffset.isCustom);
}

- (void)test_applySkipOffset_remoteConfigPercentageWithoutDuration_keepsCurrentSkipOffset {
    NSString *vastString = [self readFromTxtFileNamed:@"vast_percentage_no_duration"];
    PNLiteVASTPlayerViewController *controller = [self interstitialControllerWithRemoteConfigs:@{@"video_skip_offset": @"0%"}];

    [controller applySkipOffsetFromVastArray:@[[vastString dataUsingEncoding:NSUTF8StringEncoding]]];

    XCTAssertNil(controller.skipOffset);
}

- (void)test_applySkipOffset_validInlinePercentage_winsOverWrapperAbsolute {
    NSString *vastString = [self vastWrapperInlineXMLWithWrapperSkipOffset:@"00:00:08"
                                                         inlineSkipOffset:@"20%"
                                                           inlineDuration:@"00:00:30"];
    RecordingProcessorVASTPlayerViewController *controller = [self recordingInterstitialControllerWithVASTString:vastString];

    [controller applySkipOffsetFromVastArray:controller.vastArray];

    XCTAssertEqual(controller.skipOffset.offset.integerValue, 6);
    XCTAssertTrue(controller.skipOffset.isCustom);
    XCTAssertEqual(controller.recordingProcessor.sentURLs.count, 0);
}

- (void)test_applySkipOffset_wrapperPercentage_resolvesAgainstInlineDuration {
    NSString *vastString = [self vastWrapperInlineXMLWithWrapperSkipOffset:@"20%"
                                                         inlineSkipOffset:@"-1"
                                                           inlineDuration:@"00:00:30"];
    PNLiteVASTPlayerViewController *controller = [self interstitialControllerWithRemoteConfigs:@{}];

    [controller applySkipOffsetFromVastArray:[self vastChainDocumentsFromXML:vastString]];

    XCTAssertEqual(controller.skipOffset.offset.integerValue, 6);
    XCTAssertTrue(controller.skipOffset.isCustom);
}

- (void)test_applySkipOffset_wrapperPercentage_skipsIntermediateWrapperDuration_resolvesAgainstInline {
    // Wrapper1 "20%" without Duration, Wrapper2 without skipoffset but with a 5s Duration,
    // Inline without skipoffset and a 30s Duration: 20% resolves against the Inline, not Wrapper2.
    NSString *vastString = [self readFromTxtFileNamed:@"vast_wrapper_chain_percentage"];
    PNLiteVASTPlayerViewController *controller = [self interstitialControllerWithRemoteConfigs:@{}];

    [controller applySkipOffsetFromVastArray:[self vastChainDocumentsFromXML:vastString]];

    XCTAssertEqual(controller.skipOffset.offset.integerValue, 6);
    XCTAssertTrue(controller.skipOffset.isCustom);
}

- (void)test_applySkipOffset_innerWrapperPercentage_overridesOuterWrapperAbsolute {
    NSString *vastString = [self readFromTxtFileNamed:@"vast_wrapper_chain_inner_percentage_overrides_outer"];
    PNLiteVASTPlayerViewController *controller = [self interstitialControllerWithRemoteConfigs:@{}];

    [controller applySkipOffsetFromVastArray:[self vastChainDocumentsFromXML:vastString]];

    XCTAssertEqual(controller.skipOffset.offset.integerValue, 6);
    XCTAssertTrue(controller.skipOffset.isCustom);
}

- (void)test_applySkipOffset_multipleLinearCreatives_resolvesAgainstFirstDuration {
    NSString *vastString = [self readFromTxtFileNamed:@"vast_multiple_linear_creatives"];
    PNLiteVASTPlayerViewController *controller = [self interstitialControllerWithRemoteConfigs:@{@"video_skip_offset": @"50%"}];

    [controller applySkipOffsetFromVastArray:@[[vastString dataUsingEncoding:NSUTF8StringEncoding]]];

    XCTAssertEqual(controller.skipOffset.offset.integerValue, 10);
    XCTAssertFalse(controller.skipOffset.isCustom);
}

- (void)test_applySkipOffset_multipleLinearCreatives_appliesOnlyFirstCreativesSkipOffset {
    NSString *vastString = [self readFromTxtFileNamed:@"vast_multiple_linear_creatives_conflicting_skipoffsets"];
    PNLiteVASTPlayerViewController *controller = [self interstitialControllerWithRemoteConfigs:@{}];

    [controller applySkipOffsetFromVastArray:@[[vastString dataUsingEncoding:NSUTF8StringEncoding]]];

    XCTAssertEqual(controller.skipOffset.offset.integerValue, 8);
    XCTAssertTrue(controller.skipOffset.isCustom);
}

- (void)test_applySkipOffset_companionOnlyFirstCreative_resolvesFirstLinear {
    NSString *vastString =
        @"<VAST version=\"3.0\"><Ad id=\"1\"><InLine>"
         "<AdSystem>Test</AdSystem><AdTitle>Test</AdTitle>"
         "<Impression><![CDATA[https://example.com/impression]]></Impression>"
         "<Creatives>"
         "<Creative id=\"1\"><CompanionAds><Companion width=\"480\" height=\"320\">"
         "<HTMLResource><![CDATA[<img src=\"https://example.com/companion.jpg\">]]></HTMLResource>"
         "</Companion></CompanionAds></Creative>"
         "<Creative id=\"2\"><Linear skipoffset=\"20%\"><Duration>00:00:20</Duration></Linear></Creative>"
         "</Creatives>"
         "</InLine></Ad></VAST>";
    PNLiteVASTPlayerViewController *controller = [self interstitialControllerWithRemoteConfigs:@{}];

    [controller applySkipOffsetFromVastArray:@[[vastString dataUsingEncoding:NSUTF8StringEncoding]]];

    XCTAssertEqual(controller.skipOffset.offset.integerValue, 4);
    XCTAssertTrue(controller.skipOffset.isCustom);
}

- (void)test_applySkipOffset_adPodSecondAd_doesNotOverridePlayedAdSkipOffset {
    NSString *vastString = [self readFromTxtFileNamed:@"vast_ad_pod_second_ad_does_not_override_played_ad_skipoffset"];
    PNLiteVASTPlayerViewController *controller = [self interstitialControllerWithRemoteConfigs:@{}];

    [controller applySkipOffsetFromVastArray:@[[vastString dataUsingEncoding:NSUTF8StringEncoding]]];

    XCTAssertEqual(controller.skipOffset.offset.integerValue, 8);
    XCTAssertTrue(controller.skipOffset.isCustom);
}

- (void)test_applySkipOffset_unresolvableInlinePercentage_doesNotLeakIntoNextAd {
    NSString *vastString = [self readFromTxtFileNamed:@"vast_unresolvable_inline_percentage_does_not_leak"];
    PNLiteVASTPlayerViewController *controller = [self interstitialControllerWithRemoteConfigs:@{}];

    [controller applySkipOffsetFromVastArray:@[[vastString dataUsingEncoding:NSUTF8StringEncoding]]];

    XCTAssertNil(controller.skipOffset);
}

- (void)test_applySkipOffset_banner_doesNotApplySkipOffset {
    NSString *vastString = [self vastWrapperInlineXMLWithWrapperSkipOffset:@"20%"
                                                         inlineSkipOffset:@"-1"
                                                           inlineDuration:@"00:00:30"];
    HyBidAd *ad = [self adWithRemoteConfigs:@{} hasEndCard:YES];
    PNLiteVASTPlayerViewController *controller = [[PNLiteVASTPlayerViewController alloc] initPlayerWithAdModel:ad withAdFormat:HyBidAdFormatBanner];

    [controller applySkipOffsetFromVastArray:[self vastChainDocumentsFromXML:vastString]];

    XCTAssertNil(controller.skipOffset);
}

- (void)test_applySkipOffset_bannerInvalidSkipOffset_doesNotSendError {
    NSString *vastString = [self vastWrapperInlineXMLWithWrapperSkipOffset:@"00:00:08"
                                                         inlineSkipOffset:@"garbage"
                                                           inlineDuration:@"00:01:00"];
    HyBidAd *ad = [self adWithRemoteConfigs:@{} hasEndCard:YES];
    RecordingProcessorVASTPlayerViewController *controller = [[RecordingProcessorVASTPlayerViewController alloc] initPlayerWithAdModel:ad withAdFormat:HyBidAdFormatBanner];
    controller.vastArray = @[[vastString dataUsingEncoding:NSUTF8StringEncoding]];
    [controller setValue:vastString forKey:@"vastString"];
    controller.vastEventProcessor = [controller createVASTEventProcessor];

    [controller applySkipOffsetFromVastArray:controller.vastArray];

    XCTAssertNil(controller.skipOffset);
    XCTAssertNotNil(controller.recordingProcessor);
    XCTAssertEqual(controller.recordingProcessor.sentURLs.count, 0);
}

// MARK: - VMI-1729 invalid skipoffset error 101

- (void)test_applySkipOffset_invalidInline_fallsBackToDefaultAndSendsError101Once {
    NSString *vastString = [self vastWrapperInlineXMLWithWrapperSkipOffset:@"00:00:08"
                                                         inlineSkipOffset:@"garbage"
                                                           inlineDuration:@"00:01:00"];
    RecordingProcessorVASTPlayerViewController *controller = [self recordingInterstitialControllerWithVASTString:vastString];

    [controller applySkipOffsetFromVastArray:controller.vastArray];

    XCTAssertEqual(controller.skipOffset.offset.integerValue, HyBidSkipOffset.DEFAULT_VIDEO_SKIP_OFFSET);
    XCTAssertFalse(controller.skipOffset.isCustom);
    NSArray *expectedURLs = @[@"https://example.com/wrapper-error?reason=101", @"https://example.com/inline-error?reason=101"];
    XCTAssertEqualObjects([NSSet setWithArray:controller.recordingProcessor.sentURLs], [NSSet setWithArray:expectedURLs]);
    XCTAssertEqual(controller.recordingProcessor.sentURLs.count, 2);
}

- (void)test_applySkipOffset_invalidWrapperValidInline_usesInlineWithoutError {
    NSString *vastString = [self vastWrapperInlineXMLWithWrapperSkipOffset:@"garbage"
                                                         inlineSkipOffset:@"00:00:05"
                                                           inlineDuration:@"00:01:00"];
    RecordingProcessorVASTPlayerViewController *controller = [self recordingInterstitialControllerWithVASTString:vastString];

    [controller applySkipOffsetFromVastArray:controller.vastArray];

    XCTAssertEqual(controller.skipOffset.offset.integerValue, 5);
    XCTAssertTrue(controller.skipOffset.isCustom);
    XCTAssertEqual(controller.recordingProcessor.sentURLs.count, 0);
}

- (void)test_applySkipOffset_emptyInline_keepsWrapperWithoutError {
    NSString *vastString = [self vastWrapperInlineXMLWithWrapperSkipOffset:@"00:00:08"
                                                         inlineSkipOffset:@""
                                                           inlineDuration:@"00:01:00"];
    RecordingProcessorVASTPlayerViewController *controller = [self recordingInterstitialControllerWithVASTString:vastString];

    [controller applySkipOffsetFromVastArray:controller.vastArray];

    XCTAssertEqual(controller.skipOffset.offset.integerValue, 8);
    XCTAssertTrue(controller.skipOffset.isCustom);
    XCTAssertEqual(controller.recordingProcessor.sentURLs.count, 0);
}

- (void)test_applySkipOffset_whitespacePaddedAbsentInline_keepsWrapperWithoutError {
    NSString *vastString = [self vastWrapperInlineXMLWithWrapperSkipOffset:@"00:00:08"
                                                         inlineSkipOffset:@" -1 "
                                                           inlineDuration:@"00:01:00"];
    RecordingProcessorVASTPlayerViewController *controller = [self recordingInterstitialControllerWithVASTString:vastString];

    [controller applySkipOffsetFromVastArray:controller.vastArray];

    XCTAssertEqual(controller.skipOffset.offset.integerValue, 8);
    XCTAssertTrue(controller.skipOffset.isCustom);
    XCTAssertEqual(controller.recordingProcessor.sentURLs.count, 0);
}

- (void)test_resetElementsForReplay_reusesResolvedSkipOffsetWithoutResendingError {
    NSString *vastString = [self vastInlineXMLWithSkipOffset:@"garbage" duration:@"00:01:00"];
    RecordingProcessorVASTPlayerViewController *controller = [self recordingInterstitialControllerWithVASTString:vastString];
    controller.currentEndCard = [[HyBidEndCard alloc] init];
    [controller applySkipOffsetFromVastArray:controller.vastArray];
    XCTAssertEqualObjects(controller.recordingProcessor.sentURLs, @[@"https://example.com/error?reason=101"]);
    HyBidSkipOffset *resolvedSkipOffset = controller.skipOffset;

    XCTAssertNoThrow([controller resetElementsForReplay]);

    XCTAssertEqual(controller.skipOffset, resolvedSkipOffset);
    XCTAssertEqual(controller.recordingProcessor.sentURLs.count, 0);
    controller.shown = NO;
    HyBidSKAdNetworkViewController.shared.avoidAutoStoreKitPresentationAfterReplay = NO;
}

// MARK: - Helper Methods

- (NSString *)readFromTxtFileNamed:(NSString *)name
{
    NSBundle *bundle = [NSBundle bundleForClass:[self class]];
    NSString *filepath = [bundle pathForResource:name ofType:@"xml"];

    NSError *error;
    NSString *fileContents = [NSString stringWithContentsOfFile:filepath encoding:NSUTF8StringEncoding error:&error];

    if (error) {
        XCTFail(@"Error reading file: %@", error.localizedDescription);
        return nil;
    }

    return fileContents;
}

- (HyBidAd *)automaticClickAdFromTestBundle {
    return [self automaticClickAdFromTestBundleWithRemoteConfigs:nil];
}

- (HyBidAd *)automaticClickAdFromTestBundleWithRemoteConfigs:(NSDictionary *)remoteConfigs {
    NSBundle *bundle = [NSBundle bundleForClass:[self class]];
    NSString *path = [bundle pathForResource:@"AdResponse" ofType:@"json"];
    XCTAssertNotNil(path);
    NSData *data = [NSData dataWithContentsOfFile:path];
    XCTAssertNotNil(data);

    NSError *error = nil;
    NSMutableDictionary *json = [NSJSONSerialization JSONObjectWithData:data options:NSJSONReadingMutableContainers error:&error];
    XCTAssertNil(error);
    XCTAssertTrue([json isKindOfClass:[NSMutableDictionary class]]);
    NSMutableArray *metadata = json[@"ads"][0][@"meta"];
    NSMutableDictionary *skAdNetworkData;
    NSMutableDictionary *remoteConfigsData;
    for (NSMutableDictionary *entry in metadata) {
        if ([entry[@"type"] isEqualToString:@"skadnetwork"]) {
            skAdNetworkData = entry[@"data"];
        } else if ([entry[@"type"] isEqualToString:@"remoteconfigs"]) {
            remoteConfigsData = entry[@"data"][@"jsondata"];
        }
    }
    XCTAssertNotNil(skAdNetworkData);
    skAdNetworkData[HyBidSKAdNetworkParameter.click] = @YES;
    if (remoteConfigs.count > 0) {
        XCTAssertNotNil(remoteConfigsData);
        [remoteConfigsData addEntriesFromDictionary:remoteConfigs];
    }

    PNLiteResponseModel *response = [[PNLiteResponseModel alloc] initWithDictionary:json];
    XCTAssertEqual(response.ads.count, 1);
    HyBidAd *ad = [[HyBidAd alloc] initWithData:response.ads.firstObject withZoneID:@"4"];
    XCTAssertTrue(ad.vast.length > 0);
    XCTAssertTrue([ad.vast containsString:@"<ClickTracking"]);
    XCTAssertTrue([[ad getSkAdNetworkModel].productParameters[HyBidSKAdNetworkParameter.click] boolValue]);
    return ad;
}

- (PNLiteVASTPlayerViewController *)automaticClickControllerWithProcessor:(HyBidVASTEventProcessor *)processor
                                                                  delegate:(NSObject<PNLiteVASTPlayerViewControllerDelegate> *)delegate {
    return [self automaticClickControllerWithProcessor:processor delegate:delegate remoteConfigs:nil];
}

- (PNLiteVASTPlayerViewController *)automaticClickControllerWithProcessor:(HyBidVASTEventProcessor *)processor
                                                                  delegate:(NSObject<PNLiteVASTPlayerViewControllerDelegate> *)delegate
                                                             remoteConfigs:(NSDictionary *)remoteConfigs {
    HyBidAd *ad = [self automaticClickAdFromTestBundleWithRemoteConfigs:remoteConfigs];
    PNLiteVASTPlayerViewController *controller = [[PNLiteVASTPlayerViewController alloc] initPlayerWithAdModel:ad
                                                                                                 withAdFormat:HyBidAdFormatInterstitial];
    controller.vastArray = @[[ad.vast dataUsingEncoding:NSUTF8StringEncoding]];
    controller.vastEventProcessor = processor;
    controller.delegate = delegate;
    [controller setValue:nil forKey:@"skAdModel"];
    return controller;
}

- (HyBidVASTAd *)vastAdFromAd:(HyBidAd *)ad {
    HyBidXMLEx *parser = [HyBidXMLEx parserWithXML:ad.vast];
    NSArray *elements = [[parser rootElement] query:@"Ad"];
    XCTAssertTrue(elements.count > 0);
    return [[HyBidVASTAd alloc] initWithXMLElement:elements.firstObject vastVersion:[[parser rootElement] attribute:@"version"]];
}

- (NSArray<NSString *> *)trackingClickURLsForController:(PNLiteVASTPlayerViewController *)controller {
    NSArray<NSString *> *trackingClickURLs = [controller gettingTrackingAndThroughClickURL][@"trackingClickURLs"];
    XCTAssertEqual(trackingClickURLs.count, 3);
    XCTAssertEqualObjects(trackingClickURLs.firstObject, @"https://backend.europe-west4gcp0.pubnative.net/mockdsp/v1/tracker/clickTracking");
    return trackingClickURLs;
}

- (void)verifyAutomaticClickTrackingWithInvocations:(void (^)(PNLiteVASTPlayerViewController *controller))invocations
                               delegateVerification:(void (^)(NSObject<PNLiteVASTPlayerViewControllerDelegate> *delegate))delegateVerification {
    [self verifyAutomaticClickTrackingWithRemoteConfigs:nil
                                    expectedTrackedClicks:1
                                              invocations:invocations
                                     delegateVerification:delegateVerification];
}

- (void)verifyAutomaticClickTrackingWithRemoteConfigs:(NSDictionary *)remoteConfigs
                                expectedTrackedClicks:(NSUInteger)expectedTrackedClicks
                                          invocations:(void (^)(PNLiteVASTPlayerViewController *controller))invocations
                                 delegateVerification:(void (^)(NSObject<PNLiteVASTPlayerViewControllerDelegate> *delegate))delegateVerification {
    HyBidVASTEventProcessor *processor = mock([HyBidVASTEventProcessor class]);
    NSObject<PNLiteVASTPlayerViewControllerDelegate> *delegate = mockProtocol(@protocol(PNLiteVASTPlayerViewControllerDelegate));
    PNLiteVASTPlayerViewController *controller = [self automaticClickControllerWithProcessor:processor
                                                                                    delegate:delegate
                                                                               remoteConfigs:remoteConfigs];
    NSArray *trackingClickURLs = [self trackingClickURLsForController:controller];

    invocations(controller);

    [verifyCount(processor, times(expectedTrackedClicks)) sendVASTUrls:trackingClickURLs withType:HyBidVASTClickTrackingURL];
    [verifyCount(processor, times(expectedTrackedClicks)) trackEventWithType:HyBidVASTAdTrackingEventType_click];
    delegateVerification(delegate);
}

- (HyBidEndCardView *)automaticClickEndCardViewWithDelegate:(NSObject<HyBidEndCardViewDelegate> *)delegate
                                                  processor:(HyBidVASTEventProcessor *)processor
                                      shouldTriggerAdClick:(BOOL)shouldTriggerAdClick {
    return [self automaticClickEndCardViewWithDelegate:delegate
                                             processor:processor
                                 shouldTriggerAdClick:shouldTriggerAdClick
                               hasTrackedEndCardClick:NO
                                 hasTrackedVideoClick:NO
                                 hasTrackedCompanionClickEvent:NO
                             hasTrackedCompanionClick:NO];
}

- (HyBidEndCardView *)automaticClickEndCardViewWithDelegate:(NSObject<HyBidEndCardViewDelegate> *)delegate
                                                  processor:(HyBidVASTEventProcessor *)processor
                                      shouldTriggerAdClick:(BOOL)shouldTriggerAdClick
                                    hasTrackedEndCardClick:(BOOL)hasTrackedEndCardClick
                                      hasTrackedVideoClick:(BOOL)hasTrackedVideoClick
                                      hasTrackedCompanionClickEvent:(BOOL)hasTrackedCompanionClickEvent
                                  hasTrackedCompanionClick:(BOOL)hasTrackedCompanionClick {
    return [self automaticClickEndCardViewWithAd:[self automaticClickAdFromTestBundle]
                                        delegate:delegate
                                       processor:processor
                            shouldTriggerAdClick:shouldTriggerAdClick
                          hasTrackedEndCardClick:hasTrackedEndCardClick
                            hasTrackedVideoClick:hasTrackedVideoClick
                            hasTrackedCompanionClickEvent:hasTrackedCompanionClickEvent
                        hasTrackedCompanionClick:hasTrackedCompanionClick];
}

- (HyBidEndCardView *)automaticClickEndCardViewContinuingFromController:(PNLiteVASTPlayerViewController *)controller
                                                              processor:(HyBidVASTEventProcessor *)processor
                                                  shouldTriggerAdClick:(BOOL)shouldTriggerAdClick
                                                hasTrackedEndCardClick:(BOOL)hasTrackedEndCardClick {
    return [self automaticClickEndCardViewWithDelegate:controller
                                             processor:processor
                                 shouldTriggerAdClick:shouldTriggerAdClick
                               hasTrackedEndCardClick:hasTrackedEndCardClick
                                 hasTrackedVideoClick:controller.hasTrackedVideoClick
                                 hasTrackedCompanionClickEvent:controller.hasTrackedCompanionClickEvent
                             hasTrackedCompanionClick:controller.hasTrackedCompanionClick];
}

- (HyBidEndCardView *)automaticClickEndCardViewWithAd:(HyBidAd *)ad
                                             delegate:(NSObject<HyBidEndCardViewDelegate> *)delegate
                                            processor:(HyBidVASTEventProcessor *)processor
                                 shouldTriggerAdClick:(BOOL)shouldTriggerAdClick
                               hasTrackedEndCardClick:(BOOL)hasTrackedEndCardClick
                                 hasTrackedVideoClick:(BOOL)hasTrackedVideoClick
                                 hasTrackedCompanionClickEvent:(BOOL)hasTrackedCompanionClickEvent
                             hasTrackedCompanionClick:(BOOL)hasTrackedCompanionClick {
    HyBidEndCardView *endCardView = [self endCardViewOfClass:[HyBidEndCardView class]
                                                          ad:ad
                                                      vastAd:nil
                                                    delegate:delegate
                                              viewController:[[UIViewController alloc] init]
                                      hasTrackedEndCardClick:hasTrackedEndCardClick
                                        hasTrackedVideoClick:hasTrackedVideoClick
                                        hasTrackedCompanionClickEvent:hasTrackedCompanionClickEvent
                                    hasTrackedCompanionClick:hasTrackedCompanionClick];
    HyBidEndCard *endCard = [[HyBidEndCard alloc] init];
    endCard.content = shouldTriggerAdClick ? @"https://customendcard.verve.com/click" : @"<html></html>";
    endCard.clickTrackings = @[@"https://companion-click.example"];
    endCard.isCustomEndCard = shouldTriggerAdClick;
    endCardView.endCard = endCard;
    endCardView.vastEventProcessor = processor;
    return endCardView;
}

// The only place the 15-argument HyBidEndCardView initializer is spelled out.
- (HyBidEndCardView *)endCardViewOfClass:(Class)viewClass
                                      ad:(HyBidAd *)ad
                                  vastAd:(HyBidVASTAd *)vastAd
                                delegate:(NSObject<HyBidEndCardViewDelegate> *)delegate
                          viewController:(UIViewController *)viewController
                  hasTrackedEndCardClick:(BOOL)hasTrackedEndCardClick
                    hasTrackedVideoClick:(BOOL)hasTrackedVideoClick
                    hasTrackedCompanionClickEvent:(BOOL)hasTrackedCompanionClickEvent
                hasTrackedCompanionClick:(BOOL)hasTrackedCompanionClick {
    return [[viewClass alloc] initWithDelegate:delegate
                            withViewController:viewController
                                        withAd:ad
                                    withVASTAd:vastAd
                                isInterstitial:YES
                                 iconXposition:nil
                                 iconYposition:nil
                                withSkipButton:NO
                   vastCompanionsClicksThrough:@[]
                  vastCompanionsClicksTracking:@[]
                       vastVideoClicksTracking:@[]
                        hasTrackedEndCardClick:hasTrackedEndCardClick
                          hasTrackedVideoClick:hasTrackedVideoClick
                          hasTrackedCompanionClickEvent:hasTrackedCompanionClickEvent
                      hasTrackedCompanionClick:hasTrackedCompanionClick];
}

- (HyBidEndCardView *)suppressedAutoClickEndCardViewWithDelegate:(NSObject<HyBidEndCardViewDelegate> *)delegate
                                                       processor:(HyBidVASTEventProcessor *)processor {
    return [self endCardViewWithSuppressAutoClickValue:@YES delegate:delegate processor:processor];
}

- (HyBidEndCardView *)endCardViewWithSuppressAutoClickValue:(id)suppressAutoClickValue
                                                   delegate:(NSObject<HyBidEndCardViewDelegate> *)delegate
                                                  processor:(HyBidVASTEventProcessor *)processor {
    NSDictionary *remoteConfigs = suppressAutoClickValue ? @{kSuppressAutoClickConfigKey: suppressAutoClickValue} : nil;
    return [self automaticClickEndCardViewWithAd:[self automaticClickAdFromTestBundleWithRemoteConfigs:remoteConfigs]
                                        delegate:delegate
                                       processor:processor
                            shouldTriggerAdClick:NO
                          hasTrackedEndCardClick:NO
                            hasTrackedVideoClick:NO
                            hasTrackedCompanionClickEvent:NO
                        hasTrackedCompanionClick:NO];
}

- (void)verifyEndCardClickSentOnceWithInvocations:(void (^)(HyBidEndCardView *endCardView))invocations {
    HyBidVASTEventProcessor *processor = mock([HyBidVASTEventProcessor class]);
    NSObject<HyBidEndCardViewDelegate> *delegate = mockProtocol(@protocol(HyBidEndCardViewDelegate));
    HyBidEndCardView *endCardView = [self automaticClickEndCardViewWithDelegate:delegate
                                                                      processor:processor
                                                          shouldTriggerAdClick:NO];
    NSArray *clickTrackings = endCardView.endCard.clickTrackings;

    invocations(endCardView);

    [verifyCount(processor, times(1)) sendCompanionClickTrackingURLs:clickTrackings];
}

- (void)verifyEndCardVideoClickSentOnceWithInvocations:(void (^)(HyBidEndCardView *endCardView))invocations {
    HyBidVASTEventProcessor *processor = mock([HyBidVASTEventProcessor class]);
    NSObject<HyBidEndCardViewDelegate> *delegate = mockProtocol(@protocol(HyBidEndCardViewDelegate));
    HyBidEndCardView *endCardView = [self automaticClickEndCardViewWithDelegate:delegate
                                                                      processor:processor
                                                          shouldTriggerAdClick:NO];
    NSArray *videoClickTrackings = @[@"https://video-click.example"];
    endCardView.vastAd = [self vastAdFromAd:[self automaticClickAdFromTestBundle]];
    endCardView.vastVideoClicksTracking = videoClickTrackings;

    invocations(endCardView);

    [verifyCount(processor, times(1)) sendVASTUrls:videoClickTrackings withType:HyBidVASTClickTrackingURL];
    [verifyCount(processor, times(1)) trackEventWithType:HyBidVASTAdTrackingEventType_click];
}

- (void)verifyToggleMatrixWithSuppressAutoClickValue:(id)suppressAutoClickValue
                               expectedTrackedClicks:(NSUInteger)expectedTrackedClicks {
    for (NSNumber *autoStoreKitEnabled in @[@YES, @NO]) {
        for (NSNumber *skOverlayEnabled in @[@YES, @NO]) {
            NSString *combination = [NSString stringWithFormat:@"AutoStoreKit %@ / SKOverlay %@",
                                     autoStoreKitEnabled.boolValue ? @"on" : @"off",
                                     skOverlayEnabled.boolValue ? @"on" : @"off"];
            [XCTContext runActivityNamed:combination block:^(id<XCTActivity> activity) {
                [self verifyAutomaticClickTrackingWithRemoteConfigs:@{kSDKAutoStoreKitConfigKey: autoStoreKitEnabled,
                                                                      kSKOverlayEnabledConfigKey: skOverlayEnabled,
                                                                      kSuppressAutoClickConfigKey: suppressAutoClickValue}
                                              expectedTrackedClicks:expectedTrackedClicks
                                                        invocations:^(PNLiteVASTPlayerViewController *controller) {
                    [controller trackClickForSKOverlayWithClickType:HyBidSKOverlayAutomaticCLickVideo isFirstPresentation:YES];
                    [controller trackClickForAutoStorekit:HyBidStorekitAutomaticClickVideo];
                } delegateVerification:^(NSObject<PNLiteVASTPlayerViewControllerDelegate> *delegate) {
                    NSUInteger expectedDelegateClicks = expectedTrackedClicks > 0 ? 1 : 0;
                    [verifyCount(delegate, times(expectedDelegateClicks)) vastPlayerDidShowSKOverlayWithClickType:HyBidSKOverlayAutomaticCLickVideo];
                    [verifyCount(delegate, times(expectedDelegateClicks)) vastPlayerDidShowStorekitWithClickType:HyBidStorekitAutomaticClickVideo];
                }];
            }];
        }
    }
}

- (void)verifyClickThroughDrillOpenedForInvocation:(void (^)(PNLiteVASTPlayerViewController *controller))invocation {
    HyBidReportingManager *manager = [HyBidReportingManager sharedInstance];
    NSArray *originalTrackers = [manager.vastTrackers copy];
    BOOL previousReporting = [HyBidSDKConfig sharedConfig].reporting;
    [HyBidSDKConfig sharedConfig].reporting = YES;
    manager.vastTrackers = [@[] mutableCopy];

    HyBidAd *ad = [self automaticClickAdFromTestBundle];
    NSRegularExpression *clickThrough = [NSRegularExpression regularExpressionWithPattern:@"<ClickThrough[^>]*>.*?</ClickThrough>" options:NSRegularExpressionDotMatchesLineSeparators error:nil];
    NSString *vast = [clickThrough stringByReplacingMatchesInString:ad.vast options:0 range:NSMakeRange(0, ad.vast.length) withTemplate:@"<ClickThrough><![CDATA[data:,ok]]></ClickThrough>"];
    PNLiteVASTPlayerViewController *controller = [[PNLiteVASTPlayerViewController alloc] initPlayerWithAdModel:ad withAdFormat:HyBidAdFormatInterstitial];
    controller.vastArray = @[[vast dataUsingEncoding:NSUTF8StringEncoding]];
    controller.vastEventProcessor = mock([HyBidVASTEventProcessor class]);

    invocation(controller);

    NSPredicate *opened = [NSPredicate predicateWithBlock:^BOOL(id object, NSDictionary *bindings) {
        return [[manager.vastTrackers valueForKeyPath:@"properties.type"] containsObject:@"ClickThrough - opened"];
    }];
    [self waitForExpectations:@[[[XCTNSPredicateExpectation alloc] initWithPredicate:opened object:nil]] timeout:5.0];

    [HyBidSDKConfig sharedConfig].reporting = previousReporting;
    manager.vastTrackers = [originalTrackers mutableCopy];
}

- (void)test_trackClickForSKOverlay_withSkAdModel_reportsClickThrough {
    [self verifyClickThroughDrillOpenedForInvocation:^(PNLiteVASTPlayerViewController *controller) {
        [controller trackClickForSKOverlayWithClickType:HyBidSKOverlayAutomaticCLickVideo isFirstPresentation:YES];
    }];
}

- (void)test_trackClickForAutoStorekit_withSkAdModel_reportsClickThrough {
    [self verifyClickThroughDrillOpenedForInvocation:^(PNLiteVASTPlayerViewController *controller) {
        [controller trackClickForAutoStorekit:HyBidStorekitAutomaticClickVideo];
    }];
}

// MARK: - VMI-1812 VAST error codes

- (void)test_trackError_inlineLevel_replacesErrorCodeMacroOnWrapperAndInline {
    NSString *vastString = [self vastWrapperInlineXMLWithWrapperSkipOffset:@"00:00:05"
                                                         inlineSkipOffset:@"00:00:05"
                                                           inlineDuration:@"00:00:30"];
    RecordingProcessorVASTPlayerViewController *controller = [self recordingInterstitialControllerWithVASTString:vastString];

    [controller trackErrorWithType:kHyBidVASTInLineLevelError errorCode:HyBidVASTErrorCodeNoSupportedMediaFile];

    NSArray *expectedURLs = @[@"https://example.com/wrapper-error?reason=403", @"https://example.com/inline-error?reason=403"];
    XCTAssertEqualObjects([NSSet setWithArray:controller.recordingProcessor.sentURLs], [NSSet setWithArray:expectedURLs]);
    XCTAssertEqual(controller.recordingProcessor.sentURLs.count, 2);
}

- (void)test_vastErrorCodeForMediaError_mapsMediaFailures {
    PNLiteVASTPlayerViewController *controller = [[PNLiteVASTPlayerViewController alloc] init];
    NSError *notFound = [NSError errorWithDomain:NSURLErrorDomain code:NSURLErrorFileDoesNotExist userInfo:nil];
    NSError *timedOut = [NSError errorWithDomain:NSURLErrorDomain code:NSURLErrorTimedOut userInfo:nil];
    NSError *wrappedNotFound = [NSError errorWithDomain:AVFoundationErrorDomain code:AVErrorUnknown userInfo:@{NSUnderlyingErrorKey: notFound}];
    NSError *http404 = [NSError errorWithDomain:@"CoreMediaErrorDomain" code:-12938 userInfo:nil];
    NSError *undecodable = [NSError errorWithDomain:AVFoundationErrorDomain code:AVErrorFileFormatNotRecognized userInfo:nil];
    NSError *stalledDownload = [NSError errorWithDomain:AVFoundationErrorDomain code:AVErrorUnknown
                                               userInfo:@{NSUnderlyingErrorKey: [NSError errorWithDomain:NSOSStatusErrorDomain code:-12792 userInfo:nil]}];
    NSError *operationStopped = [NSError errorWithDomain:AVFoundationErrorDomain code:AVErrorServerIncorrectlyConfigured
                                                userInfo:@{NSUnderlyingErrorKey: [NSError errorWithDomain:NSOSStatusErrorDomain code:-12939 userInfo:nil]}];

    XCTAssertEqual([controller vastErrorCodeForMediaError:notFound], HyBidVASTErrorCodeMediaFileNotFound);
    XCTAssertEqual([controller vastErrorCodeForMediaError:wrappedNotFound], HyBidVASTErrorCodeMediaFileNotFound);
    XCTAssertEqual([controller vastErrorCodeForMediaError:http404], HyBidVASTErrorCodeMediaFileNotFound);
    XCTAssertEqual([controller vastErrorCodeForMediaError:timedOut], HyBidVASTErrorCodeMediaFileTimeout);
    XCTAssertEqual([controller vastErrorCodeForMediaError:undecodable], HyBidVASTErrorCodeMediaFileDisplayProblem);
    XCTAssertEqual([controller vastErrorCodeForMediaError:stalledDownload], HyBidVASTErrorCodeMediaFileTimeout);
    XCTAssertEqual([controller vastErrorCodeForMediaError:operationStopped], HyBidVASTErrorCodeMediaFileDisplayProblem);
    XCTAssertEqual([controller vastErrorCodeForMediaError:nil], HyBidVASTErrorCodeMediaFileDisplayProblem);
}

- (void)test_handlePlaybackFailure_whilePlaying_sends405OnceAndBlocksComplete {
    NSString *vastString = [self vastWrapperInlineXMLWithWrapperSkipOffset:@"00:00:05"
                                                         inlineSkipOffset:@"00:00:05"
                                                           inlineDuration:@"00:00:30"];
    RecordingProcessorVASTPlayerViewController *controller = [self recordingInterstitialControllerWithVASTString:vastString];
    controller.closeOnFinish = YES;
    controller.currentState = kPNLiteVASTPlayerStatePlay;
    NSObject<PNLiteVASTPlayerViewControllerDelegate> *delegate = mockProtocol(@protocol(PNLiteVASTPlayerViewControllerDelegate));
    controller.delegate = delegate;

    [controller handlePlaybackFailureWithError:nil];
    [controller handlePlaybackFailureWithError:nil];
    [controller moviePlayBackDidFinish:[NSNotification notificationWithName:AVPlayerItemDidPlayToEndTimeNotification object:nil]];

    NSArray *expectedURLs = @[@"https://example.com/wrapper-error?reason=405", @"https://example.com/inline-error?reason=405"];
    XCTAssertEqualObjects([NSSet setWithArray:controller.recordingProcessor.sentURLs], [NSSet setWithArray:expectedURLs]);
    XCTAssertEqual(controller.recordingProcessor.sentURLs.count, 2);
    XCTAssertTrue(controller.hasPlaybackFailed);
    [verifyCount(delegate, never()) vastPlayerDidComplete:anything()];
}

- (RecordingProcessorVASTPlayerViewController *)playingControllerWithLoadedTimeRanges:(NSArray<NSValue *> *)loadedTimeRanges
                                                                            delegate:(NSObject<PNLiteVASTPlayerViewControllerDelegate> *)delegate {
    NSString *vastString = [self vastWrapperInlineXMLWithWrapperSkipOffset:@"00:00:05"
                                                         inlineSkipOffset:@"00:00:05"
                                                           inlineDuration:@"00:00:10"];
    RecordingProcessorVASTPlayerViewController *controller = [self recordingInterstitialControllerWithVASTString:vastString];
    StubbedLoadedRangesPlayerItem *playerItem = [[StubbedLoadedRangesPlayerItem alloc] initWithURL:[NSURL URLWithString:@"https://example.com/video.mp4"]];
    playerItem.stubbedLoadedTimeRanges = loadedTimeRanges;
    playerItem.stubbedDuration = CMTimeMakeWithSeconds(10, NSEC_PER_SEC);
    controller.playerItem = playerItem;
    controller.closeOnFinish = YES;
    controller.currentState = kPNLiteVASTPlayerStatePlay;
    controller.delegate = delegate;
    return controller;
}

- (void)test_moviePlayBackDidFinish_mediaNotLoadedUpToEnd_sends405InsteadOfComplete {
    NSObject<PNLiteVASTPlayerViewControllerDelegate> *delegate = mockProtocol(@protocol(PNLiteVASTPlayerViewControllerDelegate));
    RecordingProcessorVASTPlayerViewController *controller = [self playingControllerWithLoadedTimeRanges:@[] delegate:delegate];

    [controller moviePlayBackDidFinish:[NSNotification notificationWithName:AVPlayerItemDidPlayToEndTimeNotification object:nil]];
    [controller moviePlayBackDidFinish:[NSNotification notificationWithName:AVPlayerItemDidPlayToEndTimeNotification object:nil]];

    NSArray *expectedURLs = @[@"https://example.com/wrapper-error?reason=405", @"https://example.com/inline-error?reason=405"];
    XCTAssertEqualObjects([NSSet setWithArray:controller.recordingProcessor.sentURLs], [NSSet setWithArray:expectedURLs]);
    XCTAssertEqual(controller.recordingProcessor.sentURLs.count, 2);
    XCTAssertTrue(controller.hasPlaybackFailed);
    [verifyCount(delegate, never()) vastPlayerDidComplete:anything()];
}

- (void)test_moviePlayBackDidFinish_mediaLoadedUpToEnd_completesWithoutError {
    NSObject<PNLiteVASTPlayerViewControllerDelegate> *delegate = mockProtocol(@protocol(PNLiteVASTPlayerViewControllerDelegate));
    RecordingProcessorVASTPlayerViewController *controller = [self playingControllerWithLoadedTimeRanges:@[PNLiteTestTimeRange(0, 10)] delegate:delegate];

    [controller moviePlayBackDidFinish:[NSNotification notificationWithName:AVPlayerItemDidPlayToEndTimeNotification object:nil]];

    XCTAssertEqual(controller.recordingProcessor.sentURLs.count, 0);
    XCTAssertFalse(controller.hasPlaybackFailed);
    [verifyCount(delegate, times(1)) vastPlayerDidComplete:anything()];
}

- (void)test_loadedTimeRanges_reachEndOfDuration {
    PNLiteVASTPlayerViewController *controller = [[PNLiteVASTPlayerViewController alloc] init];
    CMTime tenSeconds = CMTimeMakeWithSeconds(10, NSEC_PER_SEC);
    NSArray<NSValue *> *splitRanges = @[PNLiteTestTimeRange(6, 10), PNLiteTestTimeRange(0, 2)];

    XCTAssertTrue([controller loadedTimeRanges:@[PNLiteTestTimeRange(0, 10)] reachEndOfDuration:tenSeconds]);
    XCTAssertTrue([controller loadedTimeRanges:@[PNLiteTestTimeRange(0, 9.5)] reachEndOfDuration:tenSeconds]);
    XCTAssertTrue([controller loadedTimeRanges:splitRanges reachEndOfDuration:tenSeconds]);
    XCTAssertFalse([controller loadedTimeRanges:@[PNLiteTestTimeRange(0, 4)] reachEndOfDuration:tenSeconds]);
    XCTAssertFalse([controller loadedTimeRanges:@[] reachEndOfDuration:tenSeconds]);
    XCTAssertFalse([controller loadedTimeRanges:nil reachEndOfDuration:tenSeconds]);
    XCTAssertTrue([controller loadedTimeRanges:@[] reachEndOfDuration:kCMTimeIndefinite]);
    XCTAssertTrue([controller loadedTimeRanges:@[] reachEndOfDuration:kCMTimeInvalid]);
    XCTAssertTrue([controller loadedTimeRanges:@[] reachEndOfDuration:kCMTimeZero]);
}

- (void)test_handlePlaybackFailure_beforePlaybackStarted_sendsNothing {
    NSString *vastString = [self vastWrapperInlineXMLWithWrapperSkipOffset:@"00:00:05"
                                                         inlineSkipOffset:@"00:00:05"
                                                           inlineDuration:@"00:00:30"];
    RecordingProcessorVASTPlayerViewController *controller = [self recordingInterstitialControllerWithVASTString:vastString];
    controller.currentState = kPNLiteVASTPlayerStateReady;

    [controller handlePlaybackFailureWithError:nil];

    XCTAssertEqual(controller.recordingProcessor.sentURLs.count, 0);
    XCTAssertFalse(controller.hasPlaybackFailed);
}

- (void)test_loadTimeoutFired_sends402ToWrapperAndInlineOnceAndFailsLoading {
    NSString *vastString = [self vastWrapperInlineXMLWithWrapperSkipOffset:@"00:00:05"
                                                         inlineSkipOffset:@"00:00:05"
                                                           inlineDuration:@"00:00:30"];
    RecordingProcessorVASTPlayerViewController *controller = [self recordingInterstitialControllerWithVASTString:vastString];
    NSObject<PNLiteVASTPlayerViewControllerDelegate> *delegate = mockProtocol(@protocol(PNLiteVASTPlayerViewControllerDelegate));
    controller.delegate = delegate;

    [controller loadTimeoutFired];

    NSArray *expectedURLs = @[@"https://example.com/wrapper-error?reason=402", @"https://example.com/inline-error?reason=402"];
    XCTAssertEqualObjects([NSSet setWithArray:controller.recordingProcessor.sentURLs], [NSSet setWithArray:expectedURLs]);
    XCTAssertEqual(controller.recordingProcessor.sentURLs.count, 2);
    [verifyCount(delegate, times(1)) vastPlayer:controller didFailLoadingWithError:anything()];
}

- (void)test_sendVASTErrorUrls_replacesRawAndEncodedMacro {
    RecordingVASTEventProcessor *processor = [[RecordingVASTEventProcessor alloc] init];

    [processor sendVASTErrorUrls:@[@"https://example.com/e?code=[ERRORCODE]", @"https://example.com/e?err=%5BERRORCODE%5D", @"https://example.com/e?static=1"]
                        withType:HyBidVASTErrorURL
                       errorCode:HyBidVASTErrorCodeMediaFileNotFound];

    NSArray *expectedURLs = @[@"https://example.com/e?code=401", @"https://example.com/e?err=401", @"https://example.com/e?static=1"];
    XCTAssertEqualObjects(processor.sentURLs, expectedURLs);
}

- (void)test_parserError_vastErrorCode_mapsParserErrorTypes {
    XCTAssertEqual([HyBidVASTParserError initWithParserErrorType:HyBidVASTParserError_XMLParse].vastErrorCode, HyBidVASTErrorCodeXMLParse);
    XCTAssertEqual([HyBidVASTParserError initWithParserErrorType:HyBidVASTParserError_TooManyWrappers].vastErrorCode, HyBidVASTErrorCodeWrapperLimitReached);
    XCTAssertEqual([HyBidVASTParserError initWithParserErrorType:HyBidVASTParserError_NoAdResponse].vastErrorCode, HyBidVASTErrorCodeNoAdsAfterWrapper);
    XCTAssertEqual([HyBidVASTParserError initWithParserErrorType:HyBidVASTParserError_SchemaValidation].vastErrorCode, HyBidVASTErrorCodeSchemaValidation);
    XCTAssertEqual([HyBidVASTParserError initWithParserErrorType:HyBidVASTParserError_BothAdAndErrorPresentInRootResponse].vastErrorCode, HyBidVASTErrorCodeSchemaValidation);
    XCTAssertEqual([HyBidVASTParserError initWithParserErrorType:HyBidVASTParserError_None].vastErrorCode, HyBidVASTErrorCodeUndefined);
}

// MARK: - VMI-1812 review follow-ups

- (RecordingProcessorVASTPlayerViewController *)failedPlaybackControllerWithPlayer:(AVPlayer *)player
                                                                      startState:(NSUInteger)startState
                                                                        delegate:(NSObject<PNLiteVASTPlayerViewControllerDelegate> *)delegate {
    NSString *vastString = [self vastWrapperInlineXMLWithWrapperSkipOffset:@"00:00:05"
                                                         inlineSkipOffset:@"00:00:05"
                                                           inlineDuration:@"00:00:30"];
    RecordingProcessorVASTPlayerViewController *controller = [self recordingInterstitialControllerWithVASTString:vastString];
    controller.player = player;
    controller.shown = YES;
    controller.closeOnFinish = YES;
    controller.currentState = startState;
    controller.delegate = delegate;
    [controller handlePlaybackFailureWithError:nil];
    return controller;
}

- (void)test_close_afterPlaybackFailureRemovedTheTimeObserver_doesNotThrow {
    RecordingProcessorVASTPlayerViewController *controller = [self failedPlaybackControllerWithPlayer:nil startState:kPNLiteVASTPlayerStatePlay delegate:nil];
    controller.player = [[AVPlayer alloc] init];
    [controller addingObserverForPlaybackProgress];
    XCTAssertNotNil(controller.playbackObserverToken);
    controller.hasPlaybackFailed = NO;
    controller.isMoviePlaybackFinished = NO;

    [controller handlePlaybackFailureWithError:nil];

    XCTAssertNil(controller.playbackObserverToken);
    XCTAssertNoThrow([controller close]);
}

- (void)test_afterPlaybackFailureWhilePlaying_interruptionAndResumeDoNotRestartPlayback {
    AVPlayer *mockPlayer = mock([AVPlayer class]);
    [given([mockPlayer rate]) willReturnFloat:0.0f];
    RecordingProcessorVASTPlayerViewController *controller = [self failedPlaybackControllerWithPlayer:mockPlayer startState:kPNLiteVASTPlayerStatePlay delegate:nil];

    [controller setState:kPNLiteVASTPlayerStatePause];
    [controller resumeAd];
    [controller setState:kPNLiteVASTPlayerStatePlay];

    XCTAssertEqual(controller.currentState, kPNLiteVASTPlayerStatePlay);
    [(AVPlayer *)verifyCount(mockPlayer, never()) play];
}

- (void)test_afterPlaybackFailureWhilePaused_resumeDoesNotRestartPlayback {
    AVPlayer *mockPlayer = mock([AVPlayer class]);
    RecordingProcessorVASTPlayerViewController *controller = [self failedPlaybackControllerWithPlayer:mockPlayer startState:kPNLiteVASTPlayerStatePause delegate:nil];

    [controller resumeAd];

    XCTAssertEqual(controller.currentState, kPNLiteVASTPlayerStatePause);
    XCTAssertTrue(controller.hasPlaybackFailed);
    [(AVPlayer *)verifyCount(mockPlayer, never()) play];
}

- (void)test_replayAfterPlaybackFailure_isIgnored {
    NSObject<PNLiteVASTPlayerViewControllerDelegate> *delegate = mockProtocol(@protocol(PNLiteVASTPlayerViewControllerDelegate));
    RecordingProcessorVASTPlayerViewController *controller = [self failedPlaybackControllerWithPlayer:nil startState:kPNLiteVASTPlayerStatePlay delegate:delegate];

    [controller endCardViewReplayButtonClicked];

    XCTAssertTrue(controller.hasPlaybackFailed);
    XCTAssertTrue(controller.isMoviePlaybackFinished);
    [verifyCount(delegate, never()) vastPlayerDidReplay];
}

- (void)test_moviePlayBackDidFailToPlayToEnd_sends405ToWrapperAndInline {
    NSString *vastString = [self vastWrapperInlineXMLWithWrapperSkipOffset:@"00:00:05"
                                                         inlineSkipOffset:@"00:00:05"
                                                           inlineDuration:@"00:00:30"];
    RecordingProcessorVASTPlayerViewController *controller = [self recordingInterstitialControllerWithVASTString:vastString];
    controller.closeOnFinish = YES;
    controller.currentState = kPNLiteVASTPlayerStatePlay;
    NSError *error = [NSError errorWithDomain:AVFoundationErrorDomain code:AVErrorUnknown userInfo:nil];

    [controller moviePlayBackDidFailToPlayToEnd:[NSNotification notificationWithName:AVPlayerItemFailedToPlayToEndTimeNotification
                                                                               object:nil
                                                                             userInfo:@{AVPlayerItemFailedToPlayToEndTimeErrorKey: error}]];

    NSArray *expectedURLs = @[@"https://example.com/wrapper-error?reason=405", @"https://example.com/inline-error?reason=405"];
    XCTAssertEqualObjects([NSSet setWithArray:controller.recordingProcessor.sentURLs], [NSSet setWithArray:expectedURLs]);
    XCTAssertTrue(controller.hasPlaybackFailed);
}

- (void)test_loadWithVideoAdCacheItem_noSupportedMediaFile_sends403AndFailsLoading {
    NSString *vastString = [[self vastInlineXMLWithSkipOffset:@"00:00:05" duration:@"00:00:30"]
                            stringByReplacingOccurrencesOfString:@"type=\"video/mp4\"" withString:@"type=\"application/javascript\""];
    HyBidVASTParser *parser = [[HyBidVASTParser alloc] init];
    XCTestExpectation *parsed = [self expectationWithDescription:@"parse"];
    __block HyBidVASTModel *model = nil;
    [parser parseWithData:[vastString dataUsingEncoding:NSUTF8StringEncoding] completion:^(HyBidVASTModel *vastModel, HyBidVASTParserError *error) {
        model = vastModel;
        [parsed fulfill];
    }];
    [self waitForExpectations:@[parsed] timeout:5];
    XCTAssertNotNil(model);

    HyBidAd *ad = [self adWithRemoteConfigs:@{} hasEndCard:NO];
    RecordingProcessorVASTPlayerViewController *controller = [[RecordingProcessorVASTPlayerViewController alloc] initPlayerWithAdModel:ad withAdFormat:HyBidAdFormatInterstitial];
    NSObject<PNLiteVASTPlayerViewControllerDelegate> *delegate = mockProtocol(@protocol(PNLiteVASTPlayerViewControllerDelegate));
    controller.delegate = delegate;
    controller.currentState = kPNLiteVASTPlayerStateIdle;
    HyBidVideoAdCacheItem *cacheItem = [[HyBidVideoAdCacheItem alloc] init];
    cacheItem.vastModel = model;

    [controller loadWithVideoAdCacheItem:cacheItem];

    XCTAssertEqualObjects(controller.recordingProcessor.sentURLs, @[@"https://example.com/error?reason=403"]);
    [verifyCount(delegate, times(1)) vastPlayer:controller didFailLoadingWithError:anything()];
}

- (void)test_sendVASTErrorUrls_skipsNonStringURLs {
    RecordingVASTEventProcessor *processor = [[RecordingVASTEventProcessor alloc] init];

    [processor sendVASTErrorUrls:@[[NSNull null], @42, @"https://example.com/e?code=[ERRORCODE]"]
                        withType:HyBidVASTErrorURL
                       errorCode:HyBidVASTErrorCodeMediaFileTimeout];

    XCTAssertEqualObjects(processor.sentURLs, @[@"https://example.com/e?code=402"]);
}

// The player observes its item's status with &_playerItem as the KVO context.
- (void)sendPlayerItemStatus:(AVPlayerItemStatus)status toController:(PNLiteVASTPlayerViewController *)controller {
    Ivar playerItemIvar = class_getInstanceVariable([PNLiteVASTPlayerViewController class], "_playerItem");
    void *context = (uint8_t *)(__bridge void *)controller + ivar_getOffset(playerItemIvar);
    [controller observeValueForKeyPath:@"status" ofObject:controller.playerItem change:@{NSKeyValueChangeNewKey: @(status)} context:context];
}

- (RecordingProcessorVASTPlayerViewController *)controllerWithFailedItemError:(NSError *)error
                                                                        state:(NSUInteger)state
                                                                     delegate:(NSObject<PNLiteVASTPlayerViewControllerDelegate> *)delegate {
    NSString *vastString = [self vastWrapperInlineXMLWithWrapperSkipOffset:@"00:00:05"
                                                         inlineSkipOffset:@"00:00:05"
                                                           inlineDuration:@"00:00:30"];
    RecordingProcessorVASTPlayerViewController *controller = [self recordingInterstitialControllerWithVASTString:vastString];
    StubbedErrorPlayerItem *playerItem = [[StubbedErrorPlayerItem alloc] initWithURL:[NSURL URLWithString:@"https://example.com/video.mp4"]];
    playerItem.stubbedError = error;
    controller.playerItem = playerItem;
    controller.closeOnFinish = YES;
    controller.currentState = state;
    controller.delegate = delegate;
    return controller;
}

- (void)test_playerItemFailsWhileLoading_withMediaNotFound_sends401AndFailsLoading {
    NSObject<PNLiteVASTPlayerViewControllerDelegate> *delegate = mockProtocol(@protocol(PNLiteVASTPlayerViewControllerDelegate));
    NSError *notFound = [NSError errorWithDomain:NSURLErrorDomain code:NSURLErrorFileDoesNotExist userInfo:nil];
    RecordingProcessorVASTPlayerViewController *controller = [self controllerWithFailedItemError:notFound state:kPNLiteVASTPlayerStateLoad delegate:delegate];

    [self sendPlayerItemStatus:AVPlayerItemStatusFailed toController:controller];

    NSArray *expectedURLs = @[@"https://example.com/wrapper-error?reason=401", @"https://example.com/inline-error?reason=401"];
    XCTAssertEqualObjects([NSSet setWithArray:controller.recordingProcessor.sentURLs], [NSSet setWithArray:expectedURLs]);
    [verifyCount(delegate, times(1)) vastPlayer:controller didFailLoadingWithError:notFound];
}

- (void)test_playerItemFailsWhileLoading_withoutError_sends405AndFailsLoading {
    NSObject<PNLiteVASTPlayerViewControllerDelegate> *delegate = mockProtocol(@protocol(PNLiteVASTPlayerViewControllerDelegate));
    RecordingProcessorVASTPlayerViewController *controller = [self controllerWithFailedItemError:nil state:kPNLiteVASTPlayerStateLoad delegate:delegate];

    [self sendPlayerItemStatus:AVPlayerItemStatusFailed toController:controller];

    NSArray *expectedURLs = @[@"https://example.com/wrapper-error?reason=405", @"https://example.com/inline-error?reason=405"];
    XCTAssertEqualObjects([NSSet setWithArray:controller.recordingProcessor.sentURLs], [NSSet setWithArray:expectedURLs]);
    [verifyCount(delegate, times(1)) vastPlayer:controller didFailLoadingWithError:anything()];
}

- (void)test_playerItemFailsWhilePlaying_sends405AsPlaybackFailure {
    NSObject<PNLiteVASTPlayerViewControllerDelegate> *delegate = mockProtocol(@protocol(PNLiteVASTPlayerViewControllerDelegate));
    NSError *decodeError = [NSError errorWithDomain:AVFoundationErrorDomain code:AVErrorDecodeFailed userInfo:nil];
    RecordingProcessorVASTPlayerViewController *controller = [self controllerWithFailedItemError:decodeError state:kPNLiteVASTPlayerStatePlay delegate:delegate];

    [self sendPlayerItemStatus:AVPlayerItemStatusFailed toController:controller];

    NSArray *expectedURLs = @[@"https://example.com/wrapper-error?reason=405", @"https://example.com/inline-error?reason=405"];
    XCTAssertEqualObjects([NSSet setWithArray:controller.recordingProcessor.sentURLs], [NSSet setWithArray:expectedURLs]);
    XCTAssertTrue(controller.hasPlaybackFailed);
    [verifyCount(delegate, never()) vastPlayer:anything() didFailLoadingWithError:anything()];
}

- (void)test_moviePlayBackDidFailToPlayToEnd_offMainThread_handlesFailureOnMain {
    NSString *vastString = [self vastWrapperInlineXMLWithWrapperSkipOffset:@"00:00:05"
                                                         inlineSkipOffset:@"00:00:05"
                                                           inlineDuration:@"00:00:30"];
    RecordingProcessorVASTPlayerViewController *controller = [self recordingInterstitialControllerWithVASTString:vastString];
    controller.closeOnFinish = YES;
    controller.currentState = kPNLiteVASTPlayerStatePlay;
    NSNotification *notification = [NSNotification notificationWithName:AVPlayerItemFailedToPlayToEndTimeNotification object:nil];

    dispatch_async(dispatch_get_global_queue(QOS_CLASS_DEFAULT, 0), ^{
        [controller moviePlayBackDidFailToPlayToEnd:notification];
    });
    XCTNSPredicateExpectation *failed = [[XCTNSPredicateExpectation alloc] initWithPredicate:[NSPredicate predicateWithFormat:@"hasPlaybackFailed == YES"] object:controller];
    [self waitForExpectations:@[failed] timeout:5];

    XCTAssertEqual(controller.recordingProcessor.sentURLs.count, 2);
}

- (void)test_playerItemFailsWhilePlaying_offMainThread_handlesFailureOnMain {
    NSError *decodeError = [NSError errorWithDomain:AVFoundationErrorDomain code:AVErrorDecodeFailed userInfo:nil];
    RecordingProcessorVASTPlayerViewController *controller = [self controllerWithFailedItemError:decodeError state:kPNLiteVASTPlayerStatePlay delegate:nil];
    __block BOOL failedOnBackgroundThread = NO;

    XCTestExpectation *sent = [self expectationWithDescription:@"KVO delivered off main"];
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_DEFAULT, 0), ^{
        [self sendPlayerItemStatus:AVPlayerItemStatusFailed toController:controller];
        failedOnBackgroundThread = controller.hasPlaybackFailed;
        [sent fulfill];
    });
    [self waitForExpectations:@[sent] timeout:5];
    XCTNSPredicateExpectation *failed = [[XCTNSPredicateExpectation alloc] initWithPredicate:[NSPredicate predicateWithFormat:@"hasPlaybackFailed == YES"] object:controller];
    [self waitForExpectations:@[failed] timeout:5];

    XCTAssertFalse(failedOnBackgroundThread);
    XCTAssertEqual(controller.recordingProcessor.sentURLs.count, 2);
}

- (RecordingProcessorVASTPlayerViewController *)loadVASTStringAndWait:(NSString *)vastString
                                                             delegate:(NSObject<PNLiteVASTPlayerViewControllerDelegate> *)delegate {
    HyBidAd *ad = [self adWithRemoteConfigs:@{} hasEndCard:NO];
    RecordingProcessorVASTPlayerViewController *controller = [[RecordingProcessorVASTPlayerViewController alloc] initPlayerWithAdModel:ad withAdFormat:HyBidAdFormatInterstitial];
    controller.delegate = delegate;
    controller.currentState = kPNLiteVASTPlayerStateIdle;

    [controller loadWithVastString:vastString];

    // A failed load closes the player, which clears vastString.
    XCTNSPredicateExpectation *closed = [[XCTNSPredicateExpectation alloc] initWithPredicate:[NSPredicate predicateWithFormat:@"vastString == nil"] object:controller];
    [self waitForExpectations:@[closed] timeout:5];
    return controller;
}

- (void)test_loadWithVastString_noSupportedMediaFile_sends403AndFailsLoading {
    NSObject<PNLiteVASTPlayerViewControllerDelegate> *delegate = mockProtocol(@protocol(PNLiteVASTPlayerViewControllerDelegate));
    NSString *vastString = [[self vastInlineXMLWithSkipOffset:@"00:00:05" duration:@"00:00:30"]
                            stringByReplacingOccurrencesOfString:@"type=\"video/mp4\"" withString:@"type=\"application/javascript\""];

    RecordingProcessorVASTPlayerViewController *controller = [self loadVASTStringAndWait:vastString delegate:delegate];

    XCTAssertEqualObjects(controller.recordingProcessor.sentURLs, @[@"https://example.com/error?reason=403"]);
    [verifyCount(delegate, times(1)) vastPlayer:controller didFailLoadingWithError:anything()];
}

- (void)test_loadWithVastString_withoutAds_failsLoading {
    NSObject<PNLiteVASTPlayerViewControllerDelegate> *delegate = mockProtocol(@protocol(PNLiteVASTPlayerViewControllerDelegate));

    RecordingProcessorVASTPlayerViewController *controller = [self loadVASTStringAndWait:@"<VAST version=\"3.0\"></VAST>" delegate:delegate];

    [verifyCount(delegate, times(1)) vastPlayer:controller didFailLoadingWithError:anything()];
}

- (void)test_loadWithVastString_invalidXML_failsLoading {
    NSObject<PNLiteVASTPlayerViewControllerDelegate> *delegate = mockProtocol(@protocol(PNLiteVASTPlayerViewControllerDelegate));

    RecordingProcessorVASTPlayerViewController *controller = [self loadVASTStringAndWait:@"<VAST><Ad>" delegate:delegate];

    [verifyCount(delegate, times(1)) vastPlayer:controller didFailLoadingWithError:anything()];
}

// MARK: - Closing for good (VMI-1883)

// A banner replaced while its end card is on screen: the end card holds the player as its root view controller
// until it leaves its superview, so close has to take it down or neither of them is ever released.
- (void)test_close_withEndCardShown_takesTheEndCardDown {
    PNLiteVASTPlayerViewController *controller = [self automaticClickControllerWithProcessor:mock([HyBidVASTEventProcessor class])
                                                                                    delegate:mockProtocol(@protocol(PNLiteVASTPlayerViewControllerDelegate))];
    controller.endCards = [@[[self companionEndCardWithURLsByEvent:@{}]] mutableCopy];
    [controller showEndCard];
    HyBidEndCardView *endCardView = controller.endCardView;
    XCTAssertNotNil(endCardView.superview);

    [controller close];

    XCTAssertNil(controller.endCardView);
    XCTAssertNil(endCardView.superview);
    XCTAssertNil(endCardView.delegate, @"the end card dropped its references, root view controller included");
}

// The outgoing player is closed when its banner is replaced and again from dealloc about a second later.
// By then the replacement may be playing, and a close from a player that no longer holds the context must not take it.
- (void)test_close_calledAgain_keepsTheReplacementsInterruptionContext {
    PNLiteVASTPlayerViewController *outgoing = [[PNLiteVASTPlayerViewController alloc] init];
    PNLiteVASTPlayerViewController *replacement = [[PNLiteVASTPlayerViewController alloc] init];
    [outgoing close];

    [[HyBidInterruptionHandler shared] activateContext:HyBidAdContextVastPlayer with:replacement];
    [outgoing close];

    XCTAssertEqual([[HyBidInterruptionHandler shared] activeDelegate], replacement);
    [[HyBidInterruptionHandler shared] deactivateContext:HyBidAdContextVastPlayer];
}

// MARK: - VMI-1860 VAST list per ad

- (NSString *)noSupportedMediaVASTStringWithErrorPath:(NSString *)errorPath {
    return [[[self vastInlineXMLWithSkipOffset:@"00:00:05" duration:@"00:00:30"]
             stringByReplacingOccurrencesOfString:@"type=\"video/mp4\"" withString:@"type=\"application/javascript\""]
            stringByReplacingOccurrencesOfString:@"https://example.com/error" withString:[@"https://example.com/" stringByAppendingString:errorPath]];
}

- (void)test_loadWithVastString_inline_vastArrayMatchesItsVASTModel {
    LoadFailureRecordingDelegate *delegate = [[LoadFailureRecordingDelegate alloc] init];

    [self loadVASTStringAndWait:[self noSupportedMediaVASTStringWithErrorPath:@"adB/error"] delegate:delegate];

    XCTAssertEqual(delegate.modelVastArrayOnFailure.count, 1);
    XCTAssertEqualObjects(delegate.vastArrayOnFailure, delegate.modelVastArrayOnFailure);
}

// Writes the inline VAST to a temp file and returns a wrapper that points to it.
- (NSString *)wrapperVASTStringForInlineVAST:(NSString *)inlineVAST {
    return [self wrapperVASTStringForInlineVAST:inlineVAST wrapperCreatives:@""];
}

// Writes the VAST to a temp file and returns its file URL, for a VASTAdTagURI the parser can fetch.
- (NSString *)fileURLStringForVAST:(NSString *)vast {
    NSString *path = [NSTemporaryDirectory() stringByAppendingPathComponent:[NSUUID UUID].UUIDString];
    [vast writeToFile:path atomically:YES encoding:NSUTF8StringEncoding error:nil];
    [self addTeardownBlock:^{
        [[NSFileManager defaultManager] removeItemAtPath:path error:nil];
    }];
    return [NSURL fileURLWithPath:path].absoluteString;
}

- (NSString *)wrapperVASTStringForInlineVAST:(NSString *)inlineVAST wrapperCreatives:(NSString *)wrapperCreatives {
    return [NSString stringWithFormat:@"<VAST version=\"3.0\"><Ad id=\"w\"><Wrapper>"
            "<AdSystem>Test</AdSystem>"
            "<VASTAdTagURI>%@</VASTAdTagURI>"
            "<Error><![CDATA[https://example.com/wrapper/error?reason=[ERRORCODE]]]></Error>"
            "<Impression><![CDATA[https://example.com/wrapper/impression]]></Impression>"
            "%@"
            "</Wrapper></Ad></VAST>", [self fileURLStringForVAST:inlineVAST], wrapperCreatives];
}

// VMI-1914: the request error of a markup that has no ad.
- (NSError *)requestErrorFromCustomMarkupAndWait:(NSString *)markup {
    LoadedAdRecordingRequestDelegate *requestDelegate = [[LoadedAdRecordingRequestDelegate alloc] init];
    requestDelegate.expectation = [self expectationWithDescription:@"Markup request finished"];
    HyBidAdRequest *request = [[HyBidAdRequest alloc] init];

    [request processCustomMarkupFrom:markup withPlacement:HyBidDemoAppPlacementInterstitial andWithDelegate:requestDelegate];

    [self waitForExpectations:@[requestDelegate.expectation] timeout:5];
    XCTAssertNil(requestDelegate.ad, @"%@", markup);
    return requestDelegate.error;
}

- (HyBidAd *)adFromCustomMarkupAndWait:(NSString *)markup {
    LoadedAdRecordingRequestDelegate *requestDelegate = [[LoadedAdRecordingRequestDelegate alloc] init];
    requestDelegate.expectation = [self expectationWithDescription:@"Markup request finished"];
    HyBidAdRequest *request = [[HyBidAdRequest alloc] init];

    [request processCustomMarkupFrom:markup withPlacement:HyBidDemoAppPlacementInterstitial andWithDelegate:requestDelegate];

    [self waitForExpectations:@[requestDelegate.expectation] timeout:5];
    return requestDelegate.ad;
}

// MARK: - VMI-1913 error code when the played Ad has no MediaFile

- (NSString *)nonLinearOnlyVASTString {
    return @"<VAST version=\"4.2\"><Ad id=\"NONLINEAR\"><InLine>"
            "<AdSystem>QA</AdSystem><AdTitle>NONLINEAR</AdTitle>"
            "<Error><![CDATA[https://example.com/inline/error?reason=[ERRORCODE]]]></Error>"
            "<Impression><![CDATA[https://example.com/inline/impression]]></Impression>"
            "<Creatives><Creative><NonLinearAds><NonLinear width=\"320\" height=\"50\" minSuggestedDuration=\"00:00:10\">"
            "<StaticResource creativeType=\"image/png\"><![CDATA[https://example.com/banner.png]]></StaticResource>"
            "</NonLinear></NonLinearAds></Creative></Creatives>"
            "</InLine></Ad></VAST>";
}

- (NSString *)emptyAdVASTString {
    return @"<VAST version=\"4.2\"><Ad id=\"EMPTYAD\"></Ad></VAST>";
}

- (void)test_loadWithVastString_nonLinearOnly_sends201AndFailsLoading {
    NSObject<PNLiteVASTPlayerViewControllerDelegate> *delegate = mockProtocol(@protocol(PNLiteVASTPlayerViewControllerDelegate));

    RecordingProcessorVASTPlayerViewController *controller = [self loadVASTStringAndWait:[self nonLinearOnlyVASTString] delegate:delegate];

    XCTAssertEqualObjects(controller.recordingProcessor.sentURLs, @[@"https://example.com/inline/error?reason=201"]);
    [verifyCount(delegate, times(1)) vastPlayer:controller didFailLoadingWithError:anything()];
}

- (void)test_loadWithVastString_wrapperToNonLinearOnly_sends201ToWrapperAndInline {
    NSObject<PNLiteVASTPlayerViewControllerDelegate> *delegate = mockProtocol(@protocol(PNLiteVASTPlayerViewControllerDelegate));
    NSString *wrapper = [self wrapperVASTStringForInlineVAST:[self nonLinearOnlyVASTString]];

    RecordingProcessorVASTPlayerViewController *controller = [self loadVASTStringAndWait:wrapper delegate:delegate];

    NSArray *expectedURLs = @[@"https://example.com/wrapper/error?reason=201", @"https://example.com/inline/error?reason=201"];
    XCTAssertEqualObjects([NSSet setWithArray:controller.recordingProcessor.sentURLs], [NSSet setWithArray:expectedURLs]);
    XCTAssertEqual(controller.recordingProcessor.sentURLs.count, 2);
    [verifyCount(delegate, times(1)) vastPlayer:controller didFailLoadingWithError:anything()];
}

- (void)test_loadWithVastString_wrapperToEmptyAd_sends101ToWrapper {
    NSObject<PNLiteVASTPlayerViewControllerDelegate> *delegate = mockProtocol(@protocol(PNLiteVASTPlayerViewControllerDelegate));
    NSString *wrapper = [self wrapperVASTStringForInlineVAST:[self emptyAdVASTString]];

    RecordingProcessorVASTPlayerViewController *controller = [self loadVASTStringAndWait:wrapper delegate:delegate];

    XCTAssertEqualObjects(controller.recordingProcessor.sentURLs, @[@"https://example.com/wrapper/error?reason=101"]);
    [verifyCount(delegate, times(1)) vastPlayer:controller didFailLoadingWithError:anything()];
}

// An InLine must hold at least one Creative, so one without Creatives is invalid VAST: 101, not 201.
- (NSString *)inLineVASTStringWithCreatives:(NSString *)creatives {
    return [self inLineVASTStringWithVersion:@"4.2" creatives:creatives];
}

- (NSString *)inLineVASTStringWithVersion:(NSString *)version creatives:(NSString *)creatives {
    return [NSString stringWithFormat:@"<VAST version=\"%@\"><Ad id=\"NOCREATIVES\"><InLine>"
            "<AdSystem>QA</AdSystem><AdTitle>NOCREATIVES</AdTitle>"
            "<Error><![CDATA[https://example.com/inline/error?reason=[ERRORCODE]]]></Error>"
            "<Impression><![CDATA[https://example.com/inline/impression]]></Impression>"
            "%@"
            "</InLine></Ad></VAST>", version, creatives];
}

- (void)test_loadWithVastString_inLineWithoutCreatives_sends101AndFailsLoading {
    NSObject<PNLiteVASTPlayerViewControllerDelegate> *delegate = mockProtocol(@protocol(PNLiteVASTPlayerViewControllerDelegate));

    RecordingProcessorVASTPlayerViewController *controller = [self loadVASTStringAndWait:[self inLineVASTStringWithCreatives:@""] delegate:delegate];

    XCTAssertEqualObjects(controller.recordingProcessor.sentURLs, @[@"https://example.com/inline/error?reason=101"]);
    [verifyCount(delegate, times(1)) vastPlayer:controller didFailLoadingWithError:anything()];
}

- (void)verifyInLineWithCreatives:(NSString *)creatives sendsCode:(NSString *)code {
    [self verifyInLineWithVersion:@"4.2" creatives:creatives sendsCode:code];
}

// The Wrapper is VAST 3.0, so the InLine's own version decides the code.
- (void)verifyInLineWithVersion:(NSString *)version creatives:(NSString *)creatives sendsCode:(NSString *)code {
    NSObject<PNLiteVASTPlayerViewControllerDelegate> *delegate = mockProtocol(@protocol(PNLiteVASTPlayerViewControllerDelegate));
    NSString *wrapper = [self wrapperVASTStringForInlineVAST:[self inLineVASTStringWithVersion:version creatives:creatives]];

    RecordingProcessorVASTPlayerViewController *controller = [self loadVASTStringAndWait:wrapper delegate:delegate];

    NSArray *expectedURLs = @[[@"https://example.com/wrapper/error?reason=" stringByAppendingString:code], [@"https://example.com/inline/error?reason=" stringByAppendingString:code]];
    XCTAssertEqualObjects([NSSet setWithArray:controller.recordingProcessor.sentURLs], [NSSet setWithArray:expectedURLs], @"%@", creatives);
    XCTAssertEqual(controller.recordingProcessor.sentURLs.count, 2, @"%@", creatives);
    [verifyCount(delegate, times(1)) vastPlayer:controller didFailLoadingWithError:anything()];
}

- (void)test_loadWithVastString_linearWithoutMediaFiles_sends101 {
    // VAST requires MediaFiles with at least one MediaFile in a Linear.
    [self verifyInLineWithCreatives:@"<Creatives><Creative><Linear><Duration>00:00:30</Duration></Linear></Creative></Creatives>" sendsCode:@"101"];
}

- (void)test_loadWithVastString_linearWithEmptyMediaFiles_sends101 {
    [self verifyInLineWithCreatives:@"<Creatives><Creative><Linear><Duration>00:00:30</Duration><MediaFiles></MediaFiles></Linear></Creative></Creatives>" sendsCode:@"101"];
}

- (void)test_loadWithVastString_creativeWithOnlyUniversalAdId_sends101 {
    // VAST 4.2 3.12: an InLine Ad needs a Linear or NonLinearAds in at least one Creative.
    [self verifyInLineWithCreatives:@"<Creatives><Creative><UniversalAdId idRegistry=\"ad-id.org\">ID-1</UniversalAdId></Creative></Creatives>" sendsCode:@"101"];
}

- (void)test_loadWithVastString_companionAdsOnly_sends101 {
    [self verifyInLineWithCreatives:@"<Creatives><Creative><CompanionAds><Companion width=\"300\" height=\"250\">"
                                     "<StaticResource creativeType=\"image/png\"><![CDATA[https://example.com/companion.png]]></StaticResource>"
                                     "</Companion></CompanionAds></Creative></Creatives>" sendsCode:@"101"];
}

- (void)test_loadWithVastString_onlyUniversalAdIdCreativeNextToNonLinear_sends201 {
    // The rule is per Ad: one Creative without Linear or NonLinearAds is fine when another one has them.
    [self verifyInLineWithCreatives:@"<Creatives><Creative><UniversalAdId idRegistry=\"ad-id.org\">ID-1</UniversalAdId></Creative>"
                                     "<Creative><NonLinearAds><NonLinear width=\"300\" height=\"50\">"
                                     "<StaticResource creativeType=\"image/png\"><![CDATA[https://example.com/nonlinear.png]]></StaticResource>"
                                     "</NonLinear></NonLinearAds></Creative></Creatives>" sendsCode:@"201"];
}

- (void)test_loadWithVastString_vpaidLinearNextToCreativeExtensionsOnly_sends403 {
    [self verifyInLineWithCreatives:@"<Creatives><Creative><Linear><Duration>00:00:30</Duration><MediaFiles>"
                                     "<MediaFile delivery=\"progressive\" type=\"application/javascript\" apiFramework=\"VPAID\" width=\"640\" height=\"480\"><![CDATA[https://example.com/vpaid.js]]></MediaFile>"
                                     "</MediaFiles></Linear></Creative>"
                                     "<Creative><CreativeExtensions><CreativeExtension type=\"application/json\"><![CDATA[{}]]></CreativeExtension></CreativeExtensions></Creative>"
                                     "</Creatives>" sendsCode:@"403"];
}

- (void)test_loadWithVastString_linearWithOnlyUnsupportedMediaFile_stillSends403 {
    [self verifyInLineWithCreatives:@"<Creatives><Creative><Linear><Duration>00:00:30</Duration><MediaFiles>"
                                     "<MediaFile delivery=\"progressive\" type=\"application/javascript\" width=\"640\" height=\"480\"><![CDATA[https://example.com/vpaid.js]]></MediaFile>"
                                     "</MediaFiles></Linear></Creative></Creatives>" sendsCode:@"403"];
}

// The spec text of every version requires MediaFiles in a Linear (2.0 table p. 11, 3.0 2.3.1.1, 4.x 3.9), even where the
// 2.0.1 / 3.0 XSDs are looser. Only what a Creative must hold depends on the version.
- (void)test_loadWithVastString_vast2And3LinearWithoutOrWithEmptyMediaFiles_sends101 {
    for (NSString *version in @[@"2.0", @"3.0"]) {
        [self verifyInLineWithVersion:version creatives:@"<Creatives><Creative><Linear><Duration>00:00:30</Duration></Linear></Creative></Creatives>" sendsCode:@"101"];
        [self verifyInLineWithVersion:version creatives:@"<Creatives><Creative><Linear><Duration>00:00:30</Duration><MediaFiles></MediaFiles></Linear></Creative></Creatives>" sendsCode:@"101"];
    }
}

// VAST 3.0 2.2.6: a Creative holds a Linear, NonLinear or CompanionAds. 2.0 has no rule and gets the 3.0 one.
- (void)test_loadWithVastString_vast2And3EmptyCreative_sends101 {
    for (NSString *version in @[@"2.0", @"3.0"]) {
        [self verifyInLineWithVersion:version creatives:@"<Creatives><Creative></Creative></Creatives>" sendsCode:@"101"];
    }
}

// CompanionAds-only is valid before VAST 4, there is just no Linear to play: 201. VAST 4 makes it invalid: 101.
- (void)test_loadWithVastString_vast2And3CompanionAdsOnly_sends201 {
    for (NSString *version in @[@"2.0", @"3.0"]) {
        [self verifyInLineWithVersion:version creatives:@"<Creatives><Creative><CompanionAds><Companion width=\"300\" height=\"250\">"
                                       "<StaticResource creativeType=\"image/png\"><![CDATA[https://example.com/companion.png]]></StaticResource>"
                                       "</Companion></CompanionAds></Creative></Creatives>" sendsCode:@"201"];
    }
}

- (void)test_loadWithVastString_vast3VpaidLinearNextToCreativeExtensionsOnly_sends403 {
    // The Creative rule is checked once per InLine in every version, like in 4.x.
    [self verifyInLineWithVersion:@"3.0" creatives:@"<Creatives><Creative><Linear><Duration>00:00:30</Duration><MediaFiles>"
                                     "<MediaFile delivery=\"progressive\" type=\"application/javascript\" apiFramework=\"VPAID\" width=\"640\" height=\"480\"><![CDATA[https://example.com/vpaid.js]]></MediaFile>"
                                     "</MediaFiles></Linear></Creative>"
                                     "<Creative><CreativeExtensions><CreativeExtension type=\"application/json\"><![CDATA[{}]]></CreativeExtension></CreativeExtensions></Creative>"
                                     "</Creatives>" sendsCode:@"403"];
}

- (void)test_loadWithVastString_vast2And3InLineWithEmptyCreatives_stillSends101 {
    for (NSString *version in @[@"2.0", @"3.0"]) {
        [self verifyInLineWithVersion:version creatives:@"<Creatives></Creatives>" sendsCode:@"101"];
    }
}

- (void)test_loadWithVastString_vast4Point0AndVast4Point1CompanionAdsOnly_sends101 {
    for (NSString *version in @[@"4", @"4.0", @"4.1"]) {
        [self verifyInLineWithVersion:version creatives:@"<Creatives><Creative><CompanionAds><Companion width=\"300\" height=\"250\">"
                                       "<StaticResource creativeType=\"image/png\"><![CDATA[https://example.com/companion.png]]></StaticResource>"
                                       "</Companion></CompanionAds></Creative></Creatives>" sendsCode:@"101"];
    }
}

- (void)test_loadWithVastString_inLineWithoutVersionAttribute_getsTheVAST2And3Rule {
    NSObject<PNLiteVASTPlayerViewControllerDelegate> *delegate = mockProtocol(@protocol(PNLiteVASTPlayerViewControllerDelegate));
    NSString *inLine = [[self inLineVASTStringWithCreatives:@"<Creatives><Creative><CompanionAds><Companion width=\"300\" height=\"250\">"
                                       "<StaticResource creativeType=\"image/png\"><![CDATA[https://example.com/companion.png]]></StaticResource>"
                                       "</Companion></CompanionAds></Creative></Creatives>"]
                        stringByReplacingOccurrencesOfString:@"<VAST version=\"4.2\">" withString:@"<VAST>"];

    RecordingProcessorVASTPlayerViewController *controller = [self loadVASTStringAndWait:inLine delegate:delegate];

    XCTAssertEqualObjects(controller.recordingProcessor.sentURLs, @[@"https://example.com/inline/error?reason=201"]);
}

// The InLine's own document decides, the code goes to every Wrapper above it.
- (void)test_loadWithVastString_wrapper4Point2ToVast3CompanionAdsOnly_sends201ToWrapperAndInline {
    NSObject<PNLiteVASTPlayerViewControllerDelegate> *delegate = mockProtocol(@protocol(PNLiteVASTPlayerViewControllerDelegate));
    NSString *wrapper = [[self wrapperVASTStringForInlineVAST:[self inLineVASTStringWithVersion:@"3.0" creatives:@"<Creatives><Creative><CompanionAds><Companion width=\"300\" height=\"250\">"
                                       "<StaticResource creativeType=\"image/png\"><![CDATA[https://example.com/companion.png]]></StaticResource>"
                                       "</Companion></CompanionAds></Creative></Creatives>"]]
                         stringByReplacingOccurrencesOfString:@"<VAST version=\"3.0\">" withString:@"<VAST version=\"4.2\">"];

    RecordingProcessorVASTPlayerViewController *controller = [self loadVASTStringAndWait:wrapper delegate:delegate];

    NSArray *expectedURLs = @[@"https://example.com/wrapper/error?reason=201", @"https://example.com/inline/error?reason=201"];
    XCTAssertEqualObjects([NSSet setWithArray:controller.recordingProcessor.sentURLs], [NSSet setWithArray:expectedURLs]);
    XCTAssertEqual(controller.recordingProcessor.sentURLs.count, 2);
}

// N69: an empty Creative next to a playable Linear is no reason for an error, the Ad plays.
- (void)test_loadWithVastString_emptyCreativeNextToPlayableLinear_playsWithoutAnError {
    StalledVideoVASTPlayerViewController *controller = [[StalledVideoVASTPlayerViewController alloc] initPlayerWithAdModel:[self adWithRemoteConfigs:@{} hasEndCard:NO]
                                                                                                             withAdFormat:HyBidAdFormatInterstitial];
    controller.currentState = kPNLiteVASTPlayerStateIdle;

    [controller loadWithVastString:[self inLineVASTStringWithVersion:@"3.0" creatives:@"<Creatives><Creative></Creative>"
                                    "<Creative><Linear><Duration>00:00:30</Duration><MediaFiles>"
                                    "<MediaFile delivery=\"progressive\" type=\"video/mp4\" width=\"640\" height=\"480\"><![CDATA[https://example.com/N69/video.mp4]]></MediaFile>"
                                    "</MediaFiles></Linear></Creative></Creatives>"]];

    XCTNSPredicateExpectation *loaded = [[XCTNSPredicateExpectation alloc] initWithPredicate:[NSPredicate predicateWithFormat:@"videoURL != nil"] object:controller];
    [self waitForExpectations:@[loaded] timeout:5];
    XCTAssertEqualObjects(controller.videoURL.absoluteString, @"https://example.com/N69/video.mp4");
    XCTAssertEqual(controller.recordingProcessor.sentURLs.count, 0);
    [controller close];
}

- (void)test_vastAd_isVAST4OrLater_readsTheDocumentVersion {
    NSDictionary<NSString *, NSNumber *> *expected = @{@"2.0": @NO, @"3.0": @NO, @"4": @YES, @"4.0": @YES, @"4.1": @YES, @"4.2": @YES, @" 4.3 ": @YES, @"": @NO, @"abc": @NO};
    for (NSString *version in expected) {
        NSString *vast = [NSString stringWithFormat:@"<VAST version=\"%@\"><Ad id=\"1\"></Ad></VAST>", version];
        HyBidVASTAd *ad = [HyBidVASTAd playedAdFromVASTDocument:[vast dataUsingEncoding:NSUTF8StringEncoding]];
        XCTAssertEqual([ad isVAST4OrLater], expected[version].boolValue, @"%@", version);
    }
}

- (void)test_loadWithVastString_wrapperToInLineWithEmptyCreatives_sends101ToWrapperAndInline {
    NSObject<PNLiteVASTPlayerViewControllerDelegate> *delegate = mockProtocol(@protocol(PNLiteVASTPlayerViewControllerDelegate));
    NSString *wrapper = [self wrapperVASTStringForInlineVAST:[self inLineVASTStringWithCreatives:@"<Creatives></Creatives>"]];

    RecordingProcessorVASTPlayerViewController *controller = [self loadVASTStringAndWait:wrapper delegate:delegate];

    NSArray *expectedURLs = @[@"https://example.com/wrapper/error?reason=101", @"https://example.com/inline/error?reason=101"];
    XCTAssertEqualObjects([NSSet setWithArray:controller.recordingProcessor.sentURLs], [NSSet setWithArray:expectedURLs]);
    XCTAssertEqual(controller.recordingProcessor.sentURLs.count, 2);
    [verifyCount(delegate, times(1)) vastPlayer:controller didFailLoadingWithError:anything()];
}

- (void)test_customMarkup_nonLinearOnlyAndWrapperToEmptyAd_send201And101 {
    NSDictionary<NSString *, NSArray *> *expectedURLsByMarkup = @{
        [self nonLinearOnlyVASTString]: @[@"https://example.com/inline/error?reason=201"],
        [self wrapperVASTStringForInlineVAST:[self nonLinearOnlyVASTString]]: @[@"https://example.com/wrapper/error?reason=201", @"https://example.com/inline/error?reason=201"],
        [self wrapperVASTStringForInlineVAST:[self emptyAdVASTString]]: @[@"https://example.com/wrapper/error?reason=101"],
    };
    [expectedURLsByMarkup enumerateKeysAndObjectsUsingBlock:^(NSString *markup, NSArray *expectedURLs, BOOL *stop) {
        HyBidAd *ad = [self adFromCustomMarkupAndWait:markup];
        XCTAssertNotNil(ad.videoAdCacheItem.vastModel);
        RecordingProcessorVASTPlayerViewController *controller = [[RecordingProcessorVASTPlayerViewController alloc] initPlayerWithAdModel:ad withAdFormat:HyBidAdFormatInterstitial];
        controller.currentState = kPNLiteVASTPlayerStateIdle;

        [controller loadWithVideoAdCacheItem:ad.videoAdCacheItem];

        XCTNSPredicateExpectation *closed = [[XCTNSPredicateExpectation alloc] initWithPredicate:[NSPredicate predicateWithFormat:@"vastString == nil"] object:controller];
        [self waitForExpectations:@[closed] timeout:5];
        XCTAssertEqualObjects([NSSet setWithArray:controller.recordingProcessor.sentURLs], [NSSet setWithArray:expectedURLs]);
        XCTAssertEqual(controller.recordingProcessor.sentURLs.count, expectedURLs.count);
    }];
}

// VMI-1861: a Wrapper whose target has no Ad sends 303 to every Wrapper Error URL in the chain.
// VMI-1914: the request fails with it as a no-fill, the error carries the Wrapper's Error URL for the 303. No player is
// made, so no 402 can follow (VMI-1895).
- (void)test_customMarkupWrapperToEmptyVAST_requestFailsWithNullAdAnd303ForTheWrapper {
    HyBidVASTParserError *error = (HyBidVASTParserError *)[self requestErrorFromCustomMarkupAndWait:[self wrapperVASTStringForInlineVAST:@"<VAST version=\"4.2\"></VAST>"]];

    XCTAssertEqual(error.code, HyBidErrorCodeNullAd);
    XCTAssertEqual(error.vastErrorCode, HyBidVASTErrorCodeNoAdsAfterWrapper);
    XCTAssertEqualObjects(error.errorTagURLs, @[@"https://example.com/wrapper/error?reason=[ERRORCODE]"]);
}

- (void)test_customMarkupTwoWrappersToEmptyVAST_requestFailsWithNullAdAnd303ForEachWrapper {
    NSString *innerWrapper = [[self wrapperVASTStringForInlineVAST:@"<VAST version=\"4.2\"></VAST>"]
                              stringByReplacingOccurrencesOfString:@"/wrapper/error" withString:@"/inner/error"];
    NSString *markup = [[self wrapperVASTStringForInlineVAST:innerWrapper]
                        stringByReplacingOccurrencesOfString:@"/wrapper/error" withString:@"/outer/error"];
    HyBidVASTParserError *error = (HyBidVASTParserError *)[self requestErrorFromCustomMarkupAndWait:markup];

    XCTAssertEqual(error.code, HyBidErrorCodeNullAd);
    XCTAssertEqual(error.vastErrorCode, HyBidVASTErrorCodeNoAdsAfterWrapper);
    NSArray *expectedURLs = @[@"https://example.com/outer/error?reason=[ERRORCODE]", @"https://example.com/inner/error?reason=[ERRORCODE]"];
    XCTAssertEqualObjects([NSSet setWithArray:error.errorTagURLs], [NSSet setWithArray:expectedURLs]);
    XCTAssertEqual(error.errorTagURLs.count, 2);
}

- (void)test_loadWithVastString_wrapperToEmptyVAST_sends303ToWrapper {
    NSObject<PNLiteVASTPlayerViewControllerDelegate> *delegate = mockProtocol(@protocol(PNLiteVASTPlayerViewControllerDelegate));
    NSString *wrapper = [self wrapperVASTStringForInlineVAST:@"<VAST version=\"4.2\"></VAST>"];

    RecordingProcessorVASTPlayerViewController *controller = [self loadVASTStringAndWait:wrapper delegate:delegate];

    XCTAssertEqualObjects(controller.recordingProcessor.sentURLs, @[@"https://example.com/wrapper/error?reason=303"]);
    [verifyCount(delegate, times(1)) vastPlayer:controller didFailLoadingWithError:anything()];
}

// VMI-1914: an ad that is not cached on load is parsed by the player, it fails with the code the ad request gives:
// a no-fill is NullAd (6), broken XML Parse (2).
- (void)test_loadWithVastString_wrapperTargetFailure_failsWithTheAdRequestCode {
    NSDictionary<NSString *, NSNumber *> *expectedCodes = @{
        @"<VAST version=\"4.2\"></VAST>": @(HyBidErrorCodeNullAd),
        @"": @(HyBidErrorCodeNullAd),
        @"<VAST version=\"4.2\"><Error><![CDATA[https://example.com/root/error?reason=[ERRORCODE]]]></Error></VAST>": @(HyBidErrorCodeNullAd),
        @"<VAST version=\"4.2\"><Ad>": @(HyBidErrorCodeParse),
    };
    [expectedCodes enumerateKeysAndObjectsUsingBlock:^(NSString *target, NSNumber *expectedCode, BOOL *stop) {
        LoadFailureRecordingDelegate *delegate = [[LoadFailureRecordingDelegate alloc] init];

        [self loadVASTStringAndWait:[self wrapperVASTStringForInlineVAST:target] delegate:delegate];

        XCTAssertEqual(delegate.failureCount, 1, @"%@", target);
        XCTAssertEqual(delegate.error.code, expectedCode.integerValue, @"%@", target);
    }];
}

// VMI-1914: a Wrapper target that can't be fetched fails the player load with 32 (VMI-1842), as on the ad request.
- (void)test_loadWithVastString_wrapperToMissingFile_failsWithNoAdResponseCode {
    LoadFailureRecordingDelegate *delegate = [[LoadFailureRecordingDelegate alloc] init];
    NSString *missingFileURL = [NSURL fileURLWithPath:[NSTemporaryDirectory() stringByAppendingPathComponent:[NSUUID UUID].UUIDString]].absoluteString;
    NSString *wrapper = [NSString stringWithFormat:@"<VAST version=\"3.0\"><Ad id=\"w\"><Wrapper>"
                         "<AdSystem>Test</AdSystem>"
                         "<VASTAdTagURI>%@</VASTAdTagURI>"
                         "</Wrapper></Ad></VAST>", missingFileURL];

    [self loadVASTStringAndWait:wrapper delegate:delegate];

    XCTAssertEqual(delegate.failureCount, 1);
    XCTAssertEqual(delegate.error.code, HyBidErrorVASTParserNoAdResponse);
}

// VMI-1914: an empty target past the Wrapper limit is TooManyWrappers (26) in the player too.
- (void)test_loadWithVastString_sixWrappersToEmptyBody_failsWithTooManyWrappers {
    LoadFailureRecordingDelegate *delegate = [[LoadFailureRecordingDelegate alloc] init];

    [self loadVASTStringAndWait:[self wrapperChainOfCount:6 toTarget:@""] delegate:delegate];

    XCTAssertEqual(delegate.failureCount, 1);
    XCTAssertEqual(delegate.error.code, HyBidErrorVASTParserTooManyWrappers);
}

// VMI-1914: the same without a Wrapper, a VAST with only an Error parsed by the player is NullAd (6), not Internal (20).
- (void)test_loadWithVastString_VASTWithOnlyError_failsWithNullAd {
    LoadFailureRecordingDelegate *delegate = [[LoadFailureRecordingDelegate alloc] init];

    [self loadVASTStringAndWait:@"<VAST version=\"4.2\"><Error><![CDATA[https://example.com/root/error?reason=[ERRORCODE]]]></Error></VAST>" delegate:delegate];

    XCTAssertEqual(delegate.failureCount, 1);
    XCTAssertEqual(delegate.error.code, HyBidErrorCodeNullAd);
}

// The Wrapper's target file does not exist: the load fails on the Wrapper fetch with 300, never 403 or 201 on show.
- (void)test_loadWithVastString_wrapperToMissingFile_sends300ToWrapper {
    NSObject<PNLiteVASTPlayerViewControllerDelegate> *delegate = mockProtocol(@protocol(PNLiteVASTPlayerViewControllerDelegate));
    NSString *missingFileURL = [NSURL fileURLWithPath:[NSTemporaryDirectory() stringByAppendingPathComponent:[NSUUID UUID].UUIDString]].absoluteString;
    NSString *wrapper = [NSString stringWithFormat:@"<VAST version=\"3.0\"><Ad id=\"w\"><Wrapper>"
                         "<AdSystem>Test</AdSystem>"
                         "<VASTAdTagURI>%@</VASTAdTagURI>"
                         "<Error><![CDATA[https://example.com/wrapper/error?reason=[ERRORCODE]]]></Error>"
                         "</Wrapper></Ad></VAST>", missingFileURL];

    RecordingProcessorVASTPlayerViewController *controller = [self loadVASTStringAndWait:wrapper delegate:delegate];

    XCTAssertEqualObjects(controller.recordingProcessor.sentURLs, @[@"https://example.com/wrapper/error?reason=300"]);
    [verifyCount(delegate, times(1)) vastPlayer:controller didFailLoadingWithError:anything()];
}

// MARK: - VMI-1861 Wrapper chain failures go to every Wrapper Error URL

// A chain of count Wrappers in front of target, Wrapper n reports to https://example.com/wN/error.
- (NSString *)wrapperChainOfCount:(NSUInteger)count toTarget:(NSString *)target {
    NSString *vast = target;
    for (NSUInteger n = count; n >= 1; n--) {
        vast = [[self wrapperVASTStringForInlineVAST:vast]
                stringByReplacingOccurrencesOfString:@"/wrapper/error" withString:[NSString stringWithFormat:@"/w%lu/error", (unsigned long)n]];
    }
    return vast;
}

- (NSArray<NSString *> *)errorURLsOfWrapperCount:(NSUInteger)count {
    NSMutableArray<NSString *> *urls = [NSMutableArray array];
    for (NSUInteger n = 1; n <= count; n++) {
        [urls addObject:[NSString stringWithFormat:@"https://example.com/w%lu/error?reason=[ERRORCODE]", (unsigned long)n]];
    }
    return urls;
}

- (HyBidVASTParserError *)parserErrorForVAST:(NSString *)vast model:(HyBidVASTModel **)modelOut {
    XCTestExpectation *parsed = [self expectationWithDescription:@"parsed"];
    __block HyBidVASTParserError *parserError;
    __block HyBidVASTModel *parsedModel;
    [[[HyBidVASTParser alloc] init] parseWithData:[vast dataUsingEncoding:NSUTF8StringEncoding] completion:^(HyBidVASTModel *model, HyBidVASTParserError *error) {
        parserError = error;
        parsedModel = model;
        [parsed fulfill];
    }];
    [self waitForExpectations:@[parsed] timeout:5];
    if (modelOut) { *modelOut = parsedModel; }
    return parserError;
}

- (void)test_parser_wrapperToMalformedXML_returns100WithTheWrapperErrorURL {
    HyBidVASTModel *model;
    HyBidVASTParserError *error = [self parserErrorForVAST:[self wrapperChainOfCount:1 toTarget:@"<VAST version=\"4.2\"><Ad>"] model:&model];

    XCTAssertNil(model);
    XCTAssertEqual(error.vastErrorCode, HyBidVASTErrorCodeXMLParse);
    XCTAssertEqualObjects(error.errorTagURLs, [self errorURLsOfWrapperCount:1]);
}

- (void)test_parser_twoWrappersToMalformedXML_returns100WithBothWrapperErrorURLs {
    HyBidVASTParserError *error = [self parserErrorForVAST:[self wrapperChainOfCount:2 toTarget:@"<VAST version=\"4.2\"><Ad>"] model:nil];

    XCTAssertEqual(error.vastErrorCode, HyBidVASTErrorCodeXMLParse);
    XCTAssertEqualObjects(error.errorTagURLs, [self errorURLsOfWrapperCount:2]);
}

- (void)test_parser_malformedMarkupWithoutWrapper_returns100WithoutErrorURLs {
    HyBidVASTParserError *error = [self parserErrorForVAST:@"<VAST version=\"4.2\"><Ad>" model:nil];

    XCTAssertEqual(error.vastErrorCode, HyBidVASTErrorCodeXMLParse);
    XCTAssertEqual(error.errorTagURLs.count, 0);
}

- (void)test_parser_sevenWrappers_returns302WithEveryWrapperErrorURL {
    // At most 5 Wrappers may come before the InLine. Parsing stops at the 7th Wrapper, which is in the chain too.
    HyBidVASTModel *model;
    HyBidVASTParserError *error = [self parserErrorForVAST:[self wrapperChainOfCount:7 toTarget:[self vastInlineXMLWithSkipOffset:@"00:00:05" duration:@"00:00:30"]] model:&model];

    XCTAssertNil(model);
    XCTAssertEqual(error.vastErrorCode, HyBidVASTErrorCodeWrapperLimitReached);
    XCTAssertEqualObjects(error.errorTagURLs, [self errorURLsOfWrapperCount:7]);
}

// VMI-1914: an empty body past the limit is 302 like an InLine or an empty VAST there, not 303.
- (void)test_parser_sixWrappersToEmptyBody_returns302WithEveryWrapperErrorURL {
    HyBidVASTModel *model;
    HyBidVASTParserError *error = [self parserErrorForVAST:[self wrapperChainOfCount:6 toTarget:@""] model:&model];

    XCTAssertNil(model);
    XCTAssertEqual(error.parserErrorType, HyBidVASTParserError_TooManyWrappers);
    XCTAssertEqual(error.vastErrorCode, HyBidVASTErrorCodeWrapperLimitReached);
    XCTAssertEqualObjects(error.errorTagURLs, [self errorURLsOfWrapperCount:6]);
}

// At the limit an empty body is still a no-ad response.
- (void)test_parser_fiveWrappersToEmptyBody_returns303WithEveryWrapperErrorURL {
    HyBidVASTParserError *error = [self parserErrorForVAST:[self wrapperChainOfCount:5 toTarget:@""] model:nil];

    XCTAssertEqual(error.parserErrorType, HyBidVASTParserError_NoAdResponse);
    XCTAssertEqual(error.vastErrorCode, HyBidVASTErrorCodeNoAdsAfterWrapper);
    XCTAssertEqualObjects(error.errorTagURLs, [self errorURLsOfWrapperCount:5]);
}

- (void)test_parser_sixWrappers_returns302WithEveryWrapperErrorURL {
    // Parsing stops at the InLine after the 6th Wrapper, the InLine has no Wrapper Error URL.
    HyBidVASTParserError *error = [self parserErrorForVAST:[self wrapperChainOfCount:6 toTarget:[self vastInlineXMLWithSkipOffset:@"00:00:05" duration:@"00:00:30"]] model:nil];

    XCTAssertEqual(error.vastErrorCode, HyBidVASTErrorCodeWrapperLimitReached);
    XCTAssertEqualObjects(error.errorTagURLs, [self errorURLsOfWrapperCount:6]);
}

- (void)test_parser_fiveWrappers_isWithinTheLimit {
    HyBidVASTModel *model;
    HyBidVASTParserError *error = [self parserErrorForVAST:[self wrapperChainOfCount:5 toTarget:[self vastInlineXMLWithSkipOffset:@"00:00:05" duration:@"00:00:30"]] model:&model];

    XCTAssertNotNil(model);
    XCTAssertEqual(error.parserErrorType, HyBidVASTParserError_None);
    XCTAssertEqual(error.errorTagURLs.count, 0);
}

- (void)test_parser_wrapperToEmptyVASTWithRootError_returns303WithRootAndWrapperErrorURLs {
    NSString *target = @"<VAST version=\"4.2\"><Error><![CDATA[https://example.com/empty/error?reason=[ERRORCODE]]]></Error></VAST>";
    HyBidVASTModel *model;
    HyBidVASTParserError *error = [self parserErrorForVAST:[self wrapperChainOfCount:1 toTarget:target] model:&model];

    XCTAssertNil(model);
    XCTAssertEqual(error.vastErrorCode, HyBidVASTErrorCodeNoAdsAfterWrapper);
    XCTAssertEqualObjects(error.errorTagURLs, (@[@"https://example.com/empty/error?reason=[ERRORCODE]", @"https://example.com/w1/error?reason=[ERRORCODE]"]));
}

- (void)test_parser_emptyVASTWithRootErrorWithoutWrapper_returns303WithOnlyTheRootErrorURL {
    NSString *vast = @"<VAST version=\"4.2\"><Error><![CDATA[https://example.com/empty/error?reason=[ERRORCODE]]]></Error></VAST>";
    HyBidVASTParserError *error = [self parserErrorForVAST:vast model:nil];

    XCTAssertEqual(error.vastErrorCode, HyBidVASTErrorCodeNoAdsAfterWrapper);
    XCTAssertEqualObjects(error.errorTagURLs, @[@"https://example.com/empty/error?reason=[ERRORCODE]"]);
}

- (void)test_loadWithVastString_wrapperToMalformedXML_sends100ToTheWrapper {
    NSObject<PNLiteVASTPlayerViewControllerDelegate> *delegate = mockProtocol(@protocol(PNLiteVASTPlayerViewControllerDelegate));

    RecordingProcessorVASTPlayerViewController *controller = [self loadVASTStringAndWait:[self wrapperChainOfCount:1 toTarget:@"<VAST version=\"4.2\"><Ad>"] delegate:delegate];

    XCTAssertEqualObjects(controller.recordingProcessor.sentURLs, @[@"https://example.com/w1/error?reason=100"]);
    [verifyCount(delegate, times(1)) vastPlayer:controller didFailLoadingWithError:anything()];
}

- (void)test_loadWithVastString_sevenWrappers_sends302ToEveryWrapper {
    NSObject<PNLiteVASTPlayerViewControllerDelegate> *delegate = mockProtocol(@protocol(PNLiteVASTPlayerViewControllerDelegate));
    NSString *vast = [self wrapperChainOfCount:7 toTarget:[self vastInlineXMLWithSkipOffset:@"00:00:05" duration:@"00:00:30"]];

    RecordingProcessorVASTPlayerViewController *controller = [self loadVASTStringAndWait:vast delegate:delegate];

    NSMutableArray<NSString *> *expectedURLs = [NSMutableArray array];
    for (NSString *url in [self errorURLsOfWrapperCount:7]) {
        [expectedURLs addObject:[url stringByReplacingOccurrencesOfString:@"[ERRORCODE]" withString:@"302"]];
    }
    XCTAssertEqualObjects(controller.recordingProcessor.sentURLs, expectedURLs);
    [verifyCount(delegate, times(1)) vastPlayer:controller didFailLoadingWithError:anything()];
}

// MARK: - VMI-1842 Wrapper target that can't be loaded

// Wrapper targets load through the parser's own session, which doesn't see protocols registered with NSURLProtocol.
- (void)answerWrapperTargetsWithURLProtocol:(Class)protocolClass {
    NSURLSessionConfiguration *configuration = [NSURLSessionConfiguration ephemeralSessionConfiguration];
    configuration.protocolClasses = @[protocolClass];
    HyBidVASTParser.sessionConfiguration = configuration;
    [self addTeardownBlock:^{
        HyBidVASTParser.sessionConfiguration = [NSURLSessionConfiguration defaultSessionConfiguration];
    }];
}

- (void)registerFailingWrapperTargetURLProtocol {
    [self answerWrapperTargetsWithURLProtocol:[FailingWrapperTargetURLProtocol class]];
}

- (NSString *)wrapperToFailingTarget:(NSString *)failure {
    return [NSString stringWithFormat:@"<VAST version=\"4.2\"><Ad id=\"w\"><Wrapper><AdSystem>Test</AdSystem>"
            "<VASTAdTagURI>https://failing.vmi1842.test/%@</VASTAdTagURI>"
            "<Error><![CDATA[https://example.com/w1/error?reason=[ERRORCODE]]]></Error>"
            "</Wrapper></Ad></VAST>", failure];
}

- (void)test_parser_wrapperTargetFails_returns300Or301WithTheWrapperErrorURL {
    [self registerFailingWrapperTargetURLProtocol];
    NSDictionary<NSString *, NSNumber *> *expectedCodes = @{
        @"404": @(HyBidVASTErrorCodeWrapperGeneral),
        @"500": @(HyBidVASTErrorCodeWrapperGeneral),
        @"offline": @(HyBidVASTErrorCodeWrapperGeneral),
        @"timeout": @(HyBidVASTErrorCodeWrapperTimeout),
    };
    [expectedCodes enumerateKeysAndObjectsUsingBlock:^(NSString *failure, NSNumber *expectedCode, BOOL *stop) {
        HyBidVASTModel *model;
        HyBidVASTParserError *error = [self parserErrorForVAST:[self wrapperToFailingTarget:failure] model:&model];

        XCTAssertNil(model, @"%@", failure);
        XCTAssertEqual(error.vastErrorCode, expectedCode.integerValue, @"%@", failure);
        XCTAssertEqualObjects(error.errorTagURLs, [self errorURLsOfWrapperCount:1], @"%@", failure);
    }];
}

// MARK: - VMI-1919 Wrapper target that doesn't answer

// Parses with 1s per request and 2s for the whole parse, the default 10s / 20s scaled down.
- (HyBidVASTParserError *)parserErrorParsing:(void (^)(HyBidVASTParser *parser, HyBidVastParserCompletionBlock completion))parse
                                    elapsed:(NSTimeInterval *)elapsedOut {
    XCTestExpectation *parsed = [self expectationWithDescription:@"parsed"];
    HyBidVASTParser *parser = [[HyBidVASTParser alloc] init];
    parser.fetchTimeout = 1;
    parser.loadTimeout = 2;
    NSDate *start = [NSDate date];
    __block HyBidVASTParserError *parserError;
    __block NSTimeInterval elapsed = 0;
    parse(parser, ^(HyBidVASTModel *model, HyBidVASTParserError *error) {
        elapsed = -[start timeIntervalSinceNow];
        XCTAssertNil(model);
        parserError = error;
        [parsed fulfill];
    });
    [self waitForExpectations:@[parsed] timeout:10];
    *elapsedOut = elapsed;
    return parserError;
}

- (void)test_parser_wrapperTargetNeverAnswers_returns301AfterTheFetchTimeout {
    [self registerFailingWrapperTargetURLProtocol];
    NSData *vast = [[self wrapperToFailingTarget:@"hang"] dataUsingEncoding:NSUTF8StringEncoding];
    NSTimeInterval elapsed;

    HyBidVASTParserError *error = [self parserErrorParsing:^(HyBidVASTParser *parser, HyBidVastParserCompletionBlock completion) {
        [parser parseWithData:vast completion:completion];
    } elapsed:&elapsed];

    XCTAssertEqual(error.vastErrorCode, HyBidVASTErrorCodeWrapperTimeout);
    XCTAssertEqualObjects(error.errorTagURLs, [self errorURLsOfWrapperCount:1]);
    XCTAssertGreaterThanOrEqual(elapsed, 0.9);
    XCTAssertLessThan(elapsed, 1.9);
}

- (void)test_parser_slowWrapperChain_returns301ToEveryWrapperAfterTheLoadTimeout {
    [self registerFailingWrapperTargetURLProtocol];
    // w2 comes at 0.7s, w3 at 1.4s, w4 would come at 2.1s.
    NSData *vast = [[self wrapperToFailingTarget:@"slow-wrapper/2"] dataUsingEncoding:NSUTF8StringEncoding];
    NSTimeInterval elapsed;

    HyBidVASTParserError *error = [self parserErrorParsing:^(HyBidVASTParser *parser, HyBidVastParserCompletionBlock completion) {
        [parser parseWithData:vast completion:completion];
    } elapsed:&elapsed];

    XCTAssertEqual(error.vastErrorCode, HyBidVASTErrorCodeWrapperTimeout);
    XCTAssertEqualObjects(error.errorTagURLs, [self errorURLsOfWrapperCount:3]);
    XCTAssertGreaterThanOrEqual(elapsed, 1.9);
    XCTAssertLessThan(elapsed, 2.9);
}

- (void)test_parser_parseWithUrlNeverAnswers_returnsTheTimeoutWithoutErrorURLs {
    [self registerFailingWrapperTargetURLProtocol];
    NSTimeInterval elapsed;

    HyBidVASTParserError *error = [self parserErrorParsing:^(HyBidVASTParser *parser, HyBidVastParserCompletionBlock completion) {
        [parser parseWithUrl:[NSURL URLWithString:@"https://failing.vmi1842.test/hang"] completion:completion];
    } elapsed:&elapsed];

    XCTAssertEqual(error.parserErrorType, HyBidVASTParserError_WrapperTimeout);
    XCTAssertEqual(error.errorTagURLs.count, 0);
    XCTAssertGreaterThanOrEqual(elapsed, 0.9);
    XCTAssertLessThan(elapsed, 1.9);
}

- (void)test_parser_wrapperTargetAnswersBrokenXML_isRequestedOnceAndReturns100 {
    // VMI-1914: the target is requested once, a broken answer is not fetched again.
    [self registerFailingWrapperTargetURLProtocol];
    FailingWrapperTargetBrokenThenOfflineRequests = 0;
    HyBidVASTModel *model;

    HyBidVASTParserError *error = [self parserErrorForVAST:[self wrapperToFailingTarget:@"broken-then-offline"] model:&model];

    // The target did answer, so it's an XML error, not a request error.
    XCTAssertEqual(FailingWrapperTargetBrokenThenOfflineRequests, 1);
    XCTAssertNil(model);
    XCTAssertEqual(error.vastErrorCode, HyBidVASTErrorCodeXMLParse);
    XCTAssertEqualObjects(error.errorTagURLs, [self errorURLsOfWrapperCount:1]);
}

- (void)test_loadWithVastString_wrapperChainRunsOutOfTime_sends301BeforeTheLoadTimeout {
    [self registerFailingWrapperTargetURLProtocol];
    NSObject<PNLiteVASTPlayerViewControllerDelegate> *delegate = mockProtocol(@protocol(PNLiteVASTPlayerViewControllerDelegate));
    HyBidAd *ad = [self adWithRemoteConfigs:@{} hasEndCard:NO];
    RecordingProcessorVASTPlayerViewController *controller = [[RecordingProcessorVASTPlayerViewController alloc] initPlayerWithAdModel:ad withAdFormat:HyBidAdFormatInterstitial];
    controller.delegate = delegate;
    controller.currentState = kPNLiteVASTPlayerStateIdle;
    // The parse gets 1s of it, under the 10s fetch timeout, so only the player's budget can end it.
    controller.loadTimeout = 2;

    [controller loadWithVastString:[self wrapperToFailingTarget:@"hang"]];

    XCTNSPredicateExpectation *closed = [[XCTNSPredicateExpectation alloc] initWithPredicate:[NSPredicate predicateWithFormat:@"vastString == nil"] object:controller];
    [self waitForExpectations:@[closed] timeout:5];
    XCTAssertEqualObjects(controller.recordingProcessor.sentURLs, @[@"https://example.com/w1/error?reason=301"]);
    [verifyCount(delegate, times(1)) vastPlayer:controller didFailLoadingWithError:anything()];
}

// The app's shared session allows 6 connections per host. Six Wrapper targets that hang there would hold every
// request the app makes to that host until they time out, so Wrapper targets never load through it.
- (void)test_parser_wrapperTarget_isNotLoadedThroughTheAppsSharedSession {
    [self registerFailingWrapperTargetURLProtocol];
    AppSharedSessionURLProtocol.requestedURLs = [NSMutableArray array];
    [NSURLProtocol registerClass:[AppSharedSessionURLProtocol class]];
    [self addTeardownBlock:^{
        [NSURLProtocol unregisterClass:[AppSharedSessionURLProtocol class]];
    }];

    HyBidVASTModel *model;
    HyBidVASTParserError *error = [self parserErrorForVAST:[self wrapperToFailingTarget:@"404"] model:&model];

    XCTAssertEqualObjects(AppSharedSessionURLProtocol.requestedURLs, @[]);
    XCTAssertNil(model);
    XCTAssertEqual(error.vastErrorCode, HyBidVASTErrorCodeWrapperGeneral);
}

- (void)test_parser_secondWrapperTargetFails_returns300WithBothWrapperErrorURLs {
    [self registerFailingWrapperTargetURLProtocol];
    NSString *inner = [[self wrapperToFailingTarget:@"404"] stringByReplacingOccurrencesOfString:@"/w1/error" withString:@"/w2/error"];
    NSString *outer = [[self wrapperVASTStringForInlineVAST:inner] stringByReplacingOccurrencesOfString:@"/wrapper/error" withString:@"/w1/error"];

    HyBidVASTParserError *error = [self parserErrorForVAST:outer model:nil];

    XCTAssertEqual(error.vastErrorCode, HyBidVASTErrorCodeWrapperGeneral);
    XCTAssertEqualObjects(error.errorTagURLs, [self errorURLsOfWrapperCount:2]);
}

- (void)test_parser_wrapperWithEmptyVASTAdTagURI_returns100WithTheWrapperErrorURL {
    NSString *vast = [[self wrapperToFailingTarget:@"404"] stringByReplacingOccurrencesOfString:@"https://failing.vmi1842.test/404" withString:@""];

    HyBidVASTModel *model;
    HyBidVASTParserError *error = [self parserErrorForVAST:vast model:&model];

    XCTAssertNil(model);
    XCTAssertEqual(error.vastErrorCode, HyBidVASTErrorCodeXMLParse);
    XCTAssertEqualObjects(error.errorTagURLs, [self errorURLsOfWrapperCount:1]);
}

- (void)test_loadWithVastString_wrapperTargetAnswers404_sends300AndNo403 {
    [self registerFailingWrapperTargetURLProtocol];
    NSObject<PNLiteVASTPlayerViewControllerDelegate> *delegate = mockProtocol(@protocol(PNLiteVASTPlayerViewControllerDelegate));

    RecordingProcessorVASTPlayerViewController *controller = [self loadVASTStringAndWait:[self wrapperToFailingTarget:@"404"] delegate:delegate];

    XCTAssertEqualObjects(controller.recordingProcessor.sentURLs, @[@"https://example.com/w1/error?reason=300"]);
    [verifyCount(delegate, times(1)) vastPlayer:controller didFailLoadingWithError:anything()];
}

- (void)test_parser_wrapperTargetFails_publisherGetsNoAdResponseNotParseError {
    [self registerFailingWrapperTargetURLProtocol];

    HyBidVASTParserError *error = [self parserErrorForVAST:[self wrapperToFailingTarget:@"404"] model:nil];

    XCTAssertEqual(error.code, HyBidErrorVASTParserNoAdResponse);
}

- (void)test_parser_wrapperTargetWithoutScheme_isAnXMLErrorNotAWrapperError {
    NSString *vast = @"<VAST version=\"4.2\"><Ad id=\"w\"><Wrapper><AdSystem>Test</AdSystem>"
                      "<VASTAdTagURI>not-a-url</VASTAdTagURI>"
                      "<Error><![CDATA[https://example.com/w1/error?reason=[ERRORCODE]]]></Error>"
                      "</Wrapper></Ad></VAST>";

    HyBidVASTParserError *error = [self parserErrorForVAST:vast model:nil];

    // A relative VASTAdTagURI is an invalid tag (100), not a Wrapper that failed to load (300).
    XCTAssertEqual(error.vastErrorCode, HyBidVASTErrorCodeXMLParse);
    XCTAssertEqualObjects(error.errorTagURLs, [self errorURLsOfWrapperCount:1]);
}

- (void)test_parser_reusedAfterAFailedWrapperChain_doesNotCarryItsDocuments {
    HyBidVASTParser *parser = [[HyBidVASTParser alloc] init];
    __block HyBidVASTParserError *firstError;
    __block HyBidVASTParserError *secondError;
    __block HyBidVASTModel *thirdModel;
    XCTestExpectation *first = [self expectationWithDescription:@"first"];
    [parser parseWithData:[[self wrapperChainOfCount:1 toTarget:@"<VAST version=\"4.2\"><Ad>"] dataUsingEncoding:NSUTF8StringEncoding] completion:^(HyBidVASTModel *model, HyBidVASTParserError *error) {
        firstError = error;
        [first fulfill];
    }];
    [self waitForExpectations:@[first] timeout:5];
    XCTestExpectation *second = [self expectationWithDescription:@"second"];
    [parser parseWithData:[@"<VAST version=\"4.2\"><Ad>" dataUsingEncoding:NSUTF8StringEncoding] completion:^(HyBidVASTModel *model, HyBidVASTParserError *error) {
        secondError = error;
        [second fulfill];
    }];
    [self waitForExpectations:@[second] timeout:5];
    XCTestExpectation *third = [self expectationWithDescription:@"third"];
    [parser parseWithData:[[self vastInlineXMLWithSkipOffset:@"00:00:05" duration:@"00:00:30"] dataUsingEncoding:NSUTF8StringEncoding] completion:^(HyBidVASTModel *model, HyBidVASTParserError *error) {
        thirdModel = model;
        [third fulfill];
    }];
    [self waitForExpectations:@[third] timeout:5];

    XCTAssertEqualObjects(firstError.errorTagURLs, [self errorURLsOfWrapperCount:1]);
    XCTAssertEqual(secondError.errorTagURLs.count, 0);
    XCTAssertNotNil(thirdModel);
    XCTAssertEqual(thirdModel.vastArray.count, 1);
}

- (void)test_parser_reusedForParseWithUrl_doesNotCarryEarlierDocuments {
    HyBidVASTParser *parser = [[HyBidVASTParser alloc] init];
    NSURL *chainURL = [NSURL URLWithString:[self fileURLStringForVAST:[self wrapperChainOfCount:1 toTarget:@"<VAST version=\"4.2\"><Ad>"]]];
    NSURL *malformedURL = [NSURL URLWithString:[self fileURLStringForVAST:@"<VAST version=\"4.2\"><Ad>"]];
    __block HyBidVASTParserError *firstError;
    __block HyBidVASTParserError *secondError;
    XCTestExpectation *first = [self expectationWithDescription:@"first"];
    [parser parseWithUrl:chainURL completion:^(HyBidVASTModel *model, HyBidVASTParserError *error) {
        firstError = error;
        [first fulfill];
    }];
    [self waitForExpectations:@[first] timeout:5];
    XCTestExpectation *second = [self expectationWithDescription:@"second"];
    [parser parseWithUrl:malformedURL completion:^(HyBidVASTModel *model, HyBidVASTParserError *error) {
        secondError = error;
        [second fulfill];
    }];
    [self waitForExpectations:@[second] timeout:5];

    XCTAssertEqualObjects(firstError.errorTagURLs, [self errorURLsOfWrapperCount:1]);
    XCTAssertEqual(secondError.errorTagURLs.count, 0);
}

// Waits until the processors together have sent every URL in urls, instead of sleeping for a fixed time.
- (void)waitForSentURLs:(NSArray<NSString *> *)urls inProcessors:(NSArray<RecordingVASTEventProcessor *> *)processors {
    NSPredicate *allSent = [NSPredicate predicateWithBlock:^BOOL(id object, NSDictionary *bindings) {
        NSMutableSet<NSString *> *sent = [NSMutableSet set];
        for (RecordingVASTEventProcessor *processor in [processors copy]) {
            @synchronized (processor) {
                [sent addObjectsFromArray:[processor.sentURLs copy] ?: @[]];
            }
        }
        return [[NSSet setWithArray:urls] isSubsetOfSet:sent];
    }];
    [self waitForExpectations:@[[[XCTNSPredicateExpectation alloc] initWithPredicate:allSent object:nil]] timeout:5];
}

- (RecordingProcessorVASTPlayerViewController *)playerWithLoadTimeout:(NSTimeInterval)loadTimeout delegate:(id<PNLiteVASTPlayerViewControllerDelegate>)delegate {
    HyBidAd *ad = [self adWithRemoteConfigs:@{} hasEndCard:NO];
    RecordingProcessorVASTPlayerViewController *controller = [[RecordingProcessorVASTPlayerViewController alloc] initPlayerWithAdModel:ad withAdFormat:HyBidAdFormatInterstitial];
    controller.delegate = delegate;
    controller.loadTimeout = loadTimeout;
    controller.currentState = kPNLiteVASTPlayerStateIdle;
    // Made up front, so a test that keeps this array also sees processors made later.
    controller.createdProcessors = [NSMutableArray array];
    return controller;
}

- (void)test_loadWithVastString_wrapperTargetAnswersAfterTheLoadTimeout_failsOnce {
    [self registerFailingWrapperTargetURLProtocol];
    LoadFailureRecordingDelegate *delegate = [[LoadFailureRecordingDelegate alloc] init];
    RecordingProcessorVASTPlayerViewController *controller = [self playerWithLoadTimeout:0.1 delegate:delegate];

    [controller loadWithVastString:[self wrapperToFailingTarget:@"slow-timeout"]];

    // The late 301 is sent from the same completion that would tell the delegate again.
    [self waitForSentURLs:@[@"https://example.com/w1/error?reason=301"] inProcessors:controller.createdProcessors];
    XCTAssertEqual(delegate.failureCount, 1);
}

- (void)test_loadWithVastString_wrapperChainStallsInTheParser_sendsWrapperTimeoutBeforeThePlayerTimer {
    [self registerFailingWrapperTargetURLProtocol];
    LoadFailureRecordingDelegate *delegate = [[LoadFailureRecordingDelegate alloc] init];
    HyBidAd *ad = [self adWithRemoteConfigs:@{} hasEndCard:NO];
    RecordingProcessorVASTPlayerViewController *controller = [[RecordingProcessorVASTPlayerViewController alloc] initPlayerWithAdModel:ad withAdFormat:HyBidAdFormatInterstitial];
    controller.delegate = delegate;
    controller.loadTimeout = 0.1;
    controller.currentState = kPNLiteVASTPlayerStateIdle;
    // The parser gets 0.05s of the 0.1s load timeout, so the Wrapper's fetch times out inside the parser and its 301
    // goes out before the player's timer fires.
    NSString *chain = @"<VAST version=\"4.2\"><Ad id=\"w\"><Wrapper><AdSystem>Test</AdSystem>"
                      "<VASTAdTagURI>https://failing.vmi1842.test/slow-wrapper</VASTAdTagURI>"
                      "<Error><![CDATA[https://example.com/w1/error?reason=[ERRORCODE]]]></Error>"
                      "</Wrapper></Ad></VAST>";

    [controller loadWithVastString:chain];

    XCTestExpectation *waited = [self expectationWithDescription:@"late chain failure passed"];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ [waited fulfill]; });
    [self waitForExpectations:@[waited] timeout:5];

    // The delegate hears about the load once, and the Wrapper gets the 301 timeout beacon.
    XCTAssertEqual(delegate.failureCount, 1);
    XCTAssertEqualObjects(controller.recordingProcessor.sentURLs, @[@"https://example.com/w1/error?reason=301"]);
}

- (NSString *)twoWrapperChainWhoseSecondTargetStalls {
    return @"<VAST version=\"4.2\"><Ad id=\"w\"><Wrapper><AdSystem>Test</AdSystem>"
            "<VASTAdTagURI>https://failing.vmi1842.test/slow-wrapper</VASTAdTagURI>"
            "<Error><![CDATA[https://example.com/w1/error?reason=[ERRORCODE]]]></Error>"
            "</Wrapper></Ad></VAST>";
}

- (void)test_loadWithVastString_wrapperChainFailsAfterThePlayerIsReleased_stillSendsEveryWrapperErrorURL {
    [self registerFailingWrapperTargetURLProtocol];
    LoadFailureRecordingDelegate *delegate = [[LoadFailureRecordingDelegate alloc] init];
    NSArray<RecordingVASTEventProcessor *> *processors;
    __weak RecordingProcessorVASTPlayerViewController *weakController;
    @autoreleasepool {
        // A load timeout long enough that the parser's own deadline doesn't end the chain, it fails at about 0.8s.
        RecordingProcessorVASTPlayerViewController *controller = [self playerWithLoadTimeout:5 delegate:delegate];
        weakController = controller;
        [controller loadWithVastString:[self twoWrapperChainWhoseSecondTargetStalls]];
        processors = controller.createdProcessors;
        // The app closes the ad and drops the player while the chain is still loading.
        [controller close];
    }

    // Spun in small steps: a predicate expectation only checks about once a second, later than the chain fails.
    NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:5];
    while (weakController && [deadline timeIntervalSinceNow] > 0) {
        [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.01]];
    }
    XCTAssertNil(weakController);
    NSMutableArray<NSString *> *sentWhileThePlayerWasAlive = [NSMutableArray array];
    for (RecordingVASTEventProcessor *processor in processors) {
        @synchronized (processor) {
            [sentWhileThePlayerWasAlive addObjectsFromArray:processor.sentURLs ?: @[]];
        }
    }
    XCTAssertFalse([sentWhileThePlayerWasAlive containsObject:@"https://example.com/w2/error?reason=301"],
                   @"the chain must fail after the player is gone, or this test proves nothing");

    [self waitForSentURLs:@[@"https://example.com/w1/error?reason=301", @"https://example.com/w2/error?reason=301"]
             inProcessors:processors];
    // The load was closed, not failed, so the delegate hears nothing.
    XCTAssertEqual(delegate.failureCount, 0);
}

- (void)test_parser_wrapperTargetAnswers204_returns303 {
    [self registerFailingWrapperTargetURLProtocol];
    HyBidVASTModel *model;
    HyBidVASTParserError *error = [self parserErrorForVAST:[self wrapperToFailingTarget:@"204"] model:&model];

    XCTAssertNil(model);
    XCTAssertEqual(error.vastErrorCode, HyBidVASTErrorCodeNoAdsAfterWrapper);
    XCTAssertEqualObjects(error.errorTagURLs, [self errorURLsOfWrapperCount:1]);
}

- (void)test_customMarkup_wrapperTargetTimesOut_requestFails {
    [self registerFailingWrapperTargetURLProtocol];

    HyBidAd *ad = [self adFromCustomMarkupAndWait:[self wrapperToFailingTarget:@"timeout"]];

    // The load fails instead of reporting an ad that then fails with 403 on show.
    XCTAssertNil(ad);
}

// MARK: - VMI-1861 QA: empty Wrapper target, Ad and root Error in one response

// Adds a root <Error> next to the Ad, which VAST 4.2 3.2.1 does not allow.
- (NSString *)vastWithRootError:(NSString *)vast {
    return [vast stringByReplacingOccurrencesOfString:@"</VAST>"
                                           withString:@"<Error><![CDATA[https://example.com/root/error?reason=[ERRORCODE]]]></Error></VAST>"];
}

- (void)test_parser_wrapperToEmptyBody_returns303WithTheWrapperErrorURL {
    HyBidVASTModel *model;
    HyBidVASTParserError *error = [self parserErrorForVAST:[self wrapperChainOfCount:1 toTarget:@""] model:&model];

    XCTAssertNil(model);
    XCTAssertEqual(error.vastErrorCode, HyBidVASTErrorCodeNoAdsAfterWrapper);
    XCTAssertEqualObjects(error.errorTagURLs, [self errorURLsOfWrapperCount:1]);
}

- (void)test_parser_twoWrappersToEmptyBody_returns303WithBothWrapperErrorURLs {
    HyBidVASTParserError *error = [self parserErrorForVAST:[self wrapperChainOfCount:2 toTarget:@""] model:nil];

    XCTAssertEqual(error.vastErrorCode, HyBidVASTErrorCodeNoAdsAfterWrapper);
    XCTAssertEqualObjects(error.errorTagURLs, [self errorURLsOfWrapperCount:2]);
}

- (void)test_parser_wrapperToWhitespaceOnlyBody_stillReturns100 {
    // A body that is there but is not XML stays an XML parsing error.
    HyBidVASTParserError *error = [self parserErrorForVAST:[self wrapperChainOfCount:1 toTarget:@" \n\t "] model:nil];

    XCTAssertEqual(error.vastErrorCode, HyBidVASTErrorCodeXMLParse);
    XCTAssertEqualObjects(error.errorTagURLs, [self errorURLsOfWrapperCount:1]);
}

- (void)test_parser_wrapperToInLineWithRootError_returns101WithTheWrapperErrorURL {
    NSString *target = [self vastWithRootError:[self vastInlineXMLWithSkipOffset:@"00:00:05" duration:@"00:00:30"]];
    HyBidVASTModel *model;
    HyBidVASTParserError *error = [self parserErrorForVAST:[self wrapperChainOfCount:1 toTarget:target] model:&model];

    XCTAssertNil(model);
    XCTAssertEqual(error.parserErrorType, HyBidVASTParserError_BothAdAndErrorPresentInRootResponse);
    XCTAssertEqual(error.vastErrorCode, HyBidVASTErrorCodeSchemaValidation);
    XCTAssertEqualObjects(error.errorTagURLs, [self errorURLsOfWrapperCount:1]);
}

- (void)test_parser_wrapperWithRootError_returns101WithEveryWrapperErrorURL {
    // The second Wrapper has its Wrapper Ad and a root Error, its own Wrapper Error URL is in the chain too.
    NSString *inline_ = [self vastInlineXMLWithSkipOffset:@"00:00:05" duration:@"00:00:30"];
    NSString *badWrapper = [self vastWithRootError:[[self wrapperVASTStringForInlineVAST:inline_]
                                                    stringByReplacingOccurrencesOfString:@"/wrapper/error" withString:@"/w2/error"]];
    HyBidVASTParserError *error = [self parserErrorForVAST:[self wrapperChainOfCount:1 toTarget:badWrapper] model:nil];

    XCTAssertEqual(error.vastErrorCode, HyBidVASTErrorCodeSchemaValidation);
    XCTAssertEqualObjects(error.errorTagURLs, [self errorURLsOfWrapperCount:2]);
}

- (void)test_parser_inLineWithRootErrorWithoutWrapper_returns101WithoutErrorURLs {
    NSString *vast = [self vastWithRootError:[self vastInlineXMLWithSkipOffset:@"00:00:05" duration:@"00:00:30"]];
    HyBidVASTModel *model;
    HyBidVASTParserError *error = [self parserErrorForVAST:vast model:&model];

    XCTAssertNil(model);
    XCTAssertEqual(error.vastErrorCode, HyBidVASTErrorCodeSchemaValidation);
    XCTAssertEqual(error.errorTagURLs.count, 0);
}

- (void)test_parser_topLevelWrapperWithRootError_returns101WithItsOwnErrorURL {
    // A direct response, no Wrapper before it: the Wrapper in the bad document is still told.
    NSString *vast = [self vastWithRootError:[self wrapperChainOfCount:1 toTarget:[self vastInlineXMLWithSkipOffset:@"00:00:05" duration:@"00:00:30"]]];
    HyBidVASTParserError *error = [self parserErrorForVAST:vast model:nil];

    XCTAssertEqual(error.vastErrorCode, HyBidVASTErrorCodeSchemaValidation);
    XCTAssertEqualObjects(error.errorTagURLs, [self errorURLsOfWrapperCount:1]);
}

- (void)test_parser_wrapperLimitReachedOnMalformedDocument_returns302WithEveryWrapperErrorURL {
    // The 6th Wrapper points to broken XML. It is over the limit before it is syntax-checked, the broken document adds no URL.
    HyBidVASTModel *model;
    HyBidVASTParserError *error = [self parserErrorForVAST:[self wrapperChainOfCount:6 toTarget:@"<VAST version=\"4.2\"><Ad>"] model:&model];

    XCTAssertNil(model);
    XCTAssertEqual(error.vastErrorCode, HyBidVASTErrorCodeWrapperLimitReached);
    XCTAssertEqualObjects(error.errorTagURLs, [self errorURLsOfWrapperCount:6]);
}

- (void)test_loadWithVastString_wrapperToEmptyVASTWithRootError_sends303ToRootErrorAndWrapper {
    NSObject<PNLiteVASTPlayerViewControllerDelegate> *delegate = mockProtocol(@protocol(PNLiteVASTPlayerViewControllerDelegate));
    NSString *target = @"<VAST version=\"4.2\"><Error><![CDATA[https://example.com/empty/error?reason=[ERRORCODE]]]></Error></VAST>";

    RecordingProcessorVASTPlayerViewController *controller = [self loadVASTStringAndWait:[self wrapperChainOfCount:1 toTarget:target] delegate:delegate];

    XCTAssertEqualObjects([NSSet setWithArray:controller.recordingProcessor.sentURLs],
                          ([NSSet setWithArray:@[@"https://example.com/empty/error?reason=303", @"https://example.com/w1/error?reason=303"]]));
    XCTAssertEqual(controller.recordingProcessor.sentURLs.count, 2);
    [verifyCount(delegate, times(1)) vastPlayer:controller didFailLoadingWithError:anything()];
}

- (void)test_loadWithVastString_wrapperChainWithinTheLimit_sendsNoParserErrorPixel {
    // The chain parses fine. The test video can't play here, so the player reports its own media error (401), but no
    // parser code may reach any Wrapper.
    NSObject<PNLiteVASTPlayerViewControllerDelegate> *delegate = mockProtocol(@protocol(PNLiteVASTPlayerViewControllerDelegate));
    NSString *vast = [self wrapperChainOfCount:5 toTarget:[self vastInlineXMLWithSkipOffset:@"00:00:05" duration:@"00:00:30"]];

    RecordingProcessorVASTPlayerViewController *controller = [self loadVASTStringAndWait:vast delegate:delegate];

    for (NSString *code in @[@"100", @"101", @"302", @"303"]) {
        NSPredicate *withCode = [NSPredicate predicateWithFormat:@"SELF ENDSWITH %@", [@"reason=" stringByAppendingString:code]];
        XCTAssertEqual([controller.recordingProcessor.sentURLs filteredArrayUsingPredicate:withCode].count, 0, @"%@", code);
    }
}

- (void)test_loadWithVastString_wrapperToEmptyBody_sends303ToTheWrapper {
    NSObject<PNLiteVASTPlayerViewControllerDelegate> *delegate = mockProtocol(@protocol(PNLiteVASTPlayerViewControllerDelegate));

    RecordingProcessorVASTPlayerViewController *controller = [self loadVASTStringAndWait:[self wrapperChainOfCount:1 toTarget:@""] delegate:delegate];

    XCTAssertEqualObjects(controller.recordingProcessor.sentURLs, @[@"https://example.com/w1/error?reason=303"]);
    [verifyCount(delegate, times(1)) vastPlayer:controller didFailLoadingWithError:anything()];
}

- (void)test_loadWithVastString_wrapperToInLineWithRootError_sends101ToTheWrapper {
    NSObject<PNLiteVASTPlayerViewControllerDelegate> *delegate = mockProtocol(@protocol(PNLiteVASTPlayerViewControllerDelegate));
    NSString *target = [self vastWithRootError:[self vastInlineXMLWithSkipOffset:@"00:00:05" duration:@"00:00:30"]];

    RecordingProcessorVASTPlayerViewController *controller = [self loadVASTStringAndWait:[self wrapperChainOfCount:1 toTarget:target] delegate:delegate];

    XCTAssertEqualObjects(controller.recordingProcessor.sentURLs, @[@"https://example.com/w1/error?reason=101"]);
    [verifyCount(delegate, times(1)) vastPlayer:controller didFailLoadingWithError:anything()];
}

- (void)test_loadWithVastString_wrapper_vastArrayHoldsEachDocumentOfItsVASTModelOnce {
    NSString *wrapper = [self wrapperVASTStringForInlineVAST:[self noSupportedMediaVASTStringWithErrorPath:@"inline/error"]];
    LoadFailureRecordingDelegate *delegate = [[LoadFailureRecordingDelegate alloc] init];

    RecordingProcessorVASTPlayerViewController *controller = [self loadVASTStringAndWait:wrapper delegate:delegate];

    // The parser hands the model the inline document twice; the player keeps each document once, in order.
    XCTAssertEqual(delegate.modelVastArrayOnFailure.count, 3);
    XCTAssertEqualObjects(delegate.vastArrayOnFailure, [[NSOrderedSet orderedSetWithArray:delegate.modelVastArrayOnFailure] array]);
    XCTAssertEqual(delegate.vastArrayOnFailure.count, 2);
    NSArray *expectedURLs = @[@"https://example.com/wrapper/error?reason=403", @"https://example.com/inline/error?reason=403"];
    XCTAssertEqualObjects([NSSet setWithArray:controller.recordingProcessor.sentURLs], [NSSet setWithArray:expectedURLs]);
    XCTAssertEqual(controller.recordingProcessor.sentURLs.count, 2);
}

- (void)test_loadWithVastString_afterAnotherAdWasParsed_sendsErrorOnlyToItsOwnErrorURL {
    XCTestExpectation *adAParsed = [self expectationWithDescription:@"Ad A parsed"];
    NSData *adA = [[self vastInlineXMLWithSkipOffset:@"00:00:05" duration:@"00:00:30"] dataUsingEncoding:NSUTF8StringEncoding];
    HyBidVASTParser *adAParser = [[HyBidVASTParser alloc] init];
    [adAParser parseWithData:adA completion:^(HyBidVASTModel *model, HyBidVASTParserError *error) {
        [adAParsed fulfill];
    }];
    [self waitForExpectations:@[adAParsed] timeout:5];
    LoadFailureRecordingDelegate *delegate = [[LoadFailureRecordingDelegate alloc] init];

    RecordingProcessorVASTPlayerViewController *controller = [self loadVASTStringAndWait:[self noSupportedMediaVASTStringWithErrorPath:@"adB/error"] delegate:delegate];

    XCTAssertEqual(delegate.vastArrayOnFailure.count, 1);
    XCTAssertEqualObjects(controller.recordingProcessor.sentURLs, @[@"https://example.com/adB/error?reason=403"]);
}

- (void)test_customMarkupWrapper_loadFails_sendsErrorToWrapperAndInline {
    NSString *wrapper = [self wrapperVASTStringForInlineVAST:[self noSupportedMediaVASTStringWithErrorPath:@"inline/error"]];
    HyBidAd *ad = [self adFromCustomMarkupAndWait:wrapper];
    // The ad's VAST string is only the inline document, so the wrapper lives in the ad's own parsed model.
    XCTAssertFalse([ad.vast containsString:@"<Wrapper>"]);
    XCTAssertNotNil(ad.videoAdCacheItem.vastModel);
    LoadFailureRecordingDelegate *delegate = [[LoadFailureRecordingDelegate alloc] init];
    RecordingProcessorVASTPlayerViewController *controller = [[RecordingProcessorVASTPlayerViewController alloc] initPlayerWithAdModel:ad withAdFormat:HyBidAdFormatInterstitial];
    controller.delegate = delegate;
    controller.currentState = kPNLiteVASTPlayerStateIdle;

    [controller loadWithVideoAdCacheItem:ad.videoAdCacheItem];

    XCTNSPredicateExpectation *closed = [[XCTNSPredicateExpectation alloc] initWithPredicate:[NSPredicate predicateWithFormat:@"vastString == nil"] object:controller];
    [self waitForExpectations:@[closed] timeout:5];
    // Impressions and tracking events are read from this list too.
    XCTAssertEqual(delegate.vastCachedArrayOnFailure.count, 2);
    NSArray *expectedURLs = @[@"https://example.com/wrapper/error?reason=403", @"https://example.com/inline/error?reason=403"];
    XCTAssertEqualObjects([NSSet setWithArray:controller.recordingProcessor.sentURLs], [NSSet setWithArray:expectedURLs]);
    XCTAssertEqual(controller.recordingProcessor.sentURLs.count, 2);
}

- (void)test_customMarkupWrapper_playbackFails_sendsErrorToWrapperAndInline {
    NSString *inlineVAST = [[self vastInlineXMLWithSkipOffset:@"00:00:05" duration:@"00:00:30"]
                            stringByReplacingOccurrencesOfString:@"https://example.com/error" withString:@"https://example.com/inline/error"];
    HyBidAd *ad = [self adFromCustomMarkupAndWait:[self wrapperVASTStringForInlineVAST:inlineVAST]];
    RecordingProcessorVASTPlayerViewController *controller = [[RecordingProcessorVASTPlayerViewController alloc] initPlayerWithAdModel:ad withAdFormat:HyBidAdFormatInterstitial];
    controller.videoAdCacheItem = ad.videoAdCacheItem;
    controller.closeOnFinish = YES;
    controller.currentState = kPNLiteVASTPlayerStatePlay;

    [controller handlePlaybackFailureWithError:nil];

    NSArray *expectedURLs = @[@"https://example.com/wrapper/error?reason=405", @"https://example.com/inline/error?reason=405"];
    XCTAssertEqualObjects([NSSet setWithArray:controller.recordingProcessor.sentURLs], [NSSet setWithArray:expectedURLs]);
    XCTAssertEqual(controller.recordingProcessor.sentURLs.count, 2);
}

- (void)test_customMarkupWrapper_presenterLoadsPlayerFromTheAdsOwnVASTModel {
    NSString *wrapper = [self wrapperVASTStringForInlineVAST:[self noSupportedMediaVASTStringWithErrorPath:@"inline/error"]];
    HyBidAd *ad = [self adFromCustomMarkupAndWait:wrapper];
    HyBidVASTAdPresenter *presenter = [[HyBidVASTAdPresenter alloc] initWithAd:ad];

    [presenter load];

    // The player clears its own reference when this no-media load fails, so check what the presenter handed it.
    XCTAssertNotNil(ad.videoAdCacheItem);
    XCTAssertEqual([presenter valueForKey:@"videoAdCacheItem"], ad.videoAdCacheItem);
}

- (void)test_loadAdModel_adHasItsOwnCacheItem_loadsIt {
    HyBidAd *ad = [[HyBidAd alloc] initWithData:[[HyBidAdModel alloc] init] withZoneID:[NSUUID UUID].UUIDString];
    ad.videoAdCacheItem = [[HyBidVideoAdCacheItem alloc] init];
    [[HyBidVideoAdCache sharedInstance] putVideoAdCacheItemToCache:[[HyBidVideoAdCacheItem alloc] init] withZoneID:ad.zoneID];
    LoadSourceRecordingVASTPlayerViewController *controller = [[LoadSourceRecordingVASTPlayerViewController alloc] initPlayerWithAdModel:ad withAdFormat:HyBidAdFormatInterstitial];

    HyBidVideoAdCacheItem *loaded = [controller loadAdModel];

    // The ad's own item wins over the one cached for its zone.
    XCTAssertEqual(loaded, ad.videoAdCacheItem);
    XCTAssertEqual(controller.loadedCacheItem, ad.videoAdCacheItem);
    XCTAssertFalse(controller.didLoadVastString);
}

- (void)test_loadAdModel_zoneHasCachedItem_loadsIt {
    HyBidAd *ad = [[HyBidAd alloc] initWithData:[[HyBidAdModel alloc] init] withZoneID:[NSUUID UUID].UUIDString];
    HyBidVideoAdCacheItem *zoneCacheItem = [[HyBidVideoAdCacheItem alloc] init];
    [[HyBidVideoAdCache sharedInstance] putVideoAdCacheItemToCache:zoneCacheItem withZoneID:ad.zoneID];
    LoadSourceRecordingVASTPlayerViewController *controller = [[LoadSourceRecordingVASTPlayerViewController alloc] initPlayerWithAdModel:ad withAdFormat:HyBidAdFormatInterstitial];

    HyBidVideoAdCacheItem *loaded = [controller loadAdModel];

    XCTAssertEqual(loaded, zoneCacheItem);
    XCTAssertEqual(controller.loadedCacheItem, zoneCacheItem);
    XCTAssertFalse(controller.didLoadVastString);
}

- (void)test_loadAdModel_noCacheItem_loadsTheAdsVASTString {
    NSString *vast = [self vastInlineXMLWithSkipOffset:@"00:00:05" duration:@"00:00:30"];
    HyBidAd *ad = [[HyBidAd alloc] initWithAssetGroup:15 withAdContent:vast withAdType:kHyBidAdTypeVideo];
    LoadSourceRecordingVASTPlayerViewController *controller = [[LoadSourceRecordingVASTPlayerViewController alloc] initPlayerWithAdModel:ad withAdFormat:HyBidAdFormatInterstitial];

    HyBidVideoAdCacheItem *loaded = [controller loadAdModel];

    XCTAssertNil(loaded);
    XCTAssertNil(controller.loadedCacheItem);
    XCTAssertTrue(controller.didLoadVastString);
    XCTAssertEqualObjects(controller.loadedVastString, ad.vast);
}

- (void)test_customMarkupWrapper_interstitialLoadsPlayerFromTheAdsOwnVASTModel {
    NSString *wrapper = [self wrapperVASTStringForInlineVAST:[self noSupportedMediaVASTStringWithErrorPath:@"inline/error"]];
    HyBidAd *ad = [self adFromCustomMarkupAndWait:wrapper];
    PNLiteVASTPlayerInterstitialViewController *interstitial = [[PNLiteVASTPlayerInterstitialViewController alloc] init];

    [interstitial loadFullScreenPlayerWithPresenter:nil withAd:ad withSkipOffset:nil];

    XCTAssertNotNil(ad.videoAdCacheItem);
    XCTAssertEqual([interstitial valueForKey:@"videoAdCacheItem"], ad.videoAdCacheItem);
}

- (void)test_customMarkupWrapper_rewardedLoadsPlayerFromTheAdsOwnVASTModel {
    NSString *wrapper = [self wrapperVASTStringForInlineVAST:[self noSupportedMediaVASTStringWithErrorPath:@"inline/error"]];
    HyBidAd *ad = [self adFromCustomMarkupAndWait:wrapper];
    PNLiteVASTPlayerRewardedViewController *rewarded = [[PNLiteVASTPlayerRewardedViewController alloc] init];

    [rewarded loadFullScreenPlayerWithPresenter:nil withAd:ad];

    XCTAssertNotNil(ad.videoAdCacheItem);
    XCTAssertEqual([rewarded valueForKey:@"videoAdCacheItem"], ad.videoAdCacheItem);
}

- (NSString *)playableInlineVASTWithErrorPath:(NSString *)errorPath {
    return [[self vastInlineXMLWithSkipOffset:@"00:00:05" duration:@"00:00:30"]
            stringByReplacingOccurrencesOfString:@"https://example.com/error" withString:[@"https://example.com/" stringByAppendingString:errorPath]];
}

- (void)test_loadWithVideoAdCacheItem_videoNeverGetsReady_timesOutAndSends402ToWrapperAndInline {
    HyBidAd *ad = [self adFromCustomMarkupAndWait:[self wrapperVASTStringForInlineVAST:[self playableInlineVASTWithErrorPath:@"inline/error"]]];
    StalledVideoVASTPlayerViewController *controller = [[StalledVideoVASTPlayerViewController alloc] initPlayerWithAdModel:ad withAdFormat:HyBidAdFormatInterstitial];
    controller.loadTimeout = 0.2;
    controller.currentState = kPNLiteVASTPlayerStateIdle;

    [controller loadWithVideoAdCacheItem:ad.videoAdCacheItem];

    // The timeout fails the load, which closes the player and clears vastString.
    XCTNSPredicateExpectation *closed = [[XCTNSPredicateExpectation alloc] initWithPredicate:[NSPredicate predicateWithFormat:@"vastString == nil"] object:controller];
    [self waitForExpectations:@[closed] timeout:5];
    NSArray *expectedURLs = @[@"https://example.com/wrapper/error?reason=402", @"https://example.com/inline/error?reason=402"];
    XCTAssertEqualObjects([NSSet setWithArray:controller.recordingProcessor.sentURLs], [NSSet setWithArray:expectedURLs]);
    XCTAssertEqual(controller.recordingProcessor.sentURLs.count, 2);
}

- (void)test_loadWithVideoAdCacheItem_iconDeclaredInWrapper_isUsedForContentInfo {
    NSString *wrapperCreatives = @"<Creatives><Creative><Linear><Icons>"
                                 "<Icon program=\"AdChoices\" width=\"20\" height=\"20\" xPosition=\"left\" yPosition=\"top\">"
                                 "<StaticResource creativeType=\"image/png\"><![CDATA[https://example.com/wrapper/icon.png]]></StaticResource>"
                                 "</Icon></Icons></Linear></Creative></Creatives>";
    HyBidAd *ad = [self adFromCustomMarkupAndWait:[self wrapperVASTStringForInlineVAST:[self playableInlineVASTWithErrorPath:@"inline/error"] wrapperCreatives:wrapperCreatives]];
    StalledVideoVASTPlayerViewController *controller = [[StalledVideoVASTPlayerViewController alloc] initPlayerWithAdModel:ad withAdFormat:HyBidAdFormatInterstitial];
    controller.currentState = kPNLiteVASTPlayerStateIdle;
    [controller loadWithVideoAdCacheItem:ad.videoAdCacheItem];

    [controller loadViewIfNeeded];

    XCTNSPredicateExpectation *setUp = [[XCTNSPredicateExpectation alloc] initWithPredicate:[NSPredicate predicateWithFormat:@"didSetUpContentInfo == YES"] object:controller];
    [self waitForExpectations:@[setUp] timeout:5];
    XCTAssertEqualObjects(controller.contentInfoIcon.staticResources.firstObject.content, @"https://example.com/wrapper/icon.png");
    [controller close];
}

- (void)test_loadWithVideoAdCacheItem_videoGetsReady_stopsTheLoadTimeoutWithoutSending402 {
    HyBidAd *ad = [self adFromCustomMarkupAndWait:[self wrapperVASTStringForInlineVAST:[self playableInlineVASTWithErrorPath:@"inline/error"]]];
    StalledVideoVASTPlayerViewController *controller = [[StalledVideoVASTPlayerViewController alloc] initPlayerWithAdModel:ad withAdFormat:HyBidAdFormatInterstitial];
    controller.currentState = kPNLiteVASTPlayerStateIdle;
    [controller loadWithVideoAdCacheItem:ad.videoAdCacheItem];
    XCTAssertNotNil(controller.loadTimer);

    [self sendPlayerItemStatus:AVPlayerItemStatusReadyToPlay toController:controller];

    XCTAssertNil(controller.loadTimer);
    XCTAssertEqual(controller.currentState, kPNLiteVASTPlayerStateReady);
    XCTAssertEqual(controller.recordingProcessor.sentURLs.count, 0);
    [controller close];
}

- (void)test_loadWithVideoAdCacheItem_noSupportedMediaFile_stopsTheLoadTimeoutSoNo402Follows {
    HyBidAd *ad = [self adFromCustomMarkupAndWait:[self wrapperVASTStringForInlineVAST:[self noSupportedMediaVASTStringWithErrorPath:@"inline/error"]]];
    RecordingProcessorVASTPlayerViewController *controller = [[RecordingProcessorVASTPlayerViewController alloc] initPlayerWithAdModel:ad withAdFormat:HyBidAdFormatInterstitial];
    controller.currentState = kPNLiteVASTPlayerStateIdle;

    [controller loadWithVideoAdCacheItem:ad.videoAdCacheItem];

    XCTNSPredicateExpectation *closed = [[XCTNSPredicateExpectation alloc] initWithPredicate:[NSPredicate predicateWithFormat:@"vastString == nil"] object:controller];
    [self waitForExpectations:@[closed] timeout:5];
    XCTAssertNil(controller.loadTimer);
    XCTAssertFalse([[controller.recordingProcessor.sentURLs componentsJoinedByString:@" "] containsString:@"reason=402"]);
}

// VMI-1895: a cached VAST model without an Ad has to fail the load at once, not wait for the load timeout and send 402.
- (void)assertLoadOfCacheItem:(HyBidVideoAdCacheItem *)cacheItem ad:(HyBidAd *)ad adFormat:(HyBidAdFormatForVASTPlayer)adFormat failsAtOnceWithNullAdAndNo402:(NSString *)message {
    LoadFailureRecordingDelegate *delegate = [[LoadFailureRecordingDelegate alloc] init];
    RecordingProcessorVASTPlayerViewController *controller = [[RecordingProcessorVASTPlayerViewController alloc] initPlayerWithAdModel:ad withAdFormat:adFormat];
    controller.delegate = delegate;
    controller.loadTimeout = 0.2;
    controller.currentState = kPNLiteVASTPlayerStateIdle;

    [controller loadWithVideoAdCacheItem:cacheItem];

    XCTAssertEqual(delegate.failureCount, 1, @"%@", message);
    XCTAssertEqual(delegate.error.code, HyBidErrorCodeNullAd, @"%@", message);
    XCTAssertNil(controller.loadTimer, @"%@", message);

    // Wait past the load timeout: no second failure and no 402 may follow.
    XCTestExpectation *waited = [self expectationWithDescription:@"load timeout passed"];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ [waited fulfill]; });
    [self waitForExpectations:@[waited] timeout:5];
    XCTAssertEqual(delegate.failureCount, 1, @"%@", message);
    XCTAssertFalse([[controller.recordingProcessor.sentURLs componentsJoinedByString:@" "] containsString:@"reason=402"], @"%@", message);
}

- (void)test_customMarkupEmptyVASTWithoutWrapper_requestFailsWithoutAd {
    // The markup check turns down a VAST without an Ad before parsing, so only a Wrapper chain reaches the player.
    HyBidAd *ad = [self adFromCustomMarkupAndWait:@"<VAST version=\"4.2\"></VAST>"];

    XCTAssertNil(ad);
}

// Ad responses and signal data put the parsed model in the zone cache instead of on the ad, without the markup check.
- (void)assertZoneCachedVAST:(NSString *)vast failsAtOnceWithNullAdAndNo402:(NSString *)message {
    XCTestExpectation *parsed = [self expectationWithDescription:@"parsed"];
    __block HyBidVASTModel *model;
    HyBidVASTParser *parser = [[HyBidVASTParser alloc] init];
    [parser parseWithData:[vast dataUsingEncoding:NSUTF8StringEncoding] completion:^(HyBidVASTModel *vastModel, HyBidVASTParserError *error) {
        model = vastModel;
        [parsed fulfill];
    }];
    [self waitForExpectations:@[parsed] timeout:5];
    XCTAssertNotNil(model, @"%@", message);
    XCTAssertEqual(model.ads.count, 0, @"%@", message);

    HyBidAd *ad = [[HyBidAd alloc] initWithData:[[HyBidAdModel alloc] init] withZoneID:[NSUUID UUID].UUIDString];
    HyBidVideoAdCacheItem *zoneCacheItem = [[HyBidVideoAdCacheItem alloc] init];
    zoneCacheItem.vastModel = model;
    [[HyBidVideoAdCache sharedInstance] putVideoAdCacheItemToCache:zoneCacheItem withZoneID:ad.zoneID];

    [self assertLoadOfCacheItem:[[HyBidVideoAdCache sharedInstance] retrieveVideoAdCacheItemFromCacheWithZoneID:ad.zoneID]
                             ad:ad
                       adFormat:HyBidAdFormatInterstitial
  failsAtOnceWithNullAdAndNo402:message];
}

// VMI-1914: ad responses and signal data fail with the parser error, so a Wrapper to a VAST without an Ad never reaches the zone cache.
- (void)test_parser_wrapperToEmptyVAST_failsWithNullAdAnd303ForTheWrapper {
    XCTestExpectation *parsed = [self expectationWithDescription:@"parsed"];
    NSString *vast = [self wrapperVASTStringForInlineVAST:@"<VAST version=\"4.2\"></VAST>"];

    [[[HyBidVASTParser alloc] init] parseWithData:[vast dataUsingEncoding:NSUTF8StringEncoding] completion:^(HyBidVASTModel *model, HyBidVASTParserError *error) {
        XCTAssertNil(model);
        XCTAssertEqual(error.code, HyBidErrorCodeNullAd);
        XCTAssertEqual(error.vastErrorCode, HyBidVASTErrorCodeNoAdsAfterWrapper);
        XCTAssertEqualObjects(error.errorTagURLs, @[@"https://example.com/wrapper/error?reason=[ERRORCODE]"]);
        [parsed fulfill];
    }];
    [self waitForExpectations:@[parsed] timeout:5];
}

- (void)test_loadAdModel_zoneCachedEmptyVASTWithoutWrapper_failsAtOnceWithNullAd {
    [self assertZoneCachedVAST:@"<VAST version=\"4.2\"></VAST>" failsAtOnceWithNullAdAndNo402:@"empty VAST"];
}

- (void)test_customMarkupWrapperToEmptyVASTWithError_requestFailsWithoutAd {
    // A target with a VAST level <Error> is turned down by the parser, so it never reaches the player.
    NSString *target = @"<VAST version=\"4.2\"><Error><![CDATA[https://example.com/empty/error?reason=[ERRORCODE]]]></Error></VAST>";

    HyBidAd *ad = [self adFromCustomMarkupAndWait:[self wrapperVASTStringForInlineVAST:target]];

    XCTAssertNil(ad);
}

- (NSString *)iconsXMLWithImagePath:(NSString *)imagePath {
    return [NSString stringWithFormat:@"<Icons>"
            "<Icon program=\"AdChoices\" width=\"20\" height=\"20\" xPosition=\"left\" yPosition=\"top\">"
            "<StaticResource creativeType=\"image/png\"><![CDATA[https://example.com/%@]]></StaticResource>"
            "<IconViewTracking><![CDATA[https://example.com/%@/view]]></IconViewTracking>"
            "</Icon></Icons>", imagePath, imagePath];
}

- (void)test_loadWithVideoAdCacheItem_iconsInWrapperAndInline_setsUpContentInfoOnceWithTheWrapperIcon {
    NSString *wrapperCreatives = [NSString stringWithFormat:@"<Creatives><Creative><Linear>%@</Linear></Creative></Creatives>", [self iconsXMLWithImagePath:@"wrapper/icon.png"]];
    NSString *inlineVAST = [[self playableInlineVASTWithErrorPath:@"inline/error"]
                            stringByReplacingOccurrencesOfString:@"</MediaFiles>"
                            withString:[@"</MediaFiles>" stringByAppendingString:[self iconsXMLWithImagePath:@"inline/icon.png"]]];
    HyBidAd *ad = [self adFromCustomMarkupAndWait:[self wrapperVASTStringForInlineVAST:inlineVAST wrapperCreatives:wrapperCreatives]];
    StalledVideoVASTPlayerViewController *controller = [[StalledVideoVASTPlayerViewController alloc] initPlayerWithAdModel:ad withAdFormat:HyBidAdFormatInterstitial];
    controller.currentState = kPNLiteVASTPlayerStateIdle;
    [controller loadWithVideoAdCacheItem:ad.videoAdCacheItem];

    [controller loadViewIfNeeded];

    XCTNSPredicateExpectation *setUp = [[XCTNSPredicateExpectation alloc] initWithPredicate:[NSPredicate predicateWithFormat:@"didSetUpContentInfo == YES"] object:controller];
    [self waitForExpectations:@[setUp] timeout:5];
    // Only the shown icon's view trackers may fire, so the content info is set up once, from the first document.
    XCTAssertEqual(controller.contentInfoSetupCount, 1);
    XCTAssertEqualObjects(controller.contentInfoIcon.staticResources.firstObject.content, @"https://example.com/wrapper/icon.png");
    [controller close];
}

// MARK: - Several Ads in one VAST response

// One InLine Ad whose URLs carry its name. A sequence makes it a Pod Ad, 0 a stand-alone Ad.
- (NSString *)inLineAdXMLNamed:(NSString *)name sequence:(NSUInteger)sequence mediaType:(NSString *)mediaType {
    return [NSString stringWithFormat:@"<Ad id=\"%@\"%@><InLine>"
            "<AdSystem>Test</AdSystem><AdTitle>%@</AdTitle>"
            "<Error><![CDATA[https://example.com/%@/error?reason=[ERRORCODE]]]></Error>"
            "<Impression><![CDATA[https://example.com/%@/impression]]></Impression>"
            "<Creatives><Creative><Linear><Duration>00:00:30</Duration>"
            "<TrackingEvents><Tracking event=\"start\"><![CDATA[https://example.com/%@/start]]></Tracking></TrackingEvents>"
            "<VideoClicks><ClickThrough><![CDATA[https://example.com/%@/landing]]></ClickThrough>"
            "<ClickTracking><![CDATA[https://example.com/%@/click]]></ClickTracking></VideoClicks>"
            "<MediaFiles><MediaFile delivery=\"progressive\" type=\"%@\" width=\"640\" height=\"480\"><![CDATA[https://example.com/%@/video.mp4]]></MediaFile></MediaFiles>"
            "</Linear></Creative></Creatives></InLine></Ad>",
            name, sequence > 0 ? [NSString stringWithFormat:@" sequence=\"%lu\"", (unsigned long)sequence] : @"",
            name, name, name, name, name, name, mediaType, name];
}

- (NSString *)wrapperAdXMLNamed:(NSString *)name sequence:(NSUInteger)sequence tagURI:(NSString *)tagURI {
    return [NSString stringWithFormat:@"<Ad id=\"%@\"%@><Wrapper>"
            "<AdSystem>Test</AdSystem><VASTAdTagURI><![CDATA[%@]]></VASTAdTagURI>"
            "<Error><![CDATA[https://example.com/%@/error?reason=[ERRORCODE]]]></Error>"
            "<Impression><![CDATA[https://example.com/%@/impression]]></Impression>"
            "</Wrapper></Ad>",
            name, sequence > 0 ? [NSString stringWithFormat:@" sequence=\"%lu\"", (unsigned long)sequence] : @"", tagURI, name, name];
}

- (NSString *)VASTStringWithAds:(NSArray<NSString *> *)ads {
    return [self VASTStringWithVersion:@"3.0" ads:ads];
}

- (NSString *)VASTStringWithVersion:(NSString *)version ads:(NSArray<NSString *> *)ads {
    return [NSString stringWithFormat:@"<VAST version=\"%@\">%@</VAST>", version, [ads componentsJoinedByString:@""]];
}

- (NSString *)playedAdIDOfVASTStringWithAds:(NSArray<NSString *> *)ads {
    return [[HyBidVASTAd playedAdFromVASTDocument:[[self VASTStringWithAds:ads] dataUsingEncoding:NSUTF8StringEncoding]] id];
}

// Loads the response the way a markup ad reaches the player: request, cached VAST model, then the player.
- (StalledVideoVASTPlayerViewController *)controllerLoadedFromMarkup:(NSString *)markup {
    return [self controllerLoadedFromMarkup:markup adFormat:HyBidAdFormatInterstitial];
}

- (StalledVideoVASTPlayerViewController *)controllerLoadedFromMarkup:(NSString *)markup adFormat:(HyBidAdFormatForVASTPlayer)adFormat {
    HyBidAd *ad = [self adFromCustomMarkupAndWait:markup];
    StalledVideoVASTPlayerViewController *controller = [[StalledVideoVASTPlayerViewController alloc] initPlayerWithAdModel:ad withAdFormat:adFormat];
    controller.currentState = kPNLiteVASTPlayerStateIdle;
    [controller loadWithVideoAdCacheItem:ad.videoAdCacheItem];
    return controller;
}

// Loads the markup and starts playback, so the played Ad sends its impression.
- (StalledVideoVASTPlayerViewController *)controllerPlayingMarkup:(NSString *)markup adFormat:(HyBidAdFormatForVASTPlayer)adFormat {
    StalledVideoVASTPlayerViewController *controller = [self controllerLoadedFromMarkup:markup adFormat:adFormat];
    controller.shown = YES;
    controller.currentState = kPNLiteVASTPlayerStateReady;
    [controller setState:kPNLiteVASTPlayerStatePlay];
    return controller;
}

- (void)test_playedAd_podAdsInSequence_unplayablePodAdReplacedByStandAloneAd_thenTheFirstWrapper_thenTheFirstAd {
    NSString *mp4 = @"video/mp4";
    NSString *vpaid = @"application/javascript";

    XCTAssertEqualObjects(([self playedAdIDOfVASTStringWithAds:@[[self inLineAdXMLNamed:@"S1" sequence:0 mediaType:mp4],
                                                                 [self inLineAdXMLNamed:@"P3" sequence:3 mediaType:mp4],
                                                                 [self inLineAdXMLNamed:@"P1" sequence:1 mediaType:mp4]]]), @"P1");
    XCTAssertEqualObjects(([self playedAdIDOfVASTStringWithAds:@[[self inLineAdXMLNamed:@"S1" sequence:0 mediaType:mp4],
                                                                 [self inLineAdXMLNamed:@"P3" sequence:3 mediaType:mp4],
                                                                 [self inLineAdXMLNamed:@"P1" sequence:1 mediaType:vpaid]]]), @"S1");
    XCTAssertEqualObjects(([self playedAdIDOfVASTStringWithAds:@[[self inLineAdXMLNamed:@"P1" sequence:1 mediaType:vpaid],
                                                                 [self inLineAdXMLNamed:@"S1" sequence:0 mediaType:vpaid],
                                                                 [self inLineAdXMLNamed:@"S2" sequence:0 mediaType:mp4]]]), @"S2");
    XCTAssertEqualObjects(([self playedAdIDOfVASTStringWithAds:@[[self inLineAdXMLNamed:@"S1" sequence:0 mediaType:vpaid],
                                                                 [self wrapperAdXMLNamed:@"W2" sequence:0 tagURI:@"https://example.com/W2/vast.xml"],
                                                                 [self wrapperAdXMLNamed:@"W3" sequence:0 tagURI:@"https://example.com/W3/vast.xml"]]]), @"W2");
    XCTAssertEqualObjects(([self playedAdIDOfVASTStringWithAds:@[[self inLineAdXMLNamed:@"S1" sequence:0 mediaType:vpaid],
                                                                 [self inLineAdXMLNamed:@"P2" sequence:2 mediaType:vpaid]]]), @"P2");
    // A Pod Ad that can't be played is replaced by a stand-alone Ad, even a Wrapper, before the next Pod Ad.
    XCTAssertEqualObjects(([self playedAdIDOfVASTStringWithAds:@[[self inLineAdXMLNamed:@"M1" sequence:1 mediaType:vpaid],
                                                                 [self inLineAdXMLNamed:@"M2" sequence:2 mediaType:mp4],
                                                                 [self inLineAdXMLNamed:@"M3" sequence:0 mediaType:mp4]]]), @"M3");
    XCTAssertEqualObjects(([self playedAdIDOfVASTStringWithAds:@[[self inLineAdXMLNamed:@"K1" sequence:1 mediaType:vpaid],
                                                                 [self inLineAdXMLNamed:@"K2" sequence:2 mediaType:mp4],
                                                                 [self wrapperAdXMLNamed:@"K3" sequence:0 tagURI:@"https://example.com/K3/vast.xml"]]]), @"K3");
    // Without a stand-alone Ad the next Pod Ad is played.
    XCTAssertEqualObjects(([self playedAdIDOfVASTStringWithAds:@[[self inLineAdXMLNamed:@"J1" sequence:1 mediaType:vpaid],
                                                                 [self inLineAdXMLNamed:@"J2" sequence:2 mediaType:mp4]]]), @"J2");
    // A Pod Wrapper keeps its place in the sequence, ahead of a playable InLine that comes later in the Pod.
    XCTAssertEqualObjects(([self playedAdIDOfVASTStringWithAds:@[[self wrapperAdXMLNamed:@"W1" sequence:1 tagURI:@"https://example.com/W1/vast.xml"],
                                                                 [self inLineAdXMLNamed:@"I2" sequence:2 mediaType:mp4]]]), @"W1");
    XCTAssertEqualObjects(([self playedAdIDOfVASTStringWithAds:@[[self inLineAdXMLNamed:@"I2" sequence:2 mediaType:mp4],
                                                                 [self wrapperAdXMLNamed:@"W1" sequence:1 tagURI:@"https://example.com/W1/vast.xml"],
                                                                 [self inLineAdXMLNamed:@"S1" sequence:0 mediaType:mp4]]]), @"W1");
    // Stand-alone Ads are the fallback when no Pod Ad can be played.
    XCTAssertEqualObjects(([self playedAdIDOfVASTStringWithAds:@[[self inLineAdXMLNamed:@"N1" sequence:1 mediaType:vpaid],
                                                                 [self inLineAdXMLNamed:@"N2" sequence:2 mediaType:vpaid],
                                                                 [self inLineAdXMLNamed:@"S3" sequence:0 mediaType:mp4]]]), @"S3");
}

- (void)verifyNoAdPlayableSendsErrorOnlyToTheFirstAdAsPod:(BOOL)asPod {
    NSString *vpaid = @"application/javascript";
    StalledVideoVASTPlayerViewController *controller = [self controllerLoadedFromMarkup:[self VASTStringWithAds:@[[self inLineAdXMLNamed:@"P1" sequence:asPod ? 1 : 0 mediaType:vpaid],
                                                                                                                   [self inLineAdXMLNamed:@"P2" sequence:asPod ? 2 : 0 mediaType:vpaid]]]];

    XCTNSPredicateExpectation *closed = [[XCTNSPredicateExpectation alloc] initWithPredicate:[NSPredicate predicateWithFormat:@"vastString == nil"] object:controller];
    [self waitForExpectations:@[closed] timeout:5];
    XCTAssertEqualObjects(controller.recordingProcessor.sentURLs, @[@"https://example.com/P1/error?reason=403"]);
}

- (void)test_adPodNoAdPlayable_sendsErrorOnlyToTheFirstAd {
    [self verifyNoAdPlayableSendsErrorOnlyToTheFirstAdAsPod:YES];
}

- (void)test_standAloneAdsNoAdPlayable_sendsErrorOnlyToTheFirstAd {
    [self verifyNoAdPlayableSendsErrorOnlyToTheFirstAdAsPod:NO];
}

- (void)test_adPodPlaybackStarts_sendsOnlyTheFirstAdsImpressionAndTracksOnlyItsEvents {
    StalledVideoVASTPlayerViewController *controller = [self controllerPlayingMarkup:[self VASTStringWithAds:@[[self inLineAdXMLNamed:@"P1" sequence:1 mediaType:@"video/mp4"],
                                                                                                              [self inLineAdXMLNamed:@"P2" sequence:2 mediaType:@"video/mp4"]]]
                                                                            adFormat:HyBidAdFormatInterstitial];

    XCTAssertEqualObjects(controller.recordingProcessor.sentURLs, @[@"https://example.com/P1/impression"]);
    // The quartile and start trackers the player hands its event processor.
    XCTAssertEqualObjects(controller.events[@"start"], @[@"https://example.com/P1/start"]);
    [controller close];
}

- (void)test_adPodListedOutOfSequence_playsAndTracksTheSequenceOneAd {
    StalledVideoVASTPlayerViewController *controller = [self controllerPlayingMarkup:[self VASTStringWithAds:@[[self inLineAdXMLNamed:@"R2" sequence:2 mediaType:@"video/mp4"],
                                                                                                              [self inLineAdXMLNamed:@"R1" sequence:1 mediaType:@"video/mp4"]]]
                                                                            adFormat:HyBidAdFormatInterstitial];
    NSDictionary *click = [controller gettingTrackingAndThroughClickURL];

    XCTAssertEqualObjects(controller.videoURL.absoluteString, @"https://example.com/R1/video.mp4");
    XCTAssertEqualObjects(controller.recordingProcessor.sentURLs, @[@"https://example.com/R1/impression"]);
    XCTAssertEqualObjects(controller.events[@"start"], @[@"https://example.com/R1/start"]);
    XCTAssertEqualObjects(click[@"trackingClickURLs"], @[@"https://example.com/R1/click"]);
    XCTAssertEqualObjects(click[@"throughClickURL"], @"https://example.com/R1/landing");
    [controller close];
}

- (void)test_adPodFirstAdUnplayable_playsAndTracksTheStandAloneAd_sendsNoSupportedMediaFileOnlyToTheFirstAd {
    StalledVideoVASTPlayerViewController *controller = [self controllerPlayingMarkup:[self VASTStringWithAds:@[[self inLineAdXMLNamed:@"P1" sequence:1 mediaType:@"application/javascript"],
                                                                                                              [self inLineAdXMLNamed:@"P2" sequence:2 mediaType:@"video/mp4"],
                                                                                                              [self inLineAdXMLNamed:@"S1" sequence:0 mediaType:@"video/mp4"]]]
                                                                            adFormat:HyBidAdFormatInterstitial];

    XCTAssertEqualObjects(controller.videoURL.absoluteString, @"https://example.com/S1/video.mp4");
    XCTAssertEqualObjects(controller.recordingProcessor.sentURLs, (@[@"https://example.com/P1/error?reason=403", @"https://example.com/S1/impression"]));
    XCTAssertEqualObjects(controller.events[@"start"], @[@"https://example.com/S1/start"]);
    [controller close];
}

- (void)verifyStandAloneAdsFirstAdUnplayablePlaysTheNextAdForAdFormat:(HyBidAdFormatForVASTPlayer)adFormat {
    StalledVideoVASTPlayerViewController *controller = [self controllerPlayingMarkup:[self VASTStringWithAds:@[[self inLineAdXMLNamed:@"V1" sequence:0 mediaType:@"application/javascript"],
                                                                                                              [self inLineAdXMLNamed:@"V2" sequence:0 mediaType:@"video/mp4"]]]
                                                                            adFormat:adFormat];

    XCTAssertEqualObjects(controller.videoURL.absoluteString, @"https://example.com/V2/video.mp4");
    XCTAssertEqualObjects(controller.recordingProcessor.sentURLs, (@[@"https://example.com/V1/error?reason=403", @"https://example.com/V2/impression"]));
    [controller close];
}

- (void)test_standAloneAdsFirstAdUnplayable_playsTheNextAd_sendsNoSupportedMediaFileToTheFirstAd {
    [self verifyStandAloneAdsFirstAdUnplayablePlaysTheNextAdForAdFormat:HyBidAdFormatInterstitial];
}

- (void)test_rewarded_standAloneAdsFirstAdUnplayable_playsTheNextAd_sendsNoSupportedMediaFileToTheFirstAd {
    [self verifyStandAloneAdsFirstAdUnplayablePlaysTheNextAdForAdFormat:HyBidAdFormatRewarded];
}

- (void)test_wrapperAdNextToPlayableInLineAd_playsTheInLineAdWithoutFetchingTheWrapper {
    // A failed fetch keeps the first document, so only the recorded requests show the Wrapper wasn't followed.
    [self registerWrappedVASTURLProtocol];
    StalledVideoVASTPlayerViewController *controller = [self controllerPlayingMarkup:[self VASTStringWithAds:@[[self wrapperAdXMLNamed:@"Wb" sequence:0 tagURI:@"https://wrapped.vmi1893.test/Wb"],
                                                                                                              [self inLineAdXMLNamed:@"Xb" sequence:0 mediaType:@"video/mp4"]]]
                                                                            adFormat:HyBidAdFormatInterstitial];

    XCTAssertEqualObjects(WrappedVASTURLProtocol.requestedURLs, @[]);
    XCTAssertEqualObjects(controller.videoURL.absoluteString, @"https://example.com/Xb/video.mp4");
    XCTAssertEqualObjects(controller.recordingProcessor.sentURLs, @[@"https://example.com/Xb/impression"]);
    [controller close];
}

- (void)test_loadWithVastString_standAloneAdsFirstAdUnplayable_playsTheNextAd_sendsNoSupportedMediaFileToTheFirstAd {
    StalledVideoVASTPlayerViewController *controller = [[StalledVideoVASTPlayerViewController alloc] initPlayerWithAdModel:[self adWithRemoteConfigs:@{} hasEndCard:NO]
                                                                                                             withAdFormat:HyBidAdFormatInterstitial];
    controller.currentState = kPNLiteVASTPlayerStateIdle;

    [controller loadWithVastString:[self VASTStringWithAds:@[[self inLineAdXMLNamed:@"L1" sequence:0 mediaType:@"application/javascript"],
                                                             [self inLineAdXMLNamed:@"L2" sequence:0 mediaType:@"video/mp4"]]]];

    XCTNSPredicateExpectation *loaded = [[XCTNSPredicateExpectation alloc] initWithPredicate:[NSPredicate predicateWithFormat:@"videoURL != nil"] object:controller];
    [self waitForExpectations:@[loaded] timeout:5];
    XCTAssertEqualObjects(controller.videoURL.absoluteString, @"https://example.com/L2/video.mp4");
    XCTAssertEqualObjects(controller.events[@"start"], @[@"https://example.com/L2/start"]);
    XCTAssertEqualObjects(controller.recordingProcessor.sentURLs, @[@"https://example.com/L1/error?reason=403"]);
    [controller close];
}

- (void)test_parser_inLineAdUnplayable_followsTheWrapperAdNextToIt {
    NSString *wrappedVASTPath = [[NSBundle bundleForClass:[self class]] pathForResource:@"vast_linear" ofType:@"xml"];
    NSString *vast = [self VASTStringWithAds:@[[self inLineAdXMLNamed:@"X1" sequence:0 mediaType:@"application/javascript"],
                                               [self wrapperAdXMLNamed:@"W2" sequence:0 tagURI:[NSURL fileURLWithPath:wrappedVASTPath].absoluteString]]];
    HyBidVASTParser *parser = [[HyBidVASTParser alloc] init];
    XCTestExpectation *parsed = [self expectationWithDescription:@"parsed"];

    [parser parseWithData:[vast dataUsingEncoding:NSUTF8StringEncoding] completion:^(HyBidVASTModel *model, HyBidVASTParserError *error) {
        XCTAssertEqual(error.parserErrorType, HyBidVASTParserError_None);
        XCTAssertEqualObjects([[model playedAd] id], @"7b5a8e2b-f951-459f-8e82-fd1f187b6290");
        XCTAssertEqual([[NSOrderedSet orderedSetWithArray:model.vastArray] count], 2);
        [parsed fulfill];
    }];
    [self waitForExpectations:@[parsed] timeout:5];
}

- (void)registerWrappedVASTURLProtocol {
    WrappedVASTURLProtocol.requestedURLs = [NSMutableArray array];
    [self answerWrapperTargetsWithURLProtocol:[WrappedVASTURLProtocol class]];
}

- (void)test_parser_wrapperURIWithNumericCharacterReferences_requestsTheDecodedURI {
    NSString *vast = [self VASTStringWithAds:@[[self inLineAdXMLNamed:@"X1" sequence:0 mediaType:@"application/javascript"],
                                               @"<Ad id=\"W2\"><Wrapper><AdSystem>Test</AdSystem>"
                                               "<VASTAdTagURI>https://wrapped.vmi1893.test/vast?a=1&#38;b=2&#x26;c=3</VASTAdTagURI>"
                                               "</Wrapper></Ad>"]];
    [self registerWrappedVASTURLProtocol];
    HyBidVASTParser *parser = [[HyBidVASTParser alloc] init];
    XCTestExpectation *parsed = [self expectationWithDescription:@"parsed"];

    [parser parseWithData:[vast dataUsingEncoding:NSUTF8StringEncoding] completion:^(HyBidVASTModel *model, HyBidVASTParserError *error) {
        XCTAssertEqual(error.parserErrorType, HyBidVASTParserError_None);
        XCTAssertEqualObjects([[model playedAd] id], @"7b5a8e2b-f951-459f-8e82-fd1f187b6290");
        [parsed fulfill];
    }];
    [self waitForExpectations:@[parsed] timeout:5];

    XCTAssertEqualObjects(WrappedVASTURLProtocol.requestedURLs, @[@"https://wrapped.vmi1893.test/vast?a=1&b=2&c=3"]);
}

- (void)test_parser_adElementNamesInAnotherCase_followsThePlayedWrapper {
    // XML names are case-sensitive, the VAST models are not: <ad> is still the first Ad the trackers use.
    NSString *vast = [self VASTStringWithAds:@[@"<ad id=\"W1\"><Wrapper><AdSystem>Test</AdSystem><VASTAdTagURI>https://wrapped.vmi1893.test/W1</VASTAdTagURI></Wrapper></ad>",
                                               @"<Ad id=\"W2\"><Wrapper><AdSystem>Test</AdSystem><VASTAdTagURI>https://wrapped.vmi1893.test/W2</VASTAdTagURI></Wrapper></Ad>"]];
    [self registerWrappedVASTURLProtocol];
    HyBidVASTParser *parser = [[HyBidVASTParser alloc] init];
    XCTestExpectation *parsed = [self expectationWithDescription:@"parsed"];

    [parser parseWithData:[vast dataUsingEncoding:NSUTF8StringEncoding] completion:^(HyBidVASTModel *model, HyBidVASTParserError *error) {
        XCTAssertEqual(error.parserErrorType, HyBidVASTParserError_None);
        [parsed fulfill];
    }];
    [self waitForExpectations:@[parsed] timeout:5];

    XCTAssertEqualObjects([[HyBidVASTAd playedAdFromVASTDocument:[vast dataUsingEncoding:NSUTF8StringEncoding]] id], @"W1");
    XCTAssertEqualObjects(WrappedVASTURLProtocol.requestedURLs, @[@"https://wrapped.vmi1893.test/W1"]);
}

- (void)verifyParserFollowsWrapperAt:(NSString *)expectedURL inVASTString:(NSString *)vast {
    [self registerWrappedVASTURLProtocol];
    HyBidVASTParser *parser = [[HyBidVASTParser alloc] init];
    XCTestExpectation *parsed = [self expectationWithDescription:@"parsed"];

    [parser parseWithData:[vast dataUsingEncoding:NSUTF8StringEncoding] completion:^(HyBidVASTModel *model, HyBidVASTParserError *error) {
        XCTAssertEqual(error.parserErrorType, HyBidVASTParserError_None);
        [parsed fulfill];
    }];
    [self waitForExpectations:@[parsed] timeout:5];

    XCTAssertEqualObjects(WrappedVASTURLProtocol.requestedURLs, @[expectedURL]);
}

- (void)test_parser_podWrappersListedOutOfSequence_followsTheSequenceOneWrapper {
    // The played Wrapper is second in the response but first in the rule, so the XPath has to use its response position.
    [self verifyParserFollowsWrapperAt:@"https://wrapped.vmi1893.test/W1"
                          inVASTString:[self VASTStringWithAds:@[[self wrapperAdXMLNamed:@"W2" sequence:2 tagURI:@"https://wrapped.vmi1893.test/W2"],
                                                                 [self wrapperAdXMLNamed:@"W1" sequence:1 tagURI:@"https://wrapped.vmi1893.test/W1"]]]];
}

- (void)test_parser_podWrapperBeforePlayableInLine_followsTheWrapper {
    [self verifyParserFollowsWrapperAt:@"https://wrapped.vmi1893.test/PW1"
                          inVASTString:[self VASTStringWithAds:@[[self wrapperAdXMLNamed:@"PW1" sequence:1 tagURI:@"https://wrapped.vmi1893.test/PW1"],
                                                                 [self inLineAdXMLNamed:@"PI2" sequence:2 mediaType:@"video/mp4"]]]];
}

- (void)test_parser_elementNamesFollowedByANewlineOrTab_followsTheWrapper {
    [self verifyParserFollowsWrapperAt:@"https://wrapped.vmi1893.test/W1"
                          inVASTString:@"<VAST\nversion=\"3.0\"><Ad\n id=\"W1\"><Wrapper\tfollowAdditionalWrappers=\"true\">"
                                       "<AdSystem>Test</AdSystem><VASTAdTagURI>https://wrapped.vmi1893.test/W1</VASTAdTagURI>"
                                       "</Wrapper></Ad></VAST>"];
}

- (void)test_standAloneAdsFirstAdMediaFileHasNoURL_playsTheNextAd_sendsNoSupportedMediaFileToTheFirstAd {
    NSString *noURLAd = [[self inLineAdXMLNamed:@"E1" sequence:0 mediaType:@"video/mp4"] stringByReplacingOccurrencesOfString:@"https://example.com/E1/video.mp4" withString:@""];
    StalledVideoVASTPlayerViewController *controller = [self controllerPlayingMarkup:[self VASTStringWithAds:@[noURLAd, [self inLineAdXMLNamed:@"E2" sequence:0 mediaType:@"video/mp4"]]]
                                                                            adFormat:HyBidAdFormatInterstitial];

    XCTAssertEqualObjects(controller.videoURL.absoluteString, @"https://example.com/E2/video.mp4");
    XCTAssertEqualObjects(controller.recordingProcessor.sentURLs, (@[@"https://example.com/E1/error?reason=403", @"https://example.com/E2/impression"]));
    [controller close];
}

- (void)test_wrapperNextToUnplayableInLine_playbackFails_sendsErrorOnlyToTheWrapperAndItsInLine {
    NSString *wrappedInLine = [self VASTStringWithAds:@[[self inLineAdXMLNamed:@"I2" sequence:0 mediaType:@"video/mp4"]]];
    HyBidAd *ad = [self adFromCustomMarkupAndWait:[self VASTStringWithAds:@[[self inLineAdXMLNamed:@"F1" sequence:0 mediaType:@"application/javascript"],
                                                                            [self wrapperAdXMLNamed:@"F2" sequence:0 tagURI:[self fileURLStringForVAST:wrappedInLine]]]]];
    RecordingProcessorVASTPlayerViewController *controller = [[RecordingProcessorVASTPlayerViewController alloc] initPlayerWithAdModel:ad withAdFormat:HyBidAdFormatInterstitial];
    controller.videoAdCacheItem = ad.videoAdCacheItem;
    controller.closeOnFinish = YES;
    controller.currentState = kPNLiteVASTPlayerStatePlay;

    [controller handlePlaybackFailureWithError:nil];

    NSArray *expectedURLs = @[@"https://example.com/F2/error?reason=405", @"https://example.com/I2/error?reason=405"];
    XCTAssertEqualObjects([NSSet setWithArray:controller.recordingProcessor.sentURLs], [NSSet setWithArray:expectedURLs]);
    XCTAssertEqual(controller.recordingProcessor.sentURLs.count, 2);
}

- (void)test_singleAdMediaFileWithoutURLClosestToTheScreen_playsTheMediaFileWithAURL {
    // Screen sized, so the picker would take it over the 640x480 file if a file without a URL still counted.
    CGSize screen = [[UIScreen mainScreen] bounds].size;
    NSString *noURLFile = [NSString stringWithFormat:@"<MediaFile delivery=\"progressive\" type=\"video/mp4\" width=\"%d\" height=\"%d\"></MediaFile>", (int)screen.width, (int)screen.height];
    NSString *ad = [[self inLineAdXMLNamed:@"G1" sequence:0 mediaType:@"video/mp4"] stringByReplacingOccurrencesOfString:@"<MediaFiles>" withString:[@"<MediaFiles>" stringByAppendingString:noURLFile]];
    StalledVideoVASTPlayerViewController *controller = [self controllerPlayingMarkup:[self VASTStringWithAds:@[ad]] adFormat:HyBidAdFormatInterstitial];

    XCTAssertEqualObjects(controller.videoURL.absoluteString, @"https://example.com/G1/video.mp4");
    XCTAssertEqualObjects(controller.recordingProcessor.sentURLs, @[@"https://example.com/G1/impression"]);
    [controller close];
}

- (void)test_standAloneAds_clickUsesOnlyTheFirstAdsClickTrackingAndClickThrough {
    StalledVideoVASTPlayerViewController *controller = [self controllerLoadedFromMarkup:[self VASTStringWithAds:@[[self inLineAdXMLNamed:@"P1" sequence:0 mediaType:@"video/mp4"],
                                                                                                                   [self inLineAdXMLNamed:@"P2" sequence:0 mediaType:@"video/mp4"]]]];

    NSDictionary *result = [controller gettingTrackingAndThroughClickURL];

    XCTAssertEqualObjects(result[@"trackingClickURLs"], @[@"https://example.com/P1/click"]);
    XCTAssertEqualObjects(result[@"throughClickURL"], @"https://example.com/P1/landing");
    [controller close];
}

// MARK: - App screen over the fullscreen ad (VMI-1946)

- (EventTypeRecordingVASTPlayerViewController *)playingInterstitialControllerForCover {
    HyBidAd *ad = [self adWithRemoteConfigs:@{} hasEndCard:NO];
    EventTypeRecordingVASTPlayerViewController *controller = [[EventTypeRecordingVASTPlayerViewController alloc] initPlayerWithAdModel:ad withAdFormat:HyBidAdFormatInterstitial];
    controller.vastEventProcessor = [controller createVASTEventProcessor];
    controller.shown = YES;
    controller.currentState = kPNLiteVASTPlayerStatePlay;
    [controller setValue:@YES forKey:@"hasFiredStartEvent"];
    [[HyBidInterruptionHandler shared] activateContext:HyBidAdContextVastPlayer with:controller];
    [self addTeardownBlock:^{
        [[HyBidInterruptionHandler shared] deactivateContext:HyBidAdContextVastPlayer];
        [HyBidInterruptionHandler shared].overlappingElementDelegate = nil;
    }];
    return controller;
}

- (FocusCountingInterruptionDelegate *)overlayFocusSpy {
    FocusCountingInterruptionDelegate *overlay = [[FocusCountingInterruptionDelegate alloc] init];
    [HyBidInterruptionHandler shared].overlappingElementDelegate = overlay;
    return overlay;
}

// UIKit's default style, a sheet on the iOS versions we support: the host gets no appearance calls for it
- (UIViewController *)appScreen {
    return [[UIViewController alloc] init];
}

- (UIViewController *)fullScreenAppScreen {
    UIViewController *screen = [[UIViewController alloc] init];
    screen.modalPresentationStyle = UIModalPresentationFullScreen;
    return screen;
}

- (void)pumpMainRunLoopFor:(NSTimeInterval)seconds {
    [[NSRunLoop mainRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:seconds]];
}

// Runs the player's look for a self-dismissed screen now, not on its 0.25 s timer, so a slow run can't miss the tick
- (void)fireAppScreenWatchOfController:(PNLiteVASTPlayerViewController *)controller {
    NSTimer *watch = [controller valueForKey:@"appScreenWatchTimer"];
    XCTAssertNotNil(watch, @"The covered ad watches for the screen to go");
    [watch fire];
}

// A sheet, an alert or an over-fullscreen screen: only presentViewController: tells the ad about it
- (void)test_appScreenPresentedOnHost_pausesWithoutClosing {
    EventTypeRecordingVASTPlayerViewController *controller = [self playingInterstitialControllerForCover];
    FocusCountingInterruptionDelegate *overlay = [self overlayFocusSpy];
    CoverTestHostViewController *host = [[CoverTestHostViewController alloc] init];
    host.stubbedPresentedViewController = [self appScreen];

    [controller hostViewController:host didAskToPresentViewController:host.stubbedPresentedViewController];

    XCTAssertEqual(controller.currentState, kPNLiteVASTPlayerStatePause);
    XCTAssertEqualObjects(controller.trackedTypes, @[HyBidVASTAdTrackingEventType_pause], @"A covered ad pauses, it doesn't send close or closeLinear");
    XCTAssertEqual(overlay.adHasNoFocusCount, 1, @"The SKOverlay hides while the app screen covers the ad");
    [controller close];
}

// UIKit tells the host nothing when a sheet dismisses itself, so the player looks for it
- (void)test_appScreenDismissedWithoutHostAppearing_resumesOnceItIsGone {
    EventTypeRecordingVASTPlayerViewController *controller = [self playingInterstitialControllerForCover];
    FocusCountingInterruptionDelegate *overlay = [self overlayFocusSpy];
    CoverTestHostViewController *host = [[CoverTestHostViewController alloc] init];
    host.stubbedPresentedViewController = [self appScreen];
    [controller hostViewController:host didAskToPresentViewController:host.stubbedPresentedViewController];

    [self fireAppScreenWatchOfController:controller];
    XCTAssertEqual(controller.currentState, kPNLiteVASTPlayerStatePause, @"Still covered");

    host.stubbedPresentedViewController = nil;
    [self fireAppScreenWatchOfController:controller];

    XCTAssertEqual(controller.currentState, kPNLiteVASTPlayerStatePlay);
    XCTAssertEqual(overlay.adHasFocusCount, 1);
    XCTAssertEqualObjects(controller.trackedTypes, (@[HyBidVASTAdTrackingEventType_pause, HyBidVASTAdTrackingEventType_resume]));
    [controller close];
}

// The player's view sits in the host, so a fullscreen screen over the host makes the player disappear too
- (void)test_playerDisappearsUnderAppScreen_staysShownAndResumes {
    EventTypeRecordingVASTPlayerViewController *controller = [self playingInterstitialControllerForCover];
    [self overlayFocusSpy];
    CoverTestHostViewController *host = [[CoverTestHostViewController alloc] init];
    host.stubbedPresentedViewController = [self appScreen];
    [controller hostViewController:host didAskToPresentViewController:host.stubbedPresentedViewController];

    [controller viewDidDisappear:NO];
    [controller hostViewControllerDidDisappear:host];
    XCTAssertTrue(controller.shown, @"Covered is still shown, else it can't resume");

    host.stubbedPresentedViewController = nil;
    [controller hostViewControllerDidAppear:host];
    XCTAssertEqual(controller.currentState, kPNLiteVASTPlayerStatePlay);
    [controller close];
}

// The player can disappear before the host finds the screen over it: the ad still pauses under the screen and resumes after it
- (void)test_playerDisappearsBeforeTheHostFindsTheAppScreen_stillPausesAndResumes {
    EventTypeRecordingVASTPlayerViewController *controller = [self playingInterstitialControllerForCover];
    [self overlayFocusSpy];
    CoverTestHostViewController *host = [[CoverTestHostViewController alloc] init];
    host.stubbedPresentedViewController = [self fullScreenAppScreen];

    [controller viewDidDisappear:NO];
    [controller hostViewControllerDidDisappear:host];

    XCTAssertEqual(controller.currentState, kPNLiteVASTPlayerStatePause);
    XCTAssertTrue(controller.shown);
    host.stubbedPresentedViewController = nil;
    [controller hostViewControllerDidAppear:host];
    XCTAssertEqual(controller.currentState, kPNLiteVASTPlayerStatePlay);
    [controller close];
}

// A call or Siri ending while the app's screen is still over the ad must not resume it under that screen
- (void)test_audioInterruptionEndingWhileCovered_doesNotResumeUnderTheAppScreen {
    EventTypeRecordingVASTPlayerViewController *controller = [self playingInterstitialControllerForCover];
    [self overlayFocusSpy];
    [NSNotificationCenter.defaultCenter addObserver:controller selector:NSSelectorFromString(@"handleAudioSessionInterruption:") name:AVAudioSessionInterruptionNotification object:nil];
    CoverTestHostViewController *host = [[CoverTestHostViewController alloc] init];
    host.stubbedPresentedViewController = [self appScreen];
    [controller hostViewController:host didAskToPresentViewController:host.stubbedPresentedViewController];

    [NSNotificationCenter.defaultCenter postNotificationName:AVAudioSessionInterruptionNotification object:nil userInfo:@{AVAudioSessionInterruptionTypeKey: @(AVAudioSessionInterruptionTypeBegan)}];
    [NSNotificationCenter.defaultCenter postNotificationName:AVAudioSessionInterruptionNotification object:nil userInfo:@{AVAudioSessionInterruptionTypeKey: @(AVAudioSessionInterruptionTypeEnded)}];

    XCTAssertEqual(controller.currentState, kPNLiteVASTPlayerStatePause, @"Still under the app's screen");
    XCTAssertEqualObjects(controller.trackedTypes, @[HyBidVASTAdTrackingEventType_pause]);

    host.stubbedPresentedViewController = nil;
    [self fireAppScreenWatchOfController:controller];
    XCTAssertEqual(controller.currentState, kPNLiteVASTPlayerStatePlay, @"Resumes once the screen is gone");
    [NSNotificationCenter.defaultCenter removeObserver:controller name:AVAudioSessionInterruptionNotification object:nil];
    [controller close];
}

// A fullscreen screen also makes the host disappear and appear again; that is still one cover
- (void)test_fullscreenAppScreen_coversOnceAndResumesWhenHostAppears {
    EventTypeRecordingVASTPlayerViewController *controller = [self playingInterstitialControllerForCover];
    FocusCountingInterruptionDelegate *overlay = [self overlayFocusSpy];
    CoverTestHostViewController *host = [[CoverTestHostViewController alloc] init];
    host.stubbedPresentedViewController = [self fullScreenAppScreen];

    [controller hostViewController:host didAskToPresentViewController:host.stubbedPresentedViewController];
    [controller hostViewControllerDidDisappear:host];
    XCTAssertEqual(overlay.adHasNoFocusCount, 1);
    XCTAssertFalse([controller.trackedTypes containsObject:HyBidVASTAdTrackingEventType_close]);

    host.stubbedPresentedViewController = nil;
    [controller hostViewControllerDidAppear:host];

    XCTAssertEqual(controller.currentState, kPNLiteVASTPlayerStatePlay, @"The host appearing resumes the ad at once");
    XCTAssertEqual(overlay.adHasFocusCount, 1);
    XCTAssertEqual(controller.startAdSessionCount, 0, @"A resume, not a new play with a second OM session");
    [controller close];
}

// Without presentViewController: on the host (e.g. the app presents in another way) the disappearance still tells
- (void)test_hostDisappearsUnderAppScreen_covers {
    EventTypeRecordingVASTPlayerViewController *controller = [self playingInterstitialControllerForCover];
    FocusCountingInterruptionDelegate *overlay = [self overlayFocusSpy];
    CoverTestHostViewController *host = [[CoverTestHostViewController alloc] init];
    host.stubbedPresentedViewController = [self appScreen];

    [controller hostViewControllerDidDisappear:host];

    XCTAssertEqual(controller.currentState, kPNLiteVASTPlayerStatePause);
    XCTAssertEqual(overlay.adHasNoFocusCount, 1);
    XCTAssertFalse([controller.trackedTypes containsObject:HyBidVASTAdTrackingEventType_close]);
    host.stubbedPresentedViewController = nil;
    [controller hostViewControllerDidAppear:host];
    [controller close];
}

// UIKit refuses a present while the host is presenting or being dismissed: nothing is on the ad, so nothing pauses
- (void)test_presentUIKitRefused_doesNotCover {
    EventTypeRecordingVASTPlayerViewController *controller = [self playingInterstitialControllerForCover];
    FocusCountingInterruptionDelegate *overlay = [self overlayFocusSpy];
    CoverTestHostViewController *host = [[CoverTestHostViewController alloc] init];

    [controller hostViewController:host didAskToPresentViewController:[self appScreen]];
    [self pumpMainRunLoopFor:0.3];

    XCTAssertEqual(controller.currentState, kPNLiteVASTPlayerStatePlay);
    XCTAssertEqual(overlay.adHasNoFocusCount, 0, @"The SKOverlay stays, nothing covers it");
    XCTAssertEqualObjects(controller.trackedTypes, @[]);
    [controller close];
}

- (CoverTestHostViewController *)hostInWindow {
    CoverTestHostViewController *host = [[CoverTestHostViewController alloc] init];
    UIWindow *window = [[UIWindow alloc] initWithFrame:CGRectMake(0, 0, 320, 480)];
    [window addSubview:host.view];
    objc_setAssociatedObject(host, @selector(hostInWindow), window, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return host;
}

// The SKOverlay has to be gone before the app's screen comes up, else it stays over that screen
- (void)test_presentTheHostTakesNow_coversBeforeUIKitShowsTheScreen {
    EventTypeRecordingVASTPlayerViewController *controller = [self playingInterstitialControllerForCover];
    FocusCountingInterruptionDelegate *overlay = [self overlayFocusSpy];
    CoverTestHostViewController *host = [self hostInWindow];
    UIViewController *screen = [self appScreen];

    void (^completion)(void) = [controller hostViewController:host willPresentViewController:screen completion:nil];
    XCTAssertEqual(overlay.adHasNoFocusCount, 1, @"Hidden before the screen is presented");
    XCTAssertEqual(controller.currentState, kPNLiteVASTPlayerStatePause);

    host.stubbedPresentedViewController = screen;
    [controller hostViewController:host didAskToPresentViewController:screen];
    completion();
    XCTAssertEqual(overlay.adHasNoFocusCount, 1, @"Still one cover");
    host.stubbedPresentedViewController = nil;
    [controller close];
}

// Covered up front, but UIKit didn't take the present: the ad goes on at once
- (void)test_presentCoveredUpFrontThatUIKitRefuses_resumesAtOnce {
    EventTypeRecordingVASTPlayerViewController *controller = [self playingInterstitialControllerForCover];
    FocusCountingInterruptionDelegate *overlay = [self overlayFocusSpy];
    CoverTestHostViewController *host = [self hostInWindow];
    UIViewController *screen = [self appScreen];

    [controller hostViewController:host willPresentViewController:screen completion:nil];
    [controller hostViewController:host didAskToPresentViewController:screen];

    XCTAssertEqual(controller.currentState, kPNLiteVASTPlayerStatePlay);
    XCTAssertEqual(overlay.adHasFocusCount, 1, @"The SKOverlay comes back");
    XCTAssertNil([controller valueForKey:@"appScreenWatchTimer"]);
    [controller close];
}

// No window, another screen already on the host, or a transition running: UIKit doesn't present now, so nothing covers yet
- (void)test_presentTheHostCannotTakeNow_doesNotCoverUpFront {
    NSArray<void (^)(CoverTestHostViewController *)> *blockers = @[
        ^(CoverTestHostViewController *host) { [host.view removeFromSuperview]; },
        ^(CoverTestHostViewController *host) { host.stubbedPresentedViewController = [[UIViewController alloc] init]; },
        ^(CoverTestHostViewController *host) { host.stubbedBeingPresented = YES; },
        ^(CoverTestHostViewController *host) { host.stubbedBeingDismissed = YES; },
    ];
    [blockers enumerateObjectsUsingBlock:^(void (^block)(CoverTestHostViewController *), NSUInteger index, BOOL *stop) {
        EventTypeRecordingVASTPlayerViewController *controller = [self playingInterstitialControllerForCover];
        FocusCountingInterruptionDelegate *overlay = [self overlayFocusSpy];
        CoverTestHostViewController *host = [self hostInWindow];
        block(host);
        UIViewController *screen = [self appScreen];

        [controller hostViewController:host willPresentViewController:screen completion:nil];
        [controller hostViewController:host didAskToPresentViewController:screen];

        XCTAssertEqual(overlay.adHasNoFocusCount, 0, @"blocker %lu", (unsigned long)index);
        XCTAssertEqual(controller.currentState, kPNLiteVASTPlayerStatePlay, @"blocker %lu", (unsigned long)index);
        [controller close];
    }];
}

// UIKit runs a present asked for during another transition later: the screen covers the ad when it is on, and the app's completion still runs
- (void)test_presentUIKitDeferred_coversWhenItFinishes {
    EventTypeRecordingVASTPlayerViewController *controller = [self playingInterstitialControllerForCover];
    FocusCountingInterruptionDelegate *overlay = [self overlayFocusSpy];
    CoverTestHostViewController *host = [[CoverTestHostViewController alloc] init];
    UIViewController *screen = [self appScreen];
    __block NSInteger appCompletionCount = 0;
    void (^completion)(void) = [controller hostViewController:host willPresentViewController:screen completion:^{ appCompletionCount += 1; }];

    [controller hostViewController:host didAskToPresentViewController:screen];
    XCTAssertEqual(overlay.adHasNoFocusCount, 0, @"Not on the host yet");

    host.stubbedPresentedViewController = screen;
    completion();

    XCTAssertEqual(controller.currentState, kPNLiteVASTPlayerStatePause);
    XCTAssertEqual(overlay.adHasNoFocusCount, 1);
    XCTAssertEqual(appCompletionCount, 1);
    host.stubbedPresentedViewController = nil;
    [controller close];
}

// A present that finishes once the ad is closed leaves nothing in the shared handler
- (void)test_presentFinishingAfterTheAdClosed_doesNotCover {
    EventTypeRecordingVASTPlayerViewController *controller = [self playingInterstitialControllerForCover];
    CoverTestHostViewController *host = [[CoverTestHostViewController alloc] init];
    UIViewController *screen = [self appScreen];
    void (^completion)(void) = [controller hostViewController:host willPresentViewController:screen completion:nil];
    [controller close];
    FocusCountingInterruptionDelegate *overlay = [self overlayFocusSpy];

    host.stubbedPresentedViewController = screen;
    completion();

    XCTAssertEqual(overlay.adHasNoFocusCount, 0);
    [NSNotificationCenter.defaultCenter postNotificationName:UIApplicationWillResignActiveNotification object:nil];
    [NSNotificationCenter.defaultCenter postNotificationName:UIApplicationDidBecomeActiveNotification object:nil];
    XCTAssertEqual(overlay.adHasFocusCount, 1, @"No cover left behind to hold the focus");
}

// Only screens that don't bring the host back need the watch; the host's appearance ends the others
- (void)test_onlyScreensThatKeepTheHostOnScreen_areWatched {
    NSDictionary<NSNumber *, NSNumber *> *watchedByStyle = @{
        @(UIModalPresentationFullScreen): @NO,
        @(UIModalPresentationCurrentContext): @NO,
        @(UIModalPresentationPageSheet): @YES,
        @(UIModalPresentationFormSheet): @YES,
        @(UIModalPresentationOverFullScreen): @YES,
        @(UIModalPresentationOverCurrentContext): @YES,
        @(UIModalPresentationAutomatic): @YES,
    };
    for (NSNumber *style in watchedByStyle) {
        EventTypeRecordingVASTPlayerViewController *controller = [self playingInterstitialControllerForCover];
        CoverTestHostViewController *host = [[CoverTestHostViewController alloc] init];
        host.stubbedPresentedViewController = [self appScreen];
        host.stubbedPresentedViewController.modalPresentationStyle = style.integerValue;

        [controller hostViewController:host didAskToPresentViewController:host.stubbedPresentedViewController];

        XCTAssertEqual([controller valueForKey:@"appScreenWatchTimer"] != nil, watchedByStyle[style].boolValue, @"style %@", style);
        XCTAssertEqual(controller.currentState, kPNLiteVASTPlayerStatePause, @"style %@", style);
        [controller close];
    }
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"t" message:nil preferredStyle:UIAlertControllerStyleAlert];
    EventTypeRecordingVASTPlayerViewController *controller = [self playingInterstitialControllerForCover];
    CoverTestHostViewController *host = [[CoverTestHostViewController alloc] init];
    host.stubbedPresentedViewController = alert;
    [controller hostViewController:host didAskToPresentViewController:alert];
    XCTAssertNotNil([controller valueForKey:@"appScreenWatchTimer"], @"An alert dismisses itself without telling the host");
    [controller close];
}

// The App Store page, the in-ad browser and the feedback page have interruptions of their own
- (void)test_sdkScreens_areNotAppScreens {
    EventTypeRecordingVASTPlayerViewController *controller = [self playingInterstitialControllerForCover];
    FocusCountingInterruptionDelegate *overlay = [self overlayFocusSpy];
    CoverTestHostViewController *host = [[CoverTestHostViewController alloc] init];
    NSMutableArray<UIViewController *> *sdkScreens = [NSMutableArray arrayWithObjects:[[SKStoreProductViewController alloc] init], [[PNLiteMRAIDModalViewController alloc] init], nil];
    Class internalBrowserClass = NSClassFromString(@"HyBidInternalWebBrowserNavigationController");
    XCTAssertNotNil(internalBrowserClass, @"The in-ad browser keeps the Objective-C name the player looks for");
    [sdkScreens addObject:[[internalBrowserClass alloc] init]];

    for (UIViewController *screen in sdkScreens) {
        host.stubbedPresentedViewController = screen;
        [controller hostViewController:host didAskToPresentViewController:screen];
    }

    XCTAssertEqual(controller.currentState, kPNLiteVASTPlayerStatePlay);
    XCTAssertEqual(overlay.adHasNoFocusCount, 0);
    [controller close];
}

// A fullscreen SDK screen keeps the old way: stop pauses because the screen marked itself on top
- (void)test_hostDisappearsUnderSDKScreen_keepsTheOldPause {
    EventTypeRecordingVASTPlayerViewController *controller = [self playingInterstitialControllerForCover];
    FocusCountingInterruptionDelegate *overlay = [self overlayFocusSpy];
    [controller setValue:@YES forKey:@"vastPlayerHasElementOnTop"];
    CoverTestHostViewController *host = [[CoverTestHostViewController alloc] init];
    host.stubbedPresentedViewController = [[PNLiteMRAIDModalViewController alloc] init];

    [controller hostViewControllerDidDisappear:host];

    XCTAssertEqual(controller.currentState, kPNLiteVASTPlayerStatePause);
    XCTAssertEqual(overlay.adHasNoFocusCount, 0, @"Not an app screen cover");
    [controller close];
}

- (void)test_hostDismissed_closesWithCloseAndCloseLinear {
    EventTypeRecordingVASTPlayerViewController *controller = [self playingInterstitialControllerForCover];
    CoverTestHostViewController *host = [[CoverTestHostViewController alloc] init];
    host.stubbedBeingDismissed = YES;

    [controller hostViewControllerDidDisappear:host];

    XCTAssertEqual(controller.currentState, kPNLiteVASTPlayerStateIdle);
    NSArray *closeTypes = @[HyBidVASTAdTrackingEventType_close, HyBidVASTAdTrackingEventType_closeLinear];
    XCTAssertEqualObjects(controller.trackedTypes, closeTypes);
}

// The app dismisses its screen and the ad together: UIKit dismisses the host while the screen is still on it
- (void)test_hostDismissedWhileCovered_closesAndDropsTheCoverSilently {
    EventTypeRecordingVASTPlayerViewController *controller = [self playingInterstitialControllerForCover];
    CoverTestHostViewController *host = [[CoverTestHostViewController alloc] init];
    host.stubbedPresentedViewController = [self appScreen];
    [controller hostViewController:host didAskToPresentViewController:host.stubbedPresentedViewController];
    FocusCountingInterruptionDelegate *overlay = [self overlayFocusSpy];

    host.stubbedBeingDismissed = YES;
    [controller hostViewControllerDidDisappear:host];
    host.stubbedPresentedViewController = nil;
    [self pumpMainRunLoopFor:0.4];

    XCTAssertTrue([controller.trackedTypes containsObject:HyBidVASTAdTrackingEventType_close], @"Being dismissed wins over a screen still presented on it");
    XCTAssertTrue([controller.trackedTypes containsObject:HyBidVASTAdTrackingEventType_closeLinear]);
    XCTAssertEqual(overlay.adHasFocusCount, 0, @"The closed ad must not bring the overlay back, now or from its watch");

    // The cover must not outlive the ad: the next interruption (here the app lifecycle) gives the focus back when it ends
    [NSNotificationCenter.defaultCenter postNotificationName:UIApplicationWillResignActiveNotification object:nil];
    [NSNotificationCenter.defaultCenter postNotificationName:UIApplicationDidBecomeActiveNotification object:nil];
    XCTAssertEqual(overlay.adHasFocusCount, 1);
}

// Same on the end card: stop only pauses there, so the cover must end with the host, not from its watch later
- (void)test_hostDismissedWhileCoveredOnEndCard_doesNotBringTheOverlayBack {
    EventTypeRecordingVASTPlayerViewController *controller = [self playingInterstitialControllerForCover];
    [controller setValue:@YES forKey:@"vastPlayerHasElementOnTop"];
    CoverTestHostViewController *host = [[CoverTestHostViewController alloc] init];
    host.stubbedPresentedViewController = [self appScreen];
    [controller hostViewController:host didAskToPresentViewController:host.stubbedPresentedViewController];
    FocusCountingInterruptionDelegate *overlay = [self overlayFocusSpy];

    host.stubbedBeingDismissed = YES;
    [controller hostViewControllerDidDisappear:host];
    host.stubbedPresentedViewController = nil;
    [self pumpMainRunLoopFor:0.4];

    XCTAssertEqual(overlay.adHasFocusCount, 0, @"The dismissed ad must not present the SKOverlay again over the app");
    [NSNotificationCenter.defaultCenter postNotificationName:UIApplicationWillResignActiveNotification object:nil];
    [NSNotificationCenter.defaultCenter postNotificationName:UIApplicationDidBecomeActiveNotification object:nil];
    XCTAssertEqual(overlay.adHasFocusCount, 1, @"The cover is gone from the shared handler");
    [controller close];
}

// Without a presented screen the host left for another reason (e.g. the app replaced its window's root), so the ad closes as before
- (void)test_hostDisappearsWithoutAppScreen_closes {
    EventTypeRecordingVASTPlayerViewController *controller = [self playingInterstitialControllerForCover];

    [controller hostViewControllerDidDisappear:[[CoverTestHostViewController alloc] init]];

    XCTAssertEqual(controller.currentState, kPNLiteVASTPlayerStateIdle);
    XCTAssertTrue([controller.trackedTypes containsObject:HyBidVASTAdTrackingEventType_close]);
}

// The first appearance (and any without a cover before it) starts the ad as before
- (void)test_hostAppears_withoutCover_playsAndLeavesOtherInterruptions {
    EventTypeRecordingVASTPlayerViewController *controller = [self playingInterstitialControllerForCover];
    controller.currentState = kPNLiteVASTPlayerStateReady;
    controller.shown = NO;
    FocusCountingInterruptionDelegate *overlay = [self overlayFocusSpy];

    [controller hostViewControllerDidAppear:[[CoverTestHostViewController alloc] init]];

    XCTAssertEqual(controller.currentState, kPNLiteVASTPlayerStatePlay);
    XCTAssertTrue(controller.shown);
    XCTAssertEqual(overlay.adHasFocusCount, 0, @"Only a cover that was there gives the focus back");
    [controller close];
}

// A cover that was over a playing ad only resumes it: no second start
- (void)test_hostAppearsWhileCoveredDuringPlayback_resumesWithoutStartingAgain {
    EventTypeRecordingVASTPlayerViewController *controller = [self playingInterstitialControllerForCover];
    [self overlayFocusSpy];
    CoverTestHostViewController *host = [[CoverTestHostViewController alloc] init];
    host.stubbedPresentedViewController = [self appScreen];
    [controller hostViewController:host didAskToPresentViewController:host.stubbedPresentedViewController];

    [controller hostViewControllerDidAppear:host];
    host.stubbedPresentedViewController = nil;
    [self fireAppScreenWatchOfController:controller];

    XCTAssertEqual(controller.currentState, kPNLiteVASTPlayerStatePlay);
    XCTAssertEqual(controller.startAdSessionCount, 0);
    [controller close];
}

- (void)test_fullscreenViewControllers_forwardAppearanceAndPresentationsToPlayer {
    NSArray<UIViewController *> *hosts = @[[[PNLiteVASTPlayerInterstitialViewController alloc] init], [[PNLiteVASTPlayerRewardedViewController alloc] init]];
    for (UIViewController *host in hosts) {
        PNLiteVASTPlayerViewController *player = mock([PNLiteVASTPlayerViewController class]);
        [host setValue:player forKey:@"player"];
        UIViewController *screen = [self appScreen];

        [host viewDidAppear:NO];
        [host viewDidDisappear:NO];
        [host presentViewController:screen animated:NO completion:nil];

        [verify(player) hostViewControllerDidAppear:host];
        [verify(player) hostViewControllerDidDisappear:host];
        [verify(player) hostViewController:host willPresentViewController:screen completion:anything()];
        [verify(player) hostViewController:host didAskToPresentViewController:screen];
        [host setValue:nil forKey:@"player"];
    }
}

// The app dismissed the ad itself (no close button): it still gets the dismiss callback, once (VMI-1825 for MRAID).
// The ad sees the same when the app dismisses its own screen that the ad was shown on (checked on the simulator)
- (void)test_interstitialDismissedByApp_reportsDismiss {
    PNLiteVASTPlayerInterstitialViewController *host = [[PNLiteVASTPlayerInterstitialViewController alloc] init];
    object_setClass(host, [DismissReportingInterstitialViewController class]);
    HyBidInterstitialPresenter *presenter = mock([HyBidInterstitialPresenter class]);
    id<HyBidInterstitialPresenterDelegate> delegate = mockProtocol(@protocol(HyBidInterstitialPresenterDelegate));
    [given([presenter delegate]) willReturn:delegate];
    [host setValue:presenter forKey:@"presenter"];
    [host setValue:mock([PNLiteVASTPlayerViewController class]) forKey:@"player"];

    [host viewDidAppear:NO];
    PNLiteTestSetBeingDismissed(host, YES);
    [host viewDidDisappear:NO];

    [verifyCount(delegate, times(1)) interstitialPresenterDidDismiss:presenter];
    [host setValue:nil forKey:@"player"];
}

// VMI-1995: the app dismissed its own screen while the ad's present was queued on it, so UIKit took the ad off before
// it ever appeared. Not a dismiss of a shown ad: no callback, the ad is shown again on the screen that is on top now.
- (void)test_interstitialTakenOffBeforeItAppeared_reportsNoDismissAndShowsAgain {
    PNLiteVASTPlayerInterstitialViewController *host = [[PNLiteVASTPlayerInterstitialViewController alloc] init];
    object_setClass(host, [DismissReportingInterstitialViewController class]);
    HyBidInterstitialPresenter *presenter = mock([HyBidInterstitialPresenter class]);
    id<HyBidInterstitialPresenterDelegate> delegate = mockProtocol(@protocol(HyBidInterstitialPresenterDelegate));
    [given([presenter delegate]) willReturn:delegate];
    [host setValue:presenter forKey:@"presenter"];
    PNLiteVASTPlayerViewController *player = mock([PNLiteVASTPlayerViewController class]);
    [host setValue:player forKey:@"player"];

    PNLiteTestSetBeingDismissed(host, YES);
    [host viewDidDisappear:NO];

    [verifyCount(delegate, never()) interstitialPresenterDidDismiss:anything()];
    [verifyCount(presenter, times(1)) show];
    [verifyCount(player, never()) hostViewControllerDidDisappear:anything()];
    [host setValue:nil forKey:@"player"];
}

- (void)test_rewardedTakenOffBeforeItAppeared_reportsNoDismissNoRewardAndShowsAgain {
    PNLiteVASTPlayerRewardedViewController *host = [[PNLiteVASTPlayerRewardedViewController alloc] init];
    object_setClass(host, [DismissReportingRewardedViewController class]);
    HyBidRewardedPresenter *presenter = mock([HyBidRewardedPresenter class]);
    id<HyBidRewardedPresenterInternalDelegate> delegate = mockProtocol(@protocol(HyBidRewardedPresenterInternalDelegate));
    [given([presenter delegate]) willReturn:delegate];
    [host setValue:presenter forKey:@"presenter"];
    PNLiteVASTPlayerViewController *player = mock([PNLiteVASTPlayerViewController class]);
    [host setValue:player forKey:@"player"];

    PNLiteTestSetBeingDismissed(host, YES);
    [host viewDidDisappear:NO];

    [verifyCount(delegate, never()) rewardedPresenterDidDismissWithoutReward:anything()];
    [verifyCount(delegate, never()) rewardedPresenterDidDismiss:anything()];
    [verifyCount(presenter, times(1)) show];
    [verifyCount(player, never()) hostViewControllerDidDisappear:anything()];
    [host setValue:nil forKey:@"player"];
}

// Shown once, then taken off by the app: a dismiss as before (VMI-1825), even if the ad's view appears only once.
- (void)test_interstitialDismissedByAppAfterItAppeared_doesNotShowAgain {
    PNLiteVASTPlayerInterstitialViewController *host = [[PNLiteVASTPlayerInterstitialViewController alloc] init];
    object_setClass(host, [DismissReportingInterstitialViewController class]);
    HyBidInterstitialPresenter *presenter = mock([HyBidInterstitialPresenter class]);
    id<HyBidInterstitialPresenterDelegate> delegate = mockProtocol(@protocol(HyBidInterstitialPresenterDelegate));
    [given([presenter delegate]) willReturn:delegate];
    [host setValue:presenter forKey:@"presenter"];
    [host setValue:mock([PNLiteVASTPlayerViewController class]) forKey:@"player"];

    [host viewDidAppear:NO];
    PNLiteTestSetBeingDismissed(host, YES);
    [host viewDidDisappear:NO];

    [verifyCount(presenter, never()) show];
    [verifyCount(delegate, times(1)) interstitialPresenterDidDismiss:presenter];
    [host setValue:nil forKey:@"player"];
}

- (void)test_interstitialClosedByAd_reportsDismissOnlyFromClose {
    PNLiteVASTPlayerInterstitialViewController *host = [[PNLiteVASTPlayerInterstitialViewController alloc] init];
    object_setClass(host, [DismissReportingInterstitialViewController class]);
    HyBidInterstitialPresenter *presenter = mock([HyBidInterstitialPresenter class]);
    id<HyBidInterstitialPresenterDelegate> delegate = mockProtocol(@protocol(HyBidInterstitialPresenterDelegate));
    [given([presenter delegate]) willReturn:delegate];
    [host setValue:presenter forKey:@"presenter"];
    PNLiteVASTPlayerViewController *player = mock([PNLiteVASTPlayerViewController class]);
    [host setValue:player forKey:@"player"];

    [(id<PNLiteVASTPlayerViewControllerDelegate>)host vastPlayerDidClose:player];
    PNLiteTestSetBeingDismissed(host, YES);
    [host viewDidDisappear:NO];

    [verifyCount(delegate, times(1)) interstitialPresenterDidDismiss:presenter];
    [host setValue:nil forKey:@"player"];
}

// Also when the app dismisses its own screen that the ad was shown on
- (void)test_rewardedDismissedByApp_reportsDismissWithoutReward {
    PNLiteVASTPlayerRewardedViewController *host = [[PNLiteVASTPlayerRewardedViewController alloc] init];
    object_setClass(host, [DismissReportingRewardedViewController class]);
    HyBidRewardedPresenter *presenter = mock([HyBidRewardedPresenter class]);
    id<HyBidRewardedPresenterInternalDelegate> delegate = mockProtocol(@protocol(HyBidRewardedPresenterInternalDelegate));
    [given([presenter delegate]) willReturn:delegate];
    [host setValue:presenter forKey:@"presenter"];
    [host setValue:mock([PNLiteVASTPlayerViewController class]) forKey:@"player"];

    [host viewDidAppear:NO];
    PNLiteTestSetBeingDismissed(host, YES);
    [host viewDidDisappear:NO];

    [verifyCount(delegate, times(1)) rewardedPresenterDidDismissWithoutReward:presenter];
    [verifyCount(delegate, never()) rewardedPresenterDidDismiss:anything()];
    [host setValue:nil forKey:@"player"];
}

- (void)test_rewardedClosedByAd_rewardsAsBefore {
    PNLiteVASTPlayerRewardedViewController *host = [[PNLiteVASTPlayerRewardedViewController alloc] init];
    object_setClass(host, [DismissReportingRewardedViewController class]);
    HyBidRewardedPresenter *presenter = mock([HyBidRewardedPresenter class]);
    id<HyBidRewardedPresenterInternalDelegate> delegate = mockProtocol(@protocol(HyBidRewardedPresenterInternalDelegate));
    [given([presenter delegate]) willReturn:delegate];
    [host setValue:presenter forKey:@"presenter"];
    PNLiteVASTPlayerViewController *player = mock([PNLiteVASTPlayerViewController class]);
    [host setValue:player forKey:@"player"];

    [(id<PNLiteVASTPlayerViewControllerDelegate>)host vastPlayerDidClose:player];
    PNLiteTestSetBeingDismissed(host, YES);
    [host viewDidDisappear:NO];

    [verifyCount(delegate, times(1)) rewardedPresenterDidDismiss:presenter];
    [verifyCount(delegate, never()) rewardedPresenterDidDismissWithoutReward:anything()];
    [host setValue:nil forKey:@"player"];
}

// closeOnFinish dismisses from the ad too, so the app gets no extra dismiss.
// The player closes the ad right after the finish (invokeDidComplete calls invokeDidClose), and since VMI-1930
// the ad leaves the screen through that close, so the mock player's close is sent here by hand.
- (void)test_interstitialCloseOnFinish_isNotADismissByApp {
    PNLiteVASTPlayerInterstitialViewController *host = [[PNLiteVASTPlayerInterstitialViewController alloc] init];
    object_setClass(host, [DismissReportingInterstitialViewController class]);
    host.closeOnFinish = YES;
    HyBidInterstitialPresenter *presenter = mock([HyBidInterstitialPresenter class]);
    id<HyBidInterstitialPresenterDelegate> delegate = mockProtocol(@protocol(HyBidInterstitialPresenterDelegate));
    [given([presenter delegate]) willReturn:delegate];
    [host setValue:presenter forKey:@"presenter"];
    PNLiteVASTPlayerViewController *player = mock([PNLiteVASTPlayerViewController class]);
    [host setValue:player forKey:@"player"];

    [(id<PNLiteVASTPlayerViewControllerDelegate>)host vastPlayerDidComplete:player];
    [(id<PNLiteVASTPlayerViewControllerDelegate>)host vastPlayerDidClose:player];
    PNLiteTestSetBeingDismissed(host, YES);
    [host viewDidDisappear:NO];

    [verifyCount(delegate, times(1)) interstitialPresenterDidDismiss:anything()];
    [host setValue:nil forKey:@"player"];
}

- (void)test_rewardedCloseOnFinish_isNotADismissByApp {
    PNLiteVASTPlayerRewardedViewController *host = [[PNLiteVASTPlayerRewardedViewController alloc] init];
    object_setClass(host, [DismissReportingRewardedViewController class]);
    host.closeOnFinish = YES;
    HyBidRewardedPresenter *presenter = mock([HyBidRewardedPresenter class]);
    id<HyBidRewardedPresenterInternalDelegate> delegate = mockProtocol(@protocol(HyBidRewardedPresenterInternalDelegate));
    [given([presenter delegate]) willReturn:delegate];
    [host setValue:presenter forKey:@"presenter"];
    PNLiteVASTPlayerViewController *player = mock([PNLiteVASTPlayerViewController class]);
    [host setValue:player forKey:@"player"];

    [(id<PNLiteVASTPlayerViewControllerDelegate>)host vastPlayerDidComplete:player];
    [(id<PNLiteVASTPlayerViewControllerDelegate>)host vastPlayerDidClose:player];
    PNLiteTestSetBeingDismissed(host, YES);
    [host viewDidDisappear:NO];

    [verifyCount(delegate, never()) rewardedPresenterDidDismissWithoutReward:anything()];
    [verifyCount(delegate, times(1)) rewardedPresenterDidDismiss:anything()];
    [host setValue:nil forKey:@"player"];
}

- (NSArray<NSString *> *)skippedAdIDsOfVASTStringWithAds:(NSArray<NSString *> *)ads {
    NSString *xml = [self VASTStringWithAds:ads];
    NSMutableArray<HyBidVASTAd *> *vastAds = [NSMutableArray array];
    HyBidXMLElementEx *rootElement = [[HyBidXMLEx parserWithXML:xml] rootElement];
    for (HyBidXMLElementEx *adElement in [rootElement query:@"Ad"]) {
        [vastAds addObject:[[HyBidVASTAd alloc] initWithXMLElement:adElement vastVersion:[rootElement attribute:@"version"]]];
    }
    return [[HyBidVASTAd unplayableAdsSkippedForPlayedAdInAds:vastAds] valueForKey:@"id"];
}

- (void)test_unplayableAdsSkipped_onlyTheInLineAdsTriedBeforeThePlayedAd {
    NSString *mp4 = @"video/mp4";
    NSString *vpaid = @"application/javascript";

    // Unplayable Pod Ad replaced by a stand-alone Ad: the next Pod Ad is never tried.
    XCTAssertEqualObjects(([self skippedAdIDsOfVASTStringWithAds:@[[self inLineAdXMLNamed:@"P1" sequence:1 mediaType:vpaid],
                                                                   [self inLineAdXMLNamed:@"P2" sequence:2 mediaType:mp4],
                                                                   [self inLineAdXMLNamed:@"S1" sequence:0 mediaType:mp4]]]), @[@"P1"]);
    // An unplayable stand-alone Ad tried as the substitute is passed over too.
    XCTAssertEqualObjects(([self skippedAdIDsOfVASTStringWithAds:@[[self inLineAdXMLNamed:@"P1" sequence:1 mediaType:vpaid],
                                                                   [self inLineAdXMLNamed:@"S1" sequence:0 mediaType:vpaid],
                                                                   [self inLineAdXMLNamed:@"P2" sequence:2 mediaType:mp4]]]), (@[@"P1", @"S1"]));
    XCTAssertEqualObjects(([self skippedAdIDsOfVASTStringWithAds:@[[self inLineAdXMLNamed:@"V1" sequence:0 mediaType:vpaid],
                                                                   [self inLineAdXMLNamed:@"V2" sequence:0 mediaType:mp4],
                                                                   [self inLineAdXMLNamed:@"V3" sequence:0 mediaType:vpaid]]]), @[@"V1"]);
    // A stand-alone Wrapper is played only when no stand-alone InLine can be, so every one of them was passed over.
    XCTAssertEqualObjects(([self skippedAdIDsOfVASTStringWithAds:@[[self wrapperAdXMLNamed:@"W1" sequence:0 tagURI:@"https://example.com/W1/vast.xml"],
                                                                   [self inLineAdXMLNamed:@"X1" sequence:0 mediaType:vpaid]]]), @[@"X1"]);
    // Nothing passed over when the first Ad plays, or when no Ad can be played.
    XCTAssertEqualObjects(([self skippedAdIDsOfVASTStringWithAds:@[[self inLineAdXMLNamed:@"R2" sequence:2 mediaType:vpaid],
                                                                   [self inLineAdXMLNamed:@"R1" sequence:1 mediaType:mp4]]]), @[]);
    XCTAssertEqualObjects(([self skippedAdIDsOfVASTStringWithAds:@[[self inLineAdXMLNamed:@"N1" sequence:1 mediaType:vpaid],
                                                                   [self inLineAdXMLNamed:@"N2" sequence:0 mediaType:vpaid]]]), @[]);
}

- (void)test_adPodFirstAdUnplayable_reloadedFromTheCache_sendsNoSupportedMediaFileOnce {
    HyBidAd *ad = [self adFromCustomMarkupAndWait:[self VASTStringWithAds:@[[self inLineAdXMLNamed:@"P1" sequence:1 mediaType:@"application/javascript"],
                                                                            [self inLineAdXMLNamed:@"P2" sequence:2 mediaType:@"video/mp4"]]]];
    NSMutableArray<NSString *> *sentURLs = [NSMutableArray array];
    for (NSUInteger i = 0; i < 2; i++) {
        StalledVideoVASTPlayerViewController *controller = [[StalledVideoVASTPlayerViewController alloc] initPlayerWithAdModel:ad withAdFormat:HyBidAdFormatInterstitial];
        controller.currentState = kPNLiteVASTPlayerStateIdle;
        [controller loadWithVideoAdCacheItem:ad.videoAdCacheItem];
        XCTAssertEqualObjects(controller.videoURL.absoluteString, @"https://example.com/P2/video.mp4");
        [sentURLs addObjectsFromArray:controller.recordingProcessor.sentURLs ?: @[]];
        [controller close];
    }

    XCTAssertEqualObjects(sentURLs, @[@"https://example.com/P1/error?reason=403"]);
}

// MARK: Pod Wrapper whose response has no Ad

- (void)test_adPodWrapperToVASTWithoutAd_playsTheNextPodAd_sendsNoAdsAfterWrapperToTheWrapper {
    NSString *emptyVAST = [self fileURLStringForVAST:@"<VAST version=\"4.2\"></VAST>"];
    StalledVideoVASTPlayerViewController *controller = [self controllerPlayingMarkup:[self VASTStringWithAds:@[[self wrapperAdXMLNamed:@"PW1" sequence:1 tagURI:emptyVAST],
                                                                                                              [self inLineAdXMLNamed:@"PI2" sequence:2 mediaType:@"video/mp4"]]]
                                                                            adFormat:HyBidAdFormatInterstitial];

    XCTAssertEqualObjects(controller.videoURL.absoluteString, @"https://example.com/PI2/video.mp4");
    XCTAssertEqualObjects(controller.recordingProcessor.sentURLs, (@[@"https://example.com/PW1/error?reason=303", @"https://example.com/PI2/impression"]));
    XCTAssertEqualObjects(controller.events[@"start"], @[@"https://example.com/PI2/start"]);
    [controller close];
}

- (void)test_adPodWrapperToVASTWithoutAd_playsAStandAloneAdBeforeTheNextPodAd {
    NSString *emptyVAST = [self fileURLStringForVAST:@"<VAST version=\"4.2\"></VAST>"];
    StalledVideoVASTPlayerViewController *controller = [self controllerPlayingMarkup:[self VASTStringWithAds:@[[self wrapperAdXMLNamed:@"PW1" sequence:1 tagURI:emptyVAST],
                                                                                                              [self inLineAdXMLNamed:@"PI2" sequence:2 mediaType:@"video/mp4"],
                                                                                                              [self inLineAdXMLNamed:@"S1" sequence:0 mediaType:@"video/mp4"]]]
                                                                            adFormat:HyBidAdFormatRewarded];

    XCTAssertEqualObjects(controller.videoURL.absoluteString, @"https://example.com/S1/video.mp4");
    XCTAssertEqualObjects(controller.recordingProcessor.sentURLs, (@[@"https://example.com/PW1/error?reason=303", @"https://example.com/S1/impression"]));
    [controller close];
}

- (void)test_adPodWrapperChainToVASTWithRootError_sendsNoAdsAfterWrapperToEveryWrapperAndTheRootError {
    NSString *emptyVAST = [self fileURLStringForVAST:@"<VAST version=\"4.2\"><Error><![CDATA[https://example.com/empty/error?reason=[ERRORCODE]]]></Error></VAST>"];
    NSString *middleWrapper = [self fileURLStringForVAST:[self VASTStringWithAds:@[[self wrapperAdXMLNamed:@"MW" sequence:0 tagURI:emptyVAST]]]];
    StalledVideoVASTPlayerViewController *controller = [self controllerPlayingMarkup:[self VASTStringWithAds:@[[self wrapperAdXMLNamed:@"PW1" sequence:1 tagURI:middleWrapper],
                                                                                                              [self inLineAdXMLNamed:@"PI2" sequence:2 mediaType:@"video/mp4"]]]
                                                                            adFormat:HyBidAdFormatInterstitial];

    XCTAssertEqualObjects(controller.videoURL.absoluteString, @"https://example.com/PI2/video.mp4");
    NSArray *expectedErrors = @[@"https://example.com/empty/error?reason=303", @"https://example.com/PW1/error?reason=303", @"https://example.com/MW/error?reason=303"];
    NSArray *sentURLs = controller.recordingProcessor.sentURLs;
    XCTAssertEqualObjects([NSSet setWithArray:[sentURLs subarrayWithRange:NSMakeRange(0, 3)]], [NSSet setWithArray:expectedErrors]);
    XCTAssertEqualObjects(sentURLs.lastObject, @"https://example.com/PI2/impression");
    XCTAssertEqual(sentURLs.count, 4);
    [controller close];
}

- (void)test_loadWithVastString_adPodWrapperToVASTWithoutAd_playsTheNextPodAd {
    StalledVideoVASTPlayerViewController *controller = [[StalledVideoVASTPlayerViewController alloc] initPlayerWithAdModel:[self adWithRemoteConfigs:@{} hasEndCard:NO]
                                                                                                             withAdFormat:HyBidAdFormatInterstitial];
    controller.currentState = kPNLiteVASTPlayerStateIdle;

    [controller loadWithVastString:[self VASTStringWithAds:@[[self wrapperAdXMLNamed:@"PW1" sequence:1 tagURI:[self fileURLStringForVAST:@"<VAST version=\"4.2\"></VAST>"]],
                                                             [self inLineAdXMLNamed:@"PI2" sequence:2 mediaType:@"video/mp4"]]]];

    XCTNSPredicateExpectation *loaded = [[XCTNSPredicateExpectation alloc] initWithPredicate:[NSPredicate predicateWithFormat:@"videoURL != nil"] object:controller];
    [self waitForExpectations:@[loaded] timeout:5];
    XCTAssertEqualObjects(controller.videoURL.absoluteString, @"https://example.com/PI2/video.mp4");
    XCTAssertEqualObjects(controller.events[@"start"], @[@"https://example.com/PI2/start"]);
    XCTAssertEqualObjects(controller.recordingProcessor.sentURLs, @[@"https://example.com/PW1/error?reason=303"]);
    [controller close];
}

- (void)test_parser_adPodWithoutAnotherAd_wrapperToVASTWithoutAd_failsWithNoAd {
    // Nothing to play instead, so the load fails like any Wrapper without an Ad, with 303 to the Wrapper (VMI-1861, VMI-1914).
    NSString *vast = [self VASTStringWithAds:@[[self wrapperAdXMLNamed:@"PW1" sequence:1 tagURI:[self fileURLStringForVAST:@"<VAST version=\"4.2\"></VAST>"]],
                                               [self inLineAdXMLNamed:@"PI2" sequence:2 mediaType:@"application/javascript"]]];
    HyBidVASTParser *parser = [[HyBidVASTParser alloc] init];
    XCTestExpectation *parsed = [self expectationWithDescription:@"parsed"];

    [parser parseWithData:[vast dataUsingEncoding:NSUTF8StringEncoding] completion:^(HyBidVASTModel *model, HyBidVASTParserError *error) {
        XCTAssertNil(model);
        XCTAssertEqual(error.parserErrorType, HyBidVASTParserError_NoAdResponse);
        XCTAssertEqualObjects(error.errorTagURLs, @[@"https://example.com/PW1/error?reason=[ERRORCODE]"]);
        [parsed fulfill];
    }];
    [self waitForExpectations:@[parsed] timeout:5];
}

- (void)test_parser_adPodWrapperToVASTWithoutAd_leavesTheWrapperAdEmptyAndKeepsTheOtherAds {
    NSString *vast = [self VASTStringWithAds:@[[self inLineAdXMLNamed:@"PI2" sequence:2 mediaType:@"video/mp4"],
                                               [self wrapperAdXMLNamed:@"PW1" sequence:1 tagURI:[self fileURLStringForVAST:@"<VAST version=\"4.2\"></VAST>"]],
                                               [self inLineAdXMLNamed:@"PI3" sequence:3 mediaType:@"video/mp4"]]];
    HyBidVASTParser *parser = [[HyBidVASTParser alloc] init];
    XCTestExpectation *parsed = [self expectationWithDescription:@"parsed"];

    [parser parseWithData:[vast dataUsingEncoding:NSUTF8StringEncoding] completion:^(HyBidVASTModel *model, HyBidVASTParserError *error) {
        XCTAssertEqual(error.parserErrorType, HyBidVASTParserError_None);
        XCTAssertEqualObjects([[model ads] valueForKey:@"id"], (@[@"PI2", @"PW1", @"PI3"]));
        XCTAssertNil([[model ads][1] wrapper]);
        XCTAssertEqualObjects([[model playedAd] id], @"PI2");
        // The fetched empty VAST is dropped, only the response is left, once.
        XCTAssertEqual([[NSOrderedSet orderedSetWithArray:model.vastArray] count], 1);
        XCTAssertEqualObjects([[HyBidVASTAd playedAdFromVASTDocument:model.vastArray.firstObject] id], @"PI2");
        XCTAssertEqualObjects([model failedWrapperErrorURLsByErrorCode], @{@303: @[@"https://example.com/PW1/error?reason=[ERRORCODE]"]});
        [parsed fulfill];
    }];
    [self waitForExpectations:@[parsed] timeout:5];
}

- (void)test_parser_standAloneWrapperToVASTWithoutAd_failsWithoutPlayingAnotherAd {
    // Without a Pod this is fallbackOnNoAd (VMI-1896), not handled here. W2 could play, so it must not even be fetched.
    NSString *vast = [self VASTStringWithAds:@[[self wrapperAdXMLNamed:@"W1" sequence:0 tagURI:[self fileURLStringForVAST:@"<VAST version=\"4.2\"></VAST>"]],
                                               [self wrapperAdXMLNamed:@"W2" sequence:0 tagURI:[self playableTargetURLStringNamed:@"T2"]]]];
    HyBidVASTParser *parser = [[HyBidVASTParser alloc] init];
    XCTestExpectation *parsed = [self expectationWithDescription:@"parsed"];

    [parser parseWithData:[vast dataUsingEncoding:NSUTF8StringEncoding] completion:^(HyBidVASTModel *model, HyBidVASTParserError *error) {
        XCTAssertNil(model);
        XCTAssertEqual(error.parserErrorType, HyBidVASTParserError_NoAdResponse);
        XCTAssertEqualObjects(error.errorTagURLs, @[@"https://example.com/W1/error?reason=[ERRORCODE]"]);
        [parsed fulfill];
    }];
    [self waitForExpectations:@[parsed] timeout:5];
}

// MARK: Pod Wrapper whose chain fails in any other way

// A file URL that can't be read, the way a target that answers 404 / 500 or can't be reached comes back to the parser.
- (NSString *)missingFileURLString {
    return [NSURL fileURLWithPath:[NSTemporaryDirectory() stringByAppendingPathComponent:[NSUUID UUID].UUIDString]].absoluteString;
}

// A Wrapper target with one playable stand-alone Ad.
- (NSString *)playableTargetURLStringNamed:(NSString *)name {
    return [self fileURLStringForVAST:[self VASTStringWithAds:@[[self inLineAdXMLNamed:name sequence:0 mediaType:@"video/mp4"]]]];
}

- (NSString *)wrapperAdXMLWithoutTagURINamed:(NSString *)name {
    return [NSString stringWithFormat:@"<Ad id=\"%@\"><Wrapper><AdSystem>Test</AdSystem>"
            "<Error><![CDATA[https://example.com/%@/error?reason=[ERRORCODE]]]></Error>"
            "<Impression><![CDATA[https://example.com/%@/impression]]></Impression>"
            "</Wrapper></Ad>", name, name, name];
}

- (void)verifyAdPodWrapperWithTagURI:(NSString *)tagURI playsTheNextPodAdSendingErrors:(NSArray<NSString *> *)expectedErrors {
    StalledVideoVASTPlayerViewController *controller = [self controllerPlayingMarkup:[self VASTStringWithAds:@[[self wrapperAdXMLNamed:@"PW1" sequence:1 tagURI:tagURI],
                                                                                                              [self inLineAdXMLNamed:@"PI2" sequence:2 mediaType:@"video/mp4"]]]
                                                                            adFormat:HyBidAdFormatInterstitial];

    XCTAssertEqualObjects(controller.videoURL.absoluteString, @"https://example.com/PI2/video.mp4");
    NSArray *sentURLs = controller.recordingProcessor.sentURLs;
    XCTAssertEqual(sentURLs.count, expectedErrors.count + 1);
    XCTAssertEqualObjects([NSSet setWithArray:[sentURLs subarrayWithRange:NSMakeRange(0, MIN(expectedErrors.count, sentURLs.count))]], [NSSet setWithArray:expectedErrors]);
    XCTAssertEqualObjects(sentURLs.lastObject, @"https://example.com/PI2/impression");
    XCTAssertEqualObjects(controller.events[@"start"], @[@"https://example.com/PI2/start"]);
    [controller close];
}

- (void)test_adPodWrapperTargetCannotBeFetched_playsTheNextPodAd_sendsAnErrorToTheWrapper {
    [self verifyAdPodWrapperWithTagURI:[self missingFileURLString]
         playsTheNextPodAdSendingErrors:@[@"https://example.com/PW1/error?reason=300"]];
}

- (void)test_adPodWrapperTargetTimesOut_playsTheNextPodAd_sends301ToTheWrapperOnce {
    [self registerFailingWrapperTargetURLProtocol];
    [self verifyAdPodWrapperWithTagURI:@"https://failing.vmi1842.test/timeout"
         playsTheNextPodAdSendingErrors:@[@"https://example.com/PW1/error?reason=301"]];
}

- (void)test_wrapperToAdPodWhosePodWrapperTimesOut_sends301OnlyToThePodWrapper {
    [self registerFailingWrapperTargetURLProtocol];
    NSString *pod = [self VASTStringWithAds:@[[self wrapperAdXMLNamed:@"PW1" sequence:1 tagURI:@"https://failing.vmi1842.test/timeout"],
                                              [self inLineAdXMLNamed:@"PI2" sequence:2 mediaType:@"video/mp4"]]];
    NSString *outer = [self VASTStringWithAds:@[[self wrapperAdXMLNamed:@"OW" sequence:0 tagURI:[self fileURLStringForVAST:pod]]]];

    StalledVideoVASTPlayerViewController *controller = [self controllerPlayingMarkup:outer adFormat:HyBidAdFormatInterstitial];

    // OW's chain still plays an Ad, so only the passed over Pod Wrapper gets an error.
    XCTAssertEqualObjects(controller.videoURL.absoluteString, @"https://example.com/PI2/video.mp4");
    NSArray *errors = [controller.recordingProcessor.sentURLs filteredArrayUsingPredicate:[NSPredicate predicateWithFormat:@"SELF CONTAINS '/error'"]];
    XCTAssertEqualObjects(errors, @[@"https://example.com/PW1/error?reason=301"]);
    [controller close];
}

- (void)test_adPodWrapperTargetIsEmpty_playsTheNextPodAd {
    // An empty body, the way a 204 comes back.
    [self verifyAdPodWrapperWithTagURI:[self fileURLStringForVAST:@""]
         playsTheNextPodAdSendingErrors:@[@"https://example.com/PW1/error?reason=303"]];
}

- (void)test_adPodWrapperWithEmptyTagURI_playsTheNextPodAd {
    [self verifyAdPodWrapperWithTagURI:@""
         playsTheNextPodAdSendingErrors:@[@"https://example.com/PW1/error?reason=100"]];
}

- (void)test_adPodWrapperWithoutTagURI_playsTheNextPodAd {
    NSString *podWrapper = [[self wrapperAdXMLWithoutTagURINamed:@"PW1"] stringByReplacingOccurrencesOfString:@"<Ad id=\"PW1\">" withString:@"<Ad id=\"PW1\" sequence=\"1\">"];
    StalledVideoVASTPlayerViewController *controller = [self controllerPlayingMarkup:[self VASTStringWithAds:@[podWrapper, [self inLineAdXMLNamed:@"PI2" sequence:2 mediaType:@"video/mp4"]]]
                                                                            adFormat:HyBidAdFormatInterstitial];

    XCTAssertEqualObjects(controller.videoURL.absoluteString, @"https://example.com/PI2/video.mp4");
    XCTAssertEqualObjects(controller.recordingProcessor.sentURLs, (@[@"https://example.com/PW1/error?reason=100", @"https://example.com/PI2/impression"]));
    [controller close];
}

- (void)test_adPodWrapperTargetWrapperWithoutTagURI_playsTheNextPodAd_sendsAnErrorToBothWrappers {
    [self verifyAdPodWrapperWithTagURI:[self fileURLStringForVAST:[self VASTStringWithAds:@[[self wrapperAdXMLWithoutTagURINamed:@"MW"]]]]
         playsTheNextPodAdSendingErrors:@[@"https://example.com/PW1/error?reason=100", @"https://example.com/MW/error?reason=100"]];
}

- (void)test_adPodWrapperTargetWithoutSupportedMediaFile_playsTheNextPodAd_sendsNoSupportedMediaFileToTheWrapperAndItsAd {
    [self verifyAdPodWrapperWithTagURI:[self fileURLStringForVAST:[self VASTStringWithAds:@[[self inLineAdXMLNamed:@"T1" sequence:0 mediaType:@"application/javascript"]]]]
         playsTheNextPodAdSendingErrors:@[@"https://example.com/PW1/error?reason=403", @"https://example.com/T1/error?reason=403"]];
}

- (void)test_adPodWrapperTargetWithUnclosedComment_playsTheNextPodAd {
    // The failed target is read again for its Ads' errors, so the XML reader must not run past an unclosed comment.
    [self verifyAdPodWrapperWithTagURI:[self fileURLStringForVAST:@"<VAST><!--"]
         playsTheNextPodAdSendingErrors:@[@"https://example.com/PW1/error?reason=100"]];
}

- (void)test_adPodWrapperTargetWithAdAndRootError_playsTheNextPodAd {
    NSString *target = @"<VAST version=\"4.2\"><Error><![CDATA[https://example.com/root/error?reason=[ERRORCODE]]]></Error></VAST>";
    target = [target stringByReplacingOccurrencesOfString:@"</VAST>" withString:[[self inLineAdXMLNamed:@"T1" sequence:0 mediaType:@"video/mp4"] stringByAppendingString:@"</VAST>"]];
    [self verifyAdPodWrapperWithTagURI:[self fileURLStringForVAST:target]
         playsTheNextPodAdSendingErrors:@[@"https://example.com/PW1/error?reason=101", @"https://example.com/T1/error?reason=101"]];
}

- (void)test_adPodWrapperChainOverTheWrapperLimit_playsTheNextPodAd_sendsWrapperLimitReachedToEveryWrapper {
    NSString *tagURI = [self fileURLStringForVAST:[self VASTStringWithAds:@[[self wrapperAdXMLNamed:@"W6" sequence:0 tagURI:[self missingFileURLString]]]]];
    NSMutableArray<NSString *> *expectedErrors = [NSMutableArray arrayWithObjects:@"https://example.com/PW1/error?reason=302", @"https://example.com/W6/error?reason=302", nil];
    for (NSInteger i = 5; i >= 1; i--) {
        NSString *name = [NSString stringWithFormat:@"W%ld", (long)i];
        tagURI = [self fileURLStringForVAST:[self VASTStringWithAds:@[[self wrapperAdXMLNamed:name sequence:0 tagURI:tagURI]]]];
        [expectedErrors addObject:[NSString stringWithFormat:@"https://example.com/%@/error?reason=302", name]];
    }
    [self verifyAdPodWrapperWithTagURI:tagURI playsTheNextPodAdSendingErrors:expectedErrors];
}

- (void)test_adPodWrapperChainFails_anAdPassedOverInTheChain_getsNoSupportedMediaFile {
    // The middle response plays its Wrapper because its InLine Ad can't be played, then the Wrapper's target fails.
    NSString *middle = [self fileURLStringForVAST:[self VASTStringWithAds:@[[self inLineAdXMLNamed:@"MV" sequence:0 mediaType:@"application/javascript"],
                                                                            [self wrapperAdXMLNamed:@"MW" sequence:0 tagURI:[self missingFileURLString]]]]];
    [self verifyAdPodWrapperWithTagURI:middle
         playsTheNextPodAdSendingErrors:@[@"https://example.com/PW1/error?reason=300", @"https://example.com/MW/error?reason=300", @"https://example.com/MV/error?reason=403"]];
}

- (void)test_adPodWrapperTargetCannotBeFetched_playsAStandAloneAdBeforeTheNextPodAd {
    StalledVideoVASTPlayerViewController *controller = [self controllerPlayingMarkup:[self VASTStringWithAds:@[[self wrapperAdXMLNamed:@"PW1" sequence:1 tagURI:[self missingFileURLString]],
                                                                                                              [self inLineAdXMLNamed:@"PI2" sequence:2 mediaType:@"video/mp4"],
                                                                                                              [self inLineAdXMLNamed:@"S1" sequence:0 mediaType:@"video/mp4"]]]
                                                                            adFormat:HyBidAdFormatInterstitial];

    XCTAssertEqualObjects(controller.videoURL.absoluteString, @"https://example.com/S1/video.mp4");
    XCTAssertEqualObjects(controller.recordingProcessor.sentURLs, (@[@"https://example.com/PW1/error?reason=300", @"https://example.com/S1/impression"]));
    [controller close];
}

- (void)test_twoAdPodWrappersFail_playsTheThirdPodAd_sendsEachWrapperItsError {
    StalledVideoVASTPlayerViewController *controller = [self controllerPlayingMarkup:[self VASTStringWithAds:@[[self wrapperAdXMLNamed:@"PW1" sequence:1 tagURI:[self missingFileURLString]],
                                                                                                              [self wrapperAdXMLNamed:@"PW2" sequence:2 tagURI:[self fileURLStringForVAST:@"<VAST version=\"4.2\"></VAST>"]],
                                                                                                              [self inLineAdXMLNamed:@"PI3" sequence:3 mediaType:@"video/mp4"]]]
                                                                            adFormat:HyBidAdFormatInterstitial];

    XCTAssertEqualObjects(controller.videoURL.absoluteString, @"https://example.com/PI3/video.mp4");
    XCTAssertEqualObjects(controller.recordingProcessor.sentURLs, (@[@"https://example.com/PW1/error?reason=300", @"https://example.com/PW2/error?reason=303", @"https://example.com/PI3/impression"]));
    [controller close];
}

// Parses the VAST the way the ad request does. The load must fail, so the parser returns no model.
- (HyBidVASTParserError *)parserErrorOfFailedVASTString:(NSString *)vast {
    HyBidVASTParser *parser = [[HyBidVASTParser alloc] init];
    XCTestExpectation *parsed = [self expectationWithDescription:@"parsed"];
    __block HyBidVASTParserError *parserError = nil;

    [parser parseWithData:[vast dataUsingEncoding:NSUTF8StringEncoding] completion:^(HyBidVASTModel *model, HyBidVASTParserError *error) {
        XCTAssertNil(model);
        parserError = error;
        [parsed fulfill];
    }];
    [self waitForExpectations:@[parsed] timeout:5];
    return parserError;
}

- (void)test_twoAdPodWrappersFailWithoutAnotherAd_requestFailsWithEachWrapperItsError {
    // The second target fails the syntax check, which used to drop the model holding the first Wrapper's error.
    // VMI-1842: PW1's target can't be loaded, 300. PW2's is broken, 100.
    NSString *vast = [self VASTStringWithAds:@[[self wrapperAdXMLNamed:@"PW1" sequence:1 tagURI:[self missingFileURLString]],
                                               [self wrapperAdXMLNamed:@"PW2" sequence:2 tagURI:[self fileURLStringForVAST:@"<VAST version=\"4.2\"><Ad><InLine>"]]]];

    HyBidVASTParserError *error = [self parserErrorOfFailedVASTString:vast];
    XCTAssertEqualObjects([NSSet setWithArray:error.errorTagURLs], ([NSSet setWithArray:@[@"https://example.com/PW1/error?reason=300", @"https://example.com/PW2/error?reason=100"]]));
}

- (void)test_twoAdPodWrappersFailWithoutAnotherAd_loadedFromURL_requestFailsWithEachWrapperItsError {
    // The player loads a VAST URL through parseWithUrl:, which has to end an emptied Pod the same way.
    NSString *vast = [self VASTStringWithAds:@[[self wrapperAdXMLNamed:@"PW1" sequence:1 tagURI:[self missingFileURLString]],
                                               [self wrapperAdXMLNamed:@"PW2" sequence:2 tagURI:[self fileURLStringForVAST:@"<VAST version=\"4.2\"><Ad><InLine>"]]]];
    HyBidVASTParser *parser = [[HyBidVASTParser alloc] init];
    XCTestExpectation *parsed = [self expectationWithDescription:@"parsed"];
    __block HyBidVASTModel *parsedModel = nil;
    __block HyBidVASTParserError *parserError = nil;

    [parser parseWithUrl:[NSURL URLWithString:[self fileURLStringForVAST:vast]] completion:^(HyBidVASTModel *model, HyBidVASTParserError *error) {
        parsedModel = model;
        parserError = error;
        [parsed fulfill];
    }];
    [self waitForExpectations:@[parsed] timeout:5];

    XCTAssertNil(parsedModel);
    XCTAssertEqual(parserError.parserErrorType, HyBidVASTParserError_NoAdResponse);
    XCTAssertEqualObjects([NSSet setWithArray:parserError.errorTagURLs], ([NSSet setWithArray:@[@"https://example.com/PW1/error?reason=300", @"https://example.com/PW2/error?reason=100"]]));
}

- (void)test_adPodWrappersAroundAnUnplayableFirstPodAdFail_requestFailsWithEachWrapperAndPassedOverAdError {
    // P1 is passed over for each Wrapper, so its 403 goes out with the Wrappers' errors and no Ad is left to play.
    NSString *vast = [self VASTStringWithAds:@[[self inLineAdXMLNamed:@"P1" sequence:1 mediaType:@"application/javascript"],
                                               [self wrapperAdXMLNamed:@"PW2" sequence:2 tagURI:[self missingFileURLString]],
                                               [self wrapperAdXMLNamed:@"PW3" sequence:3 tagURI:[self missingFileURLString]]]];

    HyBidVASTParserError *error = [self parserErrorOfFailedVASTString:vast];
    XCTAssertEqualObjects([NSSet setWithArray:error.errorTagURLs], ([NSSet setWithArray:@[@"https://example.com/PW2/error?reason=300", @"https://example.com/PW3/error?reason=300", @"https://example.com/P1/error?reason=403"]]));
    XCTAssertEqual(error.errorTagURLs.count, 3);
}

- (void)test_adPodWrapperToAPodWhoseWrappersAllFail_playsTheNextPodAd_sendsTheFetchErrorToEveryWrapper {
    NSString *target = [self fileURLStringForVAST:[self VASTStringWithAds:@[[self wrapperAdXMLNamed:@"NW1" sequence:1 tagURI:[self missingFileURLString]],
                                                                            [self wrapperAdXMLNamed:@"NW2" sequence:2 tagURI:[self missingFileURLString]]]]];
    [self verifyAdPodWrapperWithTagURI:target
         playsTheNextPodAdSendingErrors:@[@"https://example.com/PW1/error?reason=300", @"https://example.com/NW1/error?reason=300", @"https://example.com/NW2/error?reason=300"]];
}

- (void)test_adPodWrapperToAPodWhoseWrappersAllFail_anAdPassedOverForThem_getsNoSupportedMediaFile {
    NSString *target = [self fileURLStringForVAST:[self VASTStringWithAds:@[[self wrapperAdXMLNamed:@"NW1" sequence:1 tagURI:[self missingFileURLString]],
                                                                            [self wrapperAdXMLNamed:@"NW2" sequence:2 tagURI:[self missingFileURLString]],
                                                                            [self inLineAdXMLNamed:@"NS" sequence:0 mediaType:@"application/javascript"]]]];
    [self verifyAdPodWrapperWithTagURI:target
         playsTheNextPodAdSendingErrors:@[@"https://example.com/PW1/error?reason=300", @"https://example.com/NW1/error?reason=300", @"https://example.com/NW2/error?reason=300", @"https://example.com/NS/error?reason=403"]];
}

- (void)test_loadWithVastString_twoAdPodWrappersFailWithoutAnotherAd_sendsEachWrapperItsErrorAndFails {
    LoadFailureRecordingDelegate *delegate = [[LoadFailureRecordingDelegate alloc] init];
    RecordingProcessorVASTPlayerViewController *controller = [self loadVASTStringAndWait:[self VASTStringWithAds:@[[self wrapperAdXMLNamed:@"PW1" sequence:1 tagURI:[self missingFileURLString]],
                                                                                                                [self wrapperAdXMLNamed:@"PW2" sequence:2 tagURI:[self fileURLStringForVAST:@"<VAST version=\"4.2\"><Ad><InLine>"]]]]
                                                                                delegate:delegate];

    XCTAssertEqual(delegate.failureCount, 1);
    // VMI-1842: PW1's target can't be loaded, 300. PW2's is broken, 100.
    XCTAssertEqualObjects(controller.recordingProcessor.sentURLs, (@[@"https://example.com/PW2/error?reason=100", @"https://example.com/PW1/error?reason=300"]));
}

- (void)test_loadWithVastString_podWrapperTimesOutThenNextCannotBeFetched_sendsEachWrapperItsErrorAndFails {
    [self registerFailingWrapperTargetURLProtocol];
    LoadFailureRecordingDelegate *delegate = [[LoadFailureRecordingDelegate alloc] init];
    RecordingProcessorVASTPlayerViewController *controller = [self loadVASTStringAndWait:[self VASTStringWithAds:@[[self wrapperAdXMLNamed:@"PW1" sequence:1 tagURI:@"https://failing.vmi1842.test/timeout"],
                                                                                                                [self wrapperAdXMLNamed:@"PW2" sequence:2 tagURI:[self missingFileURLString]]]]
                                                                                delegate:delegate];

    XCTAssertEqual(delegate.failureCount, 1);
    XCTAssertEqualObjects(controller.recordingProcessor.sentURLs, (@[@"https://example.com/PW2/error?reason=300", @"https://example.com/PW1/error?reason=301"]));
}

- (void)test_standAloneWrapperTargetFirstAdUnplayable_playsTheNextAd_sendsNoSupportedMediaFileToTheFirstAd {
    // The passed-over Ad is in the fetched document, not in the response.
    NSString *target = [self fileURLStringForVAST:[self VASTStringWithAds:@[[self inLineAdXMLNamed:@"V1" sequence:0 mediaType:@"application/javascript"],
                                                                            [self inLineAdXMLNamed:@"V2" sequence:0 mediaType:@"video/mp4"]]]];
    StalledVideoVASTPlayerViewController *controller = [self controllerPlayingMarkup:[self VASTStringWithAds:@[[self wrapperAdXMLNamed:@"W" sequence:0 tagURI:target]]]
                                                                            adFormat:HyBidAdFormatInterstitial];

    XCTAssertEqualObjects(controller.videoURL.absoluteString, @"https://example.com/V2/video.mp4");
    NSArray *sentErrors = [controller.recordingProcessor.sentURLs filteredArrayUsingPredicate:[NSPredicate predicateWithFormat:@"SELF CONTAINS '/error'"]];
    XCTAssertEqualObjects(sentErrors, @[@"https://example.com/V1/error?reason=403"]);
    [controller close];
}

- (void)test_loadWithVastString_adPodWrapperTargetCannotBeFetched_playsTheNextPodAd {
    StalledVideoVASTPlayerViewController *controller = [[StalledVideoVASTPlayerViewController alloc] initPlayerWithAdModel:[self adWithRemoteConfigs:@{} hasEndCard:NO]
                                                                                                             withAdFormat:HyBidAdFormatInterstitial];
    controller.currentState = kPNLiteVASTPlayerStateIdle;

    [controller loadWithVastString:[self VASTStringWithAds:@[[self wrapperAdXMLNamed:@"PW1" sequence:1 tagURI:[self missingFileURLString]],
                                                             [self inLineAdXMLNamed:@"PI2" sequence:2 mediaType:@"video/mp4"]]]];

    XCTNSPredicateExpectation *loaded = [[XCTNSPredicateExpectation alloc] initWithPredicate:[NSPredicate predicateWithFormat:@"videoURL != nil"] object:controller];
    [self waitForExpectations:@[loaded] timeout:5];
    XCTAssertEqualObjects(controller.videoURL.absoluteString, @"https://example.com/PI2/video.mp4");
    XCTAssertEqualObjects(controller.recordingProcessor.sentURLs, @[@"https://example.com/PW1/error?reason=300"]);
    [controller close];
}

- (void)test_parser_adPodWithoutAnotherPlayableAd_wrapperTargetCannotBeFetched_failsAsBefore {
    NSString *vast = [self VASTStringWithAds:@[[self wrapperAdXMLNamed:@"PW1" sequence:1 tagURI:[self missingFileURLString]],
                                               [self inLineAdXMLNamed:@"PI2" sequence:2 mediaType:@"application/javascript"]]];
    HyBidVASTParser *parser = [[HyBidVASTParser alloc] init];
    XCTestExpectation *parsed = [self expectationWithDescription:@"parsed"];

    [parser parseWithData:[vast dataUsingEncoding:NSUTF8StringEncoding] completion:^(HyBidVASTModel *model, HyBidVASTParserError *error) {
        // VMI-1842: the load fails with the Wrapper's 300.
        XCTAssertEqual(error.parserErrorType, HyBidVASTParserError_WrapperRequestFailed);
        XCTAssertNil(model);
        XCTAssertEqualObjects(error.errorTagURLs, @[@"https://example.com/PW1/error?reason=[ERRORCODE]"]);
        [parsed fulfill];
    }];
    [self waitForExpectations:@[parsed] timeout:5];
}

- (void)test_parser_standAloneWrapperTargetCannotBeFetched_doesNotPlayAnotherAd {
    // Without a Pod this is fallbackOnNoAd (VMI-1896), not handled here. W2 could play, so it must not even be fetched.
    NSString *vast = [self VASTStringWithAds:@[[self wrapperAdXMLNamed:@"W1" sequence:0 tagURI:[self missingFileURLString]],
                                               [self wrapperAdXMLNamed:@"W2" sequence:0 tagURI:[self playableTargetURLStringNamed:@"T2"]]]];
    HyBidVASTParser *parser = [[HyBidVASTParser alloc] init];
    XCTestExpectation *parsed = [self expectationWithDescription:@"parsed"];

    [parser parseWithData:[vast dataUsingEncoding:NSUTF8StringEncoding] completion:^(HyBidVASTModel *model, HyBidVASTParserError *error) {
        // VMI-1842: the load fails with the Wrapper's 300.
        XCTAssertEqual(error.parserErrorType, HyBidVASTParserError_WrapperRequestFailed);
        XCTAssertNil(model);
        XCTAssertEqualObjects(error.errorTagURLs, @[@"https://example.com/W1/error?reason=[ERRORCODE]"]);
        [parsed fulfill];
    }];
    [self waitForExpectations:@[parsed] timeout:5];
}

- (void)test_adPodWrapperTargetCannotBeFetched_reloadedFromTheCache_sendsTheErrorOnce {
    HyBidAd *ad = [self adFromCustomMarkupAndWait:[self VASTStringWithAds:@[[self wrapperAdXMLNamed:@"PW1" sequence:1 tagURI:[self missingFileURLString]],
                                                                            [self inLineAdXMLNamed:@"PI2" sequence:2 mediaType:@"video/mp4"]]]];
    NSMutableArray<NSString *> *sentURLs = [NSMutableArray array];
    for (NSUInteger i = 0; i < 2; i++) {
        StalledVideoVASTPlayerViewController *controller = [[StalledVideoVASTPlayerViewController alloc] initPlayerWithAdModel:ad withAdFormat:HyBidAdFormatInterstitial];
        controller.currentState = kPNLiteVASTPlayerStateIdle;
        [controller loadWithVideoAdCacheItem:ad.videoAdCacheItem];
        XCTAssertEqualObjects(controller.videoURL.absoluteString, @"https://example.com/PI2/video.mp4");
        [sentURLs addObjectsFromArray:controller.recordingProcessor.sentURLs ?: @[]];
        [controller close];
    }

    XCTAssertEqualObjects(sentURLs, @[@"https://example.com/PW1/error?reason=300"]);
}

- (void)test_adPodWrapperToAPodWhoseWrappersAllFail_theAdPassedOverForThemInThePod_getsNoSupportedMediaFile {
    // NP1 is the Ad the emptied Pod reports on. PW1 falls back to PI2, so NP1 was passed over and gets 403, not PW1's 300.
    NSString *target = [self fileURLStringForVAST:[self VASTStringWithAds:@[[self inLineAdXMLNamed:@"NP1" sequence:1 mediaType:@"application/javascript"],
                                                                            [self wrapperAdXMLNamed:@"NW2" sequence:2 tagURI:[self missingFileURLString]],
                                                                            [self wrapperAdXMLNamed:@"NW3" sequence:3 tagURI:[self missingFileURLString]]]]];
    [self verifyAdPodWrapperWithTagURI:target
         playsTheNextPodAdSendingErrors:@[@"https://example.com/PW1/error?reason=300", @"https://example.com/NW2/error?reason=300", @"https://example.com/NW3/error?reason=300", @"https://example.com/NP1/error?reason=403"]];
}

// MARK: Ads passed over get the code of why they can't be played, as a played Ad does (VMI-1913)

// An InLine Ad that only has a NonLinear, the player only plays Linear (201).
- (NSString *)nonLinearOnlyAdXMLNamed:(NSString *)name sequence:(NSUInteger)sequence {
    return [NSString stringWithFormat:@"<Ad id=\"%@\"%@><InLine>"
            "<AdSystem>Test</AdSystem><AdTitle>%@</AdTitle>"
            "<Error><![CDATA[https://example.com/%@/error?reason=[ERRORCODE]]]></Error>"
            "<Impression><![CDATA[https://example.com/%@/impression]]></Impression>"
            "<Creatives><Creative><NonLinearAds><NonLinear width=\"320\" height=\"50\" minSuggestedDuration=\"00:00:10\">"
            "<StaticResource creativeType=\"image/png\"><![CDATA[https://example.com/%@/banner.png]]></StaticResource>"
            "</NonLinear></NonLinearAds></Creative></Creatives></InLine></Ad>",
            name, sequence > 0 ? [NSString stringWithFormat:@" sequence=\"%lu\"", (unsigned long)sequence] : @"",
            name, name, name, name];
}

// An InLine Ad without <Creatives>, invalid VAST (101).
- (NSString *)inLineAdWithoutCreativesXMLNamed:(NSString *)name sequence:(NSUInteger)sequence {
    return [NSString stringWithFormat:@"<Ad id=\"%@\"%@><InLine>"
            "<AdSystem>Test</AdSystem><AdTitle>%@</AdTitle>"
            "<Error><![CDATA[https://example.com/%@/error?reason=[ERRORCODE]]]></Error>"
            "<Impression><![CDATA[https://example.com/%@/impression]]></Impression>"
            "</InLine></Ad>",
            name, sequence > 0 ? [NSString stringWithFormat:@" sequence=\"%lu\"", (unsigned long)sequence] : @"",
            name, name, name];
}

- (void)verifyPodWithFirstAd:(NSString *)firstAd playsTheNextPodAdSendingError:(NSString *)expectedError {
    [self verifyPodWithVersion:@"3.0" firstAd:firstAd playsTheNextPodAdSendingError:expectedError];
}

- (void)verifyPodWithVersion:(NSString *)version firstAd:(NSString *)firstAd playsTheNextPodAdSendingError:(NSString *)expectedError {
    StalledVideoVASTPlayerViewController *controller = [self controllerPlayingMarkup:[self VASTStringWithVersion:version ads:@[firstAd, [self inLineAdXMLNamed:@"PI2" sequence:2 mediaType:@"video/mp4"]]]
                                                                            adFormat:HyBidAdFormatInterstitial];

    XCTAssertEqualObjects(controller.videoURL.absoluteString, @"https://example.com/PI2/video.mp4");
    XCTAssertEqualObjects(controller.recordingProcessor.sentURLs, (@[expectedError, @"https://example.com/PI2/impression"]));
    [controller close];
}

- (void)test_podAdWithNonLinearOnly_passedOver_gets201 {
    [self verifyPodWithFirstAd:[self nonLinearOnlyAdXMLNamed:@"P1" sequence:1]
  playsTheNextPodAdSendingError:@"https://example.com/P1/error?reason=201"];
}

- (void)test_podAdWithoutCreatives_passedOver_gets101 {
    [self verifyPodWithFirstAd:[self inLineAdWithoutCreativesXMLNamed:@"P1" sequence:1]
  playsTheNextPodAdSendingError:@"https://example.com/P1/error?reason=101"];
}

// An InLine Ad with only CompanionAds, invalid VAST per VAST 4.2 3.12 (101).
- (NSString *)companionAdsOnlyAdXMLNamed:(NSString *)name sequence:(NSUInteger)sequence {
    return [NSString stringWithFormat:@"<Ad id=\"%@\" sequence=\"%lu\"><InLine>"
            "<AdSystem>Test</AdSystem><AdTitle>%@</AdTitle>"
            "<Error><![CDATA[https://example.com/%@/error?reason=[ERRORCODE]]]></Error>"
            "<Impression><![CDATA[https://example.com/%@/impression]]></Impression>"
            "<Creatives><Creative><CompanionAds><Companion width=\"300\" height=\"250\">"
            "<StaticResource creativeType=\"image/png\"><![CDATA[https://example.com/%@/companion.png]]></StaticResource>"
            "</Companion></CompanionAds></Creative></Creatives></InLine></Ad>",
            name, (unsigned long)sequence, name, name, name, name];
}

- (void)test_podAdWithCompanionAdsOnly_passedOver_gets101 {
    [self verifyPodWithVersion:@"4.2" firstAd:[self companionAdsOnlyAdXMLNamed:@"P1" sequence:1]
  playsTheNextPodAdSendingError:@"https://example.com/P1/error?reason=101"];
}

// VAST 3.0 has no rule that an InLine needs a Linear or NonLinearAds, so the Ad is valid there: 201.
- (void)test_vast3PodAdWithCompanionAdsOnly_passedOver_gets201 {
    [self verifyPodWithVersion:@"3.0" firstAd:[self companionAdsOnlyAdXMLNamed:@"P1" sequence:1]
  playsTheNextPodAdSendingError:@"https://example.com/P1/error?reason=201"];
}

- (void)test_twoPodAdsPassedOverForDifferentReasons_eachGetsItsOwnCode {
    StalledVideoVASTPlayerViewController *controller = [self controllerPlayingMarkup:[self VASTStringWithVersion:@"4.2" ads:@[[self nonLinearOnlyAdXMLNamed:@"P1" sequence:1],
                                                                                                             [self companionAdsOnlyAdXMLNamed:@"P2" sequence:2],
                                                                                                             [self inLineAdXMLNamed:@"PI3" sequence:3 mediaType:@"video/mp4"]]]
                                                                            adFormat:HyBidAdFormatInterstitial];

    XCTAssertEqualObjects(controller.videoURL.absoluteString, @"https://example.com/PI3/video.mp4");
    NSArray *sentURLs = controller.recordingProcessor.sentURLs;
    NSArray *expectedErrors = @[@"https://example.com/P1/error?reason=201", @"https://example.com/P2/error?reason=101"];
    XCTAssertEqualObjects([NSSet setWithArray:[sentURLs filteredArrayUsingPredicate:[NSPredicate predicateWithFormat:@"SELF CONTAINS '/error'"]]], [NSSet setWithArray:expectedErrors]);
    XCTAssertEqual(sentURLs.count, 3);
    XCTAssertEqualObjects(sentURLs.lastObject, @"https://example.com/PI3/impression");
    [controller close];
}

- (void)test_adPodWrapperTargetWithNonLinearOnly_playsTheNextPodAd_sends201ToTheWrapperAndItsAd {
    [self verifyAdPodWrapperWithTagURI:[self fileURLStringForVAST:[self VASTStringWithAds:@[[self nonLinearOnlyAdXMLNamed:@"T1" sequence:0]]]]
         playsTheNextPodAdSendingErrors:@[@"https://example.com/PW1/error?reason=201", @"https://example.com/T1/error?reason=201"]];
}

- (void)test_adPodWrapperTargetWithoutCreatives_playsTheNextPodAd_sends101ToTheWrapperAndItsAd {
    [self verifyAdPodWrapperWithTagURI:[self fileURLStringForVAST:[self VASTStringWithAds:@[[self inLineAdWithoutCreativesXMLNamed:@"T1" sequence:0]]]]
         playsTheNextPodAdSendingErrors:@[@"https://example.com/PW1/error?reason=101", @"https://example.com/T1/error?reason=101"]];
}

- (void)test_adPodWrapperTargetWithEmptyAd_playsTheNextPodAd_sends101NotNoAd {
    // An <Ad> without InLine or Wrapper is an Ad, so it is invalid VAST (101), not a response without Ads (303).
    [self verifyAdPodWrapperWithTagURI:[self fileURLStringForVAST:[self VASTStringWithAds:@[@"<Ad id=\"T1\"></Ad>"]]]
         playsTheNextPodAdSendingErrors:@[@"https://example.com/PW1/error?reason=101"]];
}

- (void)test_adPodWrapperTargetIsEmptyVAST_playsTheNextPodAd_stillSendsNoAdsAfterWrapper {
    [self verifyAdPodWrapperWithTagURI:[self fileURLStringForVAST:[self VASTStringWithAds:@[]]]
         playsTheNextPodAdSendingErrors:@[@"https://example.com/PW1/error?reason=303"]];
}

- (void)test_adPodWrapperChainFails_aNonLinearOnlyAdPassedOverInTheChain_gets201 {
    NSString *middle = [self fileURLStringForVAST:[self VASTStringWithAds:@[[self nonLinearOnlyAdXMLNamed:@"MV" sequence:0],
                                                                            [self wrapperAdXMLNamed:@"MW" sequence:0 tagURI:[self missingFileURLString]]]]];
    [self verifyAdPodWrapperWithTagURI:middle
         playsTheNextPodAdSendingErrors:@[@"https://example.com/PW1/error?reason=300", @"https://example.com/MW/error?reason=300", @"https://example.com/MV/error?reason=201"]];
}

- (void)test_adPodWrapperToAPodWhoseWrappersAllFail_theNonLinearOnlyAdPassedOverForThemInThePod_gets201 {
    NSString *target = [self fileURLStringForVAST:[self VASTStringWithAds:@[[self nonLinearOnlyAdXMLNamed:@"NP1" sequence:1],
                                                                            [self wrapperAdXMLNamed:@"NW2" sequence:2 tagURI:[self missingFileURLString]],
                                                                            [self wrapperAdXMLNamed:@"NW3" sequence:3 tagURI:[self missingFileURLString]]]]];
    [self verifyAdPodWrapperWithTagURI:target
         playsTheNextPodAdSendingErrors:@[@"https://example.com/PW1/error?reason=300", @"https://example.com/NW2/error?reason=300", @"https://example.com/NW3/error?reason=300", @"https://example.com/NP1/error?reason=201"]];
}

- (void)test_adPodWrappersAroundUnplayableFirstPodAdsFail_requestFailsWithEachPassedOverAdsOwnCode {
    // P1 is the Ad the failed load reports on, P2 is passed over too. Each gets its own code, not 403.
    NSString *vast = [self VASTStringWithAds:@[[self nonLinearOnlyAdXMLNamed:@"P1" sequence:1],
                                               [self inLineAdWithoutCreativesXMLNamed:@"P2" sequence:2],
                                               [self wrapperAdXMLNamed:@"PW3" sequence:3 tagURI:[self missingFileURLString]],
                                               [self wrapperAdXMLNamed:@"PW4" sequence:4 tagURI:[self missingFileURLString]]]];

    HyBidVASTParserError *error = [self parserErrorOfFailedVASTString:vast];
    XCTAssertEqualObjects([NSSet setWithArray:error.errorTagURLs], ([NSSet setWithArray:@[@"https://example.com/PW3/error?reason=300", @"https://example.com/PW4/error?reason=300",
                                                                                          @"https://example.com/P1/error?reason=201", @"https://example.com/P2/error?reason=101"]]));
    XCTAssertEqual(error.errorTagURLs.count, 4);
}

- (void)test_twoAdPodWrappersFailWithoutAnotherAd_theFirstWithoutAnErrorURL_requestFailsWithTheSecondWrappersError {
    // <Error> is optional, so the earlier failure is known without its URLs.
    NSString *firstWrapper = [[self wrapperAdXMLNamed:@"PW1" sequence:1 tagURI:[self missingFileURLString]]
                              stringByReplacingOccurrencesOfString:@"<Error><![CDATA[https://example.com/PW1/error?reason=[ERRORCODE]]]></Error>" withString:@""];
    NSString *vast = [self VASTStringWithAds:@[firstWrapper, [self wrapperAdXMLNamed:@"PW2" sequence:2 tagURI:[self missingFileURLString]]]];

    HyBidVASTParserError *error = [self parserErrorOfFailedVASTString:vast];
    XCTAssertEqualObjects(error.errorTagURLs, @[@"https://example.com/PW2/error?reason=300"]);
}

- (void)test_standAloneWrapperToAPodWhoseWrappersAllFail_requestFailsWithEveryWrappersError {
    NSString *target = [self fileURLStringForVAST:[self VASTStringWithAds:@[[self wrapperAdXMLNamed:@"NW1" sequence:1 tagURI:[self missingFileURLString]],
                                                                            [self wrapperAdXMLNamed:@"NW2" sequence:2 tagURI:[self missingFileURLString]]]]];
    NSString *vast = [self VASTStringWithAds:@[[self wrapperAdXMLNamed:@"W" sequence:0 tagURI:target]]];

    HyBidVASTParserError *error = [self parserErrorOfFailedVASTString:vast];
    XCTAssertEqualObjects([NSSet setWithArray:error.errorTagURLs], ([NSSet setWithArray:@[@"https://example.com/W/error?reason=300", @"https://example.com/NW1/error?reason=300", @"https://example.com/NW2/error?reason=300"]]));
    XCTAssertEqual(error.errorTagURLs.count, 3);
}

- (void)test_loadWithVastString_rootErrorWithoutAd_sends303ToTheRootError {
    // VMI-1842: every failed load sends the parser's Error URLs, not only a Pod left without an Ad.
    LoadFailureRecordingDelegate *delegate = [[LoadFailureRecordingDelegate alloc] init];
    RecordingProcessorVASTPlayerViewController *controller = [self loadVASTStringAndWait:@"<VAST version=\"4.2\"><Error><![CDATA[https://example.com/root/error?reason=[ERRORCODE]]]></Error></VAST>"
                                                                                delegate:delegate];

    XCTAssertEqual(delegate.failureCount, 1);
    XCTAssertEqualObjects(controller.recordingProcessor.sentURLs, @[@"https://example.com/root/error?reason=303"]);
}

- (void)test_adPodWrapperTargetCutOffInsideItsSecondCDATA_playsTheNextPodAd {
    // The XML reader must not run past the end of a CDATA that follows another one and isn't closed.
    [self verifyAdPodWrapperWithTagURI:[self fileURLStringForVAST:@"<VAST><Error><![CDATA[a]]><![CDATA[b"]
         playsTheNextPodAdSendingErrors:@[@"https://example.com/PW1/error?reason=100"]];
}

- (void)test_adPodWrapperTargetCutOffInsideACDATAInAnAttribute_playsTheNextPodAd {
    [self verifyAdPodWrapperWithTagURI:[self fileURLStringForVAST:@"<VAST><Ad id=\"<![CDATA[a"]
         playsTheNextPodAdSendingErrors:@[@"https://example.com/PW1/error?reason=100"]];
}

- (void)assertHostGivesPlayerItsSafeAreaInsets:(UIViewController *)host adFormat:(HyBidAdFormatForVASTPlayer)adFormat {
    UIWindowScene *scene = nil;
    for (UIScene *connected in UIApplication.sharedApplication.connectedScenes) {
        if ([connected isKindOfClass:[UIWindowScene class]]) { scene = (UIWindowScene *)connected; break; }
    }
    UIWindow *window = scene ? [[UIWindow alloc] initWithWindowScene:scene] : [[UIWindow alloc] initWithFrame:UIScreen.mainScreen.bounds];
    window.frame = CGRectMake(0, 0, 400, 800);
    host.additionalSafeAreaInsets = UIEdgeInsetsMake(40, 10, 20, 10);
    window.rootViewController = host;
    window.hidden = NO;
    NSString *vast = [self vastInlineXMLWithSkipOffset:@"00:00:05" duration:@"00:00:30"];
    HyBidAd *ad = [[HyBidAd alloc] initWithAssetGroup:15 withAdContent:vast withAdType:kHyBidAdTypeVideo];
    PNLiteVASTPlayerViewController *player = [[PNLiteVASTPlayerViewController alloc] initPlayerWithAdModel:ad withAdFormat:adFormat];

    [(id<PNLiteVASTPlayerViewControllerDelegate>)host vastPlayerDidFinishLoading:player];
    [window layoutIfNeeded];

    XCTAssertEqual(player.parentViewController, host);
    XCTAssertEqual(player.view.superview, [host valueForKey:@"playerContainer"]);
    UIEdgeInsets hostInsets = host.view.safeAreaInsets;
    UIEdgeInsets playerInsets = player.view.safeAreaInsets;
    XCTAssertGreaterThanOrEqual(hostInsets.top, 40);
    XCTAssertEqualWithAccuracy(playerInsets.top, hostInsets.top, 0.5);
    XCTAssertEqualWithAccuracy(playerInsets.left, hostInsets.left, 0.5);
    XCTAssertEqualWithAccuracy(playerInsets.bottom, hostInsets.bottom, 0.5);
    XCTAssertEqualWithAccuracy(playerInsets.right, hostInsets.right, 0.5);

    window.hidden = YES;
}

- (void)test_interstitialHost_embeddedPlayer_getsTheHostsSafeAreaInsets {
    [self assertHostGivesPlayerItsSafeAreaInsets:[[PNLiteVASTPlayerInterstitialViewController alloc] init]
                                        adFormat:HyBidAdFormatInterstitial];
}

- (void)test_rewardedHost_embeddedPlayer_getsTheHostsSafeAreaInsets {
    [self assertHostGivesPlayerItsSafeAreaInsets:[[PNLiteVASTPlayerRewardedViewController alloc] init]
                                        adFormat:HyBidAdFormatRewarded];
}

- (void)test_fullScreenPlayer_viewDidDisappear_keepsCloseAndCloseLinearForClose {
    for (NSNumber *format in @[@(HyBidAdFormatInterstitial), @(HyBidAdFormatRewarded)]) {
        HyBidAd *ad = [self adWithRemoteConfigs:@{} hasEndCard:YES];
        InstrumentedVASTPlayerViewController *player = [[InstrumentedVASTPlayerViewController alloc] initPlayerWithAdModel:ad withAdFormat:(HyBidAdFormatForVASTPlayer)format.intValue];
        [player setValue:@YES forKey:@"shown"];

        [player viewDidDisappear:NO];
        [player close];

        NSArray *expected = @[HyBidVASTAdTrackingEventType_close, HyBidVASTAdTrackingEventType_closeLinear];
        XCTAssertEqualObjects(player.trackedTypes, expected, @"format %@", format);
    }
}

- (HyBidEndCardView *)endCardViewWithRoot:(UIViewController *)root delegate:(EndCardCloseRecordingDelegate *)delegate {
    return [[HyBidEndCardView alloc] initWithDelegate:delegate
                                   withViewController:root
                                               withAd:[self adWithRemoteConfigs:@{} hasEndCard:YES]
                                           withVASTAd:nil
                                       isInterstitial:YES
                                        iconXposition:nil
                                        iconYposition:nil
                                       withSkipButton:NO
                          vastCompanionsClicksThrough:@[]
                         vastCompanionsClicksTracking:@[]
                              vastVideoClicksTracking:@[]];
}

- (void)test_endCardClose_rootIsAChildWithNothingOnTop_tellsTheDelegateWithoutDismissing {
    UIViewController *host = [[UIViewController alloc] init];
    PresentationStubViewController *player = [[PresentationStubViewController alloc] init];
    [host addChildViewController:player];
    [player didMoveToParentViewController:host];
    EndCardCloseRecordingDelegate *delegate = [[EndCardCloseRecordingDelegate alloc] init];
    HyBidEndCardView *endCard = [self endCardViewWithRoot:player delegate:delegate];

    [endCard close];

    XCTAssertEqual(player.dismissCount, 0);
    XCTAssertEqual(delegate.closeTappedCount, 1);
}

- (void)test_endCardClose_rootWithoutParent_stillDismissesIt {
    PresentationStubViewController *modal = [[PresentationStubViewController alloc] init];
    EndCardCloseRecordingDelegate *delegate = [[EndCardCloseRecordingDelegate alloc] init];
    HyBidEndCardView *endCard = [self endCardViewWithRoot:modal delegate:delegate];

    [endCard close];

    XCTAssertEqual(modal.dismissCount, 1);
    XCTAssertEqual(delegate.closeTappedCount, 1);
}

- (void)test_endCardClose_rootIsAChildWithAScreenOnTop_dismissesItFirstThenTellsTheDelegate {
    UIViewController *host = [[UIViewController alloc] init];
    PresentationStubViewController *player = [[PresentationStubViewController alloc] init];
    [host addChildViewController:player];
    [player didMoveToParentViewController:host];
    player.screenOnTop = [[UIViewController alloc] init];
    EndCardCloseRecordingDelegate *delegate = [[EndCardCloseRecordingDelegate alloc] init];
    HyBidEndCardView *endCard = [self endCardViewWithRoot:player delegate:delegate];

    [endCard close];

    XCTAssertEqual(player.dismissCount, 1);
    XCTAssertEqual(delegate.closeTappedCount, 0);
    XCTAssertNotNil(player.pendingDismissCompletion);
    if (player.pendingDismissCompletion) { player.pendingDismissCompletion(); }
    XCTAssertEqual(delegate.closeTappedCount, 1);
}

- (void)test_fullScreenPlayer_viewDidAppear_doesNotStartPlayback {
    for (NSNumber *format in @[@(HyBidAdFormatInterstitial), @(HyBidAdFormatRewarded)]) {
        HyBidAd *ad = [self adWithRemoteConfigs:@{} hasEndCard:YES];
        PNLiteVASTPlayerViewController *player = [[PNLiteVASTPlayerViewController alloc] initPlayerWithAdModel:ad withAdFormat:(HyBidAdFormatForVASTPlayer)format.intValue];
        player.currentState = kPNLiteVASTPlayerStatePause;
        [player setValue:@YES forKey:@"wantsToPlay"];

        [player viewDidAppear:NO];

        XCTAssertEqual(player.currentState, kPNLiteVASTPlayerStatePause, @"format %@", format);
        player.currentState = kPNLiteVASTPlayerStateIdle;
    }
}

- (void)test_muteButtonTopRight_staysInsideTheSafeArea {
    UIWindow *window = [[UIWindow alloc] initWithFrame:CGRectMake(0, 0, 430, 932)];
    UIViewController *host = [[UIViewController alloc] init];
    host.additionalSafeAreaInsets = UIEdgeInsetsMake(59, 0, 34, 0);
    window.rootViewController = host;
    window.hidden = NO;
    HyBidAd *ad = [self adWithRemoteConfigs:@{} hasEndCard:YES];
    PNLiteVASTPlayerViewController *player = [[PNLiteVASTPlayerViewController alloc] initPlayerWithAdModel:ad withAdFormat:HyBidAdFormatInterstitial];
    [player embedInParentViewController:host containerView:host.view];
    UIView *mute = [[UIView alloc] init];
    [player.view addSubview:mute];

    [player setViewPositionConstraints:mute position:kPNLiteVASTButtonPositionTopRight];
    [window layoutIfNeeded];

    CGRect safeArea = player.view.safeAreaLayoutGuide.layoutFrame;
    XCTAssertLessThanOrEqual(CGRectGetMaxX(mute.frame), CGRectGetMaxX(safeArea));
    XCTAssertGreaterThanOrEqual(CGRectGetMinY(mute.frame), CGRectGetMinY(safeArea));
    window.hidden = YES;
}

- (void)test_resumeAd_hostBeingDismissed_keepsThePlayerPaused {
    PresentationStubViewController *host = [[PresentationStubViewController alloc] init];
    host.dismissing = YES;
    UIWindow *window = [self windowShowingHost:host];
    HyBidAd *ad = [self adWithRemoteConfigs:@{} hasEndCard:YES];
    PNLiteVASTPlayerViewController *player = [[PNLiteVASTPlayerViewController alloc] initPlayerWithAdModel:ad withAdFormat:HyBidAdFormatInterstitial];
    [player embedInParentViewController:host containerView:host.view];
    player.currentState = kPNLiteVASTPlayerStatePause;
    player.shown = YES;

    [player resumeAd];

    XCTAssertEqual(player.currentState, kPNLiteVASTPlayerStatePause);
    player.currentState = kPNLiteVASTPlayerStateIdle;
    player.shown = NO;
    window.hidden = YES;
}

- (void)test_fullScreenPlayer_viewDidAppear_stylesTheCTA {
    for (NSNumber *format in @[@(HyBidAdFormatInterstitial), @(HyBidAdFormatRewarded)]) {
        HyBidAd *ad = [self adWithRemoteConfigs:@{} hasEndCard:YES];
        PNLiteVASTPlayerViewController *player = [[PNLiteVASTPlayerViewController alloc] initPlayerWithAdModel:ad withAdFormat:(HyBidAdFormatForVASTPlayer)format.intValue];
        [player loadViewIfNeeded];
        UIButton *cta = [player valueForKey:@"btnOpenOffer"];
        XCTAssertEqualObjects(cta.accessibilityIdentifier, @"openOfferButton", @"format %@", format);

        [player viewDidAppear:NO];

        XCTAssertTrue([cta.accessibilityIdentifier hasPrefix:@"openOfferButton_"], @"format %@: %@", format, cta.accessibilityIdentifier);
        player.currentState = kPNLiteVASTPlayerStateIdle;
    }
}

- (void)test_fullScreenPlayer_viewDidAppearAgain_stylesTheCTAOnce {
    HyBidAd *ad = [self adWithRemoteConfigs:@{} hasEndCard:YES];
    InstrumentedVASTPlayerViewController *player = [[InstrumentedVASTPlayerViewController alloc] initPlayerWithAdModel:ad withAdFormat:HyBidAdFormatInterstitial];
    [player loadViewIfNeeded];

    [player viewDidAppear:NO];
    [player viewDidAppear:NO];

    XCTAssertEqual(player.ctaStyleCount, 1);
    player.currentState = kPNLiteVASTPlayerStateIdle;
}

- (PNLiteVASTPlayerViewController *)shownFullScreenPlayerInHost:(UIViewController *)host format:(HyBidAdFormatForVASTPlayer)format state:(NSUInteger)state {
    HyBidAd *ad = [self adWithRemoteConfigs:@{} hasEndCard:YES];
    PNLiteVASTPlayerViewController *player = [[PNLiteVASTPlayerViewController alloc] initPlayerWithAdModel:ad withAdFormat:format];
    [player embedInParentViewController:host containerView:host.view];
    player.currentState = state;
    player.shown = YES;
    return player;
}

- (PNLiteVASTPlayerViewController *)stalledFullScreenPlayerInHost:(UIViewController *)host avPlayer:(AVPlayer *)avPlayer {
    PNLiteVASTPlayerViewController *player = [self shownFullScreenPlayerInHost:host format:HyBidAdFormatInterstitial state:kPNLiteVASTPlayerStatePlay];
    player.player = avPlayer;
    return player;
}

- (void)test_resumeAd_hostAlreadyDismissed_doesNotResumeOffScreen {
    AVPlayer *avPlayer = mock([AVPlayer class]);
    [given([avPlayer rate]) willReturnFloat:0.0f];
    UIViewController *dismissedHost = [[UIViewController alloc] init];
    PNLiteVASTPlayerViewController *player = [self stalledFullScreenPlayerInHost:dismissedHost avPlayer:avPlayer];

    [player resumeAd];

    [(AVPlayer *)verifyCount(avPlayer, never()) play];
    player.currentState = kPNLiteVASTPlayerStatePause;

    [player resumeAd];

    XCTAssertEqual(player.currentState, kPNLiteVASTPlayerStatePause);
    player.currentState = kPNLiteVASTPlayerStateIdle;
    player.shown = NO;
}

- (void)test_audioInterruptionEnded_hostCoveredByAFullScreenModal_staysPaused {
    PresentationStubViewController *host = [[PresentationStubViewController alloc] init];
    host.presenter = [[UIViewController alloc] init];
    InstrumentedVASTPlayerViewController *player = [self pausedStateRecordingPlayerWithFormat:HyBidAdFormatInterstitial host:host];

    [player handleAudioSessionInterruption:[self audioInterruptionEndedNotification]];

    XCTAssertEqual(player.requestedStates.count, 0);
    player.currentState = kPNLiteVASTPlayerStateIdle;
    player.shown = NO;
}

- (void)test_audioInterruptionEnded_hostOnScreen_resumesThePlayer {
    UIViewController *host = [[UIViewController alloc] init];
    UIWindow *window = [self windowShowingHost:host];
    InstrumentedVASTPlayerViewController *player = [self pausedStateRecordingPlayerWithFormat:HyBidAdFormatRewarded host:host];

    [player handleAudioSessionInterruption:[self audioInterruptionEndedNotification]];

    XCTAssertEqualObjects(player.requestedStates, @[@(kPNLiteVASTPlayerStatePlay)]);
    player.currentState = kPNLiteVASTPlayerStateIdle;
    player.shown = NO;
    window.hidden = YES;
}

- (void)test_audioInterruptionEnded_hostCoveredByAFullScreenModal_resumesWhenTheHostAppearsAgain {
    PresentationStubViewController *host = [[PresentationStubViewController alloc] init];
    host.presenter = [[UIViewController alloc] init];
    InstrumentedVASTPlayerViewController *player = [self pausedStateRecordingPlayerWithFormat:HyBidAdFormatInterstitial host:host];
    [player handleAudioSessionInterruption:[self audioInterruptionEndedNotification]];

    [player viewDidAppear:NO];
    [player viewDidAppear:NO];

    XCTAssertEqualObjects(player.requestedStates, @[@(kPNLiteVASTPlayerStatePlay)]);
    player.currentState = kPNLiteVASTPlayerStateIdle;
    player.shown = NO;
}

- (void)test_audioInterruptionBeganAgain_hostCoveredByAFullScreenModal_doesNotResumeWhenTheHostAppears {
    PresentationStubViewController *host = [[PresentationStubViewController alloc] init];
    host.presenter = [[UIViewController alloc] init];
    InstrumentedVASTPlayerViewController *player = [self pausedStateRecordingPlayerWithFormat:HyBidAdFormatInterstitial host:host];
    [player handleAudioSessionInterruption:[self audioInterruptionEndedNotification]];
    [player handleAudioSessionInterruption:[NSNotification notificationWithName:AVAudioSessionInterruptionNotification
                                                                         object:nil
                                                                       userInfo:@{AVAudioSessionInterruptionTypeKey: @(AVAudioSessionInterruptionTypeBegan)}]];

    [player viewDidAppear:NO];

    XCTAssertEqual(player.requestedStates.count, 0);
    player.currentState = kPNLiteVASTPlayerStateIdle;
    player.shown = NO;
}

- (void)test_audioInterruptionEnded_appSheetOnTop_resumesThePlayer {
    PresentationStubViewController *host = [[PresentationStubViewController alloc] init];
    UIWindow *window = [self windowShowingHost:host];
    InstrumentedVASTPlayerViewController *player = [self pausedStateRecordingPlayerWithFormat:HyBidAdFormatInterstitial host:host];
    host.screenOnTop = [[UIViewController alloc] init];

    [player handleAudioSessionInterruption:[self audioInterruptionEndedNotification]];

    XCTAssertEqualObjects(player.requestedStates, @[@(kPNLiteVASTPlayerStatePlay)]);
    player.currentState = kPNLiteVASTPlayerStateIdle;
    player.shown = NO;
    window.hidden = YES;
}

- (void)test_audioInterruptionEnded_adScreenOnTop_staysPaused {
    UIViewController *host = [[UIViewController alloc] init];
    UIWindow *window = [self windowShowingHost:host];
    InstrumentedVASTPlayerViewController *player = [self pausedStateRecordingPlayerWithFormat:HyBidAdFormatRewarded host:host];
    [HyBidInterruptionHandler.shared adFeedbackViewDidShow];
    [self addTeardownBlock:^{ [HyBidInterruptionHandler.shared adFeedbackViewDidDismiss]; }];

    [player handleAudioSessionInterruption:[self audioInterruptionEndedNotification]];

    XCTAssertEqual(player.requestedStates.count, 0);
    player.currentState = kPNLiteVASTPlayerStateIdle;
    player.shown = NO;
    window.hidden = YES;
}

- (void)test_audioInterruptionEnded_bannerOutsideAWindow_stillResumes {
    InstrumentedVASTPlayerViewController *player = [self pausedStateRecordingPlayerWithFormat:HyBidAdFormatBanner host:nil];

    [player handleAudioSessionInterruption:[self audioInterruptionEndedNotification]];

    XCTAssertEqualObjects(player.requestedStates, @[@(kPNLiteVASTPlayerStatePlay)]);
    player.currentState = kPNLiteVASTPlayerStateIdle;
    player.shown = NO;
}

- (InstrumentedVASTPlayerViewController *)pausedStateRecordingPlayerWithFormat:(HyBidAdFormatForVASTPlayer)format host:(UIViewController *)host {
    HyBidAd *ad = [self adWithRemoteConfigs:@{} hasEndCard:YES];
    InstrumentedVASTPlayerViewController *player = [[InstrumentedVASTPlayerViewController alloc] initPlayerWithAdModel:ad withAdFormat:format];
    if (host) {
        [player embedInParentViewController:host containerView:host.view];
    }
    player.interceptsStateChanges = YES;
    player.currentState = kPNLiteVASTPlayerStatePause;
    player.shown = YES;
    [player.requestedStates removeAllObjects];
    return player;
}

- (UIWindow *)windowShowingHost:(UIViewController *)host {
    UIWindow *window = [[UIWindow alloc] initWithFrame:CGRectMake(0, 0, 430, 932)];
    window.rootViewController = host;
    window.hidden = NO;
    return window;
}

- (NSNotification *)audioInterruptionEndedNotification {
    return [NSNotification notificationWithName:AVAudioSessionInterruptionNotification
                                         object:nil
                                       userInfo:@{AVAudioSessionInterruptionTypeKey: @(AVAudioSessionInterruptionTypeEnded)}];
}

- (void)test_resumeAd_hostOnScreen_resumesThePlayer {
    AVPlayer *avPlayer = mock([AVPlayer class]);
    [given([avPlayer rate]) willReturnFloat:0.0f];
    UIViewController *host = [[UIViewController alloc] init];
    UIWindow *window = [self windowShowingHost:host];
    PNLiteVASTPlayerViewController *player = [self stalledFullScreenPlayerInHost:host avPlayer:avPlayer];

    [player resumeAd];

    [(AVPlayer *)verify(avPlayer) play];
    player.currentState = kPNLiteVASTPlayerStateIdle;
    player.shown = NO;
    window.hidden = YES;
}

- (void)test_resumeAd_hostCoveredByAFullScreenModal_stillResumes {
    AVPlayer *avPlayer = mock([AVPlayer class]);
    [given([avPlayer rate]) willReturnFloat:0.0f];
    PresentationStubViewController *host = [[PresentationStubViewController alloc] init];
    host.presenter = [[UIViewController alloc] init];
    PNLiteVASTPlayerViewController *player = [self stalledFullScreenPlayerInHost:host avPlayer:avPlayer];

    [player resumeAd];

    [(AVPlayer *)verify(avPlayer) play];
    player.currentState = kPNLiteVASTPlayerStateIdle;
    player.shown = NO;
}

@end
