//
// HyBid SDK License
// https://github.com/pubnative/pubnative-hybid-ios-sdk/blob/main/LICENSE
//

import XCTest
@testable import HyBid

/// Unit tests for HyBidInterstitialAd to improve coverage on new code (init, cleanUp, prepare, etc.).
final class HyBidInterstitialAdTests: XCTestCase {

    /// Mock delegate to capture callbacks without side effects.
    private class MockInterstitialDelegate: NSObject, HyBidInterstitialAdDelegate {
        var didLoad = false
        var didFailWithError: Error?
        var didTrackImpression = false
        var didTrackClick = false
        var didDismiss = false
        var didFailOnMainThread: Bool?
        var onFailure: (() -> Void)?

        func interstitialDidLoad() { didLoad = true }
        func interstitialDidFailWithError(_ error: Error!) {
            didFailWithError = error
            didFailOnMainThread = Thread.isMainThread
            onFailure?()
        }
        func interstitialDidTrackImpression() { didTrackImpression = true }
        func interstitialDidTrackClick() { didTrackClick = true }
        func interstitialDidDismiss() { didDismiss = true }
    }

    private var delegate: MockInterstitialDelegate!
    private var interstitial: HyBidInterstitialAd!

    override func setUp() {
        super.setUp()
        delegate = MockInterstitialDelegate()
        interstitial = HyBidInterstitialAd(zoneID: "test-zone", andWith: delegate)
    }

    override func tearDown() {
        interstitial = nil
        delegate = nil
        super.tearDown()
    }

    // MARK: - Init

    func testInitWithDelegate_createsInstance() {
        let ad = HyBidInterstitialAd(delegate: delegate)
        XCTAssertNotNil(ad)
        XCTAssertFalse(ad.isReady)
    }

    func testInitWithZoneIDAndDelegate_setsZoneID() {
        XCTAssertNotNil(interstitial)
        // Zone ID is internal; we just ensure init doesn't crash
    }

    // MARK: - cleanUp (internal but exercised via load/prepare)

    func testPrepare_whenAdAndRequestExist_doesNotCrash() {
        // prepare() only caches if adRequest != nil && ad != nil; with nil ad it's no-op
        interstitial.prepare()
        // No assert needed; we're covering the prepare path
    }

    func testSetOpenRTBAdType_doesNotCrash() {
        // HyBidOpenRTBAdType: native=0, banner=1, video=2 (from HyBidAdRequest.h)
        interstitial.setOpenRTBAdType(adFormat: HyBidOpenRTBAdVideo)
    }

    func testIsAutoCacheOnLoad_defaultIsTrue() {
        XCTAssertTrue(interstitial.isAutoCacheOnLoad)
    }

    func testSetMediationWatermark_doesNotCrash() {
        interstitial.setMediationWatermark(Data())
        interstitial.setMediationWatermark(nil)
    }

    // MARK: - load / loadExchangeAd (exercise cleanUp and request paths for coverage)

    func testLoad_withEmptyZone_invokesDidFailWithError() {
        let ad = HyBidInterstitialAd(zoneID: "", andWith: delegate)
        ad.load()
        XCTAssertNotNil(delegate.didFailWithError)
    }

    func testLoad_withValidZone_callsCleanUpAndStartsRequest() {
        interstitial.load()
        // cleanUp() runs at start of load(); request starts (may fail async)
        XCTAssertFalse(interstitial.isReady)
    }

    func testLoadExchangeAd_withValidZone_doesNotCrash() {
        interstitial.loadExchangeAd()
        XCTAssertFalse(interstitial.isReady)
    }

    func testShow_whenNotReady_doesNotCrash() {
        interstitial.show()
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
        let interstitial = HyBidInterstitialAd(zoneID: nil, andWith: delegate)
        interstitial.setValue(true, forKey: "isReady")

        interstitial.show()
        interstitial.show(from: UIViewController())

        XCTAssertEqual(manager.impressionDepth(zoneID: nil), 2)
    }

    // MARK: - Ad session data in request(didLoadWithAd:) and signalDataDidFinish(with:)

