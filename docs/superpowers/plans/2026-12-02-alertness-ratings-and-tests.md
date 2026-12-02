# Alertness experiment, part 1: ratings, prompts and the reaction test

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** The Watch asks Dave how alert he is (sign-led and random prompts), some prompts lead to a 3-minute reaction test on the phone, and every prompt, rating and test lands in the posture log.

**Architecture:**
- **Prompt rules:** a pure, frame-clocked `AlertnessPrompter` in PostureLogic, fed one value per 10-second metrics line, as `SeatChangeDetector` is fed frames.
- **Rating on the Watch:** a notification with four action buttons, on the seat question's pattern (`SeatChangeRemote`).
- **Reaction test:** a pure `ReactionTestRun` state machine in PostureLogic, driven by a SwiftUI screen on the phone.
- **The phone is also the camera:** `AppModel` suspends judging from Start until the phone is back on its stand and recalibrated.

**Tech stack:** Swift, SwiftUI, WatchConnectivity, UserNotifications, CoreMotion, XCTest (app, package), Swift Testing (Watch).

**Spec:** `docs/superpowers/specs/2026-12-02-alertness-experiment-design.md` (sections 1, 2, 4 and 5).

**This is part 1 of 4.** Later plans, each written when its turn comes:
- Part 2: looking away, and sleep facts from Apple Health.
- Part 3: lunch by photo with Jev.
- Part 4: the report, after two weeks of data.

**Commit only on Dave's word.** Work on `main` in the shared tree; run `git status -sb` before the first edit of each task.

## Global Constraints

- **One clock:** seconds since 1970 everywhere (`FrameClock`); no reference-date times.
- **Nothing existing changes:** posture lines, nudges, the seat check and Front (2D) behave as before when the alertness mode is Off. New log fields appear only when there's data.
- **Mode:** `AlertnessMode` is `off`, `logOnly` or `prompt`; the stored default is `prompt`. In `logOnly` nothing is sent to the Watch and each prompt is logged as a would-prompt.
- **Rating names** (wire and log): `sharp`, `ok`, `fading`, `sleepy`. Titles: Sharp, OK, Fading, Sleepy.
- **Budget:** at most **3** sign-led and **3** random prompts per calendar day, and **1** of either in any **30 minutes**.
- **No prompt:** in a session's first **15 minutes**, within 15 minutes of any calibration, while absent, within **5 minutes** of a return, during a replay, or while a test is running.
- **Sign lines** (first guesses), each over the last **5 minutes** against the session level since the last calibration:
  - slouched share ≥ **2×** the session level and ≥ **0.20**
  - long blinks per minute ≥ **2×** the session level and ≥ **1.0** (windows with `faceTrackedShare` < 0.5 are left out)
  - yawns ≥ **2** in the last **10 minutes**
  - when `sinceBreakMinutes` ≥ **45**, 2× becomes **1.5×**
  - **would-prompt** lines: the same with **1.5×** (1.25× after 45 minutes); logged, never sent
- **Random prompts:** each eligible 10-second window has a **1 in 720** chance.
- **A prompt carries a test** with probability **2/3** while tests remain today.
- **Tests per day:** **4** (setting: 3, 4, 5) for the first **14** days that have a session; then **2** per rolling 7 days.
- **A prompt expires** after **300 s** unanswered. The Watch drops one that arrives more than **120 s** after it was sent.
- **Reaction test:** **180 s** (setting: 180 or 300); the gap before each signal is uniform **1.0 to 4.0 s** from the previous response or timeout; no tap within **2.0 s** is a miss; a tap with no signal showing, or under **100 ms** after one, is a false start; fewer than **20** responses, or the app leaving the foreground, makes the test incomplete.
- **What Dave sees:** the rating, the test, "Logged", and after Fading or Sleepy the line "Time for a 2-minute walk?". Never a score, a result, a forecast or "you seem tired".
- **Tests:**
  - package: `cd PostureLogic && swift test`
  - app: `xcodebuild test -project Quant.xcodeproj -scheme QuantNoWatchTests -destination 'id=8E04449A-94EF-4F79-BFCE-71FD480E718C' -parallel-testing-enabled NO`
  - Watch: `xcodebuild test -project Quant.xcodeproj -scheme "QuantWatch Watch App" -destination 'id=03680600-1C85-4A05-9477-F0EC6F591081' -only-testing:"QuantWatch Watch AppTests"`
  - All stay green with **no new warnings**. New logic is test-first.
