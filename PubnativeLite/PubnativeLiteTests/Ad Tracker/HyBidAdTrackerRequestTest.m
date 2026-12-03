// 
// HyBid SDK License
//
// https://github.com/pubnative/pubnative-hybid-ios-sdk/blob/main/LICENSE
//

#import <XCTest/XCTest.h>
#import <OCMockito/OCMockito.h>
#import "HyBidAdTrackerRequest.h"
#import "HyBidAdTracker.h"
#import "PNLiteHttpRequest.h"
#import "HyBidDataModel.h"
#import "HyBidURLDriller.h"
#import "HyBidJSBeaconLoader+Testing.h"
#import "PNLiteData.h"

#if __has_include(<HyBid/HyBid-Swift.h>)
    #import <HyBid/HyBid-Swift.h>
#else
    #import "HyBid-Swift.h"
#endif

@interface HyBidAdTrackerRequest()

@property (nonatomic, weak) NSObject <HyBidAdTrackerRequestDelegate> *delegate;
- (void)invokeDidStart;
- (void)invokeDidLoad;
- (void)invokeDidFail:(NSError *)error;
- (void)request:(PNLiteHttpRequest *)request didFailWithError:(NSError *)error;
@end

@interface HyBidAdTracker ()
@property (nonatomic, assign) BOOL automaticClickTracked;
@property (nonatomic, assign) BOOL automaticCustomEndCardClickTracked;
@property (nonatomic, assign) BOOL automaticDefaultEndCardClickTracked;
- (instancetype)initWithAdTrackerRequest:(HyBidAdTrackerRequest *)adTrackerRequest
                      withImpressionURLs:(NSArray *)impressionURLs
         withCustomEndcardImpressionURLs:(NSArray *)customEndcardImpressionURLs
                           withClickURLs:(NSArray *)clickURLs
              withCustomEndcardClickURLs:(NSArray *)customEndcardClickURLs
                   withCustomCTATracking:(HyBidCustomCTATracking *)customCTATracking;
- (void)trackURLs:(NSArray *)URLs withTrackingType:(NSString *)trackingType;
@end

@interface HyBidAdTrackerRequestTest : XCTestCase

@end

@implementation HyBidAdTrackerRequestTest

- (void)setUp
{
    [super setUp];
}

- (void)tearDown
{
    [super tearDown];
}

- (void)test_trackAdWithDelegate_withNilDelegateAndWithValidUrl_shouldPass
{
    HyBidAdTrackerRequest *request = [[HyBidAdTrackerRequest alloc] init];
    [request trackAdWithDelegate:nil withURL:@"validURL" withTrackingType:request.trackingType];
}

- (void)test_trackAdWithDelegate_withValidDelegateAndWithNilUrl_shouldPass
{
    HyBidAdTrackerRequest *request = [[HyBidAdTrackerRequest alloc] init];
    NSObject <HyBidAdTrackerRequestDelegate> *delegate = mockProtocol(@protocol(HyBidAdTrackerRequestDelegate));
    [request trackAdWithDelegate:delegate withURL:nil withTrackingType:request.trackingType];
}

- (void)test_trackAdWithDelegate_withValidDelegateAndWithEmptyUrl_shouldPass
{
    HyBidAdTrackerRequest *request = [[HyBidAdTrackerRequest alloc] init];
    NSObject <HyBidAdTrackerRequestDelegate> *delegate = mockProtocol(@protocol(HyBidAdTrackerRequestDelegate));
    [request trackAdWithDelegate:delegate withURL:@"" withTrackingType:request.trackingType];
}

- (void)test_trackAdWithDelegate_withValidDelegateAndWithValidUrl_shouldPass
{
    HyBidAdTrackerRequest *request = [[HyBidAdTrackerRequest alloc] init];
    NSObject <HyBidAdTrackerRequestDelegate> *delegate = mockProtocol(@protocol(HyBidAdTrackerRequestDelegate));
    [request trackAdWithDelegate:delegate withURL:@"validURL" withTrackingType:request.trackingType];
}

- (void)test_invokeDidStart_withNilListener_shouldPass
{
    HyBidAdTrackerRequest *request = [[HyBidAdTrackerRequest alloc] init];
    request.delegate = nil;
    [request invokeDidStart];
    
    XCTestExpectation *expectation = [self expectationWithDescription:@"expectation"];
    dispatch_async(dispatch_get_main_queue(), ^{
        [expectation fulfill];
    });
    [self waitForExpectationsWithTimeout:5 handler:^(NSError *error) {
        NSLog(@"error: %@", error);
    }];
}

- (void)test_invokeDidStart_withValidListener_shouldCallback
{
    HyBidAdTrackerRequest *request = [[HyBidAdTrackerRequest alloc] init];
    NSObject<HyBidAdTrackerRequestDelegate> *delegate = mockProtocol(@protocol(HyBidAdTrackerRequestDelegate));
    request.delegate = delegate;
    [request invokeDidStart];
    
    XCTestExpectation *expectation = [self expectationWithDescription:@"expectation"];
    dispatch_async(dispatch_get_main_queue(), ^{
        [verify(delegate) requestDidStart:request];
        [expectation fulfill];
    });
    [self waitForExpectationsWithTimeout:5 handler:^(NSError *error) {
        NSLog(@"error: %@", error);
    }];
}

- (void)test_invokeDidLoad_withNilListener_shouldPass
{
    HyBidAdTrackerRequest *request = [[HyBidAdTrackerRequest alloc] init];
    request.delegate = nil;
    [request invokeDidStart];
    
    XCTestExpectation *expectation = [self expectationWithDescription:@"expectation"];
    dispatch_async(dispatch_get_main_queue(), ^{
        [expectation fulfill];
    });
    [self waitForExpectationsWithTimeout:5 handler:^(NSError *error) {
        NSLog(@"error: %@", error);
    }];
}

