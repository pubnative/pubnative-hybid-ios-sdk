//
// HyBid SDK License
//
// https://github.com/pubnative/pubnative-hybid-ios-sdk/blob/main/LICENSE
//

import XCTest
import StoreKit
import UIKit
@testable import HyBid

/// VMI-1798: each StoreKit request has its own page, is tied to its ad, and only the current request is presented.
@MainActor
final class HyBidSKAdNetworkViewControllerRequestTests: XCTestCase {

    private let sut = HyBidSKAdNetworkViewController.shared
    private let loader = ProductLoaderSpy()
    private let topViewController = PresentationSpyViewController()
    private let interruptionSpy = InterruptionDelegateSpy()

    override func setUp() async throws {
        try await super.setUp()
        let loader = loader
        sut.productLoader = { context, parameters, completion in
            loader.loads.append(.init(viewController: context.viewController, parameters: parameters, ad: context.ad, completion: completion))
            context.cancelLoading = { [page = context.viewController] in loader.cancelledPages.append(page) }
        }
        let topViewController = topViewController
        sut.topViewControllerProvider = { topViewController }
        HyBidInterruptionHandler.shared.overlappingElementDelegate = interruptionSpy
    }

    override func tearDown() async throws {
        sut.presentationContext = nil
        sut.avoidAutoStoreKitPresentationAfterReplay = false
        sut.topViewControllerProvider = { UIApplication.shared.topViewController }
        sut.productLoader = nil
        HyBidInterruptionHandler.shared.overlappingElementDelegate = nil
        try await super.tearDown()
    }

    func test_request_loadsItsOwnPageAndPresentsItWhenLoaded() throws {
        let ad = try makeAd()

        request(ad: ad, isAutoStoreKitView: false)

        let load = try XCTUnwrap(loader.loads.first)
        XCTAssertTrue(load.ad === ad)
        XCTAssertTrue(sut.presentationContext?.viewController === load.viewController)
        XCTAssertEqual(sut.presentationContext?.state, .loading)
        XCTAssertTrue(topViewController.presentedViewControllers.isEmpty, "a page is presented only after its load")

        complete(load)

        XCTAssertTrue(topViewController.presentedViewControllers.first === load.viewController)
    }

    func test_secondRequestForSameAd_whileLoading_isDroppedBeforeLoading() throws {
        let ad = try makeAd()

        request(ad: ad, isAutoStoreKitView: false)
        request(ad: ad, isAutoStoreKitView: true)

        XCTAssertEqual(loader.loads.count, 1, "manual and auto StoreKit of one ad must load one page")
        complete(try XCTUnwrap(loader.loads.first))
        XCTAssertEqual(topViewController.presentedViewControllers.count, 1)
    }

    func test_requestFromAnotherAd_whileLoading_replacesIt() throws {
        let firstAd = try makeAd()
        let secondAd = try makeAd()

        request(ad: firstAd, isAutoStoreKitView: true)
        request(ad: secondAd, isAutoStoreKitView: false)

        XCTAssertEqual(loader.loads.count, 2)
        let firstLoad = loader.loads[0]
        let secondLoad = loader.loads[1]
        XCTAssertFalse(firstLoad.viewController === secondLoad.viewController, "each request must have its own page")
        let secondContext = try XCTUnwrap(sut.presentationContext)
        XCTAssertTrue(secondContext.ad === secondAd)
        XCTAssertEqual(loader.cancelledPages.map(ObjectIdentifier.init), [ObjectIdentifier(firstLoad.viewController)], "only the replaced request's load is cancelled")

        // An AAK result of the replaced request must not reach the current page (VMI-1765 follow-up)
        complete(firstLoad, with: NonLegacyLoadingContext(parameters: firstLoad.parameters))
        XCTAssertTrue(topViewController.presentedViewControllers.isEmpty, "a replaced request must not be presented")
        XCTAssertNil(secondContext.loadingContext)

        complete(secondLoad)
        XCTAssertTrue(topViewController.presentedViewControllers.first === secondLoad.viewController)
        XCTAssertTrue(secondContext.loadingContext is HyBidStoreProductLegacyLoadingContext)
    }