- **Stray files:** `find . -name $'Icon\r' -delete` if a build reports "Multiple commands produce" or CodeSign detritus.

## Review Focus

1. **Midnight:** a session that crosses midnight starts a fresh daily budget, and the 30-minute gap still holds across it. Test in Task 1.
2. **A prompt reaches the Watch late** (its app was closed): it is dropped, not shown, and the phone logs it. Test in Task 2.
3. **A rating arrives for a prompt the phone already closed:** it is logged as late and starts no test. Test in Task 5.
4. **The test is interrupted** (a call, the app backgrounded, Dave puts the phone down): it's incomplete, uses none of the day's tests, and the session resumes. Tests in Tasks 3 and 4.
5. **Dave never puts the phone back:** judging resumes without a recalibration after 5 minutes, and the log says so. Test in Task 4.

---

### Task 1: The prompt rules

**Files:**
- Create: `PostureLogic/Sources/PostureLogic/Models/Alertness.swift`
- Create: `PostureLogic/Sources/PostureLogic/Engines/AlertnessPrompter.swift`
- Test: `PostureLogic/Tests/PostureLogicTests/AlertnessPrompterTests.swift`

**Interfaces:**
- Produces:

```swift
public enum AlertnessMode: String, Codable, CaseIterable, Sendable { case off, logOnly, prompt }
public enum AlertnessRating: String, Codable, CaseIterable, Sendable { case sharp, ok, fading, sleepy }
public enum AlertnessSign: String, Codable, Sendable { case slouch, longBlinks, yawns }

/// One 10-second metrics line, reduced to what the rules read.
public struct AlertnessWindow: Equatable, Sendable {
    public let t: TimeInterval            // the line's time, seconds since 1970
    public let present: Bool              // false when the line's value is "absent" or "calibrating"
    public let slouchedShare: Float       // slouched seconds / window seconds, 0...1
    public let longBlinks: Int?           // nil outside Front Face or when faceTrackedShare < 0.5
    public let yawns: Int?
    public let sinceBreakMinutes: Float
}

public struct AlertnessPrompt: Equatable, Sendable {
    public let id: TimeInterval           // the window's t
    public let sign: AlertnessSign?       // nil for a random prompt
    public let withTest: Bool
    public let would: Bool                // true: a gentler line only; log, never send
}

public struct AlertnessPrompter {
    public init(testsPerDay: Int = 4, calendar: Calendar = .current,
                random: @escaping () -> Double = { Double.random(in: 0..<1) })
    public var testsPerDay: Int
    /// Days (start-of-day times) that had a session before today, for the 14-day rule.
    public var sessionDays: Set<TimeInterval>
    public mutating func sessionStarted(at t: TimeInterval)
    public mutating func calibrated(at t: TimeInterval)       // restarts session levels and the 15-minute wait
    public mutating func testRan(at t: TimeInterval, complete: Bool)
    public mutating func consider(_ window: AlertnessWindow) -> AlertnessPrompt?
}
```

- [ ] **Step 1: Write the failing tests.** In `AlertnessPrompterTests`, with a helper `feed(_ prompter: inout AlertnessPrompter, from:for:slouched:longBlinks:yawns:sinceBreak:present:) -> [AlertnessPrompt]` that feeds one window every 10 s, and `random` injected as a closure returning 0.999 unless a test sets it:

```swift
func test_nothingInTheFirstFifteenMinutes()        // 14 min of slouchedShare 0.9 → no prompt, not even a would
func test_slouchDoublingPrompts()                  // 20 min at 0.10, then 5 min at 0.30 → one prompt, sign .slouch, would false
func test_slouchDoubledButUnderTheFloor_isSilent() // 20 min at 0.05, then 5 min at 0.15 → nil
func test_oneAndAHalfTimes_isAWouldPrompt()        // 20 min at 0.20, then 5 min at 0.32 → would true
func test_afterFortyFiveMinutes_oneAndAHalfTimesPrompts() // same readings, sinceBreak 50 → would false
func test_longBlinksNeedOneAMinute()               // level 0.2/min then 0.6/min → nil; then 1.2/min → .longBlinks
func test_untrackedFaceWindows_areLeftOut()        // longBlinks nil windows change neither level nor rise
func test_twoYawnsInTenMinutes_prompt()
func test_absentWindows_neverPrompt_andFiveMinutesAfterReturn()
func test_thirtyMinutesBetweenPrompts()
func test_threeSignLedAndThreeRandomADay()         // the 4th of each kind is nil
func test_midnightStartsAFreshBudget_butKeepsTheGap()
func test_randomPromptAtOneIn720()                 // random returns 0.001 → prompt with sign nil; 0.002 → nil
func test_aPromptCarriesATest_twoTimesInThree_whileTestsRemain() // second random draw < 2/3 → withTest
func test_noTestOnceTodaysTestsAreUsed()           // after 4 testRan(complete: true)
func test_incompleteTests_dontCount()
func test_afterFourteenSessionDays_twoTestsAWeek()
func test_calibrationRestartsLevelsAndTheWait()
```

Each asserts with `XCTAssertEqual` on the returned prompts' `sign`, `would` and `withTest`, using the Global Constraints' numbers.

- [ ] **Step 2: Run** `cd PostureLogic && swift test --filter AlertnessPrompterTests`. Expected: FAIL, the types don't exist.
- [ ] **Step 3: Implement** the two files. The session level is the mean over all present windows since the last calibration, excluding the last 5 minutes; a level of 0 is treated as the floor's half (so the floor alone decides). Draw `random()` once per eligible window for the random prompt, and once more per returned prompt for `withTest`. A would-prompt uses no budget and doesn't start the 30-minute gap.
- [ ] **Step 4: Run** the filter again, then the whole package. Expected: PASS.

---

### Task 2: The rating on the Watch, and its messages

**Files:**
- Create: `QuantWatch Watch App/AlertnessRemote.swift`
- Create: `QuantWatch Watch App/AlertnessTilesView.swift`
- Modify: `QuantWatch Watch App/WatchSessionDelegate.swift` (categories at :134, `didReceiveMessage` :622, `didReceiveUserInfo` :673, the notification response :713)
- Modify: `QuantWatch Watch App/ContentView.swift` (the `TabView` at :18 gains the tiles page after `MarkGridView`)
- Modify: `QuantWatch Watch App/NudgeMessage.swift` (content for the rating notification, beside `seatQuestionContent`)
- Modify: `Quant/Services/WatchConnectivityService.swift`
- Modify: `Quant/Models/PostureLog.swift`
- Test: `QuantWatch Watch AppTests/AlertnessRemoteTests.swift`, `QuantTests/AlertnessWatchTests.swift`, `QuantTests/PostureLogAlertnessTests.swift`

**Interfaces:**
- Consumes: `AlertnessRating`, `AlertnessPrompt` (Task 1).
- Produces, phone (`WatchConnectivityService`):