- (void)test_invokeDidLoad_withValidListener_shouldCallback
{
    HyBidAdTrackerRequest *request = [[HyBidAdTrackerRequest alloc] init];
    NSObject<HyBidAdTrackerRequestDelegate> *delegate = mockProtocol(@protocol(HyBidAdTrackerRequestDelegate));
    request.delegate = delegate;
    [request invokeDidLoad];
    
    XCTestExpectation *expectation = [self expectationWithDescription:@"expectation"];
    dispatch_async(dispatch_get_main_queue(), ^{
        [verify(delegate) requestDidFinish:request];
        [expectation fulfill];
    });
    [self waitForExpectationsWithTimeout:5 handler:^(NSError *error) {
        NSLog(@"error: %@", error);
    }];
}

- (void)test_invokeDidFail_withNilListener_shouldPass
{
    HyBidAdTrackerRequest *request = [[HyBidAdTrackerRequest alloc] init];
    request.delegate = nil;
    NSError *error = mock([NSError class]);
    [request invokeDidFail:error];
    
    XCTestExpectation *expectation = [self expectationWithDescription:@"expectation"];
    dispatch_async(dispatch_get_main_queue(), ^{
        [expectation fulfill];
    });
    [self waitForExpectationsWithTimeout:5 handler:^(NSError *error) {
        NSLog(@"error: %@", error);
    }];
}

- (void)test_invokeDidFail_withValidListener_shouldCallback
{
    HyBidAdTrackerRequest *request = [[HyBidAdTrackerRequest alloc] init];
    NSObject<HyBidAdTrackerRequestDelegate> *delegate = mockProtocol(@protocol(HyBidAdTrackerRequestDelegate));
    request.delegate = delegate;
    NSError *error = mock([NSError class]);
    [request invokeDidFail:error];

    XCTestExpectation *expectation = [self expectationWithDescription:@"expectation"];
    dispatch_async(dispatch_get_main_queue(), ^{
        [verify(delegate) request:request didFailWithError:error];
        [expectation fulfill];
    });
    [self waitForExpectationsWithTimeout:5 handler:^(NSError *error) {
        NSLog(@"error: %@", error);
    }];
}

#pragma mark - HyBidAdTracker helpers

- (HyBidAdTracker *)makeTracker
{
    HyBidAdTrackerRequest *mockRequest = mock([HyBidAdTrackerRequest class]);
    return [[HyBidAdTracker alloc] initWithAdTrackerRequest:mockRequest
                                         withImpressionURLs:@[]
                                withCustomEndcardImpressionURLs:@[]
                                              withClickURLs:@[]
                                   withCustomEndcardClickURLs:@[]
                                        withCustomCTATracking:nil];
}

#pragma mark - trackStorekitAutomaticDefaultEndCardClickWithAdFormat (VMI-1534)

- (void)test_trackStorekitAutomaticDefaultEndCardClick_firstCall_setsFlag
{
    HyBidAdTracker *tracker = [self makeTracker];
    [tracker trackStorekitAutomaticDefaultEndCardClickWithAdFormat:@"fullscreen"];
    XCTAssertTrue(tracker.automaticDefaultEndCardClickTracked);
}

- (void)test_trackStorekitAutomaticDefaultEndCardClick_secondCall_isIdempotent
{
    HyBidAdTracker *tracker = [self makeTracker];
    [tracker trackStorekitAutomaticDefaultEndCardClickWithAdFormat:@"fullscreen"];
    [tracker trackStorekitAutomaticDefaultEndCardClickWithAdFormat:@"fullscreen"];
    XCTAssertTrue(tracker.automaticDefaultEndCardClickTracked);
}

- (void)test_trackStorekitAutomaticDefaultEndCardClick_afterAutomaticClickTracked_stillFiresEvent
{
    // VMI-1534: automaticClickTracked set by SKOverlay/video must not block the default endcard SDK event
    HyBidAdTracker *tracker = [self makeTracker];
    tracker.automaticClickTracked = YES;
    [tracker trackStorekitAutomaticDefaultEndCardClickWithAdFormat:@"fullscreen"];
    XCTAssertTrue(tracker.automaticDefaultEndCardClickTracked);
}

- (void)test_trackStorekitAutomaticDefaultEndCardClick_doesNotOverrideAutomaticClickTracked
{
    // automaticClickTracked already YES — URL tracking skipped, flag stays YES
    HyBidAdTracker *tracker = [self makeTracker];
    tracker.automaticClickTracked = YES;
    [tracker trackStorekitAutomaticDefaultEndCardClickWithAdFormat:@"fullscreen"];
    XCTAssertTrue(tracker.automaticClickTracked);
}

#pragma mark - trackSKOverlayAutomaticCustomEndCardClickWithAdFormat

- (void)test_trackSKOverlayAutomaticCustomEndCardClick_firstCall_setsBothFlags
{
    HyBidAdTracker *tracker = [self makeTracker];
    [tracker trackSKOverlayAutomaticCustomEndCardClickWithAdFormat:@"fullscreen"];
    XCTAssertTrue(tracker.automaticClickTracked);
    XCTAssertTrue(tracker.automaticCustomEndCardClickTracked);
}

- (void)test_trackSKOverlayAutomaticCustomEndCardClick_secondCall_isIdempotent
{
    HyBidAdTracker *tracker = [self makeTracker];
    [tracker trackSKOverlayAutomaticCustomEndCardClickWithAdFormat:@"fullscreen"];
    [tracker trackSKOverlayAutomaticCustomEndCardClickWithAdFormat:@"fullscreen"];
    XCTAssertTrue(tracker.automaticClickTracked);
    XCTAssertTrue(tracker.automaticCustomEndCardClickTracked);
}

- (void)test_trackSKOverlayAutomaticCustomEndCardClick_whenBothFlagsSet_returnsEarly
{
    HyBidAdTracker *tracker = [self makeTracker];
    tracker.automaticCustomEndCardClickTracked = YES;
    tracker.automaticClickTracked = YES;
    [tracker trackSKOverlayAutomaticCustomEndCardClickWithAdFormat:@"fullscreen"];
    // automaticDefaultEndCardClickTracked must remain unaffected
    XCTAssertFalse(tracker.automaticDefaultEndCardClickTracked);
}

#pragma mark - trackStorekitAutomaticCustomEndCardClickWithAdFormat

