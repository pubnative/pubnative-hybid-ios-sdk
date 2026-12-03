//
// HyBid SDK License
// https://github.com/pubnative/pubnative-hybid-ios-sdk/blob/main/LICENSE
//

#import <XCTest/XCTest.h>
#import <UIKit/UIKit.h>
#import <OCMockito/OCMockito.h>
#import "HyBidNativeAd.h"
#import "HyBidAd.h"
#import "HyBidDataModel.h"
#import "HyBidJSBeaconLoader+Testing.h"
#import "PNLiteData.h"
#import "PNLiteResponseModel.h"
#import "HyBidViewabilityNativeAdSession.h"
#import "PNLiteImpressionTracker.h"
#if __has_include(<HyBid/HyBid-Swift.h>)
    #import <HyBid/HyBid-Swift.h>
#else
    #import "HyBid-Swift.h"
#endif
extern NSString * const PNLiteNativeAdBeaconImpression;

@interface HyBidNativeAd (TestCoverage)
- (void)percentVisibleDidChange:(CGFloat)newValue;
- (void)confirmBeaconsWithType:(NSString *)type;
- (void)addSessionReportingProperties:(NSMutableDictionary *)reportingDictionary;
- (void)openBrowser:(NSString *)url navigationType:(NSString *)navigationType;
@end

@interface HyBidNativeAd (ClickTrackingInternals)
@property (nonatomic, readonly) NSArray<UITapGestureRecognizer *> *tapRecognizers;
@end

@interface HyBidNativeAd (OMSessionInternals)
- (void)setViewabilityAdSession:(HyBidViewabilityNativeAdSession *)viewabilityAdSession;
- (void)impressionDetectedWithView:(UIView *)view;
+ (void)stopOMIDAdSession:(HyBidOMIDAdSessionWrapper *)omidAdSession withViewabilityAdSession:(HyBidViewabilityNativeAdSession *)viewabilityAdSession;
@end

/// Records the OM SDK calls a native ad makes. Calls made with a session other than the one it created,
/// or off the main thread, are tagged.
@interface HyBidRecordingNativeAdSession : HyBidViewabilityNativeAdSession
@property (nonatomic, strong) NSMutableArray<NSString *> *log;
@property (nonatomic, assign) BOOL createsSession;
@property (nonatomic, strong) HyBidOMIDAdSessionWrapper *createdSession;
@property (nonatomic, strong) UIView *trackedView;
@property (nonatomic, strong) UIView *obstructionView;
/// Runs inside createOMIDAdSessionforNative:, before the session exists.
@property (nonatomic, copy) void (^onCreate)(void);
@end

@implementation HyBidRecordingNativeAdSession

- (void)record:(NSString *)event session:(HyBidOMIDAdSessionWrapper *)session {
    NSString *entry = session == self.createdSession ? event : [event stringByAppendingString:@" (other session)"];
    @synchronized (self.log) {
        [self.log addObject:NSThread.isMainThread ? entry : [entry stringByAppendingString:@" (off main thread)"]];
    }
}

- (HyBidOMIDAdSessionWrapper *)createOMIDAdSessionforNative:(UIView *)view withScript:(NSMutableArray *)scripts {
    [self.log addObject:@"create"];
    if (self.onCreate) self.onCreate();
    self.trackedView = view;
    self.createdSession = self.createsSession ? [[HyBidOMIDAdSessionWrapper alloc] initWithAdSession:[[NSObject alloc] init]] : nil;
    return self.createdSession;
}

- (void)addFriendlyObstruction:(UIView *)view toOMIDAdSession:(HyBidOMIDAdSessionWrapper *)omidAdSessionWrapper withReason:(NSString *)reasonForFriendlyObstruction isInterstitial:(BOOL)isInterstitial {
    self.obstructionView = view;
    [self record:@"obstruction" session:omidAdSessionWrapper];
}

- (void)startOMIDAdSession:(HyBidOMIDAdSessionWrapper *)omidAdSessionWrapper {
    [self record:@"start" session:omidAdSessionWrapper];
}

- (void)fireOMIDAdLoadEvent:(HyBidOMIDAdSessionWrapper *)omidAdSessionWrapper {
    [self record:@"loaded" session:omidAdSessionWrapper];
}

- (void)fireOMIDImpressionOccuredEvent:(HyBidOMIDAdSessionWrapper *)omidAdSessionWrapper {
    [self record:@"impression" session:omidAdSessionWrapper];
}

- (void)stopOMIDAdSession:(HyBidOMIDAdSessionWrapper *)omidAdSessionWrapper {
    [self record:@"stop" session:omidAdSessionWrapper];
}

- (void)updateMainAdView:(UIView *)view forOMIDAdSession:(HyBidOMIDAdSessionWrapper *)omidAdSessionWrapper {
    self.trackedView = view;
    [self record:@"view" session:omidAdSessionWrapper];
}

@end

/// Logs beacons into the OM session log so tests can check their order.
@interface HyBidNativeAdBeaconRecorder : HyBidNativeAd
@property (nonatomic, strong) NSMutableArray<NSString *> *log;
@end

@implementation HyBidNativeAdBeaconRecorder
- (void)confirmBeaconsWithType:(NSString *)type {
    @synchronized (self.log) {
        [self.log addObject:[@"beacon " stringByAppendingString:type]];
    }
}
@end

@interface HyBidNativeAdImpressionWaiter : NSObject <HyBidNativeAdDelegate>
@property (nonatomic, strong) XCTestExpectation *impressionConfirmed;
@property (nonatomic, assign) BOOL impressionConfirmedOnMainThread;
@end

@implementation HyBidNativeAdImpressionWaiter
- (void)nativeAd:(HyBidNativeAd *)nativeAd impressionConfirmedWithView:(UIView *)view {
    self.impressionConfirmedOnMainThread = NSThread.isMainThread;
    [self.impressionConfirmed fulfill];
}
- (void)nativeAdDidClick:(HyBidNativeAd *)nativeAd {}
@end

/// A publisher that stops tracking inside the impression callback, on the tracker's thread.
@interface HyBidNativeAdStopOnImpressionDelegate : NSObject <HyBidNativeAdDelegate>
@property (nonatomic, strong) XCTestExpectation *stopped;
@end

@implementation HyBidNativeAdStopOnImpressionDelegate
- (void)nativeAd:(HyBidNativeAd *)nativeAd impressionConfirmedWithView:(UIView *)view {
    [nativeAd stopTracking];
    [self.stopped fulfill];
}
- (void)nativeAdDidClick:(HyBidNativeAd *)nativeAd {}
@end

/// Counts the impressions a publisher gets. The second one fulfills an inverted expectation.
@interface HyBidNativeAdImpressionCounter : NSObject <HyBidNativeAdDelegate>
@property (nonatomic, strong) NSMutableArray<UIView *> *views;
@property (nonatomic, strong) XCTestExpectation *impression;
@property (nonatomic, strong) XCTestExpectation *secondImpression;
@end

@implementation HyBidNativeAdImpressionCounter
- (void)nativeAd:(HyBidNativeAd *)nativeAd impressionConfirmedWithView:(UIView *)view {
    @synchronized (self.views) {
        [self.views addObject:view];
        [(self.views.count == 1 ? self.impression : self.secondImpression) fulfill];
    }
}
- (void)nativeAdDidClick:(HyBidNativeAd *)nativeAd {}
@end

/// Clears its tracker from another queue inside the impression callback, like a clear on main overlapping it,
/// and records whether that clear got through within a second.
@interface HyBidImpressionTrackerClearingDelegate : NSObject <PNLiteImpressionTrackerDelegate>
@property (nonatomic, weak) PNLiteImpressionTracker *tracker;
@property (nonatomic, strong) XCTestExpectation *impression;
@property (nonatomic, assign) BOOL clearFinishedDuringCallback;
@end

@implementation HyBidImpressionTrackerClearingDelegate
- (void)impressionDetectedWithView:(UIView *)view {
    PNLiteImpressionTracker *tracker = self.tracker;
    dispatch_semaphore_t cleared = dispatch_semaphore_create(0);
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_DEFAULT, 0), ^{
        [tracker clear];
        dispatch_semaphore_signal(cleared);
    });
    self.clearFinishedDuringCallback = dispatch_semaphore_wait(cleared, dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC)) == 0;
    [self.impression fulfill];
}
@end

