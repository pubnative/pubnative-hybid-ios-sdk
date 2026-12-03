//
// HyBid SDK License
//
// https://github.com/pubnative/pubnative-hybid-ios-sdk/blob/main/LICENSE
//

import AdAttributionKit

protocol HyBidStoreProductLoadingContext {
    var parameters: [String: Any] { get }
}

// MARK: - Legacy (SKAdNetwork)

struct HyBidStoreProductLegacyLoadingContext: HyBidStoreProductLoadingContext {
    let parameters: [String: Any]
}

// MARK: - AdAttributionKit

@available(iOS 17.4, *)
struct HyBidStoreProductAAKLoadingContext: HyBidStoreProductLoadingContext {
    let parameters: [String: Any]
    let impression: AppImpression
    let reengagementURL: URL?
}
