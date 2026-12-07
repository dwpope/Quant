//
//  WatchConnectivityService.swift
//  Quant
//
//  Created for Ticket 4.4 — WatchConnectivity Setup
//
//  Sends nudge events to the paired Apple Watch so it can deliver
//  a haptic tap when the NudgeEngine fires.
//
//  Uses `WCSession.sendMessage` for real-time delivery (<2s), with
//  `transferUserInfo` as a fallback when the Watch is not reachable.
//

import WatchConnectivity
import Combine
import os.log
import PostureLogic

/// Sends nudge events to the paired Apple Watch for haptic delivery.
///
/// Usage:
/// ```swift
/// let watchService = WatchConnectivityService()
/// watchService.sendNudge()  // Sends nudge to Watch
/// ```
///
/// The service is designed to be created once (in AppModel) and reused.
/// If no Watch is paired the service is a graceful no-op.
@MainActor
final class WatchConnectivityService: NSObject {

    // Teardown only releases stored properties; it touches no main-actor state.
    // Marking it `nonisolated` keeps Swift's MainActor isolated-deinit
    // back-deploy shim out of XCTest's NSInvocation-driven dealloc path, which
    // otherwise corrupts the heap and aborts under Xcode 26 / iOS 26.
    nonisolated deinit {}

    // MARK: - Debug State

    /// Whether a Watch is paired with this iPhone.
    private(set) var isPaired: Bool = false

    /// Whether the paired Watch is currently reachable for real-time messaging.
    private(set) var isReachable: Bool = false

    /// Timestamp of the last successful nudge send.
    private(set) var lastSentTime: Date?

    /// Total number of nudges sent this session.
    private(set) var totalSent: Int = 0

    // MARK: - Publishers

    /// Fires when the Watch requests a recalibration.
    let calibrationRequested = PassthroughSubject<Void, Never>()

    /// Fires when the Watch sends updated calibration settings.
    let settingsReceived = PassthroughSubject<[String: Any], Never>()

    /// Fires when the Watch, used as a remote for Jev captures, asks for something.
    let jevRemoteCommand = PassthroughSubject<JevRemote.Command, Never>()

    /// Fires when the Watch asks to silence nudges, with the minutes, 0 to resume.
    let silenceRequested = PassthroughSubject<Int, Never>()

    /// Fires when the Watch asks to show (true) or hide the camera's view on the phone.
    let cameraPreviewRequested = PassthroughSubject<Bool, Never>()

    /// Fires when the Watch reports a nudge arrived, for the posture log.
    let nudgeArrived = PassthroughSubject<NudgeArrival, Never>()
    /// What became of each nudge's notification on the Watch (2026-11-09).
    let nudgeBannerReported = PassthroughSubject<NudgeBanner, Never>()
    let nudgeNotificationReported = PassthroughSubject<NudgeNotificationTimes, Never>()
    /// A moment Dave marked on the Watch during a session (2026-11-27), at the time he tapped.
    let markReceived = PassthroughSubject<SessionMarkReport, Never>()

    /// One rating from the Watch: `id` is the prompt it answers, nil when Dave started it; `at` is
    /// his tap.
    struct AlertnessRatingReport: Equatable, Sendable {
        let rating: AlertnessRating
        let id: TimeInterval?
        let at: Date
    }

    /// A rating from the Watch (2026-12-02), answering a prompt or started by Dave, dated at his tap.
    let alertnessRatingReceived = PassthroughSubject<AlertnessRatingReport, Never>()
    /// The Watch dropped a prompt that reached it too late to show.
    let alertnessPromptDropped = PassthroughSubject<(id: TimeInterval, lateBy: TimeInterval), Never>()
    /// Dave's answer to "Eating?" from the Watch: a notification button, or the Eating tile with the
    /// question open (2026-12-02).
    struct EatingAnswerReport: Equatable, Sendable {
        let eating: Bool
        let id: TimeInterval
        let at: Date
    }
    let eatingAnswerReceived = PassthroughSubject<EatingAnswerReport, Never>()
    /// The Watch dropped an "Eating?" that reached it too late to show (2026-12-02 fix wave).
    let eatingQuestionDropped = PassthroughSubject<(id: TimeInterval, lateBy: TimeInterval), Never>()

    /// Called with the Watch's answer to the seat-change question and the id of the question it
    /// answers (2026-11-23). The phone decides whether it's still the open one.
    var onSeatAnswer: ((SeatChangeOutcome, TimeInterval) -> Void)?

