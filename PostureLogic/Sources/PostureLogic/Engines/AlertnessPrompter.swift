import Foundation

/// Decides when to ask Dave how alert he is (2026-12-02): on a sign (slouching, looking away, long blinks or
/// yawns rising against his own level this session) or at random, and whether the prompt
/// carries a reaction test. Pure and clocked by the windows' own time. The caller feeds one
/// window per 10-second metrics line; wiring to the Watch and the log is separate.
public struct AlertnessPrompter {
    private static let windowSeconds: TimeInterval = 10
    /// The stretch each sign is read over, and the stretch left out of the session level.
    private static let riseSeconds: TimeInterval = 300
    private static let yawnSeconds: TimeInterval = 600
    /// Level data needed before a rise means anything, in windows (5 minutes).
    private static let levelWindowsNeeded = 30
    /// A rise needs at least half its five minutes measured.
    private static let riseWindowsNeeded = 15
    private static let sessionWait: TimeInterval = 900
    private static let returnWait: TimeInterval = 300
    private static let gap: TimeInterval = 1800
    private static let wouldSpacing: TimeInterval = 300
    private static let signPerDay = 3
    private static let randomPerDay = 3
    private static let randomChance = 1.0 / 720
    private static let testChance = 2.0 / 3
    private static let yawnsNeeded = 2
    private static let longBreakMinutes: Float = 45
    private static let weekSeconds: TimeInterval = 604_800
    private static let testsPerWeekAfterTrial = 2
    private static let trialDays = 14

    private static let slouchFloor: Float = 0.20
    private static let blinkFloor: Float = 1.0
    private static let lookAwayFloor: Float = 0.20
    /// Eye signs leave out windows at or past this share of looked-down frames.
    private static let lookedDownShare: Float = 0.5
    /// The look-away sign leaves out windows turned for at least this share (2026-12-07): the head
    /// held on a second screen is the head-turn nudge's business, not a sign of tiredness.
    private static let heldTurnShare: Float = 0.5
    private static let ratio: Float = 2
    private static let longBreakRatio: Float = 1.5
    private static let wouldRatio: Float = 1.5
    private static let wouldLongBreakRatio: Float = 1.25

    public var testsPerDay: Int
    /// Days (start-of-day times) that had a session before today, for the 14-day rule.
    public var sessionDays: Set<TimeInterval> = []

    private let calendar: Calendar
    private let random: () -> Double

    /// The 15-minute wait runs from here: the session start, or the latest calibration.
    private var waitFrom: TimeInterval?
    private var absent = false
    private var returnedAt: TimeInterval?

    /// Present windows of the last five minutes, not yet in the level.
    private var rise: [AlertnessWindow] = []
    /// Present windows of the last ten minutes, for yawns.
    private var recent: [AlertnessWindow] = []
    /// The session level: windows older than five minutes, since the last calibration.
    private var slouchSum: Float = 0
    private var slouchCount = 0
    private var blinkSum = 0
    private var blinkCount = 0
    private var turnedSum: Float = 0
    private var turnedCount = 0

    private var budgetDay: TimeInterval?
    private var signToday = 0
    private var randomToday = 0
    private var lastPromptAt: TimeInterval?
    private var lastWould: [AlertnessSign: TimeInterval] = [:]
    private var completeTests: [TimeInterval] = []

    public init(testsPerDay: Int = 4, calendar: Calendar = .current,
                random: @escaping () -> Double = { Double.random(in: 0..<1) }) {
        self.testsPerDay = testsPerDay
        self.calendar = calendar
        self.random = random
    }

    public mutating func sessionStarted(at t: TimeInterval) {
        restartLevels(at: t)
        absent = false
        returnedAt = nil
    }

    /// A new baseline: the session levels and the 15-minute wait start again.
    public mutating func calibrated(at t: TimeInterval) {
        restartLevels(at: t)
    }

    /// A reaction test ended. Only complete ones use up the day's (or week's) allowance, and none
    /// older than a week is needed.
    public mutating func testRan(at t: TimeInterval, complete: Bool) {
        guard complete else { return }
        completeTests.append(t)
        completeTests.removeAll { t - $0 >= Self.weekSeconds }
    }

    /// What has to outlast a relaunch (2026-12-02): the day's prompt counts, the last prompt's time
    /// for the 30-minute gap, and the week's complete tests. The levels and waits don't: a launch
    /// starts a new session.
    public struct Memory: Codable, Equatable, Sendable {
        /// The start of the day the counts belong to.
        public var budgetDay: TimeInterval?
        public var signToday: Int
        public var randomToday: Int
        public var lastPromptAt: TimeInterval?
        public var completeTests: [TimeInterval]

