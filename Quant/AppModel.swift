import SwiftUI
import Combine
import AVFoundation
import PostureLogic

@MainActor
class AppModel: ObservableObject {
    // Teardown only releases stored properties; it touches no main-actor state.
    // Marking it `nonisolated` keeps Swift's MainActor isolated-deinit
    // back-deploy shim out of XCTest's NSInvocation-driven dealloc path, which
    // otherwise corrupts the heap and aborts under Xcode 26 / iOS 26.
    nonisolated deinit {}

    // MARK: - Published Properties for Debug UI

    @Published var currentMode: DepthMode = .twoDOnly
    @Published var depthConfidence: DepthConfidence = .unavailable
    @Published var trackingQuality: TrackingQuality = .lost
    @Published var fps: Float = 0.0
    @Published var poseConfidence: Float = 0.0
    @Published var poseKeypointCount: Int = 0
    @Published var missingCriticalJoints: String = ""
    @Published var latestSample: PoseSample?
    @Published var latestMetrics: RawMetrics?
    @Published var postureState: PostureState = .absent
    @Published var nudgeDecision: NudgeDecision = .none
    /// The slouch the posture card says how to fix, held steady, or nil (2026-11-09).
    @Published private(set) var slouchCoaching: NudgeReason?
    /// The head held turned to one side, for the posture card (2026-11-10): only while it is
    /// turned now (2026-12-08), not through the timer's grace period.
    @Published private(set) var headTurned = false
    @Published var thermalLevel: ThermalLevel = .nominal

    // MARK: - Recording & Replay

    @Published private(set) var isRecording = false
    @Published private(set) var isReplaying = false

    // MARK: - Calibration Properties

    @Published var calibrationStatus: CalibrationStatus = .waiting
    @Published var calibrationProgress: Float = 0
    @Published var baseline: Baseline?
    @Published var needsCalibration: Bool = true

    // MARK: - Calibration Settings

    @Published var maxPositionVariance: Float {
        didSet {
            UserDefaults.standard.set(maxPositionVariance, forKey: Keys.maxPositionVariance)
            rebuildCalibrationEngine()
            syncSettingsToWatch()
        }
    }

    @Published var maxAngleVariance: Float {
        didSet {
            UserDefaults.standard.set(maxAngleVariance, forKey: Keys.maxAngleVariance)
            rebuildCalibrationEngine()
            syncSettingsToWatch()
        }
    }

    @Published var samplingDuration: Double {
        didSet {
            UserDefaults.standard.set(samplingDuration, forKey: Keys.samplingDuration)
            rebuildCalibrationEngine()
            syncSettingsToWatch()
        }
    }

    @Published var countdownDuration: Int {
        didSet {
            UserDefaults.standard.set(countdownDuration, forKey: Keys.countdownDuration)
            syncSettingsToWatch()
        }
    }

    // MARK: - Posture Threshold Settings

    @Published var forwardCreepThreshold: Float {
        didSet {
            UserDefaults.standard.set(forwardCreepThreshold, forKey: Keys.forwardCreepThreshold)
            updatePipelineThresholds()
            syncSettingsToWatch()  // the Watch has this slider too (2026-10-11)
        }
    }

    @Published var twistThreshold: Float {
        didSet {
            UserDefaults.standard.set(twistThreshold, forKey: Keys.twistThreshold)
            updatePipelineThresholds()
            syncSettingsToWatch()  // the Watch has this slider too (2026-10-11)
        }
    }

    @Published var sideLeanThreshold: Float {
        didSet {
            UserDefaults.standard.set(sideLeanThreshold, forKey: Keys.sideLeanThreshold)
            updatePipelineThresholds()
            syncSettingsToWatch()  // the Watch has this slider too (2026-10-11)
        }
    }

    @Published var driftingToBadThreshold: Double {
        didSet {
            UserDefaults.standard.set(driftingToBadThreshold, forKey: Keys.driftingToBadThreshold)
            updatePipelineThresholds()
            syncSettingsToWatch()  // the Watch has this slider too (2026-10-11)
        }
    }

    @Published var headDropThreshold: Float {
        didSet {
            UserDefaults.standard.set(headDropThreshold, forKey: Keys.headDropThreshold)
            updatePipelineThresholds()
        }
    }

    @Published var shoulderRoundingThreshold: Float {
        didSet {
            UserDefaults.standard.set(shoulderRoundingThreshold, forKey: Keys.shoulderRoundingThreshold)
            updatePipelineThresholds()
        }
    }

    @Published var slouchDurationBeforeNudge: Double {
        didSet {
            UserDefaults.standard.set(slouchDurationBeforeNudge, forKey: Keys.slouchDurationBeforeNudge)
            updatePipelineThresholds()
        }
    }

    @Published var nudgeCooldown: Double {
        didSet {
            UserDefaults.standard.set(nudgeCooldown, forKey: Keys.nudgeCooldown)
            updatePipelineThresholds()
        }
    }

    @Published var maxNudgesPerHour: Int {
        didSet {
            UserDefaults.standard.set(maxNudgesPerHour, forKey: Keys.maxNudgesPerHour)
            updatePipelineThresholds()
        }
    }

    /// What to do when the seat may have moved since calibration (2026-11-23). Log only by
    /// default: the question is asked only once Dave chooses Ask.
    @Published var seatChangeMode: SeatChangeMode {
        didSet {
            UserDefaults.standard.set(seatChangeMode.rawValue, forKey: Keys.seatChangeMode)
            // During a replay the pipeline only logs; the new setting waits for `stopReplay`.
            if seatModeBeforeReplay != nil { seatModeBeforeReplay = seatChangeMode } else { pipeline.seatChangeMode = seatChangeMode }
        }
    }

    /// The alertness check (2026-12-02): Off changes nothing, Log only writes each prompt to the
    /// posture log and sends nothing, Prompt asks on the Watch. Prompt by default.
    @Published var alertnessMode: AlertnessMode {
        didSet { UserDefaults.standard.set(alertnessMode.rawValue, forKey: Keys.alertnessMode) }
    }

    /// The eating check (2026-12-02): now and then a small photo to the Jev proxy, to spot Dave
    /// eating. Off by default, and apart from the Jev posture switch: it's the only thing that sends
    /// a picture off the phone.
    @Published var lunchCheckEnabled: Bool {
        didSet { UserDefaults.standard.set(lunchCheckEnabled, forKey: Keys.lunchCheckEnabled) }
    }

    /// Reaction tests a day for the first two weeks of sessions: 3, 4 or 5.
    @Published var reactionTestsPerDay: Int {
        didSet {
            UserDefaults.standard.set(reactionTestsPerDay, forKey: Keys.reactionTestsPerDay)
            alertnessPrompter.testsPerDay = reactionTestsPerDay
        }
    }

    /// A reaction test's length in seconds: 180 or 300. A new length starts the two weeks again,
    /// as tests of different lengths don't compare.
    @Published var reactionTestSeconds: Int {
        didSet {
            UserDefaults.standard.set(reactionTestSeconds, forKey: Keys.reactionTestSeconds)
            if reactionTestSeconds != oldValue { restartAlertnessCalibration() }
        }
    }

    static let reactionTestsPerDayChoices = [3, 4, 5]
    static let reactionTestSecondsChoices = [180, 300]

    /// The open "Moved your seat?" question, mirrored from the pipeline.
    @Published private(set) var seatChangeQuestion: SeatChangeQuestion?

    /// The answer to the question. Recalibrating clears the baseline, which closes the question
    /// through the pipeline; dismissing closes it directly.
    func answerSeatChange(_ outcome: SeatChangeOutcome) {
        // Nothing open, nothing to answer: Recalibrate would delete a baseline for no reason.
        guard seatChangeQuestion != nil else { return }
        switch outcome {
        case .recalibrate: recalibrate()
        case .dismiss: pipeline.answerSeatChange(.dismiss)
        default: break
        }
    }

    /// The Watch's answer to the question. Only the question it was asked about counts: one that
    /// arrives late, after the question closed or another opened, is ignored.
    func receiveWatchSeatAnswer(_ answer: SeatChangeOutcome, id: TimeInterval) {
        guard let question = seatChangeQuestion, question.suggestion.at == id else { return }
        answerSeatChange(answer)
    }

    /// The id of the question the Watch was last told is open, nil once it's told it closed.
    private var seatQuestionToldToWatch: TimeInterval?

    /// Tells the Watch the question opened or closed. Tests swap it: the simulator has no Watch.
    var sendsSeatQuestion: @MainActor (WatchConnectivityService, Bool, TimeInterval) -> SeatQuestionDelivery =
        { $0.sendSeatQuestion(open: $1, id: $2) }

    /// The last "seat" line written, for tests.
    private(set) var lastSeatLine: PostureLogEvent?

    /// Only while asking does the Watch hear of it; in log-only mode it gets nothing. A close is
    /// sent for the question the Watch was told of, whatever the mode is by then.
    /// Returns how it left when it told the Watch of a newly opened question, for the "asked" line.
    @discardableResult
    private func tellWatchSeatQuestion(_ question: SeatChangeQuestion?) -> SeatQuestionDelivery? {
        if let question, seatChangeMode == .ask {
            guard seatQuestionToldToWatch != question.suggestion.at else { return nil }
            seatQuestionToldToWatch = question.suggestion.at
            return sendsSeatQuestion(watchService, true, question.suggestion.at)
        } else if question == nil, let id = seatQuestionToldToWatch {
            seatQuestionToldToWatch = nil
            _ = sendsSeatQuestion(watchService, false, id)
        }
        return nil
    }

    private var appSwitchTracker = AppSwitchTracker()

    private func logSeat(_ event: PostureLogEvent) {
        lastSeatLine = event
        postureLogStore.append([event])
    }

    // MARK: - Camera Mode

    @Published var cameraMode: CameraMode
    /// True when the front camera cannot start due to denied or restricted permission.
    /// The UI shows a permission-recovery screen when this is true and cameraMode is .front2D.
    @Published var frontCameraBlocked: Bool = false
    /// The same for face tracking, the default on Face ID phones (2026-10-11).
    @Published var faceCameraBlocked: Bool = false

    /// Whether the rear camera can run, for the recovery screen. Follows `arService`.
    @Published var rearCameraStatus: RearCameraStatus = .ok

    // MARK: - Camera Preview

    /// Whether the camera's view shows behind the screen. The Watch can show or hide it, to check
    /// you're in frame without reaching for the phone (2026-10-20), and is told each time it's set.
    @Published var showCameraPreview: Bool = false {
        didSet {
            sendsCameraPreview(watchService, showCameraPreview)
            if !showCameraPreview { trackedPoints = nil }
        }
    }

    /// The points the camera is tracking, which way round its frames are, and the posture reading
    /// that colours the lines drawn from them, kept only while the picture shows (2026-11-22).
    /// Nil when nothing's found.
    @Published private(set) var trackedPoints: TrackedPose?

    /// Tells the Watch whether the camera's view is showing. Tests swap it: the simulator has no
    /// Watch to tell.
    var sendsCameraPreview: @MainActor (WatchConnectivityService, Bool) -> Void = { $0.sendCameraPreview(shown: $1) }

    // MARK: - Audio Feedback

    /// The audio feedback service that plays a subtle tone when a nudge fires.
    ///
    /// Exposed as `private(set)` so the DebugOverlayView can read its state
    /// (e.g., last played time, total plays, enabled/disabled) but only
    /// AppModel can trigger playback.
    private(set) var audioService = AudioFeedbackService()

    // MARK: - Hydration

    /// Today's drinks from Apple Health, for the hydration card and the calm view's row.
    let hydration = HydrationModel(store: HealthKitWaterStore())

    // MARK: - Watch Connectivity

    /// The Watch connectivity service that sends nudge events to the Apple Watch.
    ///
    /// Exposed as `private(set)` so the DebugOverlayView can read its state
    /// (e.g., paired, reachable, send count) but only AppModel can trigger sends.
    private(set) var watchService = WatchConnectivityService()

    // MARK: - Computed Properties

    /// Exposes the pipeline's current PostureThresholds for the debug overlay.
    var postureThresholds: PostureThresholds {
        pipeline.thresholds
    }

    // MARK: - Private Properties

    let arService = ARSessionService()
    let frontService = FrontCameraSessionService()
    let arFaceService = ARFaceTrackingService()
    /// Internal so tests can hand the pipeline frames from a camera of their own.
    let switchableProvider = SwitchablePoseProvider()
    private let thermalMonitor = ThermalMonitor()
    /// Internal so tests can hand the pipeline frames and read what it decided.
    lazy var pipeline: Pipeline = {
        Pipeline(provider: switchableProvider, headTurnThresholds: Self.headTurnThresholds(for: cameraMode),
                 thermalMonitor: thermalMonitor)
    }()

    /// The head-turn line for a camera (2026-12-07): Front Face measures the true angle, a smaller
    /// one than Front (2D)'s estimate, so it has its own.
    static func headTurnThresholds(for mode: CameraMode) -> HeadTurnThresholds {
        .forCamera(faceTracking: mode == .frontFace)
    }
    private var cancellables = Set<AnyCancellable>()
    private let recorderService = RecorderService()
    private let replayService = ReplayService()
    private var calibrationEngine: CalibrationEngine
    private var lastNudgeFiredTime: TimeInterval?
    private var countdownTimer: Timer?
    private var countdownRemaining: Int = 0
    private var countdownCompleted: Bool = false

    private static let baselineKey = "com.quant.savedBaseline"

    /// Delay between tearing down one camera session and starting the next, so the
    /// hardware is released first (see `switchCameraMode`). Device-tunable starting
    /// value; raise if a mode switch ever stalls the incoming session.
    private let cameraReleaseSettleMs = 250

