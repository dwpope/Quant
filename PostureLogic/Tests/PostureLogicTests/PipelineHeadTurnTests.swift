import XCTest
import Combine
@testable import PostureLogic

/// The pipeline times a head held turned, from each frame's head yaw and forward creep, and the
/// nudge engine fires for it with good posture. On the since-boot frame clock, as on a device.
final class PipelineHeadTurnTests: XCTestCase {

    private let bootClockStart: TimeInterval = 670_636

    /// Upright, at the baseline, with the head turned `yaw` degrees.
    private func samples(yaw: Float, from start: TimeInterval, count: Int, step: TimeInterval) -> [PoseSample] {
        (0..<count).map { i in
            PoseSample(
                timestamp: start + Double(i) * step,
                depthMode: .twoDOnly,
                headPosition: SIMD3<Float>(0, 1.0, 0),
                shoulderMidpoint: SIMD3<Float>(0, 0, 0),
                leftShoulder: SIMD3<Float>(-0.5, 0, 0),
                rightShoulder: SIMD3<Float>(0.5, 0, 0),
                torsoAngle: 5,
                headForwardOffset: 0.01,
                shoulderTwist: 2,
                shoulderWidthRaw: 0.2,
                trackingQuality: .good,
                headYaw: yaw)
        }
    }

    private func emit(_ samples: [PoseSample], via provider: MockPoseProvider) {
        for sample in samples {
            provider.emit(frame: InputFrame(
                timestamp: sample.timestamp, pixelBuffer: nil, depthMap: nil,
                cameraIntrinsics: nil, precomputedSample: sample))
        }
    }

    private func shortHeadTurn() -> HeadTurnThresholds {
        var h = HeadTurnThresholds()
        h.durationBeforeNudge = 2
        return h
    }

    /// Collects every fire reason until `count` have arrived or the frames run out.
    private func fireReasons(of pipeline: Pipeline, from samples: [PoseSample],
                             via provider: MockPoseProvider) async -> [NudgeReason] {
        var reasons: [NudgeReason] = []
        let lastFrame = XCTestExpectation(description: "every frame processed")
        let lastTime = samples.last?.timestamp ?? 0
        let fires = pipeline.$nudgeDecision.sink { decision in
            if case .fire(let reason) = decision {
                reasons.append(reason)
                pipeline.recordNudgeFired()
            }
        }
        let frames = pipeline.$latestMetrics.sink { metrics in
            if let t = metrics?.timestamp, t >= lastTime { lastFrame.fulfill() }
        }
        emit(samples, via: provider)
        await fulfillment(of: [lastFrame], timeout: 5)
        fires.cancel()
        frames.cancel()
        return reasons
    }

    func test_aHeadHeldTurned_firesAHeadTurnNudge_withGoodPosture() async throws {
        let provider = MockPoseProvider()
        let pipeline = Pipeline(provider: provider, headTurnThresholds: shortHeadTurn())
        pipeline.baseline = GoldenRecordings.baselineForGoodPosture()
        try await provider.start()

        let reasons = await fireReasons(
            of: pipeline, from: samples(yaw: 70, from: bootClockStart, count: 10, step: 0.5), via: provider)

        XCTAssertEqual(reasons, [.headTurned])
        XCTAssertEqual(pipeline.postureState, .good, "it's not a slouch")
    }

    func test_lookingAtTheScreen_firesNothing() async throws {
        let provider = MockPoseProvider()
        let pipeline = Pipeline(provider: provider, headTurnThresholds: shortHeadTurn())
        pipeline.baseline = GoldenRecordings.baselineForGoodPosture()
        try await provider.start()

        let reasons = await fireReasons(
            of: pipeline, from: samples(yaw: 3, from: bootClockStart, count: 10, step: 0.5), via: provider)

        XCTAssertEqual(reasons, [])
    }

    /// The screens show the head turned only while it is (2026-12-08). The timer behind them
    /// keeps the episode through its grace, so a glance back doesn't restart the count.
    func test_lookingBack_hidesTheTurnAtOnce_butTheTimerKeepsTheEpisode() async throws {
        let provider = MockPoseProvider()
        let pipeline = Pipeline(provider: provider, headTurnThresholds: HeadTurnThresholds())
        pipeline.baseline = GoldenRecordings.baselineForGoodPosture()
        try await provider.start()

        emit(samples(yaw: 70, from: bootClockStart, count: 4, step: 0.5), via: provider)
        await pipeline.settled()
        let since = try XCTUnwrap(pipeline.headTurnedSince)
        XCTAssertEqual(pipeline.headTurnShownSince, since)

        emit(samples(yaw: 0, from: bootClockStart + 2, count: 3, step: 0.5), via: provider)
        await pipeline.settled()
        XCTAssertEqual(pipeline.headTurnedSince, since, "the timer runs on through the grace")
        XCTAssertNil(pipeline.headTurnShownSince, "the screen shows straight at once")

        emit(samples(yaw: 70, from: bootClockStart + 3.5, count: 2, step: 0.5), via: provider)
        await pipeline.settled()
        XCTAssertEqual(pipeline.headTurnShownSince, since, "turned again: the same count")
    }

