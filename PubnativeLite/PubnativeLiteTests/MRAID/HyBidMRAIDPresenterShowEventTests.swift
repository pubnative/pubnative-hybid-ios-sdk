//
// HyBid SDK License
//
// https://github.com/pubnative/pubnative-hybid-ios-sdk/blob/main/LICENSE
//

import XCTest
@testable import HyBid

/// VMI-1803: rewarded MRAID never sent the sdk_event SHOW beacon while interstitial did,
/// because the two presenters drifted apart. Both presenters and both show paths are covered
/// so they stay in sync.
@MainActor
final class HyBidMRAIDPresenterShowEventTests: XCTestCase {

    private let mraidStateDefault = 1
    private let sdkEventURL = "https://example.com/sdk_event?type=[EVENTTYPE]"

    override func setUp() async throws {
        try await super.setUp()
        HyBidVASTTracker.cleanTriggeredTrackersList()
    }

    override func tearDown() async throws {
        HyBidVASTTracker.cleanTriggeredTrackersList()
        try await super.tearDown()
    }

    func test_mraidRewardedShow_reportsSDKEventShow() throws {
        let presenter = try XCTUnwrap(HyBidMRAIDRewardedPresenter(ad: try makeAd(), withSkipOffset: 0))
        presenter.load()
        let host = prepareLoadedViewForShow(presenter)

        presenter.show()

        assertSDKEventShowReported(presentedOn: host)
    }

    func test_mraidRewardedShowFromViewController_reportsSDKEventShow() throws {
        let presenter = try XCTUnwrap(HyBidMRAIDRewardedPresenter(ad: try makeAd(), withSkipOffset: 0))
        presenter.load()
        _ = prepareLoadedViewForShow(presenter)
        let host = PresentingSpyViewController()

        presenter.show(from: host)

        assertSDKEventShowReported(presentedOn: host)
    }

    func test_mraidInterstitialShow_reportsSDKEventShow() throws {
        let presenter = try XCTUnwrap(PNLiteMRAIDInterstitialPresenter(ad: try makeAd(), withSkipOffset: 0))
        presenter.load()
        let host = prepareLoadedViewForShow(presenter)

        presenter.show()

        assertSDKEventShowReported(presentedOn: host)
    }

    func test_mraidInterstitialShowFromViewController_reportsSDKEventShow() throws {
        let presenter = try XCTUnwrap(PNLiteMRAIDInterstitialPresenter(ad: try makeAd(), withSkipOffset: 0))
        presenter.load()
        _ = prepareLoadedViewForShow(presenter)
        let host = PresentingSpyViewController()

        presenter.show(from: host)

        assertSDKEventShowReported(presentedOn: host)
    }

    // MARK: - Helpers

    private func makeAd() throws -> HyBidAd {
        let adModel = HyBidAdModel(dictionary: [
            "assetgroupid": NSNumber(value: MRAID_320x480),
            "assets": [],
            "beacons": [["type": "sdk_event", "data": ["url": sdkEventURL]]]
        ])
        return try XCTUnwrap(HyBidAd(data: adModel, withZoneID: "test-zone"))
    }

    /// Returns the spy that show() presents from.
    /// The hostless runner has no top view controller and never finishes loading the creative,
    /// so set both to what a real app has after load. expand ignores show in any other state.
    private func prepareLoadedViewForShow(_ presenter: NSObject) -> PresentingSpyViewController {
        let host = PresentingSpyViewController()
        let mraidView = presenter.value(forKey: "mraidView") as? HyBidMRAIDView
        XCTAssertNotNil(mraidView)
        mraidView?.rootViewController = host
        mraidView?.setValue(mraidStateDefault, forKey: "state")
        return host
    }

    /// The present is queued on the main queue and the SHOW tracker is recorded on a background
    /// queue, so wait for both instead of checking right away.
    private func assertSDKEventShowReported(presentedOn host: PresentingSpyViewController,
                                            file: StaticString = #filePath, line: UInt = #line) {
        let expectedURL = sdkEventURL.replacingOccurrences(of: "[EVENTTYPE]", with: HyBidSDKEventType.SHOW.stringValue())
        let showReported = {
            HyBidVASTTracker.safeTriggeredTrackers.contains {
                $0.type == "sdk_event" && $0.beaconName == EventType.SHOW && $0.url == expectedURL
            }
        }
        // Building the real web view can block the main thread for seconds on a slow runner; the loop ends as soon as both happened.
        let deadline = Date().addingTimeInterval(10.0)
        while !(showReported() && host.presentCount > 0) && Date() < deadline {
            RunLoop.current.run(until: Date().addingTimeInterval(0.01))
        }

        XCTAssertTrue(showReported(), "sdk_event SHOW was not reported", file: file, line: line)
        XCTAssertEqual(host.presentCount, 1, file: file, line: line)
    }
}

/// Records the present instead of doing it, so the hostless test runner can drive the real show path.
private final class PresentingSpyViewController: UIViewController {
    private(set) var presentCount = 0

    override func present(_ viewControllerToPresent: UIViewController, animated flag: Bool, completion: (() -> Void)? = nil) {
        presentCount += 1
        completion?()
    }
}