    /// Fires with the new value whenever the Watch app becomes reachable or stops being so.
    let reachabilityChanged = PassthroughSubject<Bool, Never>()

    // MARK: - Private Properties

    private let logger = Logger(subsystem: "com.quant.posture", category: "WatchConnectivity")

    // MARK: - Settings Keys

    static let settingsKeys: [String] = [
        "com.quant.cal.maxPositionVariance",
        "com.quant.cal.maxAngleVariance",
        "com.quant.cal.samplingDuration",
        "com.quant.cal.countdownDuration",
        "com.quant.posture.forwardCreep.v2",
        "com.quant.posture.twist",
        "com.quant.posture.sideLean",
        "com.quant.posture.driftingToBad"
    ]

    // MARK: - Initialization

    override init() {
        super.init()
        guard WCSession.isSupported() else {
            logger.info("WCSession not supported on this device")
            return
        }
        let session = WCSession.default
        session.delegate = self
        session.activate()
        logger.info("WCSession activation requested")
    }

    // MARK: - Public Methods

    /// Send a nudge event to the paired Apple Watch.
    ///
    /// Uses `sendMessage` for real-time delivery. If the Watch is not
    /// reachable, falls back to `transferUserInfo` which will be delivered
    /// when the Watch wakes up.
    ///
    /// Safe to call at any time — if no Watch is paired or WCSession
    /// is not supported, this is a no-op.
    ///
    /// The app always sends the default haptic. The on-screen haptic picker was
    /// removed on 2026-09-26; the parameter stays so the message format, and the
    /// Watch's `parseHapticType`, are unchanged.
    ///
    /// `body` is the line the Watch shows: the nudge reason's coaching line. Every nudge used to
    /// say "Straighten up!", the wrong advice for a head held turned (2026-10-04).
    ///
    /// Returns how it left, for the posture log; `onQueuedAfterFailedSend` runs if a straight
    /// send fails and the nudge is queued instead.
    @discardableResult
    func sendNudge(hapticType: String = "failure", body: String? = nil,
                   reason: NudgeReason? = nil, repeat repeatCount: Int = 0,
                   onQueuedAfterFailedSend: (@MainActor () -> Void)? = nil) -> NudgeDelivery {
        let supported = WCSession.isSupported()
        let session: WCSession? = supported ? WCSession.default : nil
        let route = Self.nudgeRoute(isSupported: supported, isPaired: session?.isPaired ?? false,
                                    isReachable: session?.isReachable ?? false)
        guard let session, route != .noWatch else {
            logger.debug("No Watch paired — skipping nudge send")
            return .noWatch
        }
        let message = Self.nudgeMessage(hapticType: hapticType, body: body, reason: reason,
                                        repeat: repeatCount, sentAt: Date())
        deliverNudge(message, by: route, session: session, onQueuedAfterFailedSend: onQueuedAfterFailedSend)
        return route
    }

    /// The walk line after a rating of Fading or Sleepy (2026-12-02 fix wave), sent as a nudge is
    /// but with its own reason, so the Watch shows it as a break and not as posture.
    func sendWalkLine(body: String) -> NudgeDelivery {
        let supported = WCSession.isSupported()
        let session: WCSession? = supported ? WCSession.default : nil
        let route = Self.nudgeRoute(isSupported: supported, isPaired: session?.isPaired ?? false,
                                    isReachable: session?.isReachable ?? false)
        guard let session, route != .noWatch else { return .noWatch }
        deliverNudge(Self.walkMessage(body: body, sentAt: Date()), by: route, session: session,
                     onQueuedAfterFailedSend: nil)
        return route
    }

    /// Straight to the open Watch app, falling back to the queue if that fails, or queued.
    private func deliverNudge(_ message: [String: Any], by route: NudgeDelivery, session: WCSession,
                              onQueuedAfterFailedSend: (@MainActor () -> Void)?) {
        if route == .sent {
            session.sendMessage(message, replyHandler: nil) { [weak self] error in
                // The app closed between the check and the send: queue it, so the Watch app is
                // woken to show it, rather than lose it (2026-10-08).
                session.transferUserInfo(message)
                Task { @MainActor in
                    self?.logger.error("sendMessage failed, nudge queued: \(error.localizedDescription)")
                    onQueuedAfterFailedSend?()
                }
            }
            logger.info("⌚ Nudge sent via sendMessage (total: \(self.totalSent + 1))")
        } else {
            session.transferUserInfo(message)
            logger.info("⌚ Nudge queued via transferUserInfo (total: \(self.totalSent + 1))")
        }
        lastSentTime = Date()
        totalSent += 1
    }

