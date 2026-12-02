import XCTest
@testable import PostureLogic

/// When the phone is back on its stand after a reaction test (2026-12-02): still for 5 s running,
/// or given up on after 5 minutes.
final class StandReturnDetectorTests: XCTestCase {

    private let t0: TimeInterval = 1_791_640_000

    /// Samples at 10 Hz from `from` for `seconds`, returning each one's time and answer.
    @discardableResult
    private func feed(_ detector: inout StandReturnDetector, from: TimeInterval, for seconds: TimeInterval,
                      rotation: Double = 0.01, acceleration: Double = 0.005)
        -> [(t: TimeInterval, outcome: StandReturnDetector.Outcome)] {
        let samples = Int((seconds * 10).rounded())
        return (0..<samples).map { i in
            let t = from + Double(i) / 10
            return (t, detector.consider(rotation: rotation, acceleration: acceleration, at: t))
        }
    }

    func test_stillForFiveSeconds_isStill() {
        var detector = StandReturnDetector(startedAt: t0)
        let answers = feed(&detector, from: t0, for: 5)
        XCTAssertTrue(answers.allSatisfy { $0.outcome == .waiting }, "4.9 s still is not yet 5")
        XCTAssertEqual(detector.consider(rotation: 0.01, acceleration: 0.005, at: t0 + 5), .still)
    }

    func test_aJoltAtFourSeconds_restartsTheFive() {
        var detector = StandReturnDetector(startedAt: t0)
        feed(&detector, from: t0, for: 4)
        XCTAssertEqual(detector.consider(rotation: 0.3, acceleration: 0.005, at: t0 + 4), .waiting)
        let after = feed(&detector, from: t0 + 4.1, for: 5)
        XCTAssertTrue(after.allSatisfy { $0.outcome == .waiting }, "the 5 s run from 4.1 s")
        XCTAssertEqual(detector.consider(rotation: 0.01, acceleration: 0.005, at: t0 + 9.1), .still)
    }

    func test_aBumpInAcceleration_alsoRestartsTheFive() {
        var detector = StandReturnDetector(startedAt: t0)
        feed(&detector, from: t0, for: 4)
        XCTAssertEqual(detector.consider(rotation: 0.01, acceleration: 0.05, at: t0 + 4), .waiting)
        XCTAssertEqual(detector.consider(rotation: 0.01, acceleration: 0.005, at: t0 + 5), .waiting)
    }

    func test_theLines_areStrict() {
        var detector = StandReturnDetector(startedAt: t0)
        let atRotationLine = feed(&detector, from: t0, for: 10, rotation: 0.05)
        XCTAssertTrue(atRotationLine.allSatisfy { $0.outcome == .waiting }, "0.05 rad/s is not still")
        var other = StandReturnDetector(startedAt: t0)
        let atAccelerationLine = feed(&other, from: t0, for: 10, acceleration: 0.02)
        XCTAssertTrue(atAccelerationLine.allSatisfy { $0.outcome == .waiting }, "0.02 g is not still")
        var under = StandReturnDetector(startedAt: t0)
        feed(&under, from: t0, for: 5, rotation: 0.049, acceleration: 0.019)
        XCTAssertEqual(under.consider(rotation: 0.049, acceleration: 0.019, at: t0 + 5), .still)
    }

    func test_neverStill_givesUpAtFiveMinutes() {
        var detector = StandReturnDetector(startedAt: t0)
        let moving = feed(&detector, from: t0, for: 300, rotation: 0.4, acceleration: 0.1)
        XCTAssertTrue(moving.allSatisfy { $0.outcome == .waiting }, "299.9 s is still waiting")
        XCTAssertEqual(detector.consider(rotation: 0.4, acceleration: 0.1, at: t0 + 300), .gaveUp)
    }

    // MARK: Back on the stand, not just still (2026-12-02 fix wave)

    /// Upright on a stand, tilted back a little: gravity mostly down the screen.
    private let onTheStand = StandReturnDetector.Gravity(x: 0, y: -0.94, z: -0.34)

    /// `onTheStand` turned by `degrees` about the phone's x axis.
    private func tilted(_ degrees: Double) -> StandReturnDetector.Gravity {
        let a = degrees * .pi / 180
        let g = onTheStand
        return .init(x: g.x, y: g.y * cos(a) - g.z * sin(a), z: g.y * sin(a) + g.z * cos(a))
    }

