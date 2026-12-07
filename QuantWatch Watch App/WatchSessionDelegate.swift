//
//  WatchSessionDelegate.swift
//  QuantWatch Watch App
//
//  Created for Ticket 4.4 — WatchConnectivity Setup
//
//  Receives nudge events from the iPhone and plays a haptic tap.
//

import SwiftUI
import WatchConnectivity
import WatchKit
import UserNotifications
import os.log

/// Receives nudge messages from the iPhone and delivers haptic feedback.
///
/// Activates the WCSession on init and listens for `["type": "nudge"]`
/// messages. When one arrives, plays a `.notification` haptic on the Watch.
final class WatchSessionDelegate: NSObject, ObservableObject {

    /// The one the app uses. Shared so that a background wake for a queued nudge, which may come
    /// before any screen is shown, reaches the same activated session (2026-10-08).
    static let shared = WatchSessionDelegate()

    // MARK: - Published State

    /// Timestamp of the last nudge received, for debug display.
    @Published var lastNudgeTime: Date?

    /// The last nudge's line, shown under its time (2026-10-08: the screen only showed the time).
    @Published var lastNudgeBody: String?

    /// The nudge the app is showing on its screen, from one that came with the app in front
    /// (2026-11-09), until it's dismissed or the next takes its place.
    @Published var nudgeOnScreen: NudgeOnScreen?

    /// When the phone says silenced nudges resume, or nil.
    @Published var nudgesSilencedUntil: Date?

    /// Whether the phone says the camera's view is showing (2026-10-20). Hidden until it says.
    @Published var phoneShowsCamera = false

    /// Whether the WCSession is currently activated and reachable.
    @Published var isConnected: Bool = false

    /// Your posture as the phone last reported it, and when that came (2026-10-11). See
    /// `PostureGlance`.
    @Published var postureGlance: PostureGlance?
    @Published var postureGlanceReceivedAt: Date?

    // MARK: - Jev capture remote

    /// The phone's latest report. Nil until the phone answers.
    @Published var jevStatus: JevRemoteStatus?

    /// True from a Classify tap until the phone's answer to it arrives.
    @Published var jevBusy = false

    /// When the pending tap was made, for the countdown to the phone's capture.
    @Published var jevTapDate: Date?

    /// Whether the phone app can take a message right now. Taps need this; nudges do not.
    @Published var isPhoneReachable = false

    /// The phone's attempt count and newest record when the pending tap was sent.
    private var pendingTap: (attempts: Int, recordID: UUID?, token: UUID)?

    // MARK: - Calibration Settings (synced from iPhone)

    @Published var maxPositionVariance: Float = 0.06
    @Published var maxAngleVariance: Float = 6.0
    @Published var samplingDuration: Double = 5.0
    @Published var countdownDuration: Int = 3

    // MARK: - Posture Threshold Settings (synced from iPhone)
    // Defaults must match PostureThresholds() in PostureLogic

    @Published var forwardCreepThreshold: Float = 0.06   // 6% since 2026-10-10
    @Published var twistThreshold: Float = 15.0
    @Published var sideLeanThreshold: Float = 0.08
    @Published var driftingToBadThreshold: Double = 60.0

    // MARK: - Settings Keys

    private enum Keys {
        static let maxPositionVariance = "com.quant.cal.maxPositionVariance"
        static let maxAngleVariance = "com.quant.cal.maxAngleVariance"
        static let samplingDuration = "com.quant.cal.samplingDuration"
        static let countdownDuration = "com.quant.cal.countdownDuration"
        static let forwardCreepThreshold = "com.quant.posture.forwardCreep.v2"  // the phone's key
        static let twistThreshold = "com.quant.posture.twist"
        static let sideLeanThreshold = "com.quant.posture.sideLean"
        static let driftingToBadThreshold = "com.quant.posture.driftingToBad"
    }

    // MARK: - Private Properties

    private let logger = Logger(subsystem: "com.quant.posture", category: "WatchSession")

    // MARK: - Initialization

    /// Posted notifications not yet added, so a background wake isn't ended before they are.
    private let notificationsBeingAdded = DispatchGroup()

    // MARK: - The app's state (2026-11-09)

    /// Set from the scene phase on the main queue, read as a nudge arrives on WatchConnectivity's
    /// queue. "background" until a scene says otherwise: a queued nudge can launch the app in the
    /// background.
    private let appStateLock = NSLock()
    private var currentAppState = "background"

    var appState: String {
        appStateLock.lock()
        defer { appStateLock.unlock() }
        return currentAppState
    }

    func appPhaseChanged(_ phase: ScenePhase) {
        let name = NudgeMessage.appState(phase)
        appStateLock.lock()
        currentAppState = name
        appStateLock.unlock()
    }

    /// `activatesSession: false` is for tests: no WCSession, no notification delegate.
    init(activatesSession: Bool = true) {
        super.init()
        guard activatesSession else { return }
        // Before launch finishes, so a nudge arriving with the app open shows as a banner.
        UNUserNotificationCenter.current().delegate = self
        // The seat question's buttons. This replaces the whole set; the nudge has no category.
        UNUserNotificationCenter.current().setNotificationCategories([SeatChangeRemote.category, AlertnessRemote.category,
                                                                          EatingRemote.category])
        guard WCSession.isSupported() else {
            logger.info("WCSession not supported on this device")
            return
        }
        let session = WCSession.default
        session.delegate = self
        session.activate()
        logger.info("WCSession activation requested on Watch")
    }