/// Test subclass that supplies a dummy click URL so click-tracking tests can reach the
/// recognizer-setup branch without needing a real HyBidAd fixture.
@interface HyBidNativeAdClickStub : HyBidNativeAd
@end
@implementation HyBidNativeAdClickStub
- (NSString *)clickUrl { return @"https://example.com"; }
@end

/// Native ad whose icon and banner point at the given URLs, so asset fetching can read local files.
@interface HyBidNativeAdAssetStub : HyBidNativeAd
@property (nonatomic, copy) NSString *stubIconUrl;
@property (nonatomic, copy) NSString *stubBannerUrl;
@end
@implementation HyBidNativeAdAssetStub
- (NSString *)iconUrl { return self.stubIconUrl; }
- (NSString *)bannerUrl { return self.stubBannerUrl; }
@end

/// Counts fetch callbacks and records what the ad holds when the first one arrives.
/// Any callback after the first fulfills extraCallback, when a test sets one.
@interface HyBidNativeAdFetchCounter : NSObject <HyBidNativeAdFetchDelegate>
@property (nonatomic, strong) XCTestExpectation *callback;
@property (nonatomic, strong) XCTestExpectation *extraCallback;
@property (nonatomic, assign) NSInteger finishCount;
@property (nonatomic, assign) NSInteger failCount;
@property (nonatomic, assign) BOOL hadIcon;
@property (nonatomic, assign) BOOL hadBanner;
@property (nonatomic, assign) BOOL calledOnMainThread;
@end

@implementation HyBidNativeAdFetchCounter
- (void)nativeAdDidFinishFetching:(HyBidNativeAd *)nativeAd {
    self.finishCount++;
    self.hadIcon = nativeAd.icon != nil;
    self.hadBanner = nativeAd.bannerImage != nil;
    self.calledOnMainThread = NSThread.isMainThread;
    [self fulfill];
}
- (void)nativeAd:(HyBidNativeAd *)nativeAd didFailFetchingWithError:(NSError *)error {
    self.failCount++;
    self.calledOnMainThread = NSThread.isMainThread;
    [self fulfill];
}
- (void)fulfill {
    [(self.finishCount + self.failCount == 1 ? self.callback : self.extraCallback) fulfill];
}
@end

/// Unit tests for HyBidNativeAd to improve coverage on new code (initWithAd, dealloc).
@interface HyBidNativeAdTests : XCTestCase
@end

@implementation HyBidNativeAdTests

- (void)testNativeAdCreationAndDealloc_doesNotCrash {
    // Create with ad and release to cover dealloc path (1 uncovered line)
    @autoreleasepool {
        HyBidNativeAd *nativeAd = [[HyBidNativeAd alloc] initWithAd:nil];
        XCTAssertNotNil(nativeAd);
        nativeAd = nil;
    }
}

- (void)testInitWithAd_withRealAd_fromBundle_coversInitPath {
    // initWithAd with non-nil ad exercises activateContext and full init (for coverage)
    NSBundle *bundle = [NSBundle bundleForClass:[self class]];
    NSString *path = [bundle pathForResource:@"adResponse" ofType:@"txt"];
    if (!path) {
        XCTSkip(@"adResponse.txt not found");
    }
    NSData *data = [NSData dataWithContentsOfFile:path];
    XCTAssertNotNil(data);
    NSError *err = nil;
    NSDictionary *json = [NSJSONSerialization JSONObjectWithData:data options:0 error:&err];
    XCTAssertNil(err);
    PNLiteResponseModel *response = [[PNLiteResponseModel alloc] initWithDictionary:json];
    if (response.ads.count == 0) {
        XCTSkip(@"No ads in response");
    }
    HyBidAd *ad = [[HyBidAd alloc] initWithData:response.ads.firstObject withZoneID:@"4"];
    XCTAssertNotNil(ad);
    @autoreleasepool {
        HyBidNativeAd *nativeAd = [[HyBidNativeAd alloc] initWithAd:ad];
        XCTAssertNotNil(nativeAd);
        nativeAd = nil;
    }
}

- (void)testFetchNativeAdAssetsWithDelegate_nilAd_doesNotCrash {
    HyBidNativeAd *nativeAd = [[HyBidNativeAd alloc] initWithAd:nil];
    id <HyBidNativeAdFetchDelegate> delegate = nil;
    XCTAssertNoThrow([nativeAd fetchNativeAdAssetsWithDelegate:delegate]);
}

- (void)testStartTrackingView_stopTracking_nilAd_doNotCrash {
    HyBidNativeAd *nativeAd = [[HyBidNativeAd alloc] initWithAd:nil];
    UIView *view = [[UIView alloc] init];
    [nativeAd startTrackingView:view withDelegate:nil];
    XCTAssertNoThrow([nativeAd stopTracking]);
}

- (void)testPercentVisibleDidChange_updatesViewabilityAndDoesNotCrash {
    HyBidAd *ad = [self hyBidAdFromTestBundle];
    if (!ad) { XCTSkip(@"adResponse.txt not in test bundle"); }
    HyBidNativeAd *nativeAd = [[HyBidNativeAd alloc] initWithAd:ad];
    nativeAd.adSessionData = [[HyBidAdSessionData alloc] init];
    XCTAssertNoThrow([nativeAd percentVisibleDidChange:0.5f]);
}

// MARK: - Click tracking tests

/// After startTrackingView:withClickableViews:withDelegate:, each view must have exactly one
/// recognizer and that recognizer must be in tapRecognizers.
- (void)testStartTrackingWithClickableViews_attachesOneRecognizerPerView {
    // Use the stub subclass so clickUrl is non-nil and recognizer setup is reached.
    HyBidNativeAd *nativeAd = [[HyBidNativeAdClickStub alloc] initWithAd:nil];
    UIView *container = [[UIView alloc] init];
    UIView *v1 = [[UIView alloc] init];
    UIView *v2 = [[UIView alloc] init];
    UIView *v3 = [[UIView alloc] init];

    [nativeAd startTrackingView:container withClickableViews:@[v1, v2, v3] withDelegate:nil];

    XCTAssertEqual(nativeAd.tapRecognizers.count, 3U);
    XCTAssertEqual(v1.gestureRecognizers.count, 1U);
    XCTAssertEqual(v2.gestureRecognizers.count, 1U);
    XCTAssertEqual(v3.gestureRecognizers.count, 1U);
    // Each recognizer must sit on its own view (not all on the last one).
    XCTAssertEqualObjects(nativeAd.tapRecognizers[0].view, v1);
    XCTAssertEqualObjects(nativeAd.tapRecognizers[1].view, v2);
    XCTAssertEqualObjects(nativeAd.tapRecognizers[2].view, v3);
}

/// stopTracking must remove every recognizer from every view.
- (void)testStopTracking_removesAllRecognizers {
    HyBidNativeAd *nativeAd = [[HyBidNativeAdClickStub alloc] initWithAd:nil];
    UIView *container = [[UIView alloc] init];
    UIView *v1 = [[UIView alloc] init];
    UIView *v2 = [[UIView alloc] init];

    [nativeAd startTrackingView:container withClickableViews:@[v1, v2] withDelegate:nil];
    [nativeAd stopTracking];

    XCTAssertEqual(nativeAd.tapRecognizers.count, 0U);
    XCTAssertEqual(v1.gestureRecognizers.count, 0U);
    XCTAssertEqual(v2.gestureRecognizers.count, 0U);
}

/// Calling startTrackingView:withClickableViews:withDelegate: a second time must not leave
/// orphaned recognizers on the first set of views.
- (void)testStartTrackingTwice_prevRecognizersRemovedBeforeReplace {
    HyBidNativeAd *nativeAd = [[HyBidNativeAdClickStub alloc] initWithAd:nil];
    UIView *container = [[UIView alloc] init];
    UIView *first = [[UIView alloc] init];
    UIView *second = [[UIView alloc] init];

    // First registration.
    [nativeAd startTrackingView:container withClickableViews:@[first] withDelegate:nil];
    XCTAssertEqual(first.gestureRecognizers.count, 1U);

    // Second registration with a different view.
    [nativeAd startTrackingView:container withClickableViews:@[second] withDelegate:nil];

    // Old view must be clean; new view must have exactly one recognizer.
    XCTAssertEqual(first.gestureRecognizers.count, 0U,
                   @"First registration's recognizer must be removed on re-tracking");
    XCTAssertEqual(second.gestureRecognizers.count, 1U);
    XCTAssertEqual(nativeAd.tapRecognizers.count, 1U);
}

