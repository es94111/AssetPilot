"""Offline checks for the optional macOS sampler. No database or containers."""
import io
import json
import runpy
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path
from unittest.mock import Mock

sampler = runpy.run_path(str(Path(__file__).with_name("sample_darwin.py")))


def events(index=1):
    # Synthetic values, used only in ephemeral test directories.
    reference = Path(__file__).resolve().parents[1] / "node-baseline.json"
    fixture = json.loads(reference.read_text())["summary"]["fixture"]
    yield {**fixture, "mode": "--soak"}
    yield {"event": "ready", "startupMs": 50, "idleRssKiB": 2048}
    for name in ("dashboard", "transactions", "reports"):
        yield {"event": "warmup", "name": name, "ms": 1}
    for minute in range(121):
        yield {"event": "soak", "minute": minute, "rssKiB": 4096 + minute, "connections": 1,
               "elapsedMs": 60000 * minute + index + 100, "timings": dict(dashboard=1, transactions=1, reports=1)}
    yield {"event": "complete", "mode": "--soak"}


class SamplerTest(unittest.TestCase):
    def run_trace(self, rows, gap=30):
        self.log, self.pairs = io.StringIO(), io.StringIO()
        self.snapshot = Mock(return_value={"residentKiB": 2048, "footprintKiB": 1900, "pageins": 0})
        self.attach = Mock(return_value=self.snapshot)
        self.sleep = Mock()
        lines = ["ordinary diagnostic\n"] + [json.dumps(row) + "\n" for row in rows]
        clock = Mock(side_effect=[0, 0, gap] * 120)
        sampler["collect"](lines, self.log, self.pairs, self.attach, clock, self.sleep)

    def passive(self, rows, mode="--observe", gap=30):
        log, trace = io.StringIO(), io.StringIO()
        snapshot = Mock(return_value={"residentKiB": 1024, "footprintKiB": 950, "pageins": 2})
        clock = Mock(side_effect=[value for n in range(121) for value in (60*n, 60*n+gap)])
        sampler["collect"]((json.dumps(r) for r in rows), log, trace, lambda: snapshot, clock,
                           Mock(side_effect=AssertionError("Unexpected sleep")), mode=mode)
        self.assertEqual(list(map(json.loads, log.getvalue().splitlines())), rows)
        return list(map(json.loads, trace.getvalue().splitlines()))

    def test_passive_sampler_matches_recorded_events_without_extra_sleeps(self):
        reference = Path(__file__).resolve().parents[1] / "node-observation.json"
        rows = json.loads(reference.read_text())["events"]
        result = self.passive(rows)
        self.assertEqual(len(result), 241)
        self.assertEqual([r["event"] for r in result], ["observe", "idle"] * 120 + ["observe"])
        self.assertEqual([r["minute"] for r in result], [n//2 for n in range(241)])
        self.assertEqual(result[1]["gapSeconds"], 30)
        self.assertNotIn("gapSeconds", result[-1])
        smoke = [dict(rows[0], mode="--observe-smoke"), *rows[1:8], dict(rows[-1], mode="--observe-smoke")]
        self.assertEqual(len(self.passive(smoke, mode="--observe-smoke")), 3)

    def test_passive_sampler_rejects_bad_heap_events_gaps_and_modes(self):
        reference = Path(__file__).resolve().parents[1] / "node-observation.json"
        rows = json.loads(reference.read_text())["events"]
        extra = dict(rows[5]["after"]["main"], note="unwanted")
        bad = dict(rows[5], after=dict(rows[5]["after"], main=extra))
        for data in (rows[:5]+[bad]+rows[6:], rows[:6]+rows[7:], rows[:-1],
                     rows[:6]+[dict(rows[6], minute=2)]+rows[7:], rows[:5]+[dict(rows[5], minute=False)]+rows[6:],
                     rows[:6]+[dict(rows[6], gapMs=60001)]+rows[7:], list(events())):
            with self.assertRaises(ValueError):
                self.passive(data)
        with self.assertRaises(ValueError):
            self.passive(rows, gap=36)

    def test_only_pairs_real_minutes_and_never_collects_after_the_final_query(self):
        self.run_trace(events())
        self.attach.assert_called_once_with()
        self.assertEqual(self.snapshot.call_count, 240)
        self.assertEqual(self.sleep.call_count, 120)
        self.assertEqual(list(map(json.loads, self.log.getvalue().splitlines())), list(events()))
        readings = list(map(json.loads, self.pairs.getvalue().splitlines()))
        self.assertEqual([row["minute"] for row in readings], list(range(120)))
        self.assertEqual(readings[119]["afterQueryKiB"], 4215)
        self.assertEqual(readings[0]["gapSeconds"], 30)

    def test_rejects_missing_out_of_order_and_trailing_measurements(self):
        rows = list(events())
        for invalid in [rows[:-1], rows[:-2] + rows[-1:], rows[:5] + rows[6:],
                        rows + [rows[-1]], rows[1:], rows[:1] + rows[2:],
                        rows[:-1] + [{"event": "complete", "mode": "--smoke"}]]:
            with self.assertRaises(ValueError):
                self.run_trace(invalid)

    def test_idle_must_precede_next_query(self):
        rows = list(events())
        query = next(row for row in rows if row.get("minute") == 61)
        query["elapsedMs"] = 62 * 60000 - 30001
        self.run_trace(rows)
        query["elapsedMs"] += 1
        for gap in (30, 30.5, 29.9999):
            with self.assertRaises(ValueError):
                self.run_trace(rows, gap=gap)
            self.assertEqual(len(self.pairs.getvalue().splitlines()), 61)

    def test_rejects_late_idle_and_reused_process(self):
        with self.assertRaises(ValueError):
            self.run_trace(events(), gap=36)
        self.assertEqual(self.pairs.getvalue(), "")
        with self.assertRaises(ValueError):
            sampler["counters"](Mock(start=18, exit=0), 17)
        with self.assertRaises(ValueError):
            sampler["counters"](Mock(start=17, exit=4), 17)

    def test_no_remote_docker_context_or_inherited_database_settings(self):
        source = dict(PATH="/bin", HOME="/tmp", DOCKER_CONTEXT="local", NODE_OPTIONS="unused",
                      DATABASE_URL="unused", DIRECT_URL="unused", DOCKER_HOST="tcp://example.invalid")
        env = sampler["environment"](source, Path("/tmp/isolated"))
        self.assertEqual(env["DOCKER_CONTEXT"], "local")
        self.assertFalse({"NODE_OPTIONS", "DATABASE_URL", "DIRECT_URL", "DOCKER_HOST"} & env.keys())
        for endpoint in ["", "tcp://127.0.0.1:2375", "ssh://example.invalid", "unix://relative"]:
            with self.assertRaises(ValueError):
                sampler["require_local"](endpoint)
        sampler["require_local"]("unix:///tmp/docker.sock")

    def test_build_identity_must_stay_fixed_and_existing_output_is_never_reused(self):
        with tempfile.TemporaryDirectory() as temp:
            directory = Path(temp)
            prepare = sampler["prepare"]
            prepare(directory, "a" * 40, b"one", 1)
            prepare(directory, "a" * 40, b"one", 2)
            for rev, data, num in [("a" * 40, b"one", 1), ("b" * 40, b"one", 3),
                                   ("a" * 40, b"two", 3), ("a" * 40, b"one", 4)]:
                with self.assertRaises((ValueError, FileExistsError)):
                    prepare(directory, rev, data, num)
            self.assertFalse((directory / "soak-3").exists())
            self.assertEqual((directory / "app-revision.txt").read_text().strip(), "a" * 40)

    def test_extra_text_and_invalid_counters_do_not_enter_the_numeric_record(self):
        for index, extra in [(1, {"private": "unwanted"}), (5, {"rssKiB": "unwanted"}),
                             (5, {"timings": dict(dashboard=1, transactions=1, reports="unwanted")})]:
            rows = list(events())
            rows[index].update(extra)
            with self.assertRaises(ValueError):
                self.run_trace(rows)
            self.assertNotIn("unwanted", self.log.getvalue())

    def test_run_markers_bracket_the_launcher_in_utc(self):
        with tempfile.TemporaryDirectory() as temp:
            folder = sampler["prepare"](Path(temp), "a" * 40, b"one", 1)
            start = (folder / "started.txt").read_text().strip()
            self.assertTrue(start.endswith("Z"))
            self.assertFalse((folder / "finished.txt").exists())
            sampler["finish"](folder, 0, b"one")
            end = (folder / "finished.txt").read_text().strip()
            self.assertTrue(end.endswith("Z"))
            self.assertLessEqual(start, end)

    def test_failed_launcher_or_changed_build_never_gets_an_exit_marker(self):
        with tempfile.TemporaryDirectory() as temp:
            output = Path(temp)
            folder = sampler["prepare"](output, "a" * 40, b"one", 1)
            for state, build in [(1, b"one"), (0, b"two")]:
                with self.assertRaises(ValueError):
                    sampler["finish"](folder, state, build)
                self.assertFalse((folder / "finished.txt").exists())

    def test_three_synthetic_runs_can_be_read_back_by_the_node_validator(self):
        with tempfile.TemporaryDirectory() as temp:
            output = Path(temp)
            for i in (1, 2, 3):
                folder = sampler["prepare"](output, "a" * 40, b"one", i)
                self.run_trace(events(i))
                (output / f"soak-{i}.log").write_text(self.log.getvalue())
                (folder / "system.jsonl").write_text(self.pairs.getvalue())
                sampler["finish"](folder, 0, b"one")
            cli = Path(__file__).resolve().parents[1] / "verify-soak.mjs"
            result = subprocess.run(["node", cli, "--paired", output], capture_output=True, text=True)
            self.assertEqual(result.returncode, 3, result.stderr)
            report = json.loads(result.stdout)
            self.assertEqual(len(report["process"]), 3)
            self.assertEqual([p["allPairs"]["count"] for p in report["process"]], [120] * 3)
            self.assertEqual(report["previous"]["review"], [{"run": 1, "metric": "rssKiB"}])

    if sys.platform == "darwin":
        def test_real_measurement_of_own_node_grandchild(self):
            # Only a local idle process. Stdin closure ends both children.
            # Mirror local.mjs -> run.mjs -> Next.js, with no network or files.
            script = """
              function spawn(source) {
                const child = require('node:child_process').spawn(process.execPath,
                  ['-e', source], {stdio:['pipe','inherit','inherit']});
                process.stdin.resume().once('end', () => child.stdin.end());
              }
              const server = 'console.log("ready");process.stdin.resume()';
              spawn('(' + spawn.toString() + ')(' + JSON.stringify(server) + ')');
            """
            with subprocess.Popen(["node", "-e", script], stdin=subprocess.PIPE,
                                  stdout=subprocess.PIPE, text=True) as proc:
                try:
                    self.assertEqual(proc.stdout.readline().strip(), "ready")
                    read = sampler["attach"](proc.pid)
                    counters = read()
                    self.assertEqual(set(counters), {"residentKiB", "footprintKiB", "pageins"})
                    self.assertGreater(counters["residentKiB"], 0)
                finally:
                    proc.stdin.close()
                    proc.wait(timeout=5)


if __name__ == "__main__":
    unittest.main()