    /// How a nudge leaves for the Watch: straight to its app when open, queued when closed (the
    /// Watch app is woken to show it), or not at all without a paired Watch.
    static func nudgeRoute(isSupported: Bool, isPaired: Bool, isReachable: Bool) -> NudgeDelivery {
        guard isSupported, isPaired else { return .noWatch }
        return isReachable ? .sent : .queued
    }

    /// How many minutes the Watch asked to silence nudges for, 0 to resume, or nil when the
    /// message isn't a well-formed request. The Watch's `NudgeSilence.request` writes it.
    static func silenceMinutes(from message: [String: Any]) -> Int? {
        guard message["type"] as? String == "silenceNudges",
              let minutes = (message["minutes"] as? NSNumber)?.intValue, minutes >= 0
        else { return nil }
        return minutes
    }

    /// Tells the Watch when the silence ends, 0 when nudges aren't silenced. Calendar seconds.
    static func nudgeSilenceMessage(until: Date?) -> [String: Any] {
        ["type": "nudgeSilence", "until": until?.timeIntervalSince1970 ?? 0]
    }

    /// Send the silence to the Watch while its app is open. Like the Jev status, no queued
    /// fallback: the Watch asks again when it next connects.
    func sendNudgeSilence(until: Date?) {
        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        guard session.isPaired, session.isReachable else { return }
        session.sendMessage(Self.nudgeSilenceMessage(until: until), replyHandler: nil) { [weak self] error in
            Task { @MainActor in
                self?.logger.error("Nudge silence send failed: \(error.localizedDescription)")
            }
        }
    }

    /// Whether the Watch asked to show the camera's view (true) or hide it, or nil when the message
    /// isn't a well-formed request. The Watch's `CameraPreviewRemote.request` writes it (2026-10-20).
    static func cameraPreviewRequest(from message: [String: Any]) -> Bool? {
        guard message["type"] as? String == "showCameraPreview" else { return nil }
        return message["show"] as? Bool
    }

    /// Tells the Watch whether the camera's view is showing on the phone.
    static func cameraPreviewMessage(shown: Bool) -> [String: Any] {
        ["type": "cameraPreview", "shown": shown]
    }

    /// Send whether the camera's view is showing while the Watch app is open. Like the silence, no
    /// queued fallback: the phone sends it again when the Watch app next connects.
    func sendCameraPreview(shown: Bool) {
        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        guard session.activationState == .activated, session.isReachable else { return }
        session.sendMessage(Self.cameraPreviewMessage(shown: shown), replyHandler: nil) { [weak self] error in
            Task { @MainActor in
                self?.logger.error("Camera preview send failed: \(error.localizedDescription)")
            }
        }
    }

    /// Tells the Watch the "Moved your seat?" question is open or closed. `id` is the suggestion's
    /// `at`, which identifies the question. The Watch's `SeatChangeRemote.question` reads it.
    static func seatQuestionMessage(open: Bool, id: TimeInterval) -> [String: Any] {
        ["type": "seatQuestion", "open": open, "id": id]
    }

    /// How the question reaches the Watch: straight when its app is open, queued when it isn't,
    /// not at all without a paired Watch.
    static func seatQuestionRoute(isSupported: Bool, isPaired: Bool, isReachable: Bool) -> SeatQuestionDelivery {
        guard isSupported, isPaired else { return .notPaired }
        return isReachable ? .message : .queued
    }

    /// Send the question's state: straight to the open Watch app, or queued with
    /// `transferUserInfo` as nudges are (open and close both), so a closed Watch app is woken to
    /// show or clear it. A late copy is harmless: the Watch ignores an open whose close it saw,
    /// and a question that timed out is closed by the phone either way. Returns how it left, for
    /// the posture log.
    @discardableResult
    func sendSeatQuestion(open: Bool, id: TimeInterval) -> SeatQuestionDelivery {
        sendOrQueue(Self.seatQuestionMessage(open: open, id: id), what: "Seat question")
    }

