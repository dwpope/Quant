import XCTest
import PostureLogic
@testable import Quant

/// The alertness check's settings (2026-12-02): the mode (Prompt by default), tests a day (4),
/// the test's length (3 min), and the days that had a session, kept across launches for the
/// two weeks of four tests a day.
@MainActor
final class AlertnessSettingTests: XCTestCase {

    private let keys = ["com.quant.alertnessMode", "com.quant.reactionTestsPerDay",
                        "com.quant.reactionTestSeconds", "com.quant.alertnessSessionDays",
                        "com.quant.alertnessPrompterMemory", "com.quant.alertnessOpenPrompt"]
    private var documents: URL { FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0] }
    private let calendar = Calendar.current
    /// Noon today.
    private let t0 = Calendar.current.date(bySettingHour: 12, minute: 0, second: 0, of: Date())!

    private func clean() {
        keys.forEach { UserDefaults.standard.removeObject(forKey: $0) }
        PostureLogStore.flushPendingWrites()
        for name in (try? FileManager.default.contentsOfDirectory(atPath: documents.path)) ?? []
        where name.hasPrefix("posture-log-") {
            try? FileManager.default.removeItem(at: documents.appendingPathComponent(name))
        }
    }

    override func setUp() { clean() }
    override func tearDown() { clean() }

    private func startOfDay(_ date: Date) -> TimeInterval { calendar.startOfDay(for: date).timeIntervalSince1970 }

    private var storedDays: [TimeInterval]? {
        UserDefaults.standard.array(forKey: "com.quant.alertnessSessionDays") as? [TimeInterval]
    }

    private func metricsLine(at t: TimeInterval) -> PostureLogEvent {
        var line = PostureLogEvent(t: t, kind: "metrics", value: "good")
        line.over = 10
        line.slouched = 0
        line.sinceBreakMinutes = 5
        return line
    }

    // MARK: - Defaults

    func test_defaults() {
        let model = AppModel()
        XCTAssertEqual(model.alertnessMode, .prompt)
        XCTAssertEqual(model.reactionTestsPerDay, 4)
        XCTAssertEqual(model.reactionTestSeconds, 180)
        XCTAssertEqual(model.alertnessPrompter.testsPerDay, 4)
        XCTAssertTrue(model.alertnessPrompter.sessionDays.isEmpty)
    }

    // MARK: - Kept across launches

    func test_mode_survivesARelaunch() {
        AppModel().alertnessMode = .logOnly
        XCTAssertEqual(AppModel().alertnessMode, .logOnly)
        AppModel().alertnessMode = .off
        XCTAssertEqual(AppModel().alertnessMode, .off)
    }

    func test_testsPerDay_survivesARelaunch_andReachesThePrompter() {
        let model = AppModel()
        model.reactionTestsPerDay = 3
        XCTAssertEqual(model.alertnessPrompter.testsPerDay, 3)
        let fresh = AppModel()
        XCTAssertEqual(fresh.reactionTestsPerDay, 3)
        XCTAssertEqual(fresh.alertnessPrompter.testsPerDay, 3)
    }

    func test_testSeconds_survivesARelaunch() {
        AppModel().reactionTestSeconds = 300
        XCTAssertEqual(AppModel().reactionTestSeconds, 300)
    }

    func test_aStoredValueOutOfRange_isTheDefault() {
        UserDefaults.standard.set(9, forKey: "com.quant.reactionTestsPerDay")
        UserDefaults.standard.set(45, forKey: "com.quant.reactionTestSeconds")
        UserDefaults.standard.set("sometimes", forKey: "com.quant.alertnessMode")
        let model = AppModel()
        XCTAssertEqual(model.reactionTestsPerDay, 4)
        XCTAssertEqual(model.reactionTestSeconds, 180)
        XCTAssertEqual(model.alertnessMode, .prompt)
    }

    // MARK: - The days that had a session

    func test_aSessionAddsToday_whichCountsFromTomorrow() {
        let model = AppModel()
        model.considerAlertness([metricsLine(at: t0.timeIntervalSince1970)], now: t0)
        XCTAssertEqual(storedDays, [startOfDay(t0)])
        XCTAssertTrue(model.alertnessPrompter.sessionDays.isEmpty, "today isn't a day before today")

        let tomorrow = t0.addingTimeInterval(86_400)
        model.considerAlertness([metricsLine(at: tomorrow.timeIntervalSince1970)], now: tomorrow)
        XCTAssertEqual(Set(storedDays ?? []), [startOfDay(t0), startOfDay(tomorrow)])
        XCTAssertEqual(model.alertnessPrompter.sessionDays, [startOfDay(t0)])
    }

    func test_sessionDays_loadAtLaunch() {
        let yesterday = startOfDay(t0.addingTimeInterval(-86_400))
        let before = startOfDay(t0.addingTimeInterval(-3 * 86_400))
        UserDefaults.standard.set([before, yesterday, startOfDay(Date())], forKey: "com.quant.alertnessSessionDays")
        let model = AppModel()
        XCTAssertEqual(model.alertnessPrompter.sessionDays, [before, yesterday])
    }

    func test_changingTheTestLength_clearsTheSessionDays() {
        let yesterday = startOfDay(t0.addingTimeInterval(-86_400))
        UserDefaults.standard.set([yesterday], forKey: "com.quant.alertnessSessionDays")
        let model = AppModel()
        XCTAssertEqual(model.alertnessPrompter.sessionDays, [yesterday])
        model.reactionTestSeconds = 180
        XCTAssertEqual(storedDays, [yesterday], "the same length changes nothing")
        model.reactionTestSeconds = 300
        XCTAssertTrue(model.alertnessPrompter.sessionDays.isEmpty)
        XCTAssertTrue((storedDays ?? []).isEmpty)
        XCTAssertTrue(AppModel().alertnessPrompter.sessionDays.isEmpty)
    }

    func test_restartingTheTwoWeeks_clearsTheSessionDays() {
        let yesterday = startOfDay(t0.addingTimeInterval(-86_400))
        UserDefaults.standard.set([yesterday], forKey: "com.quant.alertnessSessionDays")
        let model = AppModel()
        model.restartAlertnessCalibration()
        XCTAssertTrue(model.alertnessPrompter.sessionDays.isEmpty)
        XCTAssertTrue(AppModel().alertnessPrompter.sessionDays.isEmpty)
    }

    func test_off_keepsNoSessionDays() {
        let model = AppModel()
        model.alertnessMode = .off
        model.considerAlertness([metricsLine(at: t0.timeIntervalSince1970)], now: t0)
        XCTAssertNil(storedDays)
    }

    // MARK: - The settings line

    func test_theSettingsLine_saysTheAlertnessSettings() throws {
        let model = AppModel()
        model.logFrame(decision: .none, now: t0)
        func settings() -> [PostureLogEvent] {
            PostureLogStore.flushPendingWrites()
            return PostureLogStore.dayKeys().flatMap { PostureLogStore.events(dayKey: $0) }
                .filter { $0.kind == "settings" }
        }
        let first = try XCTUnwrap(settings().last)
        XCTAssertEqual(first.alertnessMode, "prompt")
        XCTAssertEqual(first.reactionTestsPerDay, 4)
        XCTAssertEqual(first.reactionTestSeconds, 180)

        model.alertnessMode = .logOnly
        model.reactionTestsPerDay = 5
        model.reactionTestSeconds = 300
        model.logFrame(decision: .none, now: t0.addingTimeInterval(1))
        let changed = try XCTUnwrap(settings().last)
        XCTAssertEqual(changed.t, t0.timeIntervalSince1970 + 1, "a change writes the line again")
        XCTAssertEqual(changed.alertnessMode, "logOnly")
        XCTAssertEqual(changed.reactionTestsPerDay, 5)
        XCTAssertEqual(changed.reactionTestSeconds, 300)
    }
}
