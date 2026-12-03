//
// HyBid SDK License
//
// https://github.com/pubnative/pubnative-hybid-ios-sdk/blob/main/LICENSE
//

import Foundation
import XCTest
import WebKit

#if canImport(OMSDK_Pubnativenet)
import OMSDK_Pubnativenet

typealias OMIDSDKType = OMIDPubnativenetSDK
typealias OMIDPartnerType = OMIDPubnativenetPartner
typealias OMIDAdSessionType = OMIDPubnativenetAdSession
typealias OMIDAdSessionContextType = OMIDPubnativenetAdSessionContext
typealias OMIDAdSessionConfigurationType = OMIDPubnativenetAdSessionConfiguration
typealias OMIDVerificationScriptResourceType = OMIDPubnativenetVerificationScriptResource

#elseif canImport(OMSDK_Smaato)
import OMSDK_Smaato

typealias OMIDSDKType = OMIDSmaatoSDK
typealias OMIDPartnerType = OMIDSmaatoPartner
typealias OMIDAdSessionType = OMIDSmaatoAdSession
typealias OMIDAdSessionContextType = OMIDSmaatoAdSessionContext
typealias OMIDAdSessionConfigurationType = OMIDSmaatoAdSessionConfiguration
typealias OMIDVerificationScriptResourceType = OMIDSmaatoVerificationScriptResource

#else
// OMSDK is not available in this build/test target.
// Tests that require a real OMID ad session will be skipped.
#endif

@preconcurrency @testable import HyBid

// Helper wrapper to satisfy Swift 6 concurrency checks in GCD closures.
final class UncheckedSendableBox<T>: @unchecked Sendable {
    let value: T
    init(_ value: T) { self.value = value }
}

final class HyBidOMSDKTest: XCTestCase {

    // Keeps UIWindows alive for the duration of each test so WKWebView navigation
    // callbacks fire reliably in headless CI simulators (no rendering context otherwise).
    private var windows: [UIWindow] = []
    private var viewabilityMeasurementWasEnabled: Bool?
    private var temporaryScriptURLs: [URL] = []

    // MARK: - Timeouts

    /// WKWebView navigation and JS evaluation are significantly slower in headless CI
    /// simulators (no GPU / display server). Use 30 s unconditionally — the first WKWebView
    /// launch in a test run incurs a cold-start penalty (WebKit process spawn) that can
    /// exceed 5–10 s even on a developer machine.
    private let webViewTimeout: TimeInterval = 30.0

    // MARK: - XCTest lifecycle

    override func setUp() {
        super.setUp()

        // Reset cached singleton state before each test to avoid leakage.
        guard let viewabilityManager = HyBidViewabilityManager.sharedInstance() else {
            preconditionFailure("HyBidViewabilityManager.sharedInstance() returned nil")
        }
        viewabilityManager.adEvents = nil
        viewabilityManager.omidAdSession = nil
    }

    override func tearDown() {
        // Native ads queue their OM stop on main; let it run in this test, not a later one.
        let mainQueueDrained = expectation(description: "main queue drained")
        DispatchQueue.main.async { mainQueueDrained.fulfill() }
        wait(for: [mainQueueDrained], timeout: 5)
        windows.removeAll()
        if let wasEnabled = viewabilityMeasurementWasEnabled {
            makeViewabilityManager().viewabilityMeasurementEnabled = wasEnabled
            viewabilityMeasurementWasEnabled = nil
        }
        temporaryScriptURLs.forEach { try? FileManager.default.removeItem(at: $0) }
        temporaryScriptURLs.removeAll()
        super.tearDown()
    }

    // MARK: - Helpers
    
