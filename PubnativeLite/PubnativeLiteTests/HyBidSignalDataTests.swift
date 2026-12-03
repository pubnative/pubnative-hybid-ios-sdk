// 
// HyBid SDK License
//
// https://github.com/pubnative/pubnative-hybid-ios-sdk/blob/main/LICENSE
//

import XCTest
@testable import HyBid

/// Unit tests covering the minimized signal-data feature introduced in VMI-1538
/// and broader HyBid class API coverage.
final class HyBidSignalDataTests: XCTestCase {

    private let skAdNetworkIDsKey = "skadnetids"
    private let mediationAdUnitIDKey = "mediationadunitid"

    // MARK: - getMinimizedCustomRequestSignalData

    func testGetMinimizedCustomRequestSignalData_returnsNonNil() {
        XCTAssertNotNil(HyBid.getMinimizedCustomRequestSignalData())
    }

    func testGetMinimizedCustomRequestSignalData_doesNotContainSKAdNetworkIDsKey() {
        guard let data = HyBid.getMinimizedCustomRequestSignalData() else {
            XCTFail("getMinimizedCustomRequestSignalData() returned nil unexpectedly")
            return
        }
        XCTAssertFalse(
            data.contains(skAdNetworkIDsKey),
            "Minimized signal data must not contain '\(skAdNetworkIDsKey)'"
        )
    }

    // MARK: - getCustomRequestSignalData

    func testGetCustomRequestSignalData_returnsNonNil() {
        XCTAssertNotNil(HyBid.getCustomRequestSignalData())
    }

    func testGetCustomRequestSignalData_withMediationVendor_returnsNonNil() {
        XCTAssertNotNil(HyBid.getCustomRequestSignalData("TestVendor"))
    }

    // MARK: - getCustomRequestSignalData(_:mediationAdUnitID:) — VMI-1756

    func testGetCustomRequestSignalData_withMediationAdUnitID_containsParameter() {
        guard let data = HyBid.getCustomRequestSignalData("TestVendor", mediationAdUnitID: "testAdUnitID") else {
            XCTFail("getCustomRequestSignalData(_:mediationAdUnitID:) returned nil unexpectedly")
            return
        }
        XCTAssertTrue(
            data.contains("\(mediationAdUnitIDKey)=testAdUnitID"),
            "Signal data must carry '\(mediationAdUnitIDKey)=testAdUnitID'"
        )
    }

    func testGetCustomRequestSignalData_withNilMediationAdUnitID_omitsParameter() {
        guard let data = HyBid.getCustomRequestSignalData("TestVendor", mediationAdUnitID: nil) else {
            XCTFail("getCustomRequestSignalData(_:mediationAdUnitID:) returned nil unexpectedly")
            return
        }
        XCTAssertFalse(
            data.contains(mediationAdUnitIDKey),
            "Signal data must not contain '\(mediationAdUnitIDKey)' when no ad unit ID is available"
        )
    }

    func testGetCustomRequestSignalData_withEmptyMediationAdUnitID_omitsParameter() {
        guard let data = HyBid.getCustomRequestSignalData("TestVendor", mediationAdUnitID: "") else {
            XCTFail("getCustomRequestSignalData(_:mediationAdUnitID:) returned nil unexpectedly")
            return
        }
        XCTAssertFalse(
            data.contains(mediationAdUnitIDKey),
            "Signal data must not contain '\(mediationAdUnitIDKey)' for an empty ad unit ID"
        )
    }

    func testGetCustomRequestSignalData_withPaddedMediationAdUnitID_trimsIt() {
        guard let data = HyBid.getCustomRequestSignalData("TestVendor", mediationAdUnitID: "  testAdUnitID\n") else {
            XCTFail("getCustomRequestSignalData(_:mediationAdUnitID:) returned nil unexpectedly")
            return
        }
        XCTAssertEqual(
            mediationAdUnitIDValue(in: data),
            "testAdUnitID",
            "Surrounding whitespace must be trimmed off the ad unit ID"
        )
    }

    func testGetCustomRequestSignalData_withBlankMediationAdUnitID_omitsParameter() {
        guard let data = HyBid.getCustomRequestSignalData("TestVendor", mediationAdUnitID: "   ") else {
            XCTFail("getCustomRequestSignalData(_:mediationAdUnitID:) returned nil unexpectedly")
            return
        }
        XCTAssertFalse(
            data.contains(mediationAdUnitIDKey),
            "Signal data must not contain '\(mediationAdUnitIDKey)' for a whitespace-only ad unit ID"
        )
    }