- (void)test_trackStorekitAutomaticCustomEndCardClick_firstCall_setsBothFlags
{
    HyBidAdTracker *tracker = [self makeTracker];
    [tracker trackStorekitAutomaticCustomEndCardClickWithAdFormat:@"fullscreen"];
    XCTAssertTrue(tracker.automaticClickTracked);
    XCTAssertTrue(tracker.automaticCustomEndCardClickTracked);
}

- (void)test_trackStorekitAutomaticCustomEndCardClick_secondCall_isIdempotent
{
    HyBidAdTracker *tracker = [self makeTracker];
    [tracker trackStorekitAutomaticCustomEndCardClickWithAdFormat:@"fullscreen"];
    [tracker trackStorekitAutomaticCustomEndCardClickWithAdFormat:@"fullscreen"];
    XCTAssertTrue(tracker.automaticClickTracked);
    XCTAssertTrue(tracker.automaticCustomEndCardClickTracked);
}

- (void)test_trackStorekitAutomaticCustomEndCardClick_whenBothFlagsSet_returnsEarly
{
    HyBidAdTracker *tracker = [self makeTracker];
    tracker.automaticCustomEndCardClickTracked = YES;
    tracker.automaticClickTracked = YES;
    [tracker trackStorekitAutomaticCustomEndCardClickWithAdFormat:@"fullscreen"];
    // automaticDefaultEndCardClickTracked must remain unaffected
    XCTAssertFalse(tracker.automaticDefaultEndCardClickTracked);
}

#pragma mark - VMI-1712: one automatic click SDK event per mechanism per ad view

// Runs `scenario` against a fresh tracker with reporting on, waits for the reporting
// manager's private queue to drain, and returns the automatic click SDK event types
// it recorded, in order. This is the same list the demo app's SDK event list shows.
- (NSArray<NSString *> *)automaticClickEventTypesReportedBy:(void (^)(HyBidAdTracker *tracker))scenario
{
    BOOL previousReporting = [HyBidSDKConfig sharedConfig].reporting;
    [HyBidSDKConfig sharedConfig].reporting = YES;
    [[HyBidReportingManager sharedInstance] clearEvents];

    scenario([self makeTracker]);

    // The manager appends on a serial queue, so once this marker has landed every event
    // reported before it has landed too. No fixed sleep needed.
    HyBidReportingEvent *marker = [[HyBidReportingEvent alloc] initWith:@"vmi1712_test_marker" adFormat:nil properties:nil];
    [[HyBidReportingManager sharedInstance] reportEventFor:marker];
    NSPredicate *markerLanded = [NSPredicate predicateWithBlock:^BOOL(id _Nullable obj, NSDictionary<NSString *,id> * _Nullable bindings) {
        return [[HyBidReportingManager sharedInstance].events containsObject:marker];
    }];
    [self expectationForPredicate:markerLanded evaluatedWithObject:nil handler:nil];
    [self waitForExpectationsWithTimeout:5 handler:nil];

    NSMutableArray<NSString *> *types = [NSMutableArray array];
    for (HyBidReportingEvent *event in [HyBidReportingManager sharedInstance].events) {
        if ([event.eventType containsString:@"_automatic_"]) {
            [types addObject:event.eventType];
        }
    }

    [[HyBidReportingManager sharedInstance] clearEvents];
    [HyBidSDKConfig sharedConfig].reporting = previousReporting;
    return types;
}

// The ticket's scenario: SKOverlay presents over the video, then again over the custom end card.
- (void)test_skOverlayAutomaticClick_videoThenCustomEndCard_reportsOneSDKEvent
{
    NSArray<NSString *> *reported = [self automaticClickEventTypesReportedBy:^(HyBidAdTracker *tracker) {
        [tracker trackSKOverlayAutomaticClickWithAdFormat:@"fullscreen"];
        [tracker trackSKOverlayAutomaticCustomEndCardClickWithAdFormat:@"fullscreen"];
    }];

    XCTAssertEqualObjects(reported, @[HyBidReportingEventType.SKOVERLAY_AUTOMATIC_CLICK]);
}

- (void)test_skOverlayAutomaticClick_defaultEndCardThenCustomEndCard_reportsOneSDKEvent
{
    NSArray<NSString *> *reported = [self automaticClickEventTypesReportedBy:^(HyBidAdTracker *tracker) {
        [tracker trackSKOverlayAutomaticDefaultEndCardClickWithAdFormat:@"fullscreen"];
        [tracker trackSKOverlayAutomaticCustomEndCardClickWithAdFormat:@"fullscreen"];
    }];

    XCTAssertEqualObjects(reported, @[HyBidReportingEventType.SKOVERLAY_AUTOMATIC_DEFAULT_ENDCARD_CLICK]);
}

- (void)test_storekitAutomaticClick_videoThenCustomEndCard_reportsOneSDKEvent
{
    NSArray<NSString *> *reported = [self automaticClickEventTypesReportedBy:^(HyBidAdTracker *tracker) {
        [tracker trackStorekitAutomaticClickWithAdFormat:@"fullscreen"];
        [tracker trackStorekitAutomaticCustomEndCardClickWithAdFormat:@"fullscreen"];
    }];

    XCTAssertEqualObjects(reported, @[HyBidReportingEventType.STOREKIT_AUTOMATIC_CLICK]);
}

- (void)test_storekitAutomaticClick_defaultEndCardThenCustomEndCard_reportsOneSDKEvent
{
    NSArray<NSString *> *reported = [self automaticClickEventTypesReportedBy:^(HyBidAdTracker *tracker) {
        [tracker trackStorekitAutomaticDefaultEndCardClickWithAdFormat:@"fullscreen"];
        [tracker trackStorekitAutomaticCustomEndCardClickWithAdFormat:@"fullscreen"];
    }];

    XCTAssertEqualObjects(reported, @[HyBidReportingEventType.STOREKIT_AUTOMATIC_DEFAULT_ENDCARD_CLICK]);
}

