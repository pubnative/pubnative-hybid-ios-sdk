//
// HyBid SDK License
//
// https://github.com/pubnative/pubnative-hybid-ios-sdk/blob/main/LICENSE
//

import StoreKit

private struct HyBidStoreProductHelper {
    static let transitionDuration = 0.5
}

private let STOREKIT_DELAY_MAXIMUM_VALUE = 35
private let STOREKIT_DELAY_MINIMUM_VALUE = 0
private let STOREKIT_DELAY_DEFAULT_VALUE = 2

private let clickWhileBusyReason = "Suppressing an attempt to manual/auto click when task is not finished yet"

// The simulator can't load product pages, so there a failed load still presents the page (OMI-2357)
#if targetEnvironment(simulator)
private let presentsPageOnLoadFailure = true
#else
private let presentsPageOnLoadFailure = false
#endif

// One StoreKit request is current at a time. A request from another ad replaces one that is still loading, any other request is dropped.
@objc
public class HyBidSKAdNetworkViewController: NSObject {
    
    @objc public static let shared = HyBidSKAdNetworkViewController()
    
    public var isStoreKitViewPresented: Bool {
        presentationContext?.state == .presented
    }
    
    var presentationContext: HyBidStoreProductPresentationContext?
    var skStoreProductViewController: SKStoreProductViewController? { presentationContext?.viewController }
    
    @objc public var avoidAutoStoreKitPresentationAfterReplay = false
    var topViewControllerProvider: () -> UIViewController? = { UIApplication.shared.topViewController }
    typealias ProductLoader = (HyBidStoreProductPresentationContext, [String: Any], @escaping (HyBidStoreProductLoadingContext?, Error?) -> Void) -> Void
    // Replaces the product loading in tests
    var productLoader: ProductLoader?
    var reportEvent: (HyBidReportingEvent) -> Void = { HyBid.reportingManager().reportEvent(for: $0) }
    
    @objc public func presentStoreKitView(productParameters: Dictionary<String,Any>, adFormat: String,
                                          isAutoStoreKitView: Bool, ad:HyBidAd, rootViewController: UIViewController) {
        self.presentStoreKitView(productParameters: productParameters, adFormat: adFormat, isAutoStoreKitView: isAutoStoreKitView, ad: ad, preferredPresenter: rootViewController)
    }
    
    @objc public func presentStoreKitView(productParameters: Dictionary<String,Any>, adFormat: String,
                                          isAutoStoreKitView: Bool, ad:HyBidAd) {
        self.presentStoreKitView(productParameters: productParameters, adFormat: adFormat, isAutoStoreKitView: isAutoStoreKitView, ad: ad, preferredPresenter: nil)
    }
    