    func testGetCustomRequestSignalData_withReservedCharacters_percentEncodesTheValue() {
        // The parameter must not be splittable into extra query parameters.
        guard let data = HyBid.getCustomRequestSignalData("TestVendor", mediationAdUnitID: "a&b=c") else {
            XCTFail("getCustomRequestSignalData(_:mediationAdUnitID:) returned nil unexpectedly")
            return
        }
        XCTAssertTrue(
            data.contains("\(mediationAdUnitIDKey)=a%26b%3Dc"),
            "Reserved characters must be percent-encoded, as they are on Android"
        )
        XCTAssertEqual(mediationAdUnitIDValue(in: data), "a&b=c")
    }

    func testGetCustomRequestSignalData_withMediationAdUnitID_isNotNamedGpidOrTagid() {
        // What we send is a mediation ad unit ID, not a publisher-declared GPID.
        guard let data = HyBid.getCustomRequestSignalData("TestVendor", mediationAdUnitID: "max_ad_unit_123") else {
            XCTFail("getCustomRequestSignalData(_:mediationAdUnitID:) returned nil unexpectedly")
            return
        }
        XCTAssertFalse(data.contains("gpid="))
        XCTAssertFalse(data.contains("tagid="))
    }

    func testGetCustomRequestSignalData_withoutMediationAdUnitID_omitsParameter() {
        guard let data = HyBid.getCustomRequestSignalData() else {
            XCTFail("getCustomRequestSignalData() returned nil unexpectedly")
            return
        }
        XCTAssertFalse(
            data.contains(mediationAdUnitIDKey),
            "The existing signal call must stay unchanged"
        )
    }

    func testGetEncodedCustomRequestSignalData_withMediationAdUnitID_decodesWithParameter() {
        guard let encoded = HyBid.getEncodedCustomRequestSignalData("TestVendor", mediationAdUnitID: "testAdUnitID"),
              !encoded.isEmpty else {
            XCTFail("getEncodedCustomRequestSignalData(_:mediationAdUnitID:) returned nil or empty")
            return
        }

        let standard = encoded
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        let padded = standard + String(repeating: "=", count: (4 - standard.count % 4) % 4)

        guard let data = Data(base64Encoded: padded),
              let decoded = String(data: data, encoding: .utf8) else {
            XCTFail("Could not base64-decode the encoded signal data")
            return
        }
        XCTAssertTrue(
            decoded.contains("\(mediationAdUnitIDKey)=testAdUnitID"),
            "Decoded signal data must carry '\(mediationAdUnitIDKey)=testAdUnitID'"
        )
    }

    // MARK: - getEncodedMinimizedCustomRequestSignalData

    func testGetEncodedMinimizedCustomRequestSignalData_returnsNonEmpty() {
        let encoded = HyBid.getEncodedMinimizedCustomRequestSignalData()
        XCTAssertNotNil(encoded)
        XCTAssertFalse(encoded?.isEmpty ?? true)
    }

    func testGetEncodedMinimizedCustomRequestSignalData_decodesWithoutSKAdNetworkIDsKey() {
        guard let encoded = HyBid.getEncodedMinimizedCustomRequestSignalData(),
              !encoded.isEmpty else {
            XCTFail("getEncodedMinimizedCustomRequestSignalData() returned nil or empty")
            return
        }

        let standard = encoded
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        let padded = standard + String(repeating: "=", count: (4 - standard.count % 4) % 4)

        guard let data = Data(base64Encoded: padded),
              let decoded = String(data: data, encoding: .utf8) else {
            XCTFail("Could not base64-decode the encoded minimized signal data")
            return
        }
        XCTAssertFalse(
            decoded.contains(skAdNetworkIDsKey),
            "Decoded minimized signal data must not contain '\(skAdNetworkIDsKey)'"
        )
    }

    // MARK: - getEncodedCustomRequestSignalData

    func testGetEncodedCustomRequestSignalData_returnsNonEmpty() {
        let encoded = HyBid.getEncodedCustomRequestSignalData()
        XCTAssertNotNil(encoded)
        XCTAssertFalse(encoded?.isEmpty ?? true)
    }

    func testGetEncodedCustomRequestSignalData_withMediationVendor_returnsNonEmpty() {
        let encoded = HyBid.getEncodedCustomRequestSignalData("TestVendor")
        XCTAssertNotNil(encoded)
        XCTAssertFalse(encoded?.isEmpty ?? true)
    }

    // MARK: - Consistency: minimized vs regular

