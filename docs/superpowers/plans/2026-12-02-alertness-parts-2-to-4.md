# Alertness experiment, parts 2–4: looking away, sleep, lunch by photo, and the report

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Finish the experiment's design: log looking away and sleep, let Jev spot lunch from a photo and ask Dave to confirm on the Watch, and write the two-week report.

**Architecture:**
- **Looking away:** a pure `HeadTurnShare` summariser in PostureLogic over per-frame head angles relative to calibration, written on the 10-second metrics line; the prompter gains a Front Face look-away sign and leaves eye signs out of looked-down windows.
- **Sleep:** a `SleepHealthStore` protocol (HealthKit behind it, as `WaterHealthStore`) and a pure `SleepFacts` summary, written on the `settings` line at session start.
- **Lunch:** a new `/lunch` route on the existing Cloudflare Worker (`jev-proxy`) asks Jev one yes/no question about a small photo; a pure `LunchCheck` scheduler on the phone decides when to send one; the Watch asks "Eating lunch?" with Yes / No, on the seat question's pattern.
- **Report:** a standard-library Python script over the log folder.

**Tech stack:** Swift, HealthKit, ARKit/AVFoundation frames, WatchConnectivity, UserNotifications, XCTest/Swift Testing; TypeScript (Cloudflare Workers, vitest); Python 3 (stdlib only, `unittest`).

**Spec:** `docs/superpowers/specs/2026-12-02-alertness-experiment-design.md` (§3 signals, §4 the look-away sign, §6 the report).

**Builds on part 1** (`ff34c31`): `AlertnessPrompter`, `AlertnessWindow`, the alertness block in `AppModel`, `AlertnessRemote` on the Watch, `PostureLogRecorder` events.

**Commit only on Dave's word.** Work on `main` in the shared tree; run `git status -sb` before the first edit of each task. **Never deploy the Worker** (`wrangler deploy`): that is Dave's call.

## Global Constraints