    func test_request_whilePageIsPresentingOrPresented_isDroppedBeforeLoading() throws {
        for state in [HyBidStoreProductPresentationContext.State.presenting, .presented] {
            let ad = try makeAd()
            request(ad: ad, isAutoStoreKitView: false)
            sut.presentationContext?.state = state
            let currentContext = sut.presentationContext

            request(ad: ad, isAutoStoreKitView: true)
            request(ad: try makeAd(), isAutoStoreKitView: false)

            XCTAssertEqual(loader.loads.count, 1, "no page may load while another is \(state)")
            XCTAssertTrue(sut.presentationContext === currentContext)
            sut.presentationContext = nil
            loader.loads.removeAll()
        }
    }

    func test_cancel_whileLoading_doesNotPresentPageAfterLoad() throws {
        let ad = try makeAd()
        request(ad: ad, isAutoStoreKitView: false)

        sut.cancelStoreKitRequest(for: ad)
        drainMainQueue()
        let load = try XCTUnwrap(loader.loads.first)
        XCTAssertTrue(loader.cancelledPages.first === load.viewController, "the load of a closed ad must be cancelled")
        complete(load)

        XCTAssertNil(sut.presentationContext)
        XCTAssertTrue(topViewController.presentedViewControllers.isEmpty, "StoreKit must not be presented after its ad closed")
    }

    // The ad closes after its page was loaded and its present queued: cancel alone must stop it
    func test_cancel_withPresentQueuedBeforeIt_doesNotPresentPage() throws {
        let ad = try makeAd()
        request(ad: ad, isAutoStoreKitView: false)
        let load = try XCTUnwrap(loader.loads.first)

        load.completion(HyBidStoreProductLegacyLoadingContext(parameters: load.parameters), nil)
        XCTAssertEqual(sut.presentationContext?.state, .presenting)
        sut.cancelStoreKitRequest(for: ad)
        drainMainQueue()

        XCTAssertTrue(topViewController.presentedViewControllers.isEmpty, "StoreKit must not be presented after its ad closed")
        XCTAssertNil(sut.presentationContext)
    }

    // The load completion is already queued when the ad closes: it starts the presentation before the cancel runs
    func test_cancel_withLoadCompletionQueuedBeforeIt_doesNotPresentPage() throws {
        let ad = try makeAd()
        request(ad: ad, isAutoStoreKitView: false)
        let load = try XCTUnwrap(loader.loads.first)

        DispatchQueue.main.async { load.completion(HyBidStoreProductLegacyLoadingContext(parameters: load.parameters), nil) }
        sut.cancelStoreKitRequest(for: ad)
        drainMainQueue()

        XCTAssertTrue(topViewController.presentedViewControllers.isEmpty, "StoreKit must not be presented after its ad closed")
        XCTAssertNil(sut.presentationContext)
    }

    func test_cancel_rightAfterRequest_cancelsIt() throws {
        let ad = try makeAd()

        sut.presentStoreKitView(productParameters: Self.productParameters, adFormat: AdFormat.FULLSCREEN, isAutoStoreKitView: false, ad: ad)
        sut.cancelStoreKitRequest(for: ad)
        drainMainQueue()
        complete(try XCTUnwrap(loader.loads.first))

        XCTAssertTrue(topViewController.presentedViewControllers.isEmpty)
    }

    func test_cancel_forAnotherAd_keepsRequest() throws {
        request(ad: try makeAd(), isAutoStoreKitView: false)

        sut.cancelStoreKitRequest(for: try makeAd())
        drainMainQueue()
        complete(try XCTUnwrap(loader.loads.first))

        XCTAssertEqual(topViewController.presentedViewControllers.count, 1)
    }

    func test_cancel_whilePageIsPresented_keepsIt() throws {
        let ad = try makeAd()
        request(ad: ad, isAutoStoreKitView: false)
        sut.presentationContext?.state = .presented

        sut.cancelStoreKitRequest(for: ad)
        drainMainQueue()

        XCTAssertTrue(sut.isSKProductViewControllerPresented())
    }

