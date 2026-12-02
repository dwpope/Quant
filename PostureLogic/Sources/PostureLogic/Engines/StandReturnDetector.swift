import Foundation

/// Whether the phone is back on its stand after a reaction test (2026-12-02): the phone is also
/// Aware's camera, and Dave lifts it off to take the test. Fed the device's motion, it answers
/// `still` once the phone has been still for `stillFor` seconds running, or `gaveUp` after
/// `giveUpAfter` seconds without that, when the app carries on without recalibrating. Given the
/// phone's gravity as it stood at Start, still also means within 10° of it (2026-12-02 fix wave):
/// a phone laid flat on the desk is still, but not back on its stand.
/// Pure, clocked by the samples' own times (seconds since 1970).
public struct StandReturnDetector {
    /// Below both lines is still: rotation rate in rad/s, user acceleration in g.
    static let rotationLine = 0.05
    static let accelerationLine = 0.02
    /// Back on the stand: gravity within this many degrees of where it was at Start.
    static let standAngleLine = 10.0

    /// How long to wait for the stand: a phone that sends no motion at all is given up on after
    /// this too, by the app's own clock.
    public static let defaultGiveUpAfter: TimeInterval = 300

    public enum Outcome: Equatable { case waiting, still, gaveUp }

    private let stillFor: TimeInterval
    private let giveUpAfter: TimeInterval
    private let startedAt: TimeInterval
    /// Gravity at Start, before the phone was lifted; nil when it couldn't be read.
    private let standGravity: Gravity?
    /// When the current still stretch began; nil while moving.
    private var stillSince: TimeInterval?

    /// The direction of gravity in the phone's own frame, as Core Motion gives it (in g).
    public struct Gravity: Equatable, Sendable {
        public let x: Double
        public let y: Double
        public let z: Double
        public init(x: Double, y: Double, z: Double) {
            self.x = x
            self.y = y
            self.z = z
        }
    }

    public init(stillFor: TimeInterval = 5, giveUpAfter: TimeInterval = defaultGiveUpAfter, startedAt: TimeInterval,
                standGravity: Gravity? = nil) {
        self.stillFor = stillFor
        self.giveUpAfter = giveUpAfter
        self.startedAt = startedAt
        self.standGravity = standGravity
    }

    /// One motion sample: the rotation rate's and user acceleration's magnitudes, and gravity, at `t`.
    public mutating func consider(rotation: Double, acceleration: Double, gravity: Gravity? = nil,
                                  at t: TimeInterval) -> Outcome {
        if rotation < Self.rotationLine && acceleration < Self.accelerationLine && isOnTheStand(gravity) {
            let since = stillSince ?? t
            stillSince = since
            if t - since >= stillFor { return .still }
        } else {
            stillSince = nil
        }
        return t - startedAt >= giveUpAfter ? .gaveUp : .waiting
    }

    /// Within `standAngleLine` of the stand's gravity; anything, with none noted at Start.
    private func isOnTheStand(_ gravity: Gravity?) -> Bool {
        guard let stand = standGravity else { return true }
        guard let gravity else { return false }
        let dot = stand.x * gravity.x + stand.y * gravity.y + stand.z * gravity.z
        let lengths = (stand.x * stand.x + stand.y * stand.y + stand.z * stand.z).squareRoot()
            * (gravity.x * gravity.x + gravity.y * gravity.y + gravity.z * gravity.z).squareRoot()
        guard lengths > 0 else { return false }
        let degrees = acos(min(1, max(-1, dot / lengths))) * 180 / .pi
        return degrees <= Self.standAngleLine
    }
}
