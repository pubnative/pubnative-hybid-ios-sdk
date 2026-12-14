//
// HyBid SDK License
// https://github.com/pubnative/pubnative-hybid-ios-sdk/blob/main/LICENSE
//

import XCTest
@testable import HyBid

/// Unit tests for HyBidRewardedAd to improve coverage on new code (init, cleanUp, prepare, etc.).
final class HyBidRewardedAdTests: XCTestCase {

    private class MockRewardedDelegate: NSObject, HyBidRewardedAdDelegate {
        var didLoad = false
        var didFailWithError: Error?
        var didTrackImpression = false
        var didTrackClick = false
        var didDismiss = false
        var onRewardCalled = false
        var didFailOnMainThread: Bool?
        var onFailure: (() -> Void)?

        func rewardedDidLoad() { didLoad = true }
        func rewardedDidFailWithError(_ error: Error!) {
            didFailWithError = error
            didFailOnMainThread = Thread.isMainThread
            onFailure?()
        }
        func rewardedDidTrackImpression() { didTrackImpression = true }
        func rewardedDidTrackClick() { didTrackClick = true }
        func rewardedDidDismiss() { didDismiss = true }
        func onReward() { onRewardCalled = true }
    }

    private var delegate: MockRewardedDelegate!
    private var rewarded: HyBidRewardedAd!

    override func setUp() {
        super.setUp()
        delegate = MockRewardedDelegate()
        rewarded = HyBidRewardedAd(zoneID: "test-zone", andWith: delegate)
    }

    override func tearDown() {
        rewarded = nil
        delegate = nil
        super.tearDown()
    }

    func testInitWithDelegate_createsInstance() {
        let ad = HyBidRewardedAd(delegate: delegate)
        XCTAssertNotNil(ad)
        XCTAssertFalse(ad.isReady)
    }

    func testInitWithZoneIDAndDelegate_doesNotCrash() {
        XCTAssertNotNil(rewarded)
    }

    func testPrepare_whenAdAndRequestExist_doesNotCrash() {
        rewarded.prepare()
    }

    func testIsAutoCacheOnLoad_defaultIsTrue() {
        XCTAssertTrue(rewarded.isAutoCacheOnLoad)
    }

    func testSetMediationWatermark_doesNotCrash() {
        rewarded.setMediationWatermark(Data())
        rewarded.setMediationWatermark(nil)
    }

    // MARK: - load / loadExchangeAd (exercise cleanUp and request paths for coverage)

    func testLoad_withEmptyZone_invokesDidFailWithError() {
        let ad = HyBidRewardedAd(zoneID: "", andWith: delegate)
        ad.load()
        XCTAssertNotNil(delegate.didFailWithError)
    }

    func testLoad_withValidZone_callsCleanUpAndStartsRequest() {
        rewarded.load()
        XCTAssertFalse(rewarded.isReady)
    }

    func testLoadExchangeAd_withValidZone_doesNotCrash() {
        rewarded.loadExchangeAd()
        XCTAssertFalse(rewarded.isReady)
    }

    func testShow_whenNotReady_doesNotCrash() {
        rewarded.show()
    }

    // VMI-1785: bidding ads have no zone; both show overloads must still count the impression.
    func testShow_withoutZone_countsImpressionUnderBiddingKey() {
        let manager = HyBidSessionManager.sharedInstance
        let originalCounter = manager.impressionCounter
        defer {
            manager.impressionCounter = originalCounter
            UserDefaults.standard.removeObject(forKey: Common.LAST_SESSION_TIMESTAMP)
            UserDefaults.standard.removeObject(forKey: Common.SESSION_DURATION)
        }
        manager.impressionCounter = [:]
        let rewarded = HyBidRewardedAd(zoneID: nil, andWith: delegate)
        rewarded.setValue(true, forKey: "isReady")

        rewarded.show()
        rewarded.show(from: UIViewController())

        XCTAssertEqual(manager.impressionDepth(zoneID: nil), 2)
    }

