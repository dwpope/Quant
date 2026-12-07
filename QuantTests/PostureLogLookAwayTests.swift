import XCTest
import PostureLogic
@testable import Quant

/// The posture log's looking-away fields on the metrics line (2026-12-02).
@MainActor
final class PostureLogLookAwayTests: XCTestCase {

    private let t0 = Date(timeIntervalSince1970: 1_800_000_000)

    private func metrics() -> RawMetrics {
        RawMetrics(timestamp: 0, forwardCreep: 0, headDrop: 0, shoulderRounding: 0, lateralLean: 0,
                   twist: 0, movementLevel: 0, headMovementPattern: .still)
    }

    private func feed(_ recorder: inout PostureLogRecorder, state: PostureState = .good,
                      yaw: Float? = 0, pitch: Float? = 0, tracked: Bool = true,
                      calibratedAt: Double = -600, at seconds: Double) -> [PostureLogEvent] {
        recorder.metricsEvents(
            state: state, metrics: metrics(),
            headTurn: tracked ? .init(yaw: yaw, pitch: pitch, baselineYaw: 0, baselinePitch: 0) : nil,
            baselineTakenAt: t0.addingTimeInterval(calibratedAt),
            headDropLine: 0.01875, forwardCreepLine: 0.06, now: t0.addingTimeInterval(seconds))
    }

    private func metricsLine(_ events: [PostureLogEvent]) throws -> PostureLogEvent {
        try XCTUnwrap(events.first { $0.kind == "metrics" })
    }

    func test_window_carriesTheSixFields() throws {
        var recorder = PostureLogRecorder()
        var out: [PostureLogEvent] = []
        for s in 0...10 {
            // 4 s turned right (a look-away), 2 s down, then facing the screen.
            let (yaw, pitch): (Float, Float) = s < 4 ? (40, 0) : s < 6 ? (0, 30) : (0, 0)
            out += feed(&recorder, yaw: yaw, pitch: pitch, at: Double(s))
        }
        out += feed(&recorder, at: 11)
        let line = try metricsLine(out)
        // 10 frames in the window: 0...9 (the 11th closes it). Turned 0..3, down 4..5.
        XCTAssertEqual(line.turnedShare, 0.4)
        XCTAssertEqual(line.turnedRightShare, 0.4)
        XCTAssertEqual(line.turnedLeftShare, 0)
        XCTAssertEqual(line.lookDownShare, 0.2)
        XCTAssertEqual(line.headLostShare, 0)
        XCTAssertEqual(line.lookAways, 1)
    }

    /// How far the head turned, not only whether past 25 degrees (2026-12-07).
    func test_window_carriesTheTurnAngle() throws {
        var recorder = PostureLogRecorder()
        var out: [PostureLogEvent] = []
        for s in 0...10 { out += feed(&recorder, yaw: s < 6 ? 34 : 2, at: Double(s)) }
        out += feed(&recorder, at: 11)
        let line = try metricsLine(out)
        XCTAssertEqual(line.headYawMedian, 34)
        XCTAssertEqual(line.headYawFurthest, 34)
    }

    func test_windowWithoutHeadAngles_isAllLost() throws {
        var recorder = PostureLogRecorder()
        var out: [PostureLogEvent] = []
        for s in 0...10 { out += feed(&recorder, yaw: nil, pitch: nil, at: Double(s)) }
        let line = try metricsLine(out)
        XCTAssertEqual(line.headLostShare, 1)
        XCTAssertEqual(line.turnedShare, 0)
    }

    func test_otherLines_haveNoLookAwayFields() throws {
        func json(_ e: PostureLogEvent) throws -> String {
            String(decoding: try JSONEncoder().encode(e), as: UTF8.self)
        }
        let fields = ["turnedShare", "turnedLeftShare", "turnedRightShare", "lookAways",
                      "lookDownShare", "headLostShare"]
        // Callers that don't pass head angles.
        var plain = PostureLogRecorder()
        var out: [PostureLogEvent] = []
        for s in 0...10 { out += feed(&plain, tracked: false, at: Double(s)) }
        let plainJSON = try json(try metricsLine(out))
        // Away and calibrating windows.
        for state in [PostureState.absent, .calibrating] {
            var r = PostureLogRecorder()
            var lines: [PostureLogEvent] = []
            for s in 0...10 { lines += feed(&r, state: state, yaw: 40, at: Double(s)) }
            let j = try json(try metricsLine(lines))
            for f in fields { XCTAssertFalse(j.contains(f), "\(state) \(f)") }
        }
        for f in fields { XCTAssertFalse(plainJSON.contains(f), f) }
        // A reaction test's window, and a "state" line.
        var r = PostureLogRecorder()
        var lines: [PostureLogEvent] = []
        for s in 0...10 {
            lines += s == 5
                ? r.testMetricsEvents(present: true, baselineTakenAt: t0, headDropLine: 0.01875,
                                      forwardCreepLine: 0.06, now: t0.addingTimeInterval(Double(s)))
                : feed(&r, yaw: 40, at: Double(s))
        }
        let testJSON = try json(try metricsLine(lines))
        XCTAssertTrue(testJSON.contains("\"test\""))
        for f in fields { XCTAssertFalse(testJSON.contains(f), f) }
        XCTAssertNil(PostureLogEvent(t: 0, kind: "state", value: "good").turnedShare)
    }