// Ruling (VMI-1700 AC6, product comment on VMI-1673): the latch is per mechanism, so SKOverlay
// and AutoStoreKit each still report their own automatic click in the same ad view.
- (void)test_skOverlayVideoThenStorekitDefaultEndCard_reportsOneSDKEventPerMechanism
{
    NSArray<NSString *> *reported = [self automaticClickEventTypesReportedBy:^(HyBidAdTracker *tracker) {
        [tracker trackSKOverlayAutomaticClickWithAdFormat:@"fullscreen"];
        [tracker trackStorekitAutomaticDefaultEndCardClickWithAdFormat:@"fullscreen"];
    }];

    NSArray<NSString *> *expected = @[HyBidReportingEventType.SKOVERLAY_AUTOMATIC_CLICK,
                                      HyBidReportingEventType.STOREKIT_AUTOMATIC_DEFAULT_ENDCARD_CLICK];
    XCTAssertEqualObjects(reported, expected);
}

// VMI-1796: SKOverlay reaches the custom end card before AutoStoreKit. AutoStoreKit must still report.
- (void)test_skOverlayCustomEndCardThenStorekitCustomEndCard_reportsOneSDKEventPerMechanism
{
    NSArray<NSString *> *reported = [self automaticClickEventTypesReportedBy:^(HyBidAdTracker *tracker) {
        [tracker trackSKOverlayAutomaticClickWithAdFormat:@"fullscreen"];
        [tracker trackSKOverlayAutomaticCustomEndCardClickWithAdFormat:@"fullscreen"];
        [tracker trackStorekitAutomaticCustomEndCardClickWithAdFormat:@"fullscreen"];
    }];

    NSArray<NSString *> *expected = @[HyBidReportingEventType.SKOVERLAY_AUTOMATIC_CLICK,
                                      HyBidReportingEventType.STOREKIT_AUTOMATIC_CUSTOM_ENDCARD_CLICK];
    XCTAssertEqualObjects(reported, expected);
}

// VMI-1796: AutoStoreKit reaches the custom end card before SKOverlay. SKOverlay must still report.
- (void)test_storekitCustomEndCardThenSKOverlayCustomEndCard_reportsOneSDKEventPerMechanism
{
    NSArray<NSString *> *reported = [self automaticClickEventTypesReportedBy:^(HyBidAdTracker *tracker) {
        [tracker trackStorekitAutomaticCustomEndCardClickWithAdFormat:@"fullscreen"];
        [tracker trackSKOverlayAutomaticCustomEndCardClickWithAdFormat:@"fullscreen"];
    }];

    NSArray<NSString *> *expected = @[HyBidReportingEventType.STOREKIT_AUTOMATIC_CUSTOM_ENDCARD_CLICK,
                                      HyBidReportingEventType.SKOVERLAY_AUTOMATIC_CUSTOM_ENDCARD_CLICK];
    XCTAssertEqualObjects(reported, expected);
}

// VMI-1796: SKOverlay presents over the video, then AutoStoreKit reaches the custom end card
// before SKOverlay does. Each mechanism reports once.
- (void)test_skOverlayVideoThenStorekitCustomEndCardThenSKOverlayCustomEndCard_reportsOneSDKEventPerMechanism
{
    NSArray<NSString *> *reported = [self automaticClickEventTypesReportedBy:^(HyBidAdTracker *tracker) {
        [tracker trackSKOverlayAutomaticClickWithAdFormat:@"fullscreen"];
        [tracker trackStorekitAutomaticCustomEndCardClickWithAdFormat:@"fullscreen"];
        [tracker trackSKOverlayAutomaticCustomEndCardClickWithAdFormat:@"fullscreen"];
    }];

    NSArray<NSString *> *expected = @[HyBidReportingEventType.SKOVERLAY_AUTOMATIC_CLICK,
                                      HyBidReportingEventType.STOREKIT_AUTOMATIC_CUSTOM_ENDCARD_CLICK];
    XCTAssertEqualObjects(reported, expected);
}

// VMI-1796: no end card, SKOverlay presents over the video before AutoStoreKit. AutoStoreKit must still report.
- (void)test_skOverlayVideoThenStorekitVideo_reportsOneSDKEventPerMechanism
{
    NSArray<NSString *> *reported = [self automaticClickEventTypesReportedBy:^(HyBidAdTracker *tracker) {
        [tracker trackSKOverlayAutomaticClickWithAdFormat:@"fullscreen"];
        [tracker trackStorekitAutomaticClickWithAdFormat:@"fullscreen"];
    }];

    NSArray<NSString *> *expected = @[HyBidReportingEventType.SKOVERLAY_AUTOMATIC_CLICK,
                                      HyBidReportingEventType.STOREKIT_AUTOMATIC_CLICK];
    XCTAssertEqualObjects(reported, expected);
}

// VMI-1796: AutoStoreKit reaches the default end card before SKOverlay. SKOverlay must still report.
- (void)test_storekitDefaultEndCardThenSKOverlayDefaultEndCard_reportsOneSDKEventPerMechanism
{
    NSArray<NSString *> *reported = [self automaticClickEventTypesReportedBy:^(HyBidAdTracker *tracker) {
        [tracker trackStorekitAutomaticDefaultEndCardClickWithAdFormat:@"fullscreen"];
        [tracker trackSKOverlayAutomaticDefaultEndCardClickWithAdFormat:@"fullscreen"];
    }];

    NSArray<NSString *> *expected = @[HyBidReportingEventType.STOREKIT_AUTOMATIC_DEFAULT_ENDCARD_CLICK,
                                      HyBidReportingEventType.SKOVERLAY_AUTOMATIC_DEFAULT_ENDCARD_CLICK];
    XCTAssertEqualObjects(reported, expected);
}

// VMI-1796: no end card, AutoStoreKit presents over the video before SKOverlay. SKOverlay must still report.
- (void)test_storekitVideoThenSKOverlayVideo_reportsOneSDKEventPerMechanism
{
    NSArray<NSString *> *reported = [self automaticClickEventTypesReportedBy:^(HyBidAdTracker *tracker) {
        [tracker trackStorekitAutomaticClickWithAdFormat:@"fullscreen"];
        [tracker trackSKOverlayAutomaticClickWithAdFormat:@"fullscreen"];
    }];

    NSArray<NSString *> *expected = @[HyBidReportingEventType.STOREKIT_AUTOMATIC_CLICK,
                                      HyBidReportingEventType.SKOVERLAY_AUTOMATIC_CLICK];
    XCTAssertEqualObjects(reported, expected);
}