    // MARK: - Ad session data in request(didLoadWithAd:) and signalDataDidFinish(with:)

    func testRequest_didLoadWithAd_setsAdSessionData() {
        guard let ad = hyBidAdFromTestBundle() else { return }
        let request = HyBidAdRequest()
        rewarded.request(request, didLoadWithAd: ad)
        XCTAssertNotNil(rewarded.ad)
    }

    func testSignalDataDidFinish_withAd_setsAdSessionData() {
        guard let ad = hyBidAdFromTestBundle() else { return }
        rewarded.signalDataDidFinish(with: ad)
        XCTAssertNotNil(rewarded.ad)
    }

    func testShow_whenReadyAndHasAdSessionData_doesNotCrash() {
        guard let ad = hyBidAdFromTestBundle() else { return }
        let request = HyBidAdRequest()
        rewarded.request(request, didLoadWithAd: ad)
        rewarded.setValue(true, forKey: "isReady")
        rewarded.show()
    }

    // MARK: - VMI-1626

    /// VMI-1626: renderAd called off-main must re-enter on the main thread before building UIKit views.
    func testRenderAd_calledFromBackgroundThread_reEntersOnMainThread() throws {
        let ad = try XCTUnwrap(hyBidAdFromTestBundle(), "Failed to load adResponse.txt test fixture")
        let spy = ThreadRecordingRewardedAd(zoneID: "test-zone", andWith: delegate)
        let reEnteredOnMain = expectation(description: "renderAd re-enters on the main thread")
        spy.reEntryExpectation = reEnteredOnMain
        spy.ad = ad

        DispatchQueue.global(qos: .userInitiated).async {
            XCTAssertFalse(Thread.isMainThread, "renderAd must be invoked off-main to exercise the hop")
            spy.renderAd(ad: ad)
        }

        wait(for: [reEnteredOnMain], timeout: 5)
        XCTAssertEqual(spy.entriesWereOnMain, [false, true],
                       "renderAd must be entered once off-main, then re-entered on main")
    }

    /// VMI-1626: signal-data failures raised off-main must reach the publisher delegate on the main thread.
    func testSignalDataDidFailWithError_calledFromBackgroundThread_deliversDelegateOnMainThread() {
        let delivered = expectation(description: "rewardedDidFailWithError delivered")
        delegate.onFailure = { delivered.fulfill() }

        DispatchQueue.global(qos: .userInitiated).async {
            XCTAssertFalse(Thread.isMainThread, "the failure must originate off-main to exercise the hop")
            self.rewarded.signalDataDidFailWithError(NSError(domain: "test", code: -1, userInfo: nil))
        }

        wait(for: [delivered], timeout: 5)
        XCTAssertEqual(delegate.didFailOnMainThread, true,
                       "rewardedDidFailWithError must be delivered on the main thread")
    }

    /// VMI-1626: a failure raised on the main thread must still be delivered synchronously.
    func testInvokeDidFailWithError_calledOnMainThread_deliversSynchronously() {
        rewarded.invokeDidFailWithError(error: NSError(domain: "test", code: -1, userInfo: nil))
        XCTAssertNotNil(delegate.didFailWithError)
        XCTAssertEqual(delegate.didFailOnMainThread, true)
    }

    /// VMI-1825: an ad the app dismissed before the reward was earned still reports the dismiss, without the reward.
    func testWrapperDismissWithoutReward_dismissesWithoutReward() {
        let wrapper = HyBidRewardedPresenterWrapper(parent: rewarded)
        let selector = NSSelectorFromString("rewardedPresenterDidDismissWithoutReward:")
        XCTAssertTrue(wrapper.responds(to: selector))

        wrapper.perform(selector, with: nil)

        XCTAssertFalse(delegate.onRewardCalled)
        XCTAssertTrue(delegate.didDismiss)
    }

    /// VMI-1626: records the thread of every renderAd entry so the main-thread hop is directly observable.
    private final class ThreadRecordingRewardedAd: HyBidRewardedAd {
        private let lock = NSLock()
        private var entries: [Bool] = []
        var reEntryExpectation: XCTestExpectation?

