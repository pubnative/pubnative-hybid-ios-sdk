//
// HyBid SDK License
// https://github.com/pubnative/pubnative-hybid-ios-sdk/blob/main/LICENSE
//

#import <XCTest/XCTest.h>
#import <UIKit/UIKit.h>
#import "HyBidViewabilityNativeAdSession.h"
#import "HyBidOMIDAdSessionWrapper.h"
#import "HyBidViewabilityManager.h"

/// Fake session that responds to eventFilter so getAdEvents (OMSDK path) does not crash when OMSDK is linked.
@interface FakeOMIDSessionForNativeAdSessionTests : NSObject
@end
@implementation FakeOMIDSessionForNativeAdSessionTests
- (id)eventFilter { return nil; }
@end

/// Counts loaded events, standing in for OM SDK AdEvents.
@interface CountingAdEventsForNativeAdSessionTests : NSObject
@property (nonatomic, assign) NSUInteger loadedCount;
@end
@implementation CountingAdEventsForNativeAdSessionTests
- (BOOL)loadedWithError:(NSError **)error {
    self.loadedCount++;
    return YES;
}
@end

/// Unit tests for HyBidViewabilityNativeAdSession sharedInstance and fireOMIDAdLoadEvent.
@interface HyBidViewabilityNativeAdSessionTests : XCTestCase
@end

@implementation HyBidViewabilityNativeAdSessionTests

- (void)testSharedInstance_returnsSingleton {
    HyBidViewabilityNativeAdSession *a = [HyBidViewabilityNativeAdSession sharedInstance];
    HyBidViewabilityNativeAdSession *b = [HyBidViewabilityNativeAdSession sharedInstance];
    XCTAssertNotNil(a);
    XCTAssertEqual(a, b);
}

// MARK: - fireOMIDAdLoadEvent:

- (void)testFireOMIDAdLoadEvent_nilWrapper_doesNotCrash {
    HyBidViewabilityNativeAdSession *session = [HyBidViewabilityNativeAdSession sharedInstance];
    XCTAssertNoThrow([session fireOMIDAdLoadEvent:nil]);
}

- (void)testFireOMIDAdLoadEvent_nonNilWrapper_doesNotCrash {
    // Covers: omidAdSessionWrapper non-nil → getAdEvents, optional loadedWithError, optional error log.
    // Use fake session with eventFilter so getAdEvents does not crash when OMSDK is linked.
    id fakeSession = [[FakeOMIDSessionForNativeAdSessionTests alloc] init];
    HyBidOMIDAdSessionWrapper *wrapper = [[HyBidOMIDAdSessionWrapper alloc] initWithAdSession:fakeSession];
    HyBidViewabilityNativeAdSession *session = [HyBidViewabilityNativeAdSession sharedInstance];
    XCTAssertNoThrow([session fireOMIDAdLoadEvent:wrapper]);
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
    CountingAdEventsForNativeAdSessionTests *adEvents = [[CountingAdEventsForNativeAdSessionTests alloc] init];
    HyBidOMIDAdSessionWrapper *wrapper = [[HyBidOMIDAdSessionWrapper alloc] initWithAdSession:[[NSObject alloc] init]];
    manager.omidAdSession = wrapper;
    manager.adEvents = adEvents;

    [[HyBidViewabilityNativeAdSession sharedInstance] fireOMIDAdLoadEvent:wrapper];

    XCTAssertEqual(adEvents.loadedCount, 1U, @"OM SDK accepts only one loaded event per session.");
}

@end