    private enum Keys {
        static let cameraMode = "com.quant.cameraMode"
        static let maxPositionVariance = "com.quant.cal.maxPositionVariance"
        static let maxAngleVariance = "com.quant.cal.maxAngleVariance"
        static let samplingDuration = "com.quant.cal.samplingDuration"
        static let countdownDuration = "com.quant.cal.countdownDuration"
        /// `.v2` since 2026-10-10, when the line moved from 3% to 6%. Also the key the Watch
        /// syncs it under, so a 0.03 stored on either, or sent by an older Watch build, can't
        /// hold the new line back.
        static let forwardCreepThreshold = "com.quant.posture.forwardCreep.v2"
        static let twistThreshold = "com.quant.posture.twist"
        static let sideLeanThreshold = "com.quant.posture.sideLean"
        static let driftingToBadThreshold = "com.quant.posture.driftingToBad"
        /// `.v2` since 2026-10-05, when head drop started counting the way it reads on the device
        /// (negative, 0.01875 default since 2026-11-18). A value stored under the old meaning (+0.15) would silence it.
        // .v3 since the line moved to 0.020 (2026-11-09): a stored 0.015 is ignored. .v4 since it
        // moved to 0.0175 (2026-11-17): a stored 0.020 is ignored. .v5 since it moved to 0.01875
        // (2026-11-18): a stored 0.0175 is ignored.
        static let headDropThreshold = "com.quant.posture.headDrop.v5"
        static let shoulderRoundingThreshold = "com.quant.posture.shoulderRounding"
        /// `.v2` since 2026-10-08, when the default became a minute of slouching added up. A
        /// value stored before then (300 s unbroken, or 120 from "Reset to defaults") would hold
        /// the minute back.
        static let slouchDurationBeforeNudge = "com.quant.posture.slouchDuration.v2"
        /// `.v2` since 2026-10-12, when the default became a minute (a slouch left uncorrected is
        /// nudged again every minute). A value stored before then (600 s, from "Reset to
        /// defaults") would hold the minute back.
        static let nudgeCooldown = "com.quant.posture.nudgeCooldown.v2"
        /// `.v2` since 2026-10-05, when the default became 0 (no hourly cap): a 2 stored under
        /// the old key was only ever the old default, and would otherwise keep the cap on.
        static let maxNudgesPerHour = "com.quant.posture.maxNudgesPerHour.v2"
        static let seatChangeMode = "com.quant.seatChangeMode"
        static let alertnessMode = "com.quant.alertnessMode"
        static let reactionTestsPerDay = "com.quant.reactionTestsPerDay"
        static let reactionTestSeconds = "com.quant.reactionTestSeconds"
        /// The days (start-of-day times, seconds since 1970) that had a session with the
        /// alertness check on, for its first two weeks.
        static let alertnessSessionDays = "com.quant.alertnessSessionDays"
        /// The prompter's `Memory`, as JSON.
        static let alertnessPrompterMemory = "com.quant.alertnessPrompterMemory"
        /// The prompt open on the Watch, as JSON (`StoredAlertnessPrompt`).
        static let alertnessOpenPrompt = "com.quant.alertnessOpenPrompt"
        static let lunchCheckEnabled = "com.quant.lunchCheckEnabled"
        /// The eating check's `LunchCheck.Memory`, as JSON.
        static let lunchCheckMemory = "com.quant.lunchCheckMemory"
        /// The "Eating?" question open on the Watch: [id, sentAt], seconds since 1970.
        static let lunchOpenQuestion = "com.quant.lunchOpenQuestion"
        /// The ids of the last few "Eating?" questions answered, so a second delivery of one answer
        /// (a send that fell back to the queue after arriving) is dropped.
        static let lunchAnsweredIds = "com.quant.lunchAnsweredIds"
        static let tileTally = "com.quant.tileTally"
        static let nudgesSilencedUntil = "com.quant.nudges.silencedUntil"
    }

    static let defaultMaxPositionVariance: Float = 0.06
    static let defaultMaxAngleVariance: Float = 6.0
    static let defaultSamplingDuration: Double = 5.0
    static let defaultCountdownDuration: Int = 3
    private static let defaultThresholds = PostureThresholds()
    static let defaultForwardCreepThreshold: Float = defaultThresholds.forwardCreepThreshold
    static let defaultTwistThreshold: Float = defaultThresholds.twistThreshold
    static let defaultSideLeanThreshold: Float = defaultThresholds.sideLeanThreshold
    static let defaultDriftingToBadThreshold: Double = defaultThresholds.driftingToBadThreshold
    static let defaultHeadDropThreshold: Float = defaultThresholds.headDropThreshold
    static let defaultShoulderRoundingThreshold: Float = defaultThresholds.shoulderRoundingThreshold
    static let defaultSlouchDurationBeforeNudge: Double = defaultThresholds.slouchDurationBeforeNudge
    static let defaultNudgeCooldown: Double = defaultThresholds.nudgeCooldown
    static let defaultMaxNudgesPerHour: Int = defaultThresholds.maxNudgesPerHour

    // MARK: - Initialization

    init() {
        let defaults = UserDefaults.standard

        // Load persisted camera mode. Compute into a local so the unsupported-device
        // coercion runs before `self.cameraMode` is assigned (Swift forbids reading a
        // stored property mid-init). An explicit persisted choice always wins; with
        // none saved, default to .frontFace on TrueDepth-capable devices (the
        // decoupled ARFaceAnchor head source is the figure's most accurate path),
        // else .rearDepth. A persisted .frontFace on a device without TrueDepth face
        // tracking would crash session.run, so coerce it to the 2D front path.
        var initialMode: CameraMode
        if let raw = defaults.string(forKey: Keys.cameraMode),
           let saved = CameraMode(rawValue: raw) {
            initialMode = saved
        } else {
            initialMode = ARFaceTrackingService.isFaceTrackingSupported ? .frontFace : .rearDepth
        }
        if initialMode == .frontFace && !ARFaceTrackingService.isFaceTrackingSupported {
            initialMode = .front2D
        }
        self.cameraMode = initialMode

        // In .frontFace the head source is ARKit's decoupled ARFaceAnchor, so the
        // viz turn↓tilt fade (which only existed to cancel the old 2D phantom nod)
        // is switched off — otherwise it flattens a real head-circle into an oval.
        PostureVisualizationBinding.faceTrackingActive = (initialMode == .frontFace)

        let posVar = defaults.object(forKey: Keys.maxPositionVariance) as? Float ?? Self.defaultMaxPositionVariance
        let angVar = defaults.object(forKey: Keys.maxAngleVariance) as? Float ?? Self.defaultMaxAngleVariance
        let sampDur = defaults.object(forKey: Keys.samplingDuration) as? Double ?? Self.defaultSamplingDuration
        let countDur = defaults.object(forKey: Keys.countdownDuration) as? Int ?? Self.defaultCountdownDuration

        self.maxPositionVariance = posVar
        self.maxAngleVariance = angVar
        self.samplingDuration = sampDur
        self.countdownDuration = countDur

        self.forwardCreepThreshold = defaults.object(forKey: Keys.forwardCreepThreshold) as? Float ?? Self.defaultForwardCreepThreshold
        self.twistThreshold = defaults.object(forKey: Keys.twistThreshold) as? Float ?? Self.defaultTwistThreshold
        self.sideLeanThreshold = defaults.object(forKey: Keys.sideLeanThreshold) as? Float ?? Self.defaultSideLeanThreshold
        self.driftingToBadThreshold = defaults.object(forKey: Keys.driftingToBadThreshold) as? Double ?? Self.defaultDriftingToBadThreshold
        self.headDropThreshold = defaults.object(forKey: Keys.headDropThreshold) as? Float ?? Self.defaultHeadDropThreshold
        self.shoulderRoundingThreshold = defaults.object(forKey: Keys.shoulderRoundingThreshold) as? Float ?? Self.defaultShoulderRoundingThreshold
        self.slouchDurationBeforeNudge = defaults.object(forKey: Keys.slouchDurationBeforeNudge) as? Double ?? Self.defaultSlouchDurationBeforeNudge
        self.nudgeCooldown = defaults.object(forKey: Keys.nudgeCooldown) as? Double ?? Self.defaultNudgeCooldown
        self.maxNudgesPerHour = defaults.object(forKey: Keys.maxNudgesPerHour) as? Int ?? Self.defaultMaxNudgesPerHour
        self.seatChangeMode = defaults.string(forKey: Keys.seatChangeMode).flatMap(SeatChangeMode.init(rawValue:)) ?? .logOnly
        self.alertnessMode = defaults.string(forKey: Keys.alertnessMode).flatMap(AlertnessMode.init(rawValue:)) ?? .prompt
        let perDay = defaults.object(forKey: Keys.reactionTestsPerDay) as? Int
        self.reactionTestsPerDay = perDay.flatMap { Self.reactionTestsPerDayChoices.contains($0) ? $0 : nil } ?? 4
        let testSeconds = defaults.object(forKey: Keys.reactionTestSeconds) as? Int
        self.reactionTestSeconds = testSeconds.flatMap { Self.reactionTestSecondsChoices.contains($0) ? $0 : nil } ?? 180
        self.lunchCheckEnabled = defaults.bool(forKey: Keys.lunchCheckEnabled)

        let config = CalibrationConfig(
            samplingDuration: sampDur,
            maxPositionVariance: posVar,
            maxAngleVariance: angVar
        )
        self.calibrationEngine = CalibrationEngine(config: config)

        // Attach the persisted camera source to the switchable provider.
        // Pipeline is initialized once with switchableProvider and stays attached;
        // the actual camera source can be swapped at runtime via switchCameraMode().
        switchableProvider.attach(source: providerForMode(cameraMode))

        // Forward front camera permission status so the UI can show a
        // recovery screen when permission is denied or restricted.
        // Uses assign(to:) so the subscription is tied to this object's lifetime.
        frontService.$permissionStatus
            .map { CameraAccess.isRefused($0) }
            .receive(on: RunLoop.main)
            .assign(to: &$frontCameraBlocked)
        arFaceService.blockedPublisher
            .receive(on: RunLoop.main)
            .assign(to: &$faceCameraBlocked)

        // The rear camera's equivalent, so a failure shows a screen instead of only logs.
        arService.statusPublisher
            .receive(on: RunLoop.main)
            .assign(to: &$rearCameraStatus)

        alertnessPrompter.testsPerDay = reactionTestsPerDay
        alertnessSessionDays = Set(defaults.array(forKey: Keys.alertnessSessionDays) as? [TimeInterval] ?? [])
        alertnessPrompter.sessionDays = alertnessSessionDays.filter { $0 < startOfDay(Date().timeIntervalSince1970) }
        if let data = defaults.data(forKey: Keys.alertnessPrompterMemory),
           let memory = try? JSONDecoder().decode(AlertnessPrompter.Memory.self, from: data) {
            alertnessPrompter.memory = memory
        }
        if let data = defaults.data(forKey: Keys.lunchCheckMemory),
           let memory = try? JSONDecoder().decode(LunchCheck.Memory.self, from: data) {
            lunchCheck.memory = memory
        }

        loadBaseline()
        setupPipeline()
        loadNudgeSilence()
        setupWatchSubscriptions()
        updatePipelineThresholds()
        resumeOpenAlertnessPrompt()
        lunchPhotoWatching = lunchPhotoTaker.watch(switchableProvider.framePublisher)
        resumeOpenLunchQuestion()
    }

    // MARK: - Silencing nudges

    /// How long nudges can be silenced for, from the phone or the Watch.
    static let silenceOptionsMinutes = [30, 60, 120]

    /// Nudges are held back until then, or nil. Set from the phone or the Watch; kept across
    /// launches. On the calendar clock, which the pipeline compares with the calendar clock.
    @Published private(set) var nudgesSilencedUntil: Date?

    /// What the pipeline is holding nudges back until. For the tests and the diagnostics panel.
    var pipelineNudgesSilencedUntil: Date? { pipeline.nudgesSilencedUntil }

    /// Whether Dave's silence covers `t`. Alertness prompts, the walk line and the eating check keep
    /// to it too (2026-12-04), for meetings.
    private func isSilenced(at t: TimeInterval) -> Bool {
        nudgesSilencedUntil.map { t < $0.timeIntervalSince1970 } ?? false
    }

    func silenceNudges(forMinutes minutes: Int, now: Date = Date()) {
        setNudgeSilence(until: now.addingTimeInterval(TimeInterval(minutes) * 60))
    }

    func resumeNudges() {
        setNudgeSilence(until: nil)
    }

    /// The Watch's request: minutes to silence for, 0 to resume.
    func handleSilenceRequest(minutes: Int) {
        if minutes > 0 { silenceNudges(forMinutes: minutes) } else { resumeNudges() }
    }

    private func setNudgeSilence(until: Date?) {
        nudgesSilencedUntil = until
        pipeline.nudgesSilencedUntil = until
        if let until {
            UserDefaults.standard.set(until.timeIntervalSince1970, forKey: Keys.nudgesSilencedUntil)
        } else {
            UserDefaults.standard.removeObject(forKey: Keys.nudgesSilencedUntil)
        }
        watchService.sendNudgeSilence(until: until)
    }

    /// A silence still running when the app was quit carries on; one that has ended is dropped.
    private func loadNudgeSilence() {
        let stored = UserDefaults.standard.object(forKey: Keys.nudgesSilencedUntil) as? Double
        guard let stored, stored > Date().timeIntervalSince1970 else {
            UserDefaults.standard.removeObject(forKey: Keys.nudgesSilencedUntil)
            return
        }
        let until = Date(timeIntervalSince1970: stored)
        nudgesSilencedUntil = until
        pipeline.nudgesSilencedUntil = until
    }

    // MARK: - The reaction test (2026-12-02)

    /// Decides when to ask Dave how alert he is. Told here when a test ends and when a baseline
    /// lands.
    var alertnessPrompter = AlertnessPrompter()

    /// The test on offer or under way, or nil. Non-nil: the phone shows the test's screens, through
    /// to "Put me back on the stand".
    @Published private(set) var reactionTest: ReactionTestOffer?
    /// Which of the test's screens shows, for the view presenting it; nil with no test.
    @Published private(set) var reactionTestStage: ReactionTestStage?

    /// The device's motion, for telling when the phone is back on its stand. Tests swap it.
    var stillness: any DeviceStillnessSource = DeviceStillnessService()