    /// Straight to the open Watch app, else queued with `transferUserInfo` (also when the straight
    /// send fails). Returns how it left, for the posture log. Shared by the seat question and the
    /// alertness prompt.
    private func sendOrQueue(_ message: [String: Any], what: String) -> SeatQuestionDelivery {
        if let outgoingHook { return outgoingHook(message) }
        let supported = WCSession.isSupported()
        let session: WCSession? = supported ? WCSession.default : nil
        let route = Self.seatQuestionRoute(isSupported: supported, isPaired: session?.isPaired ?? false,
                                           isReachable: session?.isReachable ?? false)
        guard let session, route != .notPaired else { return .notPaired }
        if route == .message {
            session.sendMessage(message, replyHandler: nil) { [weak self] error in
                // The Watch app closed between the check and the send: queue it instead.
                session.transferUserInfo(message)
                Task { @MainActor in
                    self?.logger.error("\(what) send failed, queued: \(error.localizedDescription)")
                }
            }
        } else {
            session.transferUserInfo(message)
        }
        return route
    }

    /// Tells the Watch a tile's tap is in the log (2026-12-07): which tile, the tap's time (so the
    /// Watch knows which tap), and today's count. The Watch's `TileTally.logged(from:)` reads it.
    nonisolated static func loggedMessage(key: String, at: Date, day: String, count: Int) -> [String: Any] {
        ["type": "logged", "what": key, "at": at.timeIntervalSince1970, "day": day, "count": count]
    }

    /// Sends a `loggedMessage`: straight to the open Watch app, else queued for when it opens.
    func sendLogged(_ message: [String: Any]) {
        _ = sendOrQueue(message, what: "Logged")
    }

    /// Tests set this to see what would leave for the Watch, since the simulator has none. It
    /// replaces the send.
    var outgoingHook: (([String: Any]) -> SeatQuestionDelivery)?

    /// Asks "Eating?" on the Watch, or closes the question (2026-12-02). `id` is the check's photo
    /// time; `sentAt` lets the Watch drop one that arrives more than 120 s late. The Watch's
    /// `EatingRemote.question(from:)` reads it.
    static func eatingQuestionMessage(open: Bool, id: TimeInterval, sentAt: Date) -> [String: Any] {
        ["type": "eatingQuestion", "open": open, "id": id, "sentAt": sentAt.timeIntervalSince1970]
    }

    /// Send the question's state, routed as the seat question is.
    @discardableResult
    func sendEatingQuestion(open: Bool, id: TimeInterval, sentAt: Date) -> SeatQuestionDelivery {
        sendOrQueue(Self.eatingQuestionMessage(open: open, id: id, sentAt: sentAt), what: "Eating question")
    }

    /// The Watch's Yes or No to "Eating?", with the question's id, or nil when the message isn't a
    /// well-formed answer. The Watch's `EatingRemote.answerMessage` writes it.
    nonisolated static func eatingAnswer(from message: [String: Any]) -> EatingAnswerReport? {
        guard message["type"] as? String == "eatingAnswer",
              let answer = message["answer"] as? String, answer == "yes" || answer == "no",
              let id = (message["id"] as? NSNumber)?.doubleValue,
              let at = (message["at"] as? NSNumber)?.doubleValue
        else { return nil }
        return EatingAnswerReport(eating: answer == "yes", id: id, at: Date(timeIntervalSince1970: at))
    }

    /// Asks "How alert are you?" on the Watch, or closes the prompt (2026-12-02). `id` is the
    /// prompt's window time; `sentAt` lets the Watch drop one that arrives more than 120 s late.
    /// The Watch's `AlertnessRemote.prompt(from:)` reads it.
    static func alertnessPromptMessage(open: Bool, id: TimeInterval, withTest: Bool,
                                       sentAt: Date) -> [String: Any] {
        ["type": "alertnessPrompt", "open": open, "id": id, "withTest": withTest,
         "sentAt": sentAt.timeIntervalSince1970]
    }

    /// Send the prompt's state, routed as the seat question is. Returns how it left, for the
    /// posture log.
    @discardableResult
    func sendAlertnessPrompt(open: Bool, id: TimeInterval, withTest: Bool, sentAt: Date) -> SeatQuestionDelivery {
        sendOrQueue(Self.alertnessPromptMessage(open: open, id: id, withTest: withTest, sentAt: sentAt),
                    what: "Alertness prompt")
    }

    /// A rating the Watch sent, or nil when the message isn't a well-formed one. `id` is absent
    /// when Dave started it himself. The Watch's `AlertnessRemote.ratingMessage` writes it.
    nonisolated static func alertnessRating(from message: [String: Any]) -> AlertnessRatingReport? {
        guard message["type"] as? String == "alertnessRating",
              let name = message["rating"] as? String, let rating = AlertnessRating(rawValue: name),
              let at = (message["at"] as? NSNumber)?.doubleValue
        else { return nil }
        return AlertnessRatingReport(rating: rating, id: (message["id"] as? NSNumber)?.doubleValue,
                                     at: Date(timeIntervalSince1970: at))
    }