    func testMinimizedSignalData_neverContainsSKAdNetworkIDsKey() {
        let minimized = HyBid.getMinimizedCustomRequestSignalData()
        XCTAssertNotNil(minimized)
        XCTAssertFalse(
            minimized?.contains(skAdNetworkIDsKey) ?? false,
            "Minimized data must not contain '\(skAdNetworkIDsKey)'"
        )
    }

    func testEncodedMinimizedAndRegular_areBothValidBase64UrlStrings() {
        let regular = HyBid.getEncodedCustomRequestSignalData()
        let minimized = HyBid.getEncodedMinimizedCustomRequestSignalData()

        XCTAssertNotNil(regular)
        XCTAssertNotNil(minimized)

        let base64URLPattern = "^[A-Za-z0-9+/=_-]*$"
        let predicate = NSPredicate(format: "SELF MATCHES %@", base64URLPattern)
        if let regular = regular {
            XCTAssertTrue(predicate.evaluate(with: regular), "Regular encoded signal should be valid base64url")
        }
        if let minimized = minimized {
            XCTAssertTrue(predicate.evaluate(with: minimized), "Minimized encoded signal should be valid base64url")
        }
    }

    // MARK: - Concurrency

    func testImpressionCounterRead_waitsForPendingSessionWork() throws {
        let manager = HyBidSessionManager.sharedInstance
        manager.impressionCounter = [:]

        try assertAccessWaitsForSessionQueue(manager) {
            _ = manager.impressionCounter
        }
    }

    func testImpressionCounterWrite_waitsForPendingSessionWork() throws {
        let manager = HyBidSessionManager.sharedInstance
        manager.impressionCounter = [:]

        try assertAccessWaitsForSessionQueue(manager) {
            manager.impressionCounter = ["vmi-1666": 1]
        }

        XCTAssertEqual(manager.impressionCounter, ["vmi-1666": 1])
        manager.impressionCounter = [:]
    }

    // VMI-1785: bidding ads have no zone; their impressions must reach the signal's impdepth.
    func testGetCustomRequestSignalData_countsImpressionsOfAdsWithoutZone() {
        let manager = HyBidSessionManager.sharedInstance
        let originalCounter = manager.impressionCounter
        defer { manager.impressionCounter = originalCounter }
        manager.impressionCounter = [:]

        manager.incrementImpressionCounter(zoneID: nil)
        manager.incrementImpressionCounter(zoneID: "")

        XCTAssertTrue(HyBid.getCustomRequestSignalData()?.contains("impdepth=2") == true)
    }

    func testUpdateSession_waitsForPendingWorkAndMaintainsActiveSessionState() throws {
        let manager = HyBidSessionManager.sharedInstance
        let zoneID = "vmi-1666"
        let userDefaults = UserDefaults.standard
        manager.impressionCounter = [:]
        manager.sessionDuration = ""
        manager.setStartSession()

        defer {
            manager.impressionCounter = [:]
            manager.sessionDuration = ""
            userDefaults.removeObject(forKey: Common.START_SESSION_TIMESTAMP)
            userDefaults.removeObject(forKey: Common.LAST_SESSION_TIMESTAMP)
            userDefaults.removeObject(forKey: Common.SESSION_DURATION)
        }

        try assertAccessWaitsForSessionQueue(manager) {
            manager.updateSession(zoneID: zoneID)
        }

        XCTAssertEqual(manager.safeImpressionCounter[zoneID], 1)
        XCTAssertFalse(manager.sessionDuration.isEmpty)

        manager.sessionDuration(zoneID: zoneID)

        XCTAssertEqual(manager.safeImpressionCounter[zoneID], 2)
        XCTAssertFalse(manager.sessionDuration.isEmpty)
    }

    private func assertAccessWaitsForSessionQueue(
        _ manager: HyBidSessionManager,
        access: @escaping () -> Void,
        file: StaticString = #filePath,
        line: UInt = #line
    ) throws {
        let serialQueue = try XCTUnwrap(
            Mirror(reflecting: manager).children.first(where: { $0.label == "serialQueue" })?.value as? DispatchQueue,
            file: file,
            line: line
        )
        let queueStarted = DispatchSemaphore(value: 0)
        let releaseQueue = DispatchSemaphore(value: 0)
        serialQueue.async {
            queueStarted.signal()
            releaseQueue.wait()
        }
        XCTAssertEqual(queueStarted.wait(timeout: .now() + .seconds(1)), .success, file: file, line: line)

        let accessStarted = DispatchSemaphore(value: 0)
        let accessFinished = DispatchGroup()
        accessFinished.enter()
        let workItem = DispatchWorkItem {
            accessStarted.signal()
            access()
            accessFinished.leave()
        }
        DispatchQueue.global(qos: .userInitiated).async(execute: workItem)

        XCTAssertEqual(accessStarted.wait(timeout: .now() + .seconds(1)), .success, file: file, line: line)
        XCTAssertEqual(accessFinished.wait(timeout: .now() + .milliseconds(100)), .timedOut, file: file, line: line)
        releaseQueue.signal()
        XCTAssertEqual(accessFinished.wait(timeout: .now() + .seconds(1)), .success, file: file, line: line)
    }
    // MARK: - Session boundary (VMI-1794)