    // MARK: - Public Methods

    /// Request notification permission so nudges can appear as visible alerts.
    func requestNotificationPermission() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { granted, error in
            if let error {
                self.logger.error("Notification permission error: \(error.localizedDescription)")
            } else {
                self.logger.info("Notification permission granted: \(granted)")
            }
        }
    }

    /// Send a calibration request to the iPhone.
    func sendCalibrateRequest() {
        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        guard session.activationState == .activated else {
            logger.warning("WCSession not activated — cannot send calibrate request")
            return
        }

        let message: [String: Any] = ["type": "calibrate"]
        if session.isReachable {
            session.sendMessage(message, replyHandler: nil) { [weak self] error in
                self?.logger.error("Failed to send calibrate request: \(error.localizedDescription)")
            }
            logger.info("⌚ Calibrate request sent to iPhone")
        } else {
            logger.warning("iPhone not reachable — cannot send calibrate request")
        }
    }

    // MARK: - Jev capture remote

    /// Ask the phone to classify the posture you are holding right now.
    ///
    /// This is the point of the remote: tapping the phone meant leaning toward it, and the
    /// capture recorded the lean. The haptic says how it went, so you needn't look.
    func sendJevClassify() {
        guard !jevBusy else { return }
        beginJevTap()
        if !sendToPhone(JevRemoteMessage.classify(), what: "classify") {
            cancelJevTap()
        }
    }

    /// Judge the capture the Watch is showing. Names the record, so a capture that lands in
    /// between can't take the judgement meant for this one.
    func sendJevJudge(recordID: UUID, verdict: JevRemoteVerdict, trueClass: String? = nil) {
        sendToPhone(JevRemoteMessage.judge(recordID: recordID, verdict: verdict, trueClass: trueClass),
                    what: "judge")
    }

    /// Flag the capture as a mistake. It stays on the phone, marked, and the analysis skips it.
    func sendJevDiscard(recordID: UUID) {
        sendToPhone(JevRemoteMessage.discard(recordID: recordID), what: "discard")
    }

    /// Ask the phone for a fresh status, as when the capture screen opens.
    func requestJevStatus() {
        sendToPhone(JevRemoteMessage.statusRequest(), what: "status request")
    }

    /// Marks a tap as waiting for its answer. Split out of ``sendJevClassify()`` so tests can
    /// drive it without a paired phone.
    func beginJevTap() {
        let token = UUID()
        pendingTap = (jevStatus?.attempts ?? -1, jevStatus?.lastRecord?.id, token)
        jevBusy = true
        jevTapDate = Date()
        // The phone waits `captureDelay`, then answers well within a second. If nothing comes
        // back after that, don't stay stuck.
        let timeout = 10 + (jevStatus?.captureDelay ?? 0)
        DispatchQueue.main.asyncAfter(deadline: .now() + timeout) { [weak self] in
            guard let self, self.pendingTap?.token == token else { return }
            self.cancelJevTap()
            WKInterfaceDevice.current().play(.failure)
        }
    }

    private func cancelJevTap() {
        pendingTap = nil
        jevBusy = false
        jevTapDate = nil
    }

    /// Takes in a status from the phone, and settles a pending tap if this is its answer.
    func receiveJevStatus(_ status: JevRemoteStatus) {
        jevStatus = status
        guard let pending = pendingTap,
              let outcome = JevRemoteStatus.outcome(of: status, previousRecordID: pending.recordID,
                                                    attemptsWhenSent: pending.attempts)
        else { return }
        cancelJevTap()
        WKInterfaceDevice.current().play(outcome == .captured ? .success : .failure)
    }

    @discardableResult
    private func sendToPhone(_ message: [String: Any], what: String) -> Bool {
        guard WCSession.isSupported() else { return false }
        let session = WCSession.default
        guard session.activationState == .activated, session.isReachable else {
            logger.warning("iPhone not reachable — cannot send \(what)")
            return false
        }
        session.sendMessage(message, replyHandler: nil) { [weak self] error in
            self?.logger.error("Failed to send \(what): \(error.localizedDescription)")
        }
        return true
    }

    /// The phone opened or closed the "Moved your seat?" question (2026-11-23). Opened: the nudge
    /// buzz and a notification with Recalibrate and Dismiss, replacing any earlier one. Closed
    /// (answered on the phone, or timed out): the notification goes.
    /// Questions the phone closed. The question can arrive by message or queued; an open that
    /// comes after its close (queued copies are late) must not post. Main thread only.
    private var closedSeatQuestions = SeatChangeRemote.ClosedQuestions()

    func receiveSeatQuestion(open: Bool, id: TimeInterval) {
        let center = UNUserNotificationCenter.current()
        let identifier = SeatChangeRemote.notificationIdentifier
        if !open { closedSeatQuestions.noteClosed(id) }
        guard open else {
            center.removePendingNotificationRequests(withIdentifiers: [identifier])
            center.removeDeliveredNotifications(withIdentifiers: [identifier])
            return
        }
        guard !closedSeatQuestions.isClosed(id) else { return }
        NudgeHaptics.play([.notification], from: Date())
        center.add(UNNotificationRequest(identifier: identifier,
                                         content: NudgeMessage.seatQuestionContent(id: id),
                                         trigger: nil)) { error in
            if let error {
                self.logger.error("Failed to post the seat question: \(error.localizedDescription)")
            }
        }
    }

    /// Prompts the phone closed or this Watch dropped as too late. Main thread only.
    private var closedAlertnessPrompts = AlertnessRemote.ClosedPrompts()

    /// The prompt the Watch is showing, until it's rated, closed or dropped (2026-12-02 fix wave),
    /// so a rating from the tiles answers it. Main thread only.
    @Published private(set) var openAlertnessPrompt: AlertnessRemote.OpenPrompt? {
        didSet { if openAlertnessPrompt?.id != oldValue?.id { takeOffScreenUnanswered(oldValue?.id) } }
    }

    /// Whether each tile's taps are in the phone's log, and today's counts (2026-12-07). Main thread.
    @Published private(set) var tally = TileTally()

    /// A tile's tap, before it leaves: it shows as sending, then waiting if the phone hasn't said
    /// it's logged within a few seconds.
    private func tallySent(_ key: String, at: Date) {
        tally.sent(key, at: at)
        redrawTiles(after: TileTally.sendingFor)
    }

    /// The phone's word that a tap is logged. Main thread.
    func receiveLogged(_ message: [String: Any], now: Date = Date()) {
        if tally.logged(from: message, now: now) { redrawTiles(after: TileTally.tickFor) }
    }

    /// The tiles' look changes with time alone: redrawn once it has.
    private func redrawTiles(after seconds: TimeInterval) {
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(seconds + 0.1))
            self?.objectWillChange.send()
        }
    }

    /// The prompt or question on the app's own screen (2026-12-07), from its arrival until it's
    /// answered and has said so, closed, or its 5 minutes are up. Main thread only.
    @Published var questionOnScreen: QuestionOnScreen?

    /// A question that ended without an answer (closed by the phone, dropped or replaced) leaves the
    /// screen; one that was answered stays until it has said what happens next.
    private func takeOffScreenUnanswered(_ id: TimeInterval?) {
        guard let id, questionOnScreen?.id == id, questionOnScreen?.answered == nil else { return }
        questionOnScreen = nil
    }

    /// An answer, from the screen, a tile or a notification button: the screen says what happens next.
    private func showAnsweredOnScreen(id: TimeInterval, says: String) {
        guard questionOnScreen?.id == id else { return }
        questionOnScreen?.answered = says
    }

    /// The screen is finished with the question: it has said what happens next, its time is up, or
    /// Dave closed it. A later question keeps the screen. Main thread.
    func questionOnScreenDone(id: TimeInterval) {
        if questionOnScreen?.id == id { questionOnScreen = nil }
    }

    /// A question takes the screen from a nudge, so the nudge doesn't come back once it goes.
    private func putOnScreen(_ question: QuestionOnScreen) {
        nudgeOnScreen = nil
        questionOnScreen = question
    }

    /// The phone asked "How alert are you?" (2026-12-02), or closed the question. Opened: a buzz
    /// and a notification with the four ratings. An open that arrives more than two minutes after
    /// it was sent posts nothing and tells the phone. Closed: the notification goes.
    func receiveAlertnessPrompt(open: Bool, id: TimeInterval, withTest: Bool, sentAt: TimeInterval,
                                now: Date = Date()) {
        let center = UNUserNotificationCenter.current()
        let identifier = AlertnessRemote.notificationIdentifier
        let action = AlertnessRemote.action(open: open, id: id, sentAt: sentAt,
                                            now: now.timeIntervalSince1970, closed: &closedAlertnessPrompts)
        openAlertnessPrompt = AlertnessRemote.openPrompt(after: action, id: id, withTest: withTest, sentAt: sentAt,
                                                         current: openAlertnessPrompt)
        switch action {
        case .remove:
            center.removePendingNotificationRequests(withIdentifiers: [identifier])
            center.removeDeliveredNotifications(withIdentifiers: [identifier])
            return
        case .ignore:
            return
        case .drop(let lateBy):
            sendToPhoneOrQueue(AlertnessRemote.droppedMessage(id: id, lateBy: lateBy), what: "alertness dropped")
            return
        case .post:
            break
        }
        putOnScreen(QuestionOnScreen(id: id, kind: .alertness(withTest: withTest), sentAt: sentAt))
        NudgeHaptics.play([.notification], from: now)
        center.add(UNNotificationRequest(identifier: identifier,
                                         content: NudgeMessage.alertnessPromptContent(id: id, withTest: withTest),
                                         trigger: nil)) { error in
            if let error {
                self.logger.error("Failed to post the alertness prompt: \(error.localizedDescription)")
            }
        }
    }

    /// A rating from a notification button: to the phone (queued when it can't hear), then the
    /// notification says what happens next. Called on whichever thread the notification centre
    /// uses; the open prompt is ended on the main thread.
    func answerAlertnessPrompt(_ rating: WatchRating, id: TimeInterval, withTest: Bool, at: Date = Date()) {
        sendToPhoneOrQueue(AlertnessRemote.ratingMessage(rating, id: id, at: at), what: "alertness rating")
        showAnswered(id: id, withTest: withTest)
        DispatchQueue.main.async {
            self.showAnsweredOnScreen(id: id, says: AlertnessRemote.afterRating(withTest: withTest))
            if self.openAlertnessPrompt?.id == id { self.openAlertnessPrompt = nil }
        }
    }

    /// A rating from the tiles (2026-12-02 fix wave). With a prompt open it answers it, as the
    /// notification's buttons would, and returns what the tile page says: "Test ready on your
    /// phone" or "Logged". With none it's self-started, and returns nil. Main thread.
    func rateFromTiles(_ rating: WatchRating, at: Date = Date()) -> String? {
        WKInterfaceDevice.current().play(.click)
        let tile = AlertnessRemote.tileRating(rating, open: openAlertnessPrompt, at: at)
        tallySent(rating.rawValue, at: at)
        sendToPhoneOrQueue(tile.message, what: "alertness rating")
        if let open = tile.answers {
            if let says = tile.says { showAnsweredOnScreen(id: open.id, says: says) }
            openAlertnessPrompt = nil
            showAnswered(id: open.id, withTest: open.withTest)
        }
        return tile.says
    }

    /// The prompt's notification, once rated: no buttons, and what happens next.
    private func showAnswered(id: TimeInterval, withTest: Bool) {
        UNUserNotificationCenter.current().add(UNNotificationRequest(
            identifier: AlertnessRemote.notificationIdentifier,
            content: NudgeMessage.alertnessAnsweredContent(id: id, withTest: withTest), trigger: nil))
    }

    /// Questions the phone closed or this Watch dropped as too late. Main thread only.
    private var closedEatingQuestions = EatingRemote.ClosedQuestions()

    /// The "Eating?" question the Watch is showing, until it's answered, closed or dropped, so the
    /// Eating tile answers it. Main thread only.
    @Published private(set) var openEatingQuestion: EatingRemote.OpenQuestion? {
        didSet { if openEatingQuestion?.id != oldValue?.id { takeOffScreenUnanswered(oldValue?.id) } }
    }

    /// The phone asked "Eating?" (2026-12-02), or closed the question. Opened: a buzz and a
    /// notification with Yes and No. An open that arrives more than two minutes after it was sent
    /// posts nothing and tells the phone. Closed: the notification goes.
    func receiveEatingQuestion(open: Bool, id: TimeInterval, sentAt: TimeInterval, now: Date = Date()) {
        let center = UNUserNotificationCenter.current()
        let identifier = EatingRemote.notificationIdentifier
        let action = EatingRemote.action(open: open, id: id, sentAt: sentAt,
                                         now: now.timeIntervalSince1970, closed: &closedEatingQuestions)
        openEatingQuestion = EatingRemote.openQuestion(after: action, id: id, sentAt: sentAt,
                                                       current: openEatingQuestion)
        if let message = EatingRemote.phoneMessage(after: action, id: id) {
            sendToPhoneOrQueue(message, what: "eating dropped")
        }
        switch action {
        case .remove:
            center.removePendingNotificationRequests(withIdentifiers: [identifier])
            center.removeDeliveredNotifications(withIdentifiers: [identifier])
        case .ignore, .drop:
            return
        case .post:
            putOnScreen(QuestionOnScreen(id: id, kind: .eating, sentAt: sentAt))
            NudgeHaptics.play([.notification], from: now)
            center.add(UNNotificationRequest(identifier: identifier,
                                             content: NudgeMessage.eatingQuestionContent(id: id),
                                             trigger: nil)) { error in
                if let error {
                    self.logger.error("Failed to post the eating question: \(error.localizedDescription)")
                }
            }
        }
    }

    /// Yes or No from a notification button: to the phone (queued when it can't hear), then the
    /// notification says "Logged". Called on whichever thread the notification centre uses.
    func answerEatingQuestion(_ answer: EatingAnswer, id: TimeInterval, at: Date = Date()) {
        sendToPhoneOrQueue(EatingRemote.answerMessage(answer, id: id, at: at), what: "eating answer")
        showEatingAnswered(id: id)
        DispatchQueue.main.async { self.endEatingQuestion(id: id) }
    }

    /// Yes or No from the app's screen, as a notification button would answer. Main thread.
    func answerEatingFromScreen(_ answer: EatingAnswer, id: TimeInterval, at: Date = Date()) {
        WKInterfaceDevice.current().play(.click)
        sendToPhoneOrQueue(EatingRemote.answerMessage(answer, id: id, at: at), what: "eating answer")
        showEatingAnswered(id: id)
        endEatingQuestion(id: id)
    }

    private func endEatingQuestion(id: TimeInterval) {
        showAnsweredOnScreen(id: id, says: EatingRemote.answeredBody)
        if openEatingQuestion?.id == id { openEatingQuestion = nil }
    }

    /// The question's notification, once answered: no buttons, and "Logged".
    private func showEatingAnswered(id: TimeInterval) {
        UNUserNotificationCenter.current().add(UNNotificationRequest(
            identifier: EatingRemote.notificationIdentifier,
            content: NudgeMessage.eatingAnsweredContent(id: id), trigger: nil))
    }

    /// The Eating tile. With a question open it answers it Yes, as the notification's button
    /// would; with none it's the plain mark, dated at the tap. Main thread.
    func tapEating(at: Date = Date()) {
        WKInterfaceDevice.current().play(.click)
        let tap = EatingRemote.tileTap(open: openEatingQuestion, at: at)
        tallySent("eating", at: at)
        sendToPhoneOrQueue(tap.message, what: "eating")
        if let open = tap.answers {
            showAnsweredOnScreen(id: open.id, says: EatingRemote.answeredBody)
            openEatingQuestion = nil
            showEatingAnswered(id: open.id)
        }
    }

    /// Messages sent before the session was activated, sent once it is (2026-12-02 fix wave). A
    /// notification button can wake the app before its session is up.
    private let heldLock = NSLock()
    private var heldForActivation: [(message: [String: Any], what: String)] = []

    /// Straight to the phone with the app in front and the phone listening, else queued, which
    /// arrives later but keeps the message's own times; a straight send that fails is queued
    /// instead (`AlertnessRemote.delivery`). Never both: a second copy of a rating would be logged
    /// as a late one. Before activation it's held, and sent when the session is activated. Any
    /// thread.
    private func sendToPhoneOrQueue(_ message: [String: Any], what: String) {
        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        switch AlertnessRemote.delivery(activated: session.activationState == .activated,
                                        reachable: session.isReachable, appState: appState) {
        case .hold:
            heldLock.withLock { heldForActivation.append((message, what)) }
            logger.info("WCSession not activated yet — \(what) held until it is")
            // Activated in between: it won't come again to send this.
            if session.activationState == .activated { sendHeldMessages() }
        case .message:
            session.sendMessage(message, replyHandler: nil) { [weak self] error in
                self?.logger.error("\(what) not sent, queued: \(error.localizedDescription)")
                session.transferUserInfo(message)
            }
        case .queue:
            session.transferUserInfo(message)
        }
    }

    private func sendHeldMessages() {
        let held = heldLock.withLock { () -> [(message: [String: Any], what: String)] in
            defer { heldForActivation = [] }
            return heldForActivation
        }
        held.forEach { sendToPhoneOrQueue($0.message, what: $0.what) }
    }

    /// Calls `done` once nothing is held for activation, or after 5 s: a notification button's
    /// handler waits so its background wake isn't ended before the rating is handed over.
    private func whenNothingHeld(tries: Int = 50, _ done: @escaping () -> Void) {
        let pending = heldLock.withLock { !heldForActivation.isEmpty }
        guard pending, tries > 0 else { done(); return }
        DispatchQueue.global().asyncAfter(deadline: .now() + 0.1) { self.whenNothingHeld(tries: tries - 1, done) }
    }

    /// Mark a moment of the session (2026-11-27): straight to the phone when it can take a
    /// message, else queued, which arrives later but keeps the tap's time. A click says it went.
    func sendMark(_ mark: SessionMark, at: Date = Date()) {
        WKInterfaceDevice.current().play(.click)
        tallySent(mark.rawValue, at: at)
        sendToPhoneOrQueue(SessionMark.message(mark, at: at), what: "mark")
    }

    /// Answer the question on the phone.
    func answerSeatQuestion(_ answer: String, id: TimeInterval) {
        sendToPhone(SeatChangeRemote.answerMessage(answer, id: id), what: "seat answer")
    }

    /// Ask the phone to silence nudges for `minutes`. Shown straight away; the phone's answer
    /// corrects it if it differs.
    func silenceNudges(minutes: Int) {
        if sendToPhone(NudgeSilence.request(minutes: minutes), what: "silence") {
            nudgesSilencedUntil = Date().addingTimeInterval(TimeInterval(minutes) * 60)
        }
    }

    func resumeNudges() {
        if sendToPhone(NudgeSilence.request(minutes: 0), what: "resume") {
            nudgesSilencedUntil = nil
        }
    }

    /// Ask the phone to show or hide the camera's view. Shown straight away; the phone's answer
    /// corrects it if it differs.
    func setCameraPreview(show: Bool) {
        if sendToPhone(CameraPreviewRemote.request(show: show), what: "camera preview") {
            phoneShowsCamera = show
        }
    }

    /// Reset posture thresholds to defaults and sync to iPhone.
    func resetPostureSettings() {
        forwardCreepThreshold = 0.06
        twistThreshold = 15.0
        sideLeanThreshold = 0.08
        driftingToBadThreshold = 60.0
        sendSettings()
    }

    /// Send updated calibration settings to the iPhone.
    func sendSettings() {
        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        guard session.activationState == .activated else {
            logger.warning("WCSession not activated — cannot send settings")
            return
        }

        let message: [String: Any] = [
            "type": "settings",
            Keys.maxPositionVariance: maxPositionVariance,
            Keys.maxAngleVariance: maxAngleVariance,
            Keys.samplingDuration: samplingDuration,
            Keys.countdownDuration: countdownDuration,
            Keys.forwardCreepThreshold: forwardCreepThreshold,
            Keys.twistThreshold: twistThreshold,
            Keys.sideLeanThreshold: sideLeanThreshold,
            Keys.driftingToBadThreshold: driftingToBadThreshold
        ]

        if session.isReachable {
            session.sendMessage(message, replyHandler: nil) { [weak self] error in
                self?.logger.error("Failed to send settings: \(error.localizedDescription)")
            }
            logger.info("⌚ Settings sent to iPhone")
        } else {
            logger.warning("iPhone not reachable — cannot send settings")
        }
    }

    // MARK: - Private Methods

    /// The nudges shown, so one sent and then queued shows once (2026-11-17). A straight message
    /// and a queued transfer can arrive on different threads.
    private let repeatsLock = NSLock()
    private var shownNudges = NudgeRepeats()

    /// A nudge from the phone, on WatchConnectivity's queue. The notification is posted here,
    /// not on the main queue: woken in the background for a queued nudge, the app can be
    /// suspended again before the main queue runs.
    private func receiveNudge(_ message: [String: Any], via: String) {
        let arrivedAt = Date()
        let appStateOnArrival = appState
        let sentAt = NudgeMessage.sentAt(from: message)
        guard repeatsLock.withLock({ shownNudges.isNew(sentAt: sentAt) }) else {
            logger.info("⌚ Nudge came again (\(via)), already shown")
            return
        }
        let haptic = parseHapticType(from: message)
        let reason = NudgeMessage.reason(from: message)
        let pattern = NudgeHaptics.pattern(reason: reason, repeat: NudgeMessage.repeatCount(from: message))
        let body = NudgeMessage.body(from: message)
        let onScreen = NudgeMessage.showsOnScreen(appState: appStateOnArrival)
        // The walk line (2026-12-02 fix wave): titled "Break", and its reports say "walk".
        let walk = reason == NudgeMessage.walkReason
        let reportReason = NudgeMessage.reportReason(from: message)
        scheduleNudgeNotification(body: body, title: NudgeMessage.title(forReason: reason), sentAt: sentAt,
                                  onScreen: onScreen, reportReason: reportReason)
        if let sentAt {
            reportArrival(NudgeMessage.arrivalReport(
                sentAt: sentAt, arrivedAt: arrivedAt, via: via,
                wristSession: WristNudgeSession.shared.isOn, appState: appStateOnArrival, reason: reportReason),
                          queued: via == "queued")
        }
        DispatchQueue.main.async {
            self.showNudge(haptic, pattern: pattern, body: body, arrivedAt: arrivedAt, onScreen: onScreen, walk: walk)
        }
    }

    /// Tells the phone when a nudge arrived, for its posture log: straight away if it can take a
    /// message, queued if not.
    ///
    /// A queued nudge's report is always queued (2026-10-11): it arrives in a background wake
    /// that can end before a straight send is delivered, and then neither it nor its fallback
    /// goes. A queued transfer is handed to the system, which finishes it.
    private func reportArrival(_ report: [String: Any], queued: Bool) {
        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        guard session.activationState == .activated else { return }
        if NudgeMessage.reportsArrivalStraightAway(nudgeWasQueued: queued, phoneReachable: session.isReachable) {
            session.sendMessage(report, replyHandler: nil) { _ in
                session.transferUserInfo(report)
            }
        } else {
            session.transferUserInfo(report)
        }
    }

    /// Buzz (only felt while the app is open; closed, the notification buzzes) and show the line.
    /// The nudge's own taps when the phone said why (`NudgeHaptics`), else the single tap. Timed
    /// from when it arrived (2026-10-16 audit): the main queue can get to it much later, after
    /// the app was suspended, and the taps then don't play. `onScreen` when the app was in front
    /// as it arrived: then it's shown on the app's screen too (2026-11-09). The walk line (`walk`,
    /// 2026-12-02 fix wave) shows as a break, and isn't the screen's last nudge.
    func showNudge(_ hapticType: WKHapticType = .notification, pattern: [WKHapticType]? = nil,
                   body: String, arrivedAt: Date = Date(), onScreen: Bool = false, walk: Bool = false) {
        NudgeHaptics.play(pattern ?? [hapticType], from: arrivedAt)
        if !walk {
            lastNudgeTime = arrivedAt
            lastNudgeBody = body
        }
        // Minimised, an older one is cleared, so opening the app doesn't show it as if new.
        nudgeOnScreen = onScreen
            ? NudgeOnScreen(body: body, arrivedAt: arrivedAt,
                            title: walk ? NudgeMessage.breakTitle : NudgeMessage.notificationTitle)
            : nil
        logger.info("⌚ Haptic nudge delivered")
    }

    /// Posts the nudge's notification, then tells the phone what became of it and how this app's
    /// notifications are set (2026-11-09), for the posture log. Held in `notificationsBeingAdded`
    /// until the report is handed over, so a background wake doesn't end first. Then watches what
    /// watchOS does with it (`watchDelivery`).
    private func scheduleNudgeNotification(body: String, title: String, sentAt: Date?, onScreen: Bool,
                                           reportReason: String?) {
        let request = UNNotificationRequest(
            identifier: NudgeMessage.notificationIdentifier(),
            content: NudgeMessage.notificationContent(body: body, onScreen: onScreen, title: title),
            trigger: nil  // Deliver immediately
        )

        notificationsBeingAdded.enter()
        let center = UNUserNotificationCenter.current()
        let postedAt = Date()
        center.add(request) { error in
            if let error {
                self.logger.error("Failed to schedule notification: \(error.localizedDescription)")
            }
            guard let sentAt else {
                self.notificationsBeingAdded.leave()
                return
            }
            if error == nil {
                self.watchDelivery(identifier: request.identifier, postedAt: postedAt, sentAt: sentAt,
                                   onScreen: onScreen, reportReason: reportReason)
            }
            center.getNotificationSettings { settings in
                self.reportQueued(NudgeMessage.bannerReport(
                    sentAt: sentAt, posted: error == nil, error: error?.localizedDescription,
                    authorization: settings.authorizationStatus, alert: settings.alertSetting,
                    notificationCenter: settings.notificationCenterSetting, reason: reportReason))
                self.notificationsBeingAdded.leave()
            }
        }
    }

    // MARK: - What watchOS did with the notification (2026-11-09)

    /// When watchOS first offered each nudge's notification to the app, and what the app
    /// answered, by identifier. Entries over two minutes old go, so ones never watched can't pile up.
    private let offeredLock = NSLock()
    private var firstOffered: [String: (at: Date, as: String)] = [:]

    private func noteOffered(_ identifier: String, as options: UNNotificationPresentationOptions) {
        let now = Date()
        offeredLock.withLock {
            firstOffered = firstOffered.filter { now.timeIntervalSince($0.value.at) < 120 }
            if firstOffered[identifier] == nil {
                firstOffered[identifier] = (now, NudgeMessage.name(options))
            }
        }
    }

    private func takeOffered(_ identifier: String) -> (at: Date, as: String)? {
        offeredLock.withLock { firstOffered.removeValue(forKey: identifier) }
    }

    /// Looks in Notification Center each second for half a minute, then tells the phone when
    /// this notification first appeared there and when watchOS first offered it to the app.
    /// Gives up, reporting nothing, if a look comes late: the app was paused, as when a
    /// background wake ends, and its times would be wrong.
    private func watchDelivery(identifier: String, postedAt: Date, sentAt: Date, onScreen: Bool,
                               reportReason: String?) {
        let due = Date().addingTimeInterval(NudgeMessage.deliveryWatchInterval)
        DispatchQueue.global().asyncAfter(deadline: .now() + NudgeMessage.deliveryWatchInterval) {
            UNUserNotificationCenter.current().getDeliveredNotifications { delivered in
                let now = Date()
                let listed = delivered.first { $0.request.identifier == identifier }
                switch NudgeMessage.deliveryWatchStep(listed: listed != nil,
                                                      elapsed: now.timeIntervalSince(postedAt),
                                                      late: now.timeIntervalSince(due)) {
                case .lookAgain:
                    self.watchDelivery(identifier: identifier, postedAt: postedAt, sentAt: sentAt,
                                       onScreen: onScreen, reportReason: reportReason)
                case .giveUp:
                    _ = self.takeOffered(identifier)
                case .report:
                    let offered = self.takeOffered(identifier)
                    self.reportQueued(NudgeMessage.notificationReport(
                        sentAt: sentAt, onScreen: onScreen,
                        offeredAfter: offered?.at.timeIntervalSince(postedAt), offeredAs: offered?.as,
                        listedAfter: listed.map { _ in now.timeIntervalSince(postedAt) },
                        datedAfter: listed?.date.timeIntervalSince(postedAt), reason: reportReason))
                }
            }
        }
    }

    /// Always queued: it comes from a callback that can run after a background wake ends, and a
    /// queued transfer is handed to the system, which finishes it.
    private func reportQueued(_ report: [String: Any]) {
        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        guard session.activationState == .activated else { return }
        session.transferUserInfo(report)
    }

    /// Woken in the background because the phone queued something (a nudge, while the app was
    /// closed): hold the wake until the session has handed it over and its notification is
    /// posted. Gives up after 10 s, so the wake always ends.
    func finishBackgroundDelivery() async {
        let session = WCSession.default
        for _ in 0..<100 {
            if session.activationState == .activated && !session.hasContentPending { break }
            try? await Task.sleep(nanoseconds: 100_000_000)
        }
        await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
            notificationsBeingAdded.notify(queue: .global()) { done.resume() }
        }
    }

    private func parseHapticType(from message: [String: Any]) -> WKHapticType {
        guard let name = message["haptic"] as? String else { return .notification }
        switch name {
        case "notification": return .notification
        case "directionUp": return .directionUp
        case "directionDown": return .directionDown
        case "success": return .success
        case "failure": return .failure
        case "retry": return .retry
        case "start": return .start
        case "stop": return .stop
        case "click": return .click
        default: return .notification
        }
    }

    private func applySettings(from context: [String: Any]) {
        if let val = context[Keys.maxPositionVariance] as? Float {
            maxPositionVariance = val
        }
        if let val = context[Keys.maxAngleVariance] as? Float {
            maxAngleVariance = val
        }
        if let val = context[Keys.samplingDuration] as? Double {
            samplingDuration = val
        }
        if let val = context[Keys.countdownDuration] as? Int {
            countdownDuration = val
        }
        if let val = context[Keys.forwardCreepThreshold] as? Float {
            forwardCreepThreshold = val
        }
        if let val = context[Keys.twistThreshold] as? Float {
            twistThreshold = val
        }
        if let val = context[Keys.sideLeanThreshold] as? Float {
            sideLeanThreshold = val
        }
        if let val = context[Keys.driftingToBadThreshold] as? Double {
            driftingToBadThreshold = val
        }
        logger.info("⌚ Settings updated from iPhone")
    }
}

