"""Pair the isolated Node soak with macOS process counters, outside the server."""
import argparse
import ctypes as ct
from datetime import datetime, timezone
import hashlib
import json
import math
import os
from pathlib import Path
import re
import subprocess
import sys
import time


# Darwin sys/resource.h rusage_info_v2. Do not export UUIDs or host statistics.
class Usage(ct.Structure):
    _fields_ = [("uuid", ct.c_uint8 * 16)] + [(name, ct.c_uint64) for name in (
        "user system pkg interrupt pageins wired resident footprint start exit "
        "childUser childSystem childPkg childInterrupt childPageins childElapsed bytesRead bytesWritten"
    ).split()]


def counters(usage, started):
    if not started or usage.start != started or usage.exit:
        raise ValueError("Test process changed")
    if min(usage.resident, usage.footprint) < 1024:
        raise ValueError("Invalid counters")
    return dict(residentKiB=usage.resident // 1024, footprintKiB=usage.footprint // 1024,
                pageins=usage.pageins)


def attach(launcher):
    lib = ct.CDLL("/usr/lib/libproc.dylib", use_errno=True)
    lib.proc_listchildpids.argtypes = [ct.c_int, ct.c_void_p, ct.c_int]
    lib.proc_pid_rusage.argtypes = [ct.c_int, ct.c_int, ct.POINTER(Usage)]

    def children(parent):
        values = (ct.c_int * 64)()
        size = lib.proc_listchildpids(parent, values, ct.sizeof(values))
        if size <= 0 or size >= ct.sizeof(values):
            raise ValueError("Unexpected child count")
        return [pid for pid in values if pid > 0]

    # local.mjs -> run.mjs -> next start. Never accept an arbitrary PID.
    runner, = children(launcher)
    server, = children(runner)
    name = subprocess.check_output(["/bin/ps", "-p", str(server), "-o", "comm="], text=True).strip()
    cwd = subprocess.check_output(
        ["/usr/sbin/lsof", "-a", "-p", str(server), "-d", "cwd", "-Fn"], text=True)
    if ("node" not in name and "next-server" not in name) or "n" + str(Path.cwd()) not in cwd.splitlines():
        raise ValueError("Unrecognized benchmark child")

    def usage():
        result = Usage()
        if lib.proc_pid_rusage(server, 2, ct.byref(result)) != 0:
            raise ValueError("No process counters")
        return result

    started = usage().start
    return lambda: counters(usage(), started)


def valid_heap(sample):
    fields = {"heapUsed", "heapPhysical", "newUsed", "newPhysical", "oldUsed", "oldPhysical",
              "largeUsed", "largePhysical", "codePhysical", "external", "arrayBuffers"}
    return (set(sample) == {"main", "worker", "rssAfter"}
            and type(sample["rssAfter"]) is int and 0 < sample["rssAfter"] < 2**53
            and all(set(heap) == fields and heap["heapUsed"] > 0 and heap["heapPhysical"] > 0
                    and all(type(v) is int and 0 <= v < 2**53 for v in heap.values())
                    for heap in (sample["main"], sample["worker"])))


def valid_event(event, kind, mode):
    # Never copy unexpected fields, text or whole diagnostic lines to disk.
    def positive(number):
        return type(number) in (int, float) and math.isfinite(number) and number > 0

    if kind == "fixture":
        reference = Path(__file__).resolve().parents[1] / "node-baseline.json"
        fixture = json.loads(reference.read_text())["summary"]["fixture"]
        return event == {**fixture, "mode": mode}
    if kind == "ready":
        return len(event) == 3 and positive(event["startupMs"]) and positive(event["idleRssKiB"])
    if kind == "warmup":
        return len(event) == 3 and event["name"] in ("dashboard", "transactions", "reports") and positive(event["ms"])
    if kind == "idle":
        return (len(event) == 4 and type(event["minute"]) is int and positive(event["gapMs"])
                and 29000 <= event["gapMs"] <= 35000 and valid_heap(event["idle"]))
    if kind in ("soak", "observe"):
        timings = event["timings"]
        return (len(event) == (6 if kind == "soak" else 7) and type(event["minute"]) is int
                and (kind == "soak" or valid_heap(event["after"])) and positive(event["elapsedMs"])
                and type(event["connections"]) is int and event["connections"] >= 0 and positive(event["rssKiB"])
                and set(timings) == {"dashboard", "transactions", "reports"} and all(map(positive, timings.values())))
    return event == {"event": "complete", "mode": mode}