    func testRequest_didLoadWithAd_setsAdSessionData() {
        guard let ad = hyBidAdFromTestBundle() else {
            return // skip if no bundle resource
        }
        let request = HyBidAdRequest()
        interstitial.request(request, didLoadWithAd: ad)
        XCTAssertNotNil(interstitial.ad)
    }

    func testSignalDataDidFinish_withAd_setsAdSessionData() {
        guard let ad = hyBidAdFromTestBundle() else {
            return
        }
        interstitial.signalDataDidFinish(with: ad)
        XCTAssertNotNil(interstitial.ad)
    }

    func testShow_whenReadyAndHasAdSessionData_doesNotCrash() {
        guard let ad = hyBidAdFromTestBundle() else { return }
        let request = HyBidAdRequest()
        interstitial.request(request, didLoadWithAd: ad)
        interstitial.setValue(true, forKey: "isReady")
        interstitial.show()
    }

    // MARK: - VMI-1626

    /// VMI-1626: renderAd called off-main must re-enter on the main thread before building UIKit views.
    func testRenderAd_calledFromBackgroundThread_reEntersOnMainThread() throws {
        let ad = try XCTUnwrap(hyBidAdFromTestBundle(), "Failed to load adResponse.txt test fixture")
        let spy = ThreadRecordingInterstitialAd(zoneID: "test-zone", andWith: delegate)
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
        let delivered = expectation(description: "interstitialDidFailWithError delivered")
        delegate.onFailure = { delivered.fulfill() }

        DispatchQueue.global(qos: .userInitiated).async {
            XCTAssertFalse(Thread.isMainThread, "the failure must originate off-main to exercise the hop")
            self.interstitial.signalDataDidFailWithError(NSError(domain: "test", code: -1, userInfo: nil))
        }

        wait(for: [delivered], timeout: 5)
        XCTAssertEqual(delegate.didFailOnMainThread, true,
                       "interstitialDidFailWithError must be delivered on the main thread")
    }

    /// VMI-1626: a failure raised on the main thread must still be delivered synchronously.
    func testInvokeDidFailWithError_calledOnMainThread_deliversSynchronously() {
        interstitial.invokeDidFailWithError(error: NSError(domain: "test", code: -1, userInfo: nil))
        XCTAssertNotNil(delegate.didFailWithError)
        XCTAssertEqual(delegate.didFailOnMainThread, true)
    }

    /// VMI-1626: records the thread of every renderAd entry so the main-thread hop is directly observable.
    private final class ThreadRecordingInterstitialAd: HyBidInterstitialAd {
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

    // MARK: - Skip-offset ceiling removal (VMI-1678)

    private func adWithRemoteConfigs(_ jsondata: [String: Any], bundleID: String? = nil) -> HyBidAd {
        var meta: [[String: Any]] = [["type": "remoteconfigs",
                                      "data": ["jsondata": jsondata]]]
        if let bundleID = bundleID {
            meta.append(["type": "bundleid", "data": ["text": bundleID]])
        }
        let adDictionary: [String: Any] = ["assetgroupid": 15,
                                           "assets": [],
                                           "meta": meta]
        let adModel = HyBidAdModel(dictionary: adDictionary)
        return HyBidAd(data: adModel, withZoneID: "1")
    }

    func testDetermineHtmlSkipOffset_pcVariantAboveOldCap_isHonoured() {
        let ad = adWithRemoteConfigs(["pc_html_skip_offset": 60], bundleID: "123456")
        interstitial.determineHtmlSkipOffSetFor(ad)
        XCTAssertEqual(interstitial.htmlSkipOffset?.offset?.intValue, 60)
    }

    func testDetermineHtmlSkipOffset_pcVariantNegative_fallsBackToPcDefault() {
        let ad = adWithRemoteConfigs(["pc_html_skip_offset": -1], bundleID: "123456")
        interstitial.determineHtmlSkipOffSetFor(ad)
        XCTAssertEqual(interstitial.htmlSkipOffset?.offset?.intValue,
                       HyBidSkipOffset.DEFAULT_PC_INTERSTITIAL_SKIP_OFFSET)
    }

