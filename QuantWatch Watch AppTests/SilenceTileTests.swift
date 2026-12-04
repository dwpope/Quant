import Foundation
import Testing
@testable import QuantWatch_Watch_App

/// The first screen's Silence tile (2026-12-04): for a meeting, one tap from a raised wrist.
struct SilenceTileTests {

    private let now = Date(timeIntervalSince1970: 1_796_380_000)

    @Test func notSilenced_itOffersTo() {
        #expect(NudgeSilence.tileTitle(until: nil, now: now) == "Silence")
        #expect(NudgeSilence.tileTitle(until: now.addingTimeInterval(-1), now: now) == "Silence")
    }

    @Test func silenced_itSaysWhenItEnds() {
        let until = now.addingTimeInterval(1800)
        #expect(NudgeSilence.tileTitle(until: until, now: now)
                == until.formatted(date: .omitted, time: .shortened))
    }
}