    func test_adClose_cancelsLoadingRequestOfItsAd() throws {
        let closeActions: [(String, (HyBidAd) throws -> Void)] = [
            ("MRAID interstitial", { ad in try XCTUnwrap(PNLiteMRAIDInterstitialPresenter(ad: ad, withSkipOffset: 0)).perform(#selector(HyBidMRAIDViewDelegate.mraidViewDidClose(_:)), with: nil) }),
            ("MRAID rewarded", { ad in try XCTUnwrap(HyBidMRAIDRewardedPresenter(ad: ad, withSkipOffset: 0)).perform(#selector(HyBidMRAIDViewDelegate.mraidViewDidClose(_:)), with: nil) }),
            ("VAST player", { ad in try XCTUnwrap(PNLiteVASTPlayerViewController(playerWithAdModel: ad, withAdFormat: HyBidAdFormatInterstitial)).perform(NSSelectorFromString("close")) })
        ]
        for (name, closeAd) in closeActions {
            let ad = try makeAd()
            request(ad: ad, isAutoStoreKitView: true)

            try closeAd(ad)
            drainMainQueue()

            XCTAssertNil(sut.presentationContext, "\(name) close must cancel the StoreKit request of its ad")
            sut.presentationContext = nil
        }
    }

    // A close held for the SKOverlay opening must not let a page that is still loading open while it waits (VMI-1930)
    func test_closeHeldForSKOverlay_cancelsLoadingRequestOfItsAd() throws {
        let surfaces: [(String, (HyBidAd) throws -> NSObject, String)] = [
            ("VAST player", { ad in try XCTUnwrap(PNLiteVASTPlayerViewController(playerWithAdModel: ad, withAdFormat: HyBidAdFormatInterstitial)) }, "invokeDidClose"),
            ("end card", { ad in
                let endCard = HyBidEndCardView(frame: .zero)
                endCard.setValue(ad, forKey: "ad")
                return endCard
            }, "close")
        ]
        for (name, makeSurface, closeSelector) in surfaces {
            let ad = try makeAd()
            // Made before the request: the player's setup cancels requests of its ad
            let surface = try makeSurface(ad)
            drainMainQueue()
            request(ad: ad, isAutoStoreKitView: false)
            XCTAssertNotNil(sut.presentationContext, "precondition: the \(name) ad's page is loading")
            let load = try XCTUnwrap(loader.loads.last)

            surface.setValue(true, forKey: "isSKOverlayPresentationInFlight")
            surface.perform(NSSelectorFromString(closeSelector))
            drainMainQueue()

            XCTAssertEqual(surface.value(forKey: "isCloseHeldForSKOverlayPresentation") as? Bool, true, "precondition: the \(name) close waits")
            XCTAssertNil(sut.presentationContext, "\(name): the held close must cancel the loading request of its ad")
            complete(load)
            XCTAssertTrue(topViewController.presentedViewControllers.isEmpty, "\(name): no page may open while the close waits")
            sut.presentationContext = nil
        }
    }

    func test_loadFailure_clearsRequestAndNextRequestLoads() throws {
        let ad = try makeAd()
        request(ad: ad, isAutoStoreKitView: false)

        complete(try XCTUnwrap(loader.loads.first), succeeded: false)
        XCTAssertNil(sut.presentationContext)
        XCTAssertTrue(topViewController.presentedViewControllers.isEmpty)

        request(ad: ad, isAutoStoreKitView: false)
        XCTAssertEqual(loader.loads.count, 2)
    }

    func test_autoStoreKitAfterReplay_isSuppressedAndClearsRequest() throws {
        sut.avoidAutoStoreKitPresentationAfterReplay = true
        request(ad: try makeAd(), isAutoStoreKitView: true)

        complete(try XCTUnwrap(loader.loads.first))

        XCTAssertTrue(topViewController.presentedViewControllers.isEmpty)
        XCTAssertNil(sut.presentationContext)
        XCTAssertFalse(sut.avoidAutoStoreKitPresentationAfterReplay)
    }

    func test_presentedRequest_isNotPresentedAgain() throws {
        request(ad: try makeAd(), isAutoStoreKitView: false)
        let context = try XCTUnwrap(sut.presentationContext)
        context.state = .presented

        sut.presentStoreKitViewOnTopViewController(context)
        drainMainQueue()

        XCTAssertTrue(topViewController.presentedViewControllers.isEmpty, "presenting a page that is already on screen crashes (VMI-1676)")
    }

    func test_didFinish_clearsOnlyRequestOfThatPage() throws {
        request(ad: try makeAd(), isAutoStoreKitView: false)
        let context = try XCTUnwrap(sut.presentationContext)
        context.state = .presented

        sut.productViewControllerDidFinish(SKStoreProductViewController())
        XCTAssertTrue(sut.presentationContext === context, "another page finishing must not clear the current one")

        sut.productViewControllerDidFinish(context.viewController)
        XCTAssertNil(sut.presentationContext)
    }

    func test_viewDidDisappear_ofOtherPages_doesNotBlockFinishOfCurrentPage() throws {
        let context = try presentedContext()
        let stalePage = SKStoreProductViewController()
        stalePage.delegate = sut

        SKStoreProductViewController().viewDidDisappear(false)
        XCTAssertTrue(sut.presentationContext === context, "a StoreKit page the SDK didn't create must be ignored")
        stalePage.viewDidDisappear(false)
        XCTAssertTrue(sut.presentationContext === context, "an older SDK page must not clear the current request")

        context.viewController.viewDidDisappear(false)
        XCTAssertNil(sut.presentationContext, "the other pages must not block the current page's finish")
    }

    func test_pageFinish_notifiesInterruptionHandlerOnceForCurrentPageOnly() throws {
        let context = try presentedContext()
        let stalePage = SKStoreProductViewController()
        stalePage.delegate = sut

        stalePage.viewDidDisappear(false)
        sut.productViewControllerDidFinish(stalePage)
        XCTAssertEqual(interruptionSpy.didFinishCount, 0, "an older SDK page finishing must not notify")

        sut.productViewControllerDidFinish(context.viewController)
        context.viewController.viewDidDisappear(false)
        XCTAssertEqual(interruptionSpy.didFinishCount, 1, "the current page notifies once across its finish callbacks")

        let nextContext = try presentedContext()
        nextContext.viewController.viewDidDisappear(false)
        XCTAssertEqual(interruptionSpy.didFinishCount, 1, "an earlier page's finish must not block the next page's")
    }

    // VMI-1821: the overlay hides when a request starts, so a request that ends before its page shows must give it the focus back
    func test_requestFailedBeforePageShows_givesOverlayFocusBack() throws {
        let failures: [(String, (ProductLoaderSpy.Load) -> Void)] = [
            ("load failed", { load in self.complete(load, succeeded: false) }),
            ("present refused", { load in self.complete(load) }),
            ("auto StoreKit skipped after replay", { load in
                self.sut.avoidAutoStoreKitPresentationAfterReplay = true
                self.complete(load)
            })
        ]
        for (name, fail) in failures {
            request(ad: try makeAd(), isAutoStoreKitView: true)
            interruptionSpy.reset()

            fail(try XCTUnwrap(loader.loads.last))

            XCTAssertNil(sut.presentationContext, "\(name): the request must be cleared")
            XCTAssertEqual(interruptionSpy.adHasFocusCount, 1, "\(name): the overlay must get the focus back")
            XCTAssertEqual(interruptionSpy.didFinishCount, 0, "\(name): no page finished")
            loader.loads.removeAll()
        }
    }

    func test_requestEndedByAdCloseOrAnotherRequest_keepsOverlayHidden() throws {
        let endings: [(String, (HyBidAd) throws -> Void)] = [
            ("ad closed while loading", { ad in self.sut.cancelStoreKitRequest(for: ad); self.drainMainQueue() }),
            ("replaced by another ad", { _ in self.request(ad: try self.makeAd(), isAutoStoreKitView: false) })
        ]
        for (name, end) in endings {
            let ad = try makeAd()
            request(ad: ad, isAutoStoreKitView: false)
            interruptionSpy.reset()

            try end(ad)

            XCTAssertEqual(interruptionSpy.adHasFocusCount, 0, "\(name): the overlay must not show again over a closed ad or the next request")
            sut.presentationContext = nil
            loader.loads.removeAll()
        }
    }

    func test_presentedPageFinish_givesOverlayFocusBackOnce() throws {
        let context = try presentedContext()

        context.viewController.viewDidDisappear(false)

        XCTAssertEqual(interruptionSpy.didFinishCount, 1, "a shown page gives the focus back through its finish only")
    }

    // VMI-1930: when the app dismisses the ad with the page up, the page finishes first, so the overlay must not come back over the app
    func test_presentedPageFinish_whilePresenterIsBeingDismissed_keepsOverlayHidden() throws {
        for isPresenterBeingDismissed in [false, true] {
            let presenter = DismissiblePresentationSpyViewController()
            sut.topViewControllerProvider = { presenter }
            let context = try presentedContext()
            HyBidInterruptionHandler.shared.productViewControllerDidShow(isAutoStoreKitView: true, adFormat: AdFormat.FULLSCREEN)
            interruptionSpy.reset()

            presenter.isDismissedByApp = isPresenterBeingDismissed
            context.viewController.viewDidDisappear(false)

            XCTAssertEqual(interruptionSpy.adHasFocusCount, isPresenterBeingDismissed ? 0 : 1,
                           "presenter being dismissed: \(isPresenterBeingDismissed)")
            XCTAssertEqual(interruptionSpy.didFinishCount, 1, "presenter being dismissed: \(isPresenterBeingDismissed)")
            XCTAssertFalse(HyBidInterruptionHandler.shared.hasAdScreenOnTop(), "the page interruption is cleared either way")
        }
    }

    // VMI-1930: the full-screen VAST player presents the page as a child of its host, and the app dismisses the host
    // The app can dismiss a screen of its own under the ad, which takes the ad and the page with it (VMI-1930)
    func test_presentedPageFinish_whileScreenUnderPresenterIsBeingDismissed_keepsOverlayHidden() throws {
        let appScreen = DismissiblePresentationSpyViewController()
        let presenter = StackedPresentationSpyViewController()
        presenter.screenUnderIt = appScreen
        sut.topViewControllerProvider = { presenter }
        let context = try presentedContext()
        HyBidInterruptionHandler.shared.productViewControllerDidShow(isAutoStoreKitView: true, adFormat: AdFormat.FULLSCREEN)
        interruptionSpy.reset()

        appScreen.isDismissedByApp = true
        context.viewController.viewDidDisappear(false)

        XCTAssertEqual(interruptionSpy.adHasFocusCount, 0, "the overlay must not come back when the screen under the ad is dismissed")
        XCTAssertEqual(interruptionSpy.didFinishCount, 1)
        XCTAssertFalse(HyBidInterruptionHandler.shared.hasAdScreenOnTop())
    }

    func test_presentedPageFinish_whileHostOfPresenterIsBeingDismissed_keepsOverlayHidden() throws {
        let host = DismissiblePresentationSpyViewController()
        let player = PresentationSpyViewController()
        host.addChild(player)
        player.didMove(toParent: host)
        sut.topViewControllerProvider = { player }
        let context = try presentedContext()
        HyBidInterruptionHandler.shared.productViewControllerDidShow(isAutoStoreKitView: true, adFormat: AdFormat.FULLSCREEN)
        interruptionSpy.reset()

        host.isDismissedByApp = true
        context.viewController.viewDidDisappear(false)

        XCTAssertEqual(interruptionSpy.adHasFocusCount, 0, "the overlay must not come back when the player's host is dismissed")
        XCTAssertEqual(interruptionSpy.didFinishCount, 1)
        XCTAssertFalse(HyBidInterruptionHandler.shared.hasAdScreenOnTop())
    }

    func test_isStoreKitViewPresented_onlyWhilePageIsPresented() throws {
        request(ad: try makeAd(), isAutoStoreKitView: false)
        let context = try XCTUnwrap(sut.presentationContext)
        XCTAssertFalse(sut.isStoreKitViewPresented, "a loading page is not on screen")

        context.state = .presented
        XCTAssertTrue(sut.isStoreKitViewPresented)

        sut.storeProductPageDidFinish(context.viewController)
        XCTAssertFalse(sut.isStoreKitViewPresented)
    }

    func test_cancel_clearsOnlyPresentationNotAcceptedByUIKit() throws {
        let ad = try makeAd()
        let acceptedContext = HyBidStoreProductPresentationContext(ad: ad, adFormat: AdFormat.FULLSCREEN, isAutoStoreKitView: false, preferredPresenter: nil, viewController: AcceptedPageMock())
        acceptedContext.state = .presenting
        sut.presentationContext = acceptedContext
        sut.cancelStoreKitRequest(for: ad)
        drainMainQueue()
        XCTAssertTrue(sut.presentationContext === acceptedContext, "a presentation UIKit accepted stays current until its page finishes")

        let pendingContext = HyBidStoreProductPresentationContext(ad: ad, adFormat: AdFormat.FULLSCREEN, isAutoStoreKitView: false, preferredPresenter: nil)
        pendingContext.state = .presenting
        sut.presentationContext = pendingContext
        sut.cancelStoreKitRequest(for: ad)
        XCTAssertNil(sut.presentationContext, "a presentation not accepted yet is cancelled at once")
    }

    // MARK: - Helpers

    private static let productParameters: [String: Any] = [SKStoreProductParameterITunesItemIdentifier: 1_506_188_465]

    private func makeAd() throws -> HyBidAd {
        try XCTUnwrap(HyBidAd(data: HyBidAdModel(), withZoneID: "test-zone"))
    }

    private func request(ad: HyBidAd, isAutoStoreKitView: Bool) {
        sut.presentStoreKitView(productParameters: Self.productParameters, adFormat: AdFormat.FULLSCREEN, isAutoStoreKitView: isAutoStoreKitView, ad: ad)
        drainMainQueue()
    }

    // A request whose page is on screen
    private func presentedContext() throws -> HyBidStoreProductPresentationContext {
        request(ad: try makeAd(), isAutoStoreKitView: false)
        let context = try XCTUnwrap(sut.presentationContext)
        complete(try XCTUnwrap(loader.loads.last))
        sut.presentationContext = context
        context.state = .presented
        interruptionSpy.reset()
        return context
    }

    private func complete(_ load: ProductLoaderSpy.Load, succeeded: Bool = true) {
        complete(load, with: succeeded ? HyBidStoreProductLegacyLoadingContext(parameters: load.parameters) : nil)
    }

    private func complete(_ load: ProductLoaderSpy.Load, with loadingContext: HyBidStoreProductLoadingContext?) {
        load.completion(loadingContext, nil)
        drainMainQueue()
    }

    // Two hops: a request block and the present block it schedules both run
    private func drainMainQueue() {
        let drained = expectation(description: "main queue drained")
        DispatchQueue.main.async { DispatchQueue.main.async { drained.fulfill() } }
        wait(for: [drained], timeout: 30)
    }
}

// MARK: - Test Doubles

private final class ProductLoaderSpy {
    struct Load {
        let viewController: SKStoreProductViewController
        let parameters: [String: Any]
        let ad: HyBidAd
        let completion: (HyBidStoreProductLoadingContext?, Error?) -> Void
    }

    var loads: [Load] = []
    var cancelledPages: [SKStoreProductViewController] = []
}

private final class InterruptionDelegateSpy: NSObject, HyBidInterruptionDelegate {
    private(set) var willShowCount = 0
    private(set) var didFinishCount = 0
    private(set) var adHasFocusCount = 0

    func adHasFocus() {
        adHasFocusCount += 1
    }

    func productViewControllerWillShow() {
        willShowCount += 1
    }

    func productViewControllerDidFinish() {
        didFinishCount += 1
    }

    func reset() {
        willShowCount = 0
        didFinishCount = 0
        adHasFocusCount = 0
    }
}

// A presenter the app can dismiss while the page is on top of it
// A presenter shown over a screen of the app
private final class StackedPresentationSpyViewController: PresentationSpyViewController {
    var screenUnderIt: UIViewController?
    override var presentingViewController: UIViewController? { screenUnderIt }
}

private final class DismissiblePresentationSpyViewController: PresentationSpyViewController {
    var isDismissedByApp = false
    override var isBeingDismissed: Bool { isDismissedByApp }
}

// A page UIKit accepted to present
private class AcceptedPageMock: SKStoreProductViewController {
    override var presentingViewController: UIViewController? { UIViewController() }
}

// Any page that was not loaded via the legacy API, like an AdAttributionKit page, whose context needs a signed impression.
private struct NonLegacyLoadingContext: HyBidStoreProductLoadingContext {
    let parameters: [String: Any]
}