/// With no clickable views, the tracked view itself takes the taps.
- (void)testStartTrackingWithoutClickableViews_attachesRecognizerToTheView {
    HyBidNativeAd *nativeAd = [[HyBidNativeAdClickStub alloc] initWithAd:nil];
    UIView *view = [[UIView alloc] init];

    [nativeAd startTrackingView:view withClickableViews:nil withDelegate:nil];

    XCTAssertEqual(nativeAd.tapRecognizers.count, 1U);
    XCTAssertEqualObjects(nativeAd.tapRecognizers.firstObject.view, view);
}

// MARK: - Opening the click URL

/// Runs the block and returns what it printed. HyBidLogger prints to stdout.
- (NSString *)stdoutOf:(void (^)(void))block {
    fflush(stdout);
    NSPipe *pipe = [NSPipe pipe];
    int original = dup(STDOUT_FILENO);
    dup2(pipe.fileHandleForWriting.fileDescriptor, STDOUT_FILENO);
    block();
    fflush(stdout);
    dup2(original, STDOUT_FILENO);
    close(original);
    [pipe.fileHandleForWriting closeFile];
    NSData *data = [pipe.fileHandleForReading readDataToEndOfFile];
    return [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding] ?: @"";
}

- (void)testOpenBrowserWithNilURL_opensNothing {
    HyBidNativeAd *nativeAd = [[HyBidNativeAd alloc] initWithAd:nil];
    [HyBidLogger setLogLevel:HyBidLogLevelWarning];

    NSString *internal = [self stdoutOf:^{ [nativeAd openBrowser:nil navigationType:HyBidWebBrowserNavigationInternalValue]; }];
    NSString *external = [self stdoutOf:^{ [nativeAd openBrowser:nil navigationType:HyBidWebBrowserNavigationExternalValue]; }];

    [HyBidLogger setLogLevel:HyBidLogLevelInfo];
    XCTAssertTrue([internal containsString:@"Click URL is nil, nothing to open."], @"%@", internal);
    XCTAssertTrue([external containsString:@"Click URL is nil, nothing to open."], @"%@", external);
}

- (void)testOpenBrowserOutsideTheAppWithInvalidURL_opensNothing {
    HyBidNativeAd *nativeAd = [[HyBidNativeAd alloc] initWithAd:nil];
    NSString *invalidURL = @"http://[::1";
    XCTAssertNil([NSURL URLWithString:invalidURL], @"The test needs a string NSURL can't parse.");
    [HyBidLogger setLogLevel:HyBidLogLevelWarning];

    NSString *output = [self stdoutOf:^{ [nativeAd openBrowser:invalidURL navigationType:HyBidWebBrowserNavigationExternalValue]; }];

    [HyBidLogger setLogLevel:HyBidLogLevelInfo];
    XCTAssertTrue([output containsString:@"Click URL is not valid, nothing to open."], @"%@", output);
}

// MARK: - Session reporting

- (void)testSessionReportingProperties_addTheStoredSessionDurationOnlyWhenSet {
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    NSString *key = HyBidReportingCommon.SESSION_DURATION;
    id saved = [defaults objectForKey:key];
    HyBidNativeAd *nativeAd = [[HyBidNativeAd alloc] initWithAd:nil];

    [defaults setObject:@"00:00:12" forKey:key];
    NSMutableDictionary *withDuration = [NSMutableDictionary dictionary];
    [nativeAd addSessionReportingProperties:withDuration];

    [defaults removeObjectForKey:key];
    NSMutableDictionary *withoutDuration = [NSMutableDictionary dictionary];
    [nativeAd addSessionReportingProperties:withoutDuration];

    if (saved) {
        [defaults setObject:saved forKey:key];
    }
    XCTAssertEqualObjects(withDuration[key], @"00:00:12");
    XCTAssertNil(withoutDuration[key]);
}

// MARK: - VMI-1750: JS-type beacons are loaded as HTML, not evaluated as JS expressions

- (HyBidDataModel *)jsBeaconWithType:(NSString *)type js:(NSString *)js {
    return [[HyBidDataModel alloc] initWithDictionary:@{@"type": type, @"data": @{@"js": js}}];
}

- (void)testConfirmBeaconsWithType_jsScriptTagBeacon_reportsBeacon {
    [HyBidJSBeaconLoader hybid_stubLoadWithError:nil];
    [HyBidReportingManager sharedInstance].beacons = @[];
    [HyBidSDKConfig sharedConfig].reporting = YES;

    NSString *scriptTag = @"<script>var x = 1;</script>";
    HyBidAd *mockAd = mock([HyBidAd class]);
    [given([mockAd beacons]) willReturn:@[[self jsBeaconWithType:PNLiteNativeAdBeaconImpression js:scriptTag]]];

    HyBidNativeAd *nativeAd = [[HyBidNativeAd alloc] initWithAd:mockAd];
    [nativeAd confirmBeaconsWithType:PNLiteNativeAdBeaconImpression];

    NSPredicate *beaconAdded = [NSPredicate predicateWithBlock:^BOOL(id _Nullable obj, NSDictionary<NSString *,id> * _Nullable bindings) {
        return [HyBidReportingManager sharedInstance].beacons.count == 1;
    }];
    [self expectationForPredicate:beaconAdded evaluatedWithObject:nil handler:nil];
    // The completion still hops through a dispatch_async(main queue) in production code before
    // hitting the synchronous test stub; a busy CI runner can block the main thread past 15 s (WebKit launches).
    [self waitForExpectationsWithTimeout:30 handler:nil];

    HyBidReportingBeacon *beacon = [HyBidReportingManager sharedInstance].beacons.firstObject;
    NSDictionary *data = beacon.properties[@"data"];
    XCTAssertEqualObjects(data[PNLiteData.js], scriptTag);

    [HyBidReportingManager sharedInstance].beacons = @[];
    [HyBidJSBeaconLoader hybid_removeLoadStub];
}

// MARK: - VMI-1669: OM SDK native display session

- (HyBidNativeAdBeaconRecorder *)nativeAdWithAd:(HyBidAd *)ad omSession:(HyBidRecordingNativeAdSession *)omSession {
    HyBidNativeAdBeaconRecorder *nativeAd = [[HyBidNativeAdBeaconRecorder alloc] initWithAd:ad];
    nativeAd.log = omSession.log;
    [nativeAd setViewabilityAdSession:omSession];
    return nativeAd;
}

- (HyBidRecordingNativeAdSession *)omSessionCreatingSession:(BOOL)createsSession {
    HyBidRecordingNativeAdSession *omSession = [[HyBidRecordingNativeAdSession alloc] init];
    omSession.log = [NSMutableArray array];
    omSession.createsSession = createsSession;
    return omSession;
}

- (void)testStartTracking_createsStartsAndLoadsOMSessionForTrackedView {
    HyBidRecordingNativeAdSession *omSession = [self omSessionCreatingSession:YES];
    HyBidNativeAd *nativeAd = [self nativeAdWithAd:nil omSession:omSession];
    UIView *view = [[UIView alloc] init];

    [nativeAd startTrackingView:view withDelegate:nil];

    XCTAssertEqualObjects(omSession.log, (@[@"create", @"start", @"loaded"]));
    XCTAssertEqual(omSession.trackedView, view);
}

/// HyBidAd builds a new content info view on every call.
- (HyBidAd *)adCreatingNewContentInfoOnEveryCall {
    HyBidAd *ad = mock([HyBidAd class]);
    [given([ad contentInfo]) willDo:^id(NSInvocation *invocation) {
        return [[HyBidContentInfoView alloc] init];
    }];
    return ad;
}

- (void)testStartTracking_registersRenderedContentInfoAsFriendlyObstruction {
    HyBidRecordingNativeAdSession *omSession = [self omSessionCreatingSession:YES];
    HyBidNativeAd *nativeAd = [self nativeAdWithAd:[self adCreatingNewContentInfoOnEveryCall] omSession:omSession];
    UIView *contentInfoContainer = [[UIView alloc] init];
    HyBidNativeAdRenderer *renderer = [[HyBidNativeAdRenderer alloc] init];
    renderer.contentInfoView = contentInfoContainer;

    [nativeAd renderAd:renderer];
    [nativeAd startTrackingView:[[UIView alloc] init] withDelegate:nil];
    [nativeAd contentInfo];

    XCTAssertEqualObjects(omSession.log, (@[@"create", @"obstruction", @"start", @"loaded"]));
    XCTAssertNotNil(omSession.obstructionView);
    XCTAssertEqual(omSession.obstructionView, contentInfoContainer.subviews.firstObject, @"The obstruction must be the content info view on screen.");
}

