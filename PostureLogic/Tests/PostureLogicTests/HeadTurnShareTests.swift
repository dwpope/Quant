import XCTest
@testable import PostureLogic

/// How much of the time the head is turned away, looking down, or unreadable (2026-12-02).
final class HeadTurnShareTests: XCTestCase {

    private func frame(_ t: TimeInterval, yaw: Float?, pitch: Float? = 0) -> HeadTurnFrame {
        HeadTurnFrame(t: t, yaw: yaw, pitch: pitch)
    }

    /// Ten frames a second from `from` for `seconds`, all at the same angles.
    private func feed(_ s: inout HeadTurnShare, from: TimeInterval, seconds: Double,
                      yaw: Float?, pitch: Float? = 0) {
        for i in 0..<Int(seconds * 10) { s.add(frame(from + Double(i) / 10, yaw: yaw, pitch: pitch)) }
    }

    func test_aTurnOf25Degrees_isTurned_24IsNot() throws {
        var s = HeadTurnShare(baselineYaw: 10, baselinePitch: 0)
        s.add(frame(0, yaw: 35))     // 25 from the baseline
        s.add(frame(0.1, yaw: 34))   // 24
        let r = try XCTUnwrap(s.closeWindow())
        XCTAssertEqual(r.turnedShare, 0.5)
    }

    /// The angle itself, from calibration (2026-12-07): the typical one and the furthest, signed.
    func test_theWindow_saysHowFarTheHeadTurned() throws {
        var s = HeadTurnShare(baselineYaw: 10, baselinePitch: 0)
        for yaw: Float in [12, 40, 44, 46, -5] { s.add(frame(0, yaw: yaw)) }
        s.add(frame(0.5, yaw: nil))
        let r = try XCTUnwrap(s.closeWindow())
        XCTAssertEqual(r.yawMedian, 30)
        XCTAssertEqual(r.yawFurthest, 36)
        let next = try XCTUnwrap({ s.add(frame(1, yaw: nil)); return s.closeWindow() }())
        XCTAssertNil(next.yawMedian, "no angles, no numbers")
        XCTAssertNil(next.yawFurthest)
    }

    func test_theFurthest_keepsItsSign() throws {
        var s = HeadTurnShare(baselineYaw: 0, baselinePitch: 0)
        for yaw: Float in [10, -38, 20] { s.add(frame(0, yaw: yaw)) }
        XCTAssertEqual(try XCTUnwrap(s.closeWindow()).yawFurthest, -38)
    }

    func test_leftAndRight_splitBySign() throws {
        var s = HeadTurnShare(baselineYaw: 10, baselinePitch: 0)
        s.add(frame(0, yaw: 40))     // +30: right
        s.add(frame(0.1, yaw: -20))  // -30: left
        s.add(frame(0.2, yaw: -25))  // left
        s.add(frame(0.3, yaw: 10))
        let r = try XCTUnwrap(s.closeWindow())
        XCTAssertEqual(r.turnedShare, 0.75)
        XCTAssertEqual(r.turnedRightShare, 0.25)
        XCTAssertEqual(r.turnedLeftShare, 0.5)
    }

    func test_chinDown_isLookingDown_notTurned() throws {
        var s = HeadTurnShare(baselineYaw: 0, baselinePitch: 5)
        s.add(frame(0, yaw: 30, pitch: 30))   // 25 down from the baseline
        s.add(frame(0.1, yaw: 30, pitch: 29)) // 24: turned only
        let r = try XCTUnwrap(s.closeWindow())
        XCTAssertEqual(r.lookDownShare, 0.5)
        XCTAssertEqual(r.turnedShare, 0.5)
        XCTAssertEqual(r.turnedRightShare, 0.5)
    }

    func test_aThreeSecondTurn_isOneLookAway_countedWhereItEnds() throws {
        var s = HeadTurnShare(baselineYaw: 0, baselinePitch: 0)
        feed(&s, from: 0, seconds: 8, yaw: 0)
        feed(&s, from: 8, seconds: 2, yaw: 40)       // turns at 8 s
        let first = try XCTUnwrap(s.closeWindow())
        XCTAssertEqual(first.lookAways, 0)
        feed(&s, from: 10, seconds: 2, yaw: 40)      // 4 s turned in all
        feed(&s, from: 12, seconds: 1, yaw: 0)
        let second = try XCTUnwrap(s.closeWindow())
        XCTAssertEqual(second.lookAways, 1)
        feed(&s, from: 13, seconds: 1, yaw: 0)
        XCTAssertEqual(try XCTUnwrap(s.closeWindow()).lookAways, 0)
    }