        public init(budgetDay: TimeInterval? = nil, signToday: Int = 0, randomToday: Int = 0,
                    lastPromptAt: TimeInterval? = nil, completeTests: [TimeInterval] = []) {
            self.budgetDay = budgetDay
            self.signToday = signToday
            self.randomToday = randomToday
            self.lastPromptAt = lastPromptAt
            self.completeTests = completeTests
        }
    }

    public var memory: Memory {
        get {
            Memory(budgetDay: budgetDay, signToday: signToday, randomToday: randomToday,
                   lastPromptAt: lastPromptAt, completeTests: completeTests)
        }
        set {
            budgetDay = newValue.budgetDay
            signToday = newValue.signToday
            randomToday = newValue.randomToday
            lastPromptAt = newValue.lastPromptAt
            completeTests = newValue.completeTests
        }
    }

    /// A prompt that was due while Dave had silenced the app (2026-12-04) and never reached him: it
    /// uses none of the day's prompts. The 30-minute gap still runs from it, so a long silence
    /// doesn't log one every window.
    public mutating func silenced(_ prompt: AlertnessPrompt) {
        guard !prompt.would else { return }
        if prompt.sign == nil { randomToday = max(0, randomToday - 1) } else { signToday = max(0, signToday - 1) }
    }

    public mutating func consider(_ window: AlertnessWindow) -> AlertnessPrompt? {
        let t = window.t
        if waitFrom == nil { waitFrom = t }
        guard window.present else {
            absent = true
            return nil
        }
        if absent {
            absent = false
            returnedAt = t
        }
        record(window)

        guard t - (waitFrom ?? t) >= Self.sessionWait else { return nil }
        if let back = returnedAt, t - back < Self.returnWait { return nil }
        rollBudgetDay(at: t)

        let longBreak = window.sinceBreakMinutes >= Self.longBreakMinutes
        let realRatio = longBreak ? Self.longBreakRatio : Self.ratio
        let softRatio = longBreak ? Self.wouldLongBreakRatio : Self.wouldRatio
        let real = signs(over: realRatio, in: window)
        let soft = signs(over: softRatio, in: window).filter { real[$0.key] == nil }
        let gapPassed = lastPromptAt.map { t - $0 >= Self.gap } ?? true
        let standing = [AlertnessSign.slouch, .longBlinks, .lookAway, .yawns].filter { real[$0] != nil }

        if let sign = standing.first, gapPassed && signToday < Self.signPerDay {
            signToday += 1
            lastWould[sign] = t
            return issue(at: t, sign: sign, evidence: real[sign])
        }
        // A sign held back by the day's budget doesn't hold back the random draw too (2026-12-02
        // fix wave): random prompts had stopped whenever a sign stood. The 30-minute gap still
        // holds for both.
        if gapPassed && randomToday < Self.randomPerDay && random() < Self.randomChance {
            randomToday += 1
            return issue(at: t, sign: nil, evidence: nil)
        }
        // A held-back sign is logged as a would-prompt saying "held", spaced as would-prompts are.
        for sign in standing {
            if let last = lastWould[sign], t - last < Self.wouldSpacing { continue }
            lastWould[sign] = t
            return AlertnessPrompt(id: t, sign: sign, withTest: false, would: true, held: true,
                                   evidence: real[sign])
        }
        for sign in [AlertnessSign.slouch, .longBlinks, .lookAway] where soft[sign] != nil {
            if let last = lastWould[sign], t - last < Self.wouldSpacing { continue }
            lastWould[sign] = t
            return AlertnessPrompt(id: t, sign: sign, withTest: false, would: true, evidence: soft[sign])
        }
        return nil
    }

    // MARK: Levels and rises

    private mutating func restartLevels(at t: TimeInterval) {
        waitFrom = t
        rise = []
        recent = []
        slouchSum = 0
        slouchCount = 0
        blinkSum = 0
        blinkCount = 0
        turnedSum = 0
        turnedCount = 0
        lastWould = [:]
    }

    private mutating func record(_ raw: AlertnessWindow) {
        // Looked down (a phone, a keyboard): the eyes say nothing about tiredness, so the window
        // stays in the other signs but its blinks and yawns are left out.
        var window = raw
        if (raw.lookDownShare ?? 0) >= Self.lookedDownShare {
            window = AlertnessWindow(t: raw.t, present: raw.present, slouchedShare: raw.slouchedShare,
                                     longBlinks: nil, yawns: nil, sinceBreakMinutes: raw.sinceBreakMinutes,
                                     turnedShare: raw.turnedShare, lookDownShare: raw.lookDownShare)
        }
        if let turned = window.turnedShare, Self.reaches(turned, Self.heldTurnShare) {
            window = AlertnessWindow(t: window.t, present: window.present,
                                     slouchedShare: window.slouchedShare, longBlinks: window.longBlinks,
                                     yawns: window.yawns, sinceBreakMinutes: window.sinceBreakMinutes,
                                     turnedShare: nil, lookDownShare: window.lookDownShare)
        }
        rise.append(window)
        recent.append(window)
        recent.removeAll { window.t - $0.t >= Self.yawnSeconds }
        while let first = rise.first, window.t - first.t >= Self.riseSeconds {
            rise.removeFirst()
            slouchSum += first.slouchedShare
            slouchCount += 1
            if let blinks = first.longBlinks {
                blinkSum += blinks
                blinkCount += 1
            }
            if let turned = first.turnedShare {
                turnedSum += turned
                turnedCount += 1
            }
        }
    }