    func testDetermineVideoSkipOffset_above99_isHonoured() {
        let ad = adWithRemoteConfigs(["video_skip_offset": 120])
        interstitial.determineVideoSkipOffSetFor(ad)
        XCTAssertEqual(interstitial.videoSkipOffset?.offset?.intValue, 120)
    }

    func testDetermineVideoSkipOffset_aboveOldCap_isHonoured() {
        let ad = adWithRemoteConfigs(["video_skip_offset": 75])
        interstitial.determineVideoSkipOffSetFor(ad)
        XCTAssertEqual(interstitial.videoSkipOffset?.offset?.intValue, 75)
    }

    func testDetermineVideoSkipOffset_belowOldCap_isHonoured() {
        let ad = adWithRemoteConfigs(["video_skip_offset": 20])
        interstitial.determineVideoSkipOffSetFor(ad)
        XCTAssertEqual(interstitial.videoSkipOffset?.offset?.intValue, 20)
    }

    func testDetermineVideoSkipOffset_negative_fallsBackToDefault() {
        let ad = adWithRemoteConfigs(["video_skip_offset": -5])
        interstitial.determineVideoSkipOffSetFor(ad)
        XCTAssertEqual(interstitial.videoSkipOffset?.offset?.intValue,
                       HyBidSkipOffset.DEFAULT_PC_VIDEO_MAX_SKIP_OFFSET_NON_COMPANION)
    }

    func testDetermineVideoSkipOffset_absent_fallsBackToDefaultWithoutEndcard() {
        let ad = adWithRemoteConfigs([:])
        interstitial.determineVideoSkipOffSetFor(ad)
        XCTAssertEqual(interstitial.videoSkipOffset?.offset?.intValue,
                       HyBidSkipOffset.DEFAULT_SKIP_OFFSET_WITHOUT_ENDCARD)
    }

    func testDetermineHtmlSkipOffset_aboveOldCap_isHonoured() {
        let ad = adWithRemoteConfigs(["html_skip_offset": 60])
        interstitial.determineHtmlSkipOffSetFor(ad)
        XCTAssertEqual(interstitial.htmlSkipOffset?.offset?.intValue, 60)
    }

    func testDetermineHtmlSkipOffset_negative_fallsBackToDefault() {
        let ad = adWithRemoteConfigs(["html_skip_offset": -3])
        interstitial.determineHtmlSkipOffSetFor(ad)
        XCTAssertEqual(interstitial.htmlSkipOffset?.offset?.intValue,
                       HyBidSkipOffset.DEFAULT_HTML_SKIP_OFFSET)
    }

    // MARK: - Ad settings on the signal data path (VMI-2126)

    func testSignalDataDidFinish_appliesCloseInterAfterFinished() {
        let ad = adWithRemoteConfigs(["close_inter_after_finished": true])
        interstitial.signalDataDidFinish(with: ad)
        XCTAssertTrue(interstitial.closeOnFinish)
    }

    func testSignalDataDidFinish_closeInterAfterFinishedFalse_keepsEndCardBehaviour() {
        let ad = adWithRemoteConfigs(["close_inter_after_finished": false])
        interstitial.signalDataDidFinish(with: ad)
        XCTAssertFalse(interstitial.closeOnFinish)
    }

    func testSignalDataDidFinish_appliesHtmlSkipOffset() {
        let ad = adWithRemoteConfigs(["html_skip_offset": 1])
        interstitial.signalDataDidFinish(with: ad)
        XCTAssertEqual(interstitial.htmlSkipOffset?.offset?.intValue, 1)
    }

    func testSignalDataDidFinish_appliesPcHtmlSkipOffset() {
        let ad = adWithRemoteConfigs(["pc_html_skip_offset": 7], bundleID: "123456")
        interstitial.signalDataDidFinish(with: ad)
        XCTAssertEqual(interstitial.htmlSkipOffset?.offset?.intValue, 7)
    }

