"""Tests for alertness_report.py on small synthetic logs (2026-12-02)."""
import io
import json
import os
import subprocess
import sys
import tempfile
import unittest
from contextlib import redirect_stdout
from datetime import datetime

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import alertness_report as r  # noqa: E402

SCRIPT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "alertness_report.py")


def local(y, mo, d, h, mi=0):
    return datetime(y, mo, d, h, mi).timestamp()


def write_day(folder, name, events, extra=""):
    with open(os.path.join(folder, name), "w") as f:
        for e in events:
            f.write(json.dumps(e) + "\n")
        f.write(extra)


def metrics(t, value="good", **kw):
    return {"kind": "metrics", "t": t, "value": value, **kw}


class LoadTests(unittest.TestCase):
    def test_sorted_and_bad_lines_counted(self):
        with tempfile.TemporaryDirectory() as d:
            write_day(d, "posture-log-2026-12-01.jsonl", [{"kind": "mark", "t": 5, "value": "a"}],
                      extra="not json\n\n{\"kind\":\"mark\",\"t\":2,\"value\":\"b\"}\n{\"no\":1}\n")
            write_day(d, "posture-log-2026-11-30.jsonl", [{"kind": "mark", "t": 9, "value": "c"}])
            write_day(d, "other.txt", [{"kind": "mark", "t": 1, "value": "z"}])
            events, bad = r.load_events(d)
            self.assertEqual([e["t"] for e in events], [2, 5, 9])
            self.assertEqual(bad, 2)  # the garbage line and the line with no t/kind; blank ignored


class WindowTests(unittest.TestCase):
    def test_window_bounds_and_exclusions(self):
        ev = [metrics(100), metrics(200, "test"), metrics(300, "absent"), metrics(400, "calibrating"),
              metrics(500, "bad"), metrics(1000), metrics(999.9, "drifting")]
        ev.sort(key=lambda e: e["t"])
        got = r.windows_before(ev, 1000, 10)  # [400, 1000)
        self.assertEqual([e["t"] for e in got], [500, 999.9])
        self.assertEqual([e["t"] for e in r.windows_before(ev, 1000, 15)], [100, 500, 999.9])

    def test_rate_skips_look_down_windows_for_eye_signs(self):
        ws = [metrics(1, longBlinks=2, over=10), metrics(2, longBlinks=9, over=10, lookDownShare=0.6),
              metrics(3, longBlinks=0, over=10)]
        r.tag_cameras([{"kind": "settings", "t": 0, "value": "1.0 (70)", "camera": "frontFace"}] + ws)
        self.assertAlmostEqual(r.signal_value("longBlinks", ws), 2 / 20 * 60)
        self.assertAlmostEqual(r.signal_value("lookDownShare", ws), 0.6)
        self.assertIsNone(r.signal_value("turnedShare", ws))