    /// The Watch's word that a prompt came too late to show, and by how many seconds.
    nonisolated static func alertnessDropped(from message: [String: Any]) -> (id: TimeInterval, lateBy: TimeInterval)? {
        guard message["type"] as? String == "alertnessDropped",
              let id = (message["id"] as? NSNumber)?.doubleValue,
              let lateBy = (message["lateBy"] as? NSNumber)?.doubleValue
        else { return nil }
        return (id, lateBy)
    }

    /// The Watch's word that "Eating?" came too late to show, and by how many seconds. The
    /// Watch's `EatingRemote.droppedMessage` writes it.
    nonisolated static func eatingDropped(from message: [String: Any]) -> (id: TimeInterval, lateBy: TimeInterval)? {
        guard message["type"] as? String == "eatingDropped",
              let id = (message["id"] as? NSNumber)?.doubleValue,
              let lateBy = (message["lateBy"] as? NSNumber)?.doubleValue
        else { return nil }
        return (id, lateBy)
    }

    /// The Watch's answer to the question, with the question's id, or nil when the message isn't a
    /// well-formed answer. Only the two answers the Watch offers count. The Watch's
    /// `SeatChangeRemote.answerMessage` writes it.
    static func seatAnswer(from message: [String: Any]) -> (answer: SeatChangeOutcome, id: TimeInterval)? {
        guard message["type"] as? String == "seatAnswer",
              let name = message["answer"] as? String,
              let answer = SeatChangeOutcome(rawValue: name), answer == .recalibrate || answer == .dismiss,
              let id = (message["id"] as? NSNumber)?.doubleValue
        else { return nil }
        return (answer, id)
    }

    /// The marks the Watch offers (2026-11-27); its `SessionMark` writes them. "eating" (2026-12-02)
    /// comes from its alertness screen, not `SessionMark`, and "lunch" from that screen on a Watch
    /// still on the build before it was renamed.
    nonisolated static let sessionMarks: Set<String> = ["lookingDown", "craning", "movedSeat", "yawning", "sluggish",
                                            "sittingWell", "eating", "lunch"]

    /// A mark from the Watch, dated when Dave tapped it, or nil when the message isn't a
    /// well-formed mark. A queued mark can arrive minutes late; its time is the tap's.
    nonisolated static func sessionMark(from message: [String: Any]) -> SessionMarkReport? {
        guard message["type"] as? String == "mark",
              let what = message["what"] as? String, sessionMarks.contains(what),
              let at = (message["at"] as? NSNumber)?.doubleValue
        else { return nil }
        return SessionMarkReport(what: what, at: Date(timeIntervalSince1970: at))
    }

    /// The nudge message, `body` only when there is one. The Watch's `NudgeMessage` reads it.
    /// `sentAt` lets the Watch report how late it arrived (2026-10-10). `reason` and `repeat`
    /// let it play its own taps, firmer as a slouch goes on uncorrected (2026-10-13); a Watch on
    /// an older build ignores them and plays `haptic`.
    static func nudgeMessage(hapticType: String, body: String?, reason: NudgeReason? = nil,
                             repeat repeatCount: Int = 0, sentAt: Date? = nil) -> [String: Any] {
        var message: [String: Any] = ["type": "nudge", "haptic": hapticType]
        if let body, !body.isEmpty { message["body"] = body }
        if let reason {
            message["reason"] = reason.rawValue
            message["repeat"] = repeatCount
        }
        if let sentAt { message["sentAt"] = sentAt.timeIntervalSince1970 }
        return message
    }

    /// The walk line's reason (2026-12-02 fix wave): the Watch titles it "Break", plays no posture
    /// taps and says so in its reports, so the log can tell it from a posture nudge.
    static let walkReason = "walk"

    /// The walk line, as a nudge message with its own reason and no repeat.
    static func walkMessage(body: String, sentAt: Date) -> [String: Any] {
        var message = nudgeMessage(hapticType: "notification", body: body, sentAt: sentAt)
        message["reason"] = walkReason
        return message
    }

