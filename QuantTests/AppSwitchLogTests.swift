import XCTest
import PostureLogic
@testable import Quant

/// Switching to another app at the desk is not a break; locking the phone and leaving is (2026-12-03).
@MainActor
final class AppSwitchLogTests: XCTestCase {

    private let t0 = Date(timeIntervalSince1970: 1_800_000_000)
    private func at(_ s: Double) -> Date { t0.addingTimeInterval(s) }

    private func metrics() -> RawMetrics {
        RawMetrics(timestamp: 0, forwardCreep: 0, headDrop: 0, shoulderRounding: 0,
                   lateralLean: 0, twist: 0, movementLevel: 0, headMovementPattern: .still)
    }

    private func feed(_ r: inout PostureLogRecorder, _ state: PostureState, _ s: Double) {
        r.notePresence(state, now: at(s))
    }

    /// Opens a metrics window at `start` and closes it at `end`, returning sinceBreakMinutes.
    private func sinceBreak(_ r: inout PostureLogRecorder, from start: Double, to end: Double) throws -> Float {
        for s in [start, end] {
            let out = r.metricsEvents(state: .good, metrics: metrics(), baselineTakenAt: at(-600),
                                      headDropLine: 0.01875, forwardCreepLine: 0.06, now: at(s))
            if let line = out.first(where: { $0.kind == "metrics" }) {
                return try XCTUnwrap(line.sinceBreakMinutes)
            }
        }
        XCTFail("no metrics line"); return -1
    }

    /// A present frame at 0, a gap of `gap` seconds with the given return, then a present frame.
    private func run(gap: Double, locked: Bool) throws -> Float {
        var r = PostureLogRecorder()
        var tracker = AppSwitchTracker()
        feed(&r, .good, 0)
        _ = tracker.didEnterBackground(at: at(1))
        if locked { tracker.protectedDataWillBecomeUnavailable() }
        let back = tracker.willEnterForeground(at: at(gap))
        if back.switched { r.bridgeGap(at: at(gap)) }
        feed(&r, .good, gap + 1)
        return try sinceBreak(&r, from: gap + 1, to: gap + 11)
    }

    func test_aFiveMinuteSwitch_isNoBreak() throws {
        let m = try run(gap: 300, locked: false)
        XCTAssertGreaterThan(m, 5)
    }

    func test_aFiveMinuteLock_isABreak() throws {
        let m = try run(gap: 300, locked: true)
        XCTAssertLessThan(m, 1)
    }

    func test_ninetySeconds_isNoBreakEitherWay() throws {
        XCTAssertGreaterThan(try run(gap: 90, locked: false), 1.5)
        XCTAssertGreaterThan(try run(gap: 90, locked: true), 1.5)
    }

    func test_anAbsenceAfterASwitch_stillBecomesABreak() throws {
        var r = PostureLogRecorder()
        feed(&r, .good, 0)
        r.bridgeGap(at: at(300))
        feed(&r, .good, 301)
        feed(&r, .absent, 302)
        feed(&r, .absent, 440)
        feed(&r, .good, 441)
        let m = try sinceBreak(&r, from: 441, to: 451)
        XCTAssertLessThan(m, 0.5)
    }

    func test_theAppLines_carryTheirFields() {
        var tracker = AppSwitchTracker()
        let bg = tracker.didEnterBackground(at: at(0))
        XCTAssertEqual(bg.kind, "app"); XCTAssertEqual(bg.value, "background")
        XCTAssertNil(bg.reason); XCTAssertNil(bg.awaySeconds)
        let fg = tracker.willEnterForeground(at: at(12.34)).event
        XCTAssertEqual(fg.kind, "app"); XCTAssertEqual(fg.value, "foreground")
        XCTAssertEqual(fg.reason, "switched"); XCTAssertEqual(fg.awaySeconds, 12.3)
        _ = tracker.didEnterBackground(at: at(20))
        tracker.protectedDataWillBecomeUnavailable()
        let locked = tracker.willEnterForeground(at: at(50)).event
        XCTAssertEqual(locked.reason, "locked"); XCTAssertEqual(locked.awaySeconds, 30)
    }

    func test_awaySecondsIsOnlyOnTheForegroundLine() throws {
        let other = PostureLogEvent(t: 1, kind: "state", value: "good")
        XCTAssertNil(other.awaySeconds)
        let json = try String(data: JSONEncoder().encode(other), encoding: .utf8) ?? ""
        XCTAssertFalse(json.contains("awaySeconds"))
    }
}