- (void)testContentInfo_returnsSameViewOnEveryCall {
    HyBidNativeAd *nativeAd = [[HyBidNativeAd alloc] initWithAd:[self adCreatingNewContentInfoOnEveryCall]];

    HyBidContentInfoView *contentInfo = nativeAd.contentInfo;

    XCTAssertNotNil(contentInfo);
    XCTAssertEqual(nativeAd.contentInfo, contentInfo);
}

- (void)testStartTracking_registersContentInfoTakenWithoutRenderer {
    HyBidRecordingNativeAdSession *omSession = [self omSessionCreatingSession:YES];
    HyBidNativeAd *nativeAd = [self nativeAdWithAd:[self adCreatingNewContentInfoOnEveryCall] omSession:omSession];
    HyBidContentInfoView *contentInfo = nativeAd.contentInfo;

    [nativeAd startTrackingView:[[UIView alloc] init] withDelegate:nil];

    XCTAssertEqualObjects(omSession.log, (@[@"create", @"obstruction", @"start", @"loaded"]));
    XCTAssertEqual(omSession.obstructionView, contentInfo, @"The obstruction must be the content info view the adapter shows.");
}

- (void)testContentInfoTakenAfterTrackingStarts_isRegisteredOnce {
    HyBidRecordingNativeAdSession *omSession = [self omSessionCreatingSession:YES];
    HyBidNativeAd *nativeAd = [self nativeAdWithAd:[self adCreatingNewContentInfoOnEveryCall] omSession:omSession];
    [nativeAd startTrackingView:[[UIView alloc] init] withDelegate:nil];
    [omSession.log removeAllObjects];

    HyBidContentInfoView *contentInfo = nativeAd.contentInfo;
    [nativeAd contentInfo];

    XCTAssertEqualObjects(omSession.log, (@[@"obstruction"]));
    XCTAssertEqual(omSession.obstructionView, contentInfo);
}

- (void)testRenderAfterTrackingStarts_registersRenderedContentInfoOnce {
    HyBidRecordingNativeAdSession *omSession = [self omSessionCreatingSession:YES];
    HyBidNativeAd *nativeAd = [self nativeAdWithAd:[self adCreatingNewContentInfoOnEveryCall] omSession:omSession];
    UIView *contentInfoContainer = [[UIView alloc] init];
    HyBidNativeAdRenderer *renderer = [[HyBidNativeAdRenderer alloc] init];
    renderer.contentInfoView = contentInfoContainer;
    [nativeAd startTrackingView:[[UIView alloc] init] withDelegate:nil];
    [omSession.log removeAllObjects];

    [nativeAd renderAd:renderer];
    [nativeAd contentInfo];

    XCTAssertEqualObjects(omSession.log, (@[@"obstruction"]));
    XCTAssertNotNil(omSession.obstructionView);
    XCTAssertEqual(omSession.obstructionView, contentInfoContainer.subviews.firstObject, @"The obstruction must be the content info view on screen.");
}

- (void)testImpression_firesOMImpressionBeforeImpressionBeacon {
    HyBidRecordingNativeAdSession *omSession = [self omSessionCreatingSession:YES];
    HyBidNativeAd *nativeAd = [self nativeAdWithAd:nil omSession:omSession];
    UIView *view = [[UIView alloc] init];
    [nativeAd startTrackingView:view withDelegate:nil];
    [omSession.log removeAllObjects];

    [nativeAd impressionDetectedWithView:view];

    XCTAssertEqualObjects(omSession.log, (@[@"impression", [@"beacon " stringByAppendingString:PNLiteNativeAdBeaconImpression]]));
}

- (void)drainMainQueue {
    XCTestExpectation *drained = [self expectationWithDescription:@"main queue drained"];
    dispatch_async(dispatch_get_main_queue(), ^{ [drained fulfill]; });
    [self waitForExpectations:@[drained] timeout:30];
}

- (void)testImpressionDetectedOffMainThread_firesOMImpressionOnMainAndKeepsPublisherCallbackOnCallingThread {
    HyBidRecordingNativeAdSession *omSession = [self omSessionCreatingSession:YES];
    HyBidNativeAd *nativeAd = [self nativeAdWithAd:nil omSession:omSession];
    HyBidNativeAdImpressionWaiter *delegate = [[HyBidNativeAdImpressionWaiter alloc] init];
    delegate.impressionConfirmed = [self expectationWithDescription:@"impression confirmed to the publisher"];
    UIView *view = [[UIView alloc] init];
    [nativeAd startTrackingView:view withDelegate:delegate];
    [omSession.log removeAllObjects];

    dispatch_async(dispatch_get_global_queue(QOS_CLASS_DEFAULT, 0), ^{
        [nativeAd impressionDetectedWithView:view];
    });
    [self waitForExpectations:@[delegate.impressionConfirmed] timeout:10];
    [self drainMainQueue];

    XCTAssertFalse(delegate.impressionConfirmedOnMainThread, @"publisher callback must stay on the tracker's thread");
    XCTAssertEqualObjects([NSSet setWithArray:omSession.log], ([NSSet setWithArray:@[@"impression", [@"beacon " stringByAppendingString:PNLiteNativeAdBeaconImpression]]]));
}

/// The OM SDK calls in the order the session saw them, without the beacon entries.
- (NSArray<NSString *> *)omCallsIn:(NSArray<NSString *> *)log {
    NSMutableArray<NSString *> *calls = [NSMutableArray array];
    for (NSString *entry in log) {
        if (![entry hasPrefix:@"beacon "]) [calls addObject:entry];
    }
    return calls;
}

- (void)testStopTrackingOnMainWhileOMImpressionIsQueued_firesOMImpressionThenStops {
    HyBidRecordingNativeAdSession *omSession = [self omSessionCreatingSession:YES];
    HyBidNativeAd *nativeAd = [self nativeAdWithAd:nil omSession:omSession];
    UIView *view = [[UIView alloc] init];
    [nativeAd startTrackingView:view withDelegate:nil];
    [omSession.log removeAllObjects];

    // Main is busy while the tracker reports the impression, and that main-thread work ends with stopTracking.
    dispatch_semaphore_t detected = dispatch_semaphore_create(0);
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_DEFAULT, 0), ^{
        [nativeAd impressionDetectedWithView:view];
        dispatch_semaphore_signal(detected);
    });
    XCTAssertEqual(dispatch_semaphore_wait(detected, dispatch_time(DISPATCH_TIME_NOW, (int64_t)(10 * NSEC_PER_SEC))), 0);
    [nativeAd stopTracking];
    [self drainMainQueue];

    XCTAssertEqualObjects([self omCallsIn:omSession.log], (@[@"impression", @"stop"]), @"OM rejects an impression that reaches a finished session.");
}

/// Counts the impressions a publisher gets, without expectations: these tests report on the test's own thread.
- (HyBidNativeAdImpressionCounter *)plainImpressionCounter {
    HyBidNativeAdImpressionCounter *counter = [[HyBidNativeAdImpressionCounter alloc] init];
    counter.views = [NSMutableArray array];
    return counter;
}

- (NSUInteger)omImpressionsIn:(NSArray<NSString *> *)log {
    return [[[self omCallsIn:log] indexesOfObjectsPassingTest:^BOOL(NSString *call, NSUInteger idx, BOOL *stop) {
        return [call isEqualToString:@"impression"];
    }] count];
}

// The tracker reports outside its lock, so a view it picked up just before stopTracking can still arrive after it.
- (void)testImpressionDetectedAfterStopTracking_isDroppedAndCountsWhenTrackedAgain {
    HyBidRecordingNativeAdSession *omSession = [self omSessionCreatingSession:YES];
    HyBidNativeAd *nativeAd = [self nativeAdWithAd:nil omSession:omSession];
    HyBidNativeAdImpressionCounter *counter = [self plainImpressionCounter];
    UIView *view = [[UIView alloc] init];
    [nativeAd startTrackingView:view withDelegate:counter];
    [nativeAd stopTracking];
    [self drainMainQueue];

    [nativeAd impressionDetectedWithView:view];
    [self drainMainQueue];

    XCTAssertEqual([self impressionBeaconsIn:omSession.log], 0U, @"OM's session is gone, so Verve must not count it either.");
    XCTAssertEqual(counter.views.count, 0U);
    XCTAssertEqualObjects([self omCallsIn:omSession.log], (@[@"create", @"start", @"loaded", @"stop"]));

    [omSession.log removeAllObjects];
    [nativeAd startTrackingView:view withDelegate:counter];
    [nativeAd impressionDetectedWithView:view];

    XCTAssertEqualObjects(counter.views, (@[view]), @"A dropped impression must not block the next one.");
    XCTAssertEqual([self impressionBeaconsIn:omSession.log], 1U);
    XCTAssertEqualObjects([self omCallsIn:omSession.log], (@[@"create", @"start", @"loaded", @"impression"]));
    [nativeAd stopTracking];
}