    func test_aShortTurn_isNotALookAway() throws {
        var s = HeadTurnShare(baselineYaw: 0, baselinePitch: 0)
        feed(&s, from: 0, seconds: 2, yaw: 40)
        feed(&s, from: 2, seconds: 1, yaw: 0)
        XCTAssertEqual(try XCTUnwrap(s.closeWindow()).lookAways, 0)
    }

    func test_noHeadAngles_isLost() throws {
        var s = HeadTurnShare(baselineYaw: 0, baselinePitch: 0)
        s.add(frame(0, yaw: nil, pitch: nil))
        s.add(frame(0.1, yaw: 0))
        s.add(frame(0.2, yaw: 0))
        s.add(frame(0.3, yaw: 0))
        let r = try XCTUnwrap(s.closeWindow())
        XCTAssertEqual(r.headLostShare, 0.25)
        XCTAssertEqual(r.turnedShare, 0)
    }

    func test_noFrames_givesNil() {
        var s = HeadTurnShare(baselineYaw: 0, baselinePitch: 0)
        XCTAssertNil(s.closeWindow())
        s.add(frame(0, yaw: 0))
        XCTAssertNotNil(s.closeWindow())
        XCTAssertNil(s.closeWindow())
    }

    func test_sharesRoundToTwoDecimals() throws {
        var s = HeadTurnShare(baselineYaw: 0, baselinePitch: 0)
        s.add(frame(0, yaw: 40))
        s.add(frame(0.1, yaw: 0))
        s.add(frame(0.2, yaw: 0))
        XCTAssertEqual(try XCTUnwrap(s.closeWindow()).turnedShare, 0.33)
    }

    func test_baselinePitch_roundTrips_andAnOlderBaselineReadsZero() throws {
        let b = Baseline(timestamp: Date(timeIntervalSince1970: 0), shoulderMidpoint: .zero, headPosition: .zero,
                         torsoAngle: 0, shoulderWidth: 1, depthAvailable: false, headYaw: 3, headPitch: 7)
        XCTAssertEqual(try JSONDecoder().decode(Baseline.self, from: JSONEncoder().encode(b)).headPitch, 7)
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(b)) as? [String: Any])
        object["headPitch"] = nil
        let old = try JSONDecoder().decode(Baseline.self, from: JSONSerialization.data(withJSONObject: object))
        XCTAssertEqual(old.headPitch, 0)
    }

    func test_twoShortTurnsAcrossAGap_areNoLookAway() throws {
        var s = HeadTurnShare(baselineYaw: 0, baselinePitch: 0)
        feed(&s, from: 0, seconds: 1, yaw: 40)
        feed(&s, from: 306, seconds: 1, yaw: 40)   // back after 5 minutes away, still turned
        feed(&s, from: 307, seconds: 1, yaw: 0)
        XCTAssertEqual(try XCTUnwrap(s.closeWindow()).lookAways, 0)
    }

    func test_aFourSecondTurnFollowedByAGap_isOneLookAway() throws {
        var s = HeadTurnShare(baselineYaw: 0, baselinePitch: 0)
        feed(&s, from: 0, seconds: 4, yaw: 40)
        feed(&s, from: 300, seconds: 0.5, yaw: 0)
        XCTAssertEqual(try XCTUnwrap(s.closeWindow()).lookAways, 1)
    }

    func test_breakStretch_betweenTwoShortRuns_isNoLookAway() throws {
        var s = HeadTurnShare(baselineYaw: 0, baselinePitch: 0)
        feed(&s, from: 0, seconds: 2, yaw: 40)
        s.breakStretch()
        feed(&s, from: 2, seconds: 2, yaw: 40)
        feed(&s, from: 4, seconds: 1, yaw: 0)
        XCTAssertEqual(try XCTUnwrap(s.closeWindow()).lookAways, 0)
    }

    func test_breakStretch_afterALongTurn_countsIt() throws {
        var s = HeadTurnShare(baselineYaw: 0, baselinePitch: 0)
        feed(&s, from: 0, seconds: 4, yaw: 40)
        s.breakStretch()
        s.add(frame(5, yaw: 0))
        XCTAssertEqual(try XCTUnwrap(s.closeWindow()).lookAways, 1)
    }
}
