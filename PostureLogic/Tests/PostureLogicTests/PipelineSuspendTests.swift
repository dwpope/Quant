import XCTest
import Combine
@testable import PostureLogic

/// A reaction test holds judging (2026-12-02): while `isSuspended`, frames are dropped before
/// judging, so nothing changes state, nudges, or counts towards the seat check.
final class PipelineSuspendTests: XCTestCase {

    private let start: TimeInterval = 1_791_640_000

    /// As `PipelineSeatChangeTests`: +0.024 neck reads as a head drop just past the line; `slouched`
    /// is a forward lean far past it.
    private func sample(at t: TimeInterval, neck: Float = 0, slouched: Bool = false) -> PoseSample {
        PoseSample(
            timestamp: t, depthMode: .twoDOnly,
            headPosition: SIMD3<Float>(0, 1.0, 0), shoulderMidpoint: SIMD3<Float>(0, 0, 0),
            leftShoulder: SIMD3<Float>(-0.5, 0, 0), rightShoulder: SIMD3<Float>(0.5, 0, 0),
            torsoAngle: 5, headForwardOffset: 0.01, shoulderTwist: 2,
            shoulderWidthRaw: slouched ? 0.24 : 0.2, trackingQuality: .good, headYaw: 0,
            neckHeight: neck)
    }

    @MainActor
    private func makePipeline(mode: SeatChangeMode = .logOnly) -> Pipeline {
        let pipeline = Pipeline(provider: MockPoseProvider())
        pipeline.baseline = GoldenRecordings.baselineForGoodPosture()
        pipeline.seatChangeMode = mode
        // Past the ten minutes after a calibration when near-misses don't count.
        pipeline.ingest(sample(at: start - 601), quality: .good, at: start - 601)
        return pipeline
    }

    @MainActor
    @discardableResult
    private func run(_ pipeline: Pipeline, from: TimeInterval, for seconds: TimeInterval,
                     neck: Float = 0, slouched: Bool = false) -> TimeInterval {
        let frames = Int((seconds * 10).rounded())
        for i in 0..<frames {
            let t = from + Double(i) / 10
            pipeline.ingest(sample(at: t, neck: neck, slouched: slouched), quality: .good, at: t)
        }
        return from + Double(frames) / 10
    }

    @MainActor
    @discardableResult
    private func nearMisses(_ pipeline: Pipeline, count: Int, from: TimeInterval) -> TimeInterval {
        var t = run(pipeline, from: from, for: 3)
        for _ in 0..<count {
            t = run(pipeline, from: t, for: 4, neck: 0.024)
            t = run(pipeline, from: t, for: 6)
        }
        return t
    }

    @MainActor
    func test_notSuspended_byDefault() {
        XCTAssertFalse(Pipeline(provider: MockPoseProvider()).isSuspended)
    }

    @MainActor
    func test_suspended_badFramesChangeNoStateAndNoNudge() {
        let pipeline = makePipeline()
        var t = run(pipeline, from: start, for: 3)
        XCTAssertEqual(pipeline.postureState, .good)
        let frameBefore = pipeline.latestFrame
        var decisions = 0
        var states = 0
        var bag = Set<AnyCancellable>()
        pipeline.$nudgeDecision.dropFirst().sink { _ in decisions += 1 }.store(in: &bag)
        pipeline.$postureState.dropFirst().sink { _ in states += 1 }.store(in: &bag)

        pipeline.isSuspended = true
        t = run(pipeline, from: t, for: 120, slouched: true)
        for i in 0..<30 { pipeline.ingest(nil, quality: .lost, at: t + Double(i) / 10) }

        XCTAssertEqual(pipeline.postureState, .good)
        XCTAssertEqual(decisions, 0, "no nudge decision while suspended")
        XCTAssertEqual(states, 0)
        XCTAssertEqual(pipeline.latestFrame, frameBefore, "no frame judged")
    }

    @MainActor
    func test_suspended_recordsNoSeatNearMiss() {
        let pipeline = makePipeline()
        pipeline.isSuspended = true
        var t = nearMisses(pipeline, count: 5, from: start)
        XCTAssertNil(pipeline.seatChangeSuggestion)
        pipeline.isSuspended = false
        // Four more within the five minutes: had the five above counted, this would be nine.
        t = nearMisses(pipeline, count: 4, from: t)
        XCTAssertNil(pipeline.seatChangeSuggestion, "the suspended near-misses weren't counted")
        // A fifth judged one is: the check carries on after the test.
        t = run(pipeline, from: t, for: 4, neck: 0.024)
        run(pipeline, from: t, for: 6)
        XCTAssertNotNil(pipeline.seatChangeSuggestion)
    }

    @MainActor
    func test_afterUnsuspending_judgingCarriesOn() {
        let pipeline = makePipeline()
        var t = run(pipeline, from: start, for: 3)
        pipeline.isSuspended = true
        t = run(pipeline, from: t, for: 200, slouched: true)
        XCTAssertEqual(pipeline.postureState, .good)
        pipeline.isSuspended = false
        var fired = false
        let limit = PostureThresholds().slouchDurationBeforeNudge + 120
        for i in 0..<Int(limit * 10) {
            let ft = t + Double(i) / 10
            pipeline.ingest(sample(at: ft, slouched: true), quality: .good, at: ft)
            if case .fire = pipeline.nudgeDecision { fired = true }
        }
        XCTAssertTrue(pipeline.postureState.isBad)
        XCTAssertTrue(fired, "a slouch after the test is nudged")
    }

    /// The app logs the test's stretch, and recalibrates on the samples: dropped frames are still
    /// announced, and the latest sample is still published.
    @MainActor
    func test_suspendedFrames_arePublished_andTheSampleKeptForCalibration() {
        let pipeline = makePipeline()
        var dropped: [Pipeline.DroppedFrame] = []
        var bag = Set<AnyCancellable>()
        pipeline.suspendedFramePublisher.sink { dropped.append($0) }.store(in: &bag)
        run(pipeline, from: start, for: 1)
        XCTAssertEqual(dropped, [], "nothing while judging")

        pipeline.isSuspended = true
        pipeline.ingest(sample(at: start + 2, neck: 0.01), quality: .good, at: start + 2)
        XCTAssertEqual(pipeline.latestSample?.timestamp, start + 2)
        pipeline.ingest(nil, quality: .lost, at: start + 2.1)
        pipeline.ingest(nil, quality: .degraded, at: start + 2.2)
        // Whether someone was in view, so the log can tell a walk away from the phone in a hand.
        XCTAssertEqual(dropped, [
            Pipeline.DroppedFrame(time: start + 2, personInView: true),
            Pipeline.DroppedFrame(time: start + 2.1, personInView: false),
            Pipeline.DroppedFrame(time: start + 2.2, personInView: true),
        ])
    }
}
