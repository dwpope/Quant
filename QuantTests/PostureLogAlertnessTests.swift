import XCTest
import PostureLogic
@testable import Quant

/// What the posture log says about alertness prompts and ratings (2026-12-02).
@MainActor
final class PostureLogAlertnessTests: XCTestCase {

    func test_randomPrompt_sentToTheWatch() {
        let prompt = AlertnessPrompt(id: 100, sign: nil, withTest: true, would: false)
        let line = PostureLogEvent.promptEvent(prompt, mode: .prompt, delivery: .message)
        XCTAssertEqual(line.kind, "prompt")
        XCTAssertEqual(line.value, "random")
        XCTAssertEqual(line.reason, "prompt")
        XCTAssertEqual(line.via, "message")
        XCTAssertEqual(line.promptID, 100)
        XCTAssertEqual(line.withTest, true)
        XCTAssertEqual(line.t, 100)
    }

    func test_signPrompt_namesTheSign() {
        let prompt = AlertnessPrompt(id: 100, sign: .longBlinks, withTest: false, would: false)
        XCTAssertEqual(PostureLogEvent.promptEvent(prompt, mode: .prompt, delivery: .queued).value, "longBlinks")
    }

    func test_wouldPrompt_saysWould_andHasNoVia() {
        let prompt = AlertnessPrompt(id: 100, sign: .yawns, withTest: false, would: true)
        let line = PostureLogEvent.promptEvent(prompt, mode: .logOnly, delivery: nil)
        XCTAssertEqual(line.reason, "would")
        XCTAssertNil(line.via)
    }

    /// A sign that stood but was held back by the budget or the gap (2026-12-02 fix wave).
    func test_aHeldPrompt_saysHeld() {
        let prompt = AlertnessPrompt(id: 100, sign: .slouch, withTest: false, would: true, held: true,
                                     evidence: .init(value: 0.3, level: 0.1, ratio: 2, sinceBreakMinutes: 50))
        let line = PostureLogEvent.promptEvent(prompt, mode: .prompt, delivery: nil)
        XCTAssertEqual(line.value, "slouch")
        XCTAssertEqual(line.reason, "held")
        XCTAssertNil(line.via)
    }

    /// The sign's value, its session level and the ratio line, and the time since a break
    /// (2026-12-02 fix wave), five decimals.
    func test_aSignLedPrompt_carriesItsEvidence() {
        let prompt = AlertnessPrompt(id: 100, sign: .slouch, withTest: false, would: false,
                                     evidence: .init(value: 0.312345678, level: 0.1, ratio: 1.5, sinceBreakMinutes: 50.5))
        let line = PostureLogEvent.promptEvent(prompt, mode: .prompt, delivery: .message)
        XCTAssertEqual(line.signValue, 0.31235)
        XCTAssertEqual(line.signLevel, 0.1)
        XCTAssertEqual(line.signRatio, 1.5)
        XCTAssertEqual(line.sinceBreakMinutes, 50.5)
    }

    func test_aYawnPrompt_hasNoLevelOrRatio() {
        let prompt = AlertnessPrompt(id: 100, sign: .yawns, withTest: false, would: false,
                                     evidence: .init(value: 2, level: nil, ratio: nil, sinceBreakMinutes: 12))
        let line = PostureLogEvent.promptEvent(prompt, mode: .prompt, delivery: .message)
        XCTAssertEqual(line.signValue, 2)
        XCTAssertNil(line.signLevel)
        XCTAssertNil(line.signRatio)
        XCTAssertEqual(line.sinceBreakMinutes, 12)
    }

    func test_aRandomPromptLine_hasNoEvidence() throws {
        let prompt = AlertnessPrompt(id: 100, sign: nil, withTest: true, would: false)
        let json = String(data: try JSONEncoder().encode(
            PostureLogEvent.promptEvent(prompt, mode: .prompt, delivery: .message)), encoding: .utf8) ?? ""
        for key in ["signValue", "signLevel", "signRatio", "sinceBreakMinutes"] {
            XCTAssertFalse(json.contains(key), key)
        }
    }

    func test_closedLine() {
        let line = PostureLogEvent.promptClosedEvent(id: 100, why: "dropped", lateBy: 130, at: 400)
        XCTAssertEqual(line.kind, "prompt")
        XCTAssertEqual(line.value, "closed")
        XCTAssertEqual(line.reason, "dropped")
        XCTAssertEqual(line.promptID, 100)
        XCTAssertEqual(line.lateBy, 130)
        XCTAssertEqual(line.t, 400)
        XCTAssertNil(PostureLogEvent.promptClosedEvent(id: 100, why: "unanswered", at: 400).lateBy)
    }

    func test_ratingLine_isDatedAtTheTap() {
        let report = WatchConnectivityService.AlertnessRatingReport(
            rating: .fading, id: 100, at: Date(timeIntervalSince1970: 250))
        let line = PostureLogEvent.ratingEvent(report, late: false)
        XCTAssertEqual(line.kind, "rating")
        XCTAssertEqual(line.value, "fading")
        XCTAssertEqual(line.t, 250)
        XCTAssertEqual(line.promptID, 100)
        XCTAssertNil(line.reason)
        XCTAssertEqual(PostureLogEvent.ratingEvent(report, late: true).reason, "late")
    }

    func test_selfStartedRating_hasNoPromptID() {
        let report = WatchConnectivityService.AlertnessRatingReport(
            rating: .ok, id: nil, at: Date(timeIntervalSince1970: 250))
        XCTAssertNil(PostureLogEvent.ratingEvent(report, late: false).promptID)
    }

    func test_aMetricsLine_hasNoneOfTheNewFields() throws {
        var line = PostureLogEvent(t: 1, kind: "metrics", value: "good")
        line.frames = 10
        let json = String(data: try JSONEncoder().encode(line), encoding: .utf8) ?? ""
        for key in ["promptID", "withTest", "lateBy", "signValue", "signLevel", "signRatio", "aborted"] {
            XCTAssertFalse(json.contains(key), key)
        }
    }

    func test_aPromptLine_encodesItsFields() throws {
        let prompt = AlertnessPrompt(id: 100, sign: nil, withTest: true, would: false)
        let json = String(data: try JSONEncoder().encode(
            PostureLogEvent.promptEvent(prompt, mode: .prompt, delivery: .message)), encoding: .utf8) ?? ""
        XCTAssertTrue(json.contains("\"promptID\""))
        XCTAssertTrue(json.contains("\"withTest\""))
    }
}
