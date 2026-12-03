//
// HyBid SDK License
//
// https://github.com/pubnative/pubnative-hybid-ios-sdk/blob/main/LICENSE
//

import StoreKit

// One StoreKit request of an ad: its own page, what the page was loaded with, and how far the presentation got.
final class HyBidStoreProductPresentationContext {

    enum State {
        case loading
        case presenting
        case presented
    }

    let ad: HyBidAd
    let adFormat: String
    let isAutoStoreKitView: Bool
    weak var preferredPresenter: UIViewController?
    weak var presenter: UIViewController?
    let viewController: SKStoreProductViewController
    var loadingContext: HyBidStoreProductLoadingContext?
    var state: State = .loading
    var cancelLoading: (() -> Void)?

    // The present is queued but UIKit hasn't accepted it yet
    var isPendingPresentation: Bool {
        state == .presenting && viewController.presentingViewController == nil
    }

    init(ad: HyBidAd,
         adFormat: String,
         isAutoStoreKitView: Bool,
         preferredPresenter: UIViewController?,
         viewController: SKStoreProductViewController = SKStoreProductViewController()) {
        self.ad = ad
        self.adFormat = adFormat
        self.isAutoStoreKitView = isAutoStoreKitView
        self.preferredPresenter = preferredPresenter
        self.viewController = viewController
    }
}
