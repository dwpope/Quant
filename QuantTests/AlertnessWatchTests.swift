import XCTest
import Combine
import PostureLogic
@testable import Quant

/// The alertness prompt and rating between phone and Watch (2026-12-02). The dictionaries are the
/// golden copies the Watch's `AlertnessRemoteTests` assert.
@MainActor
final class AlertnessWatchTests: XCTestCase {

    func test_promptMessage_goldenCopy() {
        let message = WatchConnectivityService.alertnessPromptMessage(
            open: true, id: 1_795_770_000.5, withTest: true, sentAt: Date(timeIntervalSince1970: 1_795_770_001.25))
        XCTAssertEqual(message as NSDictionary,
                       ["type": "alertnessPrompt", "open": true, "id": 1_795_770_000.5,
                        "withTest": true, "sentAt": 1_795_770_001.25] as NSDictionary)
    }

    func test_readsARating() throws {
        let report = try XCTUnwrap(WatchConnectivityService.alertnessRating(
            from: ["type": "alertnessRating", "rating": "fading", "id": 5.0, "at": 1_795_770_010.5]))
        XCTAssertEqual(report, WatchConnectivityService.AlertnessRatingReport(
            rating: .fading, id: 5, at: Date(timeIntervalSince1970: 1_795_770_010.5)))
    }

    func test_aSelfStartedRating_hasNoId() throws {
        let report = try XCTUnwrap(WatchConnectivityService.alertnessRating(
            from: ["type": "alertnessRating", "rating": "sharp", "at": 1.0]))
        XCTAssertNil(report.id)
    }

    func test_ignoresUnknownOrMalformedRatings() {
        XCTAssertNil(WatchConnectivityService.alertnessRating(
            from: ["type": "alertnessRating", "rating": "wired", "at": 1.0]))
        XCTAssertNil(WatchConnectivityService.alertnessRating(from: ["type": "alertnessRating", "rating": "ok"]))
        XCTAssertNil(WatchConnectivityService.alertnessRating(from: ["type": "mark", "rating": "ok", "at": 1.0]))
    }

    func test_readsADroppedPrompt() throws {
        let dropped = try XCTUnwrap(WatchConnectivityService.alertnessDropped(
            from: ["type": "alertnessDropped", "id": 5.0, "lateBy": 61.5]))
        XCTAssertEqual(dropped.id, 5)
        XCTAssertEqual(dropped.lateBy, 61.5)
        XCTAssertNil(WatchConnectivityService.alertnessDropped(from: ["type": "alertnessDropped", "id": 5.0]))
    }

    /// The Eating tile's mark (2026-12-02), and "lunch" from a Watch still on the old build.
    func test_eatingAndLunchAreKnownMarks() {
        XCTAssertEqual(WatchConnectivityService.sessionMark(from: ["type": "mark", "what": "eating", "at": 1.0])?.what,
                       "eating")
        XCTAssertNotNil(WatchConnectivityService.sessionMark(from: ["type": "mark", "what": "lunch", "at": 1.0]))
    }

    func test_handleReceivedMessage_publishesRatingAndDropped() {
        let service = WatchConnectivityService()
        var ratings: [WatchConnectivityService.AlertnessRatingReport] = []
        var drops: [TimeInterval] = []
        let a = service.alertnessRatingReceived.sink { ratings.append($0) }
        let b = service.alertnessPromptDropped.sink { drops.append($0.id) }
        defer { a.cancel(); b.cancel() }
        service.handleReceivedMessage(["type": "alertnessRating", "rating": "ok", "at": 1.0])
        service.handleReceivedMessage(["type": "alertnessDropped", "id": 9.0, "lateBy": 130.0])
        XCTAssertEqual(ratings.map(\.rating), [.ok])
        XCTAssertEqual(drops, [9])
    }

    // MARK: The walk line (2026-12-02 fix wave)

    /// A nudge message with its own reason, so the Watch titles it "Break" and plays no posture
    /// taps. The golden copy the Watch's `NudgeMessageTests` assert.
    func test_walkMessage_goldenCopy() {
        let message = WatchConnectivityService.walkMessage(body: "Time for a 2-minute walk?",
                                                           sentAt: Date(timeIntervalSince1970: 1_795_770_001.25))
        XCTAssertEqual(message as NSDictionary,
                       ["type": "nudge", "haptic": "notification", "body": "Time for a 2-minute walk?",
                        "reason": "walk", "sentAt": 1_795_770_001.25] as NSDictionary)
    }

    /// The Watch's reports on the walk line say so, and its log lines with them.
    func test_theWalkLinesReports_sayWalk() throws {
        let arrival = try XCTUnwrap(WatchConnectivityService.nudgeArrival(from: [
            "type": "nudgeArrived", "sentAt": 10.0, "arrivedAt": 12.0, "via": "message",
            "wristSession": false, "reason": "walk"]))
        XCTAssertEqual(arrival.reason, "walk")
        XCTAssertEqual(PostureLogRecorder.arrivalEvent(arrival).reason, "walk")
        let banner = try XCTUnwrap(WatchConnectivityService.nudgeBanner(from: [
            "type": "nudgeBanner", "sentAt": 10.0, "posted": true, "reason": "walk"]))
        XCTAssertEqual(PostureLogRecorder.bannerEvent(banner).reason, "walk")
        let times = try XCTUnwrap(WatchConnectivityService.nudgeNotificationTimes(from: [
            "type": "nudgeNotification", "sentAt": 10.0, "onScreen": false, "reason": "walk"]))
        XCTAssertEqual(PostureLogRecorder.notificationEvent(times).reason, "walk")
    }

    /// A posture nudge's reports are as they were: no reason.
    func test_aPostureNudgesReports_haveNoReason() throws {
        let arrival = try XCTUnwrap(WatchConnectivityService.nudgeArrival(from: [
            "type": "nudgeArrived", "sentAt": 10.0, "arrivedAt": 12.0, "via": "message", "wristSession": false]))
        XCTAssertNil(PostureLogRecorder.arrivalEvent(arrival).reason)
        let banner = try XCTUnwrap(WatchConnectivityService.nudgeBanner(from: [
            "type": "nudgeBanner", "sentAt": 10.0, "posted": true]))
        XCTAssertNil(PostureLogRecorder.bannerEvent(banner).reason)
        let times = try XCTUnwrap(WatchConnectivityService.nudgeNotificationTimes(from: [
            "type": "nudgeNotification", "sentAt": 10.0, "onScreen": false]))
        XCTAssertNil(PostureLogRecorder.notificationEvent(times).reason)
    }

    func test_aQueuedRating_alsoArrives() {
        let service = WatchConnectivityService()
        var ratings: [WatchConnectivityService.AlertnessRatingReport] = []
        let a = service.alertnessRatingReceived.sink { ratings.append($0) }
        defer { a.cancel() }
        service.handleQueued(["type": "alertnessRating", "rating": "sleepy", "id": 3.0, "at": 2.0])
        XCTAssertEqual(ratings.map(\.rating), [.sleepy])
    }
}
