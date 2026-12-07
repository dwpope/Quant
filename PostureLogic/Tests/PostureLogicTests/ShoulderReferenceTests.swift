import XCTest
@testable import PostureLogic

/// The shoulders' forward creep just before a head turn (2026-12-07). In Dave's first Front Face
/// test the shoulder reading drifted 0.045 narrower in three minutes while he faced the main screen,
/// past the swivel cut, so held turns read as a turned chair.
final class ShoulderReferenceTests: XCTestCase {

    func test_beforeAnyFrame_theChangeIsSinceCalibration() {
        let r = ShoulderReference()
        XCTAssertEqual(r.change(-0.04), -0.04)
    }

    func test_facingTheFront_setsTheReference_asTheLastSecondsMedian() {
        var r = ShoulderReference()
        for (i, creep) in [-0.05, -0.04, -0.045, -0.042].enumerated() {
            r.add(creep: Float(creep), yawFromCalibration: 2, line: 30, at: Double(i))
        }
        XCTAssertEqual(r.change(-0.045), -0.045 - -0.0435, accuracy: 1e-6)
    }

    func test_onlyTheLastThreeSeconds_count() {
        var r = ShoulderReference()
        r.add(creep: 0, yawFromCalibration: 0, line: 30, at: 0)
        r.add(creep: -0.04, yawFromCalibration: 0, line: 30, at: 4)
        XCTAssertEqual(r.change(-0.04), 0, accuracy: 1e-6)
    }

    /// Turned frames don't move it, nor do frames on the way round: a swivel narrows the shoulders
    /// as the head comes round, and those frames would take the narrowing into the reference.
    func test_turnedOrTurningFrames_leaveItWhereItWas() {
        var r = ShoulderReference()
        r.add(creep: 0, yawFromCalibration: 0, line: 30, at: 0)
        r.add(creep: -0.03, yawFromCalibration: 16, line: 30, at: 0.5)
        r.add(creep: -0.06, yawFromCalibration: 35, line: 30, at: 1)
        XCTAssertEqual(r.change(-0.06), -0.06, accuracy: 1e-6)
    }

    func test_reset_forgetsIt() {
        var r = ShoulderReference()
        r.add(creep: -0.04, yawFromCalibration: 0, line: 30, at: 0)
        r.reset()
        XCTAssertEqual(r.change(-0.04), -0.04)
    }
}
