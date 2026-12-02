import XCTest
import PostureLogic
@testable import PostureLogic   // for Pipeline.ingest, to hand the app's pipeline frames
@testable import Quant

/// A reaction test interrupts the session (2026-12-02): the phone is also the camera, so judging
/// stops from Start until the phone is back on its stand and recalibrated, or for 5 minutes if
/// it never goes back.
@MainActor
final class ReactionTestSessionTests: XCTestCase {

    /// Upright on its stand, and laid flat on the desk.
    nonisolated private static let onTheStand = StandReturnDetector.Gravity(x: 0, y: -0.94, z: -0.34)
    nonisolated private static let flat = StandReturnDetector.Gravity(x: 0, y: 0, z: -1)

    /// The device's motion, sent by hand.
    private final class FakeStillness: DeviceStillnessSource {
        private var handler: ((Double, Double, StandReturnDetector.Gravity, TimeInterval) -> Void)?
        private var gravityReader: ((StandReturnDetector.Gravity) -> Void)?
        private(set) var starts = 0
        private(set) var stops = 0
        private(set) var gravityReads = 0
        var running: Bool { handler != nil }

        func start(_ handler: @escaping (Double, Double, StandReturnDetector.Gravity, TimeInterval) -> Void) {
            starts += 1
            self.handler = handler
        }

        func stop() {
            stops += 1
            handler = nil
        }

        func readGravity(_ handler: @escaping (StandReturnDetector.Gravity) -> Void) {
            gravityReads += 1
            gravityReader = handler
        }

        /// Answers the gravity read, once.
        func answerGravity(_ gravity: StandReturnDetector.Gravity) {
            gravityReader?(gravity)
            gravityReader = nil
        }

        /// Samples at 10 Hz from `from` for `seconds`.
        func send(from: TimeInterval, for seconds: TimeInterval, still: Bool,
                  gravity: StandReturnDetector.Gravity = ReactionTestSessionTests.onTheStand) {
            for i in 0..<Int((seconds * 10).rounded()) {
                handler?(still ? 0.01 : 0.4, still ? 0.005 : 0.1, gravity, from + Double(i) / 10)
            }
        }
    }