    /// Without a calibration there's no forward creep to tell a swivel from a turned neck.
    func test_beforeCalibrating_aHeadTurnIsNotTimed() async throws {
        let provider = MockPoseProvider()
        let pipeline = Pipeline(provider: provider, headTurnThresholds: shortHeadTurn())
        try await provider.start()

        let reasons = await fireReasons(
            of: pipeline, from: samples(yaw: 70, from: bootClockStart, count: 10, step: 0.5), via: provider)

        XCTAssertEqual(reasons, [])
        XCTAssertNil(pipeline.headTurnedSince)
    }

    /// Facing the screen with the shoulders at `width` (the baseline's is 0.2), then turned `yaw`.
    private func frontThenTurned(yaw: Float, frontWidth: Float, turnedWidth: Float) -> [PoseSample] {
        func at(_ i: Int, yaw: Float, width: Float) -> PoseSample {
            PoseSample(timestamp: bootClockStart + Double(i) * 0.5, depthMode: .twoDOnly,
                       headPosition: SIMD3<Float>(0, 1.0, 0), shoulderMidpoint: SIMD3<Float>(0, 0, 0),
                       leftShoulder: SIMD3<Float>(-0.5, 0, 0), rightShoulder: SIMD3<Float>(0.5, 0, 0),
                       torsoAngle: 5, headForwardOffset: 0.01, shoulderTwist: 2, shoulderWidthRaw: width,
                       trackingQuality: .good, headYaw: yaw)
        }
        return (0..<8).map { at($0, yaw: 0, width: frontWidth) }
            + (8..<32).map { at($0, yaw: yaw, width: turnedWidth) }
    }

    /// Longer than the grace period, as on the phone (30 s against 5): the smoother takes a frame or
    /// two to show a swivel's narrowing, and those frames start a turn the grace period then ends.
    private func frontFace() -> HeadTurnThresholds {
        var h = HeadTurnThresholds.forCamera(faceTracking: true)
        h.durationBeforeNudge = 8
        return h
    }

    /// Dave's first Front Face test (2026-12-07): the shoulder reading had drifted narrower while he
    /// faced the screen, and his turns to the second screen were between 25 and 45 degrees.
    func test_frontFace_aTurnOf35_withShouldersDriftedNarrower_isATurnedNeck() async throws {
        let provider = MockPoseProvider()
        let pipeline = Pipeline(provider: provider, headTurnThresholds: frontFace())
        pipeline.baseline = GoldenRecordings.baselineForGoodPosture()
        try await provider.start()

        let reasons = await fireReasons(
            of: pipeline, from: frontThenTurned(yaw: 35, frontWidth: 0.191, turnedWidth: 0.191), via: provider)

        XCTAssertEqual(reasons, [.headTurned])
    }

    /// A swivel still narrows the shoulders as the head comes round, so it's still the chair.
    func test_frontFace_aSwivel_narrowsTheShoulders_andIsntNudged() async throws {
        let provider = MockPoseProvider()
        let pipeline = Pipeline(provider: provider, headTurnThresholds: frontFace())
        pipeline.baseline = GoldenRecordings.baselineForGoodPosture()
        try await provider.start()

        let reasons = await fireReasons(
            of: pipeline, from: frontThenTurned(yaw: 35, frontWidth: 0.2, turnedWidth: 0.188), via: provider)

        XCTAssertEqual(reasons, [])
    }

    /// Front (2D) keeps its line: its turns to the second screen read 60-78 degrees.
    func test_front2D_aTurnOf35_isNotTurned() async throws {
        let provider = MockPoseProvider()
        let pipeline = Pipeline(provider: provider, headTurnThresholds: shortHeadTurn())
        pipeline.baseline = GoldenRecordings.baselineForGoodPosture()
        try await provider.start()

        let reasons = await fireReasons(
            of: pipeline, from: frontThenTurned(yaw: 35, frontWidth: 0.2, turnedWidth: 0.2), via: provider)

        XCTAssertEqual(reasons, [])
    }

    func test_theLines_byCamera() {
        XCTAssertEqual(HeadTurnThresholds.forCamera(faceTracking: true).turnedDegrees, 30)
        XCTAssertEqual(HeadTurnThresholds.forCamera(faceTracking: false).turnedDegrees, 45)
        XCTAssertEqual(HeadTurnThresholds.forCamera(faceTracking: false), HeadTurnThresholds())
    }

    /// Set after init, as the app would, the limits reach both the tracker and the nudge engine.
    func test_headTurnLimitsSetAfterInit_apply() async throws {
        let provider = MockPoseProvider()
        let pipeline = Pipeline(provider: provider)   // default: 30 seconds
        pipeline.baseline = GoldenRecordings.baselineForGoodPosture()
        pipeline.headTurnThresholds = shortHeadTurn()
        try await provider.start()

        let reasons = await fireReasons(
            of: pipeline, from: samples(yaw: -70, from: bootClockStart, count: 10, step: 0.5), via: provider)

        XCTAssertEqual(reasons, [.headTurned])
    }
}
