#!/usr/bin/env -S uv run --script
# /// script
# requires-python = ">=3.13"
# ///
"""Correlate the fixed-rate Metal replays with macmon's whole-GPU readings."""

import csv
import json
import shutil
import statistics
import subprocess
import sys
import time
from concurrent.futures import Future, ThreadPoolExecutor
from datetime import datetime
from pathlib import Path
from tempfile import TemporaryFile

OUTPUT = Path("build/power.csv")
KEYS = ("route", "width", "height", "cap")
TIMINGS = ("wall_ms", "p95_ms", "p99_ms")


def gpu_watts(start: float) -> list[float]:
    # Each capped scene lasts five seconds. Exclude the clock ramp and
    # leave room for the transition to the following scene.
    data = subprocess.check_output(
        ["macmon", "pipe", "--interval", "250", "--samples", "18"],
        text=True,
        timeout=12,
    )
    readings = []
    for line in data.splitlines():
        sample = json.loads(line)
        stamp = datetime.fromisoformat(sample["timestamp"]).timestamp()
        if 1.5 <= stamp - start <= 4.5:
            readings.append(float(sample["gpu_power"]))
    if len(readings) < 8:
        raise RuntimeError(
            f"Only {len(readings)} samples within the measurement window"
        )
    return readings


def main() -> None:
    if sys.platform != "darwin" or not shutil.which("macmon"):
        sys.exit(
            "This measurement needs macmon on Apple Silicon. "
            "Try mise run profile for timing only."
        )

    probes: dict[tuple[str, ...], Future[list[float]]] = {}
    with TemporaryFile(mode="w+t") as report, ThreadPoolExecutor(max_workers=1) as pool:
        command = ["uv", "run", "--script", "tools/build.py", "profile"]
        with subprocess.Popen(
            command, stdout=report, stderr=subprocess.PIPE, text=True
        ) as process:
            assert process.stderr is not None
            for line in process.stderr:
                match line.split():
                    case ["Starting", route, width, height, "cap", cap] if cap != "0":
                        key = (route, width, height, cap)
                        probes[key] = pool.submit(gpu_watts, time.time())
                sys.stderr.write(line)
            if status := process.wait():
                sys.exit(status)
        report.seek(0)
        rows = []
        for row in csv.DictReader(report):
            if row["cap"] == "0":
                continue
            key = tuple(row[name] for name in KEYS)
            watts = probes.pop(key).result()
            timing = [row[name] for name in TIMINGS]
            rows.append([*key, *timing, len(watts), f"{statistics.mean(watts):.3f}"])

    if not rows or probes:
        raise RuntimeError("The power samples do not match the profiler output")
    with OUTPUT.open("w", newline="") as stream:
        writer = csv.writer(stream)
        writer.writerow((*KEYS, *TIMINGS, "samples", "gpu_watts"))
        writer.writerows(rows)
    print(OUTPUT.read_text(), end="")


if __name__ == "__main__":
    main()
