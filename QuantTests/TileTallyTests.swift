import Combine
import XCTest
import PostureLogic
@testable import Quant

/// The phone tells the Watch each tile tap is in the log, with today's count (2026-12-07): Dave
/// tapped Yawn and couldn't tell whether it was logged. The dictionaries are the golden copies the
/// Watch's `TileTallyTests` read.
@MainActor
final class TileTallyTests: XCTestCase {

    private let key = "com.quant.tileTally"
    private let noon = Calendar.current.date(bySettingHour: 12, minute: 0, second: 0, of: Date())!

    override func setUp() { UserDefaults.standard.removeObject(forKey: key) }
    override func tearDown() { UserDefaults.standard.removeObject(forKey: key) }

    // MARK: The tally

    func test_countsEachTile() {
        var tally = TileTally(day: TileTally.dayKey(for: noon))
        XCTAssertEqual(tally.record("yawning", at: noon, now: noon), 1)
        XCTAssertEqual(tally.record("yawning", at: noon, now: noon), 2)
        XCTAssertEqual(tally.record("craning", at: noon, now: noon), 1)
    }

    func test_aNewDay_startsFromNothing() {
        var tally = TileTally(day: "2026-12-06")
        tally.counts["yawning"] = 4
        XCTAssertEqual(tally.record("yawning", at: noon, now: noon), 1)
        XCTAssertEqual(tally.day, TileTally.dayKey(for: noon))
    }

    func test_aTapFromYesterday_arrivingToday_isntInTodaysCount() {
        var tally = TileTally(day: TileTally.dayKey(for: noon))
        XCTAssertEqual(tally.record("yawning", at: noon.addingTimeInterval(-86_400), now: noon), 0)
    }

    func test_dayKey() {
        var parts = DateComponents()
        (parts.year, parts.month, parts.day, parts.hour) = (2026, 3, 7, 23)
        XCTAssertEqual(TileTally.dayKey(for: Calendar.current.date(from: parts)!), "2026-03-07")
    }

    func test_theLunchMark_isTheEatingTile() {
        XCTAssertEqual(TileTally.key(forMark: "lunch"), "eating")
        XCTAssertEqual(TileTally.key(forMark: "eating"), "eating")
        XCTAssertEqual(TileTally.key(forMark: "yawning"), "yawning")
    }

    func test_loggedMessage_goldenCopy() {
        XCTAssertEqual(WatchConnectivityService.loggedMessage(
                           key: "yawning", at: Date(timeIntervalSince1970: 1_796_642_700.5), day: "2026-12-07", count: 2)
                       as NSDictionary,
                       ["type": "logged", "what": "yawning", "at": 1_796_642_700.5, "day": "2026-12-07",
                        "count": 2] as NSDictionary)
    }

    func test_theDefaultSend_goesThroughTheService() {
        let model = AppModel()
        let service = WatchConnectivityService()
        var sent: [[String: Any]] = []
        service.outgoingHook = { message in sent.append(message); return .message }
        model.sendsTileLogged(service, ["type": "logged"])
        XCTAssertEqual(sent as [NSDictionary], [["type": "logged"] as NSDictionary])
    }

    // MARK: The app

    private func model(_ sent: @escaping ([String: Any]) -> Void) -> AppModel {
        let model = AppModel()
        model.sendsTileLogged = { _, message in sent(message) }
        return model
    }

    func test_aMark_isConfirmed_afterItsLogged() {
        var sent: [[String: Any]] = []
        let model = model { sent.append($0) }
        let at = Date()
        model.watchService.markReceived.send(SessionMarkReport(what: "yawning", at: at))
        model.watchService.markReceived.send(SessionMarkReport(what: "yawning", at: at.addingTimeInterval(5)))
        XCTAssertEqual(sent.map { $0["what"] as? String }, ["yawning", "yawning"])
        XCTAssertEqual(sent.map { $0["count"] as? Int }, [1, 2])
        XCTAssertEqual(sent.first?["at"] as? Double, at.timeIntervalSince1970, "says which tap")
        XCTAssertEqual(sent.first?["day"] as? String, TileTally.dayKey(for: Date()))
    }

    func test_aRating_isConfirmed() {
        var sent: [[String: Any]] = []
        let model = model { sent.append($0) }
        model.receiveAlertnessRating(.init(rating: .fading, id: nil, at: Date()))
        XCTAssertEqual(sent.map { $0["what"] as? String }, ["fading"])
        XCTAssertEqual(sent.map { $0["count"] as? Int }, [1])
    }

    func test_theCount_survivesARelaunch() {
        var sent: [[String: Any]] = []
        let first = model { sent.append($0) }
        first.watchService.markReceived.send(SessionMarkReport(what: "craning", at: Date()))
        let relaunched = model { sent.append($0) }
        relaunched.watchService.markReceived.send(SessionMarkReport(what: "craning", at: Date()))
        XCTAssertEqual(sent.map { $0["count"] as? Int }, [1, 2])
    }
}
