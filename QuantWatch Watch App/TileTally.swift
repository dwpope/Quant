//
//  TileTally.swift
//  QuantWatch Watch App
//
//  Whether each tile's taps are in the phone's log, and how many there are today.
//

import Foundation

/// A tile's taps until the phone says they're logged, and today's count from the phone
/// (2026-12-07). Dave tapped Yawn and couldn't tell whether it was logged: the tick showed only
/// that it was sent. The phone's `WatchConnectivityService.loggedMessage` writes what this reads.
struct TileTally: Equatable {

    /// How a tile looks: as it is, sent and not yet logged, still not logged after a few seconds
    /// (the phone is out of reach; it'll be logged when the phone hears), or just logged.
    enum Look: Equatable { case plain, sending, waiting, logged }

    /// After this long unlogged, a tap shows as waiting.
    static let sendingFor: TimeInterval = 3
    /// How long the tick shows once the phone says it's logged.
    static let tickFor: TimeInterval = 1.5

    private var day: String?
    private var counts: [String: Int] = [:]
    /// Each tile's taps not yet logged, by their tap time.
    private var waiting: [String: [TimeInterval]] = [:]
    private var loggedAt: [String: TimeInterval] = [:]

    mutating func sent(_ key: String, at: Date) {
        waiting[key, default: []].append(at.timeIntervalSince1970)
    }

    /// Reads the phone's word that a tap is logged; false when the message isn't one.
    mutating func logged(from message: [String: Any], now: Date) -> Bool {
        guard message["type"] as? String == "logged", let key = message["what"] as? String,
              let at = (message["at"] as? NSNumber)?.doubleValue, let day = message["day"] as? String,
              let count = message["count"] as? Int else { return false }
        waiting[key]?.removeAll { abs($0 - at) < 0.001 }
        if waiting[key]?.isEmpty == true { waiting[key] = nil }
        if day != self.day {
            self.day = day
            counts = [:]
        }
        counts[key] = count
        loggedAt[key] = now.timeIntervalSince1970
        return true
    }

    /// Today's count, or nil when there's none today.
    func count(_ key: String, now: Date) -> Int? {
        guard day == Self.dayKey(for: now), let count = counts[key], count > 0 else { return nil }
        return count
    }

    func look(_ key: String, now: Date) -> Look {
        let t = now.timeIntervalSince1970
        if let oldest = waiting[key]?.min() { return t - oldest < Self.sendingFor ? .sending : .waiting }
        if let at = loggedAt[key], t - at < Self.tickFor { return .logged }
        return .plain
    }

    /// "2026-12-07", the local day, as the phone's `TileTally.dayKey` writes it.
    static func dayKey(for date: Date, calendar: Calendar = .current) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }
}
