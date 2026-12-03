//
// HyBid SDK License
//
// https://github.com/pubnative/pubnative-hybid-ios-sdk/blob/main/LICENSE
//

import XCTest
@testable import HyBid

/// Unit tests for the raw hardware identifier sent as `hwv` (VMI-1813).
final class HyBidHardwareIdentifierTests: XCTestCase {

    private var machine: String {
        var systemInfo = utsname()
        uname(&systemInfo)
        return withUnsafeBytes(of: &systemInfo.machine) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
    }

    func testHardwareIdentifier_isRawMachine() {
        XCTAssertFalse(UIDevice.hardwareIdentifier.isEmpty)
        XCTAssertEqual(UIDevice.hardwareIdentifier, machine)
    }

    func testDeviceModelIdentifier_isHardwareIdentifier() {
        XCTAssertEqual(HyBidSettings.sharedInstance.deviceModelIdentifier, UIDevice.hardwareIdentifier)
    }

    // Apple hardware identifier ("iPhone11,8", "iPad13,18") on a device, host architecture on a simulator.
    func testDeviceModelIdentifier_hasHardwareIdentifierFormat() {
        #if targetEnvironment(simulator)
        let pattern = "^(arm64|x86_64)$"
        #else
        let pattern = "^[A-Za-z]+[0-9]+,[0-9]+$"
        #endif
        let identifier = HyBidSettings.sharedInstance.deviceModelIdentifier
        XCTAssertNotNil(identifier.range(of: pattern, options: .regularExpression), identifier)
    }

    func testDeviceModel_isUnchanged() {
        XCTAssertEqual(HyBidSettings.sharedInstance.deviceModel, UIDevice.current.model)
    }
}
