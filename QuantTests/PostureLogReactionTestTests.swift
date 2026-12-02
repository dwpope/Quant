import XCTest
import PostureLogic
@testable import Quant

/// What the posture log says about a reaction test (2026-12-02).
@MainActor
final class PostureLogReactionTestTests: XCTestCase {

    private func summary(complete: Bool) -> ReactionTestSummary {
        ReactionTestSummary(startedAt: 500, seconds: 180, responsesMs: [200, 250, 400, 500],
                            meanSpeed: 3.375, slowestTenthSpeed: 2.0, misses: 1, falseStarts: 2,
                            complete: complete)
    }

    func test_eventCarriesEveryField() {
        let line = PostureLogEvent.reactionTestEvent(summary(complete: true), promptID: 100, selfStarted: false)
        XCTAssertEqual(line.kind, "reactionTest")
        XCTAssertEqual(line.value, "complete")
        XCTAssertEqual(line.t, 500)
        XCTAssertEqual(line.promptID, 100)
        XCTAssertEqual(line.responsesMs, [200, 250, 400, 500])
        XCTAssertEqual(line.meanSpeed, 3.375)
        XCTAssertEqual(line.slowestTenthSpeed, 2.0)
        XCTAssertEqual(line.misses, 1)
        XCTAssertEqual(line.falseStarts, 2)
        XCTAssertEqual(line.testSeconds, 180)
        XCTAssertEqual(line.selfStarted, false)
    }

    func test_incompleteSaysSo_andASelfStartedTestHasNoPrompt() {
        let line = PostureLogEvent.reactionTestEvent(summary(complete: false), promptID: nil, selfStarted: true)
        XCTAssertEqual(line.value, "incomplete")
        XCTAssertNil(line.promptID)
        XCTAssertEqual(line.selfStarted, true)
    }

    /// Cut short by Cancel or by leaving the app (2026-12-02 fix wave), apart from too few responses.
    func test_anAbortedTest_saysSo() {
        let aborted = ReactionTestSummary(startedAt: 500, seconds: 180, responsesMs: [200], meanSpeed: 5,
                                          slowestTenthSpeed: 5, misses: 0, falseStarts: 0, complete: false,
                                          aborted: true)
        XCTAssertEqual(PostureLogEvent.reactionTestEvent(aborted, promptID: nil, selfStarted: true).aborted, true)
        XCTAssertEqual(PostureLogEvent.reactionTestEvent(summary(complete: false), promptID: nil,
                                                         selfStarted: true).aborted, false)
    }

    func test_responsesAreAbsentFromEveryOtherLineKind() throws {
        let others = [
            PostureLogEvent(t: 1, kind: "state", value: "good"),
            PostureLogEvent(t: 1, kind: "nudge", value: "none"),
            PostureLogEvent.promptEvent(AlertnessPrompt(id: 1, sign: nil, withTest: true, would: false),
                                        mode: .prompt, delivery: .message),
        ]
        for line in others {
            let json = String(decoding: try JSONEncoder().encode(line), as: UTF8.self)
            for key in ["responsesMs", "meanSpeed", "slowestTenthSpeed", "misses", "falseStarts",
                        "testSeconds", "selfStarted", "aborted"] {
                XCTAssertFalse(json.contains(key), "\(line.kind) line has \(key)")
            }
        }
    }
}