```swift
static func alertnessPromptMessage(open: Bool, id: TimeInterval, withTest: Bool, sentAt: Date) -> [String: Any]
//  ["type": "alertnessPrompt", "open": Bool, "id": Double, "withTest": Bool, "sentAt": Double]
@discardableResult func sendAlertnessPrompt(open: Bool, id: TimeInterval, withTest: Bool, sentAt: Date) -> SeatQuestionDelivery
struct AlertnessRatingReport: Equatable { let rating: AlertnessRating; let id: TimeInterval?; let at: Date }
nonisolated static func alertnessRating(from message: [String: Any]) -> AlertnessRatingReport?
//  ["type": "alertnessRating", "rating": String, "at": Double, "id": Double (absent when self-started)]
nonisolated static func alertnessDropped(from message: [String: Any]) -> (id: TimeInterval, lateBy: TimeInterval)?
//  ["type": "alertnessDropped", "id": Double, "lateBy": Double]
let alertnessRatingReceived = PassthroughSubject<AlertnessRatingReport, Never>()
let alertnessPromptDropped = PassthroughSubject<(id: TimeInterval, lateBy: TimeInterval), Never>()
```

  and `sessionMarks` gains `"lunch"`.
- Produces, log (`PostureLogEvent` gains `promptID: TimeInterval?`, `withTest: Bool?`, `lateBy: TimeInterval?`, each nil by default):

```swift
static func promptEvent(_ prompt: AlertnessPrompt, mode: AlertnessMode, delivery: SeatQuestionDelivery?) -> PostureLogEvent
//  kind "prompt"; value "random" or the sign's name; reason "would" for a would-prompt, else the mode's name; via the delivery
static func promptClosedEvent(id: TimeInterval, why: String, lateBy: TimeInterval? = nil, at t: TimeInterval) -> PostureLogEvent
//  kind "prompt"; value "closed"; reason "unanswered" | "dropped" | "answered"
static func ratingEvent(_ report: WatchConnectivityService.AlertnessRatingReport, late: Bool) -> PostureLogEvent
//  kind "rating"; value the rating; t the tap's time; promptID when present; reason "late" when late
```