- (void)testImpressionDetectedForViewNoLongerTracked_isDropped {
    HyBidRecordingNativeAdSession *omSession = [self omSessionCreatingSession:YES];
    HyBidNativeAd *nativeAd = [self nativeAdWithAd:nil omSession:omSession];
    HyBidNativeAdImpressionCounter *counter = [self plainImpressionCounter];
    UIView *first = [[UIView alloc] init];
    UIView *second = [[UIView alloc] init];
    [nativeAd startTrackingView:first withDelegate:counter];
    [nativeAd startTrackingView:second withDelegate:counter];

    [nativeAd impressionDetectedWithView:first];
    XCTAssertEqual(counter.views.count, 0U, @"Only the view that shows the ad now counts.");
    XCTAssertEqual([self omImpressionsIn:omSession.log], 0U);

    [nativeAd impressionDetectedWithView:second];

    XCTAssertEqualObjects(counter.views, (@[second]));
    XCTAssertEqual([self impressionBeaconsIn:omSession.log], 1U);
    XCTAssertEqualObjects([self omCallsIn:omSession.log], (@[@"create", @"start", @"loaded", @"view", @"impression"]));
    [nativeAd stopTracking];
}

// The old tracker's report arrives while tracking restarts on the same view, before the new OM session exists.
- (void)testLateReportWhileTrackingRestartsOnSameView_VerveAndOMAgree {
    HyBidRecordingNativeAdSession *omSession = [self omSessionCreatingSession:YES];
    HyBidNativeAd *nativeAd = [self nativeAdWithAd:nil omSession:omSession];
    HyBidNativeAdImpressionCounter *counter = [self plainImpressionCounter];
    UIView *view = [[UIView alloc] init];
    [nativeAd startTrackingView:view withDelegate:counter];
    [nativeAd stopTracking];
    [self drainMainQueue];
    [omSession.log removeAllObjects];

    dispatch_semaphore_t reported = dispatch_semaphore_create(0);
    omSession.onCreate = ^{
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INTERACTIVE, 0), ^{
            [nativeAd impressionDetectedWithView:view];
            dispatch_semaphore_signal(reported);
        });
        // Hold the restart so the report can land in the middle of it. With the lock it can't, so this wait times out.
        // Without the wait the report mostly lands after the restart, and the test passes with the lock removed.
        if (dispatch_semaphore_wait(reported, dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.1 * NSEC_PER_SEC))) == 0) {
            dispatch_semaphore_signal(reported);
        }
    };
    [nativeAd startTrackingView:view withDelegate:counter];
    omSession.onCreate = nil;
    XCTAssertEqual(dispatch_semaphore_wait(reported, dispatch_time(DISPATCH_TIME_NOW, (int64_t)(10 * NSEC_PER_SEC))), 0);
    [self drainMainQueue];

    XCTAssertEqualObjects(counter.views, (@[view]), @"%@", omSession.log);
    XCTAssertEqual([self impressionBeaconsIn:omSession.log], 1U, @"%@", omSession.log);
    XCTAssertEqualObjects([self omCallsIn:omSession.log], (@[@"create", @"start", @"loaded", @"impression"]));
    [nativeAd stopTracking];
}

- (void)testStopTrackingInsideImpressionCallbackOffMain_firesOMImpressionThenStopsOnMain {
    HyBidRecordingNativeAdSession *omSession = [self omSessionCreatingSession:YES];
    HyBidNativeAd *nativeAd = [self nativeAdWithAd:nil omSession:omSession];
    HyBidNativeAdStopOnImpressionDelegate *delegate = [[HyBidNativeAdStopOnImpressionDelegate alloc] init];
    delegate.stopped = [self expectationWithDescription:@"publisher stopped tracking in the impression callback"];
    UIView *view = [[UIView alloc] init];
    [nativeAd startTrackingView:view withDelegate:delegate];
    [omSession.log removeAllObjects];

    dispatch_async(dispatch_get_global_queue(QOS_CLASS_DEFAULT, 0), ^{
        [nativeAd impressionDetectedWithView:view];
    });
    [self waitForExpectations:@[delegate.stopped] timeout:10];
    [self drainMainQueue];

    XCTAssertTrue([omSession.log containsObject:[@"beacon " stringByAppendingString:PNLiteNativeAdBeaconImpression]]);
    XCTAssertEqualObjects([self omCallsIn:omSession.log], (@[@"impression", @"stop"]), @"An impression detected before stopTracking must reach the session on main, before the session finishes.");
}

- (void)testReleasingAdAfterImpressionDetectedOffMain_doesNotKeepAdAliveAndStopsOnMainOnce {
    HyBidRecordingNativeAdSession *omSession = [self omSessionCreatingSession:YES];
    UIView *view = [[UIView alloc] init];
    __weak HyBidNativeAd *weakNativeAd = nil;

    @autoreleasepool {
        HyBidNativeAd *nativeAd = [self nativeAdWithAd:nil omSession:omSession];
        [nativeAd startTrackingView:view withDelegate:nil];
        [omSession.log removeAllObjects];
        weakNativeAd = nativeAd;

        dispatch_semaphore_t reported = dispatch_semaphore_create(0);
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_DEFAULT, 0), ^{
            [nativeAd impressionDetectedWithView:view];
            dispatch_semaphore_signal(reported);
        });
        dispatch_semaphore_wait(reported, dispatch_time(DISPATCH_TIME_NOW, 10 * NSEC_PER_SEC));
    }
    NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:5];
    while (weakNativeAd && [deadline timeIntervalSinceNow] > 0) {
        [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
    }
    [self drainMainQueue];

    XCTAssertNil(weakNativeAd, @"The queued OM impression must not hold the ad.");
    NSArray<NSString *> *omCalls = [self omCallsIn:omSession.log];
    NSUInteger stops = [[omCalls filteredArrayUsingPredicate:[NSPredicate predicateWithFormat:@"SELF == %@", @"stop"]] count];
    XCTAssertEqual(stops, 1U, @"%@", omCalls);
    NSSet *mainThreadCalls = [NSSet setWithObjects:@"impression", @"stop", nil];
    XCTAssertTrue([[NSSet setWithArray:omCalls] isSubsetOfSet:mainThreadCalls], @"OM calls must run on main: %@", omCalls);
}

- (void)testStopTracking_stopsOMSessionOnce {
    HyBidRecordingNativeAdSession *omSession = [self omSessionCreatingSession:YES];
    HyBidNativeAd *nativeAd = [self nativeAdWithAd:nil omSession:omSession];
    [nativeAd startTrackingView:[[UIView alloc] init] withDelegate:nil];
    [omSession.log removeAllObjects];

    [nativeAd stopTracking];
    [nativeAd stopTracking];
    [self drainMainQueue];

    XCTAssertEqualObjects(omSession.log, (@[@"stop"]));
}

- (void)testWithoutOMSession_onlyImpressionBeaconFires {
    HyBidRecordingNativeAdSession *omSession = [self omSessionCreatingSession:NO];
    HyBidNativeAd *nativeAd = [self nativeAdWithAd:nil omSession:omSession];
    UIView *view = [[UIView alloc] init];

    [nativeAd startTrackingView:view withDelegate:nil];
    [nativeAd impressionDetectedWithView:view];
    [nativeAd stopTracking];

    XCTAssertEqualObjects(omSession.log, (@[@"create", [@"beacon " stringByAppendingString:PNLiteNativeAdBeaconImpression]]));
}

- (void)testStartTrackingTwice_createsOneOMSession {
    HyBidRecordingNativeAdSession *omSession = [self omSessionCreatingSession:YES];
    HyBidNativeAd *nativeAd = [self nativeAdWithAd:nil omSession:omSession];
    UIView *view = [[UIView alloc] init];

    [nativeAd startTrackingView:view withDelegate:nil];
    [nativeAd startTrackingView:view withDelegate:nil];

    XCTAssertEqualObjects(omSession.log, (@[@"create", @"start", @"loaded", @"view"]));
}

