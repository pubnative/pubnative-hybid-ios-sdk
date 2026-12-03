//
// HyBid SDK License
//
// https://github.com/pubnative/pubnative-hybid-ios-sdk/blob/main/LICENSE
//

import Foundation

@objc public enum HyBidAdContext: Int {
    case vastPlayer
    case endcard
    case mraidView
    case nativeAd
}

@objc
public class HyBidInterruptionHandler: NSObject {

    @objc public static let shared = HyBidInterruptionHandler()

    // MARK: - Context-specific delegates (all weak)
    private weak var vastPlayerDelegate: HyBidInterruptionDelegate?
    private weak var endCardDelegate: HyBidInterruptionDelegate?
    private weak var mraidViewDelegate: HyBidInterruptionDelegate?
    private weak var nativeAdDelegate: HyBidInterruptionDelegate?

    @objc public weak var overlappingElementDelegate: HyBidInterruptionDelegate?
    @objc public weak var feedbackViewDelegate: HyBidAdFeedbackViewDelegate?

    private var interruptions = [HyBidInterruption]()
    private var activeContextStack: [HyBidAdContext] = []

    public override convenience init() {
        // The state can only be read on main. Off main (publisher code calling `shared` first) the app is taken as active.
        self.init(applicationState: Thread.isMainThread ? UIApplication.shared.applicationState : .active)
    }

    /// `applicationState` is the app state when the handler is created.
    init(applicationState: UIApplication.State) {
        super.init()
        addObservers()
        // The handler is created on first use, which can come after willResignActive. Only didBecomeActive is still to
        // come then, so it has to find the app interruption, or an ad paused meanwhile never gets its focus back.
        recordAppLifeCycleInterruptionIfNotActive(applicationState)
    }

    private func recordAppLifeCycleInterruptionIfNotActive(_ applicationState: UIApplication.State) {
        guard applicationState != .active else { return }
        interruptions.append(HyBidInterruption(type: .appLifeCycle))
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    // MARK: - Unified API

    /// Assigns the delegate for `context` and pushes it on the active stack.
    @objc public func activateContext(_ context: HyBidAdContext, with delegate: HyBidInterruptionDelegate) {
        setWeakDelegate(delegate, for: context)
        activeContextStack.append(context)
    }

    /// Removes the context from the stack.
    @objc public func deactivateContext(_ context: HyBidAdContext) {
        if let idx = activeContextStack.lastIndex(of: context) {
            activeContextStack.remove(at: idx)
        }
    }

    // MARK: - Routing

    private func setWeakDelegate(_ delegate: HyBidInterruptionDelegate, for context: HyBidAdContext) {
        switch context {
        case .vastPlayer: vastPlayerDelegate = delegate
        case .endcard:    endCardDelegate = delegate
        case .mraidView:  mraidViewDelegate = delegate
        case .nativeAd:   nativeAdDelegate = delegate
        }
    }

    @objc public func activeDelegate() -> HyBidInterruptionDelegate? {
        guard let top = activeContextStack.last else { return nil }
        switch top {
        case .vastPlayer: return vastPlayerDelegate
        case .endcard:    return endCardDelegate
        case .mraidView:  return mraidViewDelegate
        case .nativeAd:   return nativeAdDelegate
        }
    }

    private func notifyNoFocus() {
        activeDelegate()?.adHasNoFocus?()
        overlappingElementDelegate?.adHasNoFocus?()
    }

    private func notifyFocusIfNeeded(toOverlay: Bool = true) {
        guard interruptions.isEmpty else { return }
        activeDelegate()?.adHasFocus?()
        if toOverlay { overlappingElementDelegate?.adHasFocus?() }
    }

    // MARK: - Observers

    private func addObservers() {
        NotificationCenter.default.addObserver(self, selector: #selector(willResignActive),
                                               name: UIApplication.willResignActiveNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(willEnterForeground),
                                               name: UIApplication.willEnterForegroundNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(didBecomeActive),
                                               name: UIApplication.didBecomeActiveNotification, object: nil)
    }

    // MARK: - Interruption bookkeeping

    private func setAdInterruption(adFormat: String, interruptionType: HyBidInterruptionType) {
        interruptions.append(HyBidInterruption(adFormat: adFormat, type: interruptionType))
        notifyNoFocus()
    }

    private func setAdInterruption(interruptionType: HyBidInterruptionType) {
        interruptions.append(HyBidInterruption(type: interruptionType))
        notifyNoFocus()
    }

    /// Removes all interruptions of the given type. Notifies focus only when at least one was present (idempotent).
    private func removeAdInterruption(interruptionType: HyBidInterruptionType, notifiesFocus: Bool = true) {
        let hadAny = interruptions.contains { $0.type == interruptionType }
        interruptions.removeAll { $0.type == interruptionType }
        if hadAny && notifiesFocus { notifyFocusIfNeeded() }
    }

    @objc public func hasOnlyAppLifeCycleInterruption() -> Bool {
        return interruptions.count == 1 && interruptions.last?.type == .appLifeCycle
    }

    @objc public func hasAdScreenOnTop() -> Bool {
        return interruptions.contains { $0.type != .appLifeCycle }
    }

}

// MARK: - App screen over a fullscreen ad
// The app can present its own fullscreen screen over the ad (consent, login, in-app message). The ad is still shown,
// so it is an interruption like the App Store page, not a close (VMI-1946)
extension HyBidInterruptionHandler {
    @objc public func appScreenDidCoverAd() {
        setAdInterruption(interruptionType: .appScreenOnTop)
    }
    @objc public func appScreenDidUncoverAd() {
        removeAdInterruption(interruptionType: .appScreenOnTop)
    }
    /// The ad closed while covered, so it never comes back to give the focus to
    @objc public func adDidCloseWhileCoveredByAppScreen() {
        removeAdInterruption(interruptionType: .appScreenOnTop, notifiesFocus: false)
    }
}

// MARK: - Endcard notifier
extension HyBidInterruptionHandler {
    @objc public func endCardWillShow() {
        overlappingElementDelegate?.endCardWillShow?()
    }
    