class SummaryTests(unittest.TestCase):
    def test_tests_split_faster_slower(self):
        ev = [{"kind": "reactionTest", "t": i, "value": "complete", "meanSpeed": s, "promptID": i}
              for i, s in enumerate([1.0, 4.0, 2.0, 3.0], start=1)]
        ev.append({"kind": "reactionTest", "t": 9, "value": "incomplete", "meanSpeed": 9})
        faster, slower = r.split_faster_slower(r.tests(ev))
        self.assertEqual(sorted(t["meanSpeed"] for t in faster), [3.0, 4.0])
        self.assertEqual(sorted(t["meanSpeed"] for t in slower), [1.0, 2.0])

    def test_hour_and_break_buckets(self):
        self.assertEqual(r.break_bucket(0), "0-30")
        self.assertEqual(r.break_bucket(29.9), "0-30")
        self.assertEqual(r.break_bucket(30), "30-60")
        self.assertEqual(r.break_bucket(89), "60-90")
        self.assertEqual(r.break_bucket(90), "90+")
        self.assertEqual(r.hour_of(local(2026, 12, 1, 14, 59)), 14)

    def test_dip_times_in_report(self):
        t14 = local(2026, 12, 1, 14, 5)
        ev = [metrics(t14 - 30, sinceBreakMinutes=95),
              {"kind": "rating", "t": t14, "value": "sleepy"},
              {"kind": "reactionTest", "t": t14 + 60, "value": "complete", "meanSpeed": 2.5}]
        out = r.summarise(ev, 0, force=True)
        self.assertIn("14:00", out)
        self.assertIn("90+", out)

    def test_counts(self):
        ev = [{"kind": "prompt", "t": 1, "value": "yawns", "reason": "signs", "promptID": 1},
              {"kind": "prompt", "t": 2, "value": "random", "reason": "random", "promptID": 2},
              {"kind": "prompt", "t": 3, "value": "slouch", "reason": "would", "promptID": 3},
              {"kind": "prompt", "t": 4, "value": "closed", "reason": "answered", "promptID": 1},
              {"kind": "prompt", "t": 5, "value": "closed", "reason": "unanswered", "promptID": 2},
              {"kind": "rating", "t": 6, "value": "ok", "promptID": 1},
              {"kind": "rating", "t": 7, "value": "sharp", "promptID": 99},
              {"kind": "test", "t": 8, "value": "declined", "reason": "notNow"},
              {"kind": "test", "t": 9, "value": "declined", "reason": "timeout"},
              {"kind": "test", "t": 10, "value": "resumedUncalibrated"},
              {"kind": "prompt", "t": 11, "value": "closed", "reason": "testBusy", "promptID": 3},
              {"kind": "prompt", "t": 12, "value": "random", "reason": "silenced", "promptID": 12}]
        c = r.counts(ev)
        self.assertEqual(c["prompts"]["silenced"], 1)
        self.assertEqual(c["prompts"]["random"], 1, "a silenced one isn't counted as sent")
        self.assertEqual(c["prompts"]["yawns"], 1)
        self.assertEqual(c["prompts"]["would"], 1)
        self.assertEqual(c["closed"]["unanswered"], 1)
        self.assertEqual(c["ratings"][("ok", "prompt")], 1)
        self.assertEqual(c["ratings"][("sharp", "self-started")], 1)
        self.assertEqual(c["declined"]["notNow"], 1)
        self.assertEqual(c["resumedUncalibrated"], 1)
        self.assertEqual(c["closed"]["testBusy"], 1)
        text = r.summarise(ev, 0, force=True)
        self.assertIn("testBusy 1", text)
        self.assertIn("resumed uncalibrated 1", text)

    def test_slouched_is_seconds_made_a_share(self):
        ws = [metrics(1, slouched=5.0, over=10.0), metrics(2, slouched=0.0, over=10.0),
              metrics(3, slouched=9.0)]  # no over: skipped
        self.assertAlmostEqual(r.signal_value("slouched", ws), 0.25)

    def test_eating_guesses(self):
        ev = [{"kind": "eatingCheck", "t": 100, "value": "asked", "eating": 0.9},
              {"kind": "eating", "t": 100, "value": "yes"},
              {"kind": "eatingCheck", "t": 500, "value": "below", "eating": 0.2},
              {"kind": "eatingCheck", "t": 900, "value": "failed"},
              {"kind": "eating", "t": 90000, "value": "tile"},
              {"kind": "mark", "t": 90001, "value": "eating"},  # the same tap, seen twice
              {"kind": "mark", "t": 95000, "value": "lunch"}]  # old Watch build
        g = r.eating_guesses(ev)
        self.assertEqual([a for _, a in g["rows"]], ["yes", "not asked", "failed"])
        self.assertEqual(g["tileMissed"], 0)  # no check said "below" in the 10 minutes before either

    def test_tile_after_a_yes_is_not_missed(self):
        ev = [{"kind": "eatingCheck", "t": 100, "value": "asked", "eating": 0.9},
              {"kind": "eating", "t": 100, "value": "yes"},
              {"kind": "mark", "t": 200, "value": "eating"}]
        self.assertEqual(r.eating_guesses(ev)["tileMissed"], 0)

    def test_eating_events_merge_and_read_every_source(self):
        ev = [{"kind": "eating", "t": 1000, "value": "yes"},
              {"kind": "eating", "t": 5000, "value": "tile"},
              {"kind": "mark", "t": 5001, "value": "eating"},
              {"kind": "mark", "t": 9000, "value": "lunch"},
              {"kind": "mark", "t": 9500, "value": "other"},
              {"kind": "eating", "t": 9600, "value": "no"}]
        self.assertEqual(r.eating_events(ev), [1000, 5000, 9000])

    def test_sleep_and_eating_section(self):
        e = 10000
        ev = [{"kind": "eating", "t": e, "value": "yes"},
              {"kind": "rating", "t": e + 30 * 60, "value": "sharp"},
              {"kind": "rating", "t": e + 90 * 60, "value": "sleepy"},
              {"kind": "reactionTest", "t": e + 10 * 60, "value": "complete", "meanSpeed": 3.0},
              {"kind": "reactionTest", "t": e - 600, "value": "complete", "meanSpeed": 5.0}]
        out = r.summarise(ev, 0, force=True)
        self.assertIn("## 5. Sleep and eating", out)
        self.assertIn("Confirmed eating 1 time", out)
        self.assertIn("within 60 min after eating", out)
        self.assertIn("other times", out)
        self.assertIn("## 6. Jev's eating guesses", out)
        self.assertNotIn("unch", out)


