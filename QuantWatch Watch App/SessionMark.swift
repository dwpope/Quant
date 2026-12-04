//
//  SessionMark.swift
//  QuantWatch Watch App
//
//  Marking moments of a session from the wrist.
//

import Foundation

/// A moment Dave marks during a session (2026-11-27), so the posture log says when he looked
/// down, craned, moved his seat or yawned, instead of his remembering. "Tired" and "Sitting well"
/// went on 2026-12-04: the ratings cover them.
/// The phone's `WatchConnectivityService.sessionMark(from:)` reads the message; a mark is a note
/// only, never a recalibration or an answer.
enum SessionMark: String, CaseIterable, Identifiable {
    case lookingDown, craning, movedSeat, yawning

    var id: String { rawValue }

    /// A word or two, to fit a tile (renamed 2026-11-30: Dave found Down, Crane and Good unclear).
    var title: String {
        switch self {
        case .lookingDown: return "Look down"
        case .craning: return "Head fwd"
        case .movedSeat: return "Moved"
        case .yawning: return "Yawn"
        }
    }

    var symbol: String {
        switch self {
        case .lookingDown: return "arrow.down.circle"
        case .craning: return "arrow.forward.circle"
        case .movedSeat: return "chair"
        case .yawning: return "mouth"
        }
    }

    /// The mark for the phone, dated at the tap: a queued one can arrive minutes later.
    static func message(_ mark: SessionMark, at: Date) -> [String: Any] {
        ["type": "mark", "what": mark.rawValue, "at": at.timeIntervalSince1970]
    }
}
