// 
// HyBid SDK License
//
// https://github.com/pubnative/pubnative-hybid-ios-sdk/blob/main/LICENSE
//

import Foundation

@objc
public class HyBidSessionManager: NSObject {
    @objc public static let sharedInstance = HyBidSessionManager()
    private let serialQueue = DispatchQueue(label: "com.verve.HyBid.serialQueueSessionManager")
    private var _impressionCounter: [String: Int] = [:]
    private var _sessionDuration: String = ""
    private static let biddingZoneID = ""
    private static let sessionTimeout: TimeInterval = 30 * 60

    @objc public var impressionCounter: [String: Int] {
        get { serialQueue.sync { return self._impressionCounter } }
        set { serialQueue.sync { self._impressionCounter = newValue } }
    }

    @objc public var sessionDuration: String {
        get { serialQueue.sync { return self._sessionDuration } }
        set { serialQueue.sync { self._sessionDuration = newValue } }
    }

    @objc private override init() {}

    @objc public var safeImpressionCounter: [String: Int] {
        return self.impressionCounter
    }

    @objc
    public func impressionDepth(zoneID: String?) -> Int {
        return self.impressionCounter[Self.counterKey(zoneID: zoneID)] ?? 0
    }

    private static func counterKey(zoneID: String?) -> String {
        guard let zoneID = zoneID, !zoneID.isEmpty else { return biddingZoneID }
        return zoneID
    }
    
    @objc
    public func setStartSession() {
        UserDefaults.standard.set(Date(), forKey: Common.START_SESSION_TIMESTAMP)
    }

    /// Applies the session boundary and refreshes `sessionDuration` before an ad request reads it.
    @objc
    public func refreshSession() {
        serialQueue.sync {
            let now = Date()
            self.startNewSessionIfInactive(now: now)
            self.markActivity(now: now)
        }
    }

    @objc
    public func updateSession(zoneID: String?) {
        serialQueue.sync {
            self.updateSessionOnQueue(zoneID: zoneID)
        }
    }

    private func updateSessionOnQueue(zoneID: String?) {
        let now = Date()
        self.startNewSessionIfInactive(now: now)
        self._impressionCounter[Self.counterKey(zoneID: zoneID), default: 0] += 1
        self.markActivity(now: now)
    }

    /// A session ends after `sessionTimeout` without an ad request or impression.
    private func startNewSessionIfInactive(now: Date) {
        guard let lastActivity = UserDefaults.standard.object(forKey: Common.LAST_SESSION_TIMESTAMP) as? Date,
              now.timeIntervalSince(lastActivity) >= Self.sessionTimeout else { return }
        self._impressionCounter = [:]
        UserDefaults.standard.set(now, forKey: Common.START_SESSION_TIMESTAMP)
    }

    private func markActivity(now: Date) {
        UserDefaults.standard.set(now, forKey: Common.LAST_SESSION_TIMESTAMP)
        let startTime: Date
        if let storedStartTime = UserDefaults.standard.object(forKey: Common.START_SESSION_TIMESTAMP) as? Date {
            startTime = storedStartTime
        } else {
            startTime = now
            UserDefaults.standard.set(now, forKey: Common.START_SESSION_TIMESTAMP)
        }
        let sessionDuration = max(0, now.timeIntervalSince(startTime))
        self._sessionDuration = String(Int(sessionDuration))
        UserDefaults.standard.set(sessionDuration.stringFromTimeInterval(), forKey: Common.SESSION_DURATION)
    }
    
    @objc
    public func incrementImpressionCounter(zoneID: String?) {
        let zoneID = Self.counterKey(zoneID: zoneID)
        serialQueue.async {
            if self._impressionCounter.keys.contains(zoneID) {
                if let num = self._impressionCounter[zoneID] {
                    self._impressionCounter[zoneID] = num + 1
                }
            } else {
                self._impressionCounter[zoneID] = 1
            }
        }
    }
    
    @objc
    public func sessionDuration(zoneID: String?) {
        updateSession(zoneID: zoneID)
    }
    
    @objc
    public func setAgeOfAppSinceCreated() {
        if UserDefaults.standard.object(forKey: Common.AGE_OF_APP) == nil {
            let timeStamp = String(Date().millisecondsSince1970)
            UserDefaults.standard.set(timeStamp, forKey: Common.AGE_OF_APP)
        }
    }
    
    @objc
    public func getAgeOfApp() -> String {
        let installTimeString = UserDefaults.standard.string(forKey: Common.AGE_OF_APP)
        if let installTime = installTimeString {
            if (installTime != "") {
                let time = Int64(installTime) ?? 0
                let installValue = Date(milliseconds: time)
                let timestamp = Date()
                
                return String(Calendar.current.numberOfDaysBetween(installValue, and: timestamp))
            } else {
                return "0"
            }
        } else {
            return "0"
        }
    }
}

extension Calendar {
    func numberOfDaysBetween(_ from: Date, and to: Date) -> Int {
        let numberOfDays = dateComponents([.day], from: from, to: to)
        return numberOfDays.day!
    }
}

extension Date {
    var millisecondsSince1970: Int64 {
        Int64((self.timeIntervalSince1970 * 1000.0).rounded())
    }
    
    init(milliseconds: Int64) {
        self = Date(timeIntervalSince1970: TimeInterval(milliseconds) / 1000)
    }
}

extension TimeInterval{
   
    func stringFromTimeInterval() -> String {

        let time = NSInteger(self)

        let ms = Int((self.truncatingRemainder(dividingBy: 1)) * 1000)
        let seconds = time % 60
        let minutes = (time / 60) % 60
        let hours = (time / 3600)

        return String(format: "%0.2d:%0.2d:%0.2d.%0.2d",hours,minutes,seconds,ms)

    }
}
