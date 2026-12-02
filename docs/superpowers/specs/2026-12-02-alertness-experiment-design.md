# Alertness experiment: design

Dave's conversation, 2026-11-30 to 12-02. Dave's decisions are marked as his; the rest are "our call".

Research behind it (both in `reports/`, uncommitted):
- `Camera drowsiness signs for desk work.md`
- `Short reaction tests and sleep forecasts.md`

This follows `2026-11-27-tiredness-front-face-design.md`, which built the log-only face signals (pushed as `20ae822`). Its "After this" section promised a design for the warning. This is that design, changed by the research.

## Why

Dave wants **a warning before his focus drops**. The research found that no measure anyone has tested can read one rested person's mild dip at one moment:

- The camera eye signs are backed only for strong sleepiness in sleep-deprived people, and none has a measured lead time.
- A reaction test under 3 minutes has no validation against sleepiness.
- Sleep forecasts predict the average person, not one person's afternoon.

What the research does support:

- People differ more than tiredness moves any signal, and those differences are stable. So a **personal** pattern, learned over many days, is the workable route.
- Short breaks reduce how tired people feel.
- A person's own rating is at least as sensitive as the eye measures.

So this build is **a personal experiment**. It collects Dave's ratings and reaction tests alongside every cheap signal for about two weeks, then shows which signals track his dips and at what times of day they cluster. The warning itself is designed afterwards, from that evidence.

## Decisions

- **Do the reaction tests** (Dave: "doing the tests is good to add empirical evidence").
- **The Watch buzzes to start a test; the test runs on the phone, with a light on the screen as the signal** (Dave wants the buzz for attention and finds the phone easier; the research has no validation for a buzz as the thing reacted to, or for any Watch test).
- **Prompts from the first build** (Dave: "warn from the start on the premise it will allow me to fine tune the measures"). In this build a prompt asks for a rating or a test; it doesn't claim he is tired.
- **Work every idea from the 12-02 list into the design, except two** (Dave):
  - no Mac app: it's a work MacBook
  - no Coffee mark: he doesn't drink it
- **Eating is spotted by Jev from a photo and confirmed on the Watch** (Dave, 12-02: first lunch, then any eating, since he eats at odd hours and has muesli at his desk too).
- **Tests are 3 minutes, 4 a day to start** (Dave, 12-02).
- **Approved by Dave 2026-12-02,** before the move of the test to the phone, which he then chose.
- **All camera modes**, strongest in Front Face (Dave asked for all modes).

## Approaches considered

- **A. A warning on camera eye signs against the first 15 minutes of the session.** The original plan. The research doesn't back it as an early warning, and it works only in Front Face.
- **B. A sleep forecast shown each morning.** It's the only method that looks ahead, but it's inaccurate for one person and risks making him feel tired by suggestion.
- **C. A personal experiment: log every cheap signal, label with ratings and tests, let the data choose. Chosen.** It costs Dave about two weeks of prompts. It is the only route the research supports for one person.

## What the build does

### 1. Ratings (the main measure)

- **A four-step rating on the Watch:** Sharp, OK, Fading, Sleepy. Our call: four steps fit one screen and one tap.
- **Asked first, always.** A prompt shows the rating before anything else, so nothing the app says can push the answer.
- **Prompted** by the rules in section 4. Dave can also rate at any time from the Watch's second screen.
- **The existing Tired and Yawn tiles stay** on the first screen.

### 2. Reaction test

- **On the phone** (Dave, 12-02: he takes it off its stand, which he expects to be easier than the Watch). Reaction tests have been validated on phones and none on a smartwatch.
- **How it starts:** the Watch buzzes and takes the rating, then says "Test ready on your phone". Dave picks the phone up and taps Start, or dismisses it on either device.
- **3 minutes,** a light on the screen every 1 to 4 seconds at random, about 60 signals; he taps anywhere on the screen as fast as he can. This is the shortest length the research validated. A setting offers 3 or 5 minutes; changing it restarts his baseline.
- **Logged per test:** each response time, mean speed (1 ÷ response time), the slowest 10%, false starts, and signals with no tap within 2 seconds. The line for a "slow" response is set in the report from Dave's own spread, not fixed at 500 ms.
- **An interrupted test** (fewer than 20 responses, or the app leaves the foreground) is logged as incomplete and doesn't use up one of the day's tests.
- **Which prompts carry a test:** chosen at random, whatever the rating was, so fast and slow tests can be compared fairly. The test comes straight after the rating and before any break suggestion.
- **Dave can start a test himself** from the phone. It's logged as self-started and doesn't count towards the day's limit.
- **Read as a running average against his own normal,** never as one verdict. The phone shows only "Logged" afterwards: no score.
- **Frequency:** up to 4 a day (Dave, 12-02; a setting offers 3, 4 or 5) for the first 14 days that have a session, then up to 2 a week. A setting can restart the 14 days.
- **Timing accuracy:** touchscreen delay is steady enough for comparing Dave with Dave on the same phone. Results are not comparable with published numbers, and the design never claims they are.

