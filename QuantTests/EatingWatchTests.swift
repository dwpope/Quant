import Combine
import XCTest
import PostureLogic
@testable import Quant

/// The "Eating?" question and answer between phone and Watch (2026-12-02). The dictionaries are
/// the golden copies the Watch's `EatingRemoteTests` assert.
@MainActor
final class EatingWatchTests: XCTestCase {

    private let keys = ["com.quant.lunchCheckEnabled", "com.quant.lunchCheckMemory",
                        "com.quant.lunchOpenQuestion", "com.quant.lunchAnsweredIds",
                        "com.quant.tileTally"]
    private var documents: URL { FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0] }
    private let t0 = Calendar.current.date(bySettingHour: 12, minute: 0, second: 0, of: Date())!.timeIntervalSince1970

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

    private func lines(_ kind: String) -> [PostureLogEvent] {
        PostureLogStore.flushPendingWrites()
        return PostureLogStore.dayKeys().flatMap { PostureLogStore.events(dayKey: $0) }.filter { $0.kind == kind }
    }

    // MARK: Messages

    func test_questionMessage_goldenCopy() {
        let message = WatchConnectivityService.eatingQuestionMessage(
            open: true, id: 1_795_770_000.5, sentAt: Date(timeIntervalSince1970: 1_795_770_001.25))
        XCTAssertEqual(message as NSDictionary,
                       ["type": "eatingQuestion", "open": true, "id": 1_795_770_000.5,
                        "sentAt": 1_795_770_001.25] as NSDictionary)
    }

    func test_readsAnAnswer() throws {
        let yes = try XCTUnwrap(WatchConnectivityService.eatingAnswer(
            from: ["type": "eatingAnswer", "answer": "yes", "id": 5.0, "at": 1_795_770_010.5]))
        XCTAssertEqual(yes, WatchConnectivityService.EatingAnswerReport(
            eating: true, id: 5, at: Date(timeIntervalSince1970: 1_795_770_010.5)))
        let no = try XCTUnwrap(WatchConnectivityService.eatingAnswer(
            from: ["type": "eatingAnswer", "answer": "no", "id": 5.0, "at": 1.0]))
        XCTAssertFalse(no.eating)
    }

    func test_ignoresMalformedAnswers() {
        XCTAssertNil(WatchConnectivityService.eatingAnswer(
            from: ["type": "eatingAnswer", "answer": "maybe", "id": 5.0, "at": 1.0]))
        XCTAssertNil(WatchConnectivityService.eatingAnswer(from: ["type": "eatingAnswer", "answer": "yes", "at": 1.0]))
        XCTAssertNil(WatchConnectivityService.eatingAnswer(
            from: ["type": "seatAnswer", "answer": "yes", "id": 5.0, "at": 1.0]))
    }

    func test_handleReceivedMessage_andQueued_publishTheAnswer() {
        let service = WatchConnectivityService()
        var answers: [WatchConnectivityService.EatingAnswerReport] = []
        let sink = service.eatingAnswerReceived.sink { answers.append($0) }
        defer { sink.cancel() }
        service.handleReceivedMessage(["type": "eatingAnswer", "answer": "yes", "id": 5.0, "at": 1.0])
        service.handleQueued(["type": "eatingAnswer", "answer": "no", "id": 6.0, "at": 2.0])
        XCTAssertEqual(answers.map(\.eating), [true, false])
        XCTAssertEqual(answers.map(\.id), [5, 6])
    }

    func test_readsADroppedQuestion_goldenCopy() throws {
        // The Watch's `EatingRemote.droppedMessage` writes this (its EatingRemoteTests assert it).
        let dropped = try XCTUnwrap(WatchConnectivityService.eatingDropped(
            from: ["type": "eatingDropped", "id": 1_795_770_000.5, "lateBy": 130.25]))
        XCTAssertEqual(dropped.id, 1_795_770_000.5)
        XCTAssertEqual(dropped.lateBy, 130.25)
        XCTAssertNil(WatchConnectivityService.eatingDropped(from: ["type": "eatingDropped", "id": 5.0]))
        XCTAssertNil(WatchConnectivityService.eatingDropped(
            from: ["type": "alertnessDropped", "id": 5.0, "lateBy": 130.0]))
        XCTAssertNil(WatchConnectivityService.alertnessDropped(
            from: ["type": "eatingDropped", "id": 5.0, "lateBy": 130.0]))
    }

    func test_handleReceivedMessage_andQueued_publishTheDrop() {
        let service = WatchConnectivityService()
        var drops: [TimeInterval] = []
        var alertnessDrops = 0
        let sink = service.eatingQuestionDropped.sink { drops.append($0.id) }
        let other = service.alertnessPromptDropped.sink { _ in alertnessDrops += 1 }
        defer { sink.cancel(); other.cancel() }
        service.handleReceivedMessage(["type": "eatingDropped", "id": 5.0, "lateBy": 130.0])
        service.handleQueued(["type": "eatingDropped", "id": 6.0, "lateBy": 140.0])
        XCTAssertEqual(drops, [5, 6])
        XCTAssertEqual(alertnessDrops, 0)
    }

    // MARK: The default seam

    func test_theDefaultSendsLunchQuestion_goesThroughSendEatingQuestion() {
        let model = AppModel()
        let service = WatchConnectivityService()
        var sent: [[String: Any]] = []
        service.outgoingHook = { message in sent.append(message); return .message }
        let delivery = model.sendsLunchQuestion(service, true, 7.5, Date(timeIntervalSince1970: 9.25))
        XCTAssertEqual(delivery, .message)
        XCTAssertEqual(sent as [NSDictionary],
                       [["type": "eatingQuestion", "open": true, "id": 7.5, "sentAt": 9.25] as NSDictionary])
    }

    // MARK: Answers reach the check

    private func openQuestion(_ model: AppModel) async {
        model.lunchCheckEnabled = true
        model.sendsLunchQuestion = { _, _, _, _ in .message }
        model.schedulesAfter = { _, _ in }
        model.jevTransport = Stub()
        model.takesLunchPhoto = { _ in Data([0xFF, 0xD8, 0xFF, 0xE0]) }
        var line = PostureLogEvent(t: t0, kind: "metrics", value: "good")
        line.over = 10
        line.slouched = 0
        model.considerLunch([line], now: Date(timeIntervalSince1970: t0))
        await model.lunchCheckRun?.value
    }

    private final class Stub: JevTransport, @unchecked Sendable {
        func post(_ body: Data, to url: URL) async throws -> (Data, Int) {
            (Data(#"{"eating":0.9}"#.utf8), 200)
        }
    }

    func test_aYesFromTheWatch_isLogged_andPausesSixtyMinutes() async throws {
        let model = AppModel()
        await openQuestion(model)
        model.watchService.eatingAnswerReceived.send(.init(
            eating: true, id: t0, at: Date(timeIntervalSince1970: t0 + 30)))
        let yes = try XCTUnwrap(lines("eating").first)
        XCTAssertEqual(yes.value, "yes")
        XCTAssertNil(yes.reason)
        XCTAssertEqual(model.lunchCheck.memory.pausedUntil, t0 + 30 + 3600)
    }

    /// The Eating tile with the question open sends a Yes: the tile hears it was logged (2026-12-07).
    func test_aYes_confirmsTheEatingTile_aNoDoesnt() async {
        let model = AppModel()
        var sent: [String?] = []
        model.sendsTileLogged = { _, message in sent.append(message["what"] as? String) }
        await openQuestion(model)
        model.watchService.eatingAnswerReceived.send(.init(
            eating: true, id: t0, at: Date(timeIntervalSince1970: t0 + 30)))
        XCTAssertEqual(sent, ["eating"])
    }

    func test_aNoFromTheWatch_pausesThirtyMinutes() async throws {
        let model = AppModel()
        await openQuestion(model)
        model.watchService.eatingAnswerReceived.send(.init(
            eating: false, id: t0, at: Date(timeIntervalSince1970: t0 + 30)))
        XCTAssertEqual(lines("eating").first?.value, "no")
        XCTAssertEqual(model.lunchCheck.memory.pausedUntil, t0 + 30 + 1800)
    }

    func test_anAnswerWithAnUnknownId_isLoggedLate() async throws {
        let model = AppModel()
        await openQuestion(model)
        model.watchService.eatingAnswerReceived.send(.init(
            eating: true, id: t0 - 5000, at: Date(timeIntervalSince1970: t0 + 30)))
        XCTAssertEqual(lines("eating").first?.reason, "late")
        XCTAssertEqual(lines("eating").first?.t, t0 - 5000)
    }

    func test_aLateAnswer_afterTheExpiry_stillCounts() async throws {
        let model = AppModel()
        await openQuestion(model)
        model.receiveLunchAnswer(nil, id: t0, at: Date(timeIntervalSince1970: t0 + 300))
        model.watchService.eatingAnswerReceived.send(.init(
            eating: true, id: t0, at: Date(timeIntervalSince1970: t0 + 400)))
        XCTAssertEqual(lines("eating").map(\.value), ["unanswered", "yes"])
        XCTAssertEqual(lines("eating").last?.reason, "late")
        XCTAssertEqual(model.lunchCheck.memory.pausedUntil, t0 + 400 + 3600)
    }

    // MARK: Dropped on the Watch (2026-12-02)

    func test_aDroppedQuestion_isLoggedDropped_notUnanswered() async throws {
        let model = AppModel()
        var told: [Bool] = []
        await openQuestion(model)
        model.sendsLunchQuestion = { _, open, _, _ in told.append(open); return .message }
        model.watchService.eatingQuestionDropped.send((id: t0, lateBy: 130))
        let dropped = try XCTUnwrap(lines("eating").first)
        XCTAssertEqual(dropped.value, "dropped")
        XCTAssertEqual(dropped.t, t0)
        XCTAssertEqual(dropped.lateBy, 130)
        // The 5 minutes run out: nothing more, and no close for a question the Watch never showed.
        model.receiveLunchAnswer(nil, id: t0, at: Date(timeIntervalSince1970: t0 + 300))
        XCTAssertEqual(lines("eating").map(\.value), ["dropped"])
        XCTAssertTrue(told.isEmpty)
        XCTAssertNil(model.lunchCheck.memory.pausedUntil, "a drop doesn't pause the check")
    }

    func test_aDropForAQuestionNoLongerOpen_isIgnored() async throws {
        let model = AppModel()
        await openQuestion(model)
        model.receiveLunchAnswer(nil, id: t0, at: Date(timeIntervalSince1970: t0 + 300))
        model.watchService.eatingQuestionDropped.send((id: t0, lateBy: 130))
        model.watchService.eatingQuestionDropped.send((id: t0 - 999, lateBy: 130))
        XCTAssertEqual(lines("eating").map(\.value), ["unanswered"])
    }

    // MARK: Duplicates

    func test_theSameAnswerDeliveredTwice_logsOnce_andPausesOnce() async throws {
        let model = AppModel()
        await openQuestion(model)
        model.receiveLunchAnswer(true, id: t0, at: Date(timeIntervalSince1970: t0 + 30))
        model.receiveLunchAnswer(true, id: t0, at: Date(timeIntervalSince1970: t0 + 90))
        XCTAssertEqual(lines("eating").map(\.value), ["yes"])
        XCTAssertEqual(model.lunchCheck.memory.pausedUntil, t0 + 30 + 3600, "the first answer's pause stands")
    }

    func test_aYesThenANoForTheSameId_keepsTheFirst() async throws {
        let model = AppModel()
        await openQuestion(model)
        model.receiveLunchAnswer(true, id: t0, at: Date(timeIntervalSince1970: t0 + 30))
        model.receiveLunchAnswer(false, id: t0, at: Date(timeIntervalSince1970: t0 + 40))
        XCTAssertEqual(lines("eating").map(\.value), ["yes"])
        XCTAssertEqual(model.lunchCheck.memory.pausedUntil, t0 + 30 + 3600)
    }

    func test_aLateAnswerForAnUnansweredId_stillCounts_once() async throws {
        let model = AppModel()
        await openQuestion(model)
        model.receiveLunchAnswer(nil, id: t0, at: Date(timeIntervalSince1970: t0 + 300))
        model.receiveLunchAnswer(true, id: t0, at: Date(timeIntervalSince1970: t0 + 400))
        model.receiveLunchAnswer(true, id: t0, at: Date(timeIntervalSince1970: t0 + 401))
        XCTAssertEqual(lines("eating").map(\.value), ["unanswered", "yes"])
    }

    func test_theAnsweredIds_surviveARelaunch() async throws {
        let model = AppModel()
        await openQuestion(model)
        model.receiveLunchAnswer(true, id: t0, at: Date(timeIntervalSince1970: t0 + 30))
        let relaunched = AppModel()
        relaunched.receiveLunchAnswer(false, id: t0, at: Date(timeIntervalSince1970: t0 + 60))
        XCTAssertEqual(lines("eating").map(\.value), ["yes"])
    }
}
