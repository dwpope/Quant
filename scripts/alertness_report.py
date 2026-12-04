#!/usr/bin/env python3
"""The two-week alertness report (spec section 6, 2026-12-02).

Reads every posture-log-*.jsonl in a folder and writes Markdown to stdout: what Dave's ratings
and reaction tests say about which signals (blinks, yawns, looking away, slouching, movement,
time since a break) go with feeling sharp or fading. Python 3 standard library only.
Every field is optional: old logs lack most of them.

    python3 scripts/alertness_report.py [FOLDER] [--force]

Without --force it waits until there are 40 ratings and 15 complete tests.
"""
import bisect
import glob
import json
import os
import statistics
import sys
from collections import Counter, defaultdict
from datetime import datetime

DEFAULT_FOLDER = "~/Documents/Claude/jev-sessions/aware-log/"
NEED_RATINGS = 40
NEED_TESTS = 15
MINUTES = (5, 15)
SKIP_VALUES = ("test", "absent", "calibrating")
GOOD_RATINGS = ("sharp", "ok")
BAD_RATINGS = ("fading", "sleepy")
# (field, label, kind): "mean" averages the field; "rate" is events per minute over window seconds.
SIGNALS = [
    ("slouched", "slouched share", "mean"),
    ("longBlinks", "long blinks / min", "rate"),
    ("yawns", "yawns / min", "rate"),
    ("turnedShare", "turned share", "mean"),
    ("turnedLeftShare", "turned left share", "mean"),
    ("turnedRightShare", "turned right share", "mean"),
    ("lookAways", "look-aways / min", "rate"),
    ("lookDownShare", "looking-down share", "mean"),
    ("movementMedian", "movement", "mean"),
    ("headSizeMedian", "head size", "mean"),
    ("sinceBreakMinutes", "minutes since break", "mean"),
]
EYE_SIGNS = ("longBlinks", "yawns")
# Head-angle signals: read from Front Face windows only. Front (2D)'s head angles are rough 2D
# estimates, not the ARKit face's, so its windows would blur the two together (2026-12-02 fix wave).
LOOK_SIGNALS = ("turnedShare", "turnedLeftShare", "turnedRightShare", "lookAways", "lookDownShare")
FRONT_FACE = "frontFace"


def load_events(folder):
    """Every line of every day file, sorted by t. Returns (events, bad line count)."""
    events, bad = [], 0
    for path in sorted(glob.glob(os.path.join(os.path.expanduser(folder), "posture-log-*.jsonl"))):
        try:
            with open(path, encoding="utf-8") as f:
                lines = f.read().splitlines()
        except OSError:
            try:  # iCloud placeholders and busy reads: one retry
                with open(path, encoding="utf-8") as f:
                    lines = f.read().splitlines()
            except OSError as e:
                print(f"warning: could not read {path}: {e}", file=sys.stderr)
                continue
        for line in lines:
            if not line.strip():
                continue
            try:
                e = json.loads(line)
            except ValueError:
                bad += 1
                continue
            if not isinstance(e, dict) or not isinstance(e.get("t"), (int, float)) or "kind" not in e:
                bad += 1
                continue
            events.append(e)
    events.sort(key=lambda e: e["t"])
    return events, bad


def tag_cameras(events):
    """Names each metrics window's camera ("camera") from the last settings line at or before it.
    Windows before any settings line naming a camera are left without one. Returns the events."""
    named = sorted((e["t"], e["camera"]) for e in events
                   if e["kind"] == "settings" and isinstance(e.get("camera"), str))
    times = [t for t, _ in named]
    for e in events:
        if e["kind"] == "metrics" and "camera" not in e:
            i = bisect.bisect_right(times, e["t"])
            if i:
                e["camera"] = named[i - 1][1]
    return events


def ratings(events):
    return [e for e in events if e["kind"] == "rating"]


def tests(events):
    """Complete reaction tests that have a speed."""
    return [e for e in events if e["kind"] == "reactionTest" and e.get("value") == "complete"
            and isinstance(e.get("meanSpeed"), (int, float))]