        var entriesWereOnMain: [Bool] {
            lock.lock()
            defer { lock.unlock() }
            return entries
        }

        override func renderAd(ad: HyBidAd) {
            lock.lock()
            entries.append(Thread.isMainThread)
            let isReEntry = entries.count == 2
            lock.unlock()
            if isReEntry {
                reEntryExpectation?.fulfill()
            }
            super.renderAd(ad: ad)
        }
    }

    private func hyBidAdFromTestBundle() -> HyBidAd? {
        let bundle = Bundle(for: type(of: self))
        guard let path = bundle.path(forResource: "adResponse", ofType: "txt"),
              let data = try? Data(contentsOf: URL(fileURLWithPath: path)),
              let json = try? JSONSerialization.jsonObject(with: data) as? [AnyHashable: Any],
              let response = PNLiteResponseModel(dictionary: json),
              let firstAd = response.ads?.first as? HyBidAdModel else {
            return nil
        }
        return HyBidAd(data: firstAd, withZoneID: "4")
    }

    // MARK: - VMI-1994: a show refused over a VAST ad on screen

    // The ad loaded fine and stays ready, so the refusal is a render error, not a load failure: no load_fail event.
    func testPresenterRefusesShowOverAVASTAd_reportsRenderErrorNotLoadFail_andTellsThePublisher() {
        let reportingWasEnabled = HyBidSDKConfig.sharedConfig.reporting
        defer { HyBidSDKConfig.sharedConfig.reporting = reportingWasEnabled }
        HyBidSDKConfig.sharedConfig.reporting = true
        HyBid.reportingManager().clearEvents()
        let refusal: NSError = .hyBidRenderingRewarded()

        rewarded.rewardedPresenter(HyBidRewardedPresenter(), didFailWithError: refusal)

        XCTAssertEqual((delegate.didFailWithError as NSError?)?.code, refusal.code)
        // Events go through a serial queue after the clear above, so once this one is there, earlier tests' are gone.
        func isThisRefusal(_ event: HyBidReportingEvent) -> Bool {
            event.eventType == EventType.RENDER_ERROR && event.properties?[Common.ERROR_CODE] as? String == String(refusal.code)
        }
        let reported = expectation(description: "render_error reported")
        // Stops when the test ends, so a poll that never finds the event doesn't keep running into later tests.
        var polling = true
        defer { polling = false }
        func poll() {
            guard polling else { return }
            if HyBid.reportingManager().events.contains(where: isThisRefusal) { return reported.fulfill() }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.01, execute: poll)
        }
        poll()
        wait(for: [reported], timeout: 2)
        let events = HyBid.reportingManager().events
        XCTAssertFalse(events.contains(where: { $0.eventType == EventType.LOAD_FAIL }))
        XCTAssertEqual(events.filter(isThisRefusal).count, 1)
    }

    // MARK: - Ad settings on the signal data path (VMI-2126)

    private func adWithRemoteConfigs(_ jsondata: [String: Any]) -> HyBidAd {
        let adDictionary: [String: Any] = ["assetgroupid": 15,
                                           "assets": [],
                                           "meta": [["type": "remoteconfigs",
                                                     "data": ["jsondata": jsondata]]]]
        return HyBidAd(data: HyBidAdModel(dictionary: adDictionary), withZoneID: "1")
    }

    func testSignalDataDidFinish_appliesCloseRewardAfterFinished() {
        rewarded.signalDataDidFinish(with: adWithRemoteConfigs(["close_reward_after_finished": true]))
        XCTAssertTrue(rewarded.closeOnFinish)
    }

    func testSignalDataDidFinish_closeRewardAfterFinishedFalse_keepsEndCardBehaviour() {
        rewarded.signalDataDidFinish(with: adWithRemoteConfigs(["close_reward_after_finished": false]))
        XCTAssertFalse(rewarded.closeOnFinish)
    }

    func testSignalDataDidFinish_appliesRewardedHtmlSkipOffset() {
        rewarded.signalDataDidFinish(with: adWithRemoteConfigs(["rewarded_html_skip_offset": 5]))
        XCTAssertEqual(rewarded.htmlSkipOffset?.offset?.intValue, 5)
    }

    func testSignalDataDidFinish_appliesMediationWatermarkAndVideoType() {
        let watermark = Data([0x01, 0x02])
        rewarded.setMediationWatermark(watermark)
        rewarded.signalDataDidFinish(with: adWithRemoteConfigs([:]))
        XCTAssertEqual(rewarded.ad?.mediationWatermarkData, watermark)
        XCTAssertEqual(rewarded.ad?.adType, Int(kHyBidAdTypeVideo))
    }

    /// Records the thread renderAd is first entered on, without rendering.
    private final class FirstRenderThreadRewardedAd: HyBidRewardedAd {
        var firstRenderOnMain: Bool?
        var rendered: XCTestExpectation?
        override func renderAd(ad: HyBidAd) {
            guard firstRenderOnMain == nil else { return }
            firstRenderOnMain = Thread.isMainThread
            rendered?.fulfill()
        }
    }

    func testSignalDataDidFinish_calledFromBackgroundThread_appliesSettingsOnMain() {
        let spy = FirstRenderThreadRewardedAd(zoneID: "test-zone", andWith: delegate)
        let rendered = expectation(description: "renderAd entered")
        spy.rendered = rendered
        let ad = adWithRemoteConfigs(["close_reward_after_finished": true])

        DispatchQueue.global(qos: .userInitiated).async {
            spy.signalDataDidFinish(with: ad)
        }

        wait(for: [rendered], timeout: 5)
        XCTAssertEqual(spy.firstRenderOnMain, true, "settings and render must run on main, not on the caller's thread")
        XCTAssertTrue(spy.closeOnFinish)
    }

    func testSignalDataDidFinish_secondAdWithoutSettings_doesNotInheritFirstAdsValues() {
        rewarded.signalDataDidFinish(with: adWithRemoteConfigs(["close_reward_after_finished": true,
                                                               "rewarded_html_skip_offset": 12]))
        XCTAssertTrue(rewarded.closeOnFinish)

        rewarded.signalDataDidFinish(with: adWithRemoteConfigs([:]))
        let defaults = HyBidRewardedAd(zoneID: "test-zone", andWith: delegate)
        XCTAssertEqual(rewarded.closeOnFinish, defaults.closeOnFinish)
        XCTAssertEqual(rewarded.htmlSkipOffset?.offset, defaults.htmlSkipOffset?.offset)
    }

    func testRequest_secondAdWithoutSettings_doesNotInheritFirstAdsValues() {
        rewarded.request(HyBidAdRequest(), didLoadWithAd: adWithRemoteConfigs(["close_reward_after_finished": true,
                                                                              "rewarded_html_skip_offset": 12]))
        rewarded.request(HyBidAdRequest(), didLoadWithAd: adWithRemoteConfigs([:]))
        let defaults = HyBidRewardedAd(zoneID: "test-zone", andWith: delegate)
        XCTAssertEqual(rewarded.closeOnFinish, defaults.closeOnFinish)
        XCTAssertEqual(rewarded.htmlSkipOffset?.offset, defaults.htmlSkipOffset?.offset)
    }

    func testSignalDataAndRequestPaths_applyTheSameSettings() {
        let configs: [String: Any] = ["close_reward_after_finished": true,
                                      "rewarded_html_skip_offset": 3]
        let viaRequest = HyBidRewardedAd(zoneID: "test-zone", andWith: delegate)
        viaRequest.request(HyBidAdRequest(), didLoadWithAd: adWithRemoteConfigs(configs))
        rewarded.signalDataDidFinish(with: adWithRemoteConfigs(configs))

        XCTAssertEqual(rewarded.closeOnFinish, viaRequest.closeOnFinish)
        XCTAssertEqual(rewarded.htmlSkipOffset?.offset, viaRequest.htmlSkipOffset?.offset)
    }
}
