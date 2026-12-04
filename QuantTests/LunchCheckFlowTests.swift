import Combine
import XCTest
import PostureLogic
@testable import Quant

/// The eating check wired into the running app (2026-12-02): off by default; on, a metrics line
/// with Dave present takes a photo at most every 10 minutes, Jev's answer at 0.7 or more asks
/// "Eating?" on the Watch, and the answer, or 5 minutes without one, is logged and paces the
/// check. The Eating tile counts as a Yes.
@MainActor
final class LunchCheckFlowTests: XCTestCase {

    private let keys = ["com.quant.lunchCheckEnabled", "com.quant.lunchCheckMemory",
                        "com.quant.lunchOpenQuestion", "com.quant.lunchAnsweredIds"]
    private var documents: URL { FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0] }
    /// Noon today, so every line falls on one day.
    private let t0 = Calendar.current.date(bySettingHour: 12, minute: 0, second: 0, of: Date())!.timeIntervalSince1970

    private let photo = Data([0xFF, 0xD8, 0xFF, 0xE0, 0x00, 0x10])
    private var scheduled: [(delay: TimeInterval, action: @MainActor () -> Void)] = []
    /// What the phone told the Watch, in order.
    private var told: [(open: Bool, id: TimeInterval, sentAt: Date)] = []
    private var photosTaken = 0

    /// Answers each call with the next scripted reply; `nil` throws, as an unreachable proxy.
    private final class StubTransport: JevTransport, @unchecked Sendable {
        var replies: [(status: Int, body: String)?]
        private(set) var calls: [(url: URL, body: Data)] = []
        /// Runs while the proxy "answers": a test flips the switch here.
        var whileAnswering: (@MainActor () -> Void)?
        init(_ replies: [(status: Int, body: String)?]) { self.replies = replies }
        func post(_ body: Data, to url: URL) async throws -> (Data, Int) {
            calls.append((url, body))
            if let whileAnswering { await whileAnswering() }
            guard let reply = replies.isEmpty ? (200, #"{"eating":0.1}"#) : replies.removeFirst() else {
                throw URLError(.notConnectedToInternet)
            }
            return (Data(reply.body.utf8), reply.status)
        }
    }

    private func clean() {
        keys.forEach { UserDefaults.standard.removeObject(forKey: $0) }
        PostureLogStore.flushPendingWrites()
        for name in (try? FileManager.default.contentsOfDirectory(atPath: documents.path)) ?? []
        where name.hasPrefix("posture-log-") {
            try? FileManager.default.removeItem(at: documents.appendingPathComponent(name))
        }
    }

    override func setUp() {
        clean()
        scheduled = []
        told = []
        photosTaken = 0
    }

    override func tearDown() { clean() }

    private func makeModel(enabled: Bool = true, replies: [(status: Int, body: String)?] = []) -> (AppModel, StubTransport) {
        let model = AppModel()
        if enabled { model.lunchCheckEnabled = true }
        let transport = StubTransport(replies)
        model.jevTransport = transport
        model.takesLunchPhoto = { [unowned self] _ in
            self.photosTaken += 1
            return self.photo
        }
        model.schedulesAfter = { [unowned self] delay, action in self.scheduled.append((delay, action)) }
        model.sendsLunchQuestion = { [unowned self] _, open, id, sentAt in
            self.told.append((open, id, sentAt))
            return .message
        }
        return (model, transport)
    }

    private func runScheduled(_ delay: TimeInterval) {
        let due = scheduled.filter { $0.delay == delay }
        scheduled.removeAll { $0.delay == delay }
        due.forEach { $0.action() }
    }

    private func lines(_ kind: String) -> [PostureLogEvent] {
        PostureLogStore.flushPendingWrites()
        return PostureLogStore.dayKeys().flatMap { PostureLogStore.events(dayKey: $0) }.filter { $0.kind == kind }
    }

    private func metricsLine(at t: TimeInterval, value: String = "good") -> PostureLogEvent {
        var line = PostureLogEvent(t: t, kind: "metrics", value: value)
        line.over = 10
        line.slouched = 0
        return line
    }

    /// One metrics line at `t`, and waits for any check it started.
    private func line(_ model: AppModel, at t: TimeInterval, value: String = "good") async {
        model.considerLunch([metricsLine(at: t, value: value)], now: Date(timeIntervalSince1970: t))
        await model.lunchCheckRun?.value
    }

    /// Metrics lines every 10 s from `from` for `seconds`.
    private func feed(_ model: AppModel, from: TimeInterval, for seconds: TimeInterval) async {
        var t = from
        while t < from + seconds {
            await line(model, at: t)
            t += 10
        }
    }

    // MARK: - Off

    func test_offByDefault_sendsNothing() async {
        let (model, transport) = makeModel(enabled: false)
        XCTAssertFalse(model.lunchCheckEnabled)
        await feed(model, from: t0, for: 1800)
        XCTAssertEqual(photosTaken, 0)
        XCTAssertTrue(transport.calls.isEmpty)
        XCTAssertTrue(lines("eatingCheck").isEmpty)
    }

    func test_theSetting_isKept() {
        let (model, _) = makeModel()
        XCTAssertTrue(model.lunchCheckEnabled)
        XCTAssertEqual(UserDefaults.standard.object(forKey: "com.quant.lunchCheckEnabled") as? Bool, true)
        XCTAssertTrue(AppModel().lunchCheckEnabled)
    }

    // MARK: - The check

    func test_atOrOverTheLine_asksOnTheWatch_andLogsAsked() async throws {
        let (model, transport) = makeModel(replies: [(200, #"{"eating":0.7}"#)])
        await line(model, at: t0)

        XCTAssertEqual(transport.calls.count, 1)
        XCTAssertEqual(transport.calls.first?.url.absoluteString, "https://jev-proxy.quantaware.workers.dev/lunch")
        let body = try XCTUnwrap(try JSONSerialization.jsonObject(with: try XCTUnwrap(transport.calls.first).body)
                                 as? [String: String])
        XCTAssertEqual(body, ["image_base64": photo.base64EncodedString()])
        XCTAssertEqual(told.count, 1)
        XCTAssertEqual(told.first?.open, true)
        XCTAssertEqual(told.first?.id, t0, "the question's id is the photo's time")
        let check = try XCTUnwrap(lines("eatingCheck").first)
        XCTAssertEqual(check.t, t0)
        XCTAssertEqual(check.value, "asked")
        XCTAssertEqual(check.eating, 0.7)
        XCTAssertEqual(check.via, "message")
        XCTAssertEqual(scheduled.map(\.delay), [300])
    }

    func test_underTheLine_logsBelow_andAsksNothing() async throws {
        let (model, _) = makeModel(replies: [(200, #"{"eating":0.6912}"#)])
        await line(model, at: t0)
        XCTAssertTrue(told.isEmpty)
        let check = try XCTUnwrap(lines("eatingCheck").first)
        XCTAssertEqual(check.value, "below")
        XCTAssertEqual(check.eating, 0.69)
        XCTAssertNil(check.via)
        XCTAssertTrue(scheduled.isEmpty)
    }

    func test_aTransportError_logsFailed_andTheNextSlotTriesAgain() async throws {
        let (model, transport) = makeModel(replies: [nil, (200, #"{"eating":0.2}"#)])
        await feed(model, from: t0, for: 610)
        XCTAssertEqual(transport.calls.count, 2)
        XCTAssertEqual(lines("eatingCheck").map(\.value), ["failed", "below"])
        XCTAssertEqual(lines("eatingCheck").map(\.t), [t0, t0 + 600])
        let failed = try XCTUnwrap(lines("eatingCheck").first)
        XCTAssertNil(failed.eating)
        XCTAssertEqual(failed.reason, "unreachable")
    }

    func test_noPhoto_logsFailed_withoutCallingTheProxy() async throws {
        let (model, transport) = makeModel()
        model.takesLunchPhoto = { _ in nil }
        await line(model, at: t0)
        XCTAssertTrue(transport.calls.isEmpty)
        let failed = try XCTUnwrap(lines("eatingCheck").first)
        XCTAssertEqual(failed.value, "failed")
        XCTAssertEqual(failed.reason, "noPhoto")
    }

    func test_onePhotoPerTenMinutes_andNoneWhileAbsentOrInATest() async {
        let (model, _) = makeModel()
        await feed(model, from: t0, for: 1200)
        XCTAssertEqual(photosTaken, 2)
        await line(model, at: t0 + 1200, value: "absent")
        await line(model, at: t0 + 1210, value: PostureLogRecorder.testState)
        XCTAssertEqual(photosTaken, 2)
        await line(model, at: t0 + 1220)
        XCTAssertEqual(photosTaken, 3)
    }

    func test_onlyMetricsLines_startACheck() async {
        let (model, _) = makeModel()
        model.considerLunch([PostureLogEvent(t: t0, kind: "state", value: "good")],
                            now: Date(timeIntervalSince1970: t0))
        await model.lunchCheckRun?.value
        XCTAssertEqual(photosTaken, 0, "only metrics lines start a check")
    }

    // MARK: - Switched off mid-check (2026-12-02)

    func test_switchedOffWhileThePhotoIsTaken_sendsNothing_andAsksNothing() async {
        let (model, transport) = makeModel(replies: [(200, #"{"eating":0.9}"#)])
        model.takesLunchPhoto = { [unowned self] _ in
            self.photosTaken += 1
            model.lunchCheckEnabled = false
            return self.photo
        }
        await line(model, at: t0)
        XCTAssertEqual(photosTaken, 1)
        XCTAssertTrue(transport.calls.isEmpty, "the photo isn't sent")
        XCTAssertTrue(told.isEmpty)
        XCTAssertTrue(lines("eatingCheck").isEmpty)
    }

    func test_switchedOffWhileJevAnswers_asksNothing() async {
        let (model, transport) = makeModel(replies: [(200, #"{"eating":0.9}"#)])
        transport.whileAnswering = { model.lunchCheckEnabled = false }
        await line(model, at: t0)
        XCTAssertEqual(transport.calls.count, 1)
        XCTAssertTrue(told.isEmpty, "no \"Eating?\" once the switch is off")
        XCTAssertTrue(lines("eatingCheck").isEmpty)
        XCTAssertTrue(scheduled.isEmpty)
    }

    // MARK: - Silence (2026-12-04)

    private func cleanSilence() { UserDefaults.standard.removeObject(forKey: "com.quant.nudges.silencedUntil") }

    func test_silenced_takesNoPhoto_untilItEnds() async {
        defer { cleanSilence() }
        let (model, transport) = makeModel(replies: [(200, #"{"eating":0.2}"#)])
        model.silenceNudges(forMinutes: 30, now: Date(timeIntervalSince1970: t0))
        await line(model, at: t0 + 60)
        XCTAssertEqual(photosTaken, 0)
        XCTAssertTrue(transport.calls.isEmpty)
        await line(model, at: t0 + 1801)
        XCTAssertEqual(photosTaken, 1)
    }

    func test_silencedWhileThePhotoIsTaken_sendsNothing() async {
        defer { cleanSilence() }
        let (model, transport) = makeModel(replies: [(200, #"{"eating":0.9}"#)])
        model.takesLunchPhoto = { [unowned self] _ in
            model.silenceNudges(forMinutes: 30, now: Date(timeIntervalSince1970: self.t0))
            return self.photo
        }
        await line(model, at: t0)
        XCTAssertTrue(transport.calls.isEmpty)
        XCTAssertTrue(told.isEmpty)
    }

    func test_silencedWhileJevAnswers_asksNothing() async {
        defer { cleanSilence() }
        let (model, transport) = makeModel(replies: [(200, #"{"eating":0.9}"#)])
        let t0 = self.t0
        transport.whileAnswering = { model.silenceNudges(forMinutes: 30, now: Date(timeIntervalSince1970: t0)) }
        await line(model, at: t0)
        XCTAssertEqual(transport.calls.count, 1)
        XCTAssertTrue(told.isEmpty)
    }

    // MARK: - Answers

    private func asked(_ model: AppModel) async {
        await line(model, at: t0)
        XCTAssertEqual(told.count, 1)
    }

    func test_yes_isLoggedAtThePhoto_andPausesSixtyMinutes() async throws {
        let (model, _) = makeModel(replies: [(200, #"{"eating":0.9}"#)])
        await asked(model)
        model.receiveLunchAnswer(true, id: t0, at: Date(timeIntervalSince1970: t0 + 40))

        let answer = try XCTUnwrap(lines("eating").first)
        XCTAssertEqual(answer.value, "yes")
        XCTAssertEqual(answer.t, t0)
        XCTAssertNil(answer.reason)
        XCTAssertEqual(model.lunchCheck.memory.pausedUntil, t0 + 40 + 3600)
        XCTAssertEqual(told.count, 1, "an answered question isn't closed from the phone")
        runScheduled(300)
        XCTAssertEqual(lines("eating").count, 1, "the expiry finds nothing open")
        XCTAssertEqual(told.count, 1)
    }

    func test_no_isLogged_andPausesThirtyMinutes() async throws {
        let (model, _) = makeModel(replies: [(200, #"{"eating":0.9}"#)])
        await asked(model)
        model.receiveLunchAnswer(false, id: t0, at: Date(timeIntervalSince1970: t0 + 20))
        XCTAssertEqual(lines("eating").map(\.value), ["no"])
        XCTAssertEqual(model.lunchCheck.memory.pausedUntil, t0 + 20 + 1800)
    }

    func test_unanswered_closesOnTheWatch_afterFiveMinutes_withNoPause() async throws {
        let (model, _) = makeModel(replies: [(200, #"{"eating":0.9}"#)])
        await asked(model)
        runScheduled(300)
        XCTAssertEqual(told.count, 2)
        XCTAssertEqual(told.last?.open, false)
        XCTAssertEqual(told.last?.id, t0)
        let answer = try XCTUnwrap(lines("eating").first)
        XCTAssertEqual(answer.value, "unanswered")
        XCTAssertEqual(answer.t, t0)
        XCTAssertNil(model.lunchCheck.memory.pausedUntil)
    }

    func test_noNewPhoto_whileAQuestionIsOpen() async {
        let (model, _) = makeModel(replies: [(200, #"{"eating":0.9}"#)])
        await asked(model)
        await line(model, at: t0 + 600)
        XCTAssertEqual(photosTaken, 1)
        runScheduled(300)
        await line(model, at: t0 + 610)
        XCTAssertEqual(photosTaken, 2)
    }

    func test_aLateAnswer_isLoggedAsLate_andStillCounts() async throws {
        let (model, _) = makeModel(replies: [(200, #"{"eating":0.9}"#)])
        await asked(model)
        runScheduled(300)
        model.receiveLunchAnswer(true, id: t0, at: Date(timeIntervalSince1970: t0 + 400))
        let late = try XCTUnwrap(lines("eating").last)
        XCTAssertEqual(late.value, "yes")
        XCTAssertEqual(late.reason, "late")
        XCTAssertEqual(late.t, t0)
        XCTAssertEqual(model.lunchCheck.memory.pausedUntil, t0 + 400 + 3600)
    }

    func test_theOpenQuestion_outlastsARelaunch() async throws {
        let (model, _) = makeModel(replies: [(200, #"{"eating":0.9}"#)])
        await asked(model)
        // Kept out of the way while the relaunched model's own launch runs, as in part 1's tests.
        let stored = try XCTUnwrap(UserDefaults.standard.array(forKey: "com.quant.lunchOpenQuestion"))
        UserDefaults.standard.removeObject(forKey: "com.quant.lunchOpenQuestion")
        let (relaunched, _) = makeModel()
        UserDefaults.standard.set(stored, forKey: "com.quant.lunchOpenQuestion")
        scheduled = []
        relaunched.resumeOpenLunchQuestion(now: Date(timeIntervalSince1970: t0 + 100))
        XCTAssertEqual(scheduled.map(\.delay), [200], "the rest of its 5 minutes")
        relaunched.receiveLunchAnswer(true, id: t0, at: Date(timeIntervalSince1970: t0 + 120))
        XCTAssertNil(lines("eating").last?.reason, "on time after the relaunch")

        let (again, _) = makeModel()
        UserDefaults.standard.set(stored, forKey: "com.quant.lunchOpenQuestion")
        told = []
        again.resumeOpenLunchQuestion(now: Date(timeIntervalSince1970: t0 + 400))
        XCTAssertEqual(told.map(\.open), [false])
        XCTAssertEqual(lines("eating").last?.value, "unanswered")
        XCTAssertNil(UserDefaults.standard.object(forKey: "com.quant.lunchOpenQuestion"))
    }

    // MARK: - The Eating tile

    func test_theEatingTile_logsTile_andPausesSixtyMinutes() async throws {
        let (model, _) = makeModel()
        model.watchService.markReceived.send(SessionMarkReport(what: "eating", at: Date(timeIntervalSince1970: t0)))
        let tile = try XCTUnwrap(lines("eating").first)
        XCTAssertEqual(tile.value, "tile")
        XCTAssertEqual(tile.t, t0)
        XCTAssertEqual(lines("mark").map(\.value), ["eating"], "the mark is logged as before")
        XCTAssertEqual(model.lunchCheck.memory.pausedUntil, t0 + 3600)
        await line(model, at: t0 + 3590)
        XCTAssertEqual(photosTaken, 0)
        await line(model, at: t0 + 3600)
        XCTAssertEqual(photosTaken, 1)
    }

    func test_anOldWatchsLunchTile_countsTheSame() throws {
        let (model, _) = makeModel()
        model.watchService.markReceived.send(SessionMarkReport(what: "lunch", at: Date(timeIntervalSince1970: t0)))
        XCTAssertEqual(lines("eating").map(\.value), ["tile"])
        XCTAssertEqual(model.lunchCheck.memory.pausedUntil, t0 + 3600)
    }

    func test_otherMarks_areNotEating() {
        let (model, _) = makeModel()
        model.watchService.markReceived.send(SessionMarkReport(what: "yawning", at: Date(timeIntervalSince1970: t0)))
        XCTAssertTrue(lines("eating").isEmpty)
        XCTAssertNil(model.lunchCheck.memory.pausedUntil)
    }

    func test_thePacing_outlastsARelaunch() async {
        let (model, _) = makeModel()
        await line(model, at: t0)
        let (relaunched, _) = makeModel()
        XCTAssertEqual(relaunched.lunchCheck.memory, model.lunchCheck.memory)
    }
}
