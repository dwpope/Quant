import Foundation
import Testing
@testable import QuantWatch_Watch_App

/// The walk line after a rating of Fading or Sleepy (2026-12-02 fix wave): it came as a posture
/// nudge, titled "Posture Check", shown as the last nudge and reported like one. It now has its
/// own reason. The message is the golden copy the phone's `AlertnessWatchTests` asserts.
struct WalkLineTests {

    private let walk: [String: Any] = ["type": "nudge", "haptic": "notification",
                                       "body": "Time for a 2-minute walk?", "reason": "walk",
                                       "sentAt": 1_795_770_001.25]
    private let posture: [String: Any] = ["type": "nudge", "haptic": "failure", "body": "Sit back",
                                          "reason": "forwardCreep", "repeat": 0, "sentAt": 1_795_770_001.25]

    @Test func theWalkLine_isTitledBreak_andAPostureNudgeAsBefore() {
        #expect(NudgeMessage.title(forReason: NudgeMessage.reason(from: walk)) == "Break")
        #expect(NudgeMessage.title(forReason: NudgeMessage.reason(from: posture)) == "Posture Check")
        #expect(NudgeMessage.title(forReason: nil) == "Posture Check")
        #expect(NudgeMessage.notificationContent(body: "Time for a 2-minute walk?", title: "Break").title == "Break")
    }

    @Test func theWalkLine_playsNoPostureTaps() {
        #expect(NudgeHaptics.pattern(reason: NudgeMessage.reason(from: walk), repeat: 0) == nil)
        #expect(NudgeMessage.body(from: walk) == "Time for a 2-minute walk?")
    }

    @Test func onlyTheWalkLinesReports_carryAReason() {
        #expect(NudgeMessage.reportReason(from: walk) == "walk")
        #expect(NudgeMessage.reportReason(from: posture) == nil)
    }

    @Test func itsReports_sayWalk() {
        let sent = Date(timeIntervalSince1970: 1_795_770_001.25)
        #expect(NudgeMessage.arrivalReport(sentAt: sent, arrivedAt: sent, via: "message", wristSession: false,
                                           reason: "walk")["reason"] as? String == "walk")
        #expect(NudgeMessage.bannerReport(sentAt: sent, posted: true, error: nil, authorization: .authorized,
                                          alert: .enabled, notificationCenter: .enabled,
                                          reason: "walk")["reason"] as? String == "walk")
        #expect(NudgeMessage.notificationReport(sentAt: sent, onScreen: false, offeredAfter: nil, offeredAs: nil,
                                                listedAfter: nil, datedAfter: nil,
                                                reason: "walk")["reason"] as? String == "walk")
        #expect(NudgeMessage.arrivalReport(sentAt: sent, arrivedAt: sent, via: "message",
                                           wristSession: false)["reason"] == nil, "a posture nudge's, as before")
    }

    @MainActor @Test func theWalkLine_isShownAsABreak_andIsntTheLastNudge() {
        let delegate = WatchSessionDelegate(activatesSession: false)
        delegate.showNudge(.notification, body: "Sit back", onScreen: false)
        delegate.showNudge(.notification, body: "Time for a 2-minute walk?", onScreen: true, walk: true)
        #expect(delegate.lastNudgeBody == "Sit back")
        #expect(delegate.nudgeOnScreen?.title == "Break")
        #expect(delegate.nudgeOnScreen?.body == "Time for a 2-minute walk?")
    }
}
