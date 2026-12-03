//
// HyBid SDK License
//
// https://github.com/pubnative/pubnative-hybid-ios-sdk/blob/main/LICENSE
//

import XCTest
import StoreKit
import UIKit
@testable import HyBid

/// VMI-1800: a StoreKit request that ends without its page on screen is sent to SDK reporting.
@MainActor
final class HyBidSKAdNetworkViewControllerReportingTests: XCTestCase {

    private let sut = HyBidSKAdNetworkViewController.shared
    private let topViewController = PresentationSpyViewController()
    private var loadCompletions: [(HyBidStoreProductLoadingContext?, Error?) -> Void] = []
    private var reportedEvents: [HyBidReportingEvent] = []
    private var reportingWasEnabled = false

    override func setUp() async throws {
        try await super.setUp()
        reportingWasEnabled = HyBidSDKConfig.sharedConfig.reporting
        HyBidSDKConfig.sharedConfig.reporting = true
        sut.reportEvent = { [weak self] in self?.reportedEvents.append($0) }
        sut.productLoader = { [weak self] _, _, completion in self?.loadCompletions.append(completion) }
        let topViewController = topViewController
        sut.topViewControllerProvider = { topViewController }
    }

    override func tearDown() async throws {
        sut.presentationContext = nil
        sut.topViewControllerProvider = { UIApplication.shared.topViewController }
        sut.productLoader = nil
        sut.reportEvent = { HyBid.reportingManager().reportEvent(for: $0) }
        HyBidSDKConfig.sharedConfig.reporting = reportingWasEnabled
        try await super.tearDown()
    }

    func test_loadFailure_reportsLoadError() throws {
        request(ad: try makeAd(), isAutoStoreKitView: true)

        completeLoad(succeeded: false, error: NSError(domain: "SKErrorDomain", code: 5, userInfo: [NSLocalizedDescriptionKey: "Product not found"]))

        XCTAssertEqual(reportedEvents.map(\.eventType), [EventType.STOREKIT_LOAD_ERROR])
        let properties = reportedEvents.first?.properties
        XCTAssertEqual(properties?[Common.ERROR_MESSAGE] as? String, "StoreKit page loading failed: SKErrorDomain 5 (Product not found)")
        XCTAssertEqual(properties?[Common.AD_FORMAT] as? String, AdFormat.FULLSCREEN)
        XCTAssertEqual(properties?[Common.IS_AUTO_STOREKIT] as? Bool, true)
    }

    func test_noPresenter_reportsPresentationError() throws {
        sut.topViewControllerProvider = { nil }
        request(ad: try makeAd(), isAutoStoreKitView: false)

        completeLoad()

        assertSingleEvent(EventType.STOREKIT_PRESENTATION_ERROR, reason: "Skipping StoreKit presentation because there is no presenter")
        XCTAssertEqual(reportedEvents.first?.properties?[Common.IS_AUTO_STOREKIT] as? Bool, false)
    }

    func test_presenterBusy_reportsPresentationError() throws {
        topViewController.screenOnTop = UIViewController()
        request(ad: try makeAd(), isAutoStoreKitView: false)

        completeLoad()

        assertSingleEvent(EventType.STOREKIT_PRESENTATION_ERROR, reason: "Skipping StoreKit presentation because the presenter is busy with another screen")
    }

    // The spy never hands the page to UIKit, so it ends up without a presentingViewController, as after a refused present
    func test_presentationRefusedByUIKit_reportsPresentationError() throws {
        request(ad: try makeAd(), isAutoStoreKitView: false)

        completeLoad()

        XCTAssertEqual(topViewController.presentedViewControllers.count, 1)
        assertSingleEvent(EventType.STOREKIT_PRESENTATION_ERROR, reason: "StoreKit presentation was refused by UIKit")
    }

    func test_clickWhilePageOfSameAdIsLoading_reportsSuppressedClick() throws {
        let ad = try makeAd()
        request(ad: ad, isAutoStoreKitView: false)

        request(ad: ad, isAutoStoreKitView: true)

        assertSingleEvent(EventType.STOREKIT_CLICK_SUPPRESSED, reason: "Suppressing an attempt to manual/auto click while the StoreKit page of this ad is loading")
        XCTAssertEqual(reportedEvents.first?.properties?[Common.IS_AUTO_STOREKIT] as? Bool, true, "the flag of the dropped click, not of the current request")
    }

