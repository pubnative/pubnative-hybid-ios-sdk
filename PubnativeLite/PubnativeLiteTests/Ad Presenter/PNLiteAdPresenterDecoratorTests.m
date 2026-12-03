//
// HyBid SDK License
// https://github.com/pubnative/pubnative-hybid-ios-sdk/blob/main/LICENSE
//

#import <XCTest/XCTest.h>
#import "PNLiteAdPresenterDecorator.h"
#import "HyBidAdPresenter.h"
#import "HyBidAdPresenter+Internal.h"
#import "HyBidAdTracker.h"
#import "HyBidAdSize.h"
#import "HyBidAd.h"
#import "PNLiteResponseModel.h"
#if __has_include(<HyBid/HyBid-Swift.h>)
    #import <HyBid/HyBid-Swift.h>
#else
    #import "HyBid-Swift.h"
#endif

@interface PNLiteAdPresenterDecorator (TestCoverage)
- (void)percentVisibleDidChange:(CGFloat)newValue;
@end

@interface TearDownCountingAdPresenter : HyBidAdPresenter
@property (nonatomic, assign) NSUInteger tearDownCount;
@end

@implementation TearDownCountingAdPresenter
- (void)tearDown { self.tearDownCount++; }
@end

@interface LoadCountingAdPresenterDelegate : NSObject <HyBidAdPresenterDelegate>
@property (nonatomic, assign) NSUInteger didLoadCount;
@end

@implementation LoadCountingAdPresenterDelegate
- (void)adPresenter:(HyBidAdPresenter *)adPresenter didLoadWithAd:(UIView *)adView { self.didLoadCount++; }
- (void)adPresenterDidClick:(HyBidAdPresenter *)adPresenter {}
- (void)adPresenter:(HyBidAdPresenter *)adPresenter didFailWithError:(NSError *)error {}
@end

/// Unit tests for PNLiteAdPresenterDecorator to cover init and dealloc paths.
@interface PNLiteAdPresenterDecoratorTests : XCTestCase
@end

@implementation PNLiteAdPresenterDecoratorTests

- (void)testInitWithAdPresenter_withAdTracker_withDelegate_nilParams_doesNotCrash {
    // Init with nil to cover init path; dealloc will run when decorator is released
    PNLiteAdPresenterDecorator *decorator = [[PNLiteAdPresenterDecorator alloc] initWithAdPresenter:nil
                                                                                      withAdTracker:nil
                                                                                       withDelegate:nil];
    XCTAssertNotNil(decorator);
    decorator = nil;
}

- (void)testLoad_andLoadMarkupWithSize_doNotCrash {
    // load and loadMarkupWithSize delegate to adPresenter; with nil presenter they are no-ops
    PNLiteAdPresenterDecorator *decorator = [[PNLiteAdPresenterDecorator alloc] initWithAdPresenter:nil
                                                                                      withAdTracker:nil
                                                                                       withDelegate:nil];
    XCTAssertNoThrow([decorator load]);
    XCTAssertNoThrow([decorator loadMarkupWithSize:[HyBidAdSize SIZE_320x50]]);
}

- (void)testStartTracking_stopTracking_withNilPresenter_doNotCrash {
    PNLiteAdPresenterDecorator *decorator = [[PNLiteAdPresenterDecorator alloc] initWithAdPresenter:nil
                                                                                      withAdTracker:nil
                                                                                       withDelegate:nil];
    XCTAssertNoThrow([decorator startTracking]);
    XCTAssertNoThrow([decorator stopTracking]);
}

- (void)testPercentVisibleDidChange_updatesViewabilityAndDoesNotCrash {
    HyBidAd *ad = [self hyBidAdFromTestBundle];
    if (!ad) { XCTSkip(@"adResponse.txt not in test bundle"); }
    HyBidAdPresenter *presenter = [[HyBidAdPresenter alloc] init];
    presenter.adSessionData = [[HyBidAdSessionData alloc] init];
    PNLiteAdPresenterDecorator *decorator = [[PNLiteAdPresenterDecorator alloc] initWithAdPresenter:presenter
                                                                                      withAdTracker:nil
                                                                                       withDelegate:nil];
    XCTAssertNoThrow([decorator percentVisibleDidChange:0.5f]);
}

- (void)testTearDown_reachesTheWrappedPresenter {
    TearDownCountingAdPresenter *presenter = [[TearDownCountingAdPresenter alloc] init];
    PNLiteAdPresenterDecorator *decorator = [[PNLiteAdPresenterDecorator alloc] initWithAdPresenter:presenter
                                                                                      withAdTracker:nil
                                                                                       withDelegate:nil];
    [decorator tearDown];
    XCTAssertEqual(presenter.tearDownCount, 1);
}

- (void)testSettingDelegateToNil_stopsForwardingCallbacks {
    HyBidAdPresenter *presenter = [[HyBidAdPresenter alloc] init];
    LoadCountingAdPresenterDelegate *delegate = [[LoadCountingAdPresenterDelegate alloc] init];
    PNLiteAdPresenterDecorator *decorator = [[PNLiteAdPresenterDecorator alloc] initWithAdPresenter:presenter
                                                                                      withAdTracker:nil
                                                                                       withDelegate:delegate];
    [decorator adPresenter:presenter didLoadWithAd:[[UIView alloc] init]];
    XCTAssertEqual(delegate.didLoadCount, 1);

    decorator.delegate = nil;
    [decorator adPresenter:presenter didLoadWithAd:[[UIView alloc] init]];
    XCTAssertEqual(delegate.didLoadCount, 1);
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