    private func presentStoreKitView(productParameters: Dictionary<String,Any>, adFormat: String,
                                     isAutoStoreKitView: Bool, ad:HyBidAd, preferredPresenter: UIViewController?) {
        guard !productParameters.isEmpty else { return }
        
        DispatchQueue.main.async {
            if let current = self.presentationContext {
                switch current.state {
                case .presenting, .presented:
                    return self.drop(reason: clickWhileBusyReason,
                                     ad: ad, adFormat: adFormat, isAutoStoreKitView: isAutoStoreKitView)
                case .loading where current.ad === ad:
                    return self.drop(reason: "Suppressing an attempt to manual/auto click while the StoreKit page of this ad is loading",
                                     ad: ad, adFormat: adFormat, isAutoStoreKitView: isAutoStoreKitView)
                case .loading:
                    self.clear(current, reason: "StoreKit page loading is replaced by a request from another ad", givesFocusBack: false)
                }
            }
            
            let context = HyBidStoreProductPresentationContext(ad: ad, adFormat: adFormat, isAutoStoreKitView: isAutoStoreKitView, preferredPresenter: preferredPresenter)
            context.viewController.delegate = self
            self.presentationContext = context
            HyBidInterruptionHandler.shared.productViewControllerWillShow()
            
            let loadProduct = self.productLoader ?? self.loadProduct(for:parameters:completion:)
            loadProduct(context, productParameters) { loadingContext, error in
                guard self.presentationContext === context else {
                    HyBidLogger.infoLog(fromClass: String(describing: HyBidSKAdNetworkViewController.self), fromMethod: #function, withMessage: "Ignoring a loaded StoreKit page whose request is no longer current")
                    return
                }
                guard let loadingContext else {
                    return self.handleLoadingFailure(of: context, error: error)
                }
                context.loadingContext = loadingContext
                self.presentStoreKitViewOnTopViewController(context)
            }
        }
    }
    
    func loadProduct(for context: HyBidStoreProductPresentationContext, parameters: [String: Any], completion: @escaping (HyBidStoreProductLoadingContext?, Error?) -> Void) {
        let viewController = context.viewController
        if #available(iOS 13.0, *) {
            let ad = context.ad
            let adFormat = context.adFormat
            let isAutoStoreKitView = context.isAutoStoreKitView
            let task = Task {
                let result: (context: HyBidStoreProductLoadingContext?, error: Error?)
                do {
                    result = (try await HyBidStoreProductLoader.loadProduct(in: viewController, parameters: parameters, ad: ad, adFormat: adFormat, isAutoStoreKitView: isAutoStoreKitView), nil)
                } catch {
                    result = (nil, error)
                }
                let loadingContext = result.context ?? (presentsPageOnLoadFailure ? HyBidStoreProductLegacyLoadingContext(parameters: parameters) : nil)
                await MainActor.run { completion(loadingContext, result.error) }
            }
            context.cancelLoading = { task.cancel() }
        } else {
            let loadingContext = HyBidStoreProductLegacyLoadingContext(parameters: parameters)
            let completeOnMain: (Bool, Error?) -> Void = { success, error in
                DispatchQueue.main.async { completion(success || presentsPageOnLoadFailure ? loadingContext : nil, error) }
            }
            DispatchQueue.global().async {
                HyBidStoreProductLoader.loadViaLegacy(in: viewController, with: loadingContext, completion: completeOnMain)
            }
        }
    }
    