// MARK: - WCSessionDelegate

extension WatchSessionDelegate: WCSessionDelegate {

    func session(
        _ session: WCSession,
        activationDidCompleteWith activationState: WCSessionActivationState,
        error: Error?
    ) {
        DispatchQueue.main.async {
            self.isConnected = activationState == .activated
            self.isPhoneReachable = session.isReachable
        }
        if activationState == .activated { sendHeldMessages() }
        if let error {
            logger.error("WCSession activation failed: \(error.localizedDescription)")
        } else {
            logger.info("WCSession activated on Watch")
            // Apply any settings that arrived before activation
            if !session.receivedApplicationContext.isEmpty {
                DispatchQueue.main.async {
                    self.applySettings(from: session.receivedApplicationContext)
                }
            }
        }
    }

    func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
        guard let type = message["type"] as? String else { return }
        switch type {
        case "nudge":
            receiveNudge(message, via: "message")
        case "posture":
            guard let glance = PostureGlance(message: message) else {
                logger.error("Malformed posture from iPhone")
                return
            }
            let receivedAt = Date()
            DispatchQueue.main.async {
                self.postureGlance = glance
                self.postureGlanceReceivedAt = receivedAt
            }
        case "nudgeSilence":
            let until = NudgeSilence.until(from: message)
            DispatchQueue.main.async {
                self.nudgesSilencedUntil = until
            }
        case "cameraPreview":
            guard let shown = CameraPreviewRemote.shown(from: message) else { return }
            DispatchQueue.main.async {
                self.phoneShowsCamera = shown
            }
        case "seatQuestion":
            guard let question = SeatChangeRemote.question(from: message) else { return }
            DispatchQueue.main.async {
                self.receiveSeatQuestion(open: question.open, id: question.id)
            }
        case "alertnessPrompt":
            guard let prompt = AlertnessRemote.prompt(from: message) else { return }
            DispatchQueue.main.async {
                self.receiveAlertnessPrompt(open: prompt.open, id: prompt.id, withTest: prompt.withTest,
                                            sentAt: prompt.sentAt)
            }
        case "eatingQuestion":
            guard let question = EatingRemote.question(from: message) else { return }
            DispatchQueue.main.async {
                self.receiveEatingQuestion(open: question.open, id: question.id, sentAt: question.sentAt)
            }
        case "logged":
            DispatchQueue.main.async { self.receiveLogged(message) }
        case "jevStatus":
            guard let status = JevRemoteStatus(message: message) else {
                logger.error("Malformed jevStatus from iPhone")
                return
            }
            DispatchQueue.main.async {
                self.receiveJevStatus(status)
            }
        default:
            break
        }
    }

    func sessionReachabilityDidChange(_ session: WCSession) {
        let reachable = session.isReachable
        DispatchQueue.main.async {
            self.isPhoneReachable = reachable
            if reachable { self.requestJevStatus() }
        }
    }

    func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any] = [:]) {
        switch userInfo["type"] as? String {
        case "nudge":
            receiveNudge(userInfo, via: "queued")
        case "logged":
            // Queued when the Watch app was closed: shown once it opens.
            DispatchQueue.main.async { self.receiveLogged(userInfo) }
        case "seatQuestion":
            // The same as the live message: the phone queues it when the Watch app is closed.
            guard let question = SeatChangeRemote.question(from: userInfo) else { return }
            DispatchQueue.main.async {
                self.receiveSeatQuestion(open: question.open, id: question.id)
            }
        case "alertnessPrompt":
            guard let prompt = AlertnessRemote.prompt(from: userInfo) else { return }
            DispatchQueue.main.async {
                self.receiveAlertnessPrompt(open: prompt.open, id: prompt.id, withTest: prompt.withTest,
                                            sentAt: prompt.sentAt)
            }
        case "eatingQuestion":
            guard let question = EatingRemote.question(from: userInfo) else { return }
            DispatchQueue.main.async {
                self.receiveEatingQuestion(open: question.open, id: question.id, sentAt: question.sentAt)
            }
        default:
            return
        }
    }

    func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        DispatchQueue.main.async {
            self.applySettings(from: applicationContext)
        }
    }
}

