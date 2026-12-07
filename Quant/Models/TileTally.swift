import Foundation

/// Today's count of each Watch tile's taps, as logged (2026-12-07). Dave tapped Yawn and couldn't
/// tell whether it reached the log; now the phone tells the Watch each tap it logs, with this count.
/// Kept across launches; a new day starts from nothing. The Watch's `TileTally` reads the message.
nonisolated struct TileTally: Codable, Equatable {
    var day: String
    var counts: [String: Int] = [:]

    /// The tile a mark came from: "lunch" is the Eating tile on a Watch from before its rename.
    static func key(forMark what: String) -> String { what == "lunch" ? "eating" : what }

    /// "2026-12-07", the local day. The Watch's `TileTally.dayKey` writes the same.
    static func dayKey(for date: Date, calendar: Calendar = .current) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    /// Counts a tap logged now, and returns today's count. A tap from an earlier day, queued on the
    /// Watch until now, is logged at its own time but isn't in today's count.
    mutating func record(_ key: String, at: Date, now: Date) -> Int {
        let today = Self.dayKey(for: now)
        if day != today { self = TileTally(day: today) }
        if Self.dayKey(for: at) == today { counts[key, default: 0] += 1 }
        return counts[key] ?? 0
    }
}
