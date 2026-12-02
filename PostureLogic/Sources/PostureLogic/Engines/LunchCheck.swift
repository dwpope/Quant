import Foundation

/// Decides when the eating check takes a photo (2026-12-02). Dave eats at his desk at odd hours,
/// and more than once a day (lunch, a bowl of muesli), so any time of day during a session: while
/// he's present and no test is running, at most one photo per 10 minutes and 60 a day, none for
/// 60 minutes after he's said he's eating (a Yes, or the Watch's Eating tile), and none for 30
/// minutes after a No. Pure and clocked by the caller. Named for lunch, its first form.
public struct LunchCheck {
    private static let spacing: TimeInterval = 600
    private static let perDay = 60
    private static let eatingPause: TimeInterval = 3600
    private static let noPause: TimeInterval = 1800

    /// What has to outlast a relaunch, so a launch doesn't reset the day's count, the 10 minutes
    /// or a pause.
    public struct Memory: Codable, Equatable, Sendable {
        /// The start of the day the count belongs to.
        public var day: TimeInterval?
        public var photosToday: Int
        public var pausedUntil: TimeInterval?
        public var lastPhotoAt: TimeInterval?

        public init(day: TimeInterval? = nil, photosToday: Int = 0, pausedUntil: TimeInterval? = nil,
                    lastPhotoAt: TimeInterval? = nil) {
            self.day = day
            self.photosToday = photosToday
            self.pausedUntil = pausedUntil
            self.lastPhotoAt = lastPhotoAt
        }
    }

    public var memory = Memory()
    private let calendar: Calendar

    public init(calendar: Calendar = .current) {
        self.calendar = calendar
    }

    /// Whether to take a photo now. A yes counts as the photo taken.
    public mutating func shouldCheck(at t: TimeInterval, present: Bool, testRunning: Bool) -> Bool {
        rollDay(at: t)
        guard present, !testRunning, memory.photosToday < Self.perDay else { return false }
        if let paused = memory.pausedUntil, t < paused { return false }
        if let last = memory.lastPhotoAt, t - last < Self.spacing { return false }
        memory.photosToday += 1
        memory.lastPhotoAt = t
        return true
    }

    /// Dave's answer to "Eating?", from the answer's time: Yes pauses 60 minutes, No 30.
    public mutating func answered(_ eating: Bool, at t: TimeInterval) {
        pause(until: t + (eating ? Self.eatingPause : Self.noPause))
    }

    /// The Eating tile: as a Yes, from the tap.
    public mutating func confirmed(at t: TimeInterval) {
        pause(until: t + Self.eatingPause)
    }

    /// A shorter pause never cuts a longer one short.
    private mutating func pause(until t: TimeInterval) {
        memory.pausedUntil = max(memory.pausedUntil ?? t, t)
    }

    private mutating func rollDay(at t: TimeInterval) {
        let today = calendar.startOfDay(for: Date(timeIntervalSince1970: t)).timeIntervalSince1970
        guard memory.day != today else { return }
        memory.day = today
        memory.photosToday = 0
    }
}
