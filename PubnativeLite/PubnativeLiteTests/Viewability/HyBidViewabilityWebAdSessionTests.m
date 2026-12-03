//
// HyBid SDK License
// https://github.com/pubnative/pubnative-hybid-ios-sdk/blob/main/LICENSE
//

#import <XCTest/XCTest.h>
#import <WebKit/WebKit.h>
#import "HyBidViewabilityWebAdSession.h"
#import "HyBidOMIDAdSessionWrapper.h"
#import "HyBidViewabilityManager.h"

/// Counts loaded events, standing in for OM SDK AdEvents.
@interface CountingAdEventsForWebAdSessionTests : NSObject
@property (nonatomic, assign) NSUInteger loadedCount;
@end
@implementation CountingAdEventsForWebAdSessionTests
- (BOOL)loadedWithError:(NSError **)error {
    self.loadedCount++;
    return YES;
}
@end

/// Unit tests for HyBidViewabilityWebAdSession sharedInstance, createOMID and the OM loaded event.
@interface HyBidViewabilityWebAdSessionTests : XCTestCase
@end

@implementation HyBidViewabilityWebAdSessionTests

- (void)testSharedInstance_returnsSingleton {
    HyBidViewabilityWebAdSession *a = [HyBidViewabilityWebAdSession sharedInstance];
    HyBidViewabilityWebAdSession *b = [HyBidViewabilityWebAdSession sharedInstance];
    XCTAssertNotNil(a);
    XCTAssertEqual(a, b);
}

- (void)testCreateOMIDAdSessionforWebView_callsCreateOMID {
    // Result depends on isViewabilityMeasurementActivated and OMSDK; just assert no crash
    WKWebView *webView = [[WKWebView alloc] initWithFrame:CGRectZero configuration:[[WKWebViewConfiguration alloc] init]];
    HyBidOMIDAdSessionWrapper *wrapper = [[HyBidViewabilityWebAdSession sharedInstance] createOMIDAdSessionforWebView:webView isVideoAd:NO];
    (void)wrapper;
}

- (void)testFireOMIDAdLoadEvent_sendsLoadedOnce {
    HyBidViewabilityManager *manager = [HyBidViewabilityManager sharedInstance];
    BOOL wasEnabled = manager.viewabilityMeasurementEnabled;
    manager.viewabilityMeasurementEnabled = YES;
    [self addTeardownBlock:^{
        manager.viewabilityMeasurementEnabled = wasEnabled;
        manager.omidAdSession = nil;
        manager.adEvents = nil;
    }];
    if (!manager.isViewabilityMeasurementActivated) {
        XCTSkip(@"OM SDK is not active in this test run.");
    }
    CountingAdEventsForWebAdSessionTests *adEvents = [[CountingAdEventsForWebAdSessionTests alloc] init];
    HyBidOMIDAdSessionWrapper *wrapper = [[HyBidOMIDAdSessionWrapper alloc] initWithAdSession:[[NSObject alloc] init]];
    manager.omidAdSession = wrapper;
    manager.adEvents = adEvents;

    [[HyBidViewabilityWebAdSession sharedInstance] fireOMIDAdLoadEvent:wrapper];

    XCTAssertEqual(adEvents.loadedCount, 1U, @"OM SDK accepts only one loaded event per session.");
}

@end