    /// Blinks per minute over `count` windows that had a tracked face.
    private static func perMinute(_ blinks: Int, windows count: Int) -> Float {
        Float(blinks) / (Float(count) * Float(windowSeconds) / 60)
    }

    /// `value >= line`, forgiving the float error of summed shares (a mean of 0.1s is 0.0999999).
    private static func reaches(_ value: Float, _ line: Float) -> Bool { value >= line - 1e-4 }

    /// The signs standing at `ratio` times the session level, each with what it stood at. A level
    /// of zero counts as half the floor, so the floor alone decides.
    private func signs(over ratio: Float, in window: AlertnessWindow) -> [AlertnessSign: AlertnessEvidence] {
        var out: [AlertnessSign: AlertnessEvidence] = [:]
        let sinceBreak = window.sinceBreakMinutes
        if slouchCount >= Self.levelWindowsNeeded, rise.count >= Self.riseWindowsNeeded {
            let level = max(slouchSum / Float(slouchCount), Self.slouchFloor / 2)
            let now = rise.reduce(0) { $0 + $1.slouchedShare } / Float(rise.count)
            if Self.reaches(now, ratio * level), Self.reaches(now, Self.slouchFloor) {
                out[.slouch] = AlertnessEvidence(value: now, level: level, ratio: ratio, sinceBreakMinutes: sinceBreak)
            }
        }
        let tracked = rise.compactMap(\.longBlinks)
        if blinkCount >= Self.levelWindowsNeeded, tracked.count >= Self.riseWindowsNeeded {
            let level = max(Self.perMinute(blinkSum, windows: blinkCount), Self.blinkFloor / 2)
            let now = Self.perMinute(tracked.reduce(0, +), windows: tracked.count)
            if Self.reaches(now, ratio * level), Self.reaches(now, Self.blinkFloor) {
                out[.longBlinks] = AlertnessEvidence(value: now, level: level, ratio: ratio, sinceBreakMinutes: sinceBreak)
            }
        }
        let turned = rise.compactMap(\.turnedShare)
        if turnedCount >= Self.levelWindowsNeeded, turned.count >= Self.riseWindowsNeeded {
            let level = max(turnedSum / Float(turnedCount), Self.lookAwayFloor / 2)
            let now = turned.reduce(0, +) / Float(turned.count)
            if Self.reaches(now, ratio * level), Self.reaches(now, Self.lookAwayFloor) {
                out[.lookAway] = AlertnessEvidence(value: now, level: level, ratio: ratio, sinceBreakMinutes: sinceBreak)
            }
        }
        // Yawns have no level, and so no gentler line.
        let yawns = recent.compactMap(\.yawns).reduce(0, +)
        if ratio == Self.ratio || ratio == Self.longBreakRatio, yawns >= Self.yawnsNeeded {
            out[.yawns] = AlertnessEvidence(value: Float(yawns), level: nil, ratio: nil, sinceBreakMinutes: sinceBreak)
        }
        return out
    }

    // MARK: Budget and tests

    private func startOfDay(_ t: TimeInterval) -> TimeInterval {
        calendar.startOfDay(for: Date(timeIntervalSince1970: t)).timeIntervalSince1970
    }

    private mutating func rollBudgetDay(at t: TimeInterval) {
        let today = startOfDay(t)
        if budgetDay != today {
            budgetDay = today
            signToday = 0
            randomToday = 0
        }
    }

    private func testsRemain(at t: TimeInterval) -> Bool {
        if sessionDays.count < Self.trialDays {
            let today = startOfDay(t)
            return completeTests.filter { startOfDay($0) == today }.count < testsPerDay
        }
        return completeTests.filter { t - $0 < Self.weekSeconds && $0 <= t }.count < Self.testsPerWeekAfterTrial
    }

    private mutating func issue(at t: TimeInterval, sign: AlertnessSign?,
                                evidence: AlertnessEvidence?) -> AlertnessPrompt {
        lastPromptAt = t
        let draw = random()
        let withTest = draw < Self.testChance && testsRemain(at: t)
        return AlertnessPrompt(id: t, sign: sign, withTest: withTest, would: false, evidence: evidence)
    }
}
