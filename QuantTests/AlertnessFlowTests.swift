import Combine
import XCTest
import PostureLogic
@testable import PostureLogic   // for Pipeline.ingest, to hand the app's pipeline frames
@testable import Quant

/// The alertness check wired into the running app (2026-12-02): metrics lines feed the prompter,
/// a prompt goes to the Watch (or only to the log), it expires after 5 minutes unanswered, a
/// rating is logged and may offer the test, and after Fading or Sleepy the walk line follows.
@MainActor
final class AlertnessFlowTests: XCTestCase {

    private let keys = ["com.quant.alertnessMode", "com.quant.reactionTestsPerDay",
                        "com.quant.reactionTestSeconds", "com.quant.alertnessSessionDays",
                        "com.quant.savedBaseline", "com.quant.alertnessPrompterMemory",
                        "com.quant.alertnessOpenPrompt"]
    private var documents: URL { FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0] }
    /// Noon today, so the windows and the prompts fall on one day.
    private let t0 = Calendar.current.date(bySettingHour: 12, minute: 0, second: 0, of: Date())!

    /// The prompter's random draws, in order; 0.999 (nothing) once they run out.
    private var draws: [Double] = []
    private var scheduled: [(delay: TimeInterval, action: @MainActor () -> Void)] = []
    /// What the phone told the Watch, in order.
    private var told: [(open: Bool, prompt: AlertnessPrompt, sentAt: Date)] = []
    private var nudgeLines: [String] = []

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
        draws = []
        scheduled = []
        told = []
        nudgeLines = []
    }

    override func tearDown() { clean() }

    private func makeModel(_ mode: AlertnessMode = .prompt) -> AppModel {
        let model = AppModel()
        model.alertnessMode = mode
        // The scripted draws, with what the launch restored.
        let restored = model.alertnessPrompter
        model.alertnessPrompter = AlertnessPrompter(
            testsPerDay: restored.testsPerDay,
            random: { [unowned self] in self.draws.isEmpty ? 0.999 : self.draws.removeFirst() })
        model.alertnessPrompter.memory = restored.memory
        model.alertnessPrompter.sessionDays = restored.sessionDays
        model.schedulesAfter = { [unowned self] delay, action in self.scheduled.append((delay, action)) }
        model.sendsAlertnessPrompt = { [unowned self] _, open, prompt, sentAt in
            self.told.append((open, prompt, sentAt))
            return .message
        }
        model.sendsWalkLine = { [unowned self] _, body in
            self.nudgeLines.append(body)
            return .sent
        }
        return model
    }

    /// Runs, and forgets, what was scheduled `delay` seconds ahead.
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
        line.sinceBreakMinutes = 5
        return line
    }

    /// Metrics lines every 10 s from `from` for `seconds`; returns the next line's time.
    @discardableResult
    private func feed(_ model: AppModel, from: TimeInterval, for seconds: TimeInterval,
                      value: String = "good") -> TimeInterval {
        var t = from
        while t < from + seconds {
            model.considerAlertness([metricsLine(at: t, value: value)], now: Date(timeIntervalSince1970: t))
            t += 10
        }
        return t
    }

    /// A session from `t0` past its 15-minute wait, then one window that draws a random prompt
    /// (0.001), with a test (0.0) or without (0.9). Returns the prompt's id (its window's time).
    @discardableResult
    private func prompted(_ model: AppModel, withTest: Bool = false) -> TimeInterval {
        let t = feed(model, from: t0.timeIntervalSince1970, for: 900)
        draws = [0.001, withTest ? 0.0 : 0.9]
        model.considerAlertness([metricsLine(at: t)], now: Date(timeIntervalSince1970: t))
        return t
    }

    private func rate(_ model: AppModel, _ rating: AlertnessRating, id: TimeInterval?, at t: TimeInterval) {
        model.watchService.alertnessRatingReceived.send(
            .init(rating: rating, id: id, at: Date(timeIntervalSince1970: t)))
    }

    private func summary(at start: TimeInterval) -> ReactionTestSummary {
        ReactionTestSummary(startedAt: start, seconds: 180, responsesMs: Array(repeating: 300, count: 50),
                            meanSpeed: 3.333, slowestTenthSpeed: 3.333, misses: 0, falseStarts: 0,
                            complete: true)
    }

    // MARK: - Modes

    func test_promptMode_sendsToTheWatch_andLogsThePrompt() throws {
        let model = makeModel()
        let id = prompted(model, withTest: true)
        XCTAssertEqual(told.count, 1)
        XCTAssertEqual(told.first?.open, true)
        XCTAssertEqual(told.first?.prompt, AlertnessPrompt(id: id, sign: nil, withTest: true, would: false))
        XCTAssertEqual(told.first?.sentAt, Date(timeIntervalSince1970: id))
        let line = try XCTUnwrap(lines("prompt").first)
        XCTAssertEqual(line.value, "random")
        XCTAssertEqual(line.reason, "prompt")
        XCTAssertEqual(line.via, "message")
        XCTAssertEqual(line.promptID, id)
        XCTAssertEqual(line.withTest, true)
        XCTAssertNil(model.reactionTest, "the test is offered only after a rating")
    }

    // MARK: - Silence (2026-12-04): in a meeting, nothing is asked

    private func cleanSilence() { UserDefaults.standard.removeObject(forKey: "com.quant.nudges.silencedUntil") }

    func test_silenced_sendsNothing_andLogsThePromptAsSilenced() throws {
        defer { cleanSilence() }
        let model = makeModel()
        model.silenceNudges(forMinutes: 60, now: t0)
        let id = prompted(model, withTest: true)
        XCTAssertTrue(told.isEmpty)
        XCTAssertFalse(scheduled.contains { $0.delay == 300 }, "nothing is open, so nothing expires")
        let line = try XCTUnwrap(lines("prompt").first)
        XCTAssertEqual(line.reason, "silenced")
        XCTAssertEqual(line.promptID, id)
        XCTAssertNil(line.via)
    }

    func test_aSilencedPrompt_usesNoneOfTheDaysPrompts_butKeepsTheGap() {
        defer { cleanSilence() }
        let model = makeModel()
        model.silenceNudges(forMinutes: 60, now: t0)
        let id = prompted(model)
        XCTAssertEqual(model.alertnessPrompter.memory.randomToday, 0)
        XCTAssertEqual(model.alertnessPrompter.memory.lastPromptAt, id)
    }

    func test_afterTheSilence_promptsAreSentAgain() {
        defer { cleanSilence() }
        let model = makeModel()
        model.silenceNudges(forMinutes: 10, now: t0)
        prompted(model)   // at 15 minutes
        XCTAssertEqual(told.count, 1)
    }

    func test_silenced_holdsTheWalkLine_andLogsTheRating() {
        defer { cleanSilence() }
        let model = makeModel()
        model.silenceNudges(forMinutes: 60, now: Date())
        rate(model, .sleepy, id: nil, at: Date().timeIntervalSince1970)
        XCTAssertTrue(nudgeLines.isEmpty)
        XCTAssertEqual(lines("rating").count, 1)
        XCTAssertEqual(lines("walk").map(\.reason), ["silenced"])
    }

    func test_logOnly_sendsNothing_andLogsAWouldPrompt() throws {
        let model = makeModel(.logOnly)
        let id = prompted(model, withTest: true)
        XCTAssertTrue(told.isEmpty)
        let line = try XCTUnwrap(lines("prompt").first)
        XCTAssertEqual(line.reason, "logOnly")
        XCTAssertNil(line.via)
        XCTAssertEqual(line.promptID, id)
        XCTAssertTrue(scheduled.isEmpty, "nothing open, nothing to expire")
        XCTAssertNil(model.reactionTest)
    }

    func test_off_doesNothing() {
        let model = makeModel(.off)
        prompted(model, withTest: true)
        XCTAssertTrue(told.isEmpty)
        XCTAssertTrue(lines("prompt").isEmpty)
        XCTAssertEqual(draws.count, 2, "the prompter was never asked")
    }

    func test_aReplay_neverPrompts() {
        let model = makeModel()
        model.startReplay()
        XCTAssertTrue(model.isReplaying)
        prompted(model, withTest: true)
        XCTAssertTrue(told.isEmpty)
        XCTAssertTrue(lines("prompt").isEmpty)
        model.stopReplay()
    }

    /// Lines written while a test holds the phone are never windows: "test" ones, and any line
    /// while a test is offered or showing.
    func test_testLines_andLinesDuringATest_areSkipped() {
        let model = makeModel()
        var t = feed(model, from: t0.timeIntervalSince1970, for: 900)
        draws = [0.001, 0.9]
        model.considerAlertness([metricsLine(at: t, value: "test")], now: Date(timeIntervalSince1970: t))
        XCTAssertEqual(draws.count, 2)
        t += 10
        model.startReactionTestMyself()
        model.considerAlertness([metricsLine(at: t)], now: Date(timeIntervalSince1970: t))
        XCTAssertEqual(draws.count, 2)
        model.declineReactionTest()
        model.considerAlertness([metricsLine(at: t + 10)], now: Date(timeIntervalSince1970: t + 10))
        XCTAssertEqual(told.count, 1)
    }

    /// The camera starting is a new session: 15 minutes before a prompt, and today counts.
    func test_startingTheCamera_startsANewSession() async {
        let model = makeModel()
        model.startsCamera = { _ in }
        let now = Date().timeIntervalSince1970
        feed(model, from: now - 2000, for: 1000)
        await model.startMonitoring()
        draws = [0.001, 0.9]
        model.considerAlertness([metricsLine(at: now + 600)], now: Date(timeIntervalSince1970: now + 600))
        XCTAssertTrue(told.isEmpty, "10 minutes into the new session")
        model.considerAlertness([metricsLine(at: now + 1000)], now: Date(timeIntervalSince1970: now + 1000))
        XCTAssertEqual(told.count, 1)
        let days = UserDefaults.standard.array(forKey: "com.quant.alertnessSessionDays") as? [TimeInterval]
        XCTAssertTrue(days?.contains(Calendar.current.startOfDay(for: Date()).timeIntervalSince1970) == true)
        model.stopMonitoring()
    }

    /// An offer left to time out feeds no windows for its 5 minutes, and the session goes on:
    /// the 15-minute wait isn't started again.
    func test_anIgnoredOffer_keepsTheSession() {
        let model = makeModel()
        let start = t0.timeIntervalSince1970
        var t = feed(model, from: start, for: 600)
        model.startReactionTestMyself()
        t = feed(model, from: t, for: 300)   // skipped while offered
        runScheduled(300)
        XCTAssertNil(model.reactionTestStage)
        draws = [0.001, 0.9]
        model.considerAlertness([metricsLine(at: t + 10)], now: Date(timeIntervalSince1970: t + 10))
        XCTAssertEqual(told.count, 1, "the session's 15 minutes had passed")
    }

    /// The look-away sign only exists in Front Face; the looked-down share goes through everywhere.
    func test_theWindow_carriesTurnedShareOnlyInFrontFace() {
        var line = metricsLine(at: t0.timeIntervalSince1970)
        line.turnedShare = 0.3
        line.lookDownShare = 0.6
        XCTAssertNil(AppModel.alertnessWindow(from: line, cameraMode: .front2D).turnedShare)
        XCTAssertNil(AppModel.alertnessWindow(from: line, cameraMode: .rearDepth).turnedShare)
        let face = AppModel.alertnessWindow(from: line, cameraMode: .frontFace)
        XCTAssertEqual(face.turnedShare, 0.3)
        XCTAssertEqual(AppModel.alertnessWindow(from: line, cameraMode: .front2D).lookDownShare, 0.6)
        XCTAssertNil(AppModel.alertnessWindow(from: metricsLine(at: 0), cameraMode: .frontFace).lookDownShare)
    }

    /// The posture log's own metrics lines reach the prompter, absent ones as absences.
    func test_theLogsMetricsLines_feedThePrompter() throws {
        let model = makeModel()
        model.adoptBaseline(Baseline(
            timestamp: Date(), shoulderMidpoint: SIMD3<Float>(0, 0, 0), headPosition: SIMD3<Float>(0, 1.0, 0),
            torsoAngle: 5, shoulderTwist: 2, shoulderWidth: 0.2, depthAvailable: false))
        let pipeline = model.pipeline
        let frameStart = Date().timeIntervalSince1970
        for i in 0..<30 {
            let t = frameStart + Double(i) / 10
            pipeline.ingest(PoseSample(
                timestamp: t, depthMode: .twoDOnly,
                headPosition: SIMD3<Float>(0, 1.0, 0), shoulderMidpoint: SIMD3<Float>(0, 0, 0),
                leftShoulder: SIMD3<Float>(-0.5, 0, 0), rightShoulder: SIMD3<Float>(0.5, 0, 0),
                torsoAngle: 5, headForwardOffset: 0.01, shoulderTwist: 2,
                shoulderWidthRaw: 0.2, trackingQuality: .good, headYaw: 0, neckHeight: 0),
                            quality: .good, at: t)
        }
        XCTAssertEqual(model.postureState, .good)
        let start = Date().addingTimeInterval(5)
        var s: TimeInterval = 0
        while s <= 905 {
            model.logFrame(decision: .none, now: start.addingTimeInterval(s))
            s += 5
        }
        XCTAssertTrue(told.isEmpty, "inside the 15 minutes")
        draws = [0.001, 0.9]
        model.logFrame(decision: .none, now: start.addingTimeInterval(910))
        model.logFrame(decision: .none, now: start.addingTimeInterval(915))
        XCTAssertEqual(told.count, 1)
        XCTAssertNotNil(lines("prompt").first)
    }

    // MARK: - Unanswered, dropped

    func test_unanswered_closesAfterFiveMinutes_andKeepsItsBudget() throws {
        let model = makeModel()
        let id = prompted(model)
        XCTAssertEqual(scheduled.map(\.delay), [300])
        runScheduled(300)
        XCTAssertEqual(told.count, 2)
        XCTAssertEqual(told.last?.open, false)
        XCTAssertEqual(told.last?.prompt.id, id)
        let closed = try XCTUnwrap(lines("prompt").last)
        XCTAssertEqual(closed.value, "closed")
        XCTAssertEqual(closed.reason, "unanswered")
        XCTAssertEqual(closed.promptID, id)
        XCTAssertEqual(closed.t, id + 300)
        // It counted: no other prompt for 30 minutes.
        draws = Array(repeating: 0.0, count: 400)
        feed(model, from: id + 10, for: 1780)
        XCTAssertEqual(told.count, 2)
    }

    func test_aDroppedPrompt_isLogged() throws {
        let model = makeModel()
        let id = prompted(model)
        model.watchService.alertnessPromptDropped.send((id: id, lateBy: 130))
        let closed = try XCTUnwrap(lines("prompt").last)
        XCTAssertEqual(closed.value, "closed")
        XCTAssertEqual(closed.reason, "dropped")
        XCTAssertEqual(closed.lateBy, 130)
        XCTAssertEqual(closed.promptID, id)
        // Closed already: the 5 minutes send nothing, and a rating for it is late.
        runScheduled(300)
        XCTAssertEqual(told.count, 1)
        rate(model, .ok, id: id, at: id + 200)
        XCTAssertEqual(lines("rating").last?.reason, "late")
    }

    // MARK: - Ratings

    func test_aRating_isLogged_andOffersTheTest_whenThePromptCarriedOne() throws {
        let model = makeModel()
        model.reactionTestSeconds = 300
        let id = prompted(model, withTest: true)
        rate(model, .ok, id: id, at: id + 40)
        let rating = try XCTUnwrap(lines("rating").first)
        XCTAssertEqual(rating.value, "ok")
        XCTAssertEqual(rating.promptID, id)
        XCTAssertEqual(rating.t, id + 40)
        XCTAssertNil(rating.reason)
        let closed = try XCTUnwrap(lines("prompt").last)
        XCTAssertEqual(closed.reason, "answered")
        XCTAssertEqual(closed.promptID, id)
        XCTAssertEqual(model.reactionTest?.promptID, id)
        XCTAssertEqual(model.reactionTest?.seconds, 300)
        XCTAssertEqual(model.reactionTestStage, .offered)
        XCTAssertEqual(told.count, 1, "no close after a rating: the Watch says \"Test ready on your phone\"")
        // The prompt's 5 minutes find it answered.
        runScheduled(300)
        XCTAssertEqual(told.count, 1)
        XCTAssertFalse(lines("prompt").contains { $0.reason == "unanswered" })
    }

    func test_aRatingWithoutATest_offersNone() {
        let model = makeModel()
        let id = prompted(model, withTest: false)
        rate(model, .sharp, id: id, at: id + 20)
        XCTAssertNil(model.reactionTest)
        XCTAssertEqual(lines("rating").first?.value, "sharp")
    }

    func test_aLateRating_isLoggedLate_andOffersNoTest() throws {
        let model = makeModel()
        let id = prompted(model, withTest: true)
        runScheduled(300)
        rate(model, .ok, id: id, at: id + 320)
        let rating = try XCTUnwrap(lines("rating").first)
        XCTAssertEqual(rating.reason, "late")
        XCTAssertEqual(rating.promptID, id)
        XCTAssertNil(model.reactionTest)
        // One the phone never sent is late too.
        rate(model, .sharp, id: 42, at: id + 330)
        XCTAssertEqual(lines("rating").last?.reason, "late")
        XCTAssertNil(model.reactionTest)
    }

    func test_aSecondRating_forAnAnsweredPrompt_isLate() {
        let model = makeModel()
        let id = prompted(model, withTest: false)
        rate(model, .ok, id: id, at: id + 20)
        rate(model, .fading, id: id, at: id + 25)
        XCTAssertEqual(lines("rating").map(\.reason), [nil, "late"])
    }

    /// A prompt-led test that can't be offered (one already open) is logged, not lost.
    func test_aTestThatCantBeOffered_isLoggedBusy() throws {
        let model = makeModel()
        let id = prompted(model, withTest: true)
        model.startReactionTestMyself()
        XCTAssertNotNil(model.reactionTest)
        rate(model, .ok, id: id, at: id + 20)
        let busy = try XCTUnwrap(lines("prompt").last)
        XCTAssertEqual(busy.value, "closed")
        XCTAssertEqual(busy.reason, "testBusy")
        XCTAssertEqual(busy.promptID, id)
        let offer = try XCTUnwrap(model.reactionTest, "the self-started offer stays")
        XCTAssertNil(offer.promptID)
    }

    func test_aSelfStartedRating_isLogged_andOffersNothing() throws {
        let model = makeModel()
        rate(model, .ok, id: nil, at: t0.timeIntervalSince1970)
        let rating = try XCTUnwrap(lines("rating").first)
        XCTAssertEqual(rating.value, "ok")
        XCTAssertNil(rating.promptID)
        XCTAssertNil(rating.reason)
        XCTAssertNil(model.reactionTest)
        XCTAssertTrue(nudgeLines.isEmpty)
        // Fading or Sleepy: the walk line, never a test.
        rate(model, .sleepy, id: nil, at: t0.timeIntervalSince1970 + 60)
        XCTAssertNil(model.reactionTest)
        XCTAssertEqual(nudgeLines, ["Time for a 2-minute walk?"])
    }

    // MARK: - The walk line

    func test_fadingOrSleepy_sendsTheWalkLine() throws {
        // No test: straight after the rating.
        do {
            let model = makeModel()
            let id = prompted(model, withTest: false)
            rate(model, .fading, id: id, at: id + 30)
            XCTAssertEqual(nudgeLines, ["Time for a 2-minute walk?"])
            let walk = try XCTUnwrap(lines("walk").first)
            XCTAssertEqual(walk.value, "sent")
        }
        // A test: after it finishes. (Each block is a fresh day: the last one's prompt is remembered.)
        clean()
        nudgeLines = []
        do {
            let model = makeModel()
            let id = prompted(model, withTest: true)
            rate(model, .sleepy, id: id, at: id + 30)
            XCTAssertTrue(nudgeLines.isEmpty, "not while the test is on offer")
            let started = Date(timeIntervalSince1970: id + 60)
            model.startReactionTest(now: started)
            XCTAssertTrue(nudgeLines.isEmpty)
            model.finishReactionTest(summary(at: id + 60), now: started.addingTimeInterval(180))
            XCTAssertEqual(nudgeLines, ["Time for a 2-minute walk?"])
        }
        // A test declined with "Not now": the line, at the decline (2026-12-02 fix wave).
        clean()
        nudgeLines = []
        do {
            let model = makeModel()
            let id = prompted(model, withTest: true)
            rate(model, .fading, id: id, at: id + 30)
            XCTAssertTrue(nudgeLines.isEmpty)
            model.declineReactionTest(now: Date(timeIntervalSince1970: id + 45))
            XCTAssertEqual(nudgeLines, ["Time for a 2-minute walk?"])
            XCTAssertEqual(lines("walk").first?.t, id + 45)
        }
        // Or left for its 5 minutes: the line, then.
        clean()
        nudgeLines = []
        do {
            let model = makeModel()
            let id = prompted(model, withTest: true)
            rate(model, .sleepy, id: id, at: id + 30)
            runScheduled(300)
            XCTAssertNil(model.reactionTest)
            XCTAssertEqual(nudgeLines, ["Time for a 2-minute walk?"])
        }
    }

    /// Sharp or OK, then the test declined: still no line.
    func test_sharpOrOK_thenDeclined_sendsNoLine() {
        let model = makeModel()
        let id = prompted(model, withTest: true)
        rate(model, .ok, id: id, at: id + 30)
        model.declineReactionTest()
        XCTAssertTrue(nudgeLines.isEmpty)
    }

    func test_sharpOrOK_sendsNoLine() {
        for (rating, withTest) in [(AlertnessRating.sharp, false), (.ok, false), (.sharp, true), (.ok, true)] {
            let model = makeModel()
            let id = prompted(model, withTest: withTest)
            rate(model, rating, id: id, at: id + 30)
            if withTest {
                model.startReactionTest(now: Date(timeIntervalSince1970: id + 60))
                model.finishReactionTest(summary(at: id + 60), now: Date(timeIntervalSince1970: id + 240))
            }
            draws = []
            scheduled = []
            told = []
            clean()
        }
        XCTAssertTrue(nudgeLines.isEmpty)
    }

    // MARK: - Starting a test himself

    func test_startATestNow_offersASelfStartedTest_ofTheSetLength() throws {
        let model = makeModel()
        model.reactionTestSeconds = 300
        model.startReactionTestMyself()
        let offer = try XCTUnwrap(model.reactionTest)
        XCTAssertEqual(model.reactionTestStage, .offered)
        XCTAssertNil(offer.promptID)
        XCTAssertEqual(offer.seconds, 300)
    }

    /// Outside the daily limit: a complete self-started test leaves the day's tests as they were.
    func test_aSelfStartedTest_usesNoneOfTodaysTests() {
        let model = makeModel()
        model.reactionTestsPerDay = 3
        model.alertnessPrompter = AlertnessPrompter(
            testsPerDay: 1, random: { [unowned self] in self.draws.isEmpty ? 0.999 : self.draws.removeFirst() })
        model.startReactionTestMyself()
        let start = t0.addingTimeInterval(-60)
        model.startReactionTest(now: start)
        model.finishReactionTest(summary(at: start.timeIntervalSince1970), now: start.addingTimeInterval(180))
        // No stand to answer: the 5 minutes give up, and judging resumes.
        runScheduled(2)
        runScheduled(300)
        XCTAssertNil(model.reactionTestStage)
        prompted(model, withTest: true)
        XCTAssertEqual(told.first?.prompt.withTest, true, "the day's one test is still there")
    }

    // MARK: - Off and Log only hold everything back

    func test_offOrLogOnly_holdsTheWalkLine_andLogsTheRating() throws {
        for mode in [AlertnessMode.off, .logOnly] {
            let model = makeModel(mode)
            rate(model, .sleepy, id: nil, at: t0.timeIntervalSince1970)
            XCTAssertTrue(nudgeLines.isEmpty, "\(mode)")
            XCTAssertEqual(lines("rating").last?.value, "sleepy")
            let walk = try XCTUnwrap(lines("walk").last)
            XCTAssertEqual(walk.reason, "held")
            XCTAssertEqual(walk.value, mode.rawValue)
            clean()
        }
    }

    /// A prompt sent in Prompt, answered after a switch to Off: logged, and no test offered.
    func test_aRatingAfterSwitchingOff_offersNoTest() throws {
        let model = makeModel()
        let id = prompted(model, withTest: true)
        model.alertnessMode = .off
        rate(model, .fading, id: id, at: id + 30)
        XCTAssertNil(model.reactionTest)
        XCTAssertEqual(lines("rating").first?.reason, nil)
        XCTAssertTrue(nudgeLines.isEmpty)
        XCTAssertEqual(lines("walk").first?.reason, "held")
    }

    // MARK: - Across a relaunch

    func test_aRelaunch_keepsTheBudget() {
        let first = makeModel()
        let id = prompted(first)
        XCTAssertEqual(AppModel().alertnessPrompter.memory.randomToday, 1)
        let model = makeModel()
        draws = Array(repeating: 0.0, count: 400)
        feed(model, from: id + 10, for: 1780)
        XCTAssertEqual(told.count, 1, "no second prompt inside 30 minutes of the first")
    }

    func test_aRelaunch_closesAnOpenPromptPastItsFiveMinutes() throws {
        let first = makeModel()
        let id = prompted(first, withTest: true)
        let stored = try XCTUnwrap(UserDefaults.standard.data(forKey: "com.quant.alertnessOpenPrompt"))
        UserDefaults.standard.removeObject(forKey: "com.quant.alertnessOpenPrompt")
        let model = makeModel()
        UserDefaults.standard.set(stored, forKey: "com.quant.alertnessOpenPrompt")
        told = []
        model.resumeOpenAlertnessPrompt(now: Date(timeIntervalSince1970: id + 400))
        XCTAssertEqual(told.map(\.open), [false])
        XCTAssertEqual(told.first?.prompt.id, id)
        let closed = try XCTUnwrap(lines("prompt").last)
        XCTAssertEqual(closed.reason, "unanswered")
        XCTAssertEqual(closed.t, id + 300)
        XCTAssertNil(UserDefaults.standard.data(forKey: "com.quant.alertnessOpenPrompt"))
        rate(model, .ok, id: id, at: id + 410)
        XCTAssertEqual(lines("rating").last?.reason, "late")
    }

    func test_aRelaunch_keepsAFreshOpenPrompt() throws {
        let first = makeModel()
        let id = prompted(first, withTest: true)
        let stored = try XCTUnwrap(UserDefaults.standard.data(forKey: "com.quant.alertnessOpenPrompt"))
        UserDefaults.standard.removeObject(forKey: "com.quant.alertnessOpenPrompt")

        // Answered on time after the relaunch: not late, and the test is offered.
        do {
            let model = makeModel()
            UserDefaults.standard.set(stored, forKey: "com.quant.alertnessOpenPrompt")
            scheduled = []
            model.resumeOpenAlertnessPrompt(now: Date(timeIntervalSince1970: id + 100))
            XCTAssertEqual(scheduled.map(\.delay), [200], "the rest of its 5 minutes")
            rate(model, .ok, id: id, at: id + 120)
            XCTAssertEqual(lines("rating").last?.reason, nil)
            XCTAssertEqual(model.reactionTest?.promptID, id)
        }
        // Left unanswered: still closes when its 5 minutes are up.
        do {
            let model = makeModel()
            UserDefaults.standard.set(stored, forKey: "com.quant.alertnessOpenPrompt")
            scheduled = []
            told = []
            model.resumeOpenAlertnessPrompt(now: Date(timeIntervalSince1970: id + 100))
            XCTAssertTrue(told.isEmpty)
            runScheduled(200)
            XCTAssertEqual(told.map(\.open), [false])
            XCTAssertEqual(lines("prompt").last?.reason, "unanswered")
        }
    }

    /// At launch: a prompt left open past its 5 minutes is closed and logged unanswered.
    func test_theLaunchItself_closesAStalePrompt() throws {
        let sentAt = Date().addingTimeInterval(-1000).timeIntervalSince1970
        let stored = try JSONEncoder().encode(AppModel.StoredAlertnessPrompt(id: sentAt, withTest: false, sentAt: sentAt))
        UserDefaults.standard.set(stored, forKey: "com.quant.alertnessOpenPrompt")
        _ = AppModel()
        XCTAssertNil(UserDefaults.standard.data(forKey: "com.quant.alertnessOpenPrompt"))
        let closed = try XCTUnwrap(lines("prompt").last)
        XCTAssertEqual(closed.reason, "unanswered")
        XCTAssertEqual(closed.promptID, sentAt)
    }
}
