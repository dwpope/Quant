import Foundation

/// The shoulders' forward creep just before a head turn (2026-12-07), so the swivel rule
/// (`HeadTurnTracker.isChairTurned`) asks whether the shoulders narrowed *as the head turned*, not
/// since calibration. In Dave's first Front Face test the shoulder reading drifted 0.045 narrower
/// over three minutes while he faced the main screen, past the -0.03 cut, so held turns to his
/// second screen read as a turned chair and were never timed.
public struct ShoulderReference {
    /// How far back facing-the-front frames count.
    public static let window: TimeInterval = 3

    private var samples: [(t: TimeInterval, creep: Float)] = []

    public init() {}

    /// Feeds a frame. Only one facing the front, under half the turn line from calibration, moves
    /// the reference: frames on the way round would take a swivel's narrowing into it.
    public mutating func add(creep: Float, yawFromCalibration: Float, line: Float, at t: TimeInterval) {
        guard abs(yawFromCalibration) < line / 2 else { return }
        samples.append((t, creep))
        samples.removeAll { $0.t < t - Self.window }
    }

    /// Forward creep since the reference, or since calibration (the creep itself) before there is one.
    public func change(_ creep: Float) -> Float {
        guard !samples.isEmpty else { return creep }
        let sorted = samples.map(\.creep).sorted()
        let mid = sorted.count / 2
        let median = sorted.count % 2 == 0 ? (sorted[mid - 1] + sorted[mid]) / 2 : sorted[mid]
        return creep - median
    }

    public mutating func reset() { samples.removeAll() }
}