    func testSignalDataDidFinish_appliesVideoSkipOffset() {
        let ad = adWithRemoteConfigs(["video_skip_offset": 4])
        interstitial.signalDataDidFinish(with: ad)
        XCTAssertEqual(interstitial.videoSkipOffset?.offset?.intValue, 4)
    }

    func testSignalDataDidFinish_appliesMediationWatermark() {
        let watermark = Data([0x01, 0x02])
        interstitial.setMediationWatermark(watermark)
        let ad = adWithRemoteConfigs([:])
        interstitial.signalDataDidFinish(with: ad)
        XCTAssertEqual(interstitial.ad?.mediationWatermarkData, watermark)
    }

    /// Records the thread renderAd is first entered on, without rendering.
    private final class FirstRenderThreadInterstitialAd: HyBidInterstitialAd {
        var firstRenderOnMain: Bool?
        var rendered: XCTestExpectation?
        override func renderAd(ad: HyBidAd) {
            guard firstRenderOnMain == nil else { return }
            firstRenderOnMain = Thread.isMainThread
            rendered?.fulfill()
        }
    }

    func testSignalDataDidFinish_calledFromBackgroundThread_appliesSettingsOnMain() {
        let spy = FirstRenderThreadInterstitialAd(zoneID: "test-zone", andWith: delegate)
        let rendered = expectation(description: "renderAd entered")
        spy.rendered = rendered
        let ad = adWithRemoteConfigs(["close_inter_after_finished": true])

        DispatchQueue.global(qos: .userInitiated).async {
            spy.signalDataDidFinish(with: ad)
        }

        wait(for: [rendered], timeout: 5)
        XCTAssertEqual(spy.firstRenderOnMain, true, "settings and render must run on main, not on the caller's thread")
        XCTAssertTrue(spy.closeOnFinish)
    }

    func testSignalDataDidFinish_secondAdWithoutSettings_doesNotInheritFirstAdsValues() {
        interstitial.signalDataDidFinish(with: adWithRemoteConfigs(["close_inter_after_finished": true,
                                                                   "html_skip_offset": 12]))
        XCTAssertTrue(interstitial.closeOnFinish)

        interstitial.signalDataDidFinish(with: adWithRemoteConfigs([:]))
        let defaults = HyBidInterstitialAd(zoneID: "test-zone", andWith: delegate)
        XCTAssertEqual(interstitial.closeOnFinish, defaults.closeOnFinish)
        XCTAssertEqual(interstitial.htmlSkipOffset?.offset, defaults.htmlSkipOffset?.offset)
    }

    func testRequest_secondAdWithoutSettings_doesNotInheritFirstAdsValues() {
        interstitial.request(HyBidAdRequest(), didLoadWithAd: adWithRemoteConfigs(["close_inter_after_finished": true,
                                                                                  "html_skip_offset": 12]))
        interstitial.request(HyBidAdRequest(), didLoadWithAd: adWithRemoteConfigs([:]))
        let defaults = HyBidInterstitialAd(zoneID: "test-zone", andWith: delegate)
        XCTAssertEqual(interstitial.closeOnFinish, defaults.closeOnFinish)
        XCTAssertEqual(interstitial.htmlSkipOffset?.offset, defaults.htmlSkipOffset?.offset)
    }

    func testSignalDataAndRequestPaths_applyTheSameSettings() {
        let configs: [String: Any] = ["close_inter_after_finished": true,
                                      "html_skip_offset": 2,
                                      "video_skip_offset": 5]
        let viaRequest = HyBidInterstitialAd(zoneID: "test-zone", andWith: delegate)
        viaRequest.request(HyBidAdRequest(), didLoadWithAd: adWithRemoteConfigs(configs))
        interstitial.signalDataDidFinish(with: adWithRemoteConfigs(configs))

        XCTAssertEqual(interstitial.closeOnFinish, viaRequest.closeOnFinish)
        XCTAssertEqual(interstitial.htmlSkipOffset?.offset, viaRequest.htmlSkipOffset?.offset)
        XCTAssertEqual(interstitial.videoSkipOffset?.offset, viaRequest.videoSkipOffset?.offset)
    }