def windows_before(events, t, minutes):
    """Metrics lines in [t - minutes*60, t), leaving out test, absent and calibrating windows."""
    lo = t - minutes * 60
    return [e for e in events if e["kind"] == "metrics" and lo <= e["t"] < t
            and e.get("value") not in SKIP_VALUES]


def signal_value(field, windows):
    """One signal over some windows, or None when no window carries it."""
    kind = next(k for f, _, k in SIGNALS if f == field)
    if field in EYE_SIGNS:
        windows = [w for w in windows if w.get("lookDownShare", 0) < 0.5]
    if field in LOOK_SIGNALS:
        windows = [w for w in windows if w.get("camera") == FRONT_FACE]
    have = [w for w in windows if isinstance(w.get(field), (int, float))]
    if not have:
        return None
    if field == "slouched":  # seconds slouched in the window: make it a share of it
        have = [w for w in windows if isinstance(w.get(field), (int, float)) and w.get("over")]
        return statistics.fmean(w[field] / w["over"] for w in have) if have else None
    if kind == "mean":
        return statistics.fmean(w[field] for w in have)
    seconds = sum(w.get("over", 10) for w in have)
    return sum(w[field] for w in have) / seconds * 60 if seconds else None


def split_faster_slower(tst):
    """Dave's faster and slower halves of complete tests by meanSpeed (the middle one is slower)."""
    ordered = sorted(tst, key=lambda e: e["meanSpeed"], reverse=True)
    half = len(ordered) // 2
    return ordered[:half], ordered[half:]


def hour_of(t):
    return datetime.fromtimestamp(t).hour


def day_of(t):
    return datetime.fromtimestamp(t).strftime("%Y-%m-%d")


def break_bucket(minutes):
    return "0-30" if minutes < 30 else "30-60" if minutes < 60 else "60-90" if minutes < 90 else "90+"


BUCKETS = ("0-30", "30-60", "60-90", "90+")


def since_break(events, t):
    """Minutes since a break as of t: the last metrics line in the 15 minutes before that has it."""
    for w in reversed(windows_before(events, t, 15)):
        if isinstance(w.get("sinceBreakMinutes"), (int, float)):
            return w["sinceBreakMinutes"]
    return None


def counts(events):
    prompts, closed, rat, declined = Counter(), Counter(), Counter(), Counter()
    ids = set()
    for e in events:
        k, v = e["kind"], e.get("value")
        if k == "prompt" and v == "closed":
            closed[e.get("reason", "?")] += 1
        elif k == "prompt":
            ids.add(e.get("promptID", e["t"]))
            if e.get("reason") == "would":
                prompts["would"] += 1
            elif e.get("reason") == "held":
                prompts["held"] += 1
            elif e.get("reason") == "silenced":  # due while Dave had silenced the app: never sent
                prompts["silenced"] += 1
            else:
                prompts[v] += 1
    for e in ratings(events):
        rat[(e.get("value"), "prompt" if e.get("promptID") in ids else "self-started")] += 1
    ends = Counter()
    for e in events:
        if e["kind"] == "test":
            if e.get("value") == "declined":
                declined[e.get("reason", "?")] += 1
            if e.get("value") == "resumedUncalibrated":
                ends["r"] += 1
    complete = sum(1 for e in events if e["kind"] == "reactionTest" and e.get("value") == "complete")
    incomplete = sum(1 for e in events if e["kind"] == "reactionTest" and e.get("value") == "incomplete")
    return {"prompts": prompts, "closed": closed, "ratings": rat, "declined": declined,
            "complete": complete, "incomplete": incomplete, "resumedUncalibrated": ends["r"]}


EATING_MARKS = ("eating", "lunch")  # "lunch" comes from a Watch on the old build


def eating_events(events):
    """Times Dave confirmed eating: a 'yes' answer, the Eating tile, or a mark 'eating'/'lunch'.
    The tile writes both an eating line and a mark, so confirmations within a minute are one."""
    ts = sorted(e["t"] for e in events
                if (e["kind"] == "eating" and e.get("value") in ("yes", "tile"))
                or (e["kind"] == "mark" and e.get("value") in EATING_MARKS))
    out = []
    for t in ts:
        if not out or t - out[-1] > 60:
            out.append(t)
    return out