    /// The Watch's report of when a nudge arrived (its `NudgeMessage.arrivalReport`), or nil.
    nonisolated static func nudgeArrival(from message: [String: Any]) -> NudgeArrival? {
        guard message["type"] as? String == "nudgeArrived",
              let sentAt = (message["sentAt"] as? NSNumber)?.doubleValue,
              let arrivedAt = (message["arrivedAt"] as? NSNumber)?.doubleValue,
              let via = message["via"] as? String
        else { return nil }
        return NudgeArrival(sentAt: Date(timeIntervalSince1970: sentAt),
                            arrivedAt: Date(timeIntervalSince1970: arrivedAt), via: via,
                            wristSession: message["wristSession"] as? Bool ?? false,
                            appState: message["appState"] as? String,
                            reason: message["reason"] as? String)
    }

    /// The Watch's report of what became of a nudge's notification (its
    /// `NudgeMessage.bannerReport`), or nil.
    nonisolated static func nudgeBanner(from message: [String: Any]) -> NudgeBanner? {
        guard message["type"] as? String == "nudgeBanner",
              let sentAt = (message["sentAt"] as? NSNumber)?.doubleValue,
              let posted = message["posted"] as? Bool
        else { return nil }
        return NudgeBanner(sentAt: Date(timeIntervalSince1970: sentAt), posted: posted,
                           error: message["error"] as? String,
                           authorization: message["authorization"] as? String,
                           alert: message["alert"] as? String,
                           notificationCenter: message["notificationCenter"] as? String,
                           reason: message["reason"] as? String)
    }

    /// The Watch's report of what watchOS did with a nudge's notification (its
    /// `NudgeMessage.notificationReport`), or nil.
    nonisolated static func nudgeNotificationTimes(from message: [String: Any]) -> NudgeNotificationTimes? {
        guard message["type"] as? String == "nudgeNotification",
              let sentAt = (message["sentAt"] as? NSNumber)?.doubleValue,
              let onScreen = message["onScreen"] as? Bool
        else { return nil }
        return NudgeNotificationTimes(
            sentAt: Date(timeIntervalSince1970: sentAt), onScreen: onScreen,
            offeredAfter: (message["offeredAfter"] as? NSNumber)?.doubleValue,
            offeredAs: message["offeredAs"] as? String,
            listedAfter: (message["listedAfter"] as? NSNumber)?.doubleValue,
            datedAfter: (message["datedAfter"] as? NSNumber)?.doubleValue,
            reason: message["reason"] as? String)
    }

    /// Send the Jev remote's status to the Watch.
    ///
    /// Only while the Watch app is open. Unlike a nudge there is no queued fallback: a status
    /// is only worth anything while someone is looking at it, and the Watch asks for a fresh
    /// one when its screen opens.
    func sendJevStatus(_ status: JevRemote.Status) {
        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        guard session.activationState == .activated, session.isReachable else { return }
        session.sendMessage(status.message, replyHandler: nil) { [weak self] error in
            Task { @MainActor in
                self?.logger.error("Jev status send failed: \(error.localizedDescription)")
            }
        }
    }

    /// Send your posture to the Watch while its app is open (2026-10-11). Like the Jev status, no
    /// queued fallback: it's only worth anything while someone is looking, and it's resent every
    /// 15 s.
    func sendPostureGlance(_ glance: PostureGlance) {
        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        guard session.activationState == .activated, session.isReachable else { return }
        session.sendMessage(glance.message, replyHandler: nil) { [weak self] error in
            Task { @MainActor in
                self?.logger.error("Posture send failed: \(error.localizedDescription)")
            }
        }
    }

    /// Push calibration settings to the Watch via applicationContext.
    func sendSettings(_ settings: [String: Any]) {
        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        guard session.isPaired else {
            logger.debug("No Watch paired — skipping settings sync")
            return
        }

        var context = session.applicationContext
        context["type"] = "settings"
        for (key, value) in settings {
            context[key] = value
        }

        do {
            try session.updateApplicationContext(context)
            logger.info("⌚ Settings sent to Watch via applicationContext")
        } catch {
            logger.error("Failed to update applicationContext: \(error.localizedDescription)")
        }
    }
}

// MARK: - WCSessionDelegate

extension WatchConnectivityService: WCSessionDelegate {

    nonisolated func session(
        _ session: WCSession,
        activationDidCompleteWith activationState: WCSessionActivationState,
        error: Error?
    ) {
        Task { @MainActor in
            isPaired = session.isPaired
            isReachable = session.isReachable
            if let error {
                logger.error("WCSession activation failed: \(error.localizedDescription)")
            } else {
                logger.info("WCSession activated — paired: \(self.isPaired), reachable: \(self.isReachable)")
            }
        }
    }

