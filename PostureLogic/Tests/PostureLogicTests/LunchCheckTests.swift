import XCTest
@testable import PostureLogic

/// When the eating check takes a photo (2026-12-02): any time of day during a session, while Dave
/// is present and no test is running, at most one per 10 minutes and 60 a day, not for 60 minutes
/// after a Yes or the Eating tile, and not for 30 minutes after a No.
final class LunchCheckTests: XCTestCase {

    /// A fixed zone so the day boundaries in these tests are the same on every machine.
    private var utc: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }
    private let day0: TimeInterval = 1_767_225_600   // 2026-01-01 00:00 UTC
    private func at(_ hour: Double, day: Int = 0) -> TimeInterval { day0 + Double(day) * 86_400 + hour * 3600 }

    private func check() -> LunchCheck { LunchCheck(calendar: utc) }

    /// Asks every 10 seconds from `from` for `seconds`; returns the times a photo was taken.
    @discardableResult
    private func run(_ c: inout LunchCheck, from: TimeInterval, for seconds: TimeInterval,
                     present: Bool = true, testRunning: Bool = false) -> [TimeInterval] {
        var taken: [TimeInterval] = []
        var t = from
        while t < from + seconds {
            if c.shouldCheck(at: t, present: present, testRunning: testRunning) { taken.append(t) }
            t += 10
        }
        return taken
    }

    // MARK: The day

    func test_anyTimeOfDay_takesAPhoto_noWindow() {
        for hour in [0.5, 7, 11, 13, 16, 22.5] {
            var c = check()
            XCTAssertTrue(c.shouldCheck(at: at(hour), present: true, testRunning: false), "at \(hour) h")
        }
    }

    func test_onePerTenMinutes() {
        var c = check()
        let taken = run(&c, from: at(12), for: 3600)
        XCTAssertEqual(taken.count, 6)
        XCTAssertEqual(zip(taken.dropFirst(), taken).map { $0 - $1 }, Array(repeating: 600, count: 5))
    }

    func test_sixtyADay() {
        var c = check()
        let taken = run(&c, from: at(0), for: 86_400)
        XCTAssertEqual(taken.count, 60)
        XCTAssertEqual(taken.last, at(0) + 59 * 600)
    }

    func test_aNewDay_resetsTheCount() {
        var c = check()
        run(&c, from: at(0), for: 86_400)
        XCTAssertTrue(c.shouldCheck(at: at(0.1, day: 1), present: true, testRunning: false))
        XCTAssertEqual(c.memory.photosToday, 1)
    }

    // MARK: Answers

    func test_yes_pausesSixtyMinutes_fromTheAnswer_andNeverEndsTheDay() {
        var c = check()
        XCTAssertTrue(c.shouldCheck(at: at(12), present: true, testRunning: false))
        c.answered(true, at: at(12) + 30)
        let taken = run(&c, from: at(12) + 600, for: 3 * 3600)
        XCTAssertEqual(taken.first, at(12) + 30 + 3600, "eating can happen again the same day")
    }

    func test_theTile_pausesSixtyMinutes_fromTheTap() {
        var c = check()
        c.confirmed(at: at(11))
        let taken = run(&c, from: at(11), for: 2 * 3600)
        XCTAssertEqual(taken.first, at(12))
    }

    func test_no_pausesThirtyMinutes_fromTheAnswer() {
        var c = check()
        XCTAssertTrue(c.shouldCheck(at: at(12), present: true, testRunning: false))
        c.answered(false, at: at(12) + 60)
        let taken = run(&c, from: at(12) + 600, for: 3600)
        XCTAssertEqual(taken.first, at(12) + 60 + 1800)
    }

    func test_aShorterPause_neverCutsALongerOneShort() {
        var c = check()
        c.confirmed(at: at(12))
        c.answered(false, at: at(12) + 60)
        XCTAssertEqual(c.memory.pausedUntil, at(12) + 3600)
    }

    // MARK: Who is there

    func test_nothingWhileAbsent_orTesting() {
        var c = check()
        XCTAssertFalse(c.shouldCheck(at: at(12), present: false, testRunning: false))
        XCTAssertFalse(c.shouldCheck(at: at(12), present: true, testRunning: true))
        XCTAssertEqual(c.memory.photosToday, 0, "a refusal takes no photo")
        XCTAssertTrue(c.shouldCheck(at: at(12) + 10, present: true, testRunning: false))
    }

    // MARK: Memory

    func test_memory_roundTrips_andCarriesTheLimits() throws {
        var c = check()
        XCTAssertTrue(c.shouldCheck(at: at(12), present: true, testRunning: false))
        c.answered(false, at: at(12))
        let data = try JSONEncoder().encode(c.memory)
        let memory = try JSONDecoder().decode(LunchCheck.Memory.self, from: data)
        XCTAssertEqual(memory, c.memory)
        XCTAssertEqual(memory.day, at(0))
        XCTAssertEqual(memory.photosToday, 1)
        XCTAssertEqual(memory.pausedUntil, at(12) + 1800)

        var relaunched = check()
        relaunched.memory = memory
        XCTAssertFalse(relaunched.shouldCheck(at: at(12) + 1790, present: true, testRunning: false))
        XCTAssertTrue(relaunched.shouldCheck(at: at(12) + 1800, present: true, testRunning: false))
    }

    func test_memory_keepsTheTenMinutesAcrossARelaunch() {
        var c = check()
        XCTAssertTrue(c.shouldCheck(at: at(12), present: true, testRunning: false))
        var relaunched = check()
        relaunched.memory = c.memory
        XCTAssertFalse(relaunched.shouldCheck(at: at(12) + 300, present: true, testRunning: false))
        XCTAssertTrue(relaunched.shouldCheck(at: at(12) + 600, present: true, testRunning: false))
    }
}