    private let baselineKey = "com.quant.savedBaseline"
    private var documents: URL { FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0] }
    /// Noon today, so a test and the windows after it fall on one day.
    private let t0 = Calendar.current.date(bySettingHour: 12, minute: 0, second: 0, of: Date())!
    private var scheduled: [(delay: TimeInterval, action: @MainActor () -> Void)] = []
    private var draws: [Double] = []

    private func clean() {
        PostureLogStore.flushPendingWrites()
        for name in (try? FileManager.default.contentsOfDirectory(atPath: documents.path)) ?? []
        where name.hasPrefix("posture-log-") {
            try? FileManager.default.removeItem(at: documents.appendingPathComponent(name))
        }
        UserDefaults.standard.removeObject(forKey: baselineKey)
        // A prompt-led test saves the prompter's memory; none is carried to the next test.
        UserDefaults.standard.removeObject(forKey: "com.quant.alertnessPrompterMemory")
    }

    override func setUp() {
        clean()
        scheduled = []
        draws = []
    }

    override func tearDown() {
        clean()
    }

    private func baseline() -> Baseline {
        Baseline(timestamp: Date(), shoulderMidpoint: SIMD3<Float>(0, 0, 0), headPosition: SIMD3<Float>(0, 1.0, 0),
                 torsoAngle: 5, shoulderTwist: 2, shoulderWidth: 0.2, depthAvailable: false)
    }

    /// A calibrated model with a fake motion source and a scheduler that waits for `runScheduled`.
    private func makeModel() -> (AppModel, FakeStillness) {
        let model = AppModel()
        let fake = FakeStillness()
        model.stillness = fake
        model.schedulesAfter = { [unowned self] delay, action in self.scheduled.append((delay, action)) }
        model.adoptBaseline(baseline())
        XCTAssertFalse(model.needsCalibration)
        return (model, fake)
    }

    /// Runs, and forgets, what was scheduled `delay` seconds ahead.
    private func runScheduled(_ delay: TimeInterval) {
        let due = scheduled.filter { $0.delay == delay }
        scheduled.removeAll { $0.delay == delay }
        due.forEach { $0.action() }
    }

    private func lines(_ kind: String? = nil) -> [PostureLogEvent] {
        PostureLogStore.flushPendingWrites()
        return PostureLogStore.dayKeys().flatMap { PostureLogStore.events(dayKey: $0) }
            .filter { kind == nil || $0.kind == kind }
    }

    private func summary(complete: Bool, aborted: Bool = false, at start: Date) -> ReactionTestSummary {
        ReactionTestSummary(startedAt: start.timeIntervalSince1970, seconds: 180,
                            responsesMs: Array(repeating: 300, count: complete ? 50 : 8),
                            meanSpeed: 3.333, slowestTenthSpeed: 3.333, misses: 0, falseStarts: 0,
                            complete: complete, aborted: aborted)
    }

    private func sample(at t: TimeInterval, slouched: Bool = false) -> PoseSample {
        PoseSample(
            timestamp: t, depthMode: .twoDOnly,
            headPosition: SIMD3<Float>(0, 1.0, 0), shoulderMidpoint: SIMD3<Float>(0, 0, 0),
            leftShoulder: SIMD3<Float>(-0.5, 0, 0), rightShoulder: SIMD3<Float>(0.5, 0, 0),
            torsoAngle: 5, headForwardOffset: 0.01, shoulderTwist: 2,
            shoulderWidthRaw: slouched ? 0.24 : 0.2, trackingQuality: .good, headYaw: 0, neckHeight: 0)
    }

    /// Offered from a prompt at `t0`, started 5 s later, finished complete at its length.
    private func runATest(_ model: AppModel, complete: Bool = true, promptID: TimeInterval? = 123) -> Date {
        model.offerReactionTest(promptID: promptID, seconds: 180, now: t0)
        let started = t0.addingTimeInterval(5)
        model.startReactionTest(now: started)
        let finished = started.addingTimeInterval(180)
        model.finishReactionTest(summary(complete: complete, at: started), now: finished)
        return finished
    }

    // MARK: - Start

    func test_startSuspends_andLogsTestStart() throws {
        let (model, _) = makeModel()
        model.offerReactionTest(promptID: 123, seconds: 180, now: t0)
        XCTAssertEqual(model.reactionTest, ReactionTestOffer(promptID: 123, seconds: 180, offeredAt: t0))
        XCTAssertEqual(model.reactionTestStage, .offered)
        XCTAssertFalse(model.pipeline.isSuspended, "an offer alone holds nothing")

        model.startReactionTest(now: t0.addingTimeInterval(5))
        XCTAssertEqual(model.reactionTestStage, .running)
        XCTAssertTrue(model.pipeline.isSuspended)
        let start = try XCTUnwrap(lines("test").first)
        XCTAssertEqual(start.value, "start")
        XCTAssertEqual(start.t, t0.timeIntervalSince1970 + 5)
        // The timeline draws the test as no posture judged, not as the state before it.
        XCTAssertEqual(lines("state").last?.value, "test")
        // (Each AppModel logs a "calibrating" line at launch, at the real time: left out.)
        let around = lines().filter { abs($0.t - t0.timeIntervalSince1970) < 600 }
        let timeline = PostureTimeline(events: around, now: t0.addingTimeInterval(60))
        XCTAssertEqual(timeline.segments.last?.band, .away)

        // The offer's five minutes no longer apply once started.
        runScheduled(300)
        XCTAssertEqual(model.reactionTestStage, .running)
        XCTAssertEqual(lines("test").map(\.value), ["start"])
    }

    func test_whileRunning_slouchingChangesNothing() {
        let (model, _) = makeModel()
        let pipeline = model.pipeline
        var t = t0.timeIntervalSince1970
        for i in 0..<30 { pipeline.ingest(sample(at: t + Double(i) / 10), quality: .good, at: t + Double(i) / 10) }
        XCTAssertEqual(pipeline.postureState, .good)
        model.offerReactionTest(promptID: nil, seconds: 180, now: t0)
        model.startReactionTest(now: t0.addingTimeInterval(3))
        t += 3
        for i in 0..<1200 { pipeline.ingest(sample(at: t + Double(i) / 10, slouched: true), quality: .good, at: t + Double(i) / 10) }
        XCTAssertEqual(pipeline.postureState, .good)
        XCTAssertFalse(lines("nudge").contains { $0.value.hasPrefix("fire:") })
    }

    // MARK: - Finish

    func test_finish_logsTheTest_thenWaitsForTheStand() throws {
        let (model, fake) = makeModel()
        let finished = runATest(model)
        let line = try XCTUnwrap(lines("reactionTest").first)
        XCTAssertEqual(line.value, "complete")
        XCTAssertEqual(line.promptID, 123)
        XCTAssertEqual(line.selfStarted, false)
        XCTAssertEqual(model.reactionTestStage, .logged, "\"Logged\" stays up")
        XCTAssertTrue(model.pipeline.isSuspended)
        XCTAssertEqual(fake.starts, 1, "listening for the stand")

        runScheduled(2)
        XCTAssertEqual(model.reactionTestStage, .returning, "\"Put me back on the stand\"")
        fake.send(from: finished.timeIntervalSince1970, for: 60, still: false)
        XCTAssertEqual(model.reactionTestStage, .returning)
        XCTAssertTrue(model.pipeline.isSuspended)
        XCTAssertFalse(lines("test").contains { $0.value == "end" })
    }

    func test_cancel_goesStraightToTheStand_andASelfStartedTestSaysSo() throws {
        let (model, fake) = makeModel()
        model.offerReactionTest(promptID: nil, seconds: 180, now: t0)
        model.startReactionTest(now: t0)
        model.finishReactionTest(summary(complete: false, aborted: true, at: t0), now: t0.addingTimeInterval(40))
        XCTAssertEqual(model.reactionTestStage, .returning, "no \"Logged\" after Cancel")
        XCTAssertTrue(fake.running)
        let line = try XCTUnwrap(lines("reactionTest").first)
        XCTAssertEqual(line.value, "incomplete")
        XCTAssertNil(line.promptID)
        XCTAssertEqual(line.selfStarted, true)
        // The "Logged" timer doesn't apply.
        runScheduled(2)
        XCTAssertEqual(model.reactionTestStage, .returning)
    }

    /// How it ended decides "Logged", not the clock: Cancel in the last second, or an abort
    /// reported late after backgrounding, goes straight to the stand.
    func test_anAbortedTest_skipsLogged_whenEverItIsReported() {
        let (model, _) = makeModel()
        model.offerReactionTest(promptID: nil, seconds: 180, now: t0)
        model.startReactionTest(now: t0)
        model.finishReactionTest(summary(complete: false, aborted: true, at: t0), now: t0.addingTimeInterval(200))
        XCTAssertEqual(model.reactionTestStage, .returning)
    }

    func test_aTestThatRanItsLength_withTooFewResponses_showsLogged() {
        let (model, _) = makeModel()
        model.offerReactionTest(promptID: nil, seconds: 180, now: t0)
        model.startReactionTest(now: t0)
        model.finishReactionTest(summary(complete: false, at: t0), now: t0.addingTimeInterval(170))
        XCTAssertEqual(model.reactionTestStage, .logged)
    }

    func test_stillOnTheStand_recalibrates_thenResumes() throws {
        let (model, fake) = makeModel()
        let finished = runATest(model)
        runScheduled(2)
        let back = finished.timeIntervalSince1970 + 20
        fake.send(from: finished.timeIntervalSince1970, for: 20, still: false)
        fake.send(from: back, for: 5.1, still: true)

        XCTAssertEqual(model.calibrationStatus, .waiting)
        XCTAssertTrue(model.needsCalibration, "the usual \"Sit well\" calibration")
        XCTAssertNil(model.reactionTestStage)
        XCTAssertNil(model.reactionTest)
        XCTAssertFalse(fake.running)
        XCTAssertTrue(model.pipeline.isSuspended, "held until the new baseline")
        XCTAssertFalse(lines("test").contains { $0.value == "end" })

        model.adoptBaseline(baseline())
        XCTAssertFalse(model.pipeline.isSuspended)
        XCTAssertFalse(model.needsCalibration)
        XCTAssertEqual(lines("test").map(\.value), ["start", "end"])

        // Judged again: the first frame writes its state afresh after the test's.
        let t = Date().timeIntervalSince1970
        model.pipeline.ingest(sample(at: t), quality: .good, at: t)
        XCTAssertEqual(lines("state").last?.value, "good")

        // A later baseline is an ordinary one: no second "end", and the wait's timer finds nothing.
        model.adoptBaseline(baseline())
        runScheduled(300)
        XCTAssertEqual(lines("test").map(\.value), ["start", "end"])
    }

    /// Back on the stand but never calibrated (he went for the walk, or laid the phone flat):
    /// after 5 minutes judging resumes on the old baseline, and offers are taken again.
    func test_noBaselineInFiveMinutesAfterTheStand_resumesOnTheOldOne() throws {
        let (model, fake) = makeModel()
        let before = try XCTUnwrap(model.baseline)
        let finished = runATest(model)
        runScheduled(2)
        fake.send(from: finished.timeIntervalSince1970, for: 5.1, still: true)
        XCTAssertTrue(model.needsCalibration)
        model.offerReactionTest(promptID: 9, seconds: 180, now: finished)
        XCTAssertNil(model.reactionTest, "no offer while the recalibration is awaited")

        runScheduled(300)
        XCTAssertFalse(model.pipeline.isSuspended)
        XCTAssertFalse(model.needsCalibration, "on the old baseline")
        XCTAssertEqual(model.baseline?.timestamp, before.timestamp)
        XCTAssertEqual(lines("test").map(\.value), ["start", "resumedUncalibrated", "end"])
        model.offerReactionTest(promptID: 9, seconds: 180, now: finished)
        XCTAssertNotNil(model.reactionTest, "offers are taken again")
    }

    /// While running or showing "Logged" Dave is there by definition; after that, frames say
    /// whether he is, so a walk away from the desk is a break.
    func test_afterTheTest_awayFromTheDesk_isABreak() throws {
        let (model, fake) = makeModel()
        model.offerReactionTest(promptID: nil, seconds: 180, now: t0)
        model.startReactionTest(now: t0)
        let base = t0.timeIntervalSince1970
        // Running: the camera may see only the ceiling, and he still counts as there.
        for s in 1...180 { model.logTestFrame(personInView: false, now: Date(timeIntervalSince1970: base + Double(s))) }
        let running = lines("metrics")
        XCTAssertGreaterThan(try XCTUnwrap(running.last?.sinceBreakMinutes), 2.5, "no break while testing")

        model.finishReactionTest(summary(complete: true, at: t0), now: t0.addingTimeInterval(180))
        runScheduled(2)
        fake.send(from: base + 180, for: 5.1, still: true)
        // On the stand, waiting for "Sit well": nobody in view for 2½ minutes, then back.
        for s in 186...336 { model.logTestFrame(personInView: false, now: Date(timeIntervalSince1970: base + Double(s))) }
        for s in 337...360 { model.logTestFrame(personInView: true, now: Date(timeIntervalSince1970: base + Double(s))) }
        let last = try XCTUnwrap(lines("metrics").last)
        XCTAssertEqual(last.value, "test")
        XCTAssertLessThanOrEqual(try XCTUnwrap(last.sinceBreakMinutes), 0.4, "the walk was a break")
    }

    // MARK: - Back on the stand, not just still (2026-12-02 fix wave)

    func test_theStandsGravity_isReadAtTheOffer() {
        let (model, fake) = makeModel()
        model.offerReactionTest(promptID: 123, seconds: 180, now: t0)
        XCTAssertEqual(fake.gravityReads, 1, "read at the offer, while the phone is on its stand")
        model.startReactionTest(now: t0.addingTimeInterval(5))
        XCTAssertEqual(fake.gravityReads, 1, "Start adds none: the phone is in his hand by then")
    }

    /// Still, laid flat on the desk: not the stand. Put back at the stand's angle: recalibrated.
    func test_stillButFlat_isNotTheStand() {
        let (model, fake) = makeModel()
        model.offerReactionTest(promptID: 123, seconds: 180, now: t0)
        fake.answerGravity(Self.onTheStand)
        let started = t0.addingTimeInterval(5)
        model.startReactionTest(now: started)
        let finished = started.addingTimeInterval(180)
        model.finishReactionTest(summary(complete: true, at: started), now: finished)
        runScheduled(2)
        fake.send(from: finished.timeIntervalSince1970, for: 60, still: true, gravity: Self.flat)
        XCTAssertEqual(model.reactionTestStage, .returning)
        XCTAssertFalse(model.needsCalibration)
        fake.send(from: finished.timeIntervalSince1970 + 60, for: 5.1, still: true, gravity: Self.onTheStand)
        XCTAssertNil(model.reactionTestStage)
        XCTAssertTrue(model.needsCalibration, "back on the stand: the usual \"Sit well\"")
    }

    /// Left flat for the whole 5 minutes: judging resumes on the old baseline, as for a phone
    /// never put back.
    func test_leftFlat_resumesWithoutCalibrating() {
        let (model, fake) = makeModel()
        model.offerReactionTest(promptID: 123, seconds: 180, now: t0)
        fake.answerGravity(Self.onTheStand)
        model.startReactionTest(now: t0)
        let finished = t0.addingTimeInterval(180)
        model.finishReactionTest(summary(complete: true, at: t0), now: finished)
        runScheduled(2)
        fake.send(from: finished.timeIntervalSince1970, for: 300.1, still: true, gravity: Self.flat)
        XCTAssertFalse(model.pipeline.isSuspended)
        XCTAssertFalse(model.needsCalibration)
        XCTAssertEqual(lines("test").map(\.value), ["start", "resumedUncalibrated", "end"])
    }

    // MARK: - Turning the phone

    /// Dave turns the phone in his hand for the test: the baseline isn't touched while the test
    /// holds judging, and back as it was, judging resumes on it.
    func test_turningThePhoneDuringTheTest_keepsTheBaseline() throws {
        let (model, _) = makeModel()
        let before = try XCTUnwrap(model.baseline)
        model.offerReactionTest(promptID: nil, seconds: 180, now: t0)
        model.startReactionTest(now: t0)
        model.cameraTurned(to: .landscape)
        XCTAssertFalse(model.needsCalibration)
        XCTAssertNotNil(model.baseline)
        XCTAssertNotNil(UserDefaults.standard.data(forKey: baselineKey), "the saved baseline stays")
        model.cameraTurned(to: .portrait)
        model.finishReactionTest(summary(complete: false, aborted: true, at: t0), now: t0.addingTimeInterval(30))
        runScheduled(300)   // never put back still
        XCTAssertFalse(model.pipeline.isSuspended)
        XCTAssertFalse(model.needsCalibration)
        XCTAssertEqual(model.baseline?.timestamp, before.timestamp)
        XCTAssertEqual(lines("test").map(\.value), ["start", "resumedUncalibrated", "end"])
    }

    /// Still turned when judging resumes: the usual turned-camera recalibration, then.
    func test_aPhoneLeftTurned_recalibratesWhenJudgingResumes() {
        let (model, _) = makeModel()
        model.offerReactionTest(promptID: nil, seconds: 180, now: t0)
        model.startReactionTest(now: t0)
        model.cameraTurned(to: .landscape)
        model.finishReactionTest(summary(complete: false, aborted: true, at: t0), now: t0.addingTimeInterval(30))
        XCTAssertFalse(model.needsCalibration, "not while the test holds judging")
        runScheduled(300)
        XCTAssertFalse(model.pipeline.isSuspended)
        XCTAssertTrue(model.needsCalibration)
        XCTAssertNil(model.baseline)
    }

    func test_aTurnWhileOffered_isCheckedWhenDeclined() {
        let (model, _) = makeModel()
        model.offerReactionTest(promptID: nil, seconds: 180, now: t0)
        model.cameraTurned(to: .landscape)
        XCTAssertFalse(model.needsCalibration)
        model.declineReactionTest(now: t0.addingTimeInterval(20))
        XCTAssertTrue(model.needsCalibration)
    }

    func test_neverPutBack_resumesWithoutCalibrating_andLogsIt() throws {
        let (model, fake) = makeModel()
        let before = model.baseline
        let finished = runATest(model)
        runScheduled(2)
        fake.send(from: finished.timeIntervalSince1970, for: 300, still: false)
        XCTAssertTrue(model.pipeline.isSuspended, "299.9 s")
        fake.send(from: finished.timeIntervalSince1970 + 300, for: 0.1, still: false)

        XCTAssertFalse(model.pipeline.isSuspended)
        XCTAssertFalse(model.needsCalibration, "on the old baseline")
        XCTAssertEqual(model.baseline?.timestamp, before?.timestamp)
        XCTAssertNil(model.reactionTestStage)
        XCTAssertNil(model.reactionTest)
        XCTAssertFalse(fake.running)
        XCTAssertEqual(lines("test").map(\.value), ["start", "resumedUncalibrated", "end"])

        // The back-up timer, for a phone with no motion to read, finds nothing left to do.
        runScheduled(300)
        XCTAssertEqual(lines("test").map(\.value), ["start", "resumedUncalibrated", "end"])
    }

    func test_noMotionAtAll_givesUpOnTheTimer() {
        let (model, _) = makeModel()
        _ = runATest(model)
        runScheduled(2)
        XCTAssertTrue(model.pipeline.isSuspended)
        runScheduled(300)
        XCTAssertFalse(model.pipeline.isSuspended)
        XCTAssertEqual(lines("test").map(\.value), ["start", "resumedUncalibrated", "end"])
    }

    func test_anIncompleteTest_usesNoneOfTodaysTests() {
        func testOffered(afterACompleteTest complete: Bool) -> Bool? {
            let (model, _) = makeModel()
            model.alertnessPrompter = AlertnessPrompter(
                testsPerDay: 1, random: { [unowned self] in self.draws.isEmpty ? 0.999 : self.draws.removeFirst() })
            let session = t0.addingTimeInterval(-600).timeIntervalSince1970
            model.alertnessPrompter.sessionStarted(at: session)
            _ = runATest(model, complete: complete)
            // The first window past the 15 minutes draws a random prompt (0.001), then a test (0.0).
            var t = session
            while t < session + 900 {
                _ = model.alertnessPrompter.consider(window(at: t))
                t += 10
            }
            draws = [0.001, 0.0]
            return model.alertnessPrompter.consider(window(at: t))?.withTest
        }
        XCTAssertEqual(testOffered(afterACompleteTest: false), true, "the day's one test is still there")
        XCTAssertEqual(testOffered(afterACompleteTest: true), false, "a complete test used it")
    }

    private func window(at t: TimeInterval) -> AlertnessWindow {
        AlertnessWindow(t: t, present: true, slouchedShare: 0, longBlinks: nil, yawns: nil, sinceBreakMinutes: 10)
    }

    // MARK: - Declining

    func test_decline_changesNothing() {
        let (model, fake) = makeModel()
        model.offerReactionTest(promptID: 123, seconds: 180, now: t0)
        model.declineReactionTest(now: t0.addingTimeInterval(10))
        XCTAssertNil(model.reactionTest)
        XCTAssertNil(model.reactionTestStage)
        XCTAssertFalse(model.pipeline.isSuspended)
        XCTAssertFalse(model.needsCalibration)
        XCTAssertEqual(fake.starts, 0)
        let declined = lines("test")
        XCTAssertEqual(declined.map(\.value), ["declined"])
        XCTAssertEqual(declined.first?.promptID, 123)
        XCTAssertEqual(declined.first?.reason, "notNow")
        XCTAssertFalse(lines("state").contains { $0.value == "test" })
        // The offer's timer finds nothing left to decline.
        runScheduled(300)
        XCTAssertEqual(lines("test").map(\.value), ["declined"])
    }

    func test_noStartInFiveMinutes_declines() {
        let (model, _) = makeModel()
        model.offerReactionTest(promptID: 123, seconds: 180, now: t0)
        runScheduled(300)
        XCTAssertNil(model.reactionTest)
        XCTAssertNil(model.reactionTestStage)
        XCTAssertFalse(model.pipeline.isSuspended)
        XCTAssertEqual(lines("test").map(\.value), ["declined"])
        XCTAssertEqual(lines("test").first?.reason, "timeout")
    }

    // MARK: - The log while suspended

    func test_whileSuspended_metricsLinesSayTest_withTheFaceKept() throws {
        let (model, _) = makeModel()
        model.cameraMode = .frontFace
        model.offerReactionTest(promptID: nil, seconds: 180, now: t0)
        model.startReactionTest(now: t0)
        let base = t0.timeIntervalSince1970
        for i in 0...120 {
            model.arFaceService.faceSamples.append(FaceSample(
                t: base + Double(i) / 10, tracked: true, eyeBlinkLeft: 0, eyeBlinkRight: 0, jawOpen: 0,
                distance: 0.3))
        }
        for s in 1...12 { model.logTestFrame(now: t0.addingTimeInterval(Double(s))) }
        let line = try XCTUnwrap(lines("metrics").first)
        XCTAssertEqual(line.value, "test")
        XCTAssertNotNil(line.faceTrackedShare, "the face is still read")
        XCTAssertNotNil(line.faceDistanceMedian)
        XCTAssertNil(line.slouched)
        XCTAssertNil(line.headDropMedian)
        XCTAssertNil(line.forwardCreepMedian)
        XCTAssertNil(line.movementMedian)
        XCTAssertNil(line.headDropPast)
    }

    func test_aWindowThatOverlapsTheTest_isATestWindow() throws {
        var recorder = PostureLogRecorder()
        let metrics = RawMetrics(timestamp: 0, forwardCreep: 0.2, headDrop: -0.05, shoulderRounding: 0,
                                 lateralLean: 0, twist: 0, movementLevel: 0, headMovementPattern: .still)
        var out: [PostureLogEvent] = []
        for s in 0..<8 {
            out += recorder.metricsEvents(state: .good, metrics: metrics, baselineTakenAt: t0,
                                          headDropLine: 0.01875, forwardCreepLine: 0.06,
                                          now: t0.addingTimeInterval(Double(s)))
        }
        for s in 8...10 {
            out += recorder.testMetricsEvents(present: true, baselineTakenAt: t0, headDropLine: 0.01875, forwardCreepLine: 0.06,
                                              now: t0.addingTimeInterval(Double(s)))
        }
        let line = try XCTUnwrap(out.first { $0.kind == "metrics" })
        XCTAssertEqual(line.value, "test", "any part of a test makes it a test window")
        XCTAssertNil(line.forwardCreepMedian)
        XCTAssertNil(line.slouched)
    }
}