    nonisolated func sessionDidBecomeInactive(_ session: WCSession) {
        Task { @MainActor in
            logger.info("WCSession became inactive")
        }
    }

    nonisolated func sessionDidDeactivate(_ session: WCSession) {
        Task { @MainActor in
            logger.info("WCSession deactivated — reactivating")
        }
        session.activate()
    }

    nonisolated func sessionReachabilityDidChange(_ session: WCSession) {
        Task { @MainActor in
            isReachable = session.isReachable
            logger.info("WCSession reachability changed: \(self.isReachable)")
            reachabilityChanged.send(isReachable)
        }
    }

    nonisolated func sessionWatchStateDidChange(_ session: WCSession) {
        Task { @MainActor in
            isPaired = session.isPaired
            isReachable = session.isReachable
            logger.info("WCSession watch state changed — paired: \(self.isPaired)")
        }
    }

    nonisolated func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
        Task { @MainActor in
            handleReceivedMessage(message)
        }
    }

    nonisolated func session(_ session: WCSession, didReceiveMessage message: [String: Any], replyHandler: @escaping ([String: Any]) -> Void) {
        Task { @MainActor in
            handleReceivedMessage(message)
            replyHandler(["status": "ok"])
        }
    }

    /// Queued from the Watch: its report of a nudge's arrival, when the phone couldn't take a
    /// message, and of what became of its notification (always queued).
    nonisolated func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any] = [:]) {
        let arrival = Self.nudgeArrival(from: userInfo)
        let banner = Self.nudgeBanner(from: userInfo)
        let times = Self.nudgeNotificationTimes(from: userInfo)
        let mark = Self.sessionMark(from: userInfo)
        let rating = Self.alertnessRating(from: userInfo)
        let dropped = Self.alertnessDropped(from: userInfo)
        let eating = Self.eatingAnswer(from: userInfo)
        let eatingDropped = Self.eatingDropped(from: userInfo)
        guard arrival != nil || banner != nil || times != nil || mark != nil
                || rating != nil || dropped != nil || eating != nil || eatingDropped != nil else { return }
        Task { @MainActor in
            if let arrival { nudgeArrived.send(arrival) }
            if let banner { nudgeBannerReported.send(banner) }
            if let times { nudgeNotificationReported.send(times) }
            if let mark { markReceived.send(mark) }
            if let rating { alertnessRatingReceived.send(rating) }
            if let dropped { alertnessPromptDropped.send(dropped) }
            if let eating { eatingAnswerReceived.send(eating) }
            if let eatingDropped { eatingQuestionDropped.send(eatingDropped) }
        }
    }

    /// What arrives queued (`transferUserInfo`), on the main actor. Not private, so tests can
    /// hand it a report without a Watch.
    func handleQueued(_ userInfo: [String: Any]) {
        if let arrival = Self.nudgeArrival(from: userInfo) { nudgeArrived.send(arrival) }
        if let banner = Self.nudgeBanner(from: userInfo) { nudgeBannerReported.send(banner) }
        if let times = Self.nudgeNotificationTimes(from: userInfo) { nudgeNotificationReported.send(times) }
        if let mark = Self.sessionMark(from: userInfo) { markReceived.send(mark) }
        if let rating = Self.alertnessRating(from: userInfo) { alertnessRatingReceived.send(rating) }
        if let dropped = Self.alertnessDropped(from: userInfo) { alertnessPromptDropped.send(dropped) }
        if let eating = Self.eatingAnswer(from: userInfo) { eatingAnswerReceived.send(eating) }
        if let dropped = Self.eatingDropped(from: userInfo) { eatingQuestionDropped.send(dropped) }
    }

    // MARK: - Message Handling

    /// Not private, so tests can hand it a message without a Watch.
    func handleReceivedMessage(_ message: [String: Any]) {
        guard let type = message["type"] as? String else { return }

        switch type {
        case "nudgeArrived":
            if let arrival = Self.nudgeArrival(from: message) { nudgeArrived.send(arrival) }
        case "nudgeBanner":
            if let banner = Self.nudgeBanner(from: message) { nudgeBannerReported.send(banner) }
        case "nudgeNotification":
            if let times = Self.nudgeNotificationTimes(from: message) { nudgeNotificationReported.send(times) }
        case "calibrate":
            logger.info("⌚ Calibration request received from Watch")
            calibrationRequested.send()
        case "settings":
            logger.info("⌚ Settings received from Watch")
            settingsReceived.send(message)
        case "silenceNudges":
            if let minutes = Self.silenceMinutes(from: message) {
                silenceRequested.send(minutes)
            }
        case "showCameraPreview":
            if let show = Self.cameraPreviewRequest(from: message) {
                cameraPreviewRequested.send(show)
            }
        case "seatAnswer":
            if let reply = Self.seatAnswer(from: message) { onSeatAnswer?(reply.answer, reply.id) }
        case "mark":
            if let mark = Self.sessionMark(from: message) { markReceived.send(mark) }
        case "alertnessRating":
            if let rating = Self.alertnessRating(from: message) { alertnessRatingReceived.send(rating) }
        case "alertnessDropped":
            if let dropped = Self.alertnessDropped(from: message) { alertnessPromptDropped.send(dropped) }
        case "eatingAnswer":
            if let eating = Self.eatingAnswer(from: message) { eatingAnswerReceived.send(eating) }
        case "eatingDropped":
            if let dropped = Self.eatingDropped(from: message) { eatingQuestionDropped.send(dropped) }
        default:
            if let command = JevRemote.Command(message: message) {
                jevRemoteCommand.send(command)
            } else {
                logger.debug("Unknown message type: \(type)")
            }
        }
    }
}

