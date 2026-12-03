//
// HyBid SDK License
//
// https://github.com/pubnative/pubnative-hybid-ios-sdk/blob/main/LICENSE
//

import XCTest
import StoreKit
import UIKit
@testable import HyBid

/// VMI-1765: the touch reload runs only for the SDK's own SKAdNetwork-loaded page on iOS 17.2..<26.
@MainActor
final class HyBidSKAdNetworkViewControllerTouchReloadTests: XCTestCase {

    private let sut = HyBidSKAdNetworkViewController.shared
    private var defaultIsTouchReloadNeededOnThisOS: (() -> Bool)!
    private var defaultTouchReloadLog: ((String) -> Void)!
    private let log = TouchReloadLogSpy()

    override func setUp() async throws {
        try await super.setUp()
        defaultIsTouchReloadNeededOnThisOS = sut.isTouchReloadNeededOnThisOS
        sut.isTouchReloadNeededOnThisOS = { true }
        defaultTouchReloadLog = HyBidSKAdNetworkViewController.touchReloadLog
        HyBidSKAdNetworkViewController.touchReloadLog = { [log] in log.lines.append($0) }
    }

    override func tearDown() async throws {
        HyBidSKAdNetworkViewController.touchReloadLog = defaultTouchReloadLog
        sut.isTouchReloadNeededOnThisOS = defaultIsTouchReloadNeededOnThisOS
        sut.presentationContext = nil
        sut.productLoader = nil
        try await super.tearDown()
    }

    func test_touchesBegan_onSKANPage_reloadsWithItsParameters() throws {
        let page = LoadProductSpyViewController()
        try setCurrentPage(page, loadingContext: HyBidStoreProductLegacyLoadingContext(parameters: Self.productParameters))

        page.touchesBegan([], with: nil)

        XCTAssertEqual(page.legacyLoadParameters.count, 1)
        XCTAssertEqual(page.legacyLoadParameters.first?[SKStoreProductParameterITunesItemIdentifier] as? Int, 1_506_188_465)
        XCTAssertEqual(log.lines, ["HyBid touch reload: reloaded the SKAN page for itunesitem 1506188465"])
    }

    func test_touchesBegan_onAAKPage_doesNotReload() throws {
        let page = LoadProductSpyViewController()
        try setCurrentPage(page, loadingContext: NonLegacyLoadingContext(parameters: Self.productParameters))

        page.touchesBegan([], with: nil)

        XCTAssertTrue(page.legacyLoadParameters.isEmpty, "a legacy reload would replace the AdAttributionKit lookup")
        XCTAssertEqual(log.lines, ["HyBid touch reload skipped: the page was loaded with AdAttributionKit"])
    }

    func test_touchesBegan_onPageNotPresentedBySDK_doesNotReload() throws {
        let sdkPage = LoadProductSpyViewController()
        let otherPage = LoadProductSpyViewController()
        try setCurrentPage(sdkPage, loadingContext: HyBidStoreProductLegacyLoadingContext(parameters: Self.productParameters))
        otherPage.delegate = sut

        otherPage.touchesBegan([], with: nil)

        XCTAssertTrue(otherPage.legacyLoadParameters.isEmpty)
        XCTAssertEqual(log.lines, ["HyBid touch reload skipped: the page was not presented by HyBid"])
    }

    func test_touchesBegan_beforePageIsLoaded_doesNotReload() throws {
        let page = LoadProductSpyViewController()
        try setCurrentPage(page, loadingContext: nil)

        page.touchesBegan([], with: nil)

        XCTAssertTrue(page.legacyLoadParameters.isEmpty)
        XCTAssertEqual(log.lines, ["HyBid touch reload skipped: no product parameters"])
    }

    func test_touchesBegan_whenNotNeededOnThisOS_doesNotReload() throws {
        let page = LoadProductSpyViewController()
        try setCurrentPage(page, loadingContext: HyBidStoreProductLegacyLoadingContext(parameters: Self.productParameters))
        sut.isTouchReloadNeededOnThisOS = { false }

        page.touchesBegan([], with: nil)

        XCTAssertTrue(page.legacyLoadParameters.isEmpty)
        XCTAssertEqual(log.lines, ["HyBid touch reload skipped: not needed on iOS \(UIDevice.current.systemVersion)"])
    }

    func test_touchesBegan_onCurrentPageWithoutSDKDelegate_doesNotReload() throws {
        let page = LoadProductSpyViewController()
        try setCurrentPage(page, loadingContext: HyBidStoreProductLegacyLoadingContext(parameters: Self.productParameters))
        page.delegate = nil

        page.touchesBegan([], with: nil)

        XCTAssertTrue(page.legacyLoadParameters.isEmpty, "the overrides act only on pages the SDK is the delegate of")
        XCTAssertEqual(log.lines, ["HyBid touch reload skipped: the page was not presented by HyBid"])
    }