    /// Runs `action` on the main actor after `delay` seconds. Tests swap it, so the waits below
    /// run when the test says.
    var schedulesAfter: @MainActor (TimeInterval, @escaping @MainActor () -> Void) -> Void = { delay, action in
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(delay))
            action()
        }
    }

    /// An offer not started in this long is declined.
    static let reactionTestOfferWait: TimeInterval = 300
    /// Back on the stand, a recalibration not finished in this long is given up on, and judging
    /// resumes on the old baseline: Dave may have gone for the walk, or laid the phone flat.
    static let testRecalibrationWait: TimeInterval = 300
    /// "Logged" stays up this long after a test that ran its length.
    static let reactionTestLoggedFor: TimeInterval = 2

    /// Listening for the phone back on its stand, from the test's end until it answers.
    private var standReturn: StandReturnDetector?
    /// The phone's gravity at the offer, on its stand; nil until read, or with no device motion.
    private var standGravity: StandReturnDetector.Gravity?
    /// The test whose recalibration is under way: judging resumes when its baseline lands.
    private var testAwaitingBaseline: ReactionTestOffer?

    /// Offers a test: from a prompt that carried one (`promptID`), or started by Dave himself
    /// (nil). One at a time, and not while the last one's recalibration is still running.
    /// Returns whether it was offered.
    @discardableResult
    func offerReactionTest(promptID: TimeInterval?, seconds: Int, now: Date = Date()) -> Bool {
        guard reactionTest == nil, testAwaitingBaseline == nil else { return false }
        let offer = ReactionTestOffer(promptID: promptID, seconds: seconds, offeredAt: now)
        reactionTest = offer
        reactionTestStage = .offered
        // Read now, while the phone is still the camera on its stand: by Start it's in Dave's hand.
        standGravity = nil
        stillness.readGravity { [weak self] gravity in
            guard let self, self.reactionTest == offer, self.standGravity == nil else { return }
            self.standGravity = gravity
        }
        schedulesAfter(Self.reactionTestOfferWait) { [weak self] in
            guard let self, self.reactionTest == offer, self.reactionTestStage == .offered else { return }
            self.declineReactionTest(timedOut: true)
        }
        return true
    }

    /// Start tapped: Dave lifts the phone, so judging stops until it's back and recalibrated.
    /// "Back" means at the stand's angle noted at the offer, not only still (2026-12-02 fix wave).
    func startReactionTest(now: Date = Date()) {
        guard let offer = reactionTest, reactionTestStage == .offered else { return }
        reactionTestStage = .running
        pipeline.isSuspended = true
        logTest("start", promptID: offer.promptID, now: now)
    }

    /// The test finished, however it did: logged at once. One that ran its length shows "Logged"
    /// for 2 s; one cut short (Cancel, or the app leaving the foreground) goes straight to "Put me
    /// back on the stand", as the phone may already be down. Only a complete test uses up the day's,
    /// and only one from a prompt: Dave's own are outside the limit. After a rating of Fading or
    /// Sleepy, the walk line follows the test.
    func finishReactionTest(_ summary: ReactionTestSummary, now: Date = Date()) {
        guard let offer = reactionTest, reactionTestStage == .running else { return }
        postureLogStore.append([.reactionTestEvent(summary, promptID: offer.promptID,
                                                   selfStarted: offer.promptID == nil)])
        if offer.promptID != nil {
            alertnessPrompter.testRan(at: summary.startedAt, complete: summary.complete)
            saveAlertnessMemory()
        }
        if let id = offer.promptID, id == walkLineAfterTest {
            walkLineAfterTest = nil
            sendWalkLine(now: now)
        }
        if !summary.aborted {
            reactionTestStage = .logged
            schedulesAfter(Self.reactionTestLoggedFor) { [weak self] in
                guard let self, self.reactionTest == offer, self.reactionTestStage == .logged else { return }
                self.reactionTestStage = .returning
            }
        } else {
            reactionTestStage = .returning
        }
        waitForTheStand(offer, from: now)
    }

    /// "Not now", or no Start within 5 minutes (`timedOut`): logged, saying which (2026-12-02 fix
    /// wave), and nothing was held. After a rating of Fading or Sleepy, the walk line goes now,
    /// as there's no test for it to follow.
    func declineReactionTest(timedOut: Bool = false, now: Date = Date()) {
        guard let offer = reactionTest, reactionTestStage == .offered else { return }
        reactionTest = nil
        reactionTestStage = nil
        standGravity = nil
        logTest("declined", promptID: offer.promptID, reason: timedOut ? "timeout" : "notNow", now: now)
        if let id = offer.promptID, id == walkLineAfterTest {
            walkLineAfterTest = nil
            sendWalkLine(now: now)
        }
        checkTurnHeldDuringTest()
    }

    /// Listens to the device's motion until the phone has been still for 5 s at the stand's angle,
    /// or 5 minutes have passed. A phone with no motion to read never answers, so the 5 minutes are
    /// also timed here.
    private func waitForTheStand(_ offer: ReactionTestOffer, from now: Date) {
        let detector = StandReturnDetector(startedAt: now.timeIntervalSince1970, standGravity: standGravity)
        standReturn = detector
        stillness.start { [weak self] rotation, acceleration, gravity, t in
            guard let self, self.reactionTest == offer, var detector = self.standReturn else { return }
            let outcome = detector.consider(rotation: rotation, acceleration: acceleration, gravity: gravity, at: t)
            self.standReturn = detector
            if outcome != .waiting { self.standAnswered(outcome, at: Date(timeIntervalSince1970: t)) }
        }
        schedulesAfter(StandReturnDetector.defaultGiveUpAfter) { [weak self] in
            guard let self, self.reactionTest == offer, self.standReturn != nil else { return }
            self.standAnswered(.gaveUp, at: Date())
        }
    }

    /// Still on the stand: the usual "Sit well" calibration, as the stand will have shifted a
    /// little, and judging resumes when its baseline lands. Never put back: judging resumes on the
    /// old baseline, and the log says so.
    private func standAnswered(_ outcome: StandReturnDetector.Outcome, at now: Date) {
        guard let offer = reactionTest, outcome != .waiting else { return }
        stillness.stop()
        standReturn = nil
        standGravity = nil
        reactionTest = nil
        reactionTestStage = nil
        if outcome == .still {
            testAwaitingBaseline = offer
            needsCalibration = true
            startCalibration()
            schedulesAfter(Self.testRecalibrationWait) { [weak self] in
                guard let self, self.testAwaitingBaseline == offer else { return }
                self.testAwaitingBaseline = nil
                // Calibration stops (its countdown too), and the old baseline is measured from.
                self.needsCalibration = self.baseline == nil
                self.startCalibration()
                self.resumeUncalibrated(offer, now: Date())
            }
        } else {
            resumeUncalibrated(offer, now: now)
        }
    }

    private func resumeUncalibrated(_ offer: ReactionTestOffer, now: Date) {
        logTest("resumedUncalibrated", promptID: offer.promptID, now: now)
        resumeJudging(offer, now: now)
    }

    private func resumeJudging(_ offer: ReactionTestOffer, now: Date) {
        pipeline.isSuspended = false
        logTest("end", promptID: offer.promptID, now: now)
        checkTurnHeldDuringTest()
    }

    /// True from an offer until judging resumes: the phone may be in Dave's hand, so a turn of
    /// the camera waits (`cameraTurned`).
    private var testHoldsTheCamera: Bool { reactionTestStage != nil || testAwaitingBaseline != nil }

    /// A turn of the camera while the test held it was left alone, so the baseline wasn't deleted
    /// by the phone turning in Dave's hand. Once it's over: still turned, the usual recalibration.
    private func checkTurnHeldDuringTest() {
        guard let orientation = cameraOrientation, baseline != nil,
              baseline?.orientation != orientation else { return }
        recalibrate()
    }

    private func logTest(_ value: String, promptID: TimeInterval?, reason: String? = nil, now: Date) {
        postureLogStore.append(postureLogRecorder.testEvents(value, promptID: promptID, reason: reason, now: now))
    }

    /// A frame the pipeline dropped while a test holds judging: the 10-second metrics line goes on,
    /// saying "test", with the face's readings in Front Face and no posture numbers. Dave counts as
    /// there while taking the test or reading "Logged"; after it, by whether anyone is in view, so
    /// a walk away from the desk is a break.
    func logTestFrame(personInView: Bool = true, now: Date = Date()) {
        guard !isReplaying else { return }
        let faceService = arFaceService
        let thresholds = pipeline.thresholds
        let takingTheTest = reactionTestStage == .running || reactionTestStage == .logged
        postureLogStore.append(postureLogRecorder.testMetricsEvents(
            present: takingTheTest || personInView,
            face: cameraMode == .frontFace
                ? { faceService.faceSamples.summary(from: $0, to: $1) }
                : { _, _ in nil },
            baselineTakenAt: baseline?.timestamp,
            headDropLine: thresholds.headDropThreshold,
            forwardCreepLine: thresholds.forwardCreepThreshold, now: now))
        postureLogFolder.saveIfDue(now: now)
    }

    // MARK: - The alertness check (2026-12-02)

    /// An unanswered prompt closes after this long.
    static let alertnessPromptExpiry: TimeInterval = 300
    /// The only advice in this build, after a rating of Fading or Sleepy.
    static let walkLine = "Time for a 2-minute walk?"

    /// Tells the Watch a prompt opened or closed, with when it was sent. Tests swap it: the
    /// simulator has no Watch.
    var sendsAlertnessPrompt: @MainActor (WatchConnectivityService, Bool, AlertnessPrompt, Date) -> SeatQuestionDelivery =
        { $0.sendAlertnessPrompt(open: $1, id: $2.id, withTest: $2.withTest, sentAt: $3) }
    /// Sends the walk line to the Watch, as a nudge with the reason "walk" (2026-12-02 fix wave),
    /// so the Watch shows it as a break. Tests swap it.
    var sendsWalkLine: @MainActor (WatchConnectivityService, String) -> NudgeDelivery =
        { $0.sendWalkLine(body: $1) }
    /// Tells the Watch a tile's tap is in the log (2026-12-07). Tests swap it.
    var sendsTileLogged: @MainActor (WatchConnectivityService, [String: Any]) -> Void = { $0.sendLogged($1) }

    /// Today's count of each tile's taps, kept across launches.
    private var tileTally: TileTally = {
        guard let data = UserDefaults.standard.data(forKey: Keys.tileTally),
              let tally = try? JSONDecoder().decode(TileTally.self, from: data) else {
            return TileTally(day: TileTally.dayKey(for: Date()))
        }
        return tally
    }()

    /// A tile's tap is in the log: count it, and tell the Watch, so the tile can say so. Call it
    /// after the line is appended.
    private func confirmTile(_ key: String, at: Date, now: Date = Date()) {
        let count = tileTally.record(key, at: at, now: now)
        if let data = try? JSONEncoder().encode(tileTally) { UserDefaults.standard.set(data, forKey: Keys.tileTally) }
        sendsTileLogged(watchService, WatchConnectivityService.loggedMessage(key: key, at: at, day: tileTally.day,
                                                                             count: count))
    }

    /// Every day that had a session, kept across launches; the prompter is given those before
    /// today.
    private var alertnessSessionDays: Set<TimeInterval> = []
    /// The prompt on the Watch, until it's answered, expires or the Watch drops it. Kept across
    /// launches, so a relaunch still closes it on time and an on-time rating isn't taken as late.
    private var openAlertnessPrompt: (prompt: AlertnessPrompt, sentAt: Date)? {
        didSet {
            if let open = openAlertnessPrompt,
               let data = try? JSONEncoder().encode(StoredAlertnessPrompt(
                   id: open.prompt.id, withTest: open.prompt.withTest, sentAt: open.sentAt.timeIntervalSince1970)) {
                UserDefaults.standard.set(data, forKey: Keys.alertnessOpenPrompt)
            } else {
                UserDefaults.standard.removeObject(forKey: Keys.alertnessOpenPrompt)
            }
        }
    }
    /// The prompt whose test, once it finishes, is followed by the walk line.
    private var walkLineAfterTest: TimeInterval?

    /// Starts the two weeks of four tests a day again.
    func restartAlertnessCalibration() {
        alertnessSessionDays = []
        alertnessPrompter.sessionDays = []
        UserDefaults.standard.removeObject(forKey: Keys.alertnessSessionDays)
    }

    /// "Start a test now": outside the day's limit, and logged as self-started.
    func startReactionTestMyself() {
        offerReactionTest(promptID: nil, seconds: reactionTestSeconds)
    }

    /// The camera started: a session starts, and today counts as a day with one. The prompter's
    /// levels and its 15-minute wait start again only here and at a calibration, so an offer left
    /// unanswered, when no windows are fed, keeps the session.
    func alertnessSessionStarted(at now: Date) {
        alertnessPrompter.sessionStarted(at: now.timeIntervalSince1970)
        if alertnessMode != .off {
            noteAlertnessSessionDay(at: now.timeIntervalSince1970)
            readLastNightsSleep(at: now)
        }
    }

    /// Last night's sleep from Apple Health, once per session and only while the check isn't Off
    /// (2026-12-02). Health answers later, on its own task, and posture judging never waits for
    /// it: the answer goes on a second "settings" line. A refused or empty read writes nothing.
    /// Under XCTest a no-op store, so no test that starts the camera asks Health for access or
    /// has a late read land in the shared log; `SleepSettingsLineTests` injects its own.
    var sleepStore: any SleepHealthStore = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
        ? NoSleepHealthStore() : HealthKitSleepStore()
    /// The read in flight, so a test can wait for it.
    private(set) var sleepRead: Task<Void, Never>?

    private func readLastNightsSleep(at now: Date) {
        let store = sleepStore
        let calendar = Calendar.current
        sleepRead = Task { [weak self] in
            guard (try? await store.requestReadAccess()) != nil else { return }
            // 4 nights back and a day for the evening before, enough for the 3-night mean.
            let from = calendar.date(byAdding: .day, value: -5, to: now) ?? now
            guard let intervals = try? await store.asleep(from: from, to: now),
                  let facts = SleepFacts.summarise(asleep: intervals, at: now.timeIntervalSince1970,
                                                   calendar: calendar),
                  let self else { return }
            self.postureLogStore.append([PostureLogRecorder.sleepEvent(
                facts, build: Self.build, camera: self.cameraMode.rawValue, now: Date())])
        }
    }

    /// Hands the prompter the posture log's 10-second metrics lines. Only real windows: none in
    /// Off, during a replay or while a test is offered or showing, and never a "test" line.
    func considerAlertness(_ events: [PostureLogEvent], now: Date = Date()) {
        guard alertnessMode != .off, !isReplaying, reactionTestStage == nil else { return }
        for line in events where line.kind == "metrics" && line.value != PostureLogRecorder.testState {
            let window = Self.alertnessWindow(from: line, cameraMode: cameraMode)
            noteAlertnessSessionDay(at: window.t)
            guard let prompt = alertnessPrompter.consider(window) else { continue }
            let silenced = alertnessMode == .prompt && !prompt.would && isSilenced(at: now.timeIntervalSince1970)
            if silenced { alertnessPrompter.silenced(prompt) }
            saveAlertnessMemory()
            if silenced {
                postureLogStore.append([.promptEvent(prompt, mode: .prompt, delivery: nil, silenced: true)])
            } else {
                raiseAlertnessPrompt(prompt, now: now)
            }
        }
    }

    /// The prompter's day counts, last prompt and week of tests, kept so a relaunch doesn't reset
    /// the budget, the 30-minute gap or the two tests a week.
    private func saveAlertnessMemory() {
        guard let data = try? JSONEncoder().encode(alertnessPrompter.memory) else { return }
        UserDefaults.standard.set(data, forKey: Keys.alertnessPrompterMemory)
    }

    /// How the open prompt is kept across launches.
    struct StoredAlertnessPrompt: Codable, Equatable {
        let id: TimeInterval
        let withTest: Bool
        /// Seconds since 1970.
        let sentAt: TimeInterval
    }

    /// At launch: a prompt left open by the last run is closed if its 5 minutes have passed, and
    /// otherwise waits out the rest of them.
    func resumeOpenAlertnessPrompt(now: Date = Date()) {
        guard let data = UserDefaults.standard.data(forKey: Keys.alertnessOpenPrompt),
              let stored = try? JSONDecoder().decode(StoredAlertnessPrompt.self, from: data) else { return }
        let prompt = AlertnessPrompt(id: stored.id, sign: nil, withTest: stored.withTest, would: false)
        let sentAt = Date(timeIntervalSince1970: stored.sentAt)
        openAlertnessPrompt = (prompt, sentAt)
        let left = Self.alertnessPromptExpiry - now.timeIntervalSince(sentAt)
        if left <= 0 {
            expireAlertnessPrompt(id: prompt.id)
        } else {
            schedulesAfter(left) { [weak self] in self?.expireAlertnessPrompt(id: prompt.id) }
        }
    }

    /// A metrics line as the prompter reads it. Away or calibrating is an absence; the eye signs
    /// only count with the face tracked for at least half the window. The turned share is passed
    /// only in Front Face (the look-away sign is Front Face's); the looked-down share in every mode.
    static func alertnessWindow(from line: PostureLogEvent, cameraMode: CameraMode) -> AlertnessWindow {
        let over = line.over ?? 0
        let faceRead = (line.faceTrackedShare ?? 0) >= 0.5
        return AlertnessWindow(
            t: line.t, present: line.value != "absent" && line.value != "calibrating",
            slouchedShare: over > 0 ? min(1, (line.slouched ?? 0) / Float(over)) : 0,
            longBlinks: faceRead ? line.longBlinks : nil, yawns: faceRead ? line.yawns : nil,
            sinceBreakMinutes: line.sinceBreakMinutes ?? 0,
            turnedShare: cameraMode == .frontFace ? line.turnedShare : nil,
            lookDownShare: line.lookDownShare)
    }

    private func startOfDay(_ t: TimeInterval) -> TimeInterval {
        Calendar.current.startOfDay(for: Date(timeIntervalSince1970: t)).timeIntervalSince1970
    }

    /// Today had a session, and counts as a day before today from tomorrow.
    private func noteAlertnessSessionDay(at t: TimeInterval) {
        let today = startOfDay(t)
        if alertnessSessionDays.insert(today).inserted {
            UserDefaults.standard.set(alertnessSessionDays.sorted(), forKey: Keys.alertnessSessionDays)
        }
        alertnessPrompter.sessionDays = alertnessSessionDays.filter { $0 < today }
    }

    /// A would-prompt, or any prompt in Log only, is logged and never sent. In Prompt the Watch
    /// asks, and the prompt closes there after 5 minutes unanswered.
    private func raiseAlertnessPrompt(_ prompt: AlertnessPrompt, now: Date) {
        guard !prompt.would, alertnessMode == .prompt else {
            postureLogStore.append([.promptEvent(prompt, mode: alertnessMode, delivery: nil)])
            return
        }
        let delivery = sendsAlertnessPrompt(watchService, true, prompt, now)
        postureLogStore.append([.promptEvent(prompt, mode: .prompt, delivery: delivery)])
        openAlertnessPrompt = (prompt, now)
        schedulesAfter(Self.alertnessPromptExpiry) { [weak self] in self?.expireAlertnessPrompt(id: prompt.id) }
    }

    /// Unanswered for 5 minutes: closed on the Watch, the only close ever sent, and logged.
    private func expireAlertnessPrompt(id: TimeInterval) {
        guard let open = openAlertnessPrompt, open.prompt.id == id else { return }
        openAlertnessPrompt = nil
        _ = sendsAlertnessPrompt(watchService, false, open.prompt, open.sentAt)
        postureLogStore.append([.promptClosedEvent(
            id: id, why: "unanswered",
            at: open.sentAt.addingTimeInterval(Self.alertnessPromptExpiry).timeIntervalSince1970)])
    }

    /// A rating from the Watch. For the open prompt: logged, the prompt closes (only here: the
    /// Watch already shows "Logged" or "Test ready on your phone", and a close would delete it),
    /// and its test, if it carried one, is offered. For a prompt already closed, or one never
    /// sent, it's late and offers no test. Dave's own (no id) never offers one. After Fading or
    /// Sleepy, the walk line, after the test if there is one. Only in Prompt: in Off or Log only a
    /// rating is logged, and nothing is offered or sent.
    func receiveAlertnessRating(_ report: WatchConnectivityService.AlertnessRatingReport, now: Date = Date()) {
        // Both ways below log the rating; then the Watch's tile hears so (2026-12-07).
        defer { confirmTile(report.rating.rawValue, at: report.at, now: now) }
        let tired = report.rating == .fading || report.rating == .sleepy
        guard let id = report.id, let open = openAlertnessPrompt, open.prompt.id == id else {
            postureLogStore.append([.ratingEvent(report, late: report.id != nil)])
            if tired { sendWalkLine(now: now) }
            return
        }
        openAlertnessPrompt = nil
        postureLogStore.append([.ratingEvent(report, late: false),
                                .promptClosedEvent(id: id, why: "answered", at: report.at.timeIntervalSince1970)])
        if open.prompt.withTest, alertnessMode == .prompt {
            if offerReactionTest(promptID: id, seconds: reactionTestSeconds, now: now) {
                if tired { walkLineAfterTest = id }
                return
            }
            // A test already open, or the last one's recalibration running: said, not lost.
            postureLogStore.append([.promptClosedEvent(id: id, why: "testBusy", at: now.timeIntervalSince1970)])
        }
        if tired { sendWalkLine(now: now) }
    }

    /// The Watch dropped a prompt that reached it too late: closed, so a rating for it is late.
    func alertnessPromptDropped(id: TimeInterval, lateBy: TimeInterval, now: Date = Date()) {
        if openAlertnessPrompt?.prompt.id == id { openAlertnessPrompt = nil }
        postureLogStore.append([.promptClosedEvent(id: id, why: "dropped", lateBy: lateBy,
                                                   at: now.timeIntervalSince1970)])
    }

    /// Sent only in Prompt. In Off or Log only it's logged as held, and in a silence as silenced.
    private func sendWalkLine(now: Date) {
        guard alertnessMode == .prompt else {
            postureLogStore.append([.walkHeldEvent(mode: alertnessMode, now: now)])
            return
        }
        guard !isSilenced(at: now.timeIntervalSince1970) else {
            postureLogStore.append([.walkHeldEvent(mode: alertnessMode, why: "silenced", now: now)])
            return
        }
        let delivery = sendsWalkLine(watchService, Self.walkLine)
        postureLogStore.append([.walkEvent(delivery, now: now)])
    }

    // MARK: - The eating check (2026-12-02)

    /// Jev's probability at or over which the Watch asks "Eating?".
    static let eatingLine = 0.7
    /// An unanswered "Eating?" closes after this long.
    static let lunchQuestionExpiry: TimeInterval = 300
    /// How long a check waits for a camera frame before giving up on its photo.
    static let lunchPhotoWait: TimeInterval = 2
    /// The marks the Watch's Eating tile sends: "eating", and "lunch" from a Watch on the build
    /// before Dave renamed it.
    nonisolated static let eatingMarks: Set<String> = ["eating", "lunch"]

    /// When to take a photo. Told here of each answer and of the Eating tile.
    var lunchCheck = LunchCheck()
    /// Takes the camera's next frame as the photo when asked; it watches the pipeline's frames.
    let lunchPhotoTaker = LunchPhotoTaker()
    private var lunchPhotoWatching: AnyCancellable?

    /// The check's photo, as a JPEG, or nil when there's no frame. Tests swap it.
    var takesLunchPhoto: @MainActor (LunchPhotoTaker) async -> Data? =
        { await $0.nextPhoto(within: AppModel.lunchPhotoWait) }
    /// Tells the Watch "Eating?" opened or closed: open, the question's id (its photo's time) and
    /// when it was sent. Tests swap it: the simulator has no Watch.
    var sendsLunchQuestion: @MainActor (WatchConnectivityService, Bool, TimeInterval, Date) -> SeatQuestionDelivery =
        { $0.sendEatingQuestion(open: $1, id: $2, sentAt: $3) }

    /// The check in flight, photo to answer, so a test can wait for it. One at a time.
    private(set) var lunchCheckRun: Task<Void, Never>?
    /// The last 8 questions answered, so the first answer for an id is the one that counts. An
    /// unanswered close isn't an answer: a late one still counts. Kept across launches.
    private var answeredLunchIds: [Double] =
        UserDefaults.standard.array(forKey: Keys.lunchAnsweredIds) as? [Double] ?? []
    /// "Eating?" on the Watch, until it's answered or expires. Kept across launches, as the
    /// alertness prompt is, so a relaunch still closes it on time and an on-time answer isn't late.
    private var openLunchQuestion: (id: TimeInterval, sentAt: Date)? {
        didSet {
            if let open = openLunchQuestion {
                UserDefaults.standard.set([open.id, open.sentAt.timeIntervalSince1970], forKey: Keys.lunchOpenQuestion)
            } else {
                UserDefaults.standard.removeObject(forKey: Keys.lunchOpenQuestion)
            }
        }
    }

    /// Hands the check the posture log's 10-second metrics lines, which come only while the camera
    /// runs and Dave is calibrated. A line saying "absent" is Dave away; one saying "test", or any
    /// while a test holds the camera, is a test. None while a check is in flight or "Eating?" is
    /// open, and none in a replay.
    func considerLunch(_ events: [PostureLogEvent], now: Date = Date()) {
        guard lunchCheckEnabled, !isReplaying, lunchCheckRun == nil, openLunchQuestion == nil else { return }
        for line in events where line.kind == "metrics" && !isSilenced(at: line.t) {
            let testing = testHoldsTheCamera || line.value == PostureLogRecorder.testState
            guard lunchCheck.shouldCheck(at: line.t, present: line.value != "absent", testRunning: testing)
            else { continue }
            saveLunchMemory()
            runLunchCheck(at: line.t)
            return
        }
    }

    /// The photo, then Jev's answer, off the main thread; the photo's time dates every line.
    private func runLunchCheck(at t: TimeInterval) {
        let client = JevLunchClient(endpoint: Self.jevProxyBase, transport: jevTransport)
        lunchCheckRun = Task { [weak self] in
            guard let self else { return }
            defer { self.lunchCheckRun = nil }
            guard let photo = await self.takesLunchPhoto(self.lunchPhotoTaker) else {
                self.postureLogStore.append([.eatingCheckEvent("failed", at: t, reason: "noPhoto")])
                return
            }
            // Switched off or silenced while the photo was taken (2026-12-02 fix wave): it goes nowhere.
            guard self.lunchCheckEnabled, !self.isSilenced(at: t) else { return }
            do {
                let eating = try await client.isEating(jpeg: photo)
                self.jevSaidEating(eating, photoAt: t)
            } catch {
                self.postureLogStore.append([.eatingCheckEvent("failed", at: t, reason: Self.lunchFailure(error))])
            }
        }
    }

    /// Under the line, logged. At or over it, the Watch asks, with the photo's time as the
    /// question's sending time, and it closes there after 5 minutes unanswered.
    /// Switched off or silenced while Jev answered: nothing asked and nothing logged, as if the
    /// check never ran.
    private func jevSaidEating(_ eating: Double, photoAt t: TimeInterval) {
        guard lunchCheckEnabled, !isSilenced(at: t) else { return }
        guard eating >= Self.eatingLine else {
            postureLogStore.append([.eatingCheckEvent("below", at: t, eating: eating)])
            return
        }
        let sentAt = Date(timeIntervalSince1970: t)
        let delivery = sendsLunchQuestion(watchService, true, t, sentAt)
        postureLogStore.append([.eatingCheckEvent("asked", at: t, eating: eating, via: delivery)])
        openLunchQuestion = (t, sentAt)
        schedulesAfter(Self.lunchQuestionExpiry) { [weak self] in
            self?.receiveLunchAnswer(nil, id: t, at: sentAt.addingTimeInterval(Self.lunchQuestionExpiry))
        }
    }

    /// Dave's answer to "Eating?" (nil: 5 minutes unanswered), logged at the photo. Yes pauses the
    /// check 60 minutes, No 30. An answer to a question no longer open still counts, logged as late.
    /// Unanswered closes the question on the Watch, the only close ever sent, with no pause.
    func receiveLunchAnswer(_ eating: Bool?, id: TimeInterval, at: Date) {
        let wasOpen = openLunchQuestion?.id == id
        guard let eating else {
            guard wasOpen, let open = openLunchQuestion else { return }
            openLunchQuestion = nil
            _ = sendsLunchQuestion(watchService, false, id, open.sentAt)
            postureLogStore.append([.eatingEvent("unanswered", at: id)])
            return
        }
        guard !answeredLunchIds.contains(id) else { return }
        answeredLunchIds.append(id)
        if answeredLunchIds.count > 8 { answeredLunchIds.removeFirst(answeredLunchIds.count - 8) }
        UserDefaults.standard.set(answeredLunchIds, forKey: Keys.lunchAnsweredIds)
        if wasOpen { openLunchQuestion = nil }
        lunchCheck.answered(eating, at: at.timeIntervalSince1970)
        saveLunchMemory()
        postureLogStore.append([.eatingEvent(eating ? "yes" : "no", at: id, late: !wasOpen)])
        // A Yes may be the Eating tile's tap with the question open (2026-12-07).
        if eating { confirmTile("eating", at: at) }
    }

    /// The Watch dropped "Eating?" as it came too late to show (2026-12-02 fix wave): closed, and
    /// logged "dropped" at the photo, so the expiry logs no "unanswered". No pause and no close sent:
    /// the Watch never showed it. A drop for a question no longer open (already closed, or a second
    /// delivery) is ignored.
    func lunchQuestionDropped(id: TimeInterval, lateBy: TimeInterval) {
        guard openLunchQuestion?.id == id else { return }
        openLunchQuestion = nil
        postureLogStore.append([.eatingEvent("dropped", at: id, lateBy: lateBy)])
    }

    /// At launch: a question left open by the last run is closed if its 5 minutes have passed, and
    /// otherwise waits out the rest of them.
    func resumeOpenLunchQuestion(now: Date = Date()) {
        guard let stored = UserDefaults.standard.array(forKey: Keys.lunchOpenQuestion) as? [Double],
              stored.count == 2 else { return }
        let id = stored[0], sentAt = Date(timeIntervalSince1970: stored[1])
        openLunchQuestion = (id, sentAt)
        let expiresAt = sentAt.addingTimeInterval(Self.lunchQuestionExpiry)
        let left = expiresAt.timeIntervalSince(now)
        if left <= 0 {
            receiveLunchAnswer(nil, id: id, at: expiresAt)
        } else {
            schedulesAfter(left) { [weak self] in self?.receiveLunchAnswer(nil, id: id, at: expiresAt) }
        }
    }

    /// The Watch's Eating tile: as a Yes, from the tap, and logged at it.
    private func eatingTileTapped(at: Date) {
        lunchCheck.confirmed(at: at.timeIntervalSince1970)
        saveLunchMemory()
        postureLogStore.append([.eatingEvent("tile", at: at.timeIntervalSince1970)])
    }

    /// The day's count, the 10 minutes and any pause, kept so a relaunch doesn't reset them.
    private func saveLunchMemory() {
        guard let data = try? JSONEncoder().encode(lunchCheck.memory) else { return }
        UserDefaults.standard.set(data, forKey: Keys.lunchCheckMemory)
    }

    /// Why a check failed, short, for its log line.
    private static func lunchFailure(_ error: Error) -> String {
        switch error as? JevClientError {
        case .unreachable: return "unreachable"
        case .busy: return "busy"
        case .proxyUnconfigured: return "proxyUnconfigured"
        case .rejected(let status): return "rejected \(status)"
        case .upstream(let status): return "upstream \(status)"
        case .malformedResponse: return "malformedResponse"
        case nil: return String(describing: error)
        }
    }

    // MARK: - Pipeline Setup

    private func setupPipeline() {
        pipeline.$latestSample
            .assign(to: &$latestSample)

        pipeline.$latestMetrics
            .assign(to: &$latestMetrics)

        pipeline.$currentMode
            .assign(to: &$currentMode)

        pipeline.$depthConfidence
            .assign(to: &$depthConfidence)

        pipeline.$trackingQuality
            .assign(to: &$trackingQuality)

        pipeline.$fps
            .assign(to: &$fps)

        pipeline.$poseConfidence
            .assign(to: &$poseConfidence)

        pipeline.$poseKeypointCount
            .assign(to: &$poseKeypointCount)

        pipeline.poseObservationPublisher
            .sink { [weak self] observation in
                guard let self, self.showCameraPreview else { return }
                // The pipeline's reading is the previous frame's, a tenth of a second old.
                let now = observation.timestamp
                let reading = PoseReading(
                    state: self.pipeline.postureState, pastLines: self.pipeline.slouchSignals,
                    headTurned: self.headTurned,
                    stateChangeIn: self.pipeline.stateChangeDueAt.map { $0 - now },
                    nudgeIn: self.pipeline.nudgeDueAt.map { $0 - now })
                self.trackedPoints = TrackedPose(keypoints: observation.keypoints,
                                                 orientation: self.pipeline.frameOrientation ?? .portrait,
                                                 reading: reading)
            }
            .store(in: &cancellables)
        pipeline.$poseKeypointCount
            .filter { $0 == 0 }
            .sink { [weak self] _ in self?.trackedPoints = nil }
            .store(in: &cancellables)

        pipeline.$missingCriticalJoints
            .assign(to: &$missingCriticalJoints)

        pipeline.$postureState
            .assign(to: &$postureState)

        pipeline.$nudgeDecision
            .assign(to: &$nudgeDecision)

        // Which slouch the posture card coaches: the frame's state, and its time, are set
        // before its decision.
        pipeline.$nudgeDecision
            .sink { [weak self] decision in
                guard let self, let frame = self.pipeline.latestFrame else { return }
                self.updateSlouchCoaching(state: self.pipeline.postureState, decision: decision,
                                          now: frame.time)
            }
            .store(in: &cancellables)

        pipeline.$headTurnShownSince
            .map { $0 != nil }
            .removeDuplicates()
            .assign(to: &$headTurned)

        pipeline.$thermalLevel
            .assign(to: &$thermalLevel)

        // Too hot: stop the camera too, not just the pipeline (2026-10-11).
        pipeline.$thermalLevel
            .removeDuplicates()
            .receive(on: RunLoop.main)
            .sink { [weak self] level in self?.applyHeatPause(level) }
            .store(in: &cancellables)

        // The posture log: one line per change, checked once per frame (the nudge decision is
        // published every frame, after the posture state and metrics it was decided from).
        // Subscribed before the nudge handler below, so a fire's line comes before its "watch"
        // line.
        pipeline.$nudgeDecision
            .sink { [weak self] decision in self?.logFrame(decision: decision) }
            .store(in: &cancellables)

        // The seat-change question in the posture log (2026-11-23): each suggestion, with the mode
        // it arrived in, and how each question closed. The publishers start nil: only real values
        // are logged. A close has no time of its own, so it takes the last frame's.
        // The setting reaches the pipeline at launch (didSet doesn't run in init), and the open
        // question is mirrored for the screens.
        pipeline.seatChangeMode = seatChangeMode
        // A replay's frames never raise a question here: the pipeline only logs during one, and this
        // mirrors nil and tells the Watch nothing, so no Recalibrate can follow a recording.
        // The "asked" line is written here, once the Watch has been told, so it can say how.
        pipeline.$seatChangeQuestion
            .sink { [weak self] question in
                guard let self else { return }
                let shown = self.isReplaying ? nil : question
                self.seatChangeQuestion = shown
                let delivery = self.tellWatchSeatQuestion(shown)
                if let shown, self.seatChangeMode == .ask {
                    self.logSeat(.seatEvent(shown.suggestion, mode: .ask,
                                            via: delivery?.rawValue))
                }
            }
            .store(in: &cancellables)
        watchService.onSeatAnswer = { [weak self] answer, id in self?.receiveWatchSeatAnswer(answer, id: id) }
        pipeline.$seatChangeSuggestion
            .compactMap { $0 }
            .sink { [weak self] suggestion in
                // In `.ask` the question's own sink writes the line, with how the Watch was told.
                guard let self, !self.isReplaying, self.pipeline.seatChangeMode != .ask else { return }
                self.logSeat(.seatEvent(suggestion, mode: self.pipeline.seatChangeMode))
            }
            .store(in: &cancellables)
        pipeline.$seatChangeClosed
            .compactMap { $0 }
            .sink { [weak self] outcome in
                guard let self, !self.isReplaying else { return }
                let t = self.pipeline.latestFrame?.time ?? Date().timeIntervalSince1970
                self.logSeat(.seatEvent(closed: outcome, at: t))
            }
            .store(in: &cancellables)

        // The posture log's folder gets the day so far as the app goes to the background
        // (2026-11-17), so it's there as Dave leaves his desk.
        NotificationCenter.default.publisher(for: UIApplication.didEnterBackgroundNotification)
            .sink { [weak self] _ in
                guard let self else { return }
                self.postureLogStore.append([self.appSwitchTracker.didEnterBackground(at: Date())])
                self.copyPostureLogBeforeSuspending()
            }
            .store(in: &cancellables)
        // Switching to another app at the desk is told from locking the phone (2026-12-03): a
        // switch's frame gap isn't a break.
        NotificationCenter.default.publisher(for: UIApplication.protectedDataWillBecomeUnavailableNotification)
            .sink { [weak self] _ in self?.appSwitchTracker.protectedDataWillBecomeUnavailable() }
            .store(in: &cancellables)
        NotificationCenter.default.publisher(for: UIApplication.willEnterForegroundNotification)
            .sink { [weak self] _ in
                guard let self else { return }
                let now = Date()
                let back = self.appSwitchTracker.willEnterForeground(at: now)
                if back.switched { self.postureLogRecorder.bridgeGap(at: now) }
                self.postureLogStore.append([back.event])
            }
            .store(in: &cancellables)

        // React to nudge fire decisions — deliver feedback and record.
        //
        // When the NudgeEngine decides to fire, we:
        // 1. Play an audio cue via AudioFeedbackService (Ticket 4.2)
        // 2. Send a haptic nudge to Apple Watch via WatchConnectivityService (Ticket 4.4)
        // 3. Record the nudge so the NudgeEngine starts its cooldown timer
        //
        // The audio cue respects system volume and the mute switch (because
        // AudioFeedbackService uses the .ambient audio session category).
        // The Watch haptic is delivered via WCSession sendMessage for <2s latency.
        pipeline.$nudgeDecision
            .sink { [weak self] decision in
                guard let self = self else { return }
                if case .fire(let reason) = decision {
                    // Play the audio feedback cue (subtle tone)
                    self.audioService.playNudgeCue()

                    // Send haptic nudge to Apple Watch, with what to do about it, and log how
                    // it went: straight to the open Watch app, or queued for a closed one.
                    // With its reason and which repeat it is, for the Watch's taps (2026-10-13).
                    let delivery = self.watchService.sendNudge(
                        body: reason.coachingMessage, reason: reason,
                        repeat: self.pipeline.nudgeRepeat) { [weak self] in
                        self?.postureLogStore.append([
                            PostureLogRecorder.watchEvent(.queuedAfterFailedSend, now: Date())])
                    }
                    self.postureLogStore.append([PostureLogRecorder.watchEvent(delivery, now: Date())])

                    // Record that the nudge was delivered so the NudgeEngine
                    // can start its cooldown timer and increment the hourly counter.
                    // The pipeline records it on its own frame clock. This used to pass
                    // the calendar clock, and the cooldown then never ended.
                    self.pipeline.recordNudgeFired()
                    // Calendar clock, compared only with the calendar clock below.
                    let now = Date().timeIntervalSince1970
                    self.lastNudgeFiredTime = now
                    print("🔔 Nudge fired at \(now)")
                }
            }
            .store(in: &cancellables)

        // Detect acknowledgement: when posture transitions from .bad to .good
        // within the acknowledgement window after a nudge fired, tell the
        // NudgeEngine the user responded to the nudge.
        //
        // `scan` keeps track of the previous state so we can detect transitions.
        // Each emission is a tuple of (previousState, currentState).
        // We filter for `.bad → .good` transitions, then check timing.
        pipeline.$postureState
            .scan((PostureState.absent, PostureState.absent)) { previousPair, newState in
                return (previousPair.1, newState)
            }
            .filter { oldState, newState in
                if case .good = newState, case .bad = oldState {
                    return true
                }
                return false
            }
            .sink { [weak self] _ in
                guard let self = self else { return }
                let now = Date().timeIntervalSince1970

                guard let nudgeTime = self.lastNudgeFiredTime else {
                    print("Posture corrected — no recent nudge to acknowledge")
                    return
                }

                let elapsed = now - nudgeTime
                if elapsed <= self.pipeline.thresholds.acknowledgementWindow {
                    self.pipeline.recordNudgeAcknowledgement()
                    self.lastNudgeFiredTime = nil
                    print("✅ Posture corrected — nudge acknowledged (\(String(format: "%.0f", elapsed))s after nudge)")
                } else {
                    print("Posture corrected — outside acknowledgement window (\(String(format: "%.0f", elapsed))s after nudge)")
                }
            }
            .store(in: &cancellables)

        // A baseline is for one way round: turning the phone asks for a new one.
        pipeline.$frameOrientation
            .compactMap { $0 }
            .removeDuplicates()
            .sink { [weak self] orientation in
                self?.cameraTurned(to: orientation)
            }
            .store(in: &cancellables)

        // While a reaction test holds judging, the metrics line goes on, saying "test" (2026-12-02).
        pipeline.suspendedFramePublisher
            .sink { [weak self] frame in self?.logTestFrame(personInView: frame.personInView) }
            .store(in: &cancellables)

        // Feed samples into the calibration engine while calibrating
        pipeline.$latestSample
            .compactMap { $0 }
            .sink { [weak self] sample in
                self?.feedCalibration(sample)
            }
            .store(in: &cancellables)
    }

    // MARK: - Stored data (2026-10-11)

    /// The app's daily data in Documents, from the scan at launch and after each delete.
    @Published private(set) var storedData: [StoredData.Item] = []

    /// How old data has to be before the main screen mentions it.
    static let storedDataNoticeDays = 30

    /// Scans Documents off the main thread. Runs at launch.
    func scanStoredData() async {
        storedData = await Task.detached(priority: .utility) { StoredData.scan() }.value
    }

    /// Deletes the app's daily data from before the last `days` days, then scans again.
    /// Returns the bytes freed.
    @discardableResult
    func deleteStoredData(olderThan days: Int) async -> Int64 {
        let old = StoredData.olderThan(days: days, in: storedData)
        let freed = await Task.detached(priority: .utility) { StoredData.delete(old) }.value
        await jevComparisonStore.reloadEarlierDays()
        await postureLogStore.recount()
        await scanStoredData()
        return freed
    }

    // MARK: - The posture log

    /// A frame's lines in the posture log, if anything changed. Not a replay's (2026-10-16): a
    /// recording isn't today's posture, and the TODAY card would have drawn it as if it were.
    func logFrame(decision: NudgeDecision, now: Date = Date()) {
        guard !isReplaying else { return }
        // The debug panel's numbers (2026-11-17). Missing is empty until the first camera frame.
        // First, as their line is dated at an earlier frame, so the file stays in time order.
        var events: [PostureLogEvent] = []
        if !missingCriticalJoints.isEmpty {
            events = postureLogRecorder.trackingEvents(PostureLogRecorder.TrackingFrame(
                quality: trackingQuality, poseConfidence: poseConfidence,
                keypoints: poseKeypointCount, missing: missingCriticalJoints), now: now)
        }
        // For tuning (2026-11-19): the judged frames' numbers each 10 seconds, the build and the
        // lines in force, and the baseline. Calibrating is logged as calibrating: with no
        // baseline every number is 0, and it read as sitting well.
        let thresholds = pipeline.thresholds
        // Every frame, judged or not: a break is an absence, and absent frames aren't judged.
        postureLogRecorder.notePresence(pipeline.postureState, now: now)
        if cameraMode == .frontFace, let frame = pipeline.latestFrame,
           let line = mirrorCheck.consider(
               keypoints: pipeline.latestKeypoints, projected: arFaceService.latestProjectedFace,
               frameTime: frame.time, orientation: (cameraOrientation ?? .portrait).rawValue, now: now) {
            events.append(line)
        }
        let faceService = arFaceService
        var metricsLines: [PostureLogEvent] = []
        if let baseline, !needsCalibration, let metrics = pipeline.latestMetrics {
            metricsLines = postureLogRecorder.metricsEvents(
                state: pipeline.postureState, metrics: metrics,
                head: pipeline.latestSample.map {
                    PostureLogRecorder.HeadShape(keypoints: pipeline.latestKeypoints, pitch: $0.headPitch)
                },
                // Front Face without its ARKit face: lost, not the 2D fallback's angles.
                headTurn: PostureLogRecorder.HeadTurnInput(
                    sample: pipeline.latestSample, baseline: baseline, camera: cameraMode),
                face: cameraMode == .frontFace
                    ? { faceService.faceSamples.summary(from: $0, to: $1) }
                    : { _, _ in nil },
                baselineTakenAt: baseline.timestamp,
                headDropLine: thresholds.headDropThreshold,
                forwardCreepLine: thresholds.forwardCreepThreshold, now: now)
            events += metricsLines
        }
        events += postureLogRecorder.settingsEvents(
            PostureLogRecorder.lines(of: thresholds), build: Self.build, camera: cameraMode.rawValue,
            alertness: .init(mode: alertnessMode, testsPerDay: reactionTestsPerDay, testSeconds: reactionTestSeconds),
            now: now)
        events += postureLogRecorder.calibrationEvents(needsCalibration ? nil : baseline, now: now)
        events += postureLogRecorder.events(
            state: needsCalibration ? .calibrating : pipeline.postureState, decision: decision,
            taskMode: pipeline.taskMode, metrics: pipeline.latestMetrics,
            headYaw: pipeline.latestSample.map { $0.headYaw - (baseline?.headYaw ?? 0) },
            nudgeRepeat: pipeline.nudgeRepeat, now: now)
        postureLogStore.append(events)
        considerAlertness(metricsLines, now: now)
        considerLunch(metricsLines, now: now)
        postureLogFolder.saveIfDue(now: now)
    }

    /// This build, as the "settings" line names it: "1.0 (61)".
    static let build: String = {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "?"
        let number = info?["CFBundleVersion"] as? String ?? "?"
        return "\(version) (\(number))"
    }()

    /// Copies the posture log to its folder in the time iOS gives a task it's told of.
    private func copyPostureLogBeforeSuspending() {
        guard postureLogFolder.name != nil else { return }
        let task = UIApplication.shared.beginBackgroundTask(withName: "Copy the posture log")
        Task {
            await postureLogFolder.save()
            if task != .invalid { UIApplication.shared.endBackgroundTask(task) }
        }
    }

    // MARK: - Heat

    /// Whether the camera is stopped because the phone is too hot.
    private(set) var cameraStoppedForHeat = false

    /// Starts a camera. Tests swap it: the simulator has no camera to see start.
    var startsCamera: @MainActor (any PoseProvider) async throws -> Void = { try await $0.start() }

    /// Starts the chosen camera, unless the phone is too hot: cooling down starts whichever is
    /// chosen by then (2026-10-16 audit). Switching camera during a heat pause started the new
    /// one, and so would the launch or "Try again".
    private func startChosenCamera() async throws {
        guard !cameraStoppedForHeat else { return }
        mirrorCheck.reset()
        try await startsCamera(activeService)
        alertnessSessionStarted(at: Date())
    }

    /// Stops the camera at a critical thermal level, and starts it again once the phone cools.
    /// During a replay too (2026-10-16 audit): the camera runs through one, and a level is only
    /// sent when it changes, so one reached during a replay was lost. A cool-down then left the
    /// camera off after the replay.
    func applyHeatPause(_ level: ThermalLevel) {
        switch HeatPause.action(for: level, cameraStoppedForHeat: cameraStoppedForHeat) {
        case .stopCamera:
            cameraStoppedForHeat = true
            activeService.stop()
        case .startCamera:
            cameraStoppedForHeat = false
            Task { try? await startChosenCamera() }
        case .none:
            break
        }
    }

    // MARK: - Watch Subscriptions

    private func setupWatchSubscriptions() {
        watchService.calibrationRequested
            .sink { [weak self] in
                self?.recalibrate()
            }
            .store(in: &cancellables)

        watchService.settingsReceived
            .sink { [weak self] settings in
                self?.applySettingsFromWatch(settings)
            }
            .store(in: &cancellables)

        // When each nudge reached the Watch, as the Watch reports it (2026-10-10).
        watchService.nudgeArrived
            .sink { [weak self] arrival in
                self?.postureLogStore.append([PostureLogRecorder.arrivalEvent(arrival)])
            }
            .store(in: &cancellables)

        // And what became of each nudge's notification there (2026-11-09).
        watchService.nudgeBannerReported
            .sink { [weak self] banner in
                self?.postureLogStore.append([PostureLogRecorder.bannerEvent(banner)])
            }
            .store(in: &cancellables)

        // Moments Dave marks on the Watch during a session (2026-11-27), at the time he tapped.
        // The Eating tile's mark also paces the eating check (2026-12-02).
        watchService.markReceived
            .sink { [weak self] mark in
                self?.postureLogStore.append([PostureLogRecorder.markEvent(mark)])
                self?.confirmTile(TileTally.key(forMark: mark.what), at: mark.at)
                if AppModel.eatingMarks.contains(mark.what) { self?.eatingTileTapped(at: mark.at) }
            }
            .store(in: &cancellables)

        // And what watchOS did with it, watched there for half a minute.
        watchService.nudgeNotificationReported
            .sink { [weak self] times in
                self?.postureLogStore.append([PostureLogRecorder.notificationEvent(times)])
            }
            .store(in: &cancellables)

        // The alertness check's ratings, and prompts that reached the Watch too late (2026-12-02).
        watchService.alertnessRatingReceived
            .sink { [weak self] report in self?.receiveAlertnessRating(report) }
            .store(in: &cancellables)
        watchService.alertnessPromptDropped
            .sink { [weak self] dropped in self?.alertnessPromptDropped(id: dropped.id, lateBy: dropped.lateBy) }
            .store(in: &cancellables)

        // "Eating?" answered on the Watch: a button, or the Eating tile with the question open.
        watchService.eatingAnswerReceived
            .sink { [weak self] answer in self?.receiveLunchAnswer(answer.eating, id: answer.id, at: answer.at) }
            .store(in: &cancellables)
        watchService.eatingQuestionDropped
            .sink { [weak self] dropped in self?.lunchQuestionDropped(id: dropped.id, lateBy: dropped.lateBy) }
            .store(in: &cancellables)

        // Silencing nudges from the Watch, and telling it when a silence ends.
        watchService.silenceRequested
            .sink { [weak self] minutes in self?.handleSilenceRequest(minutes: minutes) }
            .store(in: &cancellables)

        watchService.reachabilityChanged
            .filter { $0 }
            .sink { [weak self] _ in
                guard let self else { return }
                self.watchService.sendNudgeSilence(until: self.nudgesSilencedUntil)
            }
            .store(in: &cancellables)

        // Showing the camera's view from the Watch, to check you're in frame (2026-10-20). Every
        // request is answered, even one for what's already showing: the Watch's button may be out
        // of date.
        watchService.cameraPreviewRequested
            .sink { [weak self] show in self?.showCameraPreview = show }
            .store(in: &cancellables)

        watchService.reachabilityChanged
            .filter { $0 }
            .sink { [weak self] _ in
                guard let self else { return }
                self.sendsCameraPreview(self.watchService, self.showCameraPreview)
            }
            .store(in: &cancellables)

        // The Watch as a remote for Jev captures. See `JevRemote`.
        watchService.jevRemoteCommand
            .sink { [weak self] command in
                Task { @MainActor [weak self] in await self?.handleJevRemote(command) }
            }
            .store(in: &cancellables)

        watchService.reachabilityChanged
            .filter { $0 }
            .sink { [weak self] _ in
                self?.pushJevStatusToWatch(force: true)
                self?.pushPostureGlanceToWatch(force: true)
                // A question open as the Watch connects is put to it again.
                if let self, let id = self.seatQuestionToldToWatch {
                    _ = self.sendsSeatQuestion(self.watchService, true, id)
                }
            }
            .store(in: &cancellables)

        // Tracking and the thresholds' state change on their own while someone is getting into
        // position, so the status is re-checked once a second and sent only when it changed.
        // Your posture on the Watch the same way, and resent every 15 s while it holds.
        Timer.publish(every: 1, on: .main, in: .common)
            .autoconnect()
            .sink { [weak self] _ in
                self?.pushJevStatusToWatch(force: false)
                self?.pushPostureGlanceToWatch(force: false)
                if let self { self.updateCalmGlance(self.livePostureGlance()) }
            }
            .store(in: &cancellables)

        // A change of posture reaches the calm view at once, not on the next second. Received
        // on the next turn of the run loop: `$postureState` fires before the value is stored.
        $postureState
            .removeDuplicates()
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                if let self { self.updateCalmGlance(self.livePostureGlance()) }
            }
            .store(in: &cancellables)
    }

    // MARK: - The posture card's coaching

    private var slouchCoachingHold = SlouchCoaching()

    func updateSlouchCoaching(state: PostureState, decision: NudgeDecision, now: TimeInterval) {
        slouchCoachingHold.update(state: state, decision: decision, now: now)
        if slouchCoaching != slouchCoachingHold.reason { slouchCoaching = slouchCoachingHold.reason }
    }

    // MARK: - Posture on the Watch

    /// The last posture sent to the Watch, and when.
    private var lastPostureGlanceSent: (glance: PostureGlance, at: Date)?

    /// Your posture as the Watch shows it: slouching or not, since when (2026-10-11), and when
    /// the nudge is due (2026-10-13), from the pipeline's `nudgeDueAt`. Pure.
    ///
    /// The times are converted against the latest frame judged, and when it was (2026-10-16):
    /// with a shoulder hidden there's a frame but no new metrics, and converted against the last
    /// metrics the countdown climbed. With no frame for `framesStopAfter`, the camera has stopped
    /// (too hot, interrupted, a replay over) and the Watch is told so, not shown the last posture
    /// as if it were now.
    func postureGlance(wallNow: Date = Date(), latestFrame: Pipeline.JudgedFrame?,
                       nudgeDueAt: TimeInterval? = nil) -> PostureGlance {
        guard let latestFrame,
              wallNow.timeIntervalSince(latestFrame.judgedAt) <= PostureGlance.framesStopAfter
        else { return .paused }
        let frameNow = latestFrame.time
        let wallNow = latestFrame.judgedAt
        return PostureGlance(
            state: postureState,
            since: DriftClock.wallClockStart(postureState, frameNow: frameNow, wallNow: wallNow),
            // Only while the head is turned now (2026-12-08): the screens follow what the camera
            // sees, and the timer's grace period stays behind them.
            headTurnedSince: pipeline.headTurnShownSince.flatMap {
                DriftClock.wallClock(of: $0, frameNow: frameNow, wallNow: wallNow)
            },
            nudgeAt: nudgeDueAt.flatMap {
                DriftClock.wallClockAhead(of: $0, frameNow: frameNow, wallNow: wallNow)
            })
    }

    /// Your posture now, as the Watch is sent it, for the calm view (2026-10-20).
    func livePostureGlance(wallNow: Date = Date()) -> PostureGlance {
        postureGlance(wallNow: wallNow, latestFrame: pipeline.latestFrame,
                      nudgeDueAt: pipeline.nudgeDueAt)
    }

    /// Your posture for the calm view: the Watch's glance, held to its last times within a
    /// second as the Watch's is, so its timers can't jump between neighbouring seconds
    /// (2026-10-20 review). Taken each second by the Watch's timer, and when the posture
    /// changes. Read only by the calm view, so it isn't redrawn for every frame.
    @Published private(set) var calmGlance: PostureGlance = .paused

    func updateCalmGlance(_ glance: PostureGlance) {
        let steadied = glance.steadied(against: calmGlance)
        if steadied != calmGlance { calmGlance = steadied }
    }

    /// Whether a frame has been judged since the app opened: before one, the camera is starting.
    var cameraStarted: Bool { pipeline.latestFrame != nil }

    /// Sends your posture if the Watch app is open and it changed or is due again, or always if
    /// forced.
    private func pushPostureGlanceToWatch(force: Bool, now: Date = Date()) {
        guard watchService.isReachable else { return }
        let glance = postureGlance(wallNow: now, latestFrame: pipeline.latestFrame,
                                   nudgeDueAt: pipeline.nudgeDueAt)
            .steadied(against: lastPostureGlanceSent?.glance)
        guard force || PostureGlance.isDue(glance, lastSent: lastPostureGlanceSent?.glance,
                                           sentAt: lastPostureGlanceSent?.at, now: now)
        else { return }
        lastPostureGlanceSent = (glance, now)
        watchService.sendPostureGlance(glance)
    }

    // MARK: - Public Methods

    func startMonitoring() async {
        UIApplication.shared.isIdleTimerDisabled = true
        do {
            try await startChosenCamera()
            print("\(cameraMode) session started successfully")
        } catch {
            print("Failed to start \(cameraMode) service: \(error)")
        }
    }

    func stopMonitoring() {
        activeService.stop()
        UIApplication.shared.isIdleTimerDisabled = false
        print("\(cameraMode) session stopped")
    }

    /// Switch to a different camera mode at runtime.
    ///
    /// This method:
    /// 1. Stops the currently active camera source
    /// 2. Detaches it from the switchable provider
    /// 3. Attaches the new source
    /// 4. Starts the new source
    /// 5. Triggers recalibration (baseline is camera-specific)
    /// 6. Persists the choice to UserDefaults
    func switchCameraMode(to mode: CameraMode) async {
        guard mode != cameraMode else { return }

        // Never switch into face tracking on hardware that can't run it.
        guard mode != .frontFace || ARFaceTrackingService.isFaceTrackingSupported else {
            print("Ignoring switch to .frontFace — device lacks TrueDepth face tracking")
            return
        }

        // Capture the previous service before changing the mode
        let previousService = activeService

        // Update mode and persist immediately so the UI reflects the change right away
        cameraMode = mode
        UserDefaults.standard.set(mode.rawValue, forKey: Keys.cameraMode)
        pipeline.headTurnThresholds = Self.headTurnThresholds(for: mode)

        // Gate the viz turn↓tilt fade on the head source: off for ARKit-decoupled
        // .frontFace (round circle), the device-tuned legacy value otherwise.
        PostureVisualizationBinding.faceTrackingActive = (mode == .frontFace)

        // Yield so SwiftUI can update the picker before heavy camera work begins
        await Task.yield()

        // Stop and detach previous source
        previousService.stop()
        switchableProvider.detach()

        // Let the outgoing capture session actually release the camera before the new
        // one runs. ARKit/AVCapture `pause()`/`stopRunning()` return before the
        // hardware is freed, and .frontFace, .front2D and .rearDepth all contend for a
        // shared camera — starting the next session too eagerly stalls it (the
        // mode-switch camera war). This settle is timing-based; tune on device.
        try? await Task.sleep(for: .milliseconds(cameraReleaseSettleMs))

        // Attach and start new source
        switchableProvider.attach(source: providerForMode(mode))
        do {
            try await startChosenCamera()
            print("Switched to \(mode) — session started")
        } catch {
            print("Failed to start \(mode) service: \(error)")
        }

        // Baseline from the previous camera is not valid for the new one —
        // shoulder positions and scale differ between rear and front views.
        recalibrate()
    }

    func startCalibration() {
        countdownTimer?.invalidate()
        countdownTimer = nil
        countdownCompleted = false
        calibrationEngine.reset()
        calibrationStatus = .waiting
        calibrationProgress = 0
    }

    func recalibrate() {
        baseline = nil
        pipeline.baseline = nil
        UserDefaults.standard.removeObject(forKey: Self.baselineKey)
        needsCalibration = true
        startCalibration()
    }

    /// Restart the rear camera from its recovery screen.
    func retryRearCamera() async {
        guard cameraMode == .rearDepth else { return }
        arService.stop()
        do {
            try await startChosenCamera()
        } catch {
            print("Failed to restart rear camera: \(error)")
        }
    }

    /// Re-attempt starting the front camera after the user grants permission in Settings.
    func retryFrontCamera() async {
        guard cameraMode == .front2D || cameraMode == .frontFace else { return }
        do {
            try await startChosenCamera()
        } catch {
            print("Failed to start front camera: \(error)")
        }
    }

    // MARK: - Recording Controls

    func startRecording() {
        lastRecordingExport = nil
        let metadata = SessionMetadata(
            deviceModel: Self.deviceModelName(),
            depthAvailable: currentMode != .twoDOnly,
            thresholds: pipeline.thresholds,
            // Captured here or never: RawMetrics are all baseline-relative deltas, so without
            // the baseline that was live at record time the session cannot be replayed against
            // the threshold engine. The live baseline is cleared on recalibration and goes
            // stale after an hour, so it is unrecoverable after the fact.
            baseline: baseline
        )
        recorderService.startRecording(metadata: metadata)
        pipeline.recorder = recorderService
        isRecording = true
    }

    /// Attaches a human posture label to the session in progress.
    ///
    /// Stamped with the most recent recorded sample's timestamp, so the tag sits on the same
    /// clock as the samples it annotates (the camera frame clock). Stamping with `Date()`
    /// would put it on wall-clock and make it uncomparable to the sample stream.
    ///
    /// No-op when not recording, matching `RecorderService.addTag`.
    func tagCurrentSession(_ label: TagLabel) {
        guard isRecording else { return }
        recorderService.addTag(Tag(
            timestamp: recorderService.lastSampleTimestamp ?? 0,
            label: label,
            source: .manual
        ))
    }

    // MARK: - Jev classification (opt-in experiment, off by default, step 3b)
    //
    // This SHIPS — it is reachable in TestFlight, deliberately, so the experiment can be run on a
    // device remotely. It was `#if DEBUG` until 2026-09-24; that gate is gone, so read the
    // following as the current invariant rather than a historical note.
    //
    // WHAT PROTECTS THE USER NOW IS ONE BOOLEAN. `useJevClassifier` defaults to false and nothing
    // is sent until someone turns it on in the debug HUD. When it is on, a call sends nine
    // derived numbers plus tracking quality — no imagery — to a Cloudflare Worker, which forwards
    // to TypeSafe in the United States, where retention is open-ended. The threshold engine
    // remains the shipping classifier either way; Jev never drives a nudge.
    //
    // Because that default is the entire privacy boundary, it is pinned by a test
    // (QuantTests/JevPacingTests.test_useJevClassifier_shipsOff). Do not change it without
    // changing the README's privacy section in the same commit.
    //
    // The app still holds no credential: the Worker adds the TypeSafe bearer token. That is why
    // there is no key, no keychain and no xcconfig anywhere in this file — and why shipping this
    // path exposes an endpoint URL but never a secret.

    /// Opt-in from the debug HUD. Ships false, and that default is the only thing preventing
    /// posture data from leaving the device.
    @Published var useJevClassifier = false

    @Published private(set) var latestJevVerdict: JevVerdict?
    @Published private(set) var latestJevError: String?

    /// When the verdict above was produced. Surfaced because a call takes 130-475ms and runs on
    /// an interval, so the HUD is always showing a Jev verdict computed from an older frame than
    /// the threshold verdict beside it. Without this the two look simultaneous and are not.
    @Published private(set) var latestJevVerdictAt: Date?

    /// Step 3c's dataset.
    let jevComparisonStore = JevComparisonStore()

    /// One line per change in posture state, nudge decision and task mode, for reading back a
    /// real-use hour (2026-10-07). Local; it leaves the phone only through its export.
    let postureLogStore = PostureLogStore()
    /// The folder the posture log is copied into as it's written (2026-11-17).
    lazy var postureLogFolder = PostureLogFolder(store: postureLogStore)
    private var postureLogRecorder = PostureLogRecorder()
    /// The Front Face mirror check, once a session: reset when the camera starts.
    private var mirrorCheck = MirrorCheckSession()

    /// Minimum seconds between calls. Never per frame: 130ms p50 near the provider, 475ms p50
    /// and 715ms p99 from Europe via a gateway.
    var jevMinInterval: TimeInterval = 5

    private var lastJevAttemptAt: Date?

    static let jevProxyEndpoint = URL(string: "https://jev-proxy.quantaware.workers.dev/classify")!
    /// The proxy itself, for its other routes (the eating check's `/lunch`).
    static let jevProxyBase = jevProxyEndpoint.deletingLastPathComponent()

    /// How Jev calls leave the app. Swappable so tests never reach the network. Read once, when
    /// the first classification builds the client.
    var jevTransport: JevTransport = URLSessionJevTransport()

    private lazy var jevClient = JevClient(
        endpoint: Self.jevProxyEndpoint,
        transport: jevTransport
    )

    /// Seconds between a Watch tap and the capture. In the first device session every Watch
    /// capture had the head turned and tipped down: the glance at the wrist was being recorded.
    /// Three seconds is enough to lower the wrist and look back at the screen.
    var jevRemoteCaptureDelay: TimeInterval = 3

    /// Whether a classification can happen now, and if not, why not.
    ///
    /// This returns a *reason* rather than a bare `nil` because "Classify now" silently doing
    /// nothing is indistinguishable from a broken button — which is how it was first reported
    /// from a device. Each refusal is established from the pipeline, not assumed:
    /// the flag is off; there is no baseline (metrics are all-zero rather than nil before
    /// calibration, so optionality cannot be the gate); the sample is nil while metrics keep a
    /// stale value, which would pair fresh numbers with an old pose; the interval has not
    /// elapsed; or a value is non-finite and the proxy would 400.
    ///
    /// **Pure.** Marking the attempt belongs to whoever actually makes it — the HUD renders this
    /// on every redraw, and a query that mutated would reset the interval continuously.
    func jevGate(now: Date = Date()) -> JevGate {
        guard useJevClassifier else { return .disabled }
        guard let baseline else { return .notCalibrated }
        guard let sample = latestSample, let metrics = latestMetrics else { return .noPose }

        let elapsed = now.timeIntervalSince(lastJevAttemptAt ?? .distantPast)
        if elapsed < jevMinInterval {
            return .tooSoon(secondsRemaining: (jevMinInterval - elapsed).rounded())
        }

        guard let features = JevFeatures.make(sample: sample, metrics: metrics, baseline: baseline)
        else { return .unusableValues }

        return .ready(features)
    }

    /// The payload to send now, or `nil` if a classification should not happen.
    ///
    /// Unlike ``jevGate(now:)`` this MARKS the attempt, so the interval holds even if the call
    /// that follows fails.
    func jevPayloadIfDue(now: Date = Date()) -> JevFeatures? {
        guard case .ready(let features) = jevGate(now: now) else { return nil }
        lastJevAttemptAt = now
        return features
    }

    /// Classifies once, if due, and records the result either way.
    func classifyWithJevIfDue(now: Date = Date()) async {
        jevAttempts += 1
        let gate = jevGate(now: now)
        guard case .ready(let features) = gate else {
            // Surface the refusal instead of leaving the last state on screen. A tap that does
            // nothing and says nothing is a bug report waiting to happen.
            latestJevError = gate.message
            return
        }
        lastJevAttemptAt = now
        // Taken with the features, before the call: the answer arrives up to half a second later,
        // and the thresholds' state from then isn't the one that goes with this pose.
        let atPose = JevCaptureContext(thresholdState: postureState,
                                       thresholds: pipeline.thresholds,
                                       taskMode: pipeline.taskMode,
                                       shoulderSink: latestMetrics?.shoulderSink)
        do {
            let verdict = try await jevClient.classify(features)
            recordJevComparison(features: features, verdict: verdict, error: nil, atPose: atPose)
        } catch {
            recordJevComparison(features: features, verdict: nil, error: String(describing: error),
                                atPose: atPose)
        }
    }

    // MARK: Jev remote (Apple Watch)

    /// The last status sent to the Watch, so an unchanged one is not sent again every second.
    private var lastJevStatusSent: JevRemote.Status?

    /// Every call to ``classifyWithJevIfDue(now:)``, refused or not. See `JevRemote.Status.attempts`.
    private(set) var jevAttempts = 0

    /// What the Watch shows. Pure.
    func jevRemoteStatus() -> JevRemote.Status {
        let thr = JevRemote.stateName(postureState).0
        // The state's own start is a frame timestamp. Frames are on the calendar clock since
        // 2026-10-05 (FrameClock), but a replayed recording may not be, so measure the elapsed
        // time on the frame clock and count back from now. Whole seconds, so a once-a-second status doesn't
        // differ every time only by frame jitter.
        let since = DriftClock.wallClockStart(postureState, frameNow: latestMetrics?.timestamp)
            .map { $0.timeIntervalSince1970.rounded() }
        let store = jevComparisonStore
        let record = store.comparisons.last.map { r in
            JevRemote.Status.Record(
                id: r.id,
                jevClass: r.jev?.posture,
                jevConfidence: r.jev?.confidence,
                thresholdStateAtCapture: JevRemote.stateName(r.thresholdState).0,
                capturedAt: r.capturedAt.timeIntervalSince1970,
                judged: r.userVerdict?.rawValue,
                discarded: r.isDiscarded)
        }
        return JevRemote.Status(
            enabled: useJevClassifier,
            calibrated: !needsCalibration,
            tracking: trackingQuality.rawValue,
            thresholdState: thr,
            thresholdSince: since,
            notice: latestJevError,
            lastRecord: record,
            judgedCount: store.adjudicatedCount,
            total: store.comparisons.count,
            trueClassOptions: JevClass.allCases.map(\.rawValue),
            attempts: jevAttempts,
            captureDelay: jevRemoteCaptureDelay,
            headTurnedSince: pipeline.headTurnedSince.flatMap {
                DriftClock.wallClock(of: $0, frameNow: latestMetrics?.timestamp)
            }.map { $0.timeIntervalSince1970.rounded() })
    }

    /// Acts on a request from the Watch, then reports back.
    ///
    /// A classify goes through the same gate as the on-screen button, so the Watch can't do
    /// anything the button couldn't, including switching the classifier on.
    func handleJevRemote(_ command: JevRemote.Command) async {
        switch command {
        case .classify:
            // Wait for the wrist to go down and the eyes to come back to the screen, unless the
            // answer is a refusal that waiting can't change.
            switch jevGate() {
            case .disabled, .notCalibrated:
                break
            default:
                if jevRemoteCaptureDelay > 0 {
                    try? await Task.sleep(for: .seconds(jevRemoteCaptureDelay))
                }
            }
            await classifyWithJevIfDue()
        case .judge(let id, let verdict, let trueClass):
            jevComparisonStore.setUserVerdict(id: id, verdict: verdict, trueClass: trueClass)
        case .discard(let id):
            jevComparisonStore.setDiscarded(id: id)
        case .statusRequest:
            break
        }
        pushJevStatusToWatch(force: true)
    }

    /// Sends the status if the Watch app is open and the status changed, or always if forced.
    private func pushJevStatusToWatch(force: Bool) {
        guard watchService.isReachable else { return }
        let status = jevRemoteStatus()
        guard force || status != lastJevStatusSent else { return }
        lastJevStatusSent = status
        watchService.sendJevStatus(status)
    }

    /// Stores the comparison and publishes the latest verdict.
    ///
    /// A failure is recorded too: that Jev was unavailable at a moment the thresholds had an
    /// opinion is itself a data point about whether this is worth shipping.
    /// `atPose` is what the thresholds were doing when the features were taken. Nil means "now",
    /// for callers that record at the moment of the pose.
    func recordJevComparison(features: JevFeatures, verdict: JevVerdict?, error: String?,
                             atPose: JevCaptureContext? = nil) {
        let context = atPose ?? JevCaptureContext(thresholdState: postureState,
                                                  thresholds: pipeline.thresholds,
                                                  taskMode: pipeline.taskMode,
                                                  shoulderSink: latestMetrics?.shoulderSink)
        latestJevVerdict = verdict
        latestJevError = error
        latestJevVerdictAt = Date()
        jevComparisonStore.add(JevComparisonRecord(
            id: UUID(),
            capturedAt: Date(),
            features: features,
            baseline: baseline ?? Baseline(
                timestamp: Date(), shoulderMidpoint: .zero, headPosition: .zero,
                torsoAngle: 0, shoulderWidth: 0, depthAvailable: false),
            thresholdState: context.thresholdState,
            thresholds: context.thresholds,
            taskMode: context.taskMode,
            jev: verdict,
            jevError: error,
            shoulderSink: context.shoulderSink
        ))
    }

    @discardableResult
    func stopRecording() -> URL? {
        pipeline.recorder = nil
        isRecording = false
        guard let session = recorderService.stopRecording() else { return nil }
        lastRecordingExport = exportSession(session)
        return lastRecordingExport
    }

    /// The last recording's file, offered for sharing until the next one starts. Kept here, not
    /// in the debug panel, which a switch to the calm view takes off the screen (2026-10-20).
    @Published private(set) var lastRecordingExport: URL?

    // MARK: - Replay Controls

    func loadSession(_ url: URL) throws {
        let data = try Data(contentsOf: url)
        // The same date format `exportSession` writes (2026-10-11: it couldn't read them back).
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let session = try decoder.decode(RecordedSession.self, from: data)
        replayService.load(session: session)
    }

    /// The replay playing now, so the end of one stopped and replaced can't end the next.
    private var replayProvider: ReplayPoseProvider?

    /// Plays the loaded recording through the pipeline, in place of the camera, until it ends
    /// or `stopReplay()`. Until it ends (2026-10-19 review): starting playback returns straight
    /// away, and `isReplaying` went false on the next turn of the main thread, so a recording
    /// playing was logged as today's posture. When it ends the camera's frames come back, as
    /// after `stopReplay()`; they used to stay detached.
    func startReplay() {
        let provider = ReplayPoseProvider(replayService: replayService)
        // Attached before the timeline is reset (2026-10-19 review): a camera frame handed in
        // between the two was the first frame of the replay's timeline.
        switchableProvider.attach(source: provider)
        // A recording's frames must not ask a question: Recalibrate would delete the real baseline.
        // Log only for its length (restored in `stopReplay`); that closes any real open question.
        if seatModeBeforeReplay == nil { seatModeBeforeReplay = pipeline.seatChangeMode }
        pipeline.seatChangeMode = .logOnly
        pipeline.resetTimeline()  // the recording runs on its own clock
        isReplaying = true
        replayProvider = provider
        Task {
            try? await provider.start()
            await provider.finished()
            if replayProvider === provider { stopReplay() }
        }
    }

    func stopReplay() {
        replayService.stop()
        replayProvider = nil
        switchableProvider.detach()
        switchableProvider.attach(source: providerForMode(cameraMode))
        pipeline.resetTimeline()
        isReplaying = false
        if let mode = seatModeBeforeReplay {
            pipeline.seatChangeMode = mode
            seatModeBeforeReplay = nil
        }
    }

    /// The pipeline's seat mode before a replay made it log-only.
    private var seatModeBeforeReplay: SeatChangeMode?

    func resetCalibrationSettings() {
        maxPositionVariance = Self.defaultMaxPositionVariance
        maxAngleVariance = Self.defaultMaxAngleVariance
        samplingDuration = Self.defaultSamplingDuration
        countdownDuration = Self.defaultCountdownDuration
    }

    func resetPostureSettings() {
        forwardCreepThreshold = Self.defaultForwardCreepThreshold
        twistThreshold = Self.defaultTwistThreshold
        sideLeanThreshold = Self.defaultSideLeanThreshold
        driftingToBadThreshold = Self.defaultDriftingToBadThreshold
        headDropThreshold = Self.defaultHeadDropThreshold
        shoulderRoundingThreshold = Self.defaultShoulderRoundingThreshold
        slouchDurationBeforeNudge = Self.defaultSlouchDurationBeforeNudge
        nudgeCooldown = Self.defaultNudgeCooldown
        maxNudgesPerHour = Self.defaultMaxNudgesPerHour
        syncSettingsToWatch()
    }

    // MARK: - Private Methods

    /// Returns the PoseProvider for the given camera mode.
    private func providerForMode(_ mode: CameraMode) -> any PoseProvider {
        switch mode {
        case .rearDepth: return arService
        case .front2D: return frontService
        case .frontFace: return arFaceService
        }
    }

    /// The currently active camera service, based on `cameraMode`.
    private var activeService: any PoseProvider {
        providerForMode(cameraMode)
    }

    private func exportSession(_ session: RecordedSession) -> URL? {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(session) else { return nil }
        let fileName = "posture-session-\(session.id.uuidString.prefix(8)).json"
        let url = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent(fileName)
        do {
            try data.write(to: url)
            return url
        } catch {
            print("Failed to export session: \(error)")
            return nil
        }
    }

    private static func deviceModelName() -> String {
        var systemInfo = utsname()
        uname(&systemInfo)
        return withUnsafePointer(to: &systemInfo.machine) {
            $0.withMemoryRebound(to: CChar.self, capacity: 1) {
                String(validatingCString: $0) ?? "Unknown"
            }
        }
    }

    private func rebuildCalibrationEngine() {
        let config = CalibrationConfig(
            samplingDuration: samplingDuration,
            maxPositionVariance: maxPositionVariance,
            maxAngleVariance: maxAngleVariance
        )
        calibrationEngine = CalibrationEngine(config: config)
    }

    private func updatePipelineThresholds() {
        var t = pipeline.thresholds
        t.forwardCreepThreshold = forwardCreepThreshold
        t.twistThreshold = twistThreshold
        t.sideLeanThreshold = sideLeanThreshold
        t.driftingToBadThreshold = driftingToBadThreshold
        t.headDropThreshold = headDropThreshold
        t.shoulderRoundingThreshold = shoulderRoundingThreshold
        t.slouchDurationBeforeNudge = slouchDurationBeforeNudge
        t.nudgeCooldown = nudgeCooldown
        t.maxNudgesPerHour = maxNudgesPerHour
        pipeline.thresholds = t
    }

    /// Debounce for `syncSettingsToWatch()`: the settings `didSet`s fire once
    /// per slider tick, and `applySettingsFromWatch` writes eight properties
    /// back-to-back — each re-triggering a sync, i.e. an echo straight back at
    /// the watch. Coalescing to one WCSession message after the burst settles
    /// keeps the channel quiet without changing what the watch eventually sees.
    private(set) var settingsSyncTask: Task<Void, Never>?

    func syncSettingsToWatch() {
        settingsSyncTask?.cancel()
        settingsSyncTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 300_000_000)
            guard !Task.isCancelled, let self else { return }
            self.sendSettingsToWatchNow()
        }
    }

    private func sendSettingsToWatchNow() {
        let settings: [String: Any] = [
            Keys.maxPositionVariance: maxPositionVariance,
            Keys.maxAngleVariance: maxAngleVariance,
            Keys.samplingDuration: samplingDuration,
            Keys.countdownDuration: countdownDuration,
            Keys.forwardCreepThreshold: forwardCreepThreshold,
            Keys.twistThreshold: twistThreshold,
            Keys.sideLeanThreshold: sideLeanThreshold,
            Keys.driftingToBadThreshold: driftingToBadThreshold
        ]
        watchService.sendSettings(settings)
    }

    private func applySettingsFromWatch(_ settings: [String: Any]) {
        if let val = settings[Keys.maxPositionVariance] as? Float {
            maxPositionVariance = val
        }
        if let val = settings[Keys.maxAngleVariance] as? Float {
            maxAngleVariance = val
        }
        if let val = settings[Keys.samplingDuration] as? Double {
            samplingDuration = val
        }
        if let val = settings[Keys.countdownDuration] as? Int {
            countdownDuration = val
        }
        if let val = settings[Keys.forwardCreepThreshold] as? Float {
            forwardCreepThreshold = val
        }
        if let val = settings[Keys.twistThreshold] as? Float {
            twistThreshold = val
        }
        if let val = settings[Keys.sideLeanThreshold] as? Float {
            sideLeanThreshold = val
        }
        if let val = settings[Keys.driftingToBadThreshold] as? Double {
            driftingToBadThreshold = val
        }
    }

    private func feedCalibration(_ sample: PoseSample) {
        // Not on frames from the phone in Dave's hand during a reaction test (2026-12-02): it
        // recalibrates once back on its stand.
        guard needsCalibration, reactionTestStage == nil else { return }

        // While waiting, detect good tracking and start countdown
        if case .waiting = calibrationStatus, !countdownCompleted {
            guard sample.trackingQuality >= .good else { return }
            startCountdown()
            return
        }

        // During countdown, don't feed samples to the engine
        if case .countdown = calibrationStatus {
            // If tracking drops during countdown, cancel and go back to waiting
            if sample.trackingQuality < .good {
                countdownTimer?.invalidate()
                countdownTimer = nil
                countdownCompleted = false
                calibrationStatus = .waiting
            }
            return
        }

        let status = calibrationEngine.addSample(sample)
        calibrationStatus = status
        calibrationProgress = calibrationEngine.progress

        if case .success = status, let newBaseline = calibrationEngine.resultBaseline {
            adoptBaseline(newBaseline)
        }
    }

    /// Takes a calibration's baseline as the one to measure from, and saves it, marked with the
    /// way round the camera's frames are (upright until a frame has said).
    func adoptBaseline(_ newBaseline: Baseline) {
        let oriented = newBaseline.oriented(cameraOrientation ?? .portrait)
        baseline = oriented
        pipeline.baseline = oriented
        needsCalibration = false
        saveBaseline(oriented)
        // The prompter's levels and wait restart; after a reaction test, judging resumes.
        alertnessPrompter.calibrated(at: Date().timeIntervalSince1970)
        if let test = testAwaitingBaseline {
            testAwaitingBaseline = nil
            resumeJudging(test, now: Date())
        }
    }

    /// Which way round the camera's frames are, from the pipeline: nil until a frame has come.
    private(set) var cameraOrientation: FrameOrientation?

    /// The camera's frames came round the other way (2026-11-11): the phone was turned on its side
    /// or back upright, or this is the first frame. A baseline taken the other way round doesn't
    /// fit, as the camera moved and the frame's sides swapped, so it asks for a new calibration;
    /// so does a calibration still running.
    func cameraTurned(to orientation: FrameOrientation) {
        cameraOrientation = orientation
        postureLogStore.append([PostureLogRecorder.cameraEvent(orientation, now: Date())])
        // Not while a reaction test holds the camera (2026-12-02): the phone turns in Dave's hand,
        // and the baseline is kept for its return. Checked again when judging resumes.
        guard !testHoldsTheCamera else { return }
        if needsCalibration || baseline?.orientation != orientation {
            recalibrate()
        }
    }

    private func startCountdown() {
        countdownRemaining = countdownDuration
        calibrationStatus = .countdown(countdownRemaining)

        countdownTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] timer in
            MainActor.assumeIsolated {
                guard let self = self else {
                    timer.invalidate()
                    return
                }
                self.countdownRemaining -= 1
                if self.countdownRemaining > 0 {
                    self.calibrationStatus = .countdown(self.countdownRemaining)
                } else {
                    timer.invalidate()
                    self.countdownTimer = nil
                    self.countdownCompleted = true
                    // Countdown finished — engine is in .waiting state,
                    // so the next good sample will start sampling
                    self.calibrationStatus = .waiting
                }
            }
        }
    }

    // MARK: - Persistence

    private func saveBaseline(_ baseline: Baseline) {
        guard let data = try? JSONEncoder().encode(baseline) else { return }
        UserDefaults.standard.set(data, forKey: Self.baselineKey)
    }

    private func loadBaseline() {
        guard let data = UserDefaults.standard.data(forKey: Self.baselineKey),
              let saved = try? JSONDecoder().decode(Baseline.self, from: data) else {
            return
        }

        if saved.isStale() {
            UserDefaults.standard.removeObject(forKey: Self.baselineKey)
            return
        }

        baseline = saved
        pipeline.baseline = saved
        needsCalibration = false
    }
}

/// A reaction test on offer (2026-12-02): from a prompt that carried one, or started by Dave
/// (`promptID` nil), with its length in seconds.
struct ReactionTestOffer: Equatable {
    let promptID: TimeInterval?
    let seconds: Int
    let offeredAt: Date
}

/// Which of a reaction test's screens shows: the offer with Start and "Not now", the test, "Logged"
/// for 2 s after one that ran its length, then "Put me back on the stand".
enum ReactionTestStage: Equatable {
    case offered, running, logged, returning
}