ANSWERS = ("yes", "no", "unanswered", "dropped")


def eating_guesses(events):
    """Each eatingCheck's probability against the answer, and the tile confirmations Jev missed.

    The app dates an asked check and every answer to it at the photo's time, and a late yes/no can
    follow an "unanswered" for the same check, so a yes/no wins over "unanswered" or "dropped".
    A failed check has no probability. A tile (or an eating/lunch mark) counts as missed only when
    a check said "below" in the 10 minutes before it: Jev looked and said no."""
    checks = [e for e in events if e["kind"] == "eatingCheck"]
    answers = [e for e in events if e["kind"] == "eating" and e.get("value") in ANSWERS]
    rows = []
    for i, c in enumerate(checks):
        nxt = checks[i + 1]["t"] if i + 1 < len(checks) else float("inf")
        if c.get("value") == "asked":
            mine = [x["value"] for x in answers if c["t"] - 1 <= x["t"] < nxt]
            ans = next((a for a in mine if a in ("yes", "no")), mine[0] if mine else "unanswered")
        elif c.get("value") == "failed":
            ans = "failed"
        else:
            ans = "not asked"
        rows.append((c.get("eating"), ans))
    below_ts = [c["t"] for c in checks if c.get("value") == "below"]
    tiles = [e["t"] for e in events
             if (e["kind"] == "eating" and e.get("value") == "tile")
             or (e["kind"] == "mark" and e.get("value") in EATING_MARKS)]
    taps = []
    for t in sorted(tiles):  # the tile writes an eating line and a mark: one tap
        if not taps or t - taps[-1] > 60:
            taps.append(t)
    missed = [t for t in taps if any(t - 600 <= b <= t for b in below_ts)]
    return {"rows": rows, "tileMissed": len(missed)}


# ---------- formatting ----------

def n(x, d=2):
    return "-" if x is None else f"{x:.{d}f}"


def table(head, rows):
    out = ["| " + " | ".join(head) + " |", "|" + "---|" * len(head)]
    out += ["| " + " | ".join(str(c) for c in r) + " |" for r in rows]
    return out


def group_means(events, groups):
    """Rows of signal means over 5 and 15 minutes before each group's events."""
    rows = []
    for field, label, _ in SIGNALS:
        row = [label]
        for _, evs in groups:
            for m in MINUTES:
                vals = [signal_value(field, windows_before(events, e["t"], m)) for e in evs]
                vals = [v for v in vals if v is not None]
                row.append(n(statistics.fmean(vals)) if vals else "-")
        rows.append(row)
    head = ["signal"] + [f"{name} {m} min" for name, _ in groups for m in MINUTES]
    return table(head, rows)


def section_signals(events, rats, tst):
    out = ["## 2. Signals before ratings", ""]
    good = [e for e in rats if e.get("value") in GOOD_RATINGS]
    bad = [e for e in rats if e.get("value") in BAD_RATINGS]
    out += [f"Rests on {len(rats)} ratings ({len(good)} Sharp/OK, {len(bad)} Fading/Sleepy). "
            "Means of the metrics windows before each rating.", ""]
    out += [looking_away_note(events), ""]
    out += group_means(events, [("Sharp/OK", good), ("Fading/Sleepy", bad)]) + [""]
    faster, slower = split_faster_slower(tst)
    out += ["## 3. Signals before tests", "",
            f"Rests on {len(tst)} complete tests (faster half {len(faster)}, slower half {len(slower)}).", ""]
    out += group_means(events, [("faster", faster), ("slower", slower)]) + [""]
    return out


def looking_away_note(events):
    """Which windows the head-angle rows leave out: every window from a camera other than Front Face."""
    other = Counter(w.get("camera") or "unnamed" for w in events
                    if w["kind"] == "metrics" and w.get("value") not in SKIP_VALUES
                    and w.get("camera") != FRONT_FACE and any(f in w for f in LOOK_SIGNALS))
    left_out = f"{other.pop('front2D', 0)} Front (2D) windows"
    if other:
        left_out += " and " + ", ".join(f"{v} {k}" for k, v in sorted(other.items()))
    return ("Looking away (turned, left, right, look-aways, looking down) reads Front Face windows "
            f"only: {left_out} left out.")