- **One clock:** seconds since 1970 everywhere (`FrameClock`).
- **Nothing existing changes:** posture lines, nudges, the seat check, part 1's prompts and Front (2D) behave as before; new log fields are optional and appear only when there's data.
- **Looking away** (per 10-second metrics window, present frames only, against the calibration baseline's head angles):
  - **turned** = |yaw − baseline yaw| ≥ **25°**; split into **left** and **right** by sign (the `PoseSample.headYaw` convention: > 0 is the subject's right).
  - **looking down** = pitch − baseline pitch ≥ **25°** (chin down; `headPitch` > 0 is chin-down). A looked-down frame is never also counted as turned.
  - **look-aways** = turned stretches lasting ≥ **3 s**, counted in the window where they end.
  - **lost** = Dave present but no head angles for the frame.
  - Log fields: `turnedShare`, `turnedLeftShare`, `turnedRightShare`, `lookAways`, `lookDownShare`, `headLostShare` (shares of present frames, two decimals).
- **Look-away sign** (Front Face only): turned share over the last 5 minutes ≥ **2×** the session level and ≥ **0.20**; 1.5× after 45 minutes without a break; would line 1.5× (1.25×). Other modes: logged, never a sign.
- **Eye signs** (long blinks, yawns) leave out windows whose `lookDownShare` ≥ **0.5**.
- **Sleep** (read once at session start, only when the alertness mode isn't Off, read-only access to `sleepAnalysis`):
  - asleep samples are `asleepCore`, `asleepDeep`, `asleepREM`, `asleepUnspecified`; merge those less than **60 min** apart into blocks.
  - **main sleep** = the longest block ending between **18:00 the previous day** and the session start; blocks under **3 h** are naps and never count.
  - Fields on the `settings` line: `sleepMinutes` (asleep minutes in the main sleep), `sleepAvg3Minutes` (mean over the main sleeps of the last 3 nights that have one), `wakeAt` (the main sleep's end, seconds since 1970). Absent when there's no data or no access.
- **Lunch check:**
  - Its own setting **"Lunch check (sends a photo)"**, **off by default**, independent of the Jev posture switch.
  - Photos at any time of day (Dave takes lunch at odd hours — 2026-12-02), during a session, while Dave is present and no test is running, at most **one per 10 minutes** and **60 a day**, and none after lunch is confirmed that day.
  - The photo: one still from the camera in use, scaled so the short side is **280 px** (long side ≤ **1568 px**), JPEG at quality **0.6**, never saved or logged.
  - Jev's answer is a yes/no probability; at **≥ 0.7** the Watch asks **"Eating lunch?"** with **Yes** / **No**. **Yes:** a `lunch` line dated at the photo, and no more photos that day. **No:** no photo for **30 minutes**. Unanswered after **5 minutes:** closed, logged, no pause.
  - The Lunch tile (part 1) also confirms lunch for the day.
  - The log records each check's probability and answer, never the photo.
- **Proxy `/lunch`:** POST `{"image_base64": "<JPEG, no data: prefix>"}`; reject bodies over **256 KiB**, non-JPEG data, or images outside **280–1568 px** a side (Jev's limits); forward one Noul question to Jev with the header **`TypeSafe-Danger-Zone-Images: true`**; reply `{"eating": <0…1>}`. Same rate limiter, fail-closed key handling and no-payload logging as `/classify`. The Jev image request format is in `https://docs.typesafe.ai/images.md` and `https://docs.typesafe.ai/api.md` (read them; images go in a top-level `assets` map, referenced from `state` by a placeholder).
- **Report:** `scripts/alertness_report.py`, Python 3 standard library only. Reads every `posture-log-*.jsonl` in a folder (default `~/Documents/Claude/jev-sessions/aware-log/`), writes Markdown to stdout. Waits for **40 ratings** and **15 complete tests** unless `--force`.
- **Tests:**
  - package: `cd PostureLogic && swift test`
  - app: `xcodebuild test -project Quant.xcodeproj -scheme QuantNoWatchTests -destination 'id=8E04449A-94EF-4F79-BFCE-71FD480E718C' -parallel-testing-enabled NO`
  - Watch: `xcodebuild test -project Quant.xcodeproj -scheme "QuantWatch Watch App" -destination 'id=03680600-1C85-4A05-9477-F0EC6F591081' -only-testing:"QuantWatch Watch AppTests"`
  - proxy: `cd jev-proxy && npm test`
  - report: `python3 -m unittest discover -s scripts -p 'test_*.py'`
  - All green, **no new warnings**, new logic test-first.
- **Stray files:** `find . -name $'Icon\r' -delete` if a build reports "Multiple commands produce" or CodeSign detritus.

## Review Focus

1. **Looking at the keyboard** reads as looking down, never as turned away, and doesn't feed the look-away sign. Test in Task 1.
2. **No access to Health, or no sleep recorded** (Watch off overnight): the session starts normally and the settings line simply lacks the sleep fields. Test in Task 3.
3. **The proxy is unreachable or Jev refuses the image:** the lunch check logs the failure and tries again at the next slot, never asks Dave, and never blocks anything else. Tests in Tasks 4 and 5.
4. **Lunch confirmed from the tile before Jev spots it:** no more photos that day. Test in Task 5.
5. **A log folder from before part 1** (no ratings, no tests): the report says what it's waiting for and exits cleanly. Test in Task 7.

---

### Task 1: Looking away

**Files:**
- Create: `PostureLogic/Sources/PostureLogic/Engines/HeadTurnShare.swift`
- Modify: `Quant/Models/PostureLog.swift` (`JudgedFrame`, `metricsEvents`, `metricsLine`, new `PostureLogEvent` fields)
- Modify: `Quant/AppModel.swift` (pass head angles and the baseline's into `metricsEvents`)
- Test: `PostureLogic/Tests/PostureLogicTests/HeadTurnShareTests.swift`, `QuantTests/PostureLogLookAwayTests.swift`

**Interfaces:**
- Produces:

```swift
public struct HeadTurnFrame: Equatable, Sendable {
    public let t: TimeInterval
    public let yaw: Float?      // degrees, nil when there are no head angles
    public let pitch: Float?
}
public struct HeadTurnSummary: Equatable, Sendable {
    public let turnedShare: Float, turnedLeftShare: Float, turnedRightShare: Float
    public let lookAways: Int
    public let lookDownShare: Float
    public let headLostShare: Float
}
public struct HeadTurnShare {
    public init(baselineYaw: Float, baselinePitch: Float)
    /// Feeds one present frame; turned stretches carry across windows.
    public mutating func add(_ frame: HeadTurnFrame)
    /// Summarises the frames since the last call and starts a new window.
    public mutating func closeWindow() -> HeadTurnSummary?
}
```

- [ ] **Step 1: Write the failing tests.**
  - `test_aTurnOf25Degrees_isTurned_24IsNot`
  - `test_leftAndRight_splitBySign`
  - `test_chinDown_isLookingDown_notTurned` (yaw 30°, pitch 30° → down, not turned)
  - `test_aThreeSecondTurn_isOneLookAway_countedWhereItEnds` (a turn spanning two windows counts once, in the second)
  - `test_noHeadAngles_isLost`
  - `test_noFrames_givesNil`
  - App: a Front Face metrics line carries the six fields; a window without head angles leaves them nil; the fields are absent from every other line kind.
- [ ] **Step 2: Run** the new tests. Expected: FAIL.
- [ ] **Step 3: Implement.** Head angles come from `pipeline.latestSample` (`headYaw`, `headPitch`; in Front Face they are ARKit's) and the baseline's `headYaw`/head pitch (read `Baseline.swift`; if the baseline has no pitch, add an optional one recorded at calibration and treat a missing one as 0). A new tracker starts at each calibration. Absent and calibrating frames are not fed.
- [ ] **Step 4: Run** package and app suites. Expected: PASS.

---

### Task 2: The look-away sign, and eye signs out of looked-down windows

**Files:**
- Modify: `PostureLogic/Sources/PostureLogic/Models/Alertness.swift` (`AlertnessSign.lookAway`; `AlertnessWindow.turnedShare: Float?`, `lookDownShare: Float?`)
- Modify: `PostureLogic/Sources/PostureLogic/Engines/AlertnessPrompter.swift`
- Modify: `Quant/AppModel.swift` (`alertnessWindow(from:)` fills the new fields; `turnedShare` only in Front Face)
- Test: `AlertnessPrompterTests`, `QuantTests/AlertnessFlowTests.swift`

**Interfaces:**
- Consumes: Task 1's metrics fields.
- Produces: `AlertnessSign.lookAway` (log value `"lookAway"`), and `AlertnessWindow`'s two new optional fields (default nil, so existing call sites compile).

- [ ] **Step 1: Write the failing tests.**
  - `test_turnedShareDoubling_promptsLookAway` (20 min at 0.10, 5 min at 0.30)
  - `test_turnedShareDoubledUnderTheFloor_isSilent`
  - `test_noTurnedShare_neverLooksAway` (nil in every window: the Front (2D) case)
  - `test_lookedDownWindows_areLeftOutOfTheEyeSigns` (long blinks rising only in windows with lookDownShare 0.6 → no prompt)
  - App: a Front (2D) metrics line with a turned share feeds `turnedShare: nil`.
- [ ] **Step 2: Run.** Expected: FAIL.
- [ ] **Step 3: Implement** with the same level, floor, ratio, held and would rules as the slouch sign, and evidence on the prompt line.
- [ ] **Step 4: Run** package and app suites. Expected: PASS.

---

### Task 3: Sleep facts from Apple Health

**Files:**
- Create: `PostureLogic/Sources/PostureLogic/Engines/SleepFacts.swift`
- Create: `Quant/Services/SleepHealthStore.swift`
- Modify: `Quant/AppModel.swift` (read at session start), `Quant/Models/PostureLog.swift` (settings fields)
- Modify: `Quant.xcodeproj/project.pbxproj` — both `INFOPLIST_KEY_NSHealthShareUsageDescription` values become: "Aware reads the water you log in Apple Health to show today's total beside your posture, and last night's sleep for the alertness check."
- Test: `PostureLogic/Tests/PostureLogicTests/SleepFactsTests.swift`, `QuantTests/SleepSettingsLineTests.swift`

**Interfaces:**
- Produces:

```swift
public struct SleepInterval: Equatable, Sendable { public let start: TimeInterval; public let end: TimeInterval }
public struct SleepFacts: Equatable, Sendable {
    public let sleepMinutes: Int
    public let sleepAvg3Minutes: Int?
    public let wakeAt: TimeInterval
    /// nil when there is no main sleep.
    public static func summarise(asleep: [SleepInterval], at now: TimeInterval, calendar: Calendar) -> SleepFacts?
}
// App
protocol SleepHealthStore: AnyObject {
    func requestReadAccess() async throws
    /// Asleep intervals (core, deep, REM, unspecified) overlapping start..<end.
    func asleep(from start: Date, to end: Date) async throws -> [SleepInterval]
}
```

- [ ] **Step 1: Write the failing tests.**
  - `test_blocksUnderAnHourApart_merge` / `test_aGapOfAnHour_splits`
  - `test_theLongestBlockEndingSince6pm_isTheMainSleep`
  - `test_napsUnderThreeHours_neverCount`
  - `test_threeNightAverage_usesNightsThatHaveOne`
  - `test_noSleep_isNil`
  - `test_sleepMinutes_countsAsleepTimeNotTheGaps`
  - App: with a fake store, a session start writes the three fields on the settings line; with access denied or no data, the line has none of them and the session starts; in Off, the store is never asked.
- [ ] **Step 2: Run.** Expected: FAIL.
- [ ] **Step 3: Implement.** Read 4 nights back (enough for the 3-night mean). The settings line is written once the read finishes or fails (a 5 s cap), so a slow Health never holds up the session.
- [ ] **Step 4: Run** package and app suites. Expected: PASS.

---

### Task 4: The proxy's `/lunch` route

**Files:**
- Create: `jev-proxy/src/lunch.ts`
- Modify: `jev-proxy/src/index.ts` (route `/lunch` beside `/classify`), `jev-proxy/README.md`
- Test: `jev-proxy/test/lunch.test.ts`, `jev-proxy/test/index.test.ts`

**Interfaces:**
- Produces: `POST /lunch` with `{"image_base64": string}` → `200 {"eating": number}`; `400` for a bad body, a non-JPEG, or a size outside 280–1568 px a side; `413` over 256 KiB; `429`/`529` passed through; `503` with no key and no upstream call.
- `lunch.ts` exports pure `parseLunchBody(raw): {ok, imageBase64} | {ok:false, error}`, `jpegSize(bytes): {width, height} | null` (read the SOF marker), `buildLunchRequest(imageBase64): object`, `mapLunchAnswer(json): number | null`.

- [ ] **Step 1: Read** `https://docs.typesafe.ai/images.md`, `https://docs.typesafe.ai/api.md` and `https://docs.typesafe.ai/primitives/noul.md`; record in the README which fields you used.
- [ ] **Step 2: Write the failing tests** (vitest): body parsing; a tiny real JPEG's size read from its SOF; sizes outside the limits rejected; the built request has one Noul question whose instructions ask "Is the person in this photo eating a meal right now?" with the image referenced from `state`; the upstream call carries `TypeSafe-Danger-Zone-Images: true` and the bearer key; `mapLunchAnswer` reads the Noul probability; no key → 503 and no fetch; the rate limiter applies; nothing of the body is logged.
- [ ] **Step 3: Run** `npm test`. Expected: FAIL.
- [ ] **Step 4: Implement.**
- [ ] **Step 5: Run** `npm test` and `npm run check` (a dry-run build, no deploy). Expected: PASS.

---

### Task 5: The lunch check on the phone

**Files:**
- Create: `PostureLogic/Sources/PostureLogic/Engines/LunchCheck.swift`
- Create: `PostureLogic/Sources/PostureLogic/Services/JevLunchClient.swift` (beside `JevClient`, same transport protocol)
- Create: `Quant/Services/LunchPhoto.swift` (frame → 280-px JPEG)
- Modify: `Quant/AppModel.swift`, `Quant/Models/PostureLog.swift`, `Quant/Views/CalibrationSettingsView.swift`
- Test: `PostureLogic/Tests/PostureLogicTests/LunchCheckTests.swift`, `JevLunchClientTests.swift`, `QuantTests/LunchPhotoTests.swift`, `QuantTests/LunchCheckFlowTests.swift`

**Interfaces:**
- Produces:

```swift
public struct LunchCheck {
    public init(calendar: Calendar = .current)
    public var memory: Memory   // Codable: the day, photos today, confirmed today, pausedUntil — persisted like the prompter's
    /// Whether to take a photo now.
    public mutating func shouldCheck(at t: TimeInterval, present: Bool, testRunning: Bool) -> Bool
    public mutating func answered(_ eating: Bool, at t: TimeInterval)   // Yes confirms the day; No pauses 30 min
    public mutating func confirmed(at t: TimeInterval)                  // the Lunch tile
}
public struct JevLunchClient {
    public init(endpoint: URL, transport: JevTransport)
    public func isEating(jpeg: Data) async throws -> Double
}
enum LunchPhoto { static func jpeg(from pixelBuffer: CVPixelBuffer, orientation: CGImagePropertyOrientation) -> Data? }
```

  App: `@Published var lunchCheckEnabled: Bool` (key `com.quant.lunchCheckEnabled`, default false). Log: `kind "lunchCheck"` with `eating` (probability) and value `"asked"` / `"below"` / `"failed"`; `kind "lunch"` with value `"yes"`, `"no"`, `"unanswered"` or `"tile"`, dated at the photo (or the tap for the tile).

- [ ] **Step 1: Write the failing tests.**
  - `LunchCheck`: any time of day (no window); one per 10 minutes; 60 a day; nothing after Yes or the tile; No pauses 30 minutes; nothing while absent or testing; a new day resets; memory round-trips.
  - `JevLunchClient`: posts `{"image_base64": …}` to `<endpoint>/lunch`; reads `eating`; maps 429/503 to errors.
  - `LunchPhoto`: a 1280×720 buffer becomes a JPEG 280 px on its short side, oriented upright.
  - Flow: off by default sends nothing; on, a check at ≥ 0.7 sends the Watch question and logs `asked`; under 0.7 logs `below`; a transport error logs `failed` and the next slot tries again; Yes / No / unanswered are logged and update the check; the Lunch tile mark confirms the day.
- [ ] **Step 2: Run.** Expected: FAIL.
- [ ] **Step 3: Implement.** Take the photo from the latest camera frame the pipeline saw (Front Face: the ARFrame's captured image; Front (2D): the capture buffer), off the main thread. The endpoint is the same proxy base URL `JevClient` uses. The settings row reads "Lunch check (sends a photo)" with a footnote: "While Aware is watching, it sends a small photo to your Jev proxy every 10 minutes until it spots lunch. Nothing is kept."
- [ ] **Step 4: Run** package and app suites. Expected: PASS.

---

### Task 6: "Eating lunch?" on the Watch

**Files:**
- Create: `QuantWatch Watch App/LunchRemote.swift`
- Modify: `QuantWatch Watch App/WatchSessionDelegate.swift`, `QuantWatch Watch App/NudgeMessage.swift`
- Modify: `Quant/Services/WatchConnectivityService.swift`, `Quant/AppModel.swift`
- Test: `QuantWatch Watch AppTests/LunchRemoteTests.swift`, `QuantTests/LunchWatchTests.swift`

**Interfaces:**
- Produces (golden copies on both sides):
  - phone → Watch: `["type": "lunchQuestion", "open": Bool, "id": Double, "sentAt": Double]`
  - Watch → phone: `["type": "lunchAnswer", "answer": "yes" | "no", "id": Double, "at": Double]`
  - Watch: category `"lunch"`, title "Eating lunch?", actions `yes` ("Yes") and `no` ("No"); a late open (> 120 s) is dropped like the alertness prompt.
- The phone sends `open:false` only when the question expires unanswered (5 minutes).
- Delivery uses part 1's held/queued path (`sendToPhoneOrQueue`), so a wake never loses an answer.

- [ ] **Step 1: Write the failing tests** for both sides' messages, the category, the late drop, and the phone's handling (yes / no / unknown id / late).
- [ ] **Step 2: Run.** Expected: FAIL.
- [ ] **Step 3: Implement** on the seat question's and alertness prompt's pattern; register the third category beside the other two.
- [ ] **Step 4: Run** app and Watch suites. Expected: PASS.

---

### Task 7: The two-week report

**Files:**
- Create: `scripts/alertness_report.py`, `scripts/test_alertness_report.py`
- Modify: `README.md` (how to run it; test counts)

**Interfaces:**
- `python3 scripts/alertness_report.py [FOLDER] [--force]` → Markdown on stdout.
- Pure functions, tested: `load_events(folder) -> list[dict]` (every line, sorted by `t`, bad lines skipped and counted), `ratings(events)`, `tests(events)` (complete ones, with `meanSpeed` and `promptID`), `windows_before(events, t, minutes)` (metrics lines in `[t − minutes·60, t)`, leaving out `value` `"test"`/`"absent"`/`"calibrating"`), `summarise(...)`.

The report's sections (spec §6), each stating how many ratings or tests it rests on:
1. **Counts:** prompts by kind (sign-led per sign, random, would, held), answered / unanswered / dropped, ratings by value and source (prompt or self-started), tests complete / incomplete / declined (Not now vs timeout), test pauses resumed uncalibrated.
2. **Signals before ratings:** for each signal (slouched share, long blinks per minute, yawns, turned share, look-aways, lookDownShare, movement, head size, sinceBreak), its mean over the 5 and the 15 minutes before Sharp/OK ratings vs before Fading/Sleepy ratings.
3. **Signals before tests:** the same, split into Dave's faster and slower halves of complete tests by `meanSpeed`.
4. **Dip times:** ratings and test speed by hour of day and by time since a break (0–30, 30–60, 60–90, 90+ minutes).
5. **Sleep and lunch:** ratings and test speed on days below vs at or above his median `sleepMinutes`; before vs after the day's confirmed lunch.
6. **Jev's lunch guesses:** each check's probability against the answer (yes / no / unanswered), and how many tile confirmations it missed.
7. **Prompt lines:** how often each sign's would line fired, to tune the lines.

- [ ] **Step 1: Write the failing tests** (`unittest`) on small synthetic logs: sorting and bad lines; the window helper's exclusions; the faster/slower split; the hour and break buckets; Review Focus 5 (no ratings or tests → "Waiting for 40 ratings (0 so far) and 15 complete tests (0 so far)"; exit code 0); `--force` produces every section even with little data.
- [ ] **Step 2: Run.** Expected: FAIL.
- [ ] **Step 3: Implement.** No third-party packages.
- [ ] **Step 4: Run** the tests, then the script once on the real folder `~/Documents/Claude/jev-sessions/aware-log/` (read-only) and once with `--force`, and paste the first lines of each into the report file.
- [ ] **Step 5: Update `README.md`** with a short "Alertness report" section and the new test counts (package, app, Watch, proxy, report).
