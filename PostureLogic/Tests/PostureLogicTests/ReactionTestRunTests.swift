import XCTest
@testable import PostureLogic

/// The reaction test's rules (2026-12-02): gaps of 1 to 4 s, a 2 s window, false starts, 20 to count.
final class ReactionTestRunTests: XCTestCase {

    private func newRun(seconds: Int = 180, random: Double = 0) -> ReactionTestRun {
        ReactionTestRun(seconds: seconds, startedAt: 0, random: { random })
    }

    func test_gapsAreOneToFourSeconds() {
        XCTAssertEqual(newRun(random: 0).phase, .waiting(until: 1.0))
        guard case let .waiting(until) = newRun(random: 0.999999).phase else { return XCTFail() }
        XCTAssertLessThan(until, 4.0)
        XCTAssertGreaterThan(until, 3.99)
    }

    func test_signalShowsOnTheFirstTickAtOrPastItsTime() {
        var r = newRun()
        r.tick(at: 0.9)
        XCTAssertEqual(r.phase, .waiting(until: 1.0))
        r.tick(at: 1.03)
        XCTAssertEqual(r.phase, .showing(since: 1.03))
    }

    func test_aTapTimesTheResponse() {
        var r = newRun()
        r.tick(at: 1.0)
        r.tap(at: 1.25)
        XCTAssertEqual(r.phase, .waiting(until: 2.25))   // the next gap runs from the tap
        r.tick(at: 2.25); r.tap(at: 2.75)
        r.abort(at: 3)
        XCTAssertEqual(r.summary?.responsesMs, [250, 500])
    }

    func test_noTapInTwoSeconds_isAMiss() {
        var r = newRun()
        r.tick(at: 1.0)
        r.tick(at: 2.9)
        XCTAssertEqual(r.phase, .showing(since: 1.0))
        r.tick(at: 3.0)
        XCTAssertEqual(r.phase, .waiting(until: 4.0))    // from the timeout
        r.abort(at: 3.1)
        XCTAssertEqual(r.summary?.misses, 1)
    }

    func test_aTapWithNoSignal_isAFalseStart() {
        var r = newRun()
        r.tap(at: 0.5)
        XCTAssertEqual(r.phase, .waiting(until: 1.0))    // doesn't move the next signal
        r.abort(at: 0.6)
        XCTAssertEqual(r.summary?.falseStarts, 1)
        XCTAssertEqual(r.summary?.responsesMs, [])
    }

    func test_aTapUnderAHundredMs_isAFalseStart() {
        var r = newRun()
        r.tick(at: 1.0)
        r.tap(at: 1.099)
        r.abort(at: 1.2)
        XCTAssertEqual(r.summary?.falseStarts, 1)
        XCTAssertEqual(r.summary?.responsesMs, [])
    }

    func test_endsAtItsLength_evenMidSignal() {
        var r = ReactionTestRun(seconds: 180, startedAt: 10, random: { 0 })
        r.tick(at: 189.5)
        XCTAssertEqual(r.phase, .showing(since: 189.5))
        r.tick(at: 190)
        XCTAssertEqual(r.phase, .finished)
        XCTAssertEqual(r.summary?.misses, 0)
    }

    func test_summarySpeeds() {
        var r = newRun()
        var t = 0.0
        for ms in [200, 250, 400, 500] {
            r.tick(at: t + 1.0)
            r.tap(at: t + 1.0 + Double(ms) / 1000)
            t += 1.0 + Double(ms) / 1000
        }
        r.abort(at: t)
        XCTAssertEqual(r.summary?.responsesMs, [200, 250, 400, 500])
        XCTAssertEqual(r.summary?.meanSpeed ?? 0, 3.375, accuracy: 0.0001)
        XCTAssertEqual(r.summary?.slowestTenthSpeed ?? 0, 2.0, accuracy: 0.0001)
    }

    func test_noResponses_noSpeeds() {
        var r = newRun()
        r.abort(at: 0.5)
        XCTAssertNil(r.summary?.meanSpeed)
        XCTAssertNil(r.summary?.slowestTenthSpeed)
    }

    func test_fewerThanTwentyResponses_isIncomplete() {
        XCTAssertEqual(finished(responses: 19)?.complete, false)
        XCTAssertEqual(finished(responses: 20)?.complete, true)
    }

    func test_abort_isIncomplete_whateverTheCount() {
        var r = newRun()
        var t = 0.0
        for _ in 0..<25 { r.tick(at: t + 1); r.tap(at: t + 1.3); t += 1.3 }
        r.abort(at: t)
        XCTAssertEqual(r.phase, .finished)
        XCTAssertEqual(r.summary?.complete, false)
        XCTAssertEqual(r.summary?.responsesMs.count, 25)
        XCTAssertEqual(r.summary?.aborted, true)
    }

    /// How it ended, for the app's "Logged" screen: only Cancel or backgrounding is aborted, not a
    /// run that reached its length with too few responses.
    func test_aborted_onlyWhenCutShort() {
        XCTAssertEqual(finished(responses: 25)?.aborted, false)
        XCTAssertEqual(finished(responses: 5)?.aborted, false, "incomplete, but it ran its length")
        var r = newRun()
        r.abort(at: 179.9)
        XCTAssertEqual(r.summary?.aborted, true, "cut short in its last second")
        var ended = newRun()
        ended.tick(at: 180)
        ended.abort(at: 181)
        XCTAssertEqual(ended.summary?.aborted, false, "an abort after the end changes nothing")
    }

    func test_noSummaryUntilFinished() {
        XCTAssertNil(newRun().summary)
    }

    private func finished(responses: Int) -> ReactionTestSummary? {
        var r = newRun()
        var t = 0.0
        for _ in 0..<responses { r.tick(at: t + 1); r.tap(at: t + 1.3); t += 1.3 }
        r.tick(at: 180)
        return r.summary
    }
}