    private final class WebViewWaiter: NSObject, WKNavigationDelegate {
        let onFinish: () -> Void
        init(onFinish: @escaping () -> Void) { self.onFinish = onFinish }
        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            onFinish()
        }
    }

    private func makeViewabilityManager() -> HyBidViewabilityManager {
        // `sharedInstance()` is imported as optional in Swift interface
        guard let viewabilityManager = HyBidViewabilityManager.sharedInstance() else {
            preconditionFailure("HyBidViewabilityManager.sharedInstance() returned nil")
        }
        return viewabilityManager
    }

    private func makeAdSessionWrapper(with session: AnyObject?) -> HyBidOMIDAdSessionWrapper {
        let wrapper = HyBidOMIDAdSessionWrapper()
        wrapper.adSession = session
        return wrapper
    }
    
    private func makePreseededViewabilityManager(cachedAdEvents: AnyObject, sessionObject: AnyObject) -> (HyBidViewabilityManager, HyBidOMIDAdSessionWrapper) {
        let viewabilityManager = makeViewabilityManager()
        let wrapper = makeAdSessionWrapper(with: sessionObject)

        // Pre-seed the cache so `getAdEvents` returns without constructing OMSDK AdEvents.
        viewabilityManager.adEvents = cachedAdEvents
        viewabilityManager.omidAdSession = wrapper

        return (viewabilityManager, wrapper)
    }

    private func currentIntegrationType() -> SDKIntegrationType {
        HyBid.getIntegrationType()
    }

    private func isHyBidIntegration() -> Bool {
        currentIntegrationType() == .hyBid
    }

    private func isSmaatoIntegration() -> Bool {
        currentIntegrationType() == .smaato
    }

    private func skipIfUnknownIntegrationType() throws {
        switch currentIntegrationType() {
        case .hyBid, .smaato: return
        @unknown default:
            throw XCTSkip(
                "Unknown integration type: \(currentIntegrationType()). " +
                "Update test handling if new enum cases are added."
            )
        }
    }
    
    // MARK: - OMID session helpers

    /**
     Real OMSDK session bootstrap used by integration tests.

     The flow implemented here follows the official IAB OMSDK iOS integration steps:

     1. Activate OMID SDK before creating any session objects.
     2. Create OMIDPartner.
     3. Load a WKWebView.
     4. Inject OMID JS service into the webView BEFORE creating the ad session.
     5. Create OMIDAdSessionContext.
     6. Create OMIDAdSessionConfiguration.
     7. Create OMIDAdSession.

     References:
     - OMIDSDK.activate():
       https://docs.iabtechlab.com/omsdk-1.5/ios/Classes/OMIDSDK.html
     - OMIDPartner:
       https://docs.iabtechlab.com/omsdk-1.5/ios/Classes/OMIDPartner.html
     - OMIDAdSessionContext:
       https://docs.iabtechlab.com/omsdk-1.5/ios/Classes/OMIDAdSessionContext.html
     - OMIDAdSessionConfiguration:
       https://docs.iabtechlab.com/omsdk-1.5/ios/Classes/OMIDAdSessionConfiguration.html
     - OMIDAdSession:
       https://docs.iabtechlab.com/omsdk-1.5/ios/Classes/OMIDAdSession.html
     */

    @MainActor
    private func prepareWebViewAndPartner() throws -> (partner: OMIDPartnerType, webView: WKWebView) {
        // OM SDK must be used on the main thread.
        #if !(canImport(OMSDK_Pubnativenet) || canImport(OMSDK_Smaato))
        throw XCTSkip("OMSDK is not linked into this test target.")
        #endif

        // 1) Activate OMID SDK (must be done before creating contexts/sessions).
        // Per IAB OMSDK docs: OMIDSDK.activate() must be called before creating
        // OMIDAdSessionContext or OMIDAdSession objects.
        // https://docs.iabtechlab.com/omsdk-1.5/ios/Classes/OMIDSDK.html
        let sdk = OMIDSDKType.shared
        if !sdk.isActive {
            XCTAssertTrue(sdk.activate(), "OMIDSDK.activate() returned false")
        }

        // 2) Partner (name/version mandatory).
        guard let partner = OMIDPartnerType(name: "HyBid", versionString: "Tests") else {
            throw XCTSkip("OMSDK returned nil partner instance; cannot create OMID ad session.")
        }

        // 3) WebView load — create a UIWindow per call and keep it alive via
        // the windows array so WKWebView navigation callbacks fire in headless
        // CI simulators (no rendering context without an attached window).
        let window = UIWindow(frame: UIScreen.main.bounds)
        let webView = WKWebView(frame: window.bounds)
        window.addSubview(webView)
        window.makeKeyAndVisible()
        windows.append(window)

        let didFinish = expectation(description: "WKWebView didFinish")
        var waiter: WebViewWaiter?
        waiter = WebViewWaiter(onFinish: { didFinish.fulfill() })
        webView.navigationDelegate = waiter

        webView.loadHTMLString("<html><body>OMID Test</body></html>", baseURL: nil)
        wait(for: [didFinish], timeout: webViewTimeout)

        // 4) Inject OMID JS service into the webView BEFORE creating OMIDAdSession.
        // The OMID JS service must be present in the web environment prior to
        // session creation for proper measurement.
        // https://docs.iabtechlab.com/omsdk-1.5/ios/Classes/OMIDAdSession.html
        let viewabilityManager = makeViewabilityManager()
        let omidJS = viewabilityManager.getOMIDJS() ?? ""
        if omidJS.isEmpty {
            throw XCTSkip("OMID JS service is empty/unavailable from HyBidViewabilityManager.getOMIDJS().")
        }

        let injected = expectation(description: "OMID JS injected")
        var jsError: Error?
        webView.evaluateJavaScript(omidJS) { _, error in
            jsError = error
            injected.fulfill()
        }
        wait(for: [injected], timeout: webViewTimeout)
        if let jsError {
            XCTFail("Failed injecting OMID JS: \(jsError)")
        }

        return (partner: partner, webView: webView)
    }

    @MainActor
    private func makeRealOMIDAdSession(configurationBuilder: (OMIDAdSessionContextType) throws -> OMIDAdSessionConfigurationType) throws -> (adSession: OMIDAdSessionType, webView: WKWebView) {
        let prepared = try prepareWebViewAndPartner()

        // 5) Context (HTML webView context).
        // OMIDAdSessionContext binds the partner + webView to the measurement session.
        // https://docs.iabtechlab.com/omsdk-1.5/ios/Classes/OMIDAdSessionContext.html
        let context = try OMIDAdSessionContextType(
            partner: prepared.partner,
            webView: prepared.webView,
            contentUrl: nil,
            customReferenceIdentifier: "HyBidOMSDKTest"
        )

        // 6) Configuration (caller-defined).
        let configuration = try configurationBuilder(context)

        // 7) Session.
        // OMIDAdSession is created with configuration + context and represents
        // the measurable ad lifecycle.
        // https://docs.iabtechlab.com/omsdk-1.5/ios/Classes/OMIDAdSession.html
        let adSession = try OMIDAdSessionType(configuration: configuration, adSessionContext: context)

        // Provide a main view (helpful for OMID expectations).
        // OMID keeps a weak reference to mainAdView, so we must strongly own it.
        // Attach it to the webView (which we return) to keep it alive.
        let mainView = UIView(frame: CGRect(x: 0, y: 0, width: 1, height: 1))
        prepared.webView.addSubview(mainView)
        adSession.mainAdView = mainView

        return (adSession: adSession, webView: prepared.webView)
    }

    /// Creates a REAL OMIDAdSession + keeps the WKWebView alive by returning it too.
    /// Uses `mediaEventsOwner: .noneOwner`, which makes `getMediaEvents(...)` legitimately return nil.
    @MainActor
    private func makeRealOMIDAdSession() throws -> (adSession: OMIDAdSessionType, webView: WKWebView) {
        try makeRealOMIDAdSession { _ in
            try OMIDAdSessionConfigurationType(
                creativeType: .htmlDisplay,
                impressionType: .beginToRender,
                impressionOwner: .nativeOwner,
                mediaEventsOwner: .noneOwner,
                isolateVerificationScripts: false
            )
        }
    }

    /// Creates a REAL OMIDAdSession configured to allow MediaEvents (video-style events).
    @MainActor
    private func makeRealOMIDAdSessionAllowingMediaEvents() throws -> (adSession: OMIDAdSessionType, webView: WKWebView) {
        try makeRealOMIDAdSession { _ in
            try OMIDAdSessionConfigurationType(
                creativeType: .video,
                impressionType: .beginToRender,
                impressionOwner: .nativeOwner,
                mediaEventsOwner: .nativeOwner,
                isolateVerificationScripts: false
            )
        }
    }

    @MainActor
    private func createAdEventsAndReturnTypeName(using viewabilityManager: HyBidViewabilityManager) throws -> String {
        let session = try makeRealOMIDAdSession()
        defer { session.adSession.finish() }

        // Keep WKWebView alive for the duration of AdEvents initialization.
        _ = session.webView

        // For display (htmlDisplay) sessions, OMIDAdEvents creation requires the session
        // to be in the started state — the event filter rejects it with "Event filter does
        // not accept" otherwise. Note: video sessions use OMIDMediaEvents which must be
        // created BEFORE start(), so start() is only called here for the AdEvents path.
        session.adSession.start()

        let wrapper = makeAdSessionWrapper(with: session.adSession as AnyObject)
        let adEvents = viewabilityManager.getAdEvents(wrapper)

        XCTAssertNotNil(adEvents)
        let adEventsObject = try XCTUnwrap(adEvents as AnyObject?)
        return String(describing: type(of: adEventsObject))
    }

    // MARK: - Native session helpers

    @MainActor
    private func makeActiveViewabilityManager() throws -> HyBidViewabilityManager {
        #if !(canImport(OMSDK_Pubnativenet) || canImport(OMSDK_Smaato))
        throw XCTSkip("OMSDK is not linked into this test target.")
        #endif
        let sdk = OMIDSDKType.shared
        if !sdk.isActive {
            XCTAssertTrue(sdk.activate(), "OMIDSDK.activate() returned false")
        }
        let viewabilityManager = makeViewabilityManager()
        if viewabilityMeasurementWasEnabled == nil {
            viewabilityMeasurementWasEnabled = viewabilityManager.viewabilityMeasurementEnabled
        }
        viewabilityManager.viewabilityMeasurementEnabled = true
        try XCTSkipIf(viewabilityManager.partner == nil, "OMID partner is unavailable.")
        try XCTSkipIf((viewabilityManager.getOMIDJS() ?? "").isEmpty, "OMID JS service is unavailable.")
        return viewabilityManager
    }

    /// A local script, so the session never touches the network.
    private func makeVerificationScriptResource() throws -> OMIDVerificationScriptResourceType {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("hybid-omid-verification-\(UUID().uuidString).js")
        try "(function () {})();".write(to: url, atomically: true, encoding: .utf8)
        temporaryScriptURLs.append(url)
        return try XCTUnwrap(OMIDVerificationScriptResourceType(url: url, vendorKey: "hybid-test-vendor", parameters: "{}"))
    }

    /// Event types reported while `action` runs. A trailing sentinel event flushes the reporting queue first.
    @MainActor
    private func reportedEventTypes(during action: () -> Void) -> [String] {
        let config = HyBidSDKConfig.sharedConfig
        let originalReporting = config.reporting
        config.reporting = true
        defer { config.reporting = originalReporting }

        let reportingManager = HyBidReportingManager.sharedInstance
        reportingManager.clearEvents()
        action()
        let sentinel = "omsdk_test_sentinel_\(UUID().uuidString)"
        makeViewabilityManager().reportEvent(sentinel)

        let deadline = Date().addingTimeInterval(5)
        while !reportingManager.events.contains(where: { $0.eventType == sentinel }) && Date() < deadline {
            RunLoop.current.run(until: Date().addingTimeInterval(0.05))
        }
        let eventTypes = reportingManager.events.map { $0.eventType }
        XCTAssertTrue(eventTypes.contains(sentinel), "Reporting queue did not flush.")
        return eventTypes.filter { $0 != sentinel }
    }

    // MARK: - Core behavior tests

    func test_getAdEvents_returnsNil_whenAdSessionIsNil() {
        let viewabilityManager = makeViewabilityManager()
        let wrapper = makeAdSessionWrapper(with: nil)

        let adEvents = viewabilityManager.getAdEvents(wrapper)

        XCTAssertNil(adEvents, "Expected nil AdEvents when OMIDAdSessionWrapper.adSession is nil.")
    }

    func test_getAdEvents_returnsCachedInstance_whenCalledWithSameSession() {
        // Arrange
        let cachedAdEvents = NSObject()
        let sessionObject = NSObject()
        let (viewabilityManager, wrapper) = makePreseededViewabilityManager(cachedAdEvents: cachedAdEvents, sessionObject: sessionObject)

        // Act
        let first = viewabilityManager.getAdEvents(wrapper) as AnyObject?
        let second = viewabilityManager.getAdEvents(wrapper) as AnyObject?

        // Assert
        XCTAssertNotNil(first)
        XCTAssertTrue(first === cachedAdEvents)
        XCTAssertTrue(first === second)
    }

    func test_getAdEvents_returnsCachedInstance_whenWrapperChangesButSessionIsSame() {
        // Arrange
        let cachedAdEvents = NSObject()
        let sharedSessionObject = NSObject()
        let (viewabilityManager, firstWrapper) = makePreseededViewabilityManager(cachedAdEvents: cachedAdEvents, sessionObject: sharedSessionObject)

        // A different wrapper instance, but pointing to the same underlying session object.
        let secondWrapper = makeAdSessionWrapper(with: sharedSessionObject)

        // Act
        let first = viewabilityManager.getAdEvents(firstWrapper) as AnyObject?
        let second = viewabilityManager.getAdEvents(secondWrapper) as AnyObject?

        // Assert
        XCTAssertNotNil(first)
        XCTAssertTrue(first === cachedAdEvents)
        XCTAssertTrue(first === second)
    }

    @MainActor
    func test_getAdEvents_recreates_whenSessionChanges_requiresRealOMIDAdSession() throws {
        // Arrange
        let viewabilityManager = makeViewabilityManager()

        let firstSession = try makeRealOMIDAdSession()
        defer { firstSession.adSession.finish() }
        let secondSession = try makeRealOMIDAdSession()
        defer { secondSession.adSession.finish() }

        // Keep WKWebViews alive for the duration of this test.
        _ = firstSession.webView
        _ = secondSession.webView

        let firstWrapper = makeAdSessionWrapper(with: firstSession.adSession as AnyObject)
        let secondWrapper = makeAdSessionWrapper(with: secondSession.adSession as AnyObject)

        // Act
        let firstEvents = viewabilityManager.getAdEvents(firstWrapper) as AnyObject?
        let secondEvents = viewabilityManager.getAdEvents(secondWrapper) as AnyObject?

        // Assert
        XCTAssertNotNil(firstEvents)
        XCTAssertNotNil(secondEvents)
        XCTAssertFalse(firstEvents === secondEvents)
    }

    @MainActor
    func test_getAdEvents_reusesEachSessionsAdEvents_whenSessionsInterleave() throws {
        let viewabilityManager = makeViewabilityManager()

        let firstSession = try makeRealOMIDAdSession()
        defer { firstSession.adSession.finish() }
        let secondSession = try makeRealOMIDAdSession()
        defer { secondSession.adSession.finish() }

        let firstWrapper = makeAdSessionWrapper(with: firstSession.adSession as AnyObject)
        let secondWrapper = makeAdSessionWrapper(with: secondSession.adSession as AnyObject)

        let firstEvents = viewabilityManager.getAdEvents(firstWrapper) as AnyObject?
        let secondEvents = viewabilityManager.getAdEvents(secondWrapper) as AnyObject?
        let firstEventsAgain = viewabilityManager.getAdEvents(firstWrapper) as AnyObject?
        let secondEventsAgain = viewabilityManager.getAdEvents(secondWrapper) as AnyObject?

        XCTAssertNotNil(firstEvents)
        XCTAssertNotNil(secondEvents)
        XCTAssertTrue(firstEventsAgain === firstEvents, "First session lost its AdEvents after another session asked for its own.")
        XCTAssertTrue(secondEventsAgain === secondEvents, "Second session lost its AdEvents after the first session asked again.")
    }

    @MainActor
    func test_getAdEvents_doesNotKeepFinishedSessionAlive_afterWrapperIsReleased() throws {
        let viewabilityManager = makeViewabilityManager()
        weak var weakSession: OMIDAdSessionType?
        var webView: WKWebView?

        try autoreleasepool {
            let session = try makeRealOMIDAdSession()
            webView = session.webView
            weakSession = session.adSession
            let wrapper = makeAdSessionWrapper(with: session.adSession as AnyObject)
            XCTAssertNotNil(viewabilityManager.getAdEvents(wrapper))
            session.adSession.finish()
        }
        // The manager still caches the most recent session; a later ad would replace it.
        viewabilityManager.adEvents = nil
        viewabilityManager.omidAdSession = nil

        let deadline = Date().addingTimeInterval(10)
        while weakSession != nil && Date() < deadline {
            RunLoop.current.run(until: Date().addingTimeInterval(0.1))
        }
        XCTAssertNil(weakSession, "A finished OMID session is still alive after its wrapper was released.")
        _ = webView
    }

    func test_getAdEvents_returnsSameCachedInstance_underConcurrentAccess() {
        let cachedAdEvents = NSObject()
        let sessionObject = NSObject()
        let (viewabilityManager, wrapper) = makePreseededViewabilityManager(cachedAdEvents: cachedAdEvents, sessionObject: sessionObject)

        let viewabilityManagerBox = UncheckedSendableBox(viewabilityManager)
        let wrapperBox = UncheckedSendableBox(wrapper)

        let lock = NSLock()
        let resultsBox = UncheckedSendableBox(NSMutableArray())

        DispatchQueue.concurrentPerform(iterations: 50) { _ in
            if let result = viewabilityManagerBox.value.getAdEvents(wrapperBox.value) as AnyObject? {
                lock.lock()
                resultsBox.value.add(result)
                lock.unlock()
            }
        }

        let results = resultsBox.value.compactMap { $0 as AnyObject }
        XCTAssertFalse(results.isEmpty)
        let first = results[0]
        for item in results {
            XCTAssertTrue(item === first)
        }
    }

    // MARK: - Integration type tests (iOS 12+)

    @MainActor
    func test_getAdEvents_createsPubnativenetAdEvents_whenIntegrationTypeIsHyBid() throws {
        try skipIfUnknownIntegrationType()
        try XCTSkipIf(!isHyBidIntegration(), "This test only applies when integration type is HyBid.")
        try XCTSkipIf(NSClassFromString("OMIDPubnativenetAdEvents") == nil, "OMIDPubnativenetAdEvents is not linked in this build.")

        let viewabilityManager = makeViewabilityManager()
        let typeName = try createAdEventsAndReturnTypeName(using: viewabilityManager)
        XCTAssertEqual(typeName, "OMIDPubnativenetAdEvents")
    }

    @MainActor
    func test_getAdEvents_createsSmaatoAdEvents_whenIntegrationTypeIsSmaato() throws {
        try skipIfUnknownIntegrationType()
        try XCTSkipIf(!isSmaatoIntegration(), "This test only applies when integration type is Smaato.")
        try XCTSkipIf(NSClassFromString("OMIDSmaatoAdEvents") == nil, "OMIDSmaatoAdEvents is not linked in this build.")

        let viewabilityManager = makeViewabilityManager()
        let typeName = try createAdEventsAndReturnTypeName(using: viewabilityManager)
        XCTAssertEqual(typeName, "OMIDSmaatoAdEvents")
    }

    func test_omsdkVersionConstant_matchesBundledPubnativenetFramework() throws {
        guard let sdkClass = NSClassFromString("OMIDPubnativenetSDK") else {
            throw XCTSkip("OMIDPubnativenetSDK is not linked in this build.")
        }
        let bundledVersion = Bundle(for: sdkClass).object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
        XCTAssertEqual(HyBidConstants.HYBID_OMSDK_VERSION, bundledVersion)
    }

    func test_smaatoOmsdkVersionConstant_matchesBundledSmaatoFramework() throws {
        guard let sdkClass = NSClassFromString("OMIDSmaatoSDK") else {
            throw XCTSkip("OMIDSmaatoSDK is not linked in this build.")
        }
        let bundledVersion = Bundle(for: sdkClass).object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
        XCTAssertEqual(HyBidConstants.SMAATO_OMSDK_VERSION, bundledVersion)
    }

    func test_sharedInstance_returnsSameInstance() {
        let first = HyBidViewabilityManager.sharedInstance()
        let second = HyBidViewabilityManager.sharedInstance()
        XCTAssertTrue(first === second)
    }

    func test_init_setsViewabilityMeasurementEnabled_trueByDefault() {
        let manager = HyBidViewabilityManager()
        XCTAssertTrue(manager.viewabilityMeasurementEnabled)
    }


    func test_getOMIDJS_returnsStringOrNil_withoutCrashing() {
        let manager = makeViewabilityManager()
        _ = manager.getOMIDJS()
        XCTAssertTrue(true)
    }

    func test_isViewabilityMeasurementActivated_returnsFalse_whenDisabled() {
        let manager = makeViewabilityManager()
        manager.viewabilityMeasurementEnabled = false
        XCTAssertFalse(manager.isViewabilityMeasurementActivated)
    }

    func test_reportEvent_doesNotCrash() {
        let manager = makeViewabilityManager()
        manager.reportEvent("unit_test_event")
        XCTAssertTrue(true)
    }

    func test_getMediaEvents_returnsNil_whenWrapperSessionIsNil() {
        let manager = makeViewabilityManager()
        let wrapper = makeAdSessionWrapper(with: nil)

        let mediaEvents = manager.getMediaEvents(wrapper)
        XCTAssertNil(mediaEvents, "Expected nil MediaEvents when OMIDAdSessionWrapper.adSession is nil.")
    }

    @MainActor
    func test_getMediaEvents_returnsNonNil_withRealAdSession_whenOMSDKAvailable() throws {
        try skipIfUnknownIntegrationType()

        let manager = makeViewabilityManager()
        let session = try makeRealOMIDAdSessionAllowingMediaEvents()
        defer { session.adSession.finish() }

        _ = session.webView // keep alive

        let wrapper = makeAdSessionWrapper(with: session.adSession as AnyObject)
        let mediaEvents = manager.getMediaEvents(wrapper)

        XCTAssertNotNil(mediaEvents)
    }

    @MainActor
    func test_isViewabilityMeasurementActivated_returnsTrue_whenSDKActiveAndEnabled() throws {
        try skipIfUnknownIntegrationType()

        let viewabilityManager = makeViewabilityManager()
        viewabilityManager.viewabilityMeasurementEnabled = true

        // Ensure OMSDK becomes active by creating a real session (helper activates SDK).
        let session = try makeRealOMIDAdSession()
        defer { session.adSession.finish() }
        _ = session.webView

        XCTAssertTrue(viewabilityManager.isViewabilityMeasurementActivated)
    }

    @MainActor
    func test_partner_isNonNil_whenOMSDKIsActive() throws {
        try skipIfUnknownIntegrationType()

        let viewabilityManager = makeViewabilityManager()

        // Ensure OMID SDK is active (and partner gets initialized in activateOMSDK).
        let session = try makeRealOMIDAdSession()
        defer { session.adSession.finish() }
        _ = session.webView

        XCTAssertNotNil(viewabilityManager.partner)
    }

    @MainActor
    func test_getOMIDJS_isNonEmpty_whenRealSessionCanBeCreated() throws {
        try skipIfUnknownIntegrationType()

        let viewabilityManager = makeViewabilityManager()

        // makeRealOMIDAdSession() already SKIPs if getOMIDJS is empty/unavailable,
        // so if we reach here we can assert it’s non-empty (covers fetchOMIDJS success path).
        let session = try makeRealOMIDAdSession()
        defer { session.adSession.finish() }
        _ = session.webView

        let omidJS = viewabilityManager.getOMIDJS() ?? ""
        XCTAssertFalse(omidJS.isEmpty)
    }

    @MainActor
    func test_getMediaEvents_returnsNil_whenSessionConfigurationDisablesMediaEvents() throws {
        try skipIfUnknownIntegrationType()

        let viewabilityManager = makeViewabilityManager()

        // This helper uses `mediaEventsOwner: .noneOwner` by design.
        // getMediaEvents(...) should legitimately return nil in this scenario.
        let session = try makeRealOMIDAdSession()
        defer { session.adSession.finish() }
        _ = session.webView

        let wrapper = makeAdSessionWrapper(with: session.adSession as AnyObject)
        let mediaEvents = viewabilityManager.getMediaEvents(wrapper)

        XCTAssertNil(mediaEvents, "Expected nil MediaEvents when OMIDAdSessionConfiguration.mediaEventsOwner is .noneOwner.")
    }

    func test_reportEvent_exercisesReportingEnabledCodePath_whenEnabled() throws {
        try skipIfUnknownIntegrationType()
        try XCTSkipIf(!isHyBidIntegration(), "This test only applies when integration type is HyBid.")

        let config = HyBidSDKConfig.sharedConfig
        let originalReporting = config.reporting
        config.reporting = true
        defer { config.reporting = originalReporting }

        let viewabilityManager = makeViewabilityManager()
        viewabilityManager.reportEvent("unit_test_event_reporting_enabled_swift")

        XCTAssertTrue(true) // coverage: exercises the reporting-enabled code path
    }

    // MARK: - Native display sessions

    func test_getNativeDisplayAdSessionConfiguration_describesNativeDisplayCreative() throws {
        try skipIfUnknownIntegrationType()

        let configuration = try XCTUnwrap(makeViewabilityManager().getNativeDisplayAdSessionConfiguration() as? OMIDAdSessionConfigurationType)

        XCTAssertEqual(configuration.creativeType, .nativeDisplay)
        XCTAssertEqual(configuration.impressionType, .beginToRender)
        XCTAssertEqual(configuration.impressionOwner, .nativeOwner)
        XCTAssertEqual(configuration.mediaEventsOwner, .noneOwner)
    }

    @MainActor
    func test_createOMIDAdSessionforNative_returnsNil_whenThereAreNoVerificationScripts() throws {
        try skipIfUnknownIntegrationType()
        _ = try makeActiveViewabilityManager()

        var wrapper: HyBidOMIDAdSessionWrapper?
        let eventTypes = reportedEventTypes {
            wrapper = HyBidViewabilityNativeAdSession.sharedInstance().createOMIDAdSessionforNative(UIView(), withScript: NSMutableArray())
        }

        XCTAssertNil(wrapper, "OM SDK cannot create a native session without verification scripts.")
        XCTAssertFalse(eventTypes.contains(EventType.AD_SESSION_INITIALIZED))
    }

    @MainActor
    func test_createOMIDAdSessionforNative_createsNativeDisplaySession_withVerificationScript() throws {
        try skipIfUnknownIntegrationType()
        _ = try makeActiveViewabilityManager()
        let view = UIView()
        let scripts = NSMutableArray(object: try makeVerificationScriptResource())

        var wrapper: HyBidOMIDAdSessionWrapper?
        let eventTypes = reportedEventTypes {
            wrapper = HyBidViewabilityNativeAdSession.sharedInstance().createOMIDAdSessionforNative(view, withScript: scripts)
        }

        let adSession = try XCTUnwrap(wrapper?.adSession as? OMIDAdSessionType)
        defer { adSession.finish() }
        XCTAssertEqual(adSession.configuration.creativeType, .nativeDisplay)
        XCTAssertEqual(adSession.configuration.impressionOwner, .nativeOwner)
        XCTAssertTrue(adSession.mainAdView === view)
        XCTAssertTrue(eventTypes.contains(EventType.AD_SESSION_INITIALIZED))
    }

    // MARK: - HyBidNativeAd with a real OM session

    /// Drives the real `HyBidViewabilityNativeAdSession`, not the recording fake used in HyBidNativeAdTests.
    @MainActor
    func test_nativeAd_startTracking_createsRealNativeDisplaySession_withInjectedScript() throws {
        try skipIfUnknownIntegrationType()
        _ = try makeActiveViewabilityManager()
        let view = UIView()
        let nativeAd = try XCTUnwrap(HyBidNativeAd(ad: nil))
        nativeAd.omidVerificationScriptResources = [try makeVerificationScriptResource()]
        defer { nativeAd.stopTracking() }

        let eventTypes = reportedEventTypes {
            nativeAd.startTrackingView(view, with: nil)
        }

        let adSession = try XCTUnwrap(nativeAd.omidAdSession?.adSession as? OMIDAdSessionType)
        XCTAssertEqual(adSession.configuration.creativeType, .nativeDisplay)
        XCTAssertEqual(adSession.configuration.impressionOwner, .nativeOwner)
        XCTAssertTrue(adSession.mainAdView === view)
        XCTAssertTrue(eventTypes.contains(EventType.AD_SESSION_INITIALIZED))
        XCTAssertTrue(eventTypes.contains(EventType.AD_SESSION_STARTED))
        XCTAssertTrue(eventTypes.contains(EventType.AD_SESSION_LOADED))

        nativeAd.stopTracking()
        XCTAssertNil(nativeAd.omidAdSession)
    }

    @MainActor
    func test_nativeAd_startTrackingAnotherView_movesRealSessionToThatView() throws {
        try skipIfUnknownIntegrationType()
        _ = try makeActiveViewabilityManager()
        let first = UIView()
        let second = UIView()
        let nativeAd = try XCTUnwrap(HyBidNativeAd(ad: nil))
        nativeAd.omidVerificationScriptResources = [try makeVerificationScriptResource()]
        defer { nativeAd.stopTracking() }
        nativeAd.startTrackingView(first, with: nil)
        let adSession = try XCTUnwrap(nativeAd.omidAdSession?.adSession as? OMIDAdSessionType)

        nativeAd.startTrackingView(second, with: nil)

        XCTAssertTrue((nativeAd.omidAdSession?.adSession as? OMIDAdSessionType) === adSession, "Re-tracking must keep the session.")
        XCTAssertTrue(adSession.mainAdView === second)
    }

    @MainActor
    func test_nativeAd_startTracking_createsNoSession_withoutScripts() throws {
        try skipIfUnknownIntegrationType()
        _ = try makeActiveViewabilityManager()
        let nativeAd = try XCTUnwrap(HyBidNativeAd(ad: nil))
        defer { nativeAd.stopTracking() }

        let eventTypes = reportedEventTypes {
            nativeAd.startTrackingView(UIView(), with: nil)
        }

        XCTAssertNil(nativeAd.omidAdSession, "Production passes no verification scripts, so OM SDK creates no native session.")
        XCTAssertFalse(eventTypes.contains(EventType.AD_SESSION_INITIALIZED))
    }

    private final class NativeAdImpressionWaiter: NSObject, HyBidNativeAdDelegate {
        let impression: XCTestExpectation
        init(impression: XCTestExpectation) { self.impression = impression }
        func nativeAd(_ nativeAd: HyBidNativeAd!, impressionConfirmedWith view: UIView!) { impression.fulfill() }
        func nativeAdDidClick(_ nativeAd: HyBidNativeAd!) {}
    }

    @MainActor
    func test_nativeAd_createsNoSession_whenViewabilityMeasurementIsOff_andStillConfirmsImpression() throws {
        try skipIfUnknownIntegrationType()
        // OM SDK is active with a partner and JS, so only the switch keeps the session from being created.
        let viewabilityManager = try makeActiveViewabilityManager()
        viewabilityManager.viewabilityMeasurementEnabled = false
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 320, height: 480))
        window.isHidden = false
        windows.append(window)
        let view = UIView(frame: CGRect(x: 0, y: 0, width: 100, height: 100))
        window.addSubview(view)
        let nativeAd = try XCTUnwrap(HyBidNativeAd(ad: nil))
        nativeAd.omidVerificationScriptResources = [try makeVerificationScriptResource()]
        let publisher = NativeAdImpressionWaiter(impression: expectation(description: "impression confirmed to the publisher"))
        defer { nativeAd.stopTracking() }

        let eventTypes = reportedEventTypes {
            nativeAd.startTrackingView(view, with: publisher)
            XCTAssertNil(nativeAd.omidAdSession)
            wait(for: [publisher.impression], timeout: 10)
            nativeAd.stopTracking()
        }

        let omEventTypes: Set<String> = [
            EventType.AD_SESSION_INITIALIZED,
            EventType.AD_SESSION_STARTED,
            EventType.AD_SESSION_LOADED,
            EventType.OMID_IMPRESSION,
            EventType.AD_SESSION_STOPPED
        ]
        XCTAssertEqual(eventTypes.filter { omEventTypes.contains($0) }, [])
    }
}
