import XCTest
import PostureLogic
@testable import Quant

/// Last night's sleep from Apple Health on the "settings" line (2026-12-02): read once when a
/// session starts with the alertness check on, never in Off, and a refused or empty read leaves
/// the line out and the session alone.
@MainActor
final class SleepSettingsLineTests: XCTestCase {

    private final class FakeSleepStore: SleepHealthStore {
        var intervals: [SleepInterval] = []
        var failsToAsk = false
        private(set) var asked = 0
        private(set) var reads = 0
        func requestReadAccess() async throws {
            asked += 1
            if failsToAsk { throw NSError(domain: "Health", code: 5) }
        }
        func asleep(from start: Date, to end: Date) async throws -> [SleepInterval] {
            reads += 1
            return intervals
        }
    }

    private let keys = ["com.quant.alertnessMode", "com.quant.alertnessSessionDays",
                        "com.quant.alertnessPrompterMemory", "com.quant.alertnessOpenPrompt"]
    private var documents: URL { FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0] }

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

    private func settingsLines() -> [PostureLogEvent] {
        PostureLogStore.flushPendingWrites()
        return PostureLogStore.dayKeys().flatMap { PostureLogStore.events(dayKey: $0) }.filter { $0.kind == "settings" }
    }

    /// A night of 7 hours ending 06:00 this morning, with `now` at 9:00.
    private func night(for now: Date) -> [SleepInterval] {
        let wake = Calendar.current.date(bySettingHour: 6, minute: 0, second: 0, of: now)!.timeIntervalSince1970
        return [SleepInterval(start: wake - 7 * 3600, end: wake)]
    }

    private func start(_ mode: AlertnessMode, store: FakeSleepStore, now: Date) async {
        let model = AppModel()
        model.alertnessMode = mode
        model.sleepStore = store
        model.alertnessSessionStarted(at: now)
        await model.sleepRead?.value
    }

    private var nineAM: Date { Calendar.current.date(bySettingHour: 9, minute: 0, second: 0, of: Date())! }

    func test_aSessionStart_writesTheThreeSleepFields() async throws {
        let store = FakeSleepStore()
        store.intervals = night(for: nineAM)
        await start(.prompt, store: store, now: nineAM)
        let line = try XCTUnwrap(settingsLines().first { $0.sleepMinutes != nil })
        XCTAssertEqual(line.sleepMinutes, 420)
        XCTAssertEqual(line.sleepAvg3Minutes, 420)
        XCTAssertEqual(line.wakeAt, store.intervals[0].end)
        XCTAssertFalse(line.value.isEmpty)   // the build, as on the first line
        XCTAssertEqual(store.asked, 1)
    }

    func test_noData_writesNoSleepFields_andTheSessionStarts() async {
        let store = FakeSleepStore()
        await start(.prompt, store: store, now: nineAM)
        XCTAssertEqual(store.reads, 1)
        XCTAssertTrue(settingsLines().allSatisfy { $0.sleepMinutes == nil && $0.wakeAt == nil })
    }

    func test_aRefusedRead_writesNoSleepFields() async {
        let store = FakeSleepStore()
        store.failsToAsk = true
        store.intervals = night(for: nineAM)
        await start(.logOnly, store: store, now: nineAM)
        XCTAssertTrue(settingsLines().allSatisfy { $0.sleepMinutes == nil })
    }

    func test_inOff_theStoreIsNeverAsked() async {
        let store = FakeSleepStore()
        store.intervals = night(for: nineAM)
        await start(.off, store: store, now: nineAM)
        XCTAssertEqual(store.asked, 0)
        XCTAssertEqual(store.reads, 0)
        XCTAssertTrue(settingsLines().allSatisfy { $0.sleepMinutes == nil })
    }

    func test_aDefaultModelUnderTest_hasTheNoOpStore() {
        XCTAssertTrue(AppModel().sleepStore is NoSleepHealthStore)
    }

    func test_theSleepFields_encodeOnlyWhenPresent() throws {
        let plain = PostureLogEvent(t: 1, kind: "settings", value: "1.0 (1)")
        let json = String(data: try JSONEncoder().encode(plain), encoding: .utf8)!
        XCTAssertFalse(json.contains("sleep"))
        XCTAssertFalse(json.contains("wakeAt"))
    }
}
