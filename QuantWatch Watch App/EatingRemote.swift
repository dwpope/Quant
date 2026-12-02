//
//  EatingRemote.swift
//  QuantWatch Watch App
//
//  The "Eating?" question on the wrist, answered Yes or No.
//

import Foundation
import UserNotifications

/// Dave's answer to "Eating?". Mirrors the phone's reading of `answer` in `eatingAnswer`; the
/// golden-copy tests on both sides keep the raw values in step.
enum EatingAnswer: String, CaseIterable {
    case yes, no

    var title: String { self == .yes ? "Yes" : "No" }
}

/// "Eating?" from the phone, and the Watch's answer (2026-12-02), on the alertness prompt's
/// pattern. The phone's `WatchConnectivityService` reads and writes the other side of these
/// messages. `id` is the phone's photo time, which says which question an answer is for.
enum EatingRemote {

    static let categoryIdentifier = "eating"
    static let notificationIdentifier = "eating-question"
    static let title = "Eating?"
    static let answeredBody = "Logged"
    /// A question that arrives later than this after it was sent is dropped, not shown.
    static let lateAfter: TimeInterval = 120
    /// The phone closes a question this long after sending it: an answer after that is late.
    static let openFor: TimeInterval = 300

    /// The question's category: Yes and No. Neither opens the app.
    static var category: UNNotificationCategory {
        UNNotificationCategory(
            identifier: categoryIdentifier,
            actions: EatingAnswer.allCases.map { UNNotificationAction(identifier: $0.rawValue, title: $0.title, options: []) },
            intentIdentifiers: [], options: [])
    }

    /// Whether the phone says the question is open (true) or closed, which one and when it was
    /// sent, or nil when the message isn't the phone's question.
    static func question(from message: [String: Any]) -> (open: Bool, id: TimeInterval, sentAt: TimeInterval)? {
        guard message["type"] as? String == "eatingQuestion",
              let open = message["open"] as? Bool,
              let id = (message["id"] as? NSNumber)?.doubleValue,
              let sentAt = (message["sentAt"] as? NSNumber)?.doubleValue
        else { return nil }
        return (open, id, sentAt)
    }

    /// True when the question reached the Watch more than two minutes after it was sent.
    static func isTooLate(sentAt: TimeInterval, now: TimeInterval) -> Bool {
        now - sentAt > lateAfter
    }

    /// The questions the phone closed or the Watch dropped, so a queued open that arrives after
    /// its close posts nothing. Only the recent ones are kept.
    struct ClosedQuestions {
        private var ids: [TimeInterval] = []
        private static let kept = 8

        mutating func noteClosed(_ id: TimeInterval) {
            guard !ids.contains(id) else { return }
            ids.append(id)
            if ids.count > Self.kept { ids.removeFirst(ids.count - Self.kept) }
        }

        func isClosed(_ id: TimeInterval) -> Bool { ids.contains(id) }
    }

    /// What the Watch does with a question message, decided apart from the notification centre so
    /// the ordering can be tested.
    enum QuestionAction: Equatable {
        /// Show the question.
        case post
        /// Do nothing: it was closed or dropped already.
        case ignore
        /// Show nothing: it came too late.
        case drop(lateBy: TimeInterval)
        /// Take the notification away.
        case remove
    }

    /// A close removes the notification and is remembered; an open posts unless it was closed or
    /// reached the Watch over 120 s late. A dropped open is remembered too.
    static func action(open: Bool, id: TimeInterval, sentAt: TimeInterval, now: TimeInterval,
                       closed: inout ClosedQuestions) -> QuestionAction {
        guard open else {
            closed.noteClosed(id)
            return .remove
        }
        guard !closed.isClosed(id) else { return .ignore }
        if isTooLate(sentAt: sentAt, now: now) {
            closed.noteClosed(id)
            return .drop(lateBy: now - sentAt)
        }
        return .post
    }

    /// The phone's word that a question came too late to show, and by how many seconds (2026-12-02
    /// fix wave), as the alertness prompt's drop: the phone logs it "dropped", not "unanswered".
    static func droppedMessage(id: TimeInterval, lateBy: TimeInterval) -> [String: Any] {
        ["type": "eatingDropped", "id": id, "lateBy": lateBy]
    }

    /// What the Watch tells the phone after acting on a question message: only a drop says anything.
    static func phoneMessage(after action: QuestionAction, id: TimeInterval) -> [String: Any]? {
        guard case .drop(let lateBy) = action else { return nil }
        return droppedMessage(id: id, lateBy: lateBy)
    }

    /// The answer for the phone, dated at the tap (a queued one can arrive minutes later).
    static func answerMessage(_ answer: EatingAnswer, id: TimeInterval, at: Date) -> [String: Any] {
        ["type": "eatingAnswer", "answer": answer.rawValue, "id": id, "at": at.timeIntervalSince1970]
    }

    // MARK: The open question

    /// The question the Watch is showing, from its post until it's answered, closed or dropped, so
    /// the Eating tile answers it rather than going as a plain mark.
    struct OpenQuestion: Equatable {
        let id: TimeInterval
        /// The phone's sending time, seconds since 1970.
        let sentAt: TimeInterval
    }

    /// The open question after the Watch acts on a message: a post opens it; a close or drop of
    /// that question ends it.
    static func openQuestion(after action: QuestionAction, id: TimeInterval, sentAt: TimeInterval,
                             current: OpenQuestion?) -> OpenQuestion? {
        switch action {
        case .post: return OpenQuestion(id: id, sentAt: sentAt)
        case .remove, .drop: return current?.id == id ? nil : current
        case .ignore: return current
        }
    }

    /// A tap on the Eating tile: with a question open (within its 5 minutes) a Yes to it, which
    /// the phone logs as a notification Yes; else the plain "eating" mark.
    static func tileTap(open: OpenQuestion?, at: Date) -> (message: [String: Any], answers: OpenQuestion?) {
        guard let open, at.timeIntervalSince1970 - open.sentAt < openFor else {
            return (AlertnessRemote.eatingMessage(at: at), nil)
        }
        return (answerMessage(.yes, id: open.id, at: at), open)
    }
}