// MARK: - UNUserNotificationCenterDelegate

extension WatchSessionDelegate: UNUserNotificationCenterDelegate {

    /// A notification arriving while the app is open. Without this, watchOS hides it, which is
    /// why a nudge buzzed with no message (2026-10-08).
    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        let options = NudgeMessage.presentationOptions(forIdentifier: notification.request.identifier,
                                                       userInfo: notification.request.content.userInfo)
        if !options.isEmpty { noteOffered(notification.request.identifier, as: options) }
        completionHandler(options)
    }

    /// A button on the seat question or the alertness rating. The default tap sends nothing.
    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        if response.notification.request.content.categoryIdentifier == SeatChangeRemote.categoryIdentifier,
           let answer = SeatChangeRemote.seatAnswer(forAction: response.actionIdentifier),
           let id = (response.notification.request.content.userInfo["id"] as? NSNumber)?.doubleValue {
            answerSeatQuestion(answer, id: id)
        }
        if response.notification.request.content.categoryIdentifier == AlertnessRemote.categoryIdentifier,
           let rating = WatchRating(rawValue: response.actionIdentifier),
           let id = (response.notification.request.content.userInfo["id"] as? NSNumber)?.doubleValue {
            let withTest = response.notification.request.content.userInfo["withTest"] as? Bool ?? false
            answerAlertnessPrompt(rating, id: id, withTest: withTest)
        }
        if response.notification.request.content.categoryIdentifier == EatingRemote.categoryIdentifier,
           let answer = EatingAnswer(rawValue: response.actionIdentifier),
           let id = (response.notification.request.content.userInfo["id"] as? NSNumber)?.doubleValue {
            answerEatingQuestion(answer, id: id)
        }
        whenNothingHeld(completionHandler)
    }
}
