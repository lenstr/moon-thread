"""Checks shared between Playwright (Chromium) and the system Firefox driver."""

import math
from collections.abc import Callable
from pathlib import Path
from typing import Any

from PIL import Image, ImageChops, ImageStat
from verify import run

OUTPUT = Path("build/web-checks")
WIDTH = 1216
HEIGHT = 684
STATE_FIELDS = (
    "tick",
    "phase",
    "leg",
    "stitches",
    "lights",
    "pearls",
    "manta",
    "riding",
    "crystal",
    "strings",
    "passages",
    "dyes",
    "color",
)


TEST_BOOK = "moon-thread:check:atlas-v1"
PLAYER_BOOK = "moon-thread:atlas-v1"
SAMPLE = Path(__file__).with_name("web_sample.js").read_text()


def expect(condition: bool, message: str) -> None:
    if not condition:
        raise RuntimeError(message)


def compare_scene(
    name: str,
    actual: dict[str, Any],
    route: int,
    tick: int,
    atlas: bool = False,
    hud: bool = False,
) -> float:
    native = OUTPUT / f"{name}-metal.png"
    web = OUTPUT / f"{name}.png"
    width, height = actual["width"], actual["height"]
    options = [
        f"--frame={tick}",
        f"--width={width}",
        f"--height={height}",
        f"--shot={native}",
    ]
    if route:
        options.append("--deep" if route == 1 else "--wander")
    if atlas:
        options.append("--map")
    if not hud:
        options.append("--no-hud")
    reference = run(*options)
    for field in STATE_FIELDS:
        expect(actual[field] == reference[field], f"{name}: mismatch for {field}")
    expect(
        math.dist(actual["position"], reference["position"]) < 0.002,
        f"{name}: position diverged",
    )
    with Image.open(native) as left, Image.open(web) as right:
        expect(left.size == right.size == (width, height), f"{name}: size mismatch")
        difference = ImageChops.difference(left.convert("RGB"), right.convert("RGB"))
        error = sum(ImageStat.Stat(difference).mean) / 3
        expect(error < 0.5, f"{name}: excessive mean RGB error {error:.4f}")
    print(f"{name}: tick {tick}, {actual['phase']}, mean RGB error {error:.4f}")
    return error


def profile_routes(
    sample: Callable[[dict[str, int]], dict[str, Any]], version: str
) -> list[dict[str, Any]]:
    results: list[dict[str, Any]] = []
    for name, route, start in (
        ("lagoon", 0, 430),
        ("trench", 1, 2950),
        ("wander", 2, 3950),
    ):
        for width, height in ((1920, 1080), (3840, 2160)):
            case = {
                "route": route,
                "tick": start,
                "width": width,
                "height": height,
                "count": 240,
            }
            result = sample(case)
            expect(result["visible"], "Game window was hidden during the measurement")
            expect(
                (result["width"], result["height"]) == (width, height),
                "Window changed size",
            )
            expect(result["frames"] == case["count"], "Some frames were not submitted")
            expect(
                result["replay"] and result["ticks"] > 0,
                "Replay interrupted during profiling",
            )
            elapsed_ticks = result["wall_ms"] * 60 / 1000
            expect(
                abs(result["ticks"] - elapsed_ticks) <= max(4, elapsed_ticks * 0.05),
                "Simulation clock diverged from the game clock",
            )
            expect(
                result["memory_growth"] == 0,
                "WebAssembly heap grew in the measured interval",
            )
            expect(result["frame_bytes"] <= 16384, "Frame arena grew unexpectedly")
            results.append(
                {"browser": version, "route": name, "start": start, **result}
            )
            print(
                f"{version} {name} {width}x{height}: {result['fps']:.1f} fps, "
                f"P95 {result['p95_ms']:.2f} ms, P99 {result['p99_ms']:.2f} ms",
                flush=True,
            )
    return results