// VMI-1796: both mechanisms on the video still send the shared click URL only once.
- (void)test_skOverlayVideoThenStorekitVideo_sendsClickURLOnce
{
    HyBidAdTrackerRequest *mockRequest = mock([HyBidAdTrackerRequest class]);
    NSString *clickURL = @"https://example.com/click";
    HyBidAdTracker *tracker = [[HyBidAdTracker alloc] initWithAdTrackerRequest:mockRequest
                                                            withImpressionURLs:@[]
                                               withCustomEndcardImpressionURLs:@[]
                                                                 withClickURLs:@[[self dataModelWithURL:clickURL]]
                                                    withCustomEndcardClickURLs:@[]
                                                         withCustomCTATracking:nil];

    [tracker trackSKOverlayAutomaticClickWithAdFormat:@"fullscreen"];
    [tracker trackStorekitAutomaticClickWithAdFormat:@"fullscreen"];

    [verifyCount(mockRequest, times(1)) trackAdWithDelegate:tracker
                                                    withURL:clickURL
                                           withTrackingType:PNLiteAdTrackerClick];
}

// VMI-1796: both mechanisms on the custom end card still send the shared click URL and the
// custom end card click URL only once each.
- (void)test_skOverlayCustomEndCardThenStorekitCustomEndCard_sendsClickURLsOnce
{
    HyBidAdTrackerRequest *mockRequest = mock([HyBidAdTrackerRequest class]);
    NSString *clickURL = @"https://example.com/click";
    NSString *customEndCardClickURL = @"https://example.com/custom_endcard_click";
    HyBidAdTracker *tracker = [[HyBidAdTracker alloc] initWithAdTrackerRequest:mockRequest
                                                            withImpressionURLs:@[]
                                               withCustomEndcardImpressionURLs:@[]
                                                                 withClickURLs:@[[self dataModelWithURL:clickURL]]
                                                    withCustomEndcardClickURLs:@[[self dataModelWithURL:customEndCardClickURL]]
                                                         withCustomCTATracking:nil];

    [tracker trackSKOverlayAutomaticClickWithAdFormat:@"fullscreen"];
    [tracker trackSKOverlayAutomaticCustomEndCardClickWithAdFormat:@"fullscreen"];
    [tracker trackStorekitAutomaticCustomEndCardClickWithAdFormat:@"fullscreen"];

    [verifyCount(mockRequest, times(1)) trackAdWithDelegate:tracker
                                                    withURL:clickURL
                                           withTrackingType:PNLiteAdTrackerClick];
    [verifyCount(mockRequest, times(1)) trackAdWithDelegate:tracker
                                                    withURL:customEndCardClickURL
                                           withTrackingType:HyBidReportingEventType.CUSTOM_ENDCARD_CLICK];
}

// VMI-1735: the SDK event latch must not touch the ad-server click beacons. After the video
// surface reported, the custom end card still sends its own declared click URL.
- (void)test_skOverlayAutomaticClick_videoThenCustomEndCard_stillSendsCustomEndCardClickURL
{
    HyBidAdTrackerRequest *mockRequest = mock([HyBidAdTrackerRequest class]);
    NSString *customEndCardClickURL = @"https://example.com/custom_endcard_click";
    HyBidAdTracker *tracker = [[HyBidAdTracker alloc] initWithAdTrackerRequest:mockRequest
                                                            withImpressionURLs:@[]
                                               withCustomEndcardImpressionURLs:@[]
                                                                 withClickURLs:@[]
                                                    withCustomEndcardClickURLs:@[[self dataModelWithURL:customEndCardClickURL]]
                                                         withCustomCTATracking:nil];

    [tracker trackSKOverlayAutomaticClickWithAdFormat:@"fullscreen"];
    [tracker trackSKOverlayAutomaticCustomEndCardClickWithAdFormat:@"fullscreen"];

    [verifyCount(mockRequest, times(1)) trackAdWithDelegate:tracker
                                                    withURL:customEndCardClickURL
                                           withTrackingType:HyBidReportingEventType.CUSTOM_ENDCARD_CLICK];
}

#pragma mark - VMI-1548: invokeDidLoad URL capture

- (void)test_invokeDidLoad_preservesURLCapturedAtCallTime
{
    // invokeDidLoad must capture urlString before the async dispatch so that concurrent
    // requests using the same adTrackerRequest don't overwrite each other's URL.
    HyBidAdTrackerRequest *request = [[HyBidAdTrackerRequest alloc] init];
    NSObject<HyBidAdTrackerRequestDelegate> *delegate = mockProtocol(@protocol(HyBidAdTrackerRequestDelegate));
    request.delegate = delegate;
    request.urlString = @"url_original";
    request.trackingType = @"click";

    [request invokeDidLoad];
    // Overwrite synchronously — the dispatched block has not run yet (tests run on main thread)
    request.urlString = @"url_overwritten";
    request.trackingType = @"impression";

    XCTestExpectation *expectation = [self expectationWithDescription:@"url preserved in invokeDidLoad"];
    dispatch_async(dispatch_get_main_queue(), ^{
        // invokeDidLoad's block ran first (FIFO) and restored urlString to the captured value
        XCTAssertEqualObjects(request.urlString, @"url_original");
        XCTAssertEqualObjects(request.trackingType, @"click");
        [expectation fulfill];
    });
    [self waitForExpectationsWithTimeout:5 handler:^(NSError *error) {
        NSLog(@"error: %@", error);
    }];
}

- (void)test_invokeDidLoad_callsDelegateAfterRestoringURL
{
    HyBidAdTrackerRequest *request = [[HyBidAdTrackerRequest alloc] init];
    NSObject<HyBidAdTrackerRequestDelegate> *delegate = mockProtocol(@protocol(HyBidAdTrackerRequestDelegate));
    request.delegate = delegate;
    request.urlString = @"https://example.com/click";
    request.trackingType = @"click";

    [request invokeDidLoad];
    request.urlString = @"https://example.com/other";

    XCTestExpectation *expectation = [self expectationWithDescription:@"delegate called with captured url"];
    dispatch_async(dispatch_get_main_queue(), ^{
        [verify(delegate) requestDidFinish:request];
        XCTAssertEqualObjects(request.urlString, @"https://example.com/click");
        [expectation fulfill];
    });
    [self waitForExpectationsWithTimeout:5 handler:^(NSError *error) {
        NSLog(@"error: %@", error);
    }];
}

