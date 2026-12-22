#!/usr/bin/env -S uv run --script
# /// script
# requires-python = ">=3.15"
# dependencies = ["websockets==16.0"]
# ///
"""Measure the three tours in one foreground Android Chromium game tab via USB."""

import argparse
import json
import shlex
import subprocess
from pathlib import Path
from typing import Any
from urllib.request import urlopen

from websockets.sync.client import connect
from websockets.sync.connection import Connection

SAMPLE = Path(__file__).with_name("android_sample.js").read_text()
OUTPUT = Path("build/android")
ROUTES = ("lagoon", "trench", "wander")


def target(port: int, url: str) -> str:
    if not url.endswith("/?verify"):
        raise SystemExit("Open a separate game tab with /?verify first.")
    with urlopen(f"http://127.0.0.1:{port}/json/list", timeout=5) as response:
        pages = json.load(response)
    matches = [
        page["webSocketDebuggerUrl"]
        for page in pages
        if page["type"] == "page" and page["url"] == url
    ]
    if len(matches) != 1:
        raise SystemExit("Expected exactly one matching verification tab.")
    return matches[0]


class Game:
    def __init__(self, socket: Connection, url: str) -> None:
        self.socket = socket
        self.url = json.dumps(url)
        self.sequence = 0

    def evaluate(self, script: str) -> Any:
        self.sequence += 1
        params = {
            "expression": f"""(async () => {{
                if (location.href !== {self.url} || document.hidden || !window.moonCheck) {{
                    throw new Error("Keep the loaded verification game in the foreground.");
                }}
                {script}
            }})()""",
            "returnByValue": True,
            "awaitPromise": True,
            "userGesture": True,
        }
        request = {"id": self.sequence, "method": "Runtime.evaluate", "params": params}
        self.socket.send(json.dumps(request))
        while True:
            event = json.loads(self.socket.recv(timeout=35))
            if event.get("id") != self.sequence:
                continue
            if "error" in event:
                raise RuntimeError(event["error"]["message"])
            result = event["result"]
            if "exceptionDetails" in result:
                error = result["exceptionDetails"]["exception"]
                raise RuntimeError(error["description"])
            return result["result"].get("value")

    def start(self, route: str) -> None:
        self.evaluate(f"""
            const menu = document.querySelector("#menu");
            if (menu.hidden || document.querySelector("dialog[open]")) {{
                throw new Error("Start from the title or pause menu.");
            }}
            // The USB host may disappear during play. Keep the deadline in
            // the page, where it still fires after the CDP connection closes.
            moonCheck.armPause = () => {{
                clearTimeout(moonCheck.pauseTimer);
                moonCheck.pauseTimer = setTimeout(() => {{
                    if (menu.hidden && moonCheck.state().replay) {{
                        const key = {{ code: "Escape", cancelable: true }};
                        window.dispatchEvent(new KeyboardEvent("keydown", key));
                        window.dispatchEvent(new KeyboardEvent("keyup", key));
                    }}
                }}, 22000);
            }};
            moonCheck.armPause();
            const sound = document.querySelector("#sound");
            if (sound.ariaLabel.startsWith("Выключить") && !sound.hidden) {{
                sound.click();
            }}
            document.querySelector("#tours").click();
            document.querySelector('[data-route="{route}"]').click();
            await new Promise(requestAnimationFrame);
            const state = moonCheck.state();
            if (!state.replay || state.deep !== {json.dumps(route == "trench")} ||
                    state.wander !== {json.dumps(route == "wander")}) {{
                throw new Error("Wrong tour.");
            }}
        """)

    def pause(self) -> None:
        self.evaluate("""
            clearTimeout(moonCheck.pauseTimer);
            if (document.querySelector("#menu").hidden) {
                const key = { code: "Escape", cancelable: true };
                window.dispatchEvent(new KeyboardEvent("keydown", key));
                window.dispatchEvent(new KeyboardEvent("keyup", key));
            }
        """)


def sensors(adb: list[str], host: str | None) -> dict[str, int]:
    # Report device-wide counters. Renderer RSS alone misses driver allocations.
    command = adb + [
        "shell",
        (
            "dumpsys battery | grep '^  temperature:'; "
            "dumpsys thermalservice | grep '^Thermal Status:'; "
            "grep -E '^(MemAvailable|GpuTotal):' /proc/meminfo"
        ),
    ]
    if host:
        command = [
            "ssh",
            "-o",
            "BatchMode=yes",
            "-o",
            "StrictHostKeyChecking=yes",
            "--",
            host,
            shlex.join(command),
        ]
    lines = subprocess.check_output(command, timeout=15, text=True)
    names = {
        "temperature": "battery_deci_c",
        "Thermal Status": "thermal",
        "MemAvailable": "available_kib",
        "GpuTotal": "gpu_total_kib",
    }
    result = {}
    for line in lines.splitlines():
        key, _, value = line.strip().partition(":")
        if key in names:
            result[names[key]] = int(value.split()[0])
    if "thermal" not in result:
        raise RuntimeError("The Android thermal status is unavailable.")
    return result


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--port", type=int, required=True, help="Local forwarded CDP port"
    )
    parser.add_argument("--url", default="http://127.0.0.1:4182/?verify")
    parser.add_argument("--ssh", help="Run adb on this host over SSH")
    parser.add_argument("--adb", default="adb", help="Path to adb on the USB host")
    parser.add_argument("--serial", help="Select one USB device")
    parser.add_argument("--windows", type=int, default=6, help="15 s windows per tour")
    parser.add_argument("--cycles", type=int, default=1)
    parser.add_argument("--name", default="phone", help="Report name in build/android/")
    args = parser.parse_args()
    if args.windows < 1 or args.cycles < 1 or Path(args.name).name != args.name:
        parser.error("Choose positive counts and a plain report name.")
    adb = [args.adb]
    if args.serial:
        adb.extend(["-s", args.serial])
    OUTPUT.mkdir(parents=True, exist_ok=True)
    path = OUTPUT / f"{args.name}.jsonl"
    initial = sensors(adb, args.ssh)
    print("Initial readings", initial, flush=True)
    if initial["thermal"] >= 3:
        raise SystemExit("Phone already reports severe thermal throttling.")
    url = target(args.port, args.url)
    with connect(url, proxy=None) as socket, path.open("w") as report:
        game = Game(socket, args.url)
        for cycle in range(args.cycles):
            for route in ROUTES:
                game.start(route)
                try:
                    for _ in range(args.windows):
                        sample = game.evaluate(f"return ({SAMPLE})(15);")
                        sample.update(sensors(adb, args.ssh))
                        sample.update(route=route, cycle=cycle)
                        print(json.dumps(sample), file=report, flush=True)
                        print(
                            f"{route} {sample['width']}×{sample['height']} "
                            f"{sample['fps']:.1f} fps, P95 {sample['p95_ms']:.1f} ms, "
                            f"thermal {sample['thermal']}",
                            flush=True,
                        )
                        if sample["thermal"] >= 3:
                            raise SystemExit("Stopped at severe thermal throttling.")
                finally:
                    game.pause()
    print(f"Android WebGPU report in {path}")


if __name__ == "__main__":
    main()