- (void)testStartTrackingAnotherViewWithoutStop_movesOMSessionToThatView {
    HyBidRecordingNativeAdSession *omSession = [self omSessionCreatingSession:YES];
    HyBidNativeAd *nativeAd = [self nativeAdWithAd:nil omSession:omSession];
    UIView *first = [[UIView alloc] init];
    UIView *second = [[UIView alloc] init];

    [nativeAd startTrackingView:first withDelegate:nil];
    [nativeAd startTrackingView:second withDelegate:nil];

    XCTAssertEqualObjects(omSession.log, (@[@"create", @"start", @"loaded", @"view"]));
    XCTAssertEqual(omSession.trackedView, second, @"Cell reuse must move the OM session to the view on screen.");
}

- (void)testStartTrackingAnotherViewAfterImpression_movesOMSessionToThatView {
    HyBidRecordingNativeAdSession *omSession = [self omSessionCreatingSession:YES];
    HyBidNativeAd *nativeAd = [self nativeAdWithAd:nil omSession:omSession];
    UIView *first = [[UIView alloc] init];
    UIView *second = [[UIView alloc] init];

    [nativeAd startTrackingView:first withDelegate:nil];
    [nativeAd impressionDetectedWithView:first];
    [nativeAd startTrackingView:second withDelegate:nil];

    XCTAssertEqualObjects([self omCallsIn:omSession.log], (@[@"create", @"start", @"loaded", @"impression", @"view"]));
    XCTAssertEqual(omSession.trackedView, second);
}

- (void)testReleasingTrackedNativeAd_stopsOMSession {
    HyBidRecordingNativeAdSession *omSession = [self omSessionCreatingSession:YES];
    UIView *view = [[UIView alloc] init];
    __weak HyBidNativeAd *weakNativeAd = nil;

    @autoreleasepool {
        HyBidNativeAd *nativeAd = [self nativeAdWithAd:nil omSession:omSession];
        [nativeAd startTrackingView:view withDelegate:nil];
        weakNativeAd = nativeAd;
    }

    [self drainMainQueue];

    XCTAssertNil(weakNativeAd);
    XCTAssertEqualObjects(omSession.log, (@[@"create", @"start", @"loaded", @"stop"]));
}

- (void)testStoppingOMSessionFromBackgroundThread_stopsItOnMainThread {
    // dealloc can run on any thread; this is the call it makes, driven from a background queue.
    HyBidRecordingNativeAdSession *omSession = [self omSessionCreatingSession:YES];
    omSession.createdSession = [[HyBidOMIDAdSessionWrapper alloc] initWithAdSession:[[NSObject alloc] init]];

    dispatch_semaphore_t called = dispatch_semaphore_create(0);
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_DEFAULT, 0), ^{
        [HyBidNativeAd stopOMIDAdSession:omSession.createdSession withViewabilityAdSession:omSession];
        dispatch_semaphore_signal(called);
    });
    dispatch_semaphore_wait(called, dispatch_time(DISPATCH_TIME_NOW, 10 * NSEC_PER_SEC));
    [self drainMainQueue];

    XCTAssertEqualObjects(omSession.log, (@[@"stop"]));
}

// MARK: - VMI-1808: one impression per native ad

- (HyBidNativeAdImpressionCounter *)impressionCounter {
    HyBidNativeAdImpressionCounter *counter = [[HyBidNativeAdImpressionCounter alloc] init];
    counter.views = [NSMutableArray array];
    counter.impression = [self expectationWithDescription:@"impression confirmed"];
    counter.secondImpression = [self expectationWithDescription:@"second impression confirmed"];
    counter.secondImpression.inverted = YES;
    return counter;
}

/// A window with hidden ad views, so the real impression tracker sees them only once a test shows them.
- (NSArray<UIView *> *)hiddenViews:(NSUInteger)count inWindow:(UIWindow *)window {
    NSMutableArray<UIView *> *views = [NSMutableArray array];
    for (NSUInteger i = 0; i < count; i++) {
        UIView *view = [[UIView alloc] initWithFrame:CGRectMake(0, 100 * i, 100, 100)];
        view.hidden = YES;
        [window addSubview:view];
        [views addObject:view];
    }
    return views;
}

- (NSUInteger)impressionBeaconsIn:(NSArray<NSString *> *)log {
    NSString *beacon = [@"beacon " stringByAppendingString:PNLiteNativeAdBeaconImpression];
    return [[log indexesOfObjectsPassingTest:^BOOL(NSString *entry, NSUInteger idx, BOOL *stop) {
        return [entry isEqualToString:beacon];
    }] count];
}

- (void)testTrackingAnotherViewBeforeImpression_countsOneImpressionOnThatView {
    UIWindow *window = [[UIWindow alloc] initWithFrame:CGRectMake(0, 0, 320, 480)];
    window.hidden = NO;
    NSArray<UIView *> *views = [self hiddenViews:2 inWindow:window];
    HyBidRecordingNativeAdSession *omSession = [self omSessionCreatingSession:NO];
    HyBidNativeAd *nativeAd = [self nativeAdWithAd:nil omSession:omSession];
    HyBidNativeAdImpressionCounter *counter = [self impressionCounter];

    [nativeAd startTrackingView:views[0] withDelegate:counter];
    [nativeAd startTrackingView:views[1] withDelegate:counter];
    views[0].hidden = NO;
    views[1].hidden = NO;

    [self waitForExpectations:@[counter.impression] timeout:5];
    [self waitForExpectations:@[counter.secondImpression] timeout:1];
    XCTAssertEqualObjects(counter.views, @[views[1]], @"Cell reuse must count the impression on the view on screen, not the one the ad left.");
    XCTAssertEqual([self impressionBeaconsIn:omSession.log], 1);
    [nativeAd stopTracking];
}

- (void)testTrackingSameViewAgainBeforeMinVisibleTime_keepsItsVisibleTime {
    UIWindow *window = [[UIWindow alloc] initWithFrame:CGRectMake(0, 0, 320, 480)];
    window.hidden = NO;
    NSArray<UIView *> *views = [self hiddenViews:1 inWindow:window];
    views[0].hidden = NO;
    HyBidAd *ad = mock([HyBidAd class]);
    [given([ad minVisibleTime]) willReturn:@1000];
    HyBidRecordingNativeAdSession *omSession = [self omSessionCreatingSession:NO];
    HyBidNativeAd *nativeAd = [self nativeAdWithAd:ad omSession:omSession];
    HyBidNativeAdImpressionCounter *counter = [self impressionCounter];

    [nativeAd startTrackingView:views[0] withDelegate:counter];
    // Re-bind every 300 ms for 3 s. A new tracker on each bind would restart the 1 s and never count it.
    for (NSUInteger i = 0; i < 10; i++) {
        [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.3]];
        [nativeAd startTrackingView:views[0] withDelegate:counter];
    }
    NSUInteger impressionsWhileRebinding;
    @synchronized (counter.views) {
        impressionsWhileRebinding = counter.views.count;
    }

    XCTAssertEqual(impressionsWhileRebinding, 1U, @"Re-binding the same view must keep the time it has been visible.");
    [self waitForExpectations:@[counter.impression, counter.secondImpression] timeout:1];
    XCTAssertEqual([self impressionBeaconsIn:omSession.log], 1);
    [nativeAd stopTracking];
}

- (void)testTrackingAnotherViewAfterImpression_doesNotCountItAgain {
    UIWindow *window = [[UIWindow alloc] initWithFrame:CGRectMake(0, 0, 320, 480)];
    window.hidden = NO;
    NSArray<UIView *> *views = [self hiddenViews:2 inWindow:window];
    HyBidRecordingNativeAdSession *omSession = [self omSessionCreatingSession:NO];
    HyBidNativeAd *nativeAd = [self nativeAdWithAd:nil omSession:omSession];
    HyBidNativeAdImpressionCounter *counter = [self impressionCounter];

    views[0].hidden = NO;
    [nativeAd startTrackingView:views[0] withDelegate:counter];
    [self waitForExpectations:@[counter.impression] timeout:5];
    views[1].hidden = NO;
    [nativeAd startTrackingView:views[1] withDelegate:counter];

    [self waitForExpectations:@[counter.secondImpression] timeout:1];
    XCTAssertEqual([self impressionBeaconsIn:omSession.log], 1);
    [nativeAd stopTracking];
}

