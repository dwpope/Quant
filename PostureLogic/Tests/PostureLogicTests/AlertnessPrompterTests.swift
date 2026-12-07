import XCTest
@testable import PostureLogic

/// When the app asks how alert Dave is: the sign lines, the random draw, and the limits.
final class AlertnessPrompterTests: XCTestCase {

    /// A fixed zone so the day boundaries in these tests are the same on every machine.
    private var utc: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }
    private let day0: TimeInterval = 1_767_225_600   // 2026-01-01 00:00 UTC
    private var draws: [Double] = []

    private func makePrompter(testsPerDay: Int = 4) -> AlertnessPrompter {
        AlertnessPrompter(testsPerDay: testsPerDay, calendar: utc,
                          random: { [unowned self] in self.draws.isEmpty ? 0.999 : self.draws.removeFirst() })
    }

    /// A prompter whose session started at `day0 + 10 h`.
    private func started(testsPerDay: Int = 4) -> (AlertnessPrompter, TimeInterval) {
        var p = makePrompter(testsPerDay: testsPerDay)
        let t0 = day0 + 36_000
        p.sessionStarted(at: t0)
        return (p, t0)
    }

    private var blinkCarry = 0.0

    /// One window every 10 s over `seconds`. `longBlinksPerMinute` is spread over the windows.
    @discardableResult
    private func feed(_ p: inout AlertnessPrompter, from start: TimeInterval, for seconds: TimeInterval,
                      slouched: Float = 0, longBlinksPerMinute: Double? = nil, yawns: Int? = nil,
                      turned: Float? = nil, lookDown: Float? = nil,
                      sinceBreak: Float = 10, present: Bool = true) -> [AlertnessPrompt] {
        var out: [AlertnessPrompt] = []
        var t = start
        while t < start + seconds {
            var blinks: Int?
            if let rate = longBlinksPerMinute {
                blinkCarry += rate / 6
                blinks = Int(blinkCarry)
                blinkCarry -= Double(blinks!)
            }
            let w = AlertnessWindow(t: t, present: present, slouchedShare: slouched, longBlinks: blinks,
                                    yawns: yawns, sinceBreakMinutes: sinceBreak,
                                    turnedShare: turned, lookDownShare: lookDown)
            if let prompt = p.consider(w) { out.append(prompt) }
            t += 10
        }
        return out
    }

    private func summary(_ prompts: [AlertnessPrompt]) -> [String] {
        prompts.map { "\($0.sign?.rawValue ?? "random") would:\($0.would) test:\($0.withTest)" }
    }

    // MARK: Signs

    func test_nothingInTheFirstFifteenMinutes() {
        var (p, t0) = started()
        draws = []
        XCTAssertEqual(feed(&p, from: t0, for: 14 * 60, slouched: 0.9), [])
    }

    func test_slouchDoublingPrompts() {
        var (p, t0) = started()
        feed(&p, from: t0, for: 20 * 60, slouched: 0.10)
        let prompts = feed(&p, from: t0 + 1200, for: 300, slouched: 0.30)
        XCTAssertEqual(summary(prompts), ["slouch would:false test:false"])
    }

    func test_slouchDoubledButUnderTheFloor_isSilent() {
        var (p, t0) = started()
        feed(&p, from: t0, for: 20 * 60, slouched: 0.05)
        XCTAssertEqual(feed(&p, from: t0 + 1200, for: 300, slouched: 0.15), [])
    }

    func test_oneAndAHalfTimes_isAWouldPrompt() {
        var (p, t0) = started()
        feed(&p, from: t0, for: 20 * 60, slouched: 0.20)
        let prompts = feed(&p, from: t0 + 1200, for: 300, slouched: 0.32)
        XCTAssertEqual(summary(prompts), ["slouch would:true test:false"])
    }

    func test_afterFortyFiveMinutes_oneAndAHalfTimesPrompts() {
        var (p, t0) = started()
        feed(&p, from: t0, for: 20 * 60, slouched: 0.20, sinceBreak: 50)
        let prompts = feed(&p, from: t0 + 1200, for: 300, slouched: 0.32, sinceBreak: 50)
        // The gentler 1.25x line is crossed first and is only logged.
        XCTAssertEqual(summary(prompts), ["slouch would:true test:false", "slouch would:false test:false"])
        XCTAssertLessThan(prompts[0].id, prompts[1].id)
    }

    func test_turnedShareDoubling_promptsLookAway() {
        var (p, t0) = started()
        feed(&p, from: t0, for: 20 * 60, turned: 0.10)
        let prompts = feed(&p, from: t0 + 1200, for: 300, turned: 0.30)
        XCTAssertEqual(summary(prompts), ["lookAway would:false test:false"])
        XCTAssertEqual(prompts.first?.evidence?.ratio, 2)
        XCTAssertEqual(prompts.first?.evidence?.level ?? 0, 0.10, accuracy: 0.001)
    }

    func test_turnedShareDoubledUnderTheFloor_isSilent() {
        var (p, t0) = started()
        feed(&p, from: t0, for: 20 * 60, turned: 0.05)
        XCTAssertEqual(feed(&p, from: t0 + 1200, for: 300, turned: 0.15), [])
    }

    func test_noTurnedShare_neverLooksAway() {
        var (p, t0) = started()
        feed(&p, from: t0, for: 20 * 60)
        XCTAssertEqual(feed(&p, from: t0 + 1200, for: 600), [])
    }

    func test_lookAway_oneAndAHalfTimes_isAWouldPrompt_andAfterABreakless45_prompts() {
        var (p, t0) = started()
        feed(&p, from: t0, for: 20 * 60, turned: 0.20)
        let would = feed(&p, from: t0 + 1200, for: 300, turned: 0.32)
        XCTAssertEqual(summary(would), ["lookAway would:true test:false"])
        var (q, u0) = started()
        feed(&q, from: u0, for: 20 * 60, turned: 0.20, sinceBreak: 50)
        let long = feed(&q, from: u0 + 1200, for: 300, turned: 0.32, sinceBreak: 50)
        XCTAssertEqual(summary(long), ["lookAway would:true test:false", "lookAway would:false test:false"])
    }

    /// A second screen (2026-12-07): a window with the head turned for half of it or more is the
    /// head-turn nudge's business, so it's left out of the look-away sign. Glances still count.
    func test_headHeldTurned_isLeftOutOfLookAway() {
        var (p, t0) = started()
        feed(&p, from: t0, for: 20 * 60, turned: 0.05)
        XCTAssertEqual(feed(&p, from: t0 + 1200, for: 300, turned: 0.5), [])
        var (q, u0) = started()
        feed(&q, from: u0, for: 20 * 60, turned: 0.05)
        XCTAssertEqual(summary(feed(&q, from: u0 + 1200, for: 300, turned: 0.45)),
                       ["lookAway would:false test:false"])
    }

    func test_headHeldTurned_leftOutOfTheLevelToo() {
        var (p, t0) = started()
        // Five minutes at the second screen, then fifteen of glances at 0.1: the level is 0.1,
        // not raised by the held turn, so glances at 0.25 still double it.
        feed(&p, from: t0, for: 5 * 60, turned: 1)
        feed(&p, from: t0 + 300, for: 15 * 60, turned: 0.10)
        XCTAssertEqual(summary(feed(&p, from: t0 + 1200, for: 300, turned: 0.25)),
                       ["lookAway would:false test:false"])
    }

    func test_lookedDownWindows_areLeftOutOfTheEyeSigns() {
        var (p, t0) = started()
        feed(&p, from: t0, for: 20 * 60, longBlinksPerMinute: 0.2, lookDown: 0)
        // Long blinks rise only while looking down (a phone, a keyboard): no sign, would or real.
        XCTAssertEqual(feed(&p, from: t0 + 1200, for: 300, longBlinksPerMinute: 1.5, lookDown: 0.6), [])
        var (q, u0) = started()
        feed(&q, from: u0, for: 20 * 60, yawns: 0, lookDown: 0)
        XCTAssertEqual(feed(&q, from: u0 + 1200, for: 600, yawns: 1, lookDown: 0.6), [])
    }

    func test_lookedDownWindows_leftOutOfTheLevelToo() {
        var (p, t0) = started()
        // Looked-down time had many blinks; level comes from the upright windows only (0.2/min).
        feed(&p, from: t0, for: 10 * 60, longBlinksPerMinute: 3, lookDown: 0.9)
        feed(&p, from: t0 + 600, for: 10 * 60, longBlinksPerMinute: 0.2, lookDown: 0.1)
        let prompts = feed(&p, from: t0 + 1200, for: 300, longBlinksPerMinute: 1.2, lookDown: 0.1)
        XCTAssertEqual(summary(prompts.filter { !$0.would }), ["longBlinks would:false test:false"])
    }

    func test_longBlinksNeedOneAMinute() {
        var (p, t0) = started()
        feed(&p, from: t0, for: 20 * 60, longBlinksPerMinute: 0.2)
        XCTAssertEqual(feed(&p, from: t0 + 1200, for: 180, longBlinksPerMinute: 0.6), [])
        let prompts = feed(&p, from: t0 + 1380, for: 300, longBlinksPerMinute: 1.2)
        XCTAssertEqual(summary(prompts.filter { !$0.would }), ["longBlinks would:false test:false"])
    }

    func test_untrackedFaceWindows_areLeftOut() {
        var (p, t0) = started()
        feed(&p, from: t0, for: 20 * 60, longBlinksPerMinute: 0.2)
        // Half the windows have no face: the other half still read 1.2/min, not 0.6/min.
        var prompts: [AlertnessPrompt] = []
        var t = t0 + 1200
        while t < t0 + 1500 {
            prompts += feed(&p, from: t, for: 10, longBlinksPerMinute: 1.2)
            let w = AlertnessWindow(t: t + 10, present: true, slouchedShare: 0, longBlinks: nil,
                                    yawns: nil, sinceBreakMinutes: 10)
            if let x = p.consider(w) { prompts.append(x) }
            t += 20
        }
        XCTAssertEqual(summary(prompts.filter { !$0.would }), ["longBlinks would:false test:false"])
        // And windows with no face at all are neither level nor rise.
        var (q, u0) = started()
        feed(&q, from: u0, for: 20 * 60, longBlinksPerMinute: 0.2)
        XCTAssertEqual(feed(&q, from: u0 + 1200, for: 600), [])
    }

    func test_twoYawnsInTenMinutes_prompt() {
        var (p, t0) = started()
        feed(&p, from: t0, for: 20 * 60, yawns: 0)
        XCTAssertEqual(feed(&p, from: t0 + 1200, for: 100, yawns: 0), [])
        let first = feed(&p, from: t0 + 1300, for: 10, yawns: 1)
        XCTAssertEqual(first, [])
        let second = feed(&p, from: t0 + 1310, for: 10, yawns: 1)
        XCTAssertEqual(summary(second), ["yawns would:false test:false"])
    }

    func test_oneYawnIsNotEnough() {
        var (p, t0) = started()
        feed(&p, from: t0, for: 20 * 60, yawns: 0)
        XCTAssertEqual(feed(&p, from: t0 + 1200, for: 10, yawns: 1), [])
        XCTAssertEqual(feed(&p, from: t0 + 1210, for: 1200, yawns: 0), [])
    }

    // MARK: Absence

    func test_absentWindows_neverPrompt_andFiveMinutesAfterReturn() {
        var (p, t0) = started()
        feed(&p, from: t0, for: 20 * 60, slouched: 0.10)
        XCTAssertEqual(feed(&p, from: t0 + 1200, for: 120, slouched: 0.9, present: false), [])
        // Back, slouching: nothing for 5 minutes from the first present window.
        let back = t0 + 1320
        XCTAssertEqual(feed(&p, from: back, for: 299, slouched: 0.9), [])
        let prompts = feed(&p, from: back + 300, for: 10, slouched: 0.9)
        XCTAssertEqual(summary(prompts), ["slouch would:false test:false"])
    }

    // MARK: Limits

    func test_thirtyMinutesBetweenPrompts() {
        var (p, t0) = started()
        let prompts = feed(&p, from: t0, for: 3 * 3600, yawns: 1).filter { !$0.would }
        XCTAssertEqual(prompts.count, 3)
        XCTAssertEqual(prompts[0].id, t0 + 900)
        XCTAssertEqual(prompts[1].id - prompts[0].id, 1800)
        XCTAssertEqual(prompts[2].id - prompts[1].id, 1800)
    }

    func test_aSilencedPrompt_isGivenBack_toItsOwnBudget() {
        var p = AlertnessPrompter()
        p.memory = .init(signToday: 2, randomToday: 1)
        p.silenced(AlertnessPrompt(id: 1, sign: .slouch, withTest: false, would: false))
        XCTAssertEqual(p.memory, .init(signToday: 1, randomToday: 1))
        p.silenced(AlertnessPrompt(id: 2, sign: nil, withTest: true, would: false))
        XCTAssertEqual(p.memory, .init(signToday: 1, randomToday: 0))
        p.silenced(AlertnessPrompt(id: 3, sign: .slouch, withTest: false, would: true))
        XCTAssertEqual(p.memory, .init(signToday: 1, randomToday: 0), "a would-prompt used none")
    }

    func test_threeSignLedAndThreeRandomADay() {
        var (p, t0) = started()
        let signs = feed(&p, from: t0, for: 5 * 3600, yawns: 1).filter { !$0.would }
        XCTAssertEqual(signs.count, 3, "the 4th sign-led prompt is held back")
        XCTAssertTrue(signs.allSatisfy { $0.sign == .yawns })
        // A draw that always hits, same day: three random prompts and no more.
        var q = AlertnessPrompter(testsPerDay: 4, calendar: utc, random: { 0.001 })
        q.sessionStarted(at: t0)
        let randoms = feed(&q, from: t0, for: 8 * 3600)
        XCTAssertEqual(randoms.count, 3)
        XCTAssertTrue(randoms.allSatisfy { $0.sign == nil && !$0.would })
    }

    func test_signsAndRandomsDontShareABudget() {
        // Three sign-led used up (at 15, 45 and 75 minutes), then a random draw still gets through
        // once the gap has passed, though the yawns still stand.
        var (p, t0) = started()
        let signs = feed(&p, from: t0, for: 4510, yawns: 1).filter { !$0.would }
        XCTAssertEqual(signs.map(\.id), [t0 + 900, t0 + 2700, t0 + 4500])
        draws = [0.001, 0.999]
        let next = feed(&p, from: t0 + 4510, for: 10, yawns: 1)
        XCTAssertEqual(next.filter { !$0.would }, [], "within 30 min of the third")
        feed(&p, from: t0 + 4520, for: 1780, yawns: 1)
        draws = [0.001, 0.999]
        let later = feed(&p, from: t0 + 6300, for: 10, yawns: 1)
        XCTAssertEqual(summary(later), ["random would:false test:false"])
    }

    func test_midnightStartsAFreshBudget_butKeepsTheGap() {
        var p = makePrompter()
        let t0 = day0 + 22 * 3600 + 40 * 60            // 22:40
        p.sessionStarted(at: t0)
        let before = feed(&p, from: t0, for: 80 * 60, yawns: 1).filter { !$0.would }   // to 00:00
        XCTAssertEqual(before.map(\.id), [t0 + 900, t0 + 2700, t0 + 4500])   // 22:55, 23:25, 23:55
        let midnight = day0 + 86_400
        XCTAssertEqual(feed(&p, from: midnight, for: 25 * 60, yawns: 1).filter { !$0.would }, [],
                       "the gap still holds")
        let after = feed(&p, from: midnight + 25 * 60, for: 10, yawns: 1)
        XCTAssertEqual(after.map(\.id), [midnight + 1500], "a fourth would have been held back yesterday")
    }

    // MARK: Random prompts

    func test_randomPromptAtOneIn720() {
        var (p, t0) = started()
        feed(&p, from: t0, for: 890)
        draws = [0.002]
        XCTAssertEqual(feed(&p, from: t0 + 890, for: 10), [])
        draws = [0.002]
        XCTAssertEqual(feed(&p, from: t0 + 900, for: 10), [])
        draws = [0.001, 0.999]
        let prompts = feed(&p, from: t0 + 910, for: 10)
        XCTAssertEqual(summary(prompts), ["random would:false test:false"])
    }

    func test_aSignBeatsARandomDraw() {
        var (p, t0) = started()
        feed(&p, from: t0, for: 900, yawns: 1)
        draws = [0.001, 0.001]
        let prompts = feed(&p, from: t0 + 900, for: 10, yawns: 1)
        XCTAssertEqual(prompts.first?.sign, .yawns)
    }

    func test_aPromptCarriesATest_twoTimesInThree_whileTestsRemain() {
        var (p, t0) = started()
        feed(&p, from: t0, for: 900)
        draws = [0.001, 0.66]
        XCTAssertEqual(summary(feed(&p, from: t0 + 900, for: 10)), ["random would:false test:true"])
        feed(&p, from: t0 + 910, for: 1790)
        draws = [0.001, 0.67]
        XCTAssertEqual(summary(feed(&p, from: t0 + 2700, for: 10)), ["random would:false test:false"])
    }

    func test_noTestOnceTodaysTestsAreUsed() {
        var (p, t0) = started()
        for i in 0..<4 { p.testRan(at: t0 - 3600 + Double(i) * 100, complete: true) }
        feed(&p, from: t0, for: 900)
        draws = [0.001, 0.0]
        XCTAssertEqual(summary(feed(&p, from: t0 + 900, for: 10)), ["random would:false test:false"])
    }

    func test_testsPerDaySettingIsHonoured() {
        var (p, t0) = started(testsPerDay: 3)
        for i in 0..<3 { p.testRan(at: t0 - 3600 + Double(i) * 100, complete: true) }
        feed(&p, from: t0, for: 900)
        draws = [0.001, 0.0]
        XCTAssertEqual(summary(feed(&p, from: t0 + 900, for: 10)), ["random would:false test:false"])
    }

    func test_incompleteTests_dontCount() {
        var (p, t0) = started()
        for i in 0..<4 { p.testRan(at: t0 - 3600 + Double(i) * 100, complete: false) }
        feed(&p, from: t0, for: 900)
        draws = [0.001, 0.0]
        XCTAssertEqual(summary(feed(&p, from: t0 + 900, for: 10)), ["random would:false test:true"])
    }

    func test_afterFourteenSessionDays_twoTestsAWeek() {
        let (_, t0) = started()
        let days = Set((1...14).map { day0 + 36_000 - Double($0) * 86_400 }.map { $0 - 36_000 })
        // Two complete tests in the last week: no test.
        var p = makePrompter()
        p.sessionDays = days
        p.sessionStarted(at: t0)
        p.testRan(at: t0 - 86_400, complete: true)
        p.testRan(at: t0 - 3 * 86_400, complete: true)
        feed(&p, from: t0, for: 900)
        draws = [0.001, 0.0]
        XCTAssertEqual(summary(feed(&p, from: t0 + 900, for: 10)), ["random would:false test:false"])
        // One of them 8 days old has rolled out of the week: a test is allowed again.
        var q = makePrompter()
        q.sessionDays = days
        q.sessionStarted(at: t0)
        q.testRan(at: t0 - 86_400, complete: true)
        q.testRan(at: t0 - 8 * 86_400, complete: true)
        feed(&q, from: t0, for: 900)
        draws = [0.001, 0.0]
        XCTAssertEqual(summary(feed(&q, from: t0 + 900, for: 10)), ["random would:false test:true"])
        // Thirteen days is still the daily rule: tests from earlier days don't count.
        var r = makePrompter()
        r.sessionDays = Set(days.prefix(13))
        r.sessionStarted(at: t0)
        r.testRan(at: t0 - 86_400, complete: true)
        r.testRan(at: t0 - 2 * 86_400, complete: true)
        feed(&r, from: t0, for: 900)
        draws = [0.001, 0.0]
        XCTAssertEqual(summary(feed(&r, from: t0 + 900, for: 10)), ["random would:false test:true"])
    }

    // MARK: Calibration

    func test_calibrationRestartsLevelsAndTheWait() {
        var (p, t0) = started()
        feed(&p, from: t0, for: 20 * 60, slouched: 0.10)
        let cal = t0 + 1200
        p.calibrated(at: cal)
        // The same rise that prompted before is silent for 15 minutes after a calibration...
        XCTAssertEqual(feed(&p, from: cal, for: 14 * 60, slouched: 0.9), [])
        // ...and the level restarted at the calibration, so 0.9 is the new normal, not a rise.
        XCTAssertEqual(feed(&p, from: cal + 14 * 60, for: 10 * 60, slouched: 0.9), [])
    }

    func test_randomPromptsObeyTheCalibrationWait() {
        var (p, t0) = started()
        feed(&p, from: t0, for: 20 * 60)
        p.calibrated(at: t0 + 1200)
        draws = [0.001, 0.0]
        XCTAssertEqual(feed(&p, from: t0 + 1200, for: 10), [])
    }

    func test_wouldPrompts_useNoBudget_andLogOncePerFiveMinutes() {
        var (p, t0) = started()
        feed(&p, from: t0, for: 20 * 60, slouched: 0.20)
        let prompts = feed(&p, from: t0 + 1200, for: 1500, slouched: 0.32)
        // 25 minutes of lingering at 1.6x: the level creeps up too, but would-prompts stay rare.
        XCTAssertTrue(prompts.allSatisfy { $0.would })
        for (a, b) in zip(prompts, prompts.dropFirst()) { XCTAssertGreaterThanOrEqual(b.id - a.id, 300) }
        // A real prompt is still available afterwards.
        let real = feed(&p, from: t0 + 2700, for: 600, yawns: 1)
        XCTAssertEqual(real.filter { !$0.would }.count, 1)
    }


    // MARK: Held signs (2026-12-02 fix wave)

    /// Three sign-led prompts used today, as a relaunch's memory would say.
    private func signBudgetSpent(_ p: inout AlertnessPrompter, at t0: TimeInterval) {
        p.memory = AlertnessPrompter.Memory(budgetDay: day0, signToday: 3, lastPromptAt: t0 - 3600)
    }

    func test_aSignHeldByTheBudget_stillLetsARandomPromptThrough() {
        var (p, t0) = started()
        signBudgetSpent(&p, at: t0)
        feed(&p, from: t0, for: 20 * 60, slouched: 0.10)
        let held = feed(&p, from: t0 + 1200, for: 300, slouched: 0.30)
        XCTAssertEqual(held.filter { !$0.would }, [], "no fourth sign-led prompt")
        draws = [0.001, 0.999]
        let prompts = feed(&p, from: t0 + 1500, for: 10, slouched: 0.30)
        XCTAssertEqual(summary(prompts), ["random would:false test:false"])
    }

    func test_aHeldSign_isLoggedAsHeld_oncePerFiveMinutes() {
        var (p, t0) = started()
        signBudgetSpent(&p, at: t0)
        feed(&p, from: t0, for: 20 * 60, slouched: 0.10)
        let held = feed(&p, from: t0 + 1200, for: 600, slouched: 0.40)
        XCTAssertGreaterThanOrEqual(held.count, 2)
        XCTAssertTrue(held.allSatisfy { $0.would && $0.held && $0.sign == .slouch && !$0.withTest })
        for (a, b) in zip(held, held.dropFirst()) { XCTAssertGreaterThanOrEqual(b.id - a.id, 300) }
    }

    func test_aSignHeldByTheGap_isLoggedAsHeld() {
        var (p, t0) = started()
        let prompts = feed(&p, from: t0, for: 1500, yawns: 1)
        XCTAssertEqual(prompts.map(\.id), [t0 + 900, t0 + 1200])
        XCTAssertFalse(prompts[0].held)
        XCTAssertTrue(prompts[1].would && prompts[1].held)
        XCTAssertEqual(prompts[1].sign, .yawns)
    }

    func test_ordinaryWouldPrompts_arentHeld() {
        var (p, t0) = started()
        feed(&p, from: t0, for: 20 * 60, slouched: 0.20)
        let prompts = feed(&p, from: t0 + 1200, for: 300, slouched: 0.32)
        XCTAssertEqual(prompts.map(\.held), [false])
    }

    func test_aLevelOfZero_countsAsHalfTheFloor() {
        // A level of 0 reads as 0.10, so 2x is the 0.20 floor itself.
        var (p, t0) = started()
        feed(&p, from: t0, for: 20 * 60, slouched: 0)
        XCTAssertEqual(summary(feed(&p, from: t0 + 1200, for: 300, slouched: 0.20)), ["slouch would:false test:false"])
        var (q, u0) = started()
        feed(&q, from: u0, for: 20 * 60, slouched: 0)
        XCTAssertEqual(feed(&q, from: u0 + 1200, for: 300, slouched: 0.19), [])
    }

    // MARK: Evidence on prompt lines (2026-12-02 fix wave)

    func test_aSignLedPrompt_carriesItsEvidence() throws {
        var (p, t0) = started()
        feed(&p, from: t0, for: 20 * 60, slouched: 0.10)
        let prompt = try XCTUnwrap(feed(&p, from: t0 + 1200, for: 300, slouched: 0.30).first)
        let evidence = try XCTUnwrap(prompt.evidence)
        XCTAssertGreaterThanOrEqual(evidence.value, 0.2 - 1e-4)
        XCTAssertLessThanOrEqual(evidence.value, 0.30 + 1e-4)
        XCTAssertEqual(try XCTUnwrap(evidence.level), 0.10, accuracy: 1e-4)
        XCTAssertEqual(evidence.ratio, 2)
        XCTAssertEqual(evidence.sinceBreakMinutes, 10)
    }

    func test_aWouldPrompt_carriesTheGentlerRatio() throws {
        var (p, t0) = started()
        feed(&p, from: t0, for: 20 * 60, slouched: 0.20, sinceBreak: 50)
        let prompts = feed(&p, from: t0 + 1200, for: 300, slouched: 0.32, sinceBreak: 50)
        XCTAssertEqual(prompts.map { $0.evidence?.ratio }, [1.25, 1.5])
        XCTAssertEqual(prompts.map { $0.evidence?.sinceBreakMinutes }, [50, 50])
        XCTAssertEqual(try XCTUnwrap(prompts[0].evidence?.level), 0.20, accuracy: 1e-4)
    }

    func test_longBlinkEvidence_isPerMinute() throws {
        var (p, t0) = started()
        feed(&p, from: t0, for: 20 * 60, longBlinksPerMinute: 0.2)
        let prompt = try XCTUnwrap(feed(&p, from: t0 + 1200, for: 600, longBlinksPerMinute: 1.2)
            .first { !$0.would })
        let evidence = try XCTUnwrap(prompt.evidence)
        XCTAssertGreaterThanOrEqual(evidence.value, 1.0 - 1e-4)
        XCTAssertEqual(try XCTUnwrap(evidence.level), 0.5, accuracy: 1e-4, "0.2/min counts as half the 1.0 floor")
        XCTAssertEqual(evidence.ratio, 2)
    }

    func test_yawnEvidence_isTheCount_withNoLevel() throws {
        var (p, t0) = started()
        feed(&p, from: t0, for: 20 * 60, yawns: 0)
        feed(&p, from: t0 + 1200, for: 10, yawns: 1)
        let prompt = try XCTUnwrap(feed(&p, from: t0 + 1210, for: 10, yawns: 1).first)
        XCTAssertEqual(prompt.evidence, AlertnessEvidence(value: 2, level: nil, ratio: nil, sinceBreakMinutes: 10))
    }

    func test_aRandomPrompt_hasNoEvidence() {
        var (p, t0) = started()
        feed(&p, from: t0, for: 900)
        draws = [0.001, 0.999]
        let prompt = feed(&p, from: t0 + 900, for: 10).first
        XCTAssertEqual(prompt?.sign, nil)
        XCTAssertNotNil(prompt)
        XCTAssertNil(prompt?.evidence)
    }

    // MARK: Memory across launches

    /// A prompter restored from `p`'s memory, its session started at `t`.
    private func restored(from p: AlertnessPrompter, at t: TimeInterval) -> AlertnessPrompter {
        var q = makePrompter()
        q.memory = p.memory
        q.sessionDays = p.sessionDays
        q.sessionStarted(at: t)
        return q
    }

    func test_memory_survivesEncoding() throws {
        var (p, t0) = started()
        draws = [0.001, 0.9]
        feed(&p, from: t0, for: 910)
        p.testRan(at: t0 + 1000, complete: true)
        let data = try JSONEncoder().encode(p.memory)
        XCTAssertEqual(try JSONDecoder().decode(AlertnessPrompter.Memory.self, from: data), p.memory)
        XCTAssertEqual(p.memory.randomToday, 1)
        XCTAssertEqual(p.memory.lastPromptAt, t0 + 900)
        XCTAssertEqual(p.memory.completeTests, [t0 + 1000])
    }

    func test_aRestoredPrompter_keepsTheDaysBudget() {
        var (p, t0) = started()
        var t = t0 + 900
        feed(&p, from: t0, for: 900)
        for _ in 0..<3 {
            draws = [0.001, 0.9]
            XCTAssertEqual(feed(&p, from: t, for: 10).count, 1)
            t += 1800
        }
        var q = restored(from: p, at: t)
        feed(&q, from: t, for: 900)
        draws = [0.001, 0.9]
        XCTAssertEqual(feed(&q, from: t + 900, for: 10), [], "three random prompts today already")
        // A prompter with no memory would have asked.
        var fresh = makePrompter()
        fresh.sessionStarted(at: t)
        feed(&fresh, from: t, for: 900)
        draws = [0.001, 0.9]
        XCTAssertEqual(feed(&fresh, from: t + 900, for: 10).count, 1)
    }

    func test_aRestoredPrompter_keepsTheThirtyMinuteGap() {
        var (p, t0) = started()
        feed(&p, from: t0, for: 900)
        draws = [0.001, 0.9]
        let first = feed(&p, from: t0 + 900, for: 10)
        XCTAssertEqual(first.count, 1)
        var q = restored(from: p, at: t0 + 910)
        feed(&q, from: t0 + 910, for: 900)
        draws = [0.001, 0.9]
        XCTAssertEqual(feed(&q, from: t0 + 1810, for: 10), [], "inside 30 minutes of the last prompt")
        draws = [0.001, 0.9]
        feed(&q, from: t0 + 1820, for: 880)
        XCTAssertEqual(feed(&q, from: t0 + 2700, for: 10).count, 1)
    }

    func test_aRestoredPrompter_keepsTwoTestsAWeek() {
        var (p, t0) = started()
        p.sessionDays = Set((1...14).map { day0 - Double($0) * 86_400 })
        p.testRan(at: t0 - 3 * 86_400, complete: true)
        p.testRan(at: t0 - 86_400, complete: true)
        var q = restored(from: p, at: t0)
        feed(&q, from: t0, for: 900)
        draws = [0.001, 0.0]
        XCTAssertEqual(feed(&q, from: t0 + 900, for: 10).first?.withTest, false, "two this week already")
    }

    func test_testsOlderThanAWeek_leaveTheMemory() {
        var p = makePrompter()
        p.testRan(at: day0, complete: true)
        p.testRan(at: day0 + 8 * 86_400, complete: true)
        XCTAssertEqual(p.memory.completeTests, [day0 + 8 * 86_400])
    }
}