#pragma mark - VMI-1548: invokeDidFail URL capture

- (void)test_invokeDidFail_preservesURLCapturedAtCallTime
{
    HyBidAdTrackerRequest *request = [[HyBidAdTrackerRequest alloc] init];
    NSObject<HyBidAdTrackerRequestDelegate> *delegate = mockProtocol(@protocol(HyBidAdTrackerRequestDelegate));
    request.delegate = delegate;
    request.urlString = @"url_original";
    request.trackingType = @"click";
    NSError *error = [NSError errorWithDomain:@"test" code:-1 userInfo:@{NSLocalizedDescriptionKey: @"test error"}];

    [request invokeDidFail:error];
    // Overwrite synchronously before the dispatched block runs
    request.urlString = @"url_overwritten";
    request.trackingType = @"impression";

    XCTestExpectation *expectation = [self expectationWithDescription:@"url preserved in invokeDidFail"];
    dispatch_async(dispatch_get_main_queue(), ^{
        XCTAssertEqualObjects(request.urlString, @"url_original");
        XCTAssertEqualObjects(request.trackingType, @"click");
        [expectation fulfill];
    });
    [self waitForExpectationsWithTimeout:5 handler:^(NSError *error) {
        NSLog(@"error: %@", error);
    }];
}

- (void)test_invokeDidFail_callsDelegateAfterRestoringURL
{
    HyBidAdTrackerRequest *request = [[HyBidAdTrackerRequest alloc] init];
    NSObject<HyBidAdTrackerRequestDelegate> *delegate = mockProtocol(@protocol(HyBidAdTrackerRequestDelegate));
    request.delegate = delegate;
    request.urlString = @"https://example.com/click";
    request.trackingType = @"click";
    NSError *error = [NSError errorWithDomain:@"test" code:-1 userInfo:@{NSLocalizedDescriptionKey: @"test error"}];

    [request invokeDidFail:error];
    request.urlString = @"https://example.com/other";

    XCTestExpectation *expectation = [self expectationWithDescription:@"delegate called with captured url on fail"];
    dispatch_async(dispatch_get_main_queue(), ^{
        [verify(delegate) request:request didFailWithError:error];
        XCTAssertEqualObjects(request.urlString, @"https://example.com/click");
        [expectation fulfill];
    });
    [self waitForExpectationsWithTimeout:5 handler:^(NSError *error) {
        NSLog(@"error: %@", error);
    }];
}

#pragma mark - VMI-1548: PNLiteHttpRequestDelegate request:didFailWithError: URL capture

- (void)test_httpRequestDidFail_capturesURLFromRequestArgumentNotSelf
{
    // The fix captures urlString/trackingType from the PNLiteHttpRequest argument, not from
    // self, so that a shared adTrackerRequest picks up the correct per-request URL.
    HyBidAdTrackerRequest *adTrackerRequest = [[HyBidAdTrackerRequest alloc] init];
    NSObject<HyBidAdTrackerRequestDelegate> *delegate = mockProtocol(@protocol(HyBidAdTrackerRequestDelegate));
    adTrackerRequest.delegate = delegate;
    adTrackerRequest.urlString = @"self_url_should_not_be_used";
    adTrackerRequest.trackingType = @"impression";

    PNLiteHttpRequest *httpRequest = mock([PNLiteHttpRequest class]);
    [given([httpRequest urlString]) willReturn:@"request_url"];
    [given([httpRequest trackingType]) willReturn:@"click"];

    NSError *error = [NSError errorWithDomain:@"test" code:-1 userInfo:@{NSLocalizedDescriptionKey: @"network fail"}];
    [adTrackerRequest request:httpRequest didFailWithError:error];

    XCTestExpectation *expectation = [self expectationWithDescription:@"url from http request"];
    dispatch_async(dispatch_get_main_queue(), ^{
        XCTAssertEqualObjects(adTrackerRequest.urlString, @"request_url");
        XCTAssertEqualObjects(adTrackerRequest.trackingType, @"click");
        [expectation fulfill];
    });
    [self waitForExpectationsWithTimeout:5 handler:^(NSError *error) {
        NSLog(@"error: %@", error);
    }];
}

- (void)test_httpRequestDidFail_callsDelegateWithURLFromRequest
{
    HyBidAdTrackerRequest *adTrackerRequest = [[HyBidAdTrackerRequest alloc] init];
    NSObject<HyBidAdTrackerRequestDelegate> *delegate = mockProtocol(@protocol(HyBidAdTrackerRequestDelegate));
    adTrackerRequest.delegate = delegate;

    PNLiteHttpRequest *httpRequest = mock([PNLiteHttpRequest class]);
    [given([httpRequest urlString]) willReturn:@"https://example.com/click"];
    [given([httpRequest trackingType]) willReturn:@"click"];

    NSError *error = [NSError errorWithDomain:@"test" code:-1 userInfo:@{NSLocalizedDescriptionKey: @"network fail"}];
    [adTrackerRequest request:httpRequest didFailWithError:error];

    XCTestExpectation *expectation = [self expectationWithDescription:@"delegate notified"];
    dispatch_async(dispatch_get_main_queue(), ^{
        [verify(delegate) request:adTrackerRequest didFailWithError:error];
        [expectation fulfill];
    });
    [self waitForExpectationsWithTimeout:5 handler:^(NSError *error) {
        NSLog(@"error: %@", error);
    }];
}