- (void)testStopAndTrackAgainAfterImpression_doesNotCountItAgain {
    UIWindow *window = [[UIWindow alloc] initWithFrame:CGRectMake(0, 0, 320, 480)];
    window.hidden = NO;
    NSArray<UIView *> *views = [self hiddenViews:1 inWindow:window];
    HyBidRecordingNativeAdSession *omSession = [self omSessionCreatingSession:NO];
    HyBidNativeAd *nativeAd = [self nativeAdWithAd:nil omSession:omSession];
    HyBidNativeAdImpressionCounter *counter = [self impressionCounter];

    views[0].hidden = NO;
    [nativeAd startTrackingView:views[0] withDelegate:counter];
    [self waitForExpectations:@[counter.impression] timeout:5];
    [nativeAd stopTracking];
    [nativeAd startTrackingView:views[0] withDelegate:counter];

    [self waitForExpectations:@[counter.secondImpression] timeout:1];
    XCTAssertEqual([self impressionBeaconsIn:omSession.log], 1);
    [nativeAd stopTracking];
}

- (void)testStopAndTrackAgainAfterImpression_doesNotStartAnotherOMSession {
    HyBidRecordingNativeAdSession *omSession = [self omSessionCreatingSession:YES];
    HyBidNativeAd *nativeAd = [self nativeAdWithAd:nil omSession:omSession];
    UIView *view = [[UIView alloc] init];
    [nativeAd startTrackingView:view withDelegate:nil];
    [nativeAd impressionDetectedWithView:view];
    [nativeAd stopTracking];

    [nativeAd startTrackingView:[[UIView alloc] init] withDelegate:nil];
    [self drainMainQueue];

    XCTAssertEqualObjects([self omCallsIn:omSession.log], (@[@"create", @"start", @"loaded", @"impression", @"stop"]), @"A new session would never get the impression that was already counted.");
}

- (void)testStopAndTrackAgainAfterImpression_startsSKANImpressionAgain {
    // Starting a SKAN impression reads the ad's SKAN model, so each read is one start.
    HyBidAd *ad = mock([HyBidAd class]);
    HyBidNativeAd *nativeAd = [self nativeAdWithAd:ad omSession:[self omSessionCreatingSession:NO]];
    UIView *view = [[UIView alloc] init];
    [nativeAd startTrackingView:view withDelegate:nil];
    [nativeAd impressionDetectedWithView:view];
    // Cell reuse: stopTracking ends the SKAN impression.
    [nativeAd stopTracking];

    [nativeAd startTrackingView:[[UIView alloc] init] withDelegate:nil];

    [verifyCount(ad, times(2)) getSkAdNetworkModel];
    [nativeAd stopTracking];
}

- (void)testImpressionCallback_runsWithoutHoldingTheTrackerLock {
    UIWindow *window = [[UIWindow alloc] initWithFrame:CGRectMake(0, 0, 320, 480)];
    window.hidden = NO;
    NSArray<UIView *> *views = [self hiddenViews:1 inWindow:window];
    views[0].hidden = NO;
    PNLiteImpressionTracker *tracker = [[PNLiteImpressionTracker alloc] init];
    HyBidImpressionTrackerClearingDelegate *delegate = [[HyBidImpressionTrackerClearingDelegate alloc] init];
    delegate.tracker = tracker;
    delegate.impression = [self expectationWithDescription:@"impression detected"];
    tracker.delegate = delegate;

    [tracker addView:views[0]];

    [self waitForExpectations:@[delegate.impression] timeout:5];
    XCTAssertTrue(delegate.clearFinishedDuringCallback, @"clear must not wait for the impression callback: a callback that waits on main would deadlock with a clear on main.");
}

- (void)testImpressionReportedFromTwoThreadsAtOnce_isConfirmedOnce {
    HyBidRecordingNativeAdSession *omSession = [self omSessionCreatingSession:YES];
    HyBidNativeAd *nativeAd = [self nativeAdWithAd:nil omSession:omSession];
    HyBidNativeAdImpressionCounter *counter = [self impressionCounter];
    UIView *view = [[UIView alloc] init];
    [nativeAd startTrackingView:view withDelegate:counter];

    dispatch_apply(2, dispatch_get_global_queue(QOS_CLASS_DEFAULT, 0), ^(size_t i) {
        [nativeAd impressionDetectedWithView:view];
    });

    [self waitForExpectations:@[counter.impression, counter.secondImpression] timeout:1];
    [self drainMainQueue];
    XCTAssertEqual([self impressionBeaconsIn:omSession.log], 1);
    XCTAssertEqualObjects([self omCallsIn:omSession.log], (@[@"create", @"start", @"loaded", @"impression"]));
}

// MARK: - VMI-1899: icon and banner downloads finishing together

- (NSString *)imageFileURLStringNamed:(NSString *)name color:(UIColor *)color {
    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(8, 8)];
    NSData *png = [renderer PNGDataWithActions:^(UIGraphicsImageRendererContext *context) {
        [color setFill];
        [context fillRect:CGRectMake(0, 0, 8, 8)];
    }];
    NSURL *url = [NSURL fileURLWithPath:[NSTemporaryDirectory() stringByAppendingPathComponent:name]];
    [png writeToURL:url atomically:YES];
    return url.absoluteString;
}

- (HyBidNativeAdFetchCounter *)fetchCounter {
    HyBidNativeAdFetchCounter *counter = [[HyBidNativeAdFetchCounter alloc] init];
    counter.callback = [self expectationWithDescription:@"fetch callback"];
    return counter;
}

/// Finish only comes after both downloads are stored, so nothing is left to call back after it.
- (HyBidNativeAdFetchCounter *)fetchAssetsUntilFinishedOf:(HyBidNativeAdAssetStub *)nativeAd {
    HyBidNativeAdFetchCounter *counter = [self fetchCounter];
    [nativeAd fetchNativeAdAssetsWithDelegate:counter];
    [self waitForExpectations:@[counter.callback] timeout:5];
    [self drainMainQueue];
    return counter;
}

/// A fail can come while the other download is still running, so give it time to report too.
/// Local files load in well under a millisecond.
- (HyBidNativeAdFetchCounter *)fetchAssetsUntilSettledOf:(HyBidNativeAdAssetStub *)nativeAd {
    HyBidNativeAdFetchCounter *counter = [self fetchCounter];
    counter.extraCallback = [self expectationWithDescription:@"second fetch callback"];
    counter.extraCallback.inverted = YES;
    counter.extraCallback.assertForOverFulfill = NO;
    [nativeAd fetchNativeAdAssetsWithDelegate:counter];
    [self waitForExpectations:@[counter.callback] timeout:5];
    [self waitForExpectations:@[counter.extraCallback] timeout:1];
    return counter;
}

/// Local files make both downloads finish at about the same moment, which used to crash, drop an image,
/// or never call back. Many rounds, because each one hits the overlap only by chance.
- (void)testFetchAssets_iconAndBannerFinishTogether_finishesOnceWithBothImages {
    NSString *iconUrl = [self imageFileURLStringNamed:@"vmi1899-icon.png" color:UIColor.redColor];
    NSString *bannerUrl = [self imageFileURLStringNamed:@"vmi1899-banner.png" color:UIColor.blueColor];

    for (NSInteger round = 0; round < 200; round++) {
        HyBidNativeAdAssetStub *nativeAd = [[HyBidNativeAdAssetStub alloc] initWithAd:nil];
        nativeAd.stubIconUrl = iconUrl;
        nativeAd.stubBannerUrl = bannerUrl;

        HyBidNativeAdFetchCounter *counter = [self fetchAssetsUntilFinishedOf:nativeAd];

        XCTAssertEqual(counter.finishCount, 1, @"round %ld", (long)round);
        XCTAssertEqual(counter.failCount, 0, @"round %ld", (long)round);
        XCTAssertTrue(counter.hadIcon, @"round %ld", (long)round);
        XCTAssertTrue(counter.hadBanner, @"round %ld", (long)round);
        XCTAssertTrue(counter.calledOnMainThread, @"round %ld", (long)round);
        if (counter.finishCount != 1 || !counter.hadIcon || !counter.hadBanner) break;
    }
}

