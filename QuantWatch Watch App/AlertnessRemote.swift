//
//  AlertnessRemote.swift
//  QuantWatch Watch App
//
//  The "How alert are you?" rating on the wrist, answered Sharp, OK, Fading or Sleepy.
//

import Foundation
import UserNotifications

/// Dave's rating, as the Watch names it (2026-12-02). The Watch app doesn't link PostureLogic, so
/// this mirrors the phone's `AlertnessRating`; the golden-copy dictionary tests on both sides keep
/// the raw values in step.
enum WatchRating: String, CaseIterable, Identifiable {
    case sharp, ok, fading, sleepy

    var id: String { rawValue }

    var title: String {
        switch self {
        case .sharp: return "Sharp"
        case .ok: return "OK"
        case .fading: return "Fading"
        case .sleepy: return "Sleepy"
        }
    }
}

/// The alertness prompt from the phone, and the Watch's rating (2026-12-02). The phone's
/// `WatchConnectivityService` reads and writes the other side of these messages. `id` is the
/// prompt's window time, which says which prompt a rating is for; a rating without one is
/// self-started from the tiles.
enum AlertnessRemote {

    static let categoryIdentifier = "alertness"
    static let notificationIdentifier = "alertness-prompt"
    static let title = "How alert are you?"
    /// A prompt that arrives later than this after it was sent is dropped, not shown.
    static let lateAfter: TimeInterval = 120

    /// The prompt's category, with a button per rating. None opens the app: the rating goes to
    /// the phone from the notification.
    static var category: UNNotificationCategory {
        UNNotificationCategory(
            identifier: categoryIdentifier,
            actions: WatchRating.allCases.map { UNNotificationAction(identifier: $0.rawValue, title: $0.title, options: []) },
            intentIdentifiers: [], options: [])
    }

    /// Whether the phone says the prompt is open (true) or closed, which one, whether a test
    /// follows and when it was sent, or nil when the message isn't the phone's prompt.
    static func prompt(from message: [String: Any])
        -> (open: Bool, id: TimeInterval, withTest: Bool, sentAt: TimeInterval)? {
        guard message["type"] as? String == "alertnessPrompt",
              let open = message["open"] as? Bool,
              let id = (message["id"] as? NSNumber)?.doubleValue,
              let withTest = message["withTest"] as? Bool,
              let sentAt = (message["sentAt"] as? NSNumber)?.doubleValue
        else { return nil }
        return (open, id, withTest, sentAt)
    }

    /// True when the prompt reached the Watch more than two minutes after it was sent.
    static func isTooLate(sentAt: TimeInterval, now: TimeInterval) -> Bool {
        now - sentAt > lateAfter
    }

    /// The prompts the phone closed or the Watch dropped, so a queued open that arrives after
    /// its close posts nothing. Only the recent ones are kept.
    struct ClosedPrompts {
        private var ids: [TimeInterval] = []
        private static let kept = 8

        mutating func noteClosed(_ id: TimeInterval) {
            guard !ids.contains(id) else { return }
            ids.append(id)
            if ids.count > Self.kept { ids.removeFirst(ids.count - Self.kept) }
        }

        func isClosed(_ id: TimeInterval) -> Bool { ids.contains(id) }
    }

    /// What the Watch does with a prompt message (2026-12-02), decided apart from the notification
    /// centre so the ordering can be tested.
    enum PromptAction: Equatable {
        /// Show the rating notification.
        case post
        /// Do nothing: the prompt was closed or dropped already.
        case ignore
        /// Show nothing and tell the phone how late it came.
        case drop(lateBy: TimeInterval)
        /// Take the notification away.
        case remove
    }

    /// A close removes the notification (and is remembered, so a queued open that arrives after
    /// it posts nothing); an open posts unless it was closed or reached the Watch over 120 s late.
    /// A dropped open is remembered too.
    static func action(open: Bool, id: TimeInterval, sentAt: TimeInterval, now: TimeInterval,
                       closed: inout ClosedPrompts) -> PromptAction {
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

    /// The rating for the phone, dated at the tap (a queued one can arrive minutes later). No `id`
    /// for a rating Dave started himself.
    static func ratingMessage(_ rating: WatchRating, id: TimeInterval?, at: Date) -> [String: Any] {
        var message: [String: Any] = ["type": "alertnessRating", "rating": rating.rawValue,
                                      "at": at.timeIntervalSince1970]
        if let id { message["id"] = id }
        return message
    }

    /// Eating is a mark on the phone, dated at the tap. It isn't a `SessionMark`, which would put a
    /// tile on the first screen's grid. "eating" since 2026-12-02 (it was "lunch"; Dave eats at odd
    /// hours, and not only lunch); the phone takes either.
    static func eatingMessage(at: Date) -> [String: Any] {
        ["type": "mark", "what": "eating", "at": at.timeIntervalSince1970]
    }

    /// Tells the phone a prompt arrived too late to show, and by how much.
    static func droppedMessage(id: TimeInterval, lateBy: TimeInterval) -> [String: Any] {
        ["type": "alertnessDropped", "id": id, "lateBy": lateBy]
    }

    /// What the notification says once Dave has rated: never a score.
    static func afterRating(withTest: Bool) -> String {
        withTest ? "Test ready on your phone" : "Logged"
    }

    // MARK: The open prompt (2026-12-02 fix wave)

    /// The phone closes a prompt this long after sending it: a rating after that answers nothing.
    static let openFor: TimeInterval = 300

    /// The prompt the Watch is showing, from its post until it's rated, closed or dropped, so a
    /// rating from the tiles answers it rather than going as self-started.
    struct OpenPrompt: Equatable {
        let id: TimeInterval
        let withTest: Bool
        /// The phone's sending time, seconds since 1970.
        let sentAt: TimeInterval
    }

    /// The open prompt after the Watch acts on a prompt message: a post opens it; a close or drop
    /// of that prompt ends it.
    static func openPrompt(after action: PromptAction, id: TimeInterval, withTest: Bool, sentAt: TimeInterval,
                           current: OpenPrompt?) -> OpenPrompt? {
        switch action {
        case .post: return OpenPrompt(id: id, withTest: withTest, sentAt: sentAt)
        case .remove, .drop: return current?.id == id ? nil : current
        case .ignore: return current
        }
    }

    /// A rating from the tiles: the answer to `open` while it's within its 5 minutes, with what the
    /// tile page then says; else self-started, saying nothing (the tile's tick shows it went).
    static func tileRating(_ rating: WatchRating, open: OpenPrompt?, at: Date)
        -> (message: [String: Any], answers: OpenPrompt?, says: String?) {
        guard let open, at.timeIntervalSince1970 - open.sentAt < openFor else {
            return (ratingMessage(rating, id: nil, at: at), nil, nil)
        }
        return (ratingMessage(rating, id: open.id, at: at), open, afterRating(withTest: open.withTest))
    }

    // MARK: How a message leaves for the phone (2026-12-02 fix wave)

    enum Delivery: Equatable {
        /// The session isn't activated yet: kept, and sent when it is.
        case hold
        /// Straight to the phone, queued only if that fails.
        case message
        /// Queued, which the system finishes even if the app is suspended.
        case queue
    }

    /// A rating from a notification button wakes the app in the background, maybe before its
    /// session is activated, and a straight send from such a wake can be lost: so held until
    /// activated, and straight only with the app in front and the phone listening.
    static func delivery(activated: Bool, reachable: Bool, appState: String) -> Delivery {
        guard activated else { return .hold }
        return reachable && appState == "active" ? .message : .queue
    }
}