    func test_touchesBegan_reloadsViaControllerThatIsPageDelegate() throws {
        let controller = HyBidSKAdNetworkViewController()
        controller.isTouchReloadNeededOnThisOS = { true }
        let page = LoadProductSpyViewController()
        page.delegate = controller
        controller.presentationContext = try makeContext(page, loadingContext: HyBidStoreProductLegacyLoadingContext(parameters: Self.productParameters))

        page.touchesBegan([], with: nil)

        XCTAssertEqual(page.legacyLoadParameters.count, 1)
    }

    func test_defaultTouchReloadLog_runsBelowAndAtDebugLevel() {
        let logLevel = HyBidLogger.logLevel
        defer { HyBidLogger.logLevel = logLevel }

        HyBidLogger.logLevel = HyBidLogLevelInfo
        defaultTouchReloadLog("HyBid touch reload skipped: below the debug level")
        HyBidLogger.logLevel = HyBidLogLevelDebug
        defaultTouchReloadLog("HyBid touch reload skipped: at the debug level")
    }

    func test_isTouchReloadNeededOnThisOS_onlyFromIOS17_2BeforeIOS26() {
        let osVersion = ProcessInfo.processInfo.operatingSystemVersion
        let version = (osVersion.majorVersion, osVersion.minorVersion)

        XCTAssertEqual(defaultIsTouchReloadNeededOnThisOS(), version >= (17, 2) && version < (26, 0))
    }

    // The fallback to legacy without an AAK impression is covered by HyBidStoreProductLoaderTests
    func test_presentStoreKitView_withLegacyLoad_storesLegacyContextForPresentedPage() throws {
        let presenter = UIViewController()
        let window = UIWindow(frame: UIScreen.main.bounds)
        window.rootViewController = presenter
        window.isHidden = false
        defer {
            presenter.dismiss(animated: false)
            window.isHidden = true
        }
        // Loads complete at once, so the test doesn't wait on the App Store
        sut.productLoader = { _, parameters, completion in
            completion(HyBidStoreProductLegacyLoadingContext(parameters: parameters), nil)
        }
        let ad = try XCTUnwrap(HyBidAd(data: HyBidAdModel(), withZoneID: "test-zone"))

        sut.presentStoreKitView(productParameters: Self.productParameters, adFormat: AdFormat.FULLSCREEN, isAutoStoreKitView: true, ad: ad, rootViewController: presenter)
        drainMainQueue()

        XCTAssertTrue(presenter.presentedViewController is SKStoreProductViewController)
        let context = try XCTUnwrap(sut.presentationContext)
        XCTAssertTrue(presenter.presentedViewController === context.viewController)
        let loadingContext = try XCTUnwrap(context.loadingContext as? HyBidStoreProductLegacyLoadingContext)
        XCTAssertEqual(loadingContext.parameters[SKStoreProductParameterITunesItemIdentifier] as? Int, 1_506_188_465)
    }

    // Two hops: a request block and the present block it schedules both run
    private func drainMainQueue() {
        let drained = expectation(description: "main queue drained")
        DispatchQueue.main.async { DispatchQueue.main.async { drained.fulfill() } }
        wait(for: [drained], timeout: 30)
    }

    private func setCurrentPage(_ page: SKStoreProductViewController, loadingContext: HyBidStoreProductLoadingContext?) throws {
        page.delegate = sut
        sut.presentationContext = try makeContext(page, loadingContext: loadingContext)
    }

    private func makeContext(_ page: SKStoreProductViewController, loadingContext: HyBidStoreProductLoadingContext?) throws -> HyBidStoreProductPresentationContext {
        let ad = try XCTUnwrap(HyBidAd(data: HyBidAdModel(), withZoneID: "test-zone"))
        let context = HyBidStoreProductPresentationContext(ad: ad, adFormat: AdFormat.FULLSCREEN, isAutoStoreKitView: false, preferredPresenter: nil, viewController: page)
        context.loadingContext = loadingContext
        context.state = .presented
        return context
    }

    private static let productParameters: [String: Any] = [SKStoreProductParameterITunesItemIdentifier: 1_506_188_465]
}

// MARK: - Test Doubles

private final class TouchReloadLogSpy: @unchecked Sendable {
    var lines: [String] = []
}

private class LoadProductSpyViewController: SKStoreProductViewController {
    private(set) var legacyLoadParameters: [[String: Any]] = []

    override func loadProduct(withParameters parameters: [String: Any], completionBlock block: ((Bool, Error?) -> Void)? = nil) {
        legacyLoadParameters.append(parameters)
    }
}

// Any page that was not loaded via the legacy API, like an AdAttributionKit page, whose context needs a signed impression.
private struct NonLegacyLoadingContext: HyBidStoreProductLoadingContext {
    let parameters: [String: Any]
}
