import simd
import Foundation

public struct Baseline: Codable {
    public let timestamp: Date
    public let shoulderMidpoint: SIMD3<Float>
    public let headPosition: SIMD3<Float>
    public let torsoAngle: Float
    public let shoulderTwist: Float
    public let shoulderWidth: Float
    public let depthAvailable: Bool

    /// The calibrated neutral head-carriage height, averaged over the calibration
    /// window. Same ear-based, shoulder-normalized quantity as
    /// `PoseSample.neckHeight`; `RawMetrics.headDrop` is `baseline.neckHeight −
    /// sample.neckHeight`. On the device image y runs down, so neck height is negative and a head
    /// dropping towards the shoulders reads as NEGATIVE head-drop (see `PostureThresholds`). Default 0 keeps existing call sites and old
    /// serialized baselines valid (additive-default pattern, as with `shoulderTwist`).
    public let neckHeight: Float

    /// The head's yaw while calibrating, in camera degrees: where you look when working. Head
    /// turns are measured from it, since yaw is camera-absolute and the phone needn't sit straight
    /// in front (session 6, 2026-10-05: about 50° to one side). Default 0, an older baseline, is
    /// the old assumption: looking straight at the phone.
    public let headYaw: Float

    /// The head's pitch while calibrating, in degrees (`PoseSample.headPitch`, chin down > 0):
    /// the looking-down measure is taken from it (2026-12-02). Default 0, an older baseline, is
    /// the old assumption: a level head.
    public let headPitch: Float

    /// Which way round the camera's frames were while calibrating (2026-11-11). Positions and
    /// the shoulders' place in the frame differ with the phone on its side, so a baseline is only
    /// good for frames turned the same way. Default portrait: every older baseline was taken so.
    public let orientation: FrameOrientation

    /// This baseline, taken with the camera's frames turned `orientation`.
    public func oriented(_ orientation: FrameOrientation) -> Baseline {
        Baseline(timestamp: timestamp, shoulderMidpoint: shoulderMidpoint, headPosition: headPosition,
                 torsoAngle: torsoAngle, shoulderTwist: shoulderTwist, shoulderWidth: shoulderWidth,
                 depthAvailable: depthAvailable, neckHeight: neckHeight, headYaw: headYaw,
                 headPitch: headPitch, orientation: orientation)
    }

    public init(timestamp: Date, shoulderMidpoint: SIMD3<Float>, headPosition: SIMD3<Float>, torsoAngle: Float, shoulderTwist: Float = 0, shoulderWidth: Float, depthAvailable: Bool, neckHeight: Float = 0, headYaw: Float = 0, headPitch: Float = 0, orientation: FrameOrientation = .portrait) {
        self.timestamp = timestamp
        self.shoulderMidpoint = shoulderMidpoint
        self.headPosition = headPosition
        self.torsoAngle = torsoAngle
        self.shoulderTwist = shoulderTwist
        self.shoulderWidth = shoulderWidth
        self.depthAvailable = depthAvailable
        self.neckHeight = neckHeight
        self.headYaw = headYaw
        self.headPitch = headPitch
        self.orientation = orientation
    }

    public func isStale(after interval: TimeInterval = 3600) -> Bool {
        Date().timeIntervalSince(timestamp) > interval
    }

    // MARK: - Codable (back-compat for additive fields)
    //
    // Custom coder so a persisted baseline that predates an additive field still
    // decodes: the synthesized `decode` throws on a missing key even with a default
    // init value. `shoulderTwist`, `neckHeight`, `headYaw`, `headPitch` and `orientation` are the
    // additive-default fields, decoded with `decodeIfPresent` and falling back to their defaults.
    // Encoding stays complete.

    private enum CodingKeys: String, CodingKey {
        case timestamp, shoulderMidpoint, headPosition, torsoAngle, shoulderTwist,
             shoulderWidth, depthAvailable, neckHeight, headYaw, headPitch, orientation
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.timestamp = try container.decode(Date.self, forKey: .timestamp)
        self.shoulderMidpoint = try container.decode(SIMD3<Float>.self, forKey: .shoulderMidpoint)
        self.headPosition = try container.decode(SIMD3<Float>.self, forKey: .headPosition)
        self.torsoAngle = try container.decode(Float.self, forKey: .torsoAngle)
        self.shoulderTwist = try container.decodeIfPresent(Float.self, forKey: .shoulderTwist) ?? 0
        self.shoulderWidth = try container.decode(Float.self, forKey: .shoulderWidth)
        self.depthAvailable = try container.decode(Bool.self, forKey: .depthAvailable)
        self.neckHeight = try container.decodeIfPresent(Float.self, forKey: .neckHeight) ?? 0
        self.headYaw = try container.decodeIfPresent(Float.self, forKey: .headYaw) ?? 0
        self.headPitch = try container.decodeIfPresent(Float.self, forKey: .headPitch) ?? 0
        // One this version doesn't know (saved by a later one) reads as upright rather than
        // failing the whole baseline, and the Jev record or recording around it.
        self.orientation = (try? container.decodeIfPresent(FrameOrientation.self, forKey: .orientation)) ?? .portrait
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(timestamp, forKey: .timestamp)
        try container.encode(shoulderMidpoint, forKey: .shoulderMidpoint)
        try container.encode(headPosition, forKey: .headPosition)
        try container.encode(torsoAngle, forKey: .torsoAngle)
        try container.encode(shoulderTwist, forKey: .shoulderTwist)
        try container.encode(shoulderWidth, forKey: .shoulderWidth)
        try container.encode(depthAvailable, forKey: .depthAvailable)
        try container.encode(neckHeight, forKey: .neckHeight)
        try container.encode(headYaw, forKey: .headYaw)
        try container.encode(headPitch, forKey: .headPitch)
        try container.encode(orientation, forKey: .orientation)
    }
}