    @objc public func customEndCardWillShow() {
        overlappingElementDelegate?.customEndCardWillShow?()
    }
}

// MARK: - App life cycle
extension HyBidInterruptionHandler {
    @objc private func willResignActive() {
        setAdInterruption(interruptionType: .appLifeCycle)
    }
    @objc private func didBecomeActive() {
        removeAdInterruption(interruptionType: .appLifeCycle)
    }
    @objc private func willEnterForeground() {
        activeDelegate()?.willEnterForeground?()
        overlappingElementDelegate?.willEnterForeground?()
    }
}

// MARK: - SK / StoreKit passthroughs
extension HyBidInterruptionHandler {
    public func productViewControllerIsReadyToShow() {
        overlappingElementDelegate?.productViewControllerIsReadyToShow?()
    }
    public func productViewControllerWillShow() {
        overlappingElementDelegate?.productViewControllerWillShow?()
    }
    public func productViewControllerDidShow(isAutoStoreKitView: Bool, adFormat: String) {
        setAdInterruption(adFormat: adFormat,
                          interruptionType: isAutoStoreKitView ? .autoStoreKitView : .storeKitView)
        activeDelegate()?.productViewControllerDidShow?()
    }
    public func productViewControllerDidFinish() {
        productViewControllerDidFinish(givesOverlayFocusBack: true)
    }
    func productViewControllerDidFinish(givesOverlayFocusBack: Bool) {
        let hadStoreKit = interruptions.contains { $0.type == .storeKitView || $0.type == .autoStoreKitView }
        if hadStoreKit, let first = interruptions.first(where: { $0.type == .storeKitView || $0.type == .autoStoreKitView }) {
            if HyBidSDKConfig.sharedConfig.reporting {
                let event = HyBidReportingEvent(with: EventType.STOREKIT_PRODUCT_VIEW_DISMISS, adFormat: first.adFormat)
                HyBid.reportingManager().reportEvent(for: event)
            }
        }
        interruptions.removeAll { $0.type == .storeKitView || $0.type == .autoStoreKitView }
        if hadStoreKit { notifyFocusIfNeeded(toOverlay: givesOverlayFocusBack) }
        activeDelegate()?.productViewControllerDidFinish?()
        overlappingElementDelegate?.productViewControllerDidFinish?()
    }
    // The overlay hid on productViewControllerWillShow and no page added an interruption, so give it the focus back here.
    // Other interruptions give it back when they end.
    public func productViewControllerDidNotShow() {
        guard interruptions.isEmpty else { return }
        overlappingElementDelegate?.adHasFocus?()
    }
    @objc public func productViewControllerDidFail(error: Error) {
        activeDelegate()?.productViewControllerDidFail?(error: error)
    }
}

//MARK: - HyBidAdFeedbackViewDelegate
extension HyBidInterruptionHandler: HyBidAdFeedbackViewDelegate {
    public func adFeedbackViewDidLoad() {
        feedbackViewDelegate?.adFeedbackViewDidLoad?()
    }
    @objc public func adFeedbackViewWillShow() {
        activeDelegate()?.feedbackViewWillShow?()
        overlappingElementDelegate?.feedbackViewWillShow?()
    }
    @objc public func adFeedbackViewDidShow() {
        setAdInterruption(interruptionType: .feedbackView)
    }
    public func adFeedbackViewDidFailWithError(_ error: any Error) {
        // Normally fail comes before show and this is a no-op, but `mraid.unload()` from the feedback page reports a
        // failure while the view is shown. It will not close cleanly after that, so balance the `.feedbackView` entry.
        removeAdInterruption(interruptionType: .feedbackView)
        feedbackViewDelegate?.adFeedbackViewDidFailWithError?(error as NSError)
    }
    public func adFeedbackViewDidDismiss() {
        removeAdInterruption(interruptionType: .feedbackView)
        activeDelegate()?.feedbackViewDidDismiss?()
    }
}

// MARK: - Internal browser
extension HyBidInterruptionHandler: HyBidInternalWebBrowserDelegate {
    public func internalWebBrowserDidShow() {
        setAdInterruption(interruptionType: .internalBrowser)
        activeDelegate()?.internalWebBrowserDidShow?()
    }
    public func internalWebBrowserDidDismiss() {
        removeAdInterruption(interruptionType: .internalBrowser)
    }
}

