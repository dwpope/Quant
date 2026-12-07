import Foundation

/// One present frame's head angles, for `HeadTurnShare` (2026-12-02).
public struct HeadTurnFrame: Equatable, Sendable {
    /// Seconds since 1970.
    public let t: TimeInterval
    /// Degrees (`PoseSample.headYaw`: > 0 is the subject's right); nil when there are no head angles.
    public let yaw: Float?
    /// Degrees (`PoseSample.headPitch`: > 0 is chin down).
    public let pitch: Float?

    public init(t: TimeInterval, yaw: Float?, pitch: Float?) {
        self.t = t
        self.yaw = yaw
        self.pitch = pitch
    }
}

/// What one window of present frames said about where the head pointed. Shares are of the frames
/// in the window, to two decimals.
public struct HeadTurnSummary: Equatable, Sendable {
    public let turnedShare: Float
    public let turnedLeftShare: Float
    public let turnedRightShare: Float
    /// Turned stretches of `HeadTurnShare.lookAwayAfter` or more that ended in this window.
    public let lookAways: Int
    public let lookDownShare: Float
    /// Frames Dave was present for but with no head angles.
    public let headLostShare: Float
    /// The head's yaw from calibration (2026-12-07), degrees, + to the right: the window's median
    /// and the one furthest from straight ahead, to one decimal; nil with no angles. The 25-degree
    /// shares alone couldn't say how far Front Face's turns went.
    public var yawMedian: Float? = nil
    public var yawFurthest: Float? = nil

    public init(turnedShare: Float, turnedLeftShare: Float, turnedRightShare: Float, lookAways: Int,
                lookDownShare: Float, headLostShare: Float) {
        self.turnedShare = turnedShare
        self.turnedLeftShare = turnedLeftShare
        self.turnedRightShare = turnedRightShare
        self.lookAways = lookAways
        self.lookDownShare = lookDownShare
        self.headLostShare = headLostShare
    }
}

/// How much of the time the head is turned away from where it was calibrated, looking down, or
/// can't be read (2026-12-02). Dave keeps secondary content on a second screen to one side, so a
/// turn is split left and right; looking down (usually at the keyboard) is never a turn.
public struct HeadTurnShare {
    /// A head this far from the calibrated yaw is turned; this far chin-down is looking down.
    public static let degrees: Float = 25
    /// A gap this long (seconds) between frames ends a turned stretch: frames come about 10 a
    /// second, so a longer one means Dave wasn't being watched.
    public static let gapEndsStretch: TimeInterval = 1
    /// A turned stretch this long (seconds) is a look-away.
    public static let lookAwayAfter: TimeInterval = 3

    private let baselineYaw: Float
    private let baselinePitch: Float
    private var frames = 0, turnedLeft = 0, turnedRight = 0, down = 0, lost = 0, lookAways = 0
    private var yaws: [Float] = []
    /// The current turned stretch's first and last frame times, carried across windows.
    private var stretch: (start: TimeInterval, last: TimeInterval)?

    public init(baselineYaw: Float, baselinePitch: Float) {
        self.baselineYaw = baselineYaw
        self.baselinePitch = baselinePitch
    }

    /// Ends any turned stretch, counting it if it had lasted long enough. For frames that aren't
    /// present (away, calibrating, a reaction test): the head wasn't seen to stay turned.
    public mutating func breakStretch() {
        guard let s = stretch else { return }
        if s.last - s.start >= Self.lookAwayAfter { lookAways += 1 }
        stretch = nil
    }

    /// Feeds one present frame; turned stretches carry across windows.
    public mutating func add(_ frame: HeadTurnFrame) {
        // Time with no frames at all (away, locked, paused) isn't a turn that went on.
        if let s = stretch, frame.t - s.last > Self.gapEndsStretch { breakStretch() }
        frames += 1
        var turned = false
        if let yaw = frame.yaw {
            yaws.append(yaw - baselineYaw)
            if let pitch = frame.pitch, pitch - baselinePitch >= Self.degrees {
                down += 1
            } else if abs(yaw - baselineYaw) >= Self.degrees {
                turned = true
                if yaw > baselineYaw { turnedRight += 1 } else { turnedLeft += 1 }
            }
        } else {
            lost += 1
        }
        if turned {
            stretch = (stretch?.start ?? frame.t, frame.t)
        } else if let s = stretch {
            // Counted where it ends: here, in the window this frame belongs to.
            if s.last - s.start >= Self.lookAwayAfter { lookAways += 1 }
            stretch = nil
        }
    }

    /// Summarises the frames since the last call and starts a new window.
    public mutating func closeWindow() -> HeadTurnSummary? {
        defer { frames = 0; turnedLeft = 0; turnedRight = 0; down = 0; lost = 0; lookAways = 0; yaws = [] }
        guard frames > 0 else { return nil }
        func share(_ n: Int) -> Float { (Float(n) / Float(frames) * 100).rounded() / 100 }
        func tenth(_ x: Float) -> Float { (x * 10).rounded() / 10 }
        var summary = HeadTurnSummary(
            turnedShare: share(turnedLeft + turnedRight), turnedLeftShare: share(turnedLeft),
            turnedRightShare: share(turnedRight), lookAways: lookAways, lookDownShare: share(down),
            headLostShare: share(lost))
        if !yaws.isEmpty {
            let sorted = yaws.sorted(), mid = sorted.count / 2
            summary.yawMedian = tenth(sorted.count % 2 == 0 ? (sorted[mid - 1] + sorted[mid]) / 2 : sorted[mid])
            summary.yawFurthest = tenth(yaws.max { abs($0) < abs($1) } ?? 0)
        }
        return summary
    }
}
