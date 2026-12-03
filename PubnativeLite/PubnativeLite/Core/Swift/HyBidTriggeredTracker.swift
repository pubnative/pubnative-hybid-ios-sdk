//
// 
// HyBid SDK License
//
// https://github.com/pubnative/pubnative-hybid-ios-sdk/blob/main/LICENSE
//
//

private enum HyBidUserInteractionTrackers: String, CaseIterable {
    case click = "click"
    case clickTracking = "ClickTracking"
    case ctaClick = "CTAClick"
    case defaultEndCardClick = "default_endcard_click"
    case customendCardClick = "custom_endcard_click"
    case mute = "mute"
    case unmute = "unmute"
    case skip = "skip"
    case pause = "pause"
    case resume = "resume"
    case rewind = "rewind"
}

@objc
public class HyBidVASTTracker: NSObject {
    
    @objc public let type: String
    @objc public let url: String
    @objc public let beaconName: String?
    private static var triggeredTrackers = [HyBidVASTTracker]()
    private static let serialQueue = DispatchQueue(label: "com.verve.HyBid.serialQueueHyBidVASTTracker")
    public static var safeTriggeredTrackers: [HyBidVASTTracker] {
        HyBidVASTTracker.serialQueue.sync {
            return HyBidVASTTracker.triggeredTrackers
        }
    }
    
    @objc public init(type: String, url: String, beaconName: String? = nil) {
        self.type = type
        self.url = url
        self.beaconName = beaconName
    }
    
    // The tracking type of the parser Error URLs (HyBidVASTParserErrorURL), on every path that sends them.
    @objc public static let parserErrorType = "ParserError"

    // Sent every time, never de-duplicated: user interactions, and parser Error URLs. Each parser error belongs to one
    // failed response, and the list is only cleared when a player or MRAID view is made, so a response that keeps
    // failing on the ad request would otherwise report its errors once per app session.
    private var isSentEveryTime: Bool {
        if type == HyBidVASTTracker.parserErrorType { return true }
        return HyBidUserInteractionTrackers.allCases.contains { $0.rawValue == type || $0.rawValue == beaconName }
    }

    @objc public func shouldBeTriggered() -> Bool {
        if isSentEveryTime {
            return true
        }
        
        return HyBidVASTTracker.safeTriggeredTrackers.filter { $0.type == self.type &&
                                                       $0.url == self.url &&
                                                       $0.beaconName == self.beaconName }.isEmpty
    }
    
    @objc public func addToTriggeredTrackersList() {
        HyBidVASTTracker.serialQueue.async {
            
            guard !self.isSentEveryTime else { return }
            HyBidVASTTracker.triggeredTrackers.append(self)
        }
    }
    
    @objc public static func cleanTriggeredTrackersList() {
        HyBidVASTTracker.serialQueue.sync {
            HyBidVASTTracker.triggeredTrackers.removeAll()
        }
    }
}