# Log lines as the app writes them (PostureLogRecorder.eatingCheckEvent / eatingEvent, 2026-12-02):
# an asked check and its answer share the photo's time; a late answer is reason "late".
def check(t, value, eating=None, **kw):
    e = {"t": t, "kind": "eatingCheck", "value": value, **kw}
    if eating is not None:
        e["eating"] = eating
    return e


def eating(t, value, **kw):
    return {"t": t, "kind": "eating", "value": value, **kw}


class EatingGuessFixTests(unittest.TestCase):
    """Section 6 reads the log as the app writes it (2026-12-02 fix wave)."""

    def test_a_late_yes_beats_unanswered_for_the_same_check(self):
        ev = [check(1000, "asked", 0.9, via="message"),
              eating(1000, "unanswered"),
              eating(1000, "yes", reason="late")]
        self.assertEqual([a for _, a in r.eating_guesses(ev)["rows"]], ["yes"])

    def test_a_late_no_beats_unanswered_too(self):
        ev = [check(1000, "asked", 0.8, via="queued"), eating(1000, "unanswered"),
              eating(1000, "no", reason="late")]
        self.assertEqual([a for _, a in r.eating_guesses(ev)["rows"]], ["no"])

    def test_a_dropped_question_reads_dropped(self):
        ev = [check(1000, "asked", 0.8, via="queued"), eating(1000, "dropped", lateBy=130)]
        self.assertEqual([a for _, a in r.eating_guesses(ev)["rows"]], ["dropped"])

    def test_failed_checks_get_their_own_row(self):
        ev = [check(1000, "failed", reason="unreachable"), check(1600, "failed", reason="noPhoto"),
              check(2200, "below", 0.1)]
        text = "\n".join(r.section_eating_guesses(ev))
        self.assertIn("| failed (no probability) | 2 | - | - | - | - | - |", text)
        self.assertIn("| 0.0-0.3 | 1 | 0 | 0 | 0 | 0 | 1 |", text)
        self.assertNotIn("| failed |", text.split("| probability")[1].split("\n")[0])

    def test_a_tile_is_missed_only_after_a_below_in_the_ten_minutes_before(self):
        t = 100_000
        ev = [check(t - 500, "below", 0.2),
              eating(t, "tile"), {"t": t, "kind": "mark", "value": "eating"},  # one tap, two lines
              # No check before this tile: Jev never looked, so it didn't miss it.
              eating(t + 20_000, "tile"), {"t": t + 20_000, "kind": "mark", "value": "eating"},
              # A below 11 minutes before: too long ago to have missed this one.
              check(t + 40_000 - 660, "below", 0.3), {"t": t + 40_000, "kind": "mark", "value": "lunch"},
              # A failed check before it isn't a miss either.
              check(t + 60_000 - 100, "failed", reason="busy"), eating(t + 60_000, "tile")]
        self.assertEqual(r.eating_guesses(ev)["tileMissed"], 1)

    def test_a_yes_answer_is_not_a_tile(self):
        ev = [check(1000, "below", 0.2), check(1600, "asked", 0.9, via="message"), eating(1600, "yes")]
        self.assertEqual(r.eating_guesses(ev)["tileMissed"], 0)


def settings(t, camera):
    return {"t": t, "kind": "settings", "value": "1.0 (70)", "lines": {}, "camera": camera}


