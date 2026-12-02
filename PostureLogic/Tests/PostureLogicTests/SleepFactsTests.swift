import XCTest
@testable import PostureLogic

/// Last night's sleep from Health's asleep intervals (2026-12-02): blocks, the main sleep, naps
/// and the three-night mean, in a fixed calendar.
final class SleepFactsTests: XCTestCase {

    private var calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }()

    /// Seconds since 1970 for a UTC day and clock time.
    private func at(_ day: Int, _ hour: Double) -> TimeInterval {
        calendar.date(from: DateComponents(year: 2026, month: 12, day: day))!.timeIntervalSince1970 + hour * 3600
    }
    private func sleep(_ day: Int, _ from: Double, _ day2: Int, _ to: Double) -> SleepInterval {
        SleepInterval(start: at(day, from), end: at(day2, to))
    }

    func test_blocksUnderAnHourApart_merge() throws {
        // 23:00-02:00 and 02:30-06:30: a 30 minute gap, so one block of 7 h of asleep... minus the gap.
        let facts = try XCTUnwrap(SleepFacts.summarise(
            asleep: [sleep(1, 23, 2, 2), sleep(2, 2.5, 2, 6.5)], at: at(2, 9), calendar: calendar))
        XCTAssertEqual(facts.sleepMinutes, 7 * 60)
        XCTAssertEqual(facts.wakeAt, at(2, 6.5))
    }

    func test_aGapOfAnHour_splits() throws {
        // 4 h then a gap of exactly 60 minutes then 3.5 h: two blocks, the longer one is main.
        let facts = try XCTUnwrap(SleepFacts.summarise(
            asleep: [sleep(1, 22, 2, 2), sleep(2, 3, 2, 6.5)], at: at(2, 9), calendar: calendar))
        XCTAssertEqual(facts.sleepMinutes, 4 * 60)
        XCTAssertEqual(facts.wakeAt, at(2, 2))
    }

    func test_theLongestBlockEndingSince6pm_isTheMainSleep() throws {
        // Yesterday's 5 h nap-length-plus block ends at 17:00 (before 18:00 the previous day).
        let facts = try XCTUnwrap(SleepFacts.summarise(
            asleep: [sleep(1, 8, 1, 17), sleep(1, 23, 2, 5)], at: at(2, 9), calendar: calendar))
        XCTAssertEqual(facts.sleepMinutes, 6 * 60)
        XCTAssertEqual(facts.wakeAt, at(2, 5))
    }

    func test_napsUnderThreeHours_neverCount() {
        XCTAssertNil(SleepFacts.summarise(asleep: [sleep(2, 1, 2, 3.9)], at: at(2, 9), calendar: calendar))
        let withNap = SleepFacts.summarise(
            asleep: [sleep(1, 23, 2, 5), sleep(2, 7, 2, 9.5)], at: at(2, 10), calendar: calendar)
        XCTAssertEqual(withNap?.wakeAt, at(2, 5))
    }

    func test_threeNightAverage_usesNightsThatHaveOne() throws {
        // This morning 6 h, the night before 8 h, none the night before that, and a 9 h night
        // four mornings back that is outside the three.
        let facts = try XCTUnwrap(SleepFacts.summarise(
            asleep: [SleepInterval(start: at(1, 23), end: at(2, 5)),
                     SleepInterval(start: at(1, -2), end: at(1, 6)),
                     SleepInterval(start: at(1, -50), end: at(1, -41))],
            at: at(2, 9), calendar: calendar))
        XCTAssertEqual(facts.sleepMinutes, 360)
        XCTAssertEqual(facts.sleepAvg3Minutes, 420)
    }

    func test_noSleep_isNil() {
        XCTAssertNil(SleepFacts.summarise(asleep: [], at: at(2, 9), calendar: calendar))
    }

    func test_sleepMinutes_countsAsleepTimeNotTheGaps() throws {
        // Three samples with 20 minute gaps: 3 x 1.5 h asleep, one block 5 h long.
        let facts = try XCTUnwrap(SleepFacts.summarise(
            asleep: [sleep(1, 23, 2, 0.5), sleep(2, 0.8333333333, 2, 2.3333333333),
                     sleep(2, 2.6666666667, 2, 4.1666666667)], at: at(2, 9), calendar: calendar))
        XCTAssertEqual(facts.sleepMinutes, 270)
    }
}