    private func feedGravity(_ detector: inout StandReturnDetector, from: TimeInterval, for seconds: TimeInterval,
                             gravity: StandReturnDetector.Gravity) -> [StandReturnDetector.Outcome] {
        (0..<Int((seconds * 10).rounded())).map { i in
            detector.consider(rotation: 0.01, acceleration: 0.005, gravity: gravity, at: from + Double(i) / 10)
        }
    }

    func test_stillButFlatOnTheDesk_isNotBackOnTheStand() {
        var detector = StandReturnDetector(startedAt: t0, standGravity: onTheStand)
        let flat = StandReturnDetector.Gravity(x: 0, y: 0, z: -1)
        XCTAssertTrue(feedGravity(&detector, from: t0, for: 60, gravity: flat).allSatisfy { $0 == .waiting })
        // Put back: 5 s still at the stand's angle.
        XCTAssertTrue(feedGravity(&detector, from: t0 + 60, for: 5, gravity: tilted(8)).allSatisfy { $0 == .waiting })
        XCTAssertEqual(detector.consider(rotation: 0.01, acceleration: 0.005, gravity: tilted(8), at: t0 + 65), .still)
    }

    func test_moreThanTenDegreesFromTheStand_isNotTheStand() {
        var detector = StandReturnDetector(startedAt: t0, standGravity: onTheStand)
        XCTAssertTrue(feedGravity(&detector, from: t0, for: 30, gravity: tilted(12)).allSatisfy { $0 == .waiting })
        var near = StandReturnDetector(startedAt: t0, standGravity: onTheStand)
        feedGravity(&near, from: t0, for: 5, gravity: tilted(-9.5))
        XCTAssertEqual(near.consider(rotation: 0.01, acceleration: 0.005, gravity: tilted(-9.5), at: t0 + 5), .still)
    }

    func test_tippingAwayFromTheStand_restartsTheFive() {
        var detector = StandReturnDetector(startedAt: t0, standGravity: onTheStand)
        feedGravity(&detector, from: t0, for: 4, gravity: onTheStand)
        XCTAssertEqual(detector.consider(rotation: 0.01, acceleration: 0.005, gravity: tilted(30), at: t0 + 4), .waiting)
        XCTAssertTrue(feedGravity(&detector, from: t0 + 4.1, for: 5, gravity: onTheStand).allSatisfy { $0 == .waiting })
        XCTAssertEqual(detector.consider(rotation: 0.01, acceleration: 0.005, gravity: onTheStand, at: t0 + 9.1), .still)
    }

    func test_flatAllAlong_stillGivesUpAtFiveMinutes() {
        var detector = StandReturnDetector(startedAt: t0, standGravity: onTheStand)
        let flat = StandReturnDetector.Gravity(x: 0, y: 0, z: -1)
        feedGravity(&detector, from: t0, for: 300, gravity: flat)
        XCTAssertEqual(detector.consider(rotation: 0.01, acceleration: 0.005, gravity: flat, at: t0 + 300), .gaveUp)
    }

    /// No gravity noted at Start (no device motion): stillness alone, as before.
    func test_withoutTheStandsGravity_stillIsEnough() {
        var detector = StandReturnDetector(startedAt: t0)
        feedGravity(&detector, from: t0, for: 5, gravity: .init(x: 0, y: 0, z: -1))
        XCTAssertEqual(detector.consider(rotation: 0.01, acceleration: 0.005, gravity: .init(x: 0, y: 0, z: -1),
                                         at: t0 + 5), .still)
    }

    func test_theWaitsCanBeSet() {
        var detector = StandReturnDetector(stillFor: 2, giveUpAfter: 10, startedAt: t0)
        feed(&detector, from: t0, for: 2)
        XCTAssertEqual(detector.consider(rotation: 0.01, acceleration: 0.005, at: t0 + 2), .still)
        var impatient = StandReturnDetector(stillFor: 2, giveUpAfter: 10, startedAt: t0)
        XCTAssertEqual(impatient.consider(rotation: 1, acceleration: 1, at: t0 + 10), .gaveUp)
    }
}