- Produces, Watch (`AlertnessRemote`, on `SeatChangeRemote`'s shape): `categoryIdentifier = "alertness"`, `notificationIdentifier = "alertness-prompt"`, `title = "How alert are you?"`, `category` with four actions whose identifiers are the rating names, `prompt(from:) -> (open: Bool, id: TimeInterval, withTest: Bool, sentAt: TimeInterval)?`, `isTooLate(sentAt:now:) -> Bool` (over 120 s), `ratingMessage(_:id:at:)`, `droppedMessage(id:lateBy:)`, `afterRating(withTest:) -> String` ("Test ready on your phone" or "Logged").

- [ ] **Step 1: Write the failing tests.**
  - Watch: the category has the four actions in order sharp, ok, fading, sleepy; `prompt(from:)` round-trips the phone's dictionary (golden copy shared with the app test); `isTooLate` is false at 120 s and true at 121 s; `ratingMessage(.fading, id: 5, at:)` equals `["type": "alertnessRating", "rating": "fading", "id": 5.0, "at": …]`; with `id: nil` the key is absent.
  - App: the same golden dictionaries; `alertnessRating(from:)` returns nil for an unknown rating; `handleReceivedMessage` publishes on `alertnessRatingReceived` and `alertnessPromptDropped`; a `"lunch"` mark is accepted.
  - Log: `promptEvent` and `ratingEvent` encode the fields above, and a Front (2D) metrics line's JSON still contains none of `promptID`, `withTest`, `lateBy`.
- [ ] **Step 2: Run** the three suites' new tests. Expected: FAIL.
- [ ] **Step 3: Implement.**
  - The Watch registers both categories (`[SeatChangeRemote.category, AlertnessRemote.category]`).
  - `receiveAlertnessPrompt` mirrors `receiveSeatQuestion`, with its own closed-ids list; a too-late open posts nothing and sends `droppedMessage`.
  - A notification action sends `ratingMessage` through `sendToPhone` (queued when the phone can't hear), then replaces the notification body with `afterRating(withTest:)`.
  - `AlertnessTilesView`: one screen, no scrolling at 40 mm, four rating tiles and a Lunch tile, reusing `MarkGridView`'s tile style (move `TileStyle` out of `private` if needed). A tile sends a self-started rating (no `id`) or the `lunch` mark, and shows a tick for a second.
- [ ] **Step 4: Run** all three suites in full. Expected: PASS, no new warnings.
- [ ] **Step 5: Render** `AlertnessTilesView` at 162×165 pt (40 mm) with a temporary `ImageRenderer` test, look at the image, then delete the temporary test.

---

### Task 3: The reaction test

**Files:**
- Create: `PostureLogic/Sources/PostureLogic/Engines/ReactionTestRun.swift`
- Create: `Quant/Views/ReactionTestView.swift`
- Modify: `Quant/Models/PostureLog.swift`
- Test: `PostureLogic/Tests/PostureLogicTests/ReactionTestRunTests.swift`, `QuantTests/PostureLogReactionTestTests.swift`

**Interfaces:**
- Produces:

```swift
public struct ReactionTestSummary: Equatable, Sendable {
    public let startedAt: TimeInterval
    public let seconds: Int                 // the planned length, 180 or 300
    public let responsesMs: [Int]           // each valid response, in order
    public let meanSpeed: Float?            // mean of 1000 / ms; nil with no responses
    public let slowestTenthSpeed: Float?    // mean of 1000 / ms over the slowest 10% (at least 1)
    public let misses: Int
    public let falseStarts: Int
    public let complete: Bool
}

public struct ReactionTestRun {
    public enum Phase: Equatable { case waiting(until: TimeInterval), showing(since: TimeInterval), finished }
    public init(seconds: Int = 180, startedAt: TimeInterval, random: @escaping () -> Double = { Double.random(in: 0..<1) })
    public private(set) var phase: Phase
    /// Advance the clock: shows the signal when its time comes, times out a shown one after 2 s, ends the test.
    public mutating func tick(at t: TimeInterval)
    public mutating func tap(at t: TimeInterval)
    public mutating func abort(at t: TimeInterval)      // left the foreground, or Dave cancelled
    public var summary: ReactionTestSummary? { get }     // non-nil once finished
}
```

  and in `PostureLog.swift`: `static func reactionTestEvent(_ summary: ReactionTestSummary, promptID: TimeInterval?, selfStarted: Bool) -> PostureLogEvent`, kind `"reactionTest"`, value `"complete"` or `"incomplete"`, with new optional fields `responsesMs: [Int]?`, `meanSpeed: Float?`, `slowestTenthSpeed: Float?`, `misses: Int?`, `falseStarts: Int?`, `testSeconds: Int?`, `selfStarted: Bool?`.

- [ ] **Step 1: Write the failing tests.**

```swift
func test_gapsAreOneToFourSeconds()              // random 0 → signal at +1.0 s; random 0.999… → just under +4.0 s
func test_aTapTimesTheResponse()                 // signal at 1.0, tap at 1.25 → responsesMs [250]; next gap runs from the tap
func test_noTapInTwoSeconds_isAMiss()            // next gap runs from the timeout
func test_aTapWithNoSignal_isAFalseStart()       // and doesn't move the next signal
func test_aTapUnderAHundredMs_isAFalseStart()
func test_endsAtItsLength_evenMidSignal()        // a signal showing at 180 s is dropped, not a miss
func test_summarySpeeds()                        // [200, 250, 400, 500] → meanSpeed 3.375; slowestTenthSpeed 2.0
func test_fewerThanTwentyResponses_isIncomplete()
func test_abort_isIncomplete_whateverTheCount()
```

  Log test: the event carries every field, and `responsesMs` is absent from every other line kind.
- [ ] **Step 2: Run.** Expected: FAIL.
- [ ] **Step 3: Implement `ReactionTestRun`,** then `ReactionTestView(seconds:onFinish:)`:
  - A black full-screen view; the signal is the whole screen turning white.
  - The view ticks the run from a display-linked timeline (`TimelineView(.animation)`), and passes the tap's time at **touch-down** (a zero-distance drag gesture's first change), not touch-up.
  - Times come from `FrameClock`'s wall clock so they sit on the log's clock.
  - A Start button first, and a small Cancel; when the scene leaves `.active`, `abort`.
  - On finish it shows "Logged" for 2 seconds and calls `onFinish(summary)`. No number is shown at any point.
- [ ] **Step 4: Run** both suites. Expected: PASS.

---

### Task 4: The test interrupts the session

**Files:**
- Create: `PostureLogic/Sources/PostureLogic/Engines/StandReturnDetector.swift`
- Modify: `PostureLogic/Sources/PostureLogic/Pipeline.swift`
- Modify: `Quant/AppModel.swift`
- Create: `Quant/Services/DeviceStillnessService.swift`
- Test: `PostureLogic/Tests/PostureLogicTests/StandReturnDetectorTests.swift`, `PostureLogic/Tests/PostureLogicTests/PipelineSuspendTests.swift`, `QuantTests/ReactionTestSessionTests.swift`

**Interfaces:**
- Consumes: `ReactionTestSummary` (Task 3), `AppModel.startCalibration()`.
- Produces:

```swift
// Pipeline
public var isSuspended: Bool   // true: frames are dropped before judging; no state change, nudge, seat check or near-miss

// StandReturnDetector: fed rotation-rate magnitude (rad/s) and user-acceleration magnitude (g)
public struct StandReturnDetector {
    public init(stillFor: TimeInterval = 5, giveUpAfter: TimeInterval = 300, startedAt: TimeInterval)
    public enum Outcome: Equatable { case waiting, still, gaveUp }
    public mutating func consider(rotation: Double, acceleration: Double, at t: TimeInterval) -> Outcome
    // still: rotation < 0.05 and acceleration < 0.02 for 5 s running
}

// AppModel
@Published private(set) var reactionTest: ReactionTestOffer?   // non-nil: the phone shows the test screen
struct ReactionTestOffer: Equatable { let promptID: TimeInterval?; let seconds: Int; let offeredAt: Date }
func startReactionTest()                       // Start tapped: suspend, log kind "test" value "start"
func finishReactionTest(_ summary: ReactionTestSummary)
func declineReactionTest()                     // Not now, or 300 s with no Start: log, no suspension
```

  `DeviceStillnessService` wraps `CMMotionManager` device motion at 10 Hz behind a protocol with one method, `start(_ handler: @escaping (Double, Double, TimeInterval) -> Void)`, and `stop()`, so the app tests inject a fake.

- [ ] **Step 1: Write the failing tests.**
  - `StandReturnDetectorTests`: still for 5 s → `.still`; a jolt at 4 s restarts the 5 s; never still → `.gaveUp` at 300 s.
  - `PipelineSuspendTests`: with `isSuspended`, a run of bad frames leaves `postureState` and the nudge decision unchanged, and records no seat near-miss; after unsuspending, judging carries on.
  - `ReactionTestSessionTests` (fake stillness service, the pipeline helpers the seat tests use):
    - `test_startSuspends_andLogsTestStart`
    - `test_finish_logsTheTest_thenWaitsForTheStand`
    - `test_stillOnTheStand_recalibrates_thenResumes` (asserts `calibrationStatus == .waiting` after `.still`, and `pipeline.isSuspended == false` once a baseline lands)
    - `test_neverPutBack_resumesWithoutCalibrating_andLogsIt` (a `"test"` line with value `"resumedUncalibrated"`)
    - `test_anIncompleteTest_usesNoneOfTodaysTests`
    - `test_decline_changesNothing`
- [ ] **Step 2: Run.** Expected: FAIL.
- [ ] **Step 3: Implement.** After `finishReactionTest`, the phone shows "Put me back on the stand" until the detector answers. Face samples keep buffering while suspended, and the log writes one `"test"` line with value `"end"` when judging resumes. Tell `AlertnessPrompter` `testRan(at:complete:)` and, when a baseline lands, `calibrated(at:)`.
- [ ] **Step 4: Run** the package and app suites. Expected: PASS, including the existing seat and nudge tests.

---

### Task 5: Wiring, settings and the break line

**Files:**
- Modify: `Quant/AppModel.swift` (the metrics call at :765, the Watch subscriptions near :844–:871, `Keys` at :330)
- Modify: `Quant/Views/CalibrationSettingsView.swift` (beside the seat-change picker at :131)
- Modify: `Quant/ContentView.swift` (present `ReactionTestView` as a full-screen cover on `appModel.reactionTest`)
- Modify: `README.md` (test counts, line count, file count)
- Test: `QuantTests/AlertnessSettingTests.swift`, `QuantTests/AlertnessFlowTests.swift`

**Interfaces:**
- Consumes: everything above.
- Produces (`AppModel`):

```swift
@Published var alertnessMode: AlertnessMode          // key "com.quant.alertnessMode", default .prompt
@Published var reactionTestsPerDay: Int              // key "com.quant.reactionTestsPerDay", 3...5, default 4
@Published var reactionTestSeconds: Int              // key "com.quant.reactionTestSeconds", 180 or 300, default 180
func restartAlertnessCalibration()                   // clears the stored session days
func startReactionTestMyself()                       // a self-started offer; logged selfStarted, outside the daily limit
var sendsAlertnessPrompt: @MainActor (WatchConnectivityService, Bool, AlertnessPrompt, Date) -> SeatQuestionDelivery
```

- [ ] **Step 1: Write the failing tests.**
  - Settings: each default; each value survives a relaunch (a fresh `AppModel` on the same defaults suite); changing `reactionTestSeconds` clears the session days.
  - Flow, driving metrics lines as `SeatChangeSettingTests.driveNearMisses` drives frames:
    - `test_promptMode_sendsToTheWatch_andLogsThePrompt`
    - `test_logOnly_sendsNothing_andLogsAWouldPrompt`
    - `test_off_doesNothing`
    - `test_aReplay_neverPrompts`
    - `test_unanswered_closesAfterFiveMinutes_andKeepsItsBudget` (a close message goes to the Watch; a `"prompt"` line with reason `"unanswered"`)
    - `test_aRating_isLogged_andOffersTheTest_whenThePromptCarriedOne`
    - `test_aLateRating_isLoggedLate_andOffersNoTest`
    - `test_aDroppedPrompt_isLogged`
    - `test_fadingOrSleepy_sendsTheWalkLine` (after the rating when there's no test, after the test when there is one; via `sendNudge(body: "Time for a 2-minute walk?")`)
    - `test_sharpOrOK_sendsNoLine`
    - `test_aSelfStartedRating_isLogged_andOffersNothing`
- [ ] **Step 2: Run.** Expected: FAIL.
- [ ] **Step 3: Implement.**
  - Each `"metrics"` event from `metricsEvents` becomes an `AlertnessWindow` (`present` from its `value`; `slouchedShare = slouched / over`; `longBlinks` and `yawns` nil when `faceTrackedShare` is nil or under 0.5) and goes to the prompter. Call `sessionStarted` when frames begin and `calibrated` when a baseline lands.
  - Settings UI: a "Alertness check" section with the mode picker (Off, Log only, Prompt), tests a day (3, 4, 5), test length (3 min, 5 min), "Start a test now" and "Restart the two weeks".
  - The `settings` log line gains `alertnessMode`, `reactionTestsPerDay` and `reactionTestSeconds`.
- [ ] **Step 4: Run** all three suites in full. Expected: PASS, no new warnings.
- [ ] **Step 5: Update `README.md`** with the new counts (count lines with `git ls-files -z | xargs -0 wc -l`).
- [ ] **Step 6: Stop for Dave.** Report the test counts and wait for his word before any commit.