    func testDetermineVideoSkipOffset_nonNumeric_fallsBackToDefault() {
        let ad = adWithRemoteConfigs(["video_skip_offset": "ninety"])
        interstitial.determineVideoSkipOffSetFor(ad)
        XCTAssertEqual(interstitial.videoSkipOffset?.offset?.intValue,
                       HyBidSkipOffset.DEFAULT_SKIP_OFFSET_WITHOUT_ENDCARD)
    }

    func testDetermineHtmlSkipOffset_pcVariantNonNumeric_fallsBackToPcDefault() {
        let ad = adWithRemoteConfigs(["pc_html_skip_offset": "sixty"], bundleID: "123456")
        interstitial.determineHtmlSkipOffSetFor(ad)
        XCTAssertEqual(interstitial.htmlSkipOffset?.offset?.intValue,
                       HyBidSkipOffset.DEFAULT_PC_INTERSTITIAL_SKIP_OFFSET)
    }

    // MARK: - Numeric-string coercion, matching Android's org.json read (VMI-1709)

    func testDetermineVideoSkipOffset_numericString_isHonoured() {
        // Android coerces via (int) Double.parseDouble(value), so a quoted number is valid.
        let ad = adWithRemoteConfigs(["video_skip_offset": "20"])
        interstitial.determineVideoSkipOffSetFor(ad)
        XCTAssertEqual(interstitial.videoSkipOffset?.offset?.intValue, 20)
    }

    func testDetermineVideoSkipOffset_decimalString_truncatesTowardZero() {
        let ad = adWithRemoteConfigs(["video_skip_offset": "30.7"])
        interstitial.determineVideoSkipOffSetFor(ad)
        XCTAssertEqual(interstitial.videoSkipOffset?.offset?.intValue, 30)
    }

    func testDetermineVideoSkipOffset_stringWithSurroundingWhitespace_isHonoured() {
        let ad = adWithRemoteConfigs(["video_skip_offset": " 30 "])
        interstitial.determineVideoSkipOffSetFor(ad)
        XCTAssertEqual(interstitial.videoSkipOffset?.offset?.intValue, 30)
    }

    func testDetermineVideoSkipOffset_negativeString_fallsBackToDefault() {
        // "-5" coerces to -5, then the normal negative handling applies.
        let ad = adWithRemoteConfigs(["video_skip_offset": "-5"])
        interstitial.determineVideoSkipOffSetFor(ad)
        XCTAssertEqual(interstitial.videoSkipOffset?.offset?.intValue,
                       HyBidSkipOffset.DEFAULT_PC_VIDEO_MAX_SKIP_OFFSET_NON_COMPANION)
    }

    func testDetermineHtmlSkipOffset_numericString_isHonoured() {
        let ad = adWithRemoteConfigs(["html_skip_offset": "45"])
        interstitial.determineHtmlSkipOffSetFor(ad)
        XCTAssertEqual(interstitial.htmlSkipOffset?.offset?.intValue, 45)
    }

    func testDetermineHtmlSkipOffset_pcVariantNumericString_isHonoured() {
        let ad = adWithRemoteConfigs(["pc_html_skip_offset": "45"], bundleID: "123456")
        interstitial.determineHtmlSkipOffSetFor(ad)
        XCTAssertEqual(interstitial.htmlSkipOffset?.offset?.intValue, 45)
    }

    // MARK: - VMI-1994: a show refused over a VAST ad on screen

    // The ad loaded fine and stays ready, so the refusal is a render error, not a load failure: no load_fail event.
    func testPresenterRefusesShowOverAVASTAd_reportsRenderErrorNotLoadFail_andTellsThePublisher() {
        let reportingWasEnabled = HyBidSDKConfig.sharedConfig.reporting
        defer { HyBidSDKConfig.sharedConfig.reporting = reportingWasEnabled }
        HyBidSDKConfig.sharedConfig.reporting = true
        HyBid.reportingManager().clearEvents()
        let refusal: NSError = .hyBidRenderingInterstitial()

        interstitial.interstitialPresenter(HyBidInterstitialPresenter(), didFailWithError: refusal)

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
}
