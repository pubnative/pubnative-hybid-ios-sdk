//
// HyBid SDK License
//
// https://github.com/pubnative/pubnative-hybid-ios-sdk/blob/main/LICENSE
//

import XCTest
import StoreKit
@testable import HyBid

/// VMI-1798: the loader picks AdAttributionKit or the legacy API and returns what the page was loaded with.
/// The simulator can't load product pages, so these tests check which API is called and with what, not the loaded page.
@MainActor
final class HyBidStoreProductLoaderTests: XCTestCase {

    func test_loadViaLegacy_loadsPageWithContextParameters() {
        let page = LoadProductSpyViewController()
        let context = HyBidStoreProductLegacyLoadingContext(parameters: Self.productParameters)
        let loaded = expectation(description: "loaded")

        HyBidStoreProductLoader.loadViaLegacy(in: page, with: context) { success, error in
            XCTAssertTrue(success)
            XCTAssertNil(error)
            loaded.fulfill()
        }

        wait(for: [loaded], timeout: 1)
        XCTAssertEqual(page.legacyLoadParameters.count, 1)
        XCTAssertEqual(page.legacyLoadParameters.first?[SKStoreProductParameterITunesItemIdentifier] as? Int, 1_506_188_465)
    }

    func test_loadViaLegacyAsync_mapsLoadResultLikeCompletionVersion() async throws {
        guard #available(iOS 13.0, *) else { throw XCTSkip("async/await requires iOS 13") }
        let context = HyBidStoreProductLegacyLoadingContext(parameters: Self.productParameters)
        let page = LoadProductSpyViewController()

        page.result = (true, nil)
        let loaded = try await HyBidStoreProductLoader.loadViaLegacy(in: page, with: context)
        XCTAssertTrue(loaded)

        page.result = (true, Self.loadError)
        let loadedWithError = try await HyBidStoreProductLoader.loadViaLegacy(in: page, with: context)
        XCTAssertTrue(loadedWithError, "a successful load counts even with an error")

        page.result = (false, nil)
        let failedWithoutError = try await HyBidStoreProductLoader.loadViaLegacy(in: page, with: context)
        XCTAssertFalse(failedWithoutError)

        page.result = (false, Self.loadError)
        do {
            _ = try await HyBidStoreProductLoader.loadViaLegacy(in: page, with: context)
            XCTFail("a failed load must throw its error")
        } catch {
            XCTAssertEqual((error as NSError).code, Self.loadError.code)
        }
    }

    func test_loadViaLegacyAsync_withRepeatedCompletion_resumesOnce() async throws {
        guard #available(iOS 13.0, *) else { throw XCTSkip("async/await requires iOS 13") }
        let page = LoadProductSpyViewController()
        page.completionCallCount = 2

        let loaded = try await HyBidStoreProductLoader.loadViaLegacy(in: page, with: HyBidStoreProductLegacyLoadingContext(parameters: Self.productParameters))

        XCTAssertTrue(loaded, "a repeated StoreKit completion must not resume twice and crash")
    }

    nonisolated func test_loadProduct_whenCancelled_doesNotLoad() async throws {
        guard #available(iOS 13.0, *) else { throw XCTSkip("async/await requires iOS 13") }
        let page = await LoadProductSpyViewController()
        let parameters: [String: Any] = [SKStoreProductParameterITunesItemIdentifier: 1_506_188_465]
        let ad = try Self.makeAd()
        withUnsafeCurrentTask { $0?.cancel() }

        do {
            _ = try await HyBidStoreProductLoader.loadProduct(in: page, parameters: parameters, ad: ad, adFormat: AdFormat.FULLSCREEN, isAutoStoreKitView: false)
            XCTFail("a cancelled load must throw")
        } catch {
            XCTAssertTrue(error is CancellationError)
        }
        XCTAssertTrue(page.legacyLoadParameters.isEmpty, "a cancelled request must not load its page")
    }

    // Nonisolated: the AdAttributionKit lookup is nonisolated and the ad is not Sendable
    nonisolated func test_loadProduct_withoutAppImpression_fallsBackToLegacy() async throws {
        guard #available(iOS 13.0, *) else { throw XCTSkip("async/await requires iOS 13") }
        let page = await LoadProductSpyViewController()
        let parameters: [String: Any] = [SKStoreProductParameterITunesItemIdentifier: 1_506_188_465]

        let context = try await HyBidStoreProductLoader.loadProduct(in: page, parameters: parameters, ad: try Self.makeAd(), adFormat: AdFormat.FULLSCREEN, isAutoStoreKitView: false)

        let legacyContext = try XCTUnwrap(context as? HyBidStoreProductLegacyLoadingContext)
        XCTAssertEqual(legacyContext.parameters[SKStoreProductParameterITunesItemIdentifier] as? Int, 1_506_188_465)
        XCTAssertEqual(page.legacyLoadParameters.count, 1)
    }

