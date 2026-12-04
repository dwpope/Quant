# Aware

[![PostureLogic Tests](https://github.com/dwpope/Quant/actions/workflows/tests.yml/badge.svg)](https://github.com/dwpope/Quant/actions/workflows/tests.yml)
[![App Tests](https://github.com/dwpope/Quant/actions/workflows/app-tests.yml/badge.svg)](https://github.com/dwpope/Quant/actions/workflows/app-tests.yml)
[![Jev Proxy](https://github.com/dwpope/Quant/actions/workflows/jev-proxy.yml/badge.svg)](https://github.com/dwpope/Quant/actions/workflows/jev-proxy.yml)
[![Secrets Guard](https://github.com/dwpope/Quant/actions/workflows/secrets-guard.yml/badge.svg)](https://github.com/dwpope/Quant/actions/workflows/secrets-guard.yml)

A real-time posture monitoring iOS app that uses the front camera and Apple's Vision framework to track body positioning and nudge you when you slouch. **All detection, scoring and nudging runs on-device.** Two optional experiments, both **off by default**, send data off the phone: one sends derived posture numbers to a cloud classifier, and the eating check sends a small photo — see [Privacy and network](#privacy-and-network).

(Codebase is internally named Quant — repo, Xcode project, and source folders still use that name; only the user-facing app brand is "Aware".)

Built with SwiftUI, ARKit, and Vision. Targeting iOS 17+.

## What It Does

Aware sits on your desk (phone on a stand) and watches your upper body through the front camera. It continuously compares your posture against a personal baseline you calibrate at the start of each session.

**Upright or on its side** — With the *Front (2D)* camera the stand can hold the phone either way. On its side the picture turns with it and takes in about 1.8 times as much across the desk; the posture lines read the same, as the keypoints are measured in the upright picture's units, and turning the phone for longer than 2 seconds asks for a new calibration (a baseline is kept for the way round it was taken, and the posture log gets a `camera` line); lifting it off the stand for a moment doesn't. The panel and the cards sit side by side, and so do the calm view's camera and its calibration. The *Rear (Depth)* and *Front (Face)* cameras don't turn their pictures yet: their frames come as the sensor gives them.

**Posture monitoring** — Tracks six metrics (forward lean, head drop, shoulder sink, shoulder rounding, lateral lean, twist) with a traffic-light state machine that gives you a grace period to self-correct before nudging. Leaning in counts from 6% closer than calibrated: sitting well at the keyboard reads 2–5%, since reaching for it brings the shoulders toward the camera. A nudge comes after a minute of slouching, added up: brief sit-ups or reaches pause the count, and sitting well for 30 seconds resets it. A slouch left uncorrected after its nudge is nudged again every minute it goes on (Settings → Thresholds → Repeat While Slouched); sitting well for 30 seconds, leaving the desk, or a break of over a minute ends it, so the next slouch gets its own nudge after its own minute. The 5 seconds the app takes to be sure you've sat up count as sitting well, so a repeat can't come just after you've sat up. With nobody in view the app says you're away and nothing counts. A posture log (a line per change in posture, nudge decision and task mode, a line a minute while nothing changes, and how each nudge reached the Watch; replays aren't logged) can be exported from the panel to read back a real-use hour. A card on the main screen shows today's posture as a band (full height and green while sitting well, lower and yellow while slouching, lower still and red while still slouching, a grey sliver while away, a mark at each nudge) with the share of time sat well, refreshed every 30 seconds; tap it for the day's times and nudges, and earlier days. Every store keeps a file a day on the phone; the app scans them at launch, mentions data older than 30 days on the main screen, and Settings → Stored Data shows what's kept and deletes data older than 7, 30 or 90 days (never today's). An hourly cap is available in settings (off by default), and nudges can be silenced for 30 minutes to 2 hours from the phone's bell button or the Watch. On the Watch a nudge shows its line as a banner even with the Aware app open, and plays its own taps rather than a notification's: rising taps for a slouch, one more each time it's repeated (up to four), and three clicks for a head held turned. watchOS only plays its built-in taps, and only while the app runs; a closed app's nudge arrives as a notification with the system's tap. Taps that would play more than a second late (the app was suspended with them still to come) are dropped rather than played for a nudge long gone. The top of the Watch app shows your posture as the phone sees it, in the same words as the phone: sitting well, slouching (yellow), still slouching (red, once it's long enough to nudge), each with how long, head turned, or away, with a countdown to the nudge ("nudge in 0:42") while one is coming. When the phone's camera has stopped (too hot, interrupted) it says "Camera paused" rather than showing the last posture as now. The phone sends it within a second of a change while the Watch app is open, and again every 15 seconds; after 45 seconds with nothing the Watch says it's waiting for the iPhone rather than showing an old posture as now. Opening Aware on the Watch keeps it running for the next hour (a physical-therapy extended runtime session), so nudges arrive the moment they're sent; near the hour a notification asks for a tap to keep going. If watchOS doesn't answer a start within 15 seconds, the Watch says so and offers the button again. A nudge sent while the app isn't running wakes it and arrives as a notification, which watchOS can delay. The Watch reports when each nudge arrived, and the posture log shows how late it was. Shoulder sink catches sinking down in the chair, where the head and shoulders drop together and nothing else changes. Leaning back against the backrest lowers the shoulders too, so with the shoulders 12.5% or more further back (and the head facing ahead) head drop doesn't count and only a sink of +0.11 or more does, which is a slumped recline (hips slid forward) rather than a lean back; and head drop doesn't count once the shoulders are 5% back, since watching the screen while leaning back tips the head too.

**Head-turn nudge** — Working on a second screen off to the side twists the neck, and holding it gets uncomfortable. A head turned past 45° while the shoulders still face the phone, held for 30 seconds, gets its own nudge: turn the chair to face that screen. From the moment it turns, the phone's posture card says "Head turned" where it says "Slouching", as the Watch and the calm view do (while sitting well; a slouch is shown first). Turning the chair narrows the shoulders in view, which is how the app tells a turned chair from a turned neck. A turned head reads the shoulders wider and a turned chair shifts them sideways, so neither counts as leaning in or leaning sideways while turned. Turns are measured from where you looked while calibrating, and the panel asks you to move the phone if that was more than 20° to one side: every posture rule assumes the phone is in front of you. It shares the slouch nudge's hourly cap; a head still turned after its nudge is nudged again after 10 minutes, and that wait ends when you turn back, since sitting well doesn't untwist a neck. A head-turn nudge in the middle of a slouch leaves the slouch's repeats as they were: once you turn back, the next is a minute later with one more tap. Every nudge shows its own one-line advice on the Apple Watch.

**Hydration** — A card under the posture band shows today's water from Apple Health against a 2 L goal: the total rising over the same span as the posture band, a dashed pace line (0 at 09:00, rising to 1.5 L at 17:00), the away stretches shaded grey, and when you last drank. It asks for Health access the first time it shows, keeps up with drinks logged elsewhere (the Home Screen shortcut, the Health app) without a relaunch, and says plainly when Health is off. Tap it for today's drinks: add one, or change or delete one Aware saved; drinks from Shortcuts or other apps are changed in the Health app. The calm view shows the same in a line. There are no reminders. The camera's sip counting was removed (it couldn't tell how much you drank); a load-cell coaster that weighs your bottle comes next.

**Alertness experiment** — A two-week experiment (Settings → Alertness check): in Prompt the Watch asks now and then how alert you are (Sharp, OK, Fading, Sleepy; its tiles take a rating any time) and the phone sometimes offers a short reaction test; Log only notes when it would have asked. The posture log adds what might go with feeling sharp or fading: long blinks and yawns, looking away from the screen (logged in every camera mode; only Front (Face) can prompt on it), last night's sleep from Apple Health, and, with the eating check on, when you're eating. `scripts/alertness_report.py` reads it back (see [Alertness report](#alertness-report)).

**Thermal adaptation** — Frame rate scales dynamically with device temperature (10 → 5 → 2 FPS), with full pause at critical thermal state (the camera stops too, and starts again once the phone cools; switching camera in the meantime waits for it), so the phone doesn't overheat during long sessions.

## Privacy and network

**Everything that actually judges your posture runs on your device.** Pose detection, the five
posture metrics, the state machine and the nudge decisions all execute locally, with no network
call and no account. That is the app as shipped and as used. The camera's video stays on the
phone and isn't saved; only the eating check below, when on, sends a still from it. Apple Health is used on the phone only: water
is read and written (today's drinks for the hydration card, and the drinks you add or change there), and, for the alertness
check when it isn't Off, sleep is read (the last few nights, never written). The posture log stays
on the phone unless you choose a folder for it (Settings, Posture Log): each day's file is then
copied there as it's written, to your own iCloud Drive for example. Off until you choose one. Both apps carry a privacy manifest (`PrivacyInfo.xcprivacy`) giving the
App Store's required reasons for the APIs they use: settings in UserDefaults, file dates for
Stored Data, and the uptime clock that times camera frames. It declares no tracking and no data
collected, which holds while the Jev classifier and the eating check below are both off; an App Store build that keeps the
toggle would need to declare what it sends.

There are two exceptions, both opt-in:

**The Jev classifier (experimental, off by default).** A toggle in the debug HUD labelled *Jev
classifier* (tap the chevron beside *Recalibrate* if the panel is collapsed) enables an experiment that asks a cloud model to classify posture, so its answers can
be compared against the on-device thresholds. It is **false on every launch** and nothing is sent
unless you turn it on and tap *Classify now*, or *Classify* on the Apple Watch's *Jev capture* screen. The watch can trigger a capture but cannot turn the classifier on. It never drives a nudge — the on-device engine
remains the only thing that does.

When it is enabled, each classification sends **ten derived numbers** (head yaw/pitch/roll, a
torso angle, and six calibration-relative deltas, including how far the shoulders have sunk in the
frame) plus a tracking-quality label and the camera mode. **The classifier sends no image, video or audio** — there is no imagery in its payload at
all; the eating check below is the one thing that sends a photo. Those numbers go to a Cloudflare Worker under this project's control, which forwards **eight**
of them and the tracking label to [TypeSafe](https://typesafe.ai)'s Jev API in the United States.
It drops the torso angle, the torso-lean delta and the camera mode, which never varied across
five device sessions. TypeSafe states it does not train
on submitted input, and its retention is open-ended unless a zero-retention agreement is in place.
The API credential lives only in the Worker's environment and is never present in the app.

Enabling it also records each comparison locally, as
`jev-comparisons-YYYY-MM-DD.json` in the app's private Documents directory: the exact payload
sent, the calibration baseline it was relative to, both verdicts, and your adjudication. These
files are sandbox-private and are not shared anywhere, but they are included in device backups and
are not pruned automatically.

**The eating check (off by default).** When you turn it on, the camera's video still stays on the phone, but a small still (280 pixels on its short side) is sent, at most once every 10 minutes, to your own Jev proxy, which forwards it to TypeSafe's Jev to ask whether you're eating. Nothing is kept on the phone or the proxy: the photo is never saved or logged, only the answer.

If you would rather none of this exist in your build, leave the toggle alone (the eating check is likewise off by default, and Settings → Eating check (sends a photo), the switch just below Alertness check, turns it off) — or remove
`Quant/Models/JevComparisonStore.swift`, the Jev block in `Quant/AppModel.swift` and the Jev
section in `Quant/Views/DebugOverlayView.swift`, which is the whole of it.

## Architecture

```
PostureLogic/          ← Pure Swift Package, no UIKit/SwiftUI/ARKit
├── Pipeline.swift     ← Central orchestrator: frame → pose → metrics → state → nudge
├── Engines/           ← PostureEngine, NudgeEngine, MetricsEngine, etc.
├── Models/            ← Value types: PoseSample, Baseline, PostureState
├── Protocols/         ← PoseProvider, DebugDumpable, engine protocols
├── Services/          ← PoseService, DepthService, PoseDepthFusion, ThermalMonitor
└── Testing/           ← MockPoseProvider, TestScenarios (shipped in-package)

Quant/                 ← iOS app target
├── AppModel.swift     ← ViewModel hub: wires Pipeline to camera, UI, persistence
├── Views/             ← CalibrationView, DebugOverlay, CalmScreen, etc.
├── Views/Visualization/ ← 3D posture visualization (RealityKit figure, ARKit face-tracked head)
├── Services/          ← ARSession, FrontCamera, WatchConnectivity, AudioFeedback
└── Models/            ← PostureTimeline, StoredData, JevComparisonStore

QuantWatch Watch App/  ← watchOS companion
```

**~59,700 lines of Swift** across 340 files, tests included (tracked `.swift` files plus the new untracked ones, counted with `wc -l`). All tests pass: **951** in the `PostureLogic` package (`cd PostureLogic && swift test`, 2 of them skipped), **798** in the app target and **209** in the Watch app (commands below), plus **88** for the Jev Worker (`cd jev-proxy && npm test`) and **24** for the alertness report (`python3 -m unittest discover -s scripts -p 'test_*.py'`).

## Technical Decisions

### Pure-logic Swift Package separation

All detection logic lives in `PostureLogic` — a Swift package with zero platform dependencies. The entire pipeline (state machines, signal processing, threshold evaluation) can be tested with `swift test` on macOS in seconds, no simulator required. This means CI runs are fast and every engine is independently testable with mock injection.

### Protocol-oriented engine design

Each engine conforms to a protocol (e.g. `PostureEngineProtocol`, `NudgeEngineProtocol`) and implements `DebugDumpable`, which exposes a `debugState: [String: Any]` dictionary for runtime inspection. This enables mock injection in tests and powers the debug overlay without coupling to engine internals.

### Traffic-light state machine with hysteresis

The `PostureEngine` transitions through good → drifting → bad states using time accumulation, not instantaneous threshold crossing. The drifting state acts as a buffer (default 60s) so the system doesn't nag on momentary slouches. Accumulated drift time freezes when tracking quality drops, preventing false alarms from camera occlusion.

### Combine fan-out for observation distribution

`Pipeline` publishes every pose observation via a `PassthroughSubject`, so a new consumer (a future ML model, say) can subscribe without the Pipeline importing or referencing it; `AppModel` would wire the subscription. Nothing subscribes at present: the camera's sip detection, its first consumer, was removed in November 2026.

### Frame throttling with thermal adaptation

ARKit delivers 60 FPS but Vision body pose detection is expensive. A timestamp-based throttle in `Pipeline` runs detection at ~10 FPS, dynamically adjusted by `ThermalMonitor` (down to 2 FPS at serious thermal state, full pause at critical). This prevents ARFrame retention from causing memory spikes.

### Tracking quality with temporal smoothing

A 3-frame majority-vote window with hysteresis thresholds prevents single-frame Vision detection flickers from triggering false absence detection or freezing the posture engine. At 10 FPS, this adds ~300ms of latency — imperceptible in practice.

## Running

Open `Quant.xcodeproj` in **Xcode 26 or newer** and run on a physical device. The PostureLogic package resolves automatically.

Xcode 26 is a hard floor, not a recommendation: twelve classes declare `nonisolated deinit` (which keeps Swift's MainActor isolated-deinit back-deploy shim out of XCTest's dealloc path, where it corrupts the heap). That needs Swift 6.2. On Xcode 16 the build stops at the first of them with `'isolated' deinit requires frontend flag -enable-experimental-feature IsolatedDeinit`.

### Tests

```bash
# PostureLogic unit tests (pure Swift, no simulator)
cd PostureLogic && swift test

# Full Xcode test suite (requires iOS simulator)
xcodebuild test -project Quant.xcodeproj -scheme QuantNoWatchTests \
  -destination 'platform=iOS Simulator,name=iPhone 17'

# Watch app tests (requires a watchOS simulator; any Apple Watch model works)
xcodebuild test -project Quant.xcodeproj -scheme "QuantWatch Watch App" \
  -destination 'platform=watchOS Simulator,name=Apple Watch Series 11 (46mm)' \
  -only-testing:"QuantWatch Watch AppTests"
```

If a simulator name matches more than one device, pass `id=<UDID>` instead (`xcrun simctl list devices`). On a simulator that has never been granted camera access, the app suite waits forever behind the permission alert, so grant it once first: `xcrun simctl privacy <UDID> grant camera net.davepope.Quant`.

Test coverage includes unit tests for each engine in isolation, integration tests wiring multiple engines via Pipeline, golden recording replay tests for deterministic output verification, long-run stability tests, Codable migration tests for backward compatibility and model value tests for core types (TrackingQuality, DepthConfidence, Baseline, PostureState).

### Alertness report

`python3 scripts/alertness_report.py [FOLDER] [--force]` reads every `posture-log-*.jsonl` in FOLDER (default `~/Documents/Claude/jev-sessions/aware-log/`) and prints Markdown: counts, the signals before ratings and tests, dip times, sleep and eating effects, Jev's eating guesses and the prompt lines. Looking away is read from Front (Face) windows only. It prints "Waiting for 40 ratings … and 15 complete tests …" until there is enough; `--force` writes every section anyway. Python 3 standard library only; its tests run with `python3 -m unittest discover -s scripts -p 'test_*.py'`.

### CI

Four workflows run on every push and PR to `main`, each path-filtered so it only fires when the code it covers changes:

- **PostureLogic Tests** (`tests.yml`) — `swift test` on the package, macOS 15 runner, no simulator, about 90 seconds. Fires on `PostureLogic/**`.
- **Jev Proxy** (`jev-proxy.yml`) — `tsc --noEmit` then `vitest` for the Cloudflare Worker, plus a `wrangler deploy --dry-run` bundle check. Ubuntu, no Apple toolchain. Fires on `jev-proxy/**`.
- **Secrets Guard** (`secrets-guard.yml`) — runs `scripts/secrets-check.sh`, the same script the pre-push hook runs, on **every** branch with no path filter. A credential can arrive via any commit.
- **App Tests** (`app-tests.yml`) — two jobs, each uploading its result bundle on every run. One runs the full `QuantNoWatchTests` suite through `xcodebuild test` on an iOS simulator. The other runs the Watch app's tests on a watchOS simulator: the phone and the Watch each keep a copy of the Jev remote's message format, and only both suites together guard it. Fires on `Quant/**`, `QuantTests/**`, `Quant.xcodeproj/**`, `PostureLogic/**` and the two `QuantWatch Watch App*` folders. The package is deliberately included: a change there can compile cleanly and still invalidate an app test, which is exactly how two stale visualization tests reached `main`.

See the badges at the top of this README for current status.

## Supported Operating Range

- **Distance:** 0.5 – 1.5 m (optimal 0.7 – 1.0 m)
- **Horizontal angle:** ±15° from centre
- **Lighting:** ambient light, avoid strong backlight

## License

All rights reserved. This repository is publicly visible for reading, but no licence to use, copy, modify, or distribute the code is granted.