def section_dips(events, rats, tst):
    out = ["## 4. Dip times", "", f"Rests on {len(rats)} ratings and {len(tst)} complete tests.", ""]
    hours = sorted({hour_of(e["t"]) for e in rats + tst})
    rows = []
    for h in hours:
        rs = [e for e in rats if hour_of(e["t"]) == h]
        ts = [e["meanSpeed"] for e in tst if hour_of(e["t"]) == h]
        low = sum(1 for e in rs if e.get("value") in BAD_RATINGS)
        rows.append([f"{h:02d}:00", len(rs), low, len(ts), n(statistics.fmean(ts)) if ts else "-"])
    out += ["By hour of day:", ""] + table(["hour", "ratings", "Fading/Sleepy", "tests", "mean speed"], rows) + [""]
    rows = []
    for b in BUCKETS:
        rs = [e for e in rats if (m := since_break(events, e["t"])) is not None and break_bucket(m) == b]
        ts = [e["meanSpeed"] for e in tst if (m := since_break(events, e["t"])) is not None
              and break_bucket(m) == b]
        low = sum(1 for e in rs if e.get("value") in BAD_RATINGS)
        rows.append([b, len(rs), low, len(ts), n(statistics.fmean(ts)) if ts else "-"])
    out += ["By minutes since a break:", ""] + table(
        ["minutes", "ratings", "Fading/Sleepy", "tests", "mean speed"], rows) + [""]
    return out


def split_stats(label, rs, ts):
    low = sum(1 for e in rs if e.get("value") in BAD_RATINGS)
    share = n(low / len(rs)) if rs else "-"
    return [label, len(rs), share, len(ts), n(statistics.fmean(e["meanSpeed"] for e in ts)) if ts else "-"]


def section_sleep_eating(events, rats, tst):
    out = ["## 5. Sleep and eating", "", f"Rests on {len(rats)} ratings and {len(tst)} complete tests.", ""]
    head = ["group", "ratings", "Fading/Sleepy share", "tests", "mean speed"]
    sleep = {}
    for e in events:
        if e["kind"] == "settings" and isinstance(e.get("sleepMinutes"), (int, float)):
            sleep[day_of(e["t"])] = e["sleepMinutes"]
    if sleep:
        med = statistics.median(sleep.values())
        below = {d for d, m in sleep.items() if m < med}
        at = {d for d, m in sleep.items() if m >= med}
        out += [f"Median sleep {med:.0f} min over {len(sleep)} days with a reading.", ""]
        out += table(head, [
            split_stats("below median", [e for e in rats if day_of(e["t"]) in below],
                        [e for e in tst if day_of(e["t"]) in below]),
            split_stats("at or above median", [e for e in rats if day_of(e["t"]) in at],
                        [e for e in tst if day_of(e["t"]) in at])]) + [""]
    else:
        out += ["No sleep readings in the log yet.", ""]
    eats = eating_events(events)
    if eats:
        def after(e):
            return any(0 <= e["t"] - t < 3600 for t in eats)
        out += [f"Confirmed eating {len(eats)} time{'' if len(eats) == 1 else 's'}.", ""]
        out += table(head, [
            split_stats("within 60 min after eating", [e for e in rats if after(e)], [e for e in tst if after(e)]),
            split_stats("other times", [e for e in rats if not after(e)], [e for e in tst if not after(e)])]) + [""]
    else:
        out += ["No confirmed eating in the log yet.", ""]
    return out


