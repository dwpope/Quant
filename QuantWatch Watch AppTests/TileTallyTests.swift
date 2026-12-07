import Foundation
import Testing
@testable import QuantWatch_Watch_App

/// Whether a tile's tap is in the phone's log, and today's count (2026-12-07): Dave tapped Yawn and
/// couldn't tell whether it was logged. The phone's `TileTallyTests` hold the golden copy.
struct TileTallyTests {

    private let tap = Date(timeIntervalSince1970: 1_796_642_700.5)

    private func logged(_ key: String = "yawning", at: Date, count: Int, day: String? = nil) -> [String: Any] {
        ["type": "logged", "what": key, "at": at.timeIntervalSince1970,
         "day": day ?? TileTally.dayKey(for: at), "count": count]
    }

    @Test func aTap_isSending_thenWaiting_untilThePhoneSaysItsLogged() {
        var tally = TileTally()
        tally.sent("yawning", at: tap)
        #expect(tally.look("yawning", now: tap.addingTimeInterval(1)) == .sending)
        #expect(tally.look("yawning", now: tap.addingTimeInterval(4)) == .waiting)
        let read = tally.logged(from: logged(at: tap, count: 1), now: tap.addingTimeInterval(5))
        #expect(read)
        #expect(tally.look("yawning", now: tap.addingTimeInterval(5.5)) == .logged)
        #expect(tally.look("yawning", now: tap.addingTimeInterval(7)) == .plain)
        #expect(tally.look("craning", now: tap.addingTimeInterval(1)) == .plain)
    }

    @Test func theCount_isThePhones_forToday() {
        var tally = TileTally()
        _ = tally.logged(from: logged(at: tap, count: 3), now: tap)
        #expect(tally.count("yawning", now: tap) == 3)
        #expect(tally.count("craning", now: tap) == nil)
        #expect(tally.count("yawning", now: tap.addingTimeInterval(86_400)) == nil, "yesterday's isn't today's")
    }

    @Test func aNewDaysCount_clearsYesterdays() {
        var tally = TileTally()
        _ = tally.logged(from: logged("craning", at: tap, count: 5), now: tap)
        let tomorrow = tap.addingTimeInterval(86_400)
        _ = tally.logged(from: logged(at: tomorrow, count: 1), now: tomorrow)
        #expect(tally.count("craning", now: tomorrow) == nil)
        #expect(tally.count("yawning", now: tomorrow) == 1)
    }

    @Test func twoTaps_stayWaiting_untilBothAreLogged() {
        var tally = TileTally()
        tally.sent("yawning", at: tap)
        tally.sent("yawning", at: tap.addingTimeInterval(2))
        _ = tally.logged(from: logged(at: tap, count: 1), now: tap.addingTimeInterval(3))
        #expect(tally.look("yawning", now: tap.addingTimeInterval(4)) == .sending)
        _ = tally.logged(from: logged(at: tap.addingTimeInterval(2), count: 2), now: tap.addingTimeInterval(5))
        #expect(tally.look("yawning", now: tap.addingTimeInterval(5.5)) == .logged)
    }

    @Test func otherMessages_areNotRead() {
        var tally = TileTally()
        let mark = tally.logged(from: ["type": "mark", "what": "yawning"], now: tap)
        let partial = tally.logged(from: ["type": "logged", "what": "yawning", "at": 1.0], now: tap)
        #expect(!mark && !partial)
    }

    @Test func dayKey_matchesThePhones() {
        var parts = DateComponents()
        (parts.year, parts.month, parts.day, parts.hour) = (2026, 3, 7, 23)
        #expect(TileTally.dayKey(for: Calendar.current.date(from: parts)!) == "2026-03-07")
    }

    /// Each tile says which tally it is: the rating's name, the mark's, and "eating".
    @MainActor @Test func theTiles_tallyWhatTheySend() {
        let watch = WatchSessionDelegate(activatesSession: false)
        watch.sendMark(.yawning, at: tap)
        _ = watch.rateFromTiles(.fading, at: tap)
        watch.tapEating(at: tap)
        for key in ["yawning", "fading", "eating"] {
            #expect(watch.tally.look(key, now: tap.addingTimeInterval(1)) == .sending, "\(key)")
        }
    }
}