**The phone is also the camera,** so a test interrupts the session:

- **From Start until the phone is back and recalibrated,** Aware judges no posture, sends no nudges, runs no seat check and counts nothing towards the signs. The log marks the stretch as `test`.
- **The front camera still sees his face in his hand.** In Front Face the eye readings carry on through the test and are logged, so a slow response can be read as eyes open or eyes closed. Our call; if tracking in the hand is poor, the readings are simply missing.
- **Afterwards** the phone says "Put me back on the stand". When it has been still for 5 seconds, Aware recalibrates, with the usual "Sit well" cue, because the stand position will have shifted slightly.
- **Each sign's "session level so far" restarts** at that recalibration, and no sign can lead a prompt for 15 minutes after it, as at a session's start.
- **The comparison the report makes is unharmed:** it uses the 5 and 15 minutes before each test.

### 3. Signals logged (no new prompts by themselves)

Already logged in every mode: time since a break, movement, the posture readings, head size and head pitch. Already logged in Front Face: eye-closure share, long blinks, yawns, head distance.

New:

- **Looking away:** per 10-second window, the share of time the head is turned to the side and the count of turns of 3 seconds or more. "Turned" is measured against where his head points at calibration.
  - **Dave uses a second screen for secondary content** (his answer, 12-02), so some turning is normal work. The sign compares against his own level in the session, which already includes that. Left and right turns are logged separately, so the report can tell the second-screen side from the other.
  - **Looking down is logged separately** and never counts as away: it's usually the keyboard.
  - **Face or body lost while he's present** is logged as its own share, neither away nor attentive.
  - **Front Face** uses ARKit head angles and can lead a prompt. **Other modes** use the existing 2D head yaw, log only: it's too rough to lead a prompt.
- **Sleep facts** (Dave wears his Watch at night), read from Apple Health once at session start: time asleep in the main sleep that ended today (naps left out), the 3-night average, and the wake time. This is a new Health permission; the app reads only water today. Written to the `settings` line. Never shown as a prediction. If Health access is refused or there's no data, the fields are left out.
- **Eating,** asked for by Dave (12-02): Jev looks at a photo, and the Watch asks him to confirm. He usually eats at his desk, at odd hours, and not only lunch (muesli too), so it is about eating anything, not lunch.
  - **When a photo is taken:** at any time of day during a session, while he's present and no test is running, at most one every 10 minutes and 60 a day.
  - **What is sent:** one still from the camera Aware is already using, shrunk to 280 pixels on the short side, through the existing proxy. The photo is not saved on the phone, in the log or in the proxy.
  - **The question to Jev:** one yes-or-no judgement, "Is the person eating?". At a probability of 0.7 or more (a first guess), the Watch buzzes with "Eating?" and Yes / No.
  - **After Yes,** an eating line is logged at the photo's time and no photo is sent for 60 minutes. **After No,** no photo for 30 minutes.
  - **The log records** each probability and each answer, never the photo.
  - **Its own switch, off by default,** separate from the Jev posture switch: until now only numbers have left the phone, and this sends a picture of Dave at his desk.
  - **Jev's image reading is preview quality** by TypeSafe's own description (docs read 12-02), and its request format may change. If the check fails or is off, nothing breaks.
  - **An Eating tile** on the Watch's second screen (it was "Lunch") is the manual route.
- **Posture as a tiredness sign needs no new logging.** Minutes from a break to the first slouch, and slouched share per 10 minutes, come from the existing lines.