    func test_aNewCalibration_startsANewCount() throws {
        var recorder = PostureLogRecorder()
        var out: [PostureLogEvent] = []
        for s in 0...5 { out += feed(&recorder, yaw: 40, at: Double(s)) }
        // Recalibrated: the old turned frames don't count in the next window.
        for s in 6...17 { out += feed(&recorder, yaw: 0, calibratedAt: 5.5, at: Double(s)) }
        let lines = out.filter { $0.kind == "metrics" }
        XCTAssertEqual(lines.count, 1)
        XCTAssertEqual(lines[0].turnedShare, 0.0)
    }

    // MARK: - Which frames carry head angles (2026-12-02)

    private func sample(yaw: Float, pitch: Float = 0, orientation: SIMD4<Float>?) -> PoseSample {
        PoseSample(timestamp: 0, depthMode: .twoDOnly, headPosition: .zero, shoulderMidpoint: .zero,
                   leftShoulder: .zero, rightShoulder: .zero, torsoAngle: 0, headForwardOffset: 0,
                   shoulderTwist: 0, shoulderWidthRaw: 0.3, trackingQuality: .good,
                   headPitch: pitch, headYaw: yaw, headOrientation: orientation)
    }

    private let baseline = Baseline(timestamp: Date(timeIntervalSince1970: 1_799_999_000),
                                    shoulderMidpoint: .zero, headPosition: .zero, torsoAngle: 0,
                                    shoulderWidth: 0.3, depthAvailable: false, headYaw: 2, headPitch: 3)

    /// Front Face without a face (ARKit lost it): the 2D fallback angles aren't head angles, so the
    /// frame is lost, never turned.
    func test_frontFace_aFrameWithoutTheFace_isLostNotTurned() throws {
        let input = PostureLogRecorder.HeadTurnInput(
            sample: sample(yaw: 40, pitch: 30, orientation: nil), baseline: baseline, camera: .frontFace)
        XCTAssertNil(input.yaw)
        XCTAssertNil(input.pitch)
        var recorder = PostureLogRecorder()
        var out: [PostureLogEvent] = []
        for s in 0...10 {
            out += recorder.metricsEvents(
                state: .good, metrics: metrics(), headTurn: input,
                baselineTakenAt: t0.addingTimeInterval(-600),
                headDropLine: 0.01875, forwardCreepLine: 0.06, now: t0.addingTimeInterval(Double(s)))
        }
        let line = try metricsLine(out)
        XCTAssertEqual(line.headLostShare, 1)
        XCTAssertEqual(line.turnedShare, 0)
        XCTAssertEqual(line.lookDownShare, 0)
    }

    func test_frontFace_aFrameWithTheFace_keepsItsAngles() {
        let input = PostureLogRecorder.HeadTurnInput(
            sample: sample(yaw: 40, pitch: 30, orientation: SIMD4<Float>(0, 0, 0, 1)),
            baseline: baseline, camera: .frontFace)
        XCTAssertEqual(input, .init(yaw: 40, pitch: 30, baselineYaw: 2, baselinePitch: 3))
    }

    /// Front (2D) is as before: its angles always count (its lost share means "no sample").
    func test_front2D_keepsTheAnglesWithoutAnOrientation() {
        let input = PostureLogRecorder.HeadTurnInput(
            sample: sample(yaw: 40, pitch: 30, orientation: nil), baseline: baseline, camera: .front2D)
        XCTAssertEqual(input, .init(yaw: 40, pitch: 30, baselineYaw: 2, baselinePitch: 3))
        let none = PostureLogRecorder.HeadTurnInput(sample: nil, baseline: baseline, camera: .front2D)
        XCTAssertEqual(none, .init(yaw: nil, pitch: nil, baselineYaw: 2, baselinePitch: 3))
    }

    func test_aTurn_anAbsentStretch_andAReturnStillTurned_isNoLookAway() throws {
        var recorder = PostureLogRecorder()
        var out: [PostureLogEvent] = []
        // Turned 0...1 s, absent 2...8 s (frames keep arriving), turned again 9...10 s.
        for s in 0...1 { out += feed(&recorder, yaw: 40, at: Double(s)) }
        for s in 2...8 { out += feed(&recorder, state: .absent, yaw: 40, at: Double(s)) }
        for s in 9...10 { out += feed(&recorder, yaw: 40, at: Double(s)) }
        out += feed(&recorder, yaw: 0, at: 11)
        out += feed(&recorder, yaw: 0, at: 21)
        let lines = out.filter { $0.kind == "metrics" }
        XCTAssertEqual(lines.compactMap(\.lookAways).reduce(0, +), 0)
        XCTAssertFalse(lines.isEmpty)
    }
}

/// Each camera's head-turn line reaches the pipeline (2026-12-07).
@MainActor
final class HeadTurnLineByCameraTests: XCTestCase {
    func test_frontFace_hasItsOwnLine() {
        XCTAssertEqual(AppModel.headTurnThresholds(for: .frontFace).turnedDegrees, 30)
        XCTAssertEqual(AppModel.headTurnThresholds(for: .front2D).turnedDegrees, 45)
        XCTAssertEqual(AppModel.headTurnThresholds(for: .rearDepth).turnedDegrees, 45)
    }

    func test_thePipeline_startsWithTheCamerasLine() {
        let model = AppModel()
        XCTAssertEqual(model.pipeline.headTurnThresholds, AppModel.headTurnThresholds(for: model.cameraMode))
    }
}
