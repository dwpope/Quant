import Foundation

/// What a reaction test came to (2026-12-02). Never shown to Dave; it goes to the log.
public struct ReactionTestSummary: Equatable, Sendable {
    public let startedAt: TimeInterval
    /// The planned length, 180 or 300.
    public let seconds: Int
    /// Each valid response in milliseconds, in order.
    public let responsesMs: [Int]
    /// Mean of 1000 / ms; nil with no responses.
    public let meanSpeed: Float?
    /// Mean of 1000 / ms over the slowest 10% of responses (at least one).
    public let slowestTenthSpeed: Float?
    public let misses: Int
    public let falseStarts: Int
    /// True when it ran its whole length with at least 20 responses.
    public let complete: Bool
    /// True when Cancel or the app leaving the foreground cut it short (2026-12-02): the app shows
    /// "Logged" only after a test that ran its length. Logged on the reactionTest line (2026-12-02
    /// fix wave), as an incomplete test is either cut short or too few responses.
    public let aborted: Bool

    public init(startedAt: TimeInterval, seconds: Int, responsesMs: [Int], meanSpeed: Float?,
                slowestTenthSpeed: Float?, misses: Int, falseStarts: Int, complete: Bool,
                aborted: Bool = false) {
        self.startedAt = startedAt
        self.seconds = seconds
        self.responsesMs = responsesMs
        self.meanSpeed = meanSpeed
        self.slowestTenthSpeed = slowestTenthSpeed
        self.misses = misses
        self.falseStarts = falseStarts
        self.complete = complete
        self.aborted = aborted
    }
}

/// A psychomotor vigilance test: the screen turns white after a random 1 to 4 s gap and Dave taps
/// as fast as he can. Pure: the view feeds it frame times and tap times, all seconds since 1970.
public struct ReactionTestRun {
    public enum Phase: Equatable {
        case waiting(until: TimeInterval)
        case showing(since: TimeInterval)
        case finished
    }

    /// Fewer valid responses than this and the test doesn't count.
    static let enoughResponses = 20
    /// A tap sooner than this after the signal is a guess, not a response.
    static let fastestResponse: TimeInterval = 0.1
    /// A signal nobody tapped for this long is a miss.
    static let signalTimeout: TimeInterval = 2.0

    public private(set) var phase: Phase

    private let seconds: Int
    private let startedAt: TimeInterval
    private let random: () -> Double
    private var responsesMs: [Int] = []
    private var misses = 0
    private var falseStarts = 0
    private var aborted = false

    public init(seconds: Int = 180, startedAt: TimeInterval,
                random: @escaping () -> Double = { Double.random(in: 0..<1) }) {
        self.seconds = seconds
        self.startedAt = startedAt
        self.random = random
        self.phase = .finished
        self.phase = .waiting(until: startedAt + gap())
    }

    /// Advance the clock: shows the signal when its time comes (its onset is this tick's time, the
    /// first frame it can be drawn on), times out a shown one after 2 s, ends the test at its length.
    public mutating func tick(at t: TimeInterval) {
        if phase == .finished { return }
        if t >= startedAt + TimeInterval(seconds) {
            phase = .finished   // a signal showing now is dropped, not a miss
            return
        }
        switch phase {
        case let .waiting(until):
            if t >= until { phase = .showing(since: t) }
        case let .showing(since):
            if t - since >= Self.signalTimeout {
                misses += 1
                phase = .waiting(until: since + Self.signalTimeout + gap())
            }
        case .finished:
            break
        }
    }

    /// A tap, at touch-down.
    public mutating func tap(at t: TimeInterval) {
        switch phase {
        case .waiting:
            falseStarts += 1
        case let .showing(since):
            let elapsed = t - since
            if elapsed < Self.fastestResponse {
                falseStarts += 1
            } else {
                responsesMs.append(Int((elapsed * 1000).rounded()))
                phase = .waiting(until: t + gap())
            }
        case .finished:
            break
        }
    }

    /// The app left the foreground, or Dave cancelled: over, and incomplete.
    public mutating func abort(at t: TimeInterval) {
        if phase == .finished { return }
        aborted = true
        phase = .finished
    }

    /// Non-nil once finished.
    public var summary: ReactionTestSummary? {
        guard phase == .finished else { return nil }
        let speeds = responsesMs.map { Float(1000) / Float($0) }
        let mean = speeds.isEmpty ? nil : speeds.reduce(0, +) / Float(speeds.count)
        var slowest: Float?
        if !responsesMs.isEmpty {
            let count = max(1, Int((Double(responsesMs.count) * 0.1).rounded(.down)))
            let slow = responsesMs.sorted(by: >).prefix(count).map { Float(1000) / Float($0) }
            slowest = slow.reduce(0, +) / Float(slow.count)
        }
        return ReactionTestSummary(startedAt: startedAt, seconds: seconds, responsesMs: responsesMs,
                                   meanSpeed: mean, slowestTenthSpeed: slowest, misses: misses,
                                   falseStarts: falseStarts,
                                   complete: !aborted && responsesMs.count >= Self.enoughResponses,
                                   aborted: aborted)
    }

    /// Uniform 1.0 to 4.0 s.
    private func gap() -> TimeInterval { 1.0 + 3.0 * random() }
}