    nonisolated func test_loadProduct_withBinaryParameters_fallsBackToLegacy() async throws {
        guard #available(iOS 17.4, *) else { throw XCTSkip("AdAttributionKit requires iOS 17.4") }
        let page = await LoadProductSpyViewController()
        let parameters: [String: Any] = [SKStoreProductParameterITunesItemIdentifier: 1_506_188_465, "fidelities": [["signature": Data([1])]]]

        let context = try await HyBidStoreProductLoader.loadProduct(in: page, parameters: parameters, ad: try Self.makeAd(), adFormat: AdFormat.FULLSCREEN, isAutoStoreKitView: false)

        XCTAssertTrue(context is HyBidStoreProductLegacyLoadingContext, "AdAttributionKit does not support binary product parameters")
        XCTAssertEqual(page.legacyLoadParameters.count, 1)
    }

    // MARK: - Helpers

    private static let productParameters: [String: Any] = [SKStoreProductParameterITunesItemIdentifier: 1_506_188_465]
    private static let loadError = NSError(domain: SKErrorDomain, code: SKError.Code.unknown.rawValue)

    private nonisolated static func makeAd() throws -> HyBidAd {
        try XCTUnwrap(HyBidAd(data: HyBidAdModel(), withZoneID: "test-zone"))
    }
}

/// The controller's default product loader: the Task around HyBidStoreProductLoader, its main-thread completion and the simulator fallback.
@MainActor
final class HyBidSKAdNetworkViewControllerProductLoadingTests: XCTestCase {

    private let sut = HyBidSKAdNetworkViewController.shared

    func test_defaultProductLoader_withLegacyLoad_completesOnMainWithLegacyContext() throws {
        let page = LoadProductSpyViewController()
        let context = try makeContext(page)

        let (loadingContext, error) = load(context)

        XCTAssertNil(error)
        let legacyContext = try XCTUnwrap(loadingContext as? HyBidStoreProductLegacyLoadingContext)
        XCTAssertEqual(legacyContext.parameters[SKStoreProductParameterITunesItemIdentifier] as? Int, 1_506_188_465)
        XCTAssertEqual(page.legacyLoadParameters.count, 1)
        XCTAssertNotNil(context.cancelLoading, "clearing the request must be able to cancel its load")
    }

    func test_defaultProductLoader_withFailedLoad_presentsPageOnlyOnSimulator() throws {
        let page = LoadProductSpyViewController()
        page.result = (false, Self.loadError)
        let context = try makeContext(page)

        let (loadingContext, error) = load(context)

        XCTAssertEqual(error as NSError?, Self.loadError)
        #if targetEnvironment(simulator)
        XCTAssertTrue(loadingContext is HyBidStoreProductLegacyLoadingContext, "the simulator can't load product pages, so it still presents the page")
        #else
        XCTAssertNil(loadingContext)
        #endif
    }

    private func load(_ context: HyBidStoreProductPresentationContext) -> (HyBidStoreProductLoadingContext?, Error?) {
        let completed = expectation(description: "load completed")
        var result: (HyBidStoreProductLoadingContext?, Error?) = (nil, nil)
        sut.loadProduct(for: context, parameters: Self.productParameters) { loadingContext, error in
            XCTAssertTrue(Thread.isMainThread, "the controller handles the loaded page on the main thread")
            result = (loadingContext, error)
            completed.fulfill()
        }
        wait(for: [completed], timeout: 5.0)
        return result
    }

    private func makeContext(_ page: SKStoreProductViewController) throws -> HyBidStoreProductPresentationContext {
        let ad = try XCTUnwrap(HyBidAd(data: HyBidAdModel(), withZoneID: "test-zone"))
        return HyBidStoreProductPresentationContext(ad: ad, adFormat: AdFormat.FULLSCREEN, isAutoStoreKitView: false, preferredPresenter: nil, viewController: page)
    }

    private static let productParameters: [String: Any] = [SKStoreProductParameterITunesItemIdentifier: 1_506_188_465]
    private static let loadError = NSError(domain: SKErrorDomain, code: SKError.Code.unknown.rawValue)
}

// MARK: - Test Doubles

// Records the legacy load and completes it at once with the given result.
// Nonisolated like StoreKit's own method: the loader calls it off the main thread, as the SDK did before.
private class LoadProductSpyViewController: SKStoreProductViewController {
    nonisolated(unsafe) private(set) var legacyLoadParameters: [[String: Any]] = []
    nonisolated(unsafe) var result: (Bool, Error?) = (true, nil)
    nonisolated(unsafe) var completionCallCount = 1

    nonisolated override func loadProduct(withParameters parameters: [String: Any], completionBlock block: ((Bool, Error?) -> Void)? = nil) {
        legacyLoadParameters.append(parameters)
        for _ in 0..<completionCallCount {
            block?(result.0, result.1)
        }
    }
}