- (void)test_httpRequestDidFail_calledFromBackgroundThread_stillCallsDelegateOnMainThread
{
    HyBidAdTrackerRequest *adTrackerRequest = [[HyBidAdTrackerRequest alloc] init];

    __block BOOL calledOnMainThread = NO;
    XCTestExpectation *expectation = [self expectationWithDescription:@"delegate on main thread"];

    // Use a real delegate to capture the thread at callback time
    id<HyBidAdTrackerRequestDelegate> capturingDelegate = mockProtocol(@protocol(HyBidAdTrackerRequestDelegate));
    adTrackerRequest.delegate = capturingDelegate;

    PNLiteHttpRequest *httpRequest = mock([PNLiteHttpRequest class]);
    [given([httpRequest urlString]) willReturn:@"https://example.com/click"];
    [given([httpRequest trackingType]) willReturn:@"click"];

    NSError *error = [NSError errorWithDomain:@"test" code:-1 userInfo:@{NSLocalizedDescriptionKey: @"network fail"}];

    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
        [adTrackerRequest request:httpRequest didFailWithError:error];
        // After the method dispatches to main, wait for that block then check
        dispatch_async(dispatch_get_main_queue(), ^{
            calledOnMainThread = [NSThread isMainThread];
            [verify(capturingDelegate) request:adTrackerRequest didFailWithError:error];
            XCTAssertTrue(calledOnMainThread);
            [expectation fulfill];
        });
    });

    [self waitForExpectationsWithTimeout:5 handler:^(NSError *error) {
        NSLog(@"error: %@", error);
    }];
}

#pragma mark - VMI-1634: HyBidAdTracker trackURLs:withTrackingType: fire-time beacon reporting

- (HyBidDataModel *)dataModelWithURL:(NSString *)url
{
    return [[HyBidDataModel alloc] initWithDictionary:@{@"data": @{@"url": url}}];
}

- (void)test_trackURLs_withValidURLAndReportingEnabled_reportsBeacon
{
    // Beacons are reported at fire-time (when the URL is dispatched) so they are recorded even
    // if the tracking request's weak delegate is deallocated before the network call completes
    // (e.g. App Store-redirecting clicks, or a modal ad dismissed right after a click).
    [HyBidReportingManager sharedInstance].beacons = @[];
    [HyBidSDKConfig sharedConfig].reporting = YES;

    HyBidAdTracker *tracker = [self makeTracker];
    [tracker trackURLs:@[[self dataModelWithURL:@"https://example.com/click"]] withTrackingType:PNLiteAdTrackerClick];

    NSPredicate *beaconAdded = [NSPredicate predicateWithBlock:^BOOL(id _Nullable obj, NSDictionary<NSString *,id> * _Nullable bindings) {
        return [HyBidReportingManager sharedInstance].beacons.count == 1;
    }];
    [self expectationForPredicate:beaconAdded evaluatedWithObject:nil handler:nil];
    [self waitForExpectationsWithTimeout:5 handler:nil];

    [HyBidReportingManager sharedInstance].beacons = @[];
}

- (void)test_trackURLs_withEmptyURL_doesNotReportBeacon
{
    // An empty URL is dropped by the request layer (length == 0); reporting must align and not
    // record a beacon with an empty URL.
    [HyBidReportingManager sharedInstance].beacons = @[];
    [HyBidSDKConfig sharedConfig].reporting = YES;

    HyBidAdTracker *tracker = [self makeTracker];
    [tracker trackURLs:@[[self dataModelWithURL:@""]] withTrackingType:PNLiteAdTrackerClick];

    XCTestExpectation *expectation = [self expectationWithDescription:@"no beacon for empty url"];
    // Wait a short window so any asynchronously reported beacon would have landed before asserting none.
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        XCTAssertEqual([HyBidReportingManager sharedInstance].beacons.count, 0U);
        [expectation fulfill];
    });
    [self waitForExpectationsWithTimeout:5 handler:^(NSError *error) {
        NSLog(@"error: %@", error);
    }];

    [HyBidReportingManager sharedInstance].beacons = @[];
}

- (void)test_trackURLs_withUnknownTrackingType_doesNotReportBeacon
{
    // beaconReportObjectWith: returns nil for unrecognised tracking types — no beacon should fire.
    [HyBidReportingManager sharedInstance].beacons = @[];
    [HyBidSDKConfig sharedConfig].reporting = YES;

    HyBidAdTracker *tracker = [self makeTracker];
    [tracker trackURLs:@[[self dataModelWithURL:@"https://example.com/click"]] withTrackingType:@"unknown_tracking_type"];

    XCTestExpectation *expectation = [self expectationWithDescription:@"no beacon for unknown type"];
    // Wait a short window so any asynchronously reported beacon would have landed before asserting none.
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        XCTAssertEqual([HyBidReportingManager sharedInstance].beacons.count, 0U);
        [expectation fulfill];
    });
    [self waitForExpectationsWithTimeout:5 handler:^(NSError *error) {
        NSLog(@"error: %@", error);
    }];

    [HyBidReportingManager sharedInstance].beacons = @[];
}

- (void)test_trackURLs_withReportingDisabled_doesNotReportBeacon
{
    [HyBidReportingManager sharedInstance].beacons = @[];
    [HyBidSDKConfig sharedConfig].reporting = NO;

    HyBidAdTracker *tracker = [self makeTracker];
    [tracker trackURLs:@[[self dataModelWithURL:@"https://example.com/click"]] withTrackingType:PNLiteAdTrackerClick];

    XCTestExpectation *expectation = [self expectationWithDescription:@"no beacon when reporting disabled"];
    // Wait a short window so any asynchronously reported beacon would have landed before asserting none.
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        XCTAssertEqual([HyBidReportingManager sharedInstance].beacons.count, 0U);
        [expectation fulfill];
    });
    [self waitForExpectationsWithTimeout:5 handler:^(NSError *error) {
        NSLog(@"error: %@", error);
    }];

    [HyBidReportingManager sharedInstance].beacons = @[];
}

#pragma mark - VMI-1634: URL driller path reports the drilled URL

- (void)test_didFinishWithURL_withReportingEnabled_reportsDrilledURLBeacon
{
    // For the URL-driller path the beacon is reported once drilling resolves, using the drilled
    // URL — so the inspector matches the URL that is actually dispatched.
    [HyBidReportingManager sharedInstance].beacons = @[];
    [HyBidSDKConfig sharedConfig].reporting = YES;

    HyBidAdTracker *tracker = [self makeTracker];
    NSURL *drilledURL = [NSURL URLWithString:@"https://example.com/drilled-click"];
    [(id<HyBidURLDrillerDelegate>)tracker didFinishWithURL:drilledURL trackingType:PNLiteAdTrackerClick];

    NSPredicate *drilledBeaconReported = [NSPredicate predicateWithBlock:^BOOL(id _Nullable obj, NSDictionary<NSString *,id> * _Nullable bindings) {
        NSArray *beacons = [HyBidReportingManager sharedInstance].beacons;
        if (beacons.count != 1) { return NO; }
        HyBidReportingBeacon *beacon = beacons.firstObject;
        NSDictionary *data = beacon.properties[@"data"];
        return [data[PNLiteData.url] isEqualToString:@"https://example.com/drilled-click"];
    }];
    [self expectationForPredicate:drilledBeaconReported evaluatedWithObject:nil handler:nil];
    [self waitForExpectationsWithTimeout:5 handler:nil];

    [HyBidReportingManager sharedInstance].beacons = @[];
}