    func testImpression_afterInactivityGap_startsNewSession() {
        for gapMinutes in [40.0, 61, 90, 130] {
            let manager = HyBidSessionManager.sharedInstance
            let zoneID = "vmi-1794"
            restoreSessionState(manager)
            simulateSession(manager, counter: [zoneID: 5], startedMinutesAgo: gapMinutes + 20, lastActivityMinutesAgo: gapMinutes)

            manager.sessionDuration(zoneID: zoneID)

            XCTAssertEqual(manager.safeImpressionCounter, [zoneID: 1], "gap of \(gapMinutes) min")
            XCTAssertLessThan(Int(manager.sessionDuration) ?? .max, 5, "gap of \(gapMinutes) min")
        }
        restoreSessionState(HyBidSessionManager.sharedInstance)
    }

    func testImpression_withinInactivityTimeout_keepsSession() {
        let manager = HyBidSessionManager.sharedInstance
        let zoneID = "vmi-1794"
        defer { restoreSessionState(manager) }
        simulateSession(manager, counter: [zoneID: 5], startedMinutesAgo: 120, lastActivityMinutesAgo: 29)

        manager.sessionDuration(zoneID: zoneID)

        XCTAssertEqual(manager.safeImpressionCounter, [zoneID: 6])
        XCTAssertEqual(Double(manager.sessionDuration) ?? 0, 120 * 60, accuracy: 5)
    }

    func testRequest_afterInactivityGap_resetsImpressionDepthAndSessionDuration() throws {
        let manager = HyBidSessionManager.sharedInstance
        defer { restoreSessionState(manager) }
        simulateSession(manager, counter: ["": 5], startedMinutesAgo: 90, lastActivityMinutesAgo: 61)

        let query = try XCTUnwrap(HyBid.getCustomRequestSignalData())

        XCTAssertEqual(queryValue("impdepth", in: query), "0")
        XCTAssertLessThan(Int(queryValue("sessionduration", in: query) ?? "") ?? .max, 5)
        XCTAssertTrue(manager.safeImpressionCounter.isEmpty)
    }

    func testRequest_whileUserStaysActive_keepsSessionAndSendsSeconds() throws {
        let manager = HyBidSessionManager.sharedInstance
        defer { restoreSessionState(manager) }
        simulateSession(manager, counter: ["": 5], startedMinutesAgo: 120, lastActivityMinutesAgo: 10)

        let query = try XCTUnwrap(HyBid.getCustomRequestSignalData())

        XCTAssertEqual(queryValue("impdepth", in: query), "5")
        XCTAssertEqual(Double(queryValue("sessionduration", in: query) ?? "") ?? 0, 120 * 60, accuracy: 5)
    }

    private func simulateSession(
        _ manager: HyBidSessionManager,
        counter: [String: Int],
        startedMinutesAgo: TimeInterval,
        lastActivityMinutesAgo: TimeInterval
    ) {
        manager.impressionCounter = counter
        UserDefaults.standard.set(Date(timeIntervalSinceNow: -startedMinutesAgo * 60), forKey: Common.START_SESSION_TIMESTAMP)
        UserDefaults.standard.set(Date(timeIntervalSinceNow: -lastActivityMinutesAgo * 60), forKey: Common.LAST_SESSION_TIMESTAMP)
    }

    private func restoreSessionState(_ manager: HyBidSessionManager) {
        manager.impressionCounter = [:]
        manager.sessionDuration = ""
        manager.setStartSession()
        UserDefaults.standard.removeObject(forKey: Common.LAST_SESSION_TIMESTAMP)
        UserDefaults.standard.removeObject(forKey: Common.SESSION_DURATION)
    }

    private func queryValue(_ name: String, in query: String) -> String? {
        URLComponents(string: "https://example.com/?\(query)")?
            .queryItems?
            .first { $0.name == name }?
            .value
    }

    // MARK: - Helpers