def collect(lines, log, trace, connect, clock=time.monotonic, sleep=time.sleep, *, mode="--soak"):
    # Keep ordinary database startup diagnostics out of both numeric logs.
    if mode not in ("--soak", "--observe", "--observe-smoke"):
        raise ValueError("Unknown mode")
    last = 1 if mode == "--observe-smoke" else 120
    sequence = ["soak"] * 121 if mode == "--soak" else ["observe", "idle"] * last + ["observe"]
    expected = iter(["fixture", "ready"] + ["warmup"] * 3 + sequence + ["complete"])
    minute = 0
    for line in lines:
        if not line.startswith('{"event":'):
            continue
        event = json.loads(line)
        kind = event["event"]
        if kind != next(expected, None) or not valid_event(event, kind, mode):
            raise ValueError("Unexpected event")
        if kind == "ready":
            snapshot = connect()
        if kind in ("soak", "observe", "idle") and event["minute"] != minute:
            raise ValueError("Out of order")
        if kind in ("observe", "idle"):
            # In passive mode Node schedules both reads. Sample immediately
            # on receipt, including the final query before the server exits.
            now = clock()
            row = dict(event=kind, minute=minute, os=snapshot())
            if kind == "observe":
                start = now
                elapsed = event["elapsedMs"]
            else:
                gap = now - start
                if (not 25 <= gap <= 35 or
                        elapsed + max(gap * 1000, round(gap, 3) * 1000, event["gapMs"]) >= (minute + 1) * 60000):
                    raise ValueError("Late passive observation")
                row["gapSeconds"] = round(gap, 3)
                minute += 1
            print(json.dumps(row, separators=(",", ":")), file=trace, flush=True)
        print(json.dumps(event, separators=(",", ":")), file=log, flush=True)
        if kind != "soak":
            continue
        minute += 1
        if minute == 121:  # The server exits immediately after query 120.
            continue
        start = clock()
        after = snapshot()
        sleep(max(0, start + 30 - clock()))
        idle = snapshot()
        gap = clock() - start
        # Neither the measured nor the stored interval may reach the next query.
        if not 25 <= gap <= 35 or event["elapsedMs"] + max(gap, round(gap, 3)) * 1000 >= minute * 60000:
            raise ValueError("Late observation")
        row = dict(minute=event["minute"], afterQueryKiB=event["rssKiB"], after=after, idle=idle,
                   gapSeconds=round(gap, 3))
        print(json.dumps(row, separators=(",", ":")), file=trace, flush=True)
    if next(expected, None) is not None:
        raise ValueError("Incomplete run")


def environment(source, folder):
    result = {key: source[key] for key in ("PATH", "HOME", "DOCKER_CONTEXT") if key in source}
    return dict(result, TMPDIR=str(folder), ENV_PATH=str(folder / "unused"), TZ="UTC",
                NEXT_TELEMETRY_DISABLED="1")


def require_local(endpoint):
    if not endpoint.startswith("unix:///"):
        raise ValueError("Use a local Docker socket")


def mark_time(folder, filename):
    with (folder / filename).open("x") as marker:
        print(datetime.now(timezone.utc).isoformat(timespec="microseconds").replace("+00:00", "Z"), file=marker)


def prepare(directory, revision, build_id, index):
    if index not in (1, 2, 3, "observe", "observe-smoke") or not re.fullmatch("[0-9a-f]{40}", revision) or not build_id:
        raise ValueError("Invalid build or run")
    for name, value in (("app-revision.txt", revision), ("build.sha256", hashlib.sha256(build_id).hexdigest())):
        path = directory / name
        if path.is_symlink():
            raise ValueError("Unexpected link")
        if path.exists():
            if not path.is_file() or path.read_text().strip() != value:
                raise ValueError("Different build")
        else:
            with path.open("x") as output:
                print(value, file=output)
    folder = directory / (f"soak-{index}" if isinstance(index, int) else index)
    folder.mkdir()
    mark_time(folder, "started.txt")
    return folder


def finish(folder, status, build_id):
    if status or (folder.parent / "build.sha256").read_text().strip() != hashlib.sha256(build_id).hexdigest():
        raise ValueError("Benchmark failed or build changed")
    mark_time(folder, "finished.txt")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("directory", type=Path)
    parser.add_argument("revision", help="full Git revision used for the Next.js build")
    parser.add_argument("index", choices=("1", "2", "3", "observe", "observe-smoke"))
    args = parser.parse_args()
    root = Path(__file__).resolve().parents[3]
    directory = args.directory.resolve(strict=True)
    if sys.platform != "darwin" or root != Path.cwd() or root in (directory, *directory.parents):
        raise ValueError("Use the macOS project root and an external output directory")
    if any((root / name).exists() for name in (
            ".env", ".env.local", ".env.production", ".env.production.local", ".env.test", ".env.test.local")):
        raise ValueError("Use an isolated build")
    env = environment(os.environ, directory)
    if not re.fullmatch("[0-9a-f]{40}", args.revision) or subprocess.check_output(
            ["git", "status", "--porcelain"], env=env):
        raise ValueError("Expected a clean checkout and full revision")
    subprocess.run(["git", "diff", "--quiet", args.revision, "HEAD", "--", ".",
                    ":(exclude)server", ":(exclude).github/workflows/ci.yml"], env=env, check=True)
    endpoint = subprocess.check_output(
        ["docker", "context", "inspect", "--format", "{{.Endpoints.docker.Host}}"], env=env, text=True)
    require_local(endpoint.strip())
    index = int(args.index) if args.index.isdigit() else args.index
    mode = "--soak" if isinstance(index, int) else "--" + index
    folder = prepare(directory, args.revision, (root / "build/BUILD_ID").read_bytes(), index)
    with folder.with_suffix(".log").open("x") as log, (folder / "system.jsonl").open("x") as pairs:
        with subprocess.Popen(["node", "server/testdata/benchmark/local.mjs", mode], env=env,
                              stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, text=True) as proc:
            try:
                collect(proc.stdout, log, pairs, lambda: attach(proc.pid), mode=mode)
            finally:
                # Keep draining the pipe so local.mjs gets to stop its own test container.
                for _ in proc.stdout:
                    pass
            finish(folder, proc.wait(), (root / "build/BUILD_ID").read_bytes())


if __name__ == "__main__":
    try:
        main()
    except (KeyError, TypeError, ValueError, OverflowError, OSError, subprocess.SubprocessError):
        sys.exit("Invalid isolated build, Docker context or measurement. Check the benchmark instructions.")