class CameraTagTests(unittest.TestCase):
    """Looking away is read from Front Face windows only (2026-12-02 fix wave)."""

    def test_each_window_takes_the_camera_of_the_last_settings_line_at_or_before_it(self):
        ev = [metrics(5, turnedShare=0.9), settings(10, "front2D"), metrics(10, turnedShare=0.5),
              metrics(20, turnedShare=0.4), settings(30, "frontFace"), metrics(40, turnedShare=0.1)]
        r.tag_cameras(ev)
        self.assertEqual([w.get("camera") for w in ev if w["kind"] == "metrics"],
                         [None, "front2D", "front2D", "frontFace"])

    def test_look_away_signals_use_front_face_windows_only(self):
        ws = [metrics(1, turnedShare=0.5, turnedLeftShare=0.5, turnedRightShare=0, lookAways=2,
                      lookDownShare=0.4, slouched=5.0, over=10, camera="front2D"),
              metrics(2, turnedShare=0.1, turnedLeftShare=0, turnedRightShare=0.1, lookAways=0,
                      lookDownShare=0.0, slouched=0.0, over=10, camera="frontFace"),
              metrics(3, turnedShare=0.7, slouched=0.0, over=10)]  # no camera named: left out
        self.assertAlmostEqual(r.signal_value("turnedShare", ws), 0.1)
        self.assertAlmostEqual(r.signal_value("turnedLeftShare", ws), 0.0)
        self.assertAlmostEqual(r.signal_value("turnedRightShare", ws), 0.1)
        self.assertAlmostEqual(r.signal_value("lookAways", ws), 0.0)
        self.assertAlmostEqual(r.signal_value("lookDownShare", ws), 0.0)
        self.assertAlmostEqual(r.signal_value("slouched", ws), 0.5 / 3)  # other signals: every camera

    def test_report_has_left_right_rows_and_says_how_many_2d_windows_were_left_out(self):
        t = local(2026, 12, 1, 10)
        ev = [settings(t - 1000, "front2D"),
              metrics(t - 900, turnedShare=0.5, turnedLeftShare=0.5, turnedRightShare=0.0),
              metrics(t - 890, turnedShare=0.5, turnedLeftShare=0.5, turnedRightShare=0.0),
              settings(t - 800, "frontFace"),
              metrics(t - 200, turnedShare=0.3, turnedLeftShare=0.1, turnedRightShare=0.2),
              {"kind": "rating", "t": t, "value": "sleepy"}]
        out = r.summarise(ev, 0, force=True)
        self.assertIn("| turned left share |", out)
        self.assertIn("| turned right share |", out)
        self.assertIn("2 Front (2D) windows", out)
        sleepy_15 = [l for l in out.splitlines() if l.startswith("| turned share |")][0]
        self.assertIn("0.30", sleepy_15)
        self.assertNotIn("0.50", sleepy_15)


class WaitingAndForceTests(unittest.TestCase):
    def run_script(self, *args):
        return subprocess.run([sys.executable, SCRIPT, *args], capture_output=True, text=True)

    def test_waiting_message_exit_zero(self):
        with tempfile.TemporaryDirectory() as d:
            p = self.run_script(d)
            self.assertEqual(p.returncode, 0)
            self.assertIn("Waiting for 40 ratings (0 so far) and 15 complete tests (0 so far)", p.stdout)
            self.assertNotIn("## Counts", p.stdout)

    def test_force_has_every_section(self):
        with tempfile.TemporaryDirectory() as d:
            write_day(d, "posture-log-2026-12-01.jsonl",
                      [{"kind": "rating", "t": local(2026, 12, 1, 10), "value": "ok"}])
            p = self.run_script(d, "--force")
            self.assertEqual(p.returncode, 0)
            for h in ["## 1. Counts", "## 2. Signals before ratings", "## 3. Signals before tests",
                      "## 4. Dip times", "## 5. Sleep and eating", "## 6. Jev's eating guesses",
                      "## 7. Prompt lines"]:
                self.assertIn(h, p.stdout)
            self.assertIn("1 rating", p.stdout)

    def test_missing_folder(self):
        p = self.run_script("/nonexistent-folder-xyz")
        self.assertEqual(p.returncode, 0)
        self.assertIn("Waiting for 40 ratings (0 so far)", p.stdout)


if __name__ == "__main__":
    unittest.main()