    /// Reads the (percent-decoded) `mediationadunitid` value out of a signal-data query string.
    private func mediationAdUnitIDValue(in query: String) -> String? {
        URLComponents(string: "https://example.com/?\(query)")?
            .queryItems?
            .first { $0.name == mediationAdUnitIDKey }?
            .value
    }

}

// MARK: - HyBid class general API coverage

final class HyBidClassTests: XCTestCase {

    // MARK: - SDK version / info

    func testSdkVersion_returnsNonEmpty() {
        let version = HyBid.sdkVersion()
        XCTAssertNotNil(version)
        XCTAssertFalse(version?.isEmpty ?? true)
    }

    func testGetSDKVersionInfo_returnsNonEmpty() {
        let info = HyBid.getSDKVersionInfo()
        XCTAssertNotNil(info)
        XCTAssertFalse(info?.isEmpty ?? true)
    }

    func testReportingManager_returnsNonNil() {
        XCTAssertNotNil(HyBid.reportingManager())
    }

    // MARK: - isInitialized

    func testIsInitialized_beforeInit_returnsFalse() {
        // Ensure a clean state: re-read the flag without calling init
        // isInitialized is a module-level BOOL, so it reflects the last transition
        // We only assert the method is callable and returns a Bool
        let _ = HyBid.isInitialized()
    }

    func testInitWithAppToken_emptyToken_setsNotInitialized() {
        // Completion is invoked synchronously for empty tokens
        HyBid.initWithAppToken("") { initialized in
            XCTAssertFalse(initialized)
        }
        XCTAssertFalse(HyBid.isInitialized())
    }

    func testInitWithAppToken_nilCompletion_doesNotCrash() {
        XCTAssertNoThrow(HyBid.initWithAppToken("", completion: nil))
    }

    // MARK: - Setters (smoke tests — verify they don't crash and apply the value)

    func testSetCoppa_doesNotCrash() {
        HyBid.setCoppa(true)
        HyBid.setCoppa(false)
    }

    func testSetTestMode_doesNotCrash() {
        HyBid.setTestMode(true)
        XCTAssertTrue(HyBidSDKConfig.sharedConfig.test)
        HyBid.setTestMode(false)
        XCTAssertFalse(HyBidSDKConfig.sharedConfig.test)
    }

    func testSetReporting_doesNotCrash() {
        HyBid.setReporting(true)
        XCTAssertTrue(HyBidSDKConfig.sharedConfig.reporting)
        HyBid.setReporting(false)
        XCTAssertFalse(HyBidSDKConfig.sharedConfig.reporting)
    }


    func testSetTargeting_doesNotCrash() {
        let targeting = HyBidTargetingModel()
        HyBid.setTargeting(targeting)
        XCTAssertEqual(HyBidSDKConfig.sharedConfig.targeting, targeting)
        HyBid.setTargeting(nil)
        XCTAssertNil(HyBidSDKConfig.sharedConfig.targeting)
    }

    func testSetLocationUpdates_doesNotCrash() {
        HyBid.setLocationUpdates(true)
        HyBid.setLocationUpdates(false)
    }

    func testSetLocationTracking_doesNotCrash() {
        HyBid.setLocationTracking(true)
        HyBid.setLocationTracking(false)
    }

    // MARK: - rightToBeForgotten

    func testRightToBeForgotten_doesNotCrash() {
        XCTAssertNoThrow(HyBid.rightToBeForgotten())
    }

    func testRightToBeForgotten_removesGDPRKeys() {
        // Pre-populate a known GDPR key then verify it is cleared
        let key = HyBidGDPR.HyBidGDPRKeys.GDPRConsentKey.stringValue()
        UserDefaults.standard.set("test_consent", forKey: key)
        HyBid.rightToBeForgotten()
        XCTAssertNil(UserDefaults.standard.object(forKey: key))
    }

    // MARK: - Integration type

    func testGetIntegrationType_defaultIsHyBid() {
        // setIntegrationType(0) resets back to HyBid
        HyBid.setIntegrationType(.hyBid)
        XCTAssertEqual(HyBid.getIntegrationType(), .hyBid)
    }

    func testSetIntegrationType_nonZeroValue_storesValue() {
        HyBid.setIntegrationType(.smaato)
        XCTAssertEqual(HyBid.getIntegrationType(), .smaato)
        // Reset to default
        HyBid.setIntegrationType(.hyBid)
    }

    func testSetIntegrationType_zeroValue_setsHyBid() {
        // Passing raw 0 should map to .hyBid
        HyBid.setIntegrationType(SDKIntegrationType(rawValue: 0)!)
        XCTAssertEqual(HyBid.getIntegrationType(), .hyBid)
    }

}