- (void)testFetchAssets_bothDownloadsFail_failsOnce {
    HyBidNativeAdAssetStub *nativeAd = [[HyBidNativeAdAssetStub alloc] initWithAd:nil];
    nativeAd.stubIconUrl = [NSURL fileURLWithPath:@"/nonexistent/vmi1899-icon.png"].absoluteString;
    nativeAd.stubBannerUrl = [NSURL fileURLWithPath:@"/nonexistent/vmi1899-banner.png"].absoluteString;

    HyBidNativeAdFetchCounter *counter = [self fetchAssetsUntilSettledOf:nativeAd];

    XCTAssertEqual(counter.failCount, 1);
    XCTAssertEqual(counter.finishCount, 0);
    XCTAssertTrue(counter.calledOnMainThread);
}

- (void)testFetchAssets_oneDownloadFails_failsOnceAndNeverFinishes {
    HyBidNativeAdAssetStub *nativeAd = [[HyBidNativeAdAssetStub alloc] initWithAd:nil];
    nativeAd.stubIconUrl = [self imageFileURLStringNamed:@"vmi1899-icon.png" color:UIColor.redColor];
    nativeAd.stubBannerUrl = [NSURL fileURLWithPath:@"/nonexistent/vmi1899-banner.png"].absoluteString;

    HyBidNativeAdFetchCounter *counter = [self fetchAssetsUntilSettledOf:nativeAd];

    XCTAssertEqual(counter.failCount, 1);
    XCTAssertEqual(counter.finishCount, 0);
}

- (HyBidNativeAdAssetStub *)nativeAdWithIconUrl:(NSString *)iconUrl bannerUrl:(NSString *)bannerUrl {
    HyBidNativeAdAssetStub *nativeAd = [[HyBidNativeAdAssetStub alloc] initWithAd:nil];
    nativeAd.stubIconUrl = iconUrl;
    nativeAd.stubBannerUrl = bannerUrl;
    return nativeAd;
}

- (void)testFetchAssets_iconOnly_finishesOnceWithIcon {
    NSString *iconUrl = [self imageFileURLStringNamed:@"vmi1899-icon.png" color:UIColor.redColor];
    HyBidNativeAdAssetStub *nativeAd = [self nativeAdWithIconUrl:iconUrl bannerUrl:nil];

    HyBidNativeAdFetchCounter *counter = [self fetchAssetsUntilFinishedOf:nativeAd];

    XCTAssertEqual(counter.finishCount, 1);
    XCTAssertEqual(counter.failCount, 0);
    XCTAssertTrue(counter.hadIcon);
    XCTAssertFalse(counter.hadBanner);
}

- (void)testFetchAssets_sameUrlForIconAndBanner_finishesOnceWithBoth {
    NSString *imageUrl = [self imageFileURLStringNamed:@"vmi1899-icon.png" color:UIColor.redColor];
    HyBidNativeAdAssetStub *nativeAd = [self nativeAdWithIconUrl:imageUrl bannerUrl:imageUrl];

    HyBidNativeAdFetchCounter *counter = [self fetchAssetsUntilSettledOf:nativeAd];

    XCTAssertEqual(counter.finishCount, 1);
    XCTAssertEqual(counter.failCount, 0);
    XCTAssertTrue(counter.hadIcon);
    XCTAssertTrue(counter.hadBanner);
}

- (void)testFetchAssets_noAssets_failsOnceOnMain {
    HyBidNativeAdAssetStub *nativeAd = [self nativeAdWithIconUrl:nil bannerUrl:nil];

    HyBidNativeAdFetchCounter *counter = [self fetchAssetsUntilSettledOf:nativeAd];

    XCTAssertEqual(counter.failCount, 1);
    XCTAssertEqual(counter.finishCount, 0);
    XCTAssertTrue(counter.calledOnMainThread);
}

/// The empty URL fails right away, the other download still runs and must not finish the fetch afterwards.
- (void)testFetchAssets_emptyBannerUrlNextToValidIcon_failsOnceAndNeverFinishes {
    NSString *iconUrl = [self imageFileURLStringNamed:@"vmi1899-icon.png" color:UIColor.redColor];
    HyBidNativeAdAssetStub *nativeAd = [self nativeAdWithIconUrl:iconUrl bannerUrl:@""];

    HyBidNativeAdFetchCounter *counter = [self fetchAssetsUntilSettledOf:nativeAd];

    XCTAssertEqual(counter.failCount, 1);
    XCTAssertEqual(counter.finishCount, 0);
}

- (void)testFetchAssets_fetchAgainAfterFinish_finishesAgainWithBoth {
    NSString *iconUrl = [self imageFileURLStringNamed:@"vmi1899-icon.png" color:UIColor.redColor];
    NSString *bannerUrl = [self imageFileURLStringNamed:@"vmi1899-banner.png" color:UIColor.blueColor];
    HyBidNativeAdAssetStub *nativeAd = [self nativeAdWithIconUrl:iconUrl bannerUrl:bannerUrl];
    [self fetchAssetsUntilFinishedOf:nativeAd];

    HyBidNativeAdFetchCounter *counter = [self fetchAssetsUntilSettledOf:nativeAd];

    XCTAssertEqual(counter.finishCount, 1);
    XCTAssertEqual(counter.failCount, 0);
    XCTAssertTrue(counter.hadIcon);
    XCTAssertTrue(counter.hadBanner);
}

- (void)testFetchAssets_calledFromBackgroundThread_finishesOnceOnMainWithBoth {
    NSString *iconUrl = [self imageFileURLStringNamed:@"vmi1899-icon.png" color:UIColor.redColor];
    NSString *bannerUrl = [self imageFileURLStringNamed:@"vmi1899-banner.png" color:UIColor.blueColor];
    HyBidNativeAdAssetStub *nativeAd = [self nativeAdWithIconUrl:iconUrl bannerUrl:bannerUrl];
    HyBidNativeAdFetchCounter *counter = [self fetchCounter];
    counter.extraCallback = [self expectationWithDescription:@"second fetch callback"];
    counter.extraCallback.inverted = YES;
    counter.extraCallback.assertForOverFulfill = NO;

    dispatch_async(dispatch_get_global_queue(QOS_CLASS_DEFAULT, 0), ^{
        [nativeAd fetchNativeAdAssetsWithDelegate:counter];
    });
    [self waitForExpectations:@[counter.callback] timeout:5];
    [self waitForExpectations:@[counter.extraCallback] timeout:1];

    XCTAssertEqual(counter.finishCount, 1);
    XCTAssertTrue(counter.hadIcon);
    XCTAssertTrue(counter.hadBanner);
    XCTAssertTrue(counter.calledOnMainThread);
}

/// AdMob's adapter holds the ad only from the finish callback on, so the fetch itself has to keep it alive.
- (void)testFetchAssets_publisherDropsAdWhileFetching_stillCallsBackWithBothImages {
    HyBidNativeAdFetchCounter *counter = [self fetchCounter];
    __weak HyBidNativeAdAssetStub *weakNativeAd = nil;
    @autoreleasepool {
        HyBidNativeAdAssetStub *nativeAd = [[HyBidNativeAdAssetStub alloc] initWithAd:nil];
        nativeAd.stubIconUrl = [self imageFileURLStringNamed:@"vmi1899-icon.png" color:UIColor.redColor];
        nativeAd.stubBannerUrl = [self imageFileURLStringNamed:@"vmi1899-banner.png" color:UIColor.blueColor];
        weakNativeAd = nativeAd;
        [nativeAd fetchNativeAdAssetsWithDelegate:counter];
    }

    [self waitForExpectations:@[counter.callback] timeout:5];
    [self drainMainQueue];

    XCTAssertEqual(counter.finishCount, 1);
    XCTAssertTrue(counter.hadIcon);
    XCTAssertTrue(counter.hadBanner);
    XCTAssertNil(weakNativeAd, @"the ad is released once the fetch is done");
}

- (HyBidAd *)hyBidAdFromTestBundle {
    NSBundle *bundle = [NSBundle bundleForClass:[self class]];
    NSString *path = [bundle pathForResource:@"adResponse" ofType:@"txt"];
    if (!path) return nil;
    NSData *data = [NSData dataWithContentsOfFile:path];
    if (!data) return nil;
    NSDictionary *json = [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL];
    if (![json isKindOfClass:[NSDictionary class]]) return nil;
    PNLiteResponseModel *response = [[PNLiteResponseModel alloc] initWithDictionary:json];
    if (!response.ads.count) return nil;
    return [[HyBidAd alloc] initWithData:response.ads.firstObject withZoneID:@"4"];
}

@end