/// How a nudge left for the Watch, for the posture log (2026-10-08). In Dave's second real-use
/// hour the phone fired twice and he felt one buzz, and nothing recorded which way each went.
enum NudgeDelivery: String {
    /// Straight to the Watch app, which was open.
    case sent
    /// Queued: the Watch app was closed, and is woken to show it.
    case queued
    /// Sent straight, but the Watch app had closed, so it was queued.
    case queuedAfterFailedSend
    /// No paired Watch.
    case noWatch
}

/// A moment marked on the Watch (2026-11-27): what, and when Dave tapped.
struct SessionMarkReport: Equatable, Sendable {
    let what: String
    let at: Date
}

/// When a nudge reached the Watch, as the Watch reported it (2026-10-10).
struct NudgeArrival: Equatable {
    let sentAt: Date
    let arrivedAt: Date
    /// "message" (straight to the running app) or "queued".
    let via: String
    /// Whether the Watch app was being kept running (`WristNudgeSession`).
    let wristSession: Bool
    /// "active" (in front), "inactive" or "background" when it arrived (2026-11-09); nil from
    /// an older Watch build.
    var appState: String? = nil
    /// "walk" for the walk line (2026-12-02 fix wave); nil for a posture nudge.
    var reason: String? = nil
}

/// What became of a nudge's notification on the Watch (2026-11-09): whether it was posted, and
/// how the Watch app's notifications are set. With the app minimised Dave saw no banner.
struct NudgeBanner: Equatable {
    let sentAt: Date
    let posted: Bool
    let error: String?
    /// "authorized", "denied", "notDetermined", "provisional" or "ephemeral".
    let authorization: String?
    /// Whether banners are allowed: "enabled", "disabled" or "notSupported".
    let alert: String?
    /// Whether it's kept in Notification Center, the same values.
    let notificationCenter: String?
    /// "walk" for the walk line (2026-12-02 fix wave); nil for a posture nudge.
    var reason: String? = nil
}

/// What watchOS did with a nudge's notification (2026-11-09), watched on the Watch for half a
/// minute: whether the app showed the nudge itself; seconds after posting until watchOS first
/// offered the notification to the app, and what the app answered ("banner,list", "list"); and
/// until it first appeared in Notification Center, with the date watchOS gave it there. Nil when
/// it didn't happen within the half minute. Listed is not shown: a banner can't be seen from there.
struct NudgeNotificationTimes: Equatable {
    let sentAt: Date
    let onScreen: Bool
    let offeredAfter: TimeInterval?
    let offeredAs: String?
    let listedAfter: TimeInterval?
    let datedAfter: TimeInterval?
    /// "walk" for the walk line (2026-12-02 fix wave); nil for a posture nudge.
    var reason: String? = nil
}

/// How the seat question left for the Watch; the raw value goes in the posture log's `via`.
enum SeatQuestionDelivery: String {
    /// Straight to the Watch app, which was open.
    case message
    /// Queued: the Watch app was closed, and is woken to show it.
    case queued
    /// No paired Watch.
    case notPaired
}
