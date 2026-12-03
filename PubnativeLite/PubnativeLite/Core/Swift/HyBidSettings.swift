// 
// HyBid SDK License
//
// https://github.com/pubnative/pubnative-hybid-ios-sdk/blob/main/LICENSE
//

import Foundation
import AVFoundation
import AppTrackingTransparency
import AdSupport
import CoreLocation
import CoreBluetooth
import CoreTelephony
import Network
import SystemConfiguration
import AdSupport

@objc
public class HyBidSettings: NSObject, CLLocationManagerDelegate {
    
    @objc public static let sharedInstance = HyBidSettings()
    private var locationManager: CLLocationManager?
    
    override init(){
        super.init()
    }
    
    // Starting SDK version 2.15.1 we support multiple fidelities
    @objc public var supportMultipleFidelities: Bool = true

    // COMMON PARAMETERS
    @objc public var advertisingId: String? {
        var result: String?
        if !HyBidConsentConfig.sharedConfig.coppa && (NSClassFromString("ASIdentifierManager") != nil) {
            if #available(iOS 14, *) {
                if #available(iOS 14.5, *) {
                    if ATTrackingManager.trackingAuthorizationStatus == .authorized {
                        result = ASIdentifierManager.shared().advertisingIdentifier.uuidString
                    }
                } else {
                    if ATTrackingManager.trackingAuthorizationStatus == .authorized
                        || ATTrackingManager.trackingAuthorizationStatus == .notDetermined {
                        result = ASIdentifierManager.shared().advertisingIdentifier.uuidString
                    }
                }
            } else {
                if ASIdentifierManager.shared().isAdvertisingTrackingEnabled {
                    result = ASIdentifierManager.shared().advertisingIdentifier.uuidString
                }
            }
        }
        return result
    }
    
    @objc public var os: String {
        let currentDevice = UIDevice.current
        return currentDevice.systemName
    }
    
    @objc public var osVersion: String {
        let currentDevice = UIDevice.current
        return currentDevice.systemVersion
    }
    
    @objc public var deviceModel: String {
        let currentDevice = UIDevice.current
        return currentDevice.model
    }
    
    @objc public var deviceModelIdentifier: String {
        return UIDevice.hardwareIdentifier
    }
    
    @objc public var deviceMake: String {
        return "Apple"
    }
    
    @objc public var deviceType: String {
        switch UIDevice.current.userInterfaceIdiom {
        case .phone:
            return "4"
        case .pad:
            return "5"
        case .tv:
            return "3"
        case .carPlay:
            return "-1"
        case .unspecified:
            return "-1"
        case .mac:
            return "2"
        case .vision:
            return "-1"
        @unknown default:
            return "-1"
        }
    }
    
    @objc public var screenHeightInPixelss: String {
        let scale = UIScreen.main.scale
        let screenHeightInPoints = UIScreen.main.bounds.height
        let screenHeightInPixels = screenHeightInPoints * scale
        return String(Int(screenHeightInPixels))
    }
    
    @objc public var screenWidthInPixels: String {
        let scale = UIScreen.main.scale
        let screenWidth = UIScreen.main.bounds.size.width
        let screenWidthInPixels = screenWidth * scale
        return String(Int(screenWidthInPixels))
    }
    
    @objc public var pxRatio: String {
        let pixelRatio = UIScreen.main.scale
        return String(format: "%.3f", pixelRatio)
    }

    @objc public var language: String? {
        if let languageTag = Locale.preferredLanguages.first,
            let languageCode = Locale(identifier: languageTag).languageCode {
            return languageCode
        }
        return nil
    }
    
    @objc public var jsValue: String {
        return "1"
    }
    
    public func locationManager(_ manager: CLLocationManager, didChangeAuthorization status: CLAuthorizationStatus) {
        if status == .denied || status == .restricted {
            print("Location permission denied")
        }
    }
    
    @objc public var languageBCP47: String? {
        let bcp47LanguageTag = Locale.preferredLanguages.first
        return bcp47LanguageTag
    }

    @objc public var carrierName: String? {
        let telephonyInfo = CTTelephonyNetworkInfo()
        if #available(iOS 12.0, *) {
            if let subscribers = telephonyInfo.serviceSubscriberCellularProviders {
                for (_, carrier) in subscribers {
                    if let carrierName = carrier.carrierName {
                        return carrierName;
                    }
                }
            }
        }
        return nil
    }
    
    @objc public var carrierMCCMNC: String? {
        let telephonyInfo = CTTelephonyNetworkInfo()
        if #available(iOS 12.0, *) {
            if let subscribers = telephonyInfo.serviceSubscriberCellularProviders {
                for (_, carrier) in subscribers {
                    if let mnc = carrier.mobileNetworkCode, !mnc.isEmpty,
                       let mcc = carrier.mobileCountryCode, !mcc.isEmpty {
                        let mccMncCode = "\(mcc)\(mnc)"
                        return mccMncCode
                    }
                }
            }
        }
        return nil
    }

    @objc public var connectionType: String {
        guard #available(iOS 14.1, *) else {
            return ""
        }
        return HyBidNetworkInfoProvider.shared.connectionTypeCode()
    }

    func getOrientationIndependentScreenSize() -> CGSize {
        return CGSize(width: min(UIScreen.main.bounds.size.width, UIScreen.main.bounds.size.height), height: max(UIScreen.main.bounds.size.width, UIScreen.main.bounds.size.height))
    }
    
    @objc public var deviceWidth: String {
        return String(format: "%.0f", getOrientationIndependentScreenSize().width)
    }
    
    @objc public var deviceHeight: String {
        return String(format: "%.0f", getOrientationIndependentScreenSize().height)
    }
    
    @objc public var orientation: String {
        if Thread.isMainThread {
            return HyBidSettings.resolveOrientation()
        } else {
            return DispatchQueue.main.sync {
                HyBidSettings.resolveOrientation()
            }
        }
    }

    private static func resolveOrientation() -> String {
        let interfaceOrientation: UIInterfaceOrientation
        if #available(iOS 13.0, *) {
            let windowScenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            let activeScene = windowScenes.first(where: { $0.activationState == .foregroundActive })
                ?? windowScenes.first(where: { $0.activationState == .foregroundInactive })
                ?? windowScenes.first
            interfaceOrientation = activeScene?.interfaceOrientation ?? .unknown
        } else {
            interfaceOrientation = UIApplication.shared.statusBarOrientation
        }
        switch interfaceOrientation {
        case .portrait, .portraitUpsideDown:
            return "portrait"
        case .landscapeLeft, .landscapeRight:
            return "landscape"
        default:
            return "none"
        }
    }
    
    @objc public var deviceSound: String {
        if AVAudioSession.sharedInstance().outputVolume == 0 {
            return "0"
        }
        return "1"
    }
    
    @objc public var audioVolumePercentage: NSNumber {
        return NSNumber(value:  AVAudioSession.sharedInstance().outputVolume)
    }
    
    @objc public var locale: String? {
        return Locale.current.languageCode
    }
    
    @objc public var sdkVersion: String?
    
    @objc public var appBundleID: String? {
        return Bundle.main.bundleIdentifier
    }
    
    @objc public var appVersion: String? {
        return Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String
    }
    
    @objc public var isDeviceCharging: String {
        UIDevice.current.isBatteryMonitoringEnabled = true
        let batteryState = UIDevice.current.batteryState
        
        switch batteryState {
            case .charging, .full:
                return "1"
            default:
                return "0"
        }
    }
    
    @objc public var batteryLevel: String? {
        UIDevice.current.isBatteryMonitoringEnabled = true
        let batteryPercentage = UIDevice.current.batteryLevel * 100
        switch batteryPercentage {
        case 0..<5:
            return "1"
        case 5..<10:
            return "2"
        case 10..<25:
            return "3"
        case 25..<40:
            return "4"
        case 40..<55:
            return "5"
        case 55..<70:
            return "6"
        case 70..<85:
            return "7"
        case 85...100:
            return "8"
        default:
            return nil
        }
    }
    
    @objc public var batterySaver: String {
        return (ProcessInfo.processInfo.isLowPowerModeEnabled) ? "1" : "0"
    }
    
    @objc public var location: CLLocation? {
        var result: CLLocation? = nil
        if !HyBidConsentConfig.sharedConfig.coppa {
            result = PNLiteLocationManager.getLocation()
        }
        return result;
    }
    
    @objc public var identifierForVendor: String? {
        var result: String? = nil
        if !HyBidConsentConfig.sharedConfig.coppa {
            result = UIDevice.current.identifierForVendor?.uuidString
        }
        return result
    }
    
    @objc public var ip: String? {
        guard let url = URL(string: "https://api.ipify.org/") else {
            return nil
        }
        let ipAddress = try? String(contentsOf: url, encoding: .utf8)
        return ipAddress
    }
    
    @objc public var appTrackingTransparency: NSNumber? {
        if #available(iOS 14, *) {
            return NSNumber(value: ATTrackingManager.trackingAuthorizationStatus.rawValue)
        }
        return nil
    }
    
    @objc public var isDarkModeEnabled: String? {
        if #available(iOS 13.0, *) {
                return UITraitCollection.current.userInterfaceStyle == .dark ? "1" : "0"
        } else {
            return nil
        }
    }

    @objc public var isAirplaneModeEnabled: String? {
        if #available(iOS 12, *) {
            let networkInfo = CTTelephonyNetworkInfo()
            guard let radioAccessTechnology = networkInfo.serviceCurrentRadioAccessTechnology else {
                return nil
            }
            return radioAccessTechnology.isEmpty ? "1" : "0"
        }
        return nil
    }
    
    @objc public var hasSIM: Bool {
        if #available(iOS 12, *) {
            let networkInfo = CTTelephonyNetworkInfo()
            guard let serviceSubscriberCellularProviders = networkInfo.serviceSubscriberCellularProviders else { return false }
            let carriers = serviceSubscriberCellularProviders.values
            let validCarriers = carriers.compactMap() {
                $0.isoCountryCode
            }
            return !validCarriers.isEmpty
        } else {
            return false;
        }
    }
}

extension UIDevice {
    static let hardwareIdentifier: String = {
        var systemInfo = utsname()
        uname(&systemInfo)
        let machineMirror = Mirror(reflecting: systemInfo.machine)
        return machineMirror.children.reduce("") { identifier, element in
            guard let value = element.value as? Int8, value != 0 else { return identifier }
            return identifier + String(UnicodeScalar(UInt8(value)))
        }
    }()
}
