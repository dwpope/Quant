import Foundation

/// One stretch asleep from Health (core, deep, REM or unspecified), in seconds since 1970.
public struct SleepInterval: Equatable, Sendable {
    public let start: TimeInterval
    public let end: TimeInterval

    public init(start: TimeInterval, end: TimeInterval) {
        self.start = start
        self.end = end
    }
}

/// Last night's sleep as the alertness report compares it (2026-12-02): how long, how long on
/// average over the last three nights, and when Dave woke. Pure: Health's intervals in, facts out.
public struct SleepFacts: Equatable, Sendable {
    /// Asleep minutes in the main sleep (the gaps within it don't count).
    public let sleepMinutes: Int
    /// The mean over the main sleeps of the last 3 nights that have one.
    public let sleepAvg3Minutes: Int?
    /// When the main sleep ended, seconds since 1970.
    public let wakeAt: TimeInterval

    /// Samples less than this apart are one block of sleep.
    static let mergeGap: TimeInterval = 3600
    /// A block shorter than this is a nap, and never the main sleep.
    static let minimumMain: TimeInterval = 3 * 3600
    /// The main sleep ends after 18:00 on the day before its night's day.
    static let nightStartHour = 18

    private struct Block {
        var start: TimeInterval
        var end: TimeInterval
        var asleep: TimeInterval
    }

    /// The main sleep of the night before `at` (the longest block ending since 18:00 the previous
    /// day), and the mean of the last three nights'. nil when there is no main sleep.
    public static func summarise(asleep: [SleepInterval], at now: TimeInterval,
                                 calendar: Calendar) -> SleepFacts? {
        let blocks = blocks(of: asleep).filter { $0.end - $0.start >= minimumMain }
        func evening(daysBack: Int) -> TimeInterval {
            let day = calendar.startOfDay(for: Date(timeIntervalSince1970: now))
            let back = calendar.date(byAdding: .day, value: -daysBack, to: day) ?? day
            return (calendar.date(bySettingHour: nightStartHour, minute: 0, second: 0, of: back) ?? back)
                .timeIntervalSince1970
        }
        /// The longest block ending in [from, to).
        func main(from: TimeInterval, to: TimeInterval) -> Block? {
            blocks.filter { $0.end >= from && $0.end < to }.max { $0.asleep < $1.asleep }
        }
        // Night 0 runs from 18:00 the previous day to now; nights 1 and 2 are the 24 hours before.
        guard let last = main(from: evening(daysBack: 1), to: now.nextUp) else { return nil }
        let nights = [last] + [(2, 1), (3, 2)].compactMap { main(from: evening(daysBack: $0.0), to: evening(daysBack: $0.1)) }
        let mean = nights.map(\.asleep).reduce(0, +) / Double(nights.count)
        return SleepFacts(sleepMinutes: Int((last.asleep / 60).rounded()),
                          sleepAvg3Minutes: Int((mean / 60).rounded()), wakeAt: last.end)
    }

    /// The intervals merged where less than an hour apart (or overlapping), each with the time
    /// actually asleep in it.
    private static func blocks(of intervals: [SleepInterval]) -> [Block] {
        var blocks: [Block] = []
        var covered: TimeInterval = 0   // where the last interval counted ended, so overlaps count once
        for interval in intervals.filter({ $0.end > $0.start }).sorted(by: { $0.start < $1.start }) {
            if var open = blocks.last, interval.start - open.end < mergeGap {
                open.asleep += max(0, interval.end - max(interval.start, covered))
                open.end = max(open.end, interval.end)
                blocks[blocks.count - 1] = open
            } else {
                blocks.append(Block(start: interval.start, end: interval.end, asleep: interval.end - interval.start))
            }
            covered = max(covered, interval.end)
        }
        return blocks
    }
}
