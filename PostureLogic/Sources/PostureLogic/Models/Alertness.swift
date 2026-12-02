import Foundation

/// How the alertness experiment behaves (2026-12-02): `off` changes nothing, `logOnly` logs each
/// prompt as a would-prompt and sends nothing to the Watch, `prompt` asks.
public enum AlertnessMode: String, Codable, CaseIterable, Sendable { case off, logOnly, prompt }

/// Dave's answer to "how alert are you?". The raw values are the wire and log names.
public enum AlertnessRating: String, Codable, CaseIterable, Sendable { case sharp, ok, fading, sleepy }

/// What made the app ask, when it wasn't a random draw.
public enum AlertnessSign: String, Codable, Sendable { case slouch, longBlinks, yawns, lookAway }

/// One 10-second metrics line, reduced to what the prompt rules read.
public struct AlertnessWindow: Equatable, Sendable {
    /// The line's time, seconds since 1970.
    public let t: TimeInterval
    /// False when the line's value is "absent" or "calibrating".
    public let present: Bool
    /// Slouched seconds / window seconds, 0...1.
    public let slouchedShare: Float
    /// Nil outside Front Face or when `faceTrackedShare` < 0.5.
    public let longBlinks: Int?
    public let yawns: Int?
    public let sinceBreakMinutes: Float
    /// Share of present frames with the head turned away from the screen. Nil outside Front Face
    /// (2026-12-02): the look-away sign only exists there.
    public let turnedShare: Float?
    /// Share of present frames with the chin down. Windows at 0.5 or more are left out of the eye
    /// signs; nil counts as not looked down.
    public let lookDownShare: Float?

    public init(t: TimeInterval, present: Bool, slouchedShare: Float, longBlinks: Int?,
                yawns: Int?, sinceBreakMinutes: Float,
                turnedShare: Float? = nil, lookDownShare: Float? = nil) {
        self.t = t
        self.present = present
        self.slouchedShare = slouchedShare
        self.longBlinks = longBlinks
        self.yawns = yawns
        self.sinceBreakMinutes = sinceBreakMinutes
        self.turnedShare = turnedShare
        self.lookDownShare = lookDownShare
    }
}

/// What a sign stood at when it led to a prompt or a would-prompt (2026-12-02 fix wave), for the
/// log, so a line can be checked against the rule that raised it.
public struct AlertnessEvidence: Equatable, Sendable {
    /// Slouched share, turned share or long blinks per minute over the last 5 minutes; yawns in the last 10.
    public let value: Float
    /// The session level it was measured against, as the rule used it (half the floor when
    /// lower). Nil for yawns, which have no level.
    public let level: Float?
    /// The ratio line in force: 2, or 1.5 after 45 minutes without a break; 1.5 or 1.25 for a
    /// would-prompt. Nil for yawns.
    public let ratio: Float?
    public let sinceBreakMinutes: Float

    public init(value: Float, level: Float?, ratio: Float?, sinceBreakMinutes: Float) {
        self.value = value
        self.level = level
        self.ratio = ratio
        self.sinceBreakMinutes = sinceBreakMinutes
    }
}

public struct AlertnessPrompt: Equatable, Sendable {
    /// The window's `t`.
    public let id: TimeInterval
    /// Nil for a random prompt.
    public let sign: AlertnessSign?
    public let withTest: Bool
    /// True: a gentler line only. Log it, never send it.
    public let would: Bool
    /// True on a would-prompt for a sign that stood at the full line but was held back by the
    /// day's budget or the 30-minute gap (2026-12-02 fix wave).
    public let held: Bool
    /// Nil for a random prompt.
    public let evidence: AlertnessEvidence?

    public init(id: TimeInterval, sign: AlertnessSign?, withTest: Bool, would: Bool,
                held: Bool = false, evidence: AlertnessEvidence? = nil) {
        self.id = id
        self.sign = sign
        self.withTest = withTest
        self.would = would
        self.held = held
        self.evidence = evidence
    }
}