    func test_clickWhilePageIsPresented_reportsSuppressedClick() throws {
        request(ad: try makeAd(), isAutoStoreKitView: false)
        sut.presentationContext?.state = .presented

        request(ad: try makeAd(), isAutoStoreKitView: false)

        assertSingleEvent(EventType.STOREKIT_CLICK_SUPPRESSED, reason: "Suppressing an attempt to manual/auto click when task is not finished yet")
    }

    func test_presentingRequestNoLongerCurrent_reportsNothing() throws {
        request(ad: try makeAd(), isAutoStoreKitView: false)
        let staleContext = try XCTUnwrap(sut.presentationContext)
        sut.presentationContext = nil

        sut.presentStoreKitViewOnTopViewController(staleContext)
        drainMainQueue()

        XCTAssertTrue(reportedEvents.isEmpty)
    }

    func test_clickSuppressedByCaller_reportsSuppressedClick() throws {
        sut.reportSuppressedClick(adFormat: AdFormat.REWARDED, isAutoStoreKitView: true, ad: try makeAd())

        assertSingleEvent(EventType.STOREKIT_CLICK_SUPPRESSED, reason: "Suppressing an attempt to manual/auto click when task is not finished yet")
        XCTAssertEqual(reportedEvents.first?.properties?[Common.AD_FORMAT] as? String, AdFormat.REWARDED)
    }

    func test_requestsEndingWithoutFailure_reportNothing() throws {
        // Replaced by another ad, then that one cancelled because its ad closed
        request(ad: try makeAd(), isAutoStoreKitView: true)
        let closedAd = try makeAd()
        request(ad: closedAd, isAutoStoreKitView: false)
        sut.cancelStoreKitRequest(for: closedAd)
        drainMainQueue()
        XCTAssertNil(sut.presentationContext)

        // Shown and finished
        request(ad: try makeAd(), isAutoStoreKitView: false)
        let context = try XCTUnwrap(sut.presentationContext)
        context.state = .presented
        sut.storeProductPageDidFinish(context.viewController)

        XCTAssertTrue(reportedEvents.isEmpty)
    }

    func test_reportingDisabled_reportsNothing() throws {
        HyBidSDKConfig.sharedConfig.reporting = false
        request(ad: try makeAd(), isAutoStoreKitView: false)

        completeLoad(succeeded: false)

        XCTAssertTrue(reportedEvents.isEmpty)
    }

    // MARK: - Helpers

    private func makeAd() throws -> HyBidAd {
        try XCTUnwrap(HyBidAd(data: HyBidAdModel(), withZoneID: "test-zone"))
    }

    private func request(ad: HyBidAd, isAutoStoreKitView: Bool) {
        sut.presentStoreKitView(productParameters: [SKStoreProductParameterITunesItemIdentifier: 1_506_188_465], adFormat: AdFormat.FULLSCREEN, isAutoStoreKitView: isAutoStoreKitView, ad: ad)
        drainMainQueue()
    }

    private func completeLoad(succeeded: Bool = true, error: Error? = nil) {
        let loadingContext = succeeded ? HyBidStoreProductLegacyLoadingContext(parameters: [SKStoreProductParameterITunesItemIdentifier: 1_506_188_465]) : nil
        loadCompletions.last?(loadingContext, error)
        drainMainQueue()
    }

    private func assertSingleEvent(_ eventType: String, reason: String, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(reportedEvents.map(\.eventType), [eventType], file: file, line: line)
        XCTAssertEqual(reportedEvents.first?.properties?[Common.ERROR_MESSAGE] as? String, reason, file: file, line: line)
    }

    // Two hops: a request block and the present block it schedules both run
    private func drainMainQueue() {
        let drained = expectation(description: "main queue drained")
        DispatchQueue.main.async { DispatchQueue.main.async { drained.fulfill() } }
        wait(for: [drained], timeout: 30)
    }
}
