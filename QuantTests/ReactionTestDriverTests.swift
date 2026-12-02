import XCTest
@testable import Quant

/// The reaction test's screen takes only a touch on Start to start (2026-12-02 fix wave): any
/// touch used to, so a stray one began the test.
@MainActor
final class ReactionTestDriverTests: XCTestCase {

    private let start = CGRect(x: 100, y: 400, width: 160, height: 50)
    private var uptime: TimeInterval { ProcessInfo.processInfo.systemUptime }

    func test_aTouchOutsideStart_startsNothing() {
        let driver = ReactionTestDriver()
        var started = 0
        driver.onStart = { started += 1 }
        driver.startFrame = start
        driver.touch(atUptime: uptime, at: CGPoint(x: 20, y: 40))
        driver.touch(atUptime: uptime, at: CGPoint(x: 180, y: 460))
        XCTAssertEqual(driver.stage, .ready)
        XCTAssertEqual(started, 0)
        driver.touch(atUptime: uptime, at: CGPoint(x: 180, y: 425))
        XCTAssertEqual(driver.stage, .running)
        XCTAssertEqual(started, 1)
        driver.abort()
    }

    func test_beforeStartIsLaidOut_noTouchStarts() {
        let driver = ReactionTestDriver()
        driver.touch(atUptime: uptime, at: CGPoint(x: 180, y: 425))
        XCTAssertEqual(driver.stage, .ready)
    }

    /// Once running, a touch anywhere on the surface is a response.
    func test_whileRunning_aTouchAnywhereIsATap() {
        let driver = ReactionTestDriver()
        var summaries: [Any] = []
        driver.onFinish = { summaries.append($0) }
        driver.startFrame = start
        driver.touch(atUptime: uptime, at: CGPoint(x: 180, y: 425))
        driver.touch(atUptime: uptime + 0.5, at: CGPoint(x: 5, y: 5))
        XCTAssertEqual(driver.stage, .running)
        driver.abort()
        XCTAssertEqual(summaries.count, 1)
    }
}