- (void)test_didFinishWithURL_withReportingDisabled_doesNotReportBeacon
{
    [HyBidReportingManager sharedInstance].beacons = @[];
    [HyBidSDKConfig sharedConfig].reporting = NO;

    HyBidAdTracker *tracker = [self makeTracker];
    [(id<HyBidURLDrillerDelegate>)tracker didFinishWithURL:[NSURL URLWithString:@"https://example.com/drilled-click"] trackingType:PNLiteAdTrackerClick];

    XCTestExpectation *expectation = [self expectationWithDescription:@"no beacon when reporting disabled"];
    // Wait a short window so any asynchronously reported beacon would have landed before asserting none.
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        XCTAssertEqual([HyBidReportingManager sharedInstance].beacons.count, 0U);
        [expectation fulfill];
    });
    [self waitForExpectationsWithTimeout:5 handler:^(NSError *error) {
        NSLog(@"error: %@", error);
    }];

    [HyBidReportingManager sharedInstance].beacons = @[];
}

#pragma mark - VMI-1634: completion/failure callbacks no longer re-report

- (void)test_requestDidFinish_onTracker_doesNotReportBeacon
{
    // Beacons are reported at fire-time, so the completion callback must not report again.
    [HyBidReportingManager sharedInstance].beacons = @[];
    [HyBidSDKConfig sharedConfig].reporting = YES;

    HyBidAdTracker *tracker = [self makeTracker];
    HyBidAdTrackerRequest *mockRequest = mock([HyBidAdTrackerRequest class]);
    [given([mockRequest urlString]) willReturn:@"https://example.com/click"];
    [given([mockRequest trackingType]) willReturn:PNLiteAdTrackerClick];

    [(id<HyBidAdTrackerRequestDelegate>)tracker requestDidFinish:mockRequest];

    XCTestExpectation *expectation = [self expectationWithDescription:@"no beacon from requestDidFinish"];
    // Wait a short window so any asynchronously reported beacon would have landed before asserting none.
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        XCTAssertEqual([HyBidReportingManager sharedInstance].beacons.count, 0U);
        [expectation fulfill];
    });
    [self waitForExpectationsWithTimeout:5 handler:^(NSError *error) {
        NSLog(@"error: %@", error);
    }];

    [HyBidReportingManager sharedInstance].beacons = @[];
}

- (void)test_trackerRequestDidFail_doesNotReportBeacon
{
    // The failure callback no longer reports — fire-time reporting already covered it.
    [HyBidReportingManager sharedInstance].beacons = @[];
    [HyBidSDKConfig sharedConfig].reporting = YES;

    HyBidAdTracker *tracker = [self makeTracker];
    HyBidAdTrackerRequest *mockRequest = mock([HyBidAdTrackerRequest class]);
    [given([mockRequest urlString]) willReturn:@"https://example.com/click"];
    [given([mockRequest trackingType]) willReturn:PNLiteAdTrackerClick];
    NSError *error = [NSError errorWithDomain:@"test" code:-1 userInfo:@{NSLocalizedDescriptionKey: @"fail"}];

    [(id<HyBidAdTrackerRequestDelegate>)tracker request:mockRequest didFailWithError:error];

    XCTestExpectation *expectation = [self expectationWithDescription:@"no beacon from didFail"];
    // Wait a short window so any asynchronously reported beacon would have landed before asserting none.
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        XCTAssertEqual([HyBidReportingManager sharedInstance].beacons.count, 0U);
        [expectation fulfill];
    });
    [self waitForExpectationsWithTimeout:5 handler:^(NSError *error) {
        NSLog(@"error: %@", error);
    }];

    [HyBidReportingManager sharedInstance].beacons = @[];
}

#pragma mark - VMI-1750: JS-type beacons are loaded as HTML, not evaluated as JS expressions

- (HyBidDataModel *)dataModelWithJS:(NSString *)js
{
    return [[HyBidDataModel alloc] initWithDictionary:@{@"data": @{@"js": js}}];
}

- (void)test_trackURLs_withJSBeaconScriptTag_reportsBeacon
{
    [HyBidJSBeaconLoader hybid_stubLoadWithError:nil];
    [HyBidReportingManager sharedInstance].beacons = @[];
    [HyBidSDKConfig sharedConfig].reporting = YES;

    HyBidAdTracker *tracker = [self makeTracker];
    NSString *scriptTag = @"<script>var x = 1;</script>";
    [tracker trackURLs:@[[self dataModelWithJS:scriptTag]] withTrackingType:PNLiteAdTrackerImpression];

    NSPredicate *beaconAdded = [NSPredicate predicateWithBlock:^BOOL(id _Nullable obj, NSDictionary<NSString *,id> * _Nullable bindings) {
        return [HyBidReportingManager sharedInstance].beacons.count == 1;
    }];
    [self expectationForPredicate:beaconAdded evaluatedWithObject:nil handler:nil];
    // The completion still hops through a dispatch_async(main queue) in production code before
    // hitting the synchronous test stub, so give a busy CI run loop more slack than 5s.
    [self waitForExpectationsWithTimeout:15 handler:nil];

    HyBidReportingBeacon *beacon = [HyBidReportingManager sharedInstance].beacons.firstObject;
    NSDictionary *data = beacon.properties[@"data"];
    XCTAssertEqualObjects(data[PNLiteData.js], scriptTag);

    [HyBidReportingManager sharedInstance].beacons = @[];
    [HyBidJSBeaconLoader hybid_removeLoadStub];
}

@end