    func presentStoreKitViewOnTopViewController(_ context: HyBidStoreProductPresentationContext) {
        guard presentationContext === context else {
            return HyBidLogger.infoLog(fromClass: String(describing: HyBidSKAdNetworkViewController.self), fromMethod: #function, withMessage: "Ignoring a StoreKit request that is no longer current")
        }
        guard context.state == .loading else {
            return drop(reason: clickWhileBusyReason,
                        ad: context.ad, adFormat: context.adFormat, isAutoStoreKitView: context.isAutoStoreKitView)
        }
        
        if self.avoidAutoStoreKitPresentationAfterReplay && context.isAutoStoreKitView {
            self.avoidAutoStoreKitPresentationAfterReplay = false
            return clear(context, reason: "Suppressing an attempt to auto click after ad replay")
        }
        
        let livePresenter = context.preferredPresenter?.nearestAttachedViewController
        guard let presenter = livePresenter ?? self.topViewControllerProvider() else {
            return clear(context, reason: "Skipping StoreKit presentation because there is no presenter",
                         reportedAs: EventType.STOREKIT_PRESENTATION_ERROR)
        }

        context.state = .presenting
        HyBidInterruptionHandler.shared.productViewControllerIsReadyToShow()
        
        DispatchQueue.main.async { self.present(context, on: presenter) }
    }

    private func present(_ context: HyBidStoreProductPresentationContext, on presenter: UIViewController) {
        guard presentationContext === context else { return }
        // UIKit defers a present made during a transition of the presenter or its container, so present once it ends
        if let transitionCoordinator = presenter.transitionCoordinator,
           transitionCoordinator.animate(alongsideTransition: nil, completion: { _ in self.present(context, on: presenter) }) {
            return
        }
        guard Self.isAvailableToPresent(presenter) else {
            return clear(context, reason: "Skipping StoreKit presentation because the presenter is busy with another screen",
                         reportedAs: EventType.STOREKIT_PRESENTATION_ERROR)
        }
        context.presenter = presenter
        presenter.present(context.viewController, animated: true) {
            self.storeProductPageDidShow(context)
        }
        // UIKit never calls the completion of a refused present. Outside a transition it sets presentingViewController
        // before present() returns only when it accepts, so the check must stay right here
        if context.viewController.presentingViewController == nil {
            clear(context, reason: "StoreKit presentation was refused by UIKit", reportedAs: EventType.STOREKIT_PRESENTATION_ERROR)
        }
    }

    // A page shown after its request was cleared becomes current again
    private func storeProductPageDidShow(_ context: HyBidStoreProductPresentationContext) {
        if presentationContext !== context {
            if let presentationContext {
                clear(presentationContext, reason: "StoreKit page loading is replaced by a page shown on screen", givesFocusBack: false)
            }
            HyBidLogger.infoLog(fromClass: String(describing: HyBidSKAdNetworkViewController.self), fromMethod: #function, withMessage: "StoreKit page is shown after its request was cleared, tracking it again")
            presentationContext = context
            HyBidInterruptionHandler.shared.productViewControllerWillShow()
        }
        context.state = .presented
        HyBidInterruptionHandler.shared.productViewControllerDidShow(
            isAutoStoreKitView: context.isAutoStoreKitView, adFormat: context.adFormat
        )
    }

    private static func isAvailableToPresent(_ presenter: UIViewController) -> Bool {
        presenter.presentedViewController == nil
            && !presenter.isBeingPresented
            && !presenter.isBeingDismissed
    }

    private func handleLoadingFailure(of context: HyBidStoreProductPresentationContext, error: Error?) {
        HyBidLogger.errorLog(fromClass: String(describing: HyBidSKAdNetworkViewController.self), fromMethod: #function, withMessage: "Loading the ad failed, try to load another ad or retry the current ad.")
        let reason = error.map { error in
            let nsError = error as NSError
            return "StoreKit page loading failed: \(nsError.domain) \(nsError.code) (\(nsError.localizedDescription))"
        } ?? "StoreKit page loading failed"
        clear(context, reason: reason, reportedAs: EventType.STOREKIT_LOAD_ERROR)
        guard let error else { return }
        HyBidInterruptionHandler.shared.productViewControllerDidFail(error: error)
    }
    
    private func drop(reason: String, ad: HyBidAd, adFormat: String, isAutoStoreKitView: Bool) {
        HyBidLogger.infoLog(fromClass: String(describing: HyBidSKAdNetworkViewController.self), fromMethod: #function, withMessage: reason)
        report(EventType.STOREKIT_CLICK_SUPPRESSED, reason: reason, ad: ad, adFormat: adFormat, isAutoStoreKitView: isAutoStoreKitView)
    }
    
    // eventType: what to report when the request ends without its page on screen because of a failure
    // givesFocusBack: false when the ad closes or another request takes over, so the overlay isn't shown again over them
    private func clear(_ context: HyBidStoreProductPresentationContext, reason: String, reportedAs eventType: String? = nil, givesFocusBack: Bool = true) {
        guard presentationContext === context else { return }
        HyBidLogger.infoLog(fromClass: String(describing: HyBidSKAdNetworkViewController.self), fromMethod: #function, withMessage: reason)
        presentationContext = nil
        context.cancelLoading?()
        if context.state != .presented && givesFocusBack {
            HyBidInterruptionHandler.shared.productViewControllerDidNotShow()
        }
        if let eventType {
            report(eventType, reason: reason, ad: context.ad, adFormat: context.adFormat, isAutoStoreKitView: context.isAutoStoreKitView)
        }
    }
    
    // For clicks the caller drops before they reach StoreKit, like a click on the MRAID end card while StoreKit is on screen
    @objc public func reportSuppressedClick(adFormat: String, isAutoStoreKitView: Bool, ad: HyBidAd?) {
        report(EventType.STOREKIT_CLICK_SUPPRESSED, reason: clickWhileBusyReason,
               ad: ad, adFormat: adFormat, isAutoStoreKitView: isAutoStoreKitView)
    }
    
    private func report(_ eventType: String, reason: String, ad: HyBidAd?, adFormat: String, isAutoStoreKitView: Bool) {
        guard HyBidSDKConfig.sharedConfig.reporting else { return }
        var properties: [ReportingKey: Any] = HyBid.reportingManager().addCommonProperties(forAd: ad, withRequest: nil)
        properties[Common.AD_FORMAT] = adFormat
        properties[Common.IS_AUTO_STOREKIT] = isAutoStoreKitView
        reportEvent(HyBidReportingEvent(with: eventType, errorMessage: reason, properties: properties))
    }
    
    // Only the first finish of the current page clears and notifies
    func storeProductPageDidFinish(_ viewController: SKStoreProductViewController) {
        guard let presentationContext, presentationContext.viewController === viewController else { return }
        // The screen that showed the page leaves with it when the app dismisses the ad, so the overlay must not come back over the app (VMI-1930).
        // The full-screen VAST player is a child of the screen being dismissed, so its parents count too, and so do the screens under it
        let isPresenterLeaving = presentationContext.presenter.map(Self.isLeavingScreen) ?? false
        clear(presentationContext, reason: "StoreKit page finished")
        HyBidInterruptionHandler.shared.productViewControllerDidFinish(givesOverlayFocusBack: !isPresenterLeaving)
    }
    
    // A screen leaves when it, a parent or a screen it was presented over is being dismissed
    private static func isLeavingScreen(_ viewController: UIViewController) -> Bool {
        var current: UIViewController? = viewController
        while let screen = current {
            if screen.isBeingDismissed { return true }
            current = screen.parent ?? screen.presentingViewController
        }
        return false
    }

    @objc public func isSKProductViewControllerPresented() -> Bool {
        return self.isStoreKitViewPresented
    }

    @available(*, deprecated, message: "Use cancelStoreKitRequest(for:) when the ad closes")
    @objc public func resetStoreKitPresentationState() {
        guard let presentationContext, presentationContext.isPendingPresentation else { return }
        clear(presentationContext, reason: "StoreKit presentation state reset", givesFocusBack: false)
    }
    
    // Cancels now, before a queued present, and again on the main queue for a request made right before the close
    @objc(cancelStoreKitRequestForAd:)
    public func cancelStoreKitRequest(for ad: HyBidAd?) {
        guard let ad else { return }
        cancelRequest(of: ad)
        DispatchQueue.main.async { self.cancelRequest(of: ad) }
    }
    
    private func cancelRequest(of ad: HyBidAd) {
        guard let presentationContext,
              presentationContext.ad === ad,
              presentationContext.state == .loading || presentationContext.isPendingPresentation else {
            return
        }
        clear(presentationContext, reason: "StoreKit page loading is cancelled because the ad was closed", givesFocusBack: false)
    }
    
    // OMI-2219 workaround: since iOS 17.2 a quick re-present during dismissal can leave a transparent page, a reload on touch recovers it.
    // Not needed since iOS 26: no transparent pages without the reload on iOS 26.6 and 27 devices.
    var isTouchReloadNeededOnThisOS: () -> Bool = {
        guard #available(iOS 17.2, *) else {
            return false
        }
        guard #unavailable(iOS 26.0) else {
            return false
        }
        return true
    }

    func shouldReloadStoreProductOnTouch(in viewController: SKStoreProductViewController) -> Bool {
        guard viewController === skStoreProductViewController else {
            logTouchReload("HyBid touch reload skipped: the page was not presented by HyBid")
            return false
        }
        guard isTouchReloadNeededOnThisOS() else {
            logTouchReload("HyBid touch reload skipped: not needed on iOS \(UIDevice.current.systemVersion)")
            return false
        }
        return true
    }

    func handleTouch(in viewController: SKStoreProductViewController) {
        guard shouldReloadStoreProductOnTouch(in: viewController) else {
            return
        }
        guard let loadingContext = presentationContext?.loadingContext else {
            logTouchReload("HyBid touch reload skipped: no product parameters")
            return
        }
        // Skipped: a legacy reload would replace the AAK lookup, so AAK pages get no OMI-2219 recovery.
        guard loadingContext is HyBidStoreProductLegacyLoadingContext else {
            logTouchReload("HyBid touch reload skipped: the page was loaded with AdAttributionKit")
            return
        }
        viewController.loadProduct(withParameters: loadingContext.parameters, completionBlock: nil)
        let itunesItem = loadingContext.parameters[SKStoreProductParameterITunesItemIdentifier].map { "\($0)" } ?? "unknown"
        logTouchReload("HyBid touch reload: reloaded the SKAN page for itunesitem \(itunesItem)")
    }

    nonisolated(unsafe) static var touchReloadLog: (String) -> Void = { message in
        guard HyBidLogger.logLevel.rawValue >= HyBidLogLevelDebug.rawValue else {
            return
        }
        NSLog("%@", message)
    }

    private func logTouchReload(_ message: String) {
        Self.touchReloadLog(message)
    }
}

// MARK: - Helpers
extension HyBidSKAdNetworkViewController {
    
    @objc(isAutoStorekitEnabledForAd:)
    static public func isAutoStorekitEnabledForAd(ad: HyBidAd) -> Bool {
        
        guard ad.sdkAutoStorekitEnabled != nil, ad.sdkAutoStorekitEnabled.intValue >= 0, ad.sdkAutoStorekitEnabled.boolValue else {
            return HyBidConstants.sdkAutoStorekitEnabled
        }
        
        return true;
    }
    
    @objc static public func getStorekitAutoCloseDelay(ad: HyBidAd) -> Int {
        
        guard let sdkAutoStorekitDelay = ad.sdkAutoStorekitDelay else { return STOREKIT_DELAY_DEFAULT_VALUE }
        let autoStoreKitDelay = sdkAutoStorekitDelay.intValue
        guard autoStoreKitDelay >= 0 && sdkAutoStorekitDelay.stringValue.isNumber else { return STOREKIT_DELAY_DEFAULT_VALUE }
        
        guard (STOREKIT_DELAY_MINIMUM_VALUE...STOREKIT_DELAY_MAXIMUM_VALUE).contains(autoStoreKitDelay) else {
            return autoStoreKitDelay < STOREKIT_DELAY_MINIMUM_VALUE ? STOREKIT_DELAY_MINIMUM_VALUE : STOREKIT_DELAY_MAXIMUM_VALUE
        }
        
        return autoStoreKitDelay
    }
}

fileprivate extension UIViewController {

    var isAttachedToPresentationHierarchy: Bool {
        guard let window = viewIfLoaded?.window else { return false }
        return sequence(first: self, next: \.parent)
            .contains { $0 === window.rootViewController || $0.presentingViewController != nil }
    }

    // A VC whose view was added with addSubview and no containment (the inline banner VAST player) is detached,
    // so walk up its view's responder chain to the VC that hosts it. The full-screen VAST player is a child of
    // its host, so it is attached and used as is.
    var nearestAttachedViewController: UIViewController? {
        if isAttachedToPresentationHierarchy { return self }
        guard let superview = viewIfLoaded?.superview else { return nil }
        return sequence(first: superview as UIResponder, next: \.next)
            .lazy
            .compactMap { $0 as? UIViewController }
            .first { $0.isAttachedToPresentationHierarchy }
    }
}

extension HyBidSKAdNetworkViewController: SKStoreProductViewControllerDelegate {
    
    public func productViewControllerDidFinish(_ viewController: SKStoreProductViewController) {
        storeProductPageDidFinish(viewController)
    }
}

extension SKStoreProductViewController {

    private var storeKitController: HyBidSKAdNetworkViewController? {
        delegate as? HyBidSKAdNetworkViewController
    }

    open override func dismiss(animated flag: Bool, completion: (() -> Void)? = nil) {
        super.dismiss(animated: flag, completion: completion)
        guard storeKitController != nil else { return }
        
        let transitionDuration = self.transitionCoordinator?.transitionDuration ?? HyBidStoreProductHelper.transitionDuration
        let hadPresentedViewController = self.presentedViewController != nil

        DispatchQueue.main.asyncAfter(deadline: .now() + transitionDuration, execute: { [weak self] in
            guard let self, hadPresentedViewController, self.presentedViewController == nil else { return }
            self.storeKitController?.storeProductPageDidFinish(self)
        })
    }
    
    open override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        storeKitController?.storeProductPageDidFinish(self)
    }
    
    open override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        super.touchesBegan(touches, with: event)
        guard let storeKitController else {
            HyBidSKAdNetworkViewController.touchReloadLog("HyBid touch reload skipped: the page was not presented by HyBid")
            return
        }
        storeKitController.handleTouch(in: self)
    }
}
