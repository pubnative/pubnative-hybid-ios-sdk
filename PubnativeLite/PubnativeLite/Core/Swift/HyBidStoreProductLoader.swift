//
// HyBid SDK License
//
// https://github.com/pubnative/pubnative-hybid-ios-sdk/blob/main/LICENSE
//

import AdAttributionKit
import StoreKit

enum HyBidStoreProductLoader {

    @available(iOS 13.0, *)
    static func loadProduct(in viewController: SKStoreProductViewController,
                            parameters: [String: Any],
                            ad: HyBidAd,
                            adFormat: String,
                            isAutoStoreKitView: Bool) async throws -> HyBidStoreProductLoadingContext? {
        if #available(iOS 17.4, *) {
            let adType: HyBidAdAttributionAdType = isAutoStoreKitView ? .autoStoreKitView : .storeKitView
            try Task.checkCancellation()
            if let context = await aakContext(with: parameters, ad: ad, adFormat: adFormat, adType: adType) {
                try Task.checkCancellation()
                try await loadViaAAK(in: viewController, with: context)
                return context
            }
            else if !canLoadViaAAK(parameters: parameters) {
                reportBinaryProductParametersFallbackToLegacy(adType: adType)
            }
            // fallback to legacy
        }
        try Task.checkCancellation()
        let context = HyBidStoreProductLegacyLoadingContext(parameters: parameters)
        return try await loadViaLegacy(in: viewController, with: context) ? context : nil
    }

    // MARK: - Contexts
    
    @available(iOS 17.4, *)
    static func aakContext(with parameters: [String: Any],
                           ad: HyBidAd,
                           adFormat: String,
                           adType: HyBidAdAttributionAdType) async -> HyBidStoreProductAAKLoadingContext? {
        guard canLoadViaAAK(parameters: parameters) else {
            return nil
        }
        guard let impression = await HyBidAdAttributionManager.getAppImpression(ad: ad, adFormat: adFormat, aakAdType: adType) else {
            return nil
        }
        var reengagementURL: URL?
        if #available(iOS 18.0, *) {
            reengagementURL = await HyBidAdAttributionManager.getReengagementURL(ad: ad)
        }
        return HyBidStoreProductAAKLoadingContext(parameters: parameters, impression: impression, reengagementURL: reengagementURL)
    }

    static func canLoadViaAAK(parameters: [String: Any]) -> Bool {
        !containsData(parameters)
    }

    private static func containsData(_ value: Any) -> Bool {
        if value is Data { return true }
        if let array = value as? [Any] {
            return array.contains(where: containsData)
        }
        if let dictionary = value as? [AnyHashable: Any] {
            return dictionary.values.contains(where: containsData)
        }
        return false
    }
    
    private static func reportBinaryProductParametersFallbackToLegacy(adType: HyBidAdAttributionAdType) {
        let message = "Falling back to legacy StoreKit loading because AdAttributionKit does not support binary product parameters."
        HyBidLogger.warningLog(fromClass: String(describing: HyBidStoreProductLoader.self), fromMethod: #function, withMessage: message)
        guard HyBidSDKConfig.sharedConfig.reporting else {
            return
        }
        let eventType = EventType.AD_ATTRIBUTION_KIT_APP_IMPRESSION_ERROR.replacingOccurrences(of: EventType.AD_ATTRIBUTION_KIT_AD_TYPE_MACRO, with: adType.rawValue)
        HyBid.reportingManager().reportEvent(for: HyBidReportingEvent(with: eventType, errorMessage: message))
    }

    // MARK: - Loading

    @available(iOS 17.4, *)
    static func loadViaAAK(in viewController: SKStoreProductViewController, with context: HyBidStoreProductAAKLoadingContext) async throws {
        if #available(iOS 18.0, *), let reengagementURL = context.reengagementURL {
            try await viewController.loadProduct(parameters: context.parameters, impression: context.impression, reengagementURL: reengagementURL)
        } else {
            try await viewController.loadProduct(parameters: context.parameters, impression: context.impression)
        }
    }
    
    @available(iOS 13.0, *)
    static func loadViaLegacy(in viewController: SKStoreProductViewController, with context: HyBidStoreProductLegacyLoadingContext) async throws -> Bool {
        try await withCheckedThrowingContinuation { continuation in
            // A second resume crashes, so a repeated StoreKit completion is ignored
            let lock = NSLock()
            var isResumed = false
            loadViaLegacy(in: viewController, with: context) { success, error in
                lock.lock()
                defer { lock.unlock() }
                guard !isResumed else { return }
                isResumed = true
                if !success, let error {
                    continuation.resume(throwing: error)
                } else {
                    continuation.resume(returning: success)
                }
            }
        }
    }
    
    static func loadViaLegacy(in viewController: SKStoreProductViewController,
                              with context: HyBidStoreProductLegacyLoadingContext,
                              completion: @escaping (Bool, Error?) -> Void) {
        viewController.loadProduct(withParameters: context.parameters, completionBlock: completion)
    }
}