def section_eating_guesses(events):
    g = eating_guesses(events)
    out = ["## 6. Jev's eating guesses", "", f"Rests on {len(g['rows'])} eating checks.", ""]
    if g["rows"]:
        bands = [("0.0-0.3", 0, 0.3), ("0.3-0.7", 0.3, 0.7), ("0.7-1.0", 0.7, 1.01)]
        answers = list(ANSWERS) + ["not asked"]
        rows = []
        for name, lo, hi in bands:
            c = Counter(a for p, a in g["rows"] if p is not None and lo <= p < hi)
            rows.append([name, sum(c.values())] + [c[a] for a in answers])
        failed = sum(1 for _, a in g["rows"] if a == "failed")
        rows.append(["failed (no probability)", failed] + ["-"] * len(answers))
        out += table(["probability", "checks"] + answers, rows) + [""]
    out += [f"Tile confirmations Jev's checks missed (a check said below in the 10 minutes before): "
            f"{g['tileMissed']}.", ""]
    return out


def section_prompt_lines(events):
    woulds = [e for e in events if e["kind"] == "prompt" and e.get("reason") == "would"]
    out = ["## 7. Prompt lines", "", f"Rests on {len(woulds)} would lines.", ""]
    days = {day_of(e["t"]) for e in events if e["kind"] == "metrics"} or {"-"}
    by = defaultdict(list)
    for e in woulds:
        by[e.get("value")].append(e)
    rows = []
    for sign, es in sorted(by.items(), key=lambda kv: str(kv[0])):
        ratio = [e["signRatio"] for e in es if isinstance(e.get("signRatio"), (int, float))]
        rows.append([sign, len(es), n(len(es) / len(days)), n(statistics.fmean(ratio)) if ratio else "-"])
    out += table(["sign", "would lines", "per logged day", "mean ratio line"], rows) + [""]
    return out


def section_counts(events, rats):
    c = counts(events)
    out = ["## 1. Counts", "", f"Rests on {len(rats)} ratings and {c['complete']} complete tests.", ""]
    out += ["Prompts: " + (", ".join(f"{k} {v}" for k, v in sorted(c["prompts"].items())) or "none"), ""]
    closed = {k: c["closed"].get(k, 0) for k in ("answered", "unanswered", "dropped")}
    closed.update(c["closed"])  # plus any other reason the app wrote, such as testBusy
    out += ["Closed prompts: " + ", ".join(f"{k} {v}" for k, v in closed.items()) + ".", ""]
    rows = [[v, c["ratings"][(v, "prompt")], c["ratings"][(v, "self-started")]]
            for v in ("sharp", "ok", "fading", "sleepy")]
    out += table(["rating", "from a prompt", "self-started"], rows) + [""]
    out += [f"Tests: complete {c['complete']}, incomplete {c['incomplete']}, declined "
            f"(Not now {c['declined']['notNow']}, timeout {c['declined']['timeout']}); "
            f"pauses resumed uncalibrated {c['resumedUncalibrated']}.", ""]
    return out


def summarise(events, bad, force=False):
    tag_cameras(events)
    rats, tst = ratings(events), tests(events)
    if not force and (len(rats) < NEED_RATINGS or len(tst) < NEED_TESTS):
        return (f"Waiting for {NEED_RATINGS} ratings ({len(rats)} so far) and "
                f"{NEED_TESTS} complete tests ({len(tst)} so far).\n")
    out = ["# Alertness report", ""]
    if force and (len(rats) < NEED_RATINGS or len(tst) < NEED_TESTS):
        out += [f"Forced: only {len(rats)} ratings (want {NEED_RATINGS}) and {len(tst)} complete tests "
                f"(want {NEED_TESTS}), so read these as anecdotes.", ""]
    if events:
        out += [f"{len(events)} log lines, {day_of(events[0]['t'])} to {day_of(events[-1]['t'])}"
                f"; {bad} unreadable lines skipped.", ""]
    out += section_counts(events, rats)
    out += section_signals(events, rats, tst)
    out += section_dips(events, rats, tst)
    out += section_sleep_eating(events, rats, tst)
    out += section_eating_guesses(events)
    out += section_prompt_lines(events)
    return "\n".join(out) + "\n"


def main(argv):
    force = "--force" in argv
    args = [a for a in argv if not a.startswith("--")]
    events, bad = load_events(args[0] if args else DEFAULT_FOLDER)
    sys.stdout.write(summarise(events, bad, force))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