### 4. When the Watch prompts

- **Only during a session,** and never while Dave is away or within 5 minutes of his return.
- **Two kinds, about half each:**
  - **Sign-led:** a sign has risen for 5 minutes against his own level earlier in the session. No sign can lead a prompt in a session's first 15 minutes.
  - **Random:** at a random moment, for comparison. Without these, the data can't show what the signs miss.
  - The two look identical on the Watch. The log says which kind each was.
- **Signs that can lead a prompt** (first lines are guesses, to be tuned):
  - slouched share over the last 5 minutes at least double his session level so far, and at least 20%
  - Front Face only: turned-away share at least double his session level so far, and at least 20%
  - Front Face only: long blinks per minute at least double his session level so far, and at least 1 a minute; or 2 yawns in 10 minutes
  - after 45 minutes without a break, "double" becomes "one and a half times"; time never prompts alone
- **Gentler lines are logged as would-prompts,** as the seat check does: one and a half times where the line is double.
- **Readings taken while he looks down, or with the face poorly tracked, are left out** of the eye signs.
- **Budget:** at most 3 sign-led and 3 random rating prompts a day, and 1 of either in any 30 minutes. The eating question is outside this budget; test invitations follow section 2 and always come after a rating.
- **An unanswered prompt** expires after 5 minutes, is logged as unanswered and counts against the budget. A prompt that reaches the Watch more than 2 minutes late is dropped and logged. A rating is dated at the tap.
- **After a rating of Fading or Sleepy,** the Watch suggests a short break ("Time for a 2-minute walk?"). This is the only advice in this build.
- **A setting: Off / Log only / Prompt,** as the seat check has. Log only writes would-prompts and sends nothing.

### 5. What Dave sees

- Facts only: the rating screen, the test, "Logged", and the break suggestion.
- **Never:** a forecast, a tiredness score, a colour grade, a streak, a test result, or "you seem tired".

### 6. The report after two weeks

- Built from the posture logs in `~/Documents/Claude/jev-sessions/aware-log/`.
- **For each signal:** how it differs between Sharp/OK and Fading/Sleepy ratings, and between fast and slow tests, in the 5 and 15 minutes before each.
- **Dip times:** ratings and test speed by time of day and by time since a break.
- **Sleep and eating:** whether short nights or eating shift the above.
- **Jev's eating guesses** against Dave's Yes and No answers.
- **Honest about counts:** each comparison states how many ratings and tests it rests on. The report waits for at least 40 ratings and 15 complete tests.

## Goals

- After about two weeks, an answer to: which signals, if any, rise before Dave rates himself Fading or Sleepy or tests slow; and when his dips cluster.
- Prompts are few enough that he keeps answering them.
- No change to posture lines, nudges or the seat check.

## Non-goals

- A tiredness warning. It comes after the report, as its own design.
- A fitted sleep-forecast model. The sleep facts are logged so one can be tried on the log later.
- Anything on the Mac.

## Anti-goals

- **The app makes Dave feel tired by suggestion.** Hence the rating first, and no forecasts, scores or verdicts.
- **Prompts pile up and get ignored.** Hence the budget.
- **A single test or reading is treated as a verdict.**
- **It breaks Front (2D) or existing logs.** New fields appear only when there's data; existing tests stay green.

## Left to the builder

- The exact look of the rating screen (one Watch screen, no scrolling at 40 mm) and the phone's test screen.
- How the phone knows it is back on the stand and still (device motion is the obvious route).
- How the phone tells the Watch to prompt (the nudge messages are the current pattern) and how answers and test results return and reach the log (the mark messages are the pattern).
- Where the prompt rules live. Our call: a pure, frame-clocked type in PostureLogic, tested like `SeatChangeDetector`.
- The proxy's new route for the photo question (Jev needs the `TypeSafe-Danger-Zone-Images: true` header; PNG or JPEG, 280 to 1568 pixels a side), with the key staying in the Worker as now.
- The look-away angle. Our call: 25° of yaw or pitch from the calibration pose, to be tuned.
- The report's form: a script run over the log folder, or a session with Claude.

## After this

A design for the warning or break prompt itself, using whichever signals and times of day the report supports. If no signal earns it, the fallback is a break prompt at Dave's own dip times.
