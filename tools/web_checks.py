"""Checks shared between Playwright (Chromium) and the system Firefox driver."""

import math
import statistics
import time
import wave
from array import array
from collections.abc import Callable
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
from typing import Any

from PIL import Image, ImageChops, ImageStat
from power import gpu_watts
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


def compare_recordings(
    recordings: dict[str, dict[str, float]], *, dialogue: bool = False
) -> None:
    """Compare the browser decoder with the original mono PCM used by SDL."""
    directory = Path("assets/audio/voices" if dialogue else "assets/audio")
    rate = 22050 if dialogue else 44100
    originals = sorted(directory.glob("*.wav"))
    expect(set(recordings) == {path.name for path in originals}, "Wrong sound bank")
    worst_db = 0.0
    for path in originals:
        with wave.open(str(path)) as clip:
            expect(clip.getparams()[:3] == (1, 2, rate), f"Unexpected PCM: {path}")
            samples = array("h", clip.readframes(clip.getnframes()))
        audio = recordings[path.name]
        # Rounding from Opus' 48 kHz clock can cost one output sample.
        expect(abs(audio["length"] - len(samples)) <= 1, f"Duration changed: {path}")
        rms = math.sqrt(sum(x * x for x in samples) / len(samples)) / 32768
        delta = abs(20 * math.log10(audio["rms"] / rms))
        worst_db = max(worst_db, delta)
        expect(delta < 0.25, f"Level changed by {delta:.3f} dB: {path}")
        if path.name in {"moon.wav", "water.wav"}:
            seam = abs(samples[-1] - samples[0]) / 32768
            expect(audio["seam"] <= seam + 0.01, f"Discontinuous loop: {path}")
    print(f"Web Audio: {len(originals)} clips, largest RMS change {worst_db:.3f} dB")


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


def atlas_power(read_state: Callable[[], dict[str, Any]]) -> dict[str, Any]:
    # Leave the browser event-driven. Even polling rAF would wake the tab.
    first = read_state()
    expect(first["map_open"], "Atlas was not on screen")
    readings = gpu_watts(time.time())
    final = read_state()
    expect(first == final, "The idle atlas advanced or redrew")
    watts = statistics.mean(readings)
    print(f"Idle atlas: no submissions, GPU {watts:.2f} W", flush=True)
    return {"frames": 0, "gpu_watts": watts, "samples": len(readings)}


Sample = Callable[[dict[str, int]], dict[str, Any]]


def profile_with_power(sample: Sample, case: dict[str, int]) -> dict[str, Any]:
    # Use the same 1.5–4.5 second window as the native Metal profiler.
    # Run macmon in parallel, keeping the browser driver on the main thread.
    with ThreadPoolExecutor(max_workers=1) as pool:
        readings = pool.submit(gpu_watts, time.time())
        start = time.monotonic()
        result = sample(case)
        expect(time.monotonic() - start >= 4.5, "GPU sampling outlasted the replay")
        watts = readings.result()
    return {**result, "gpu_watts": statistics.mean(watts), "samples": len(watts)}


def profile_routes(sample: Sample, version: str, power: bool) -> list[dict[str, Any]]:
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
                "count": 600 if power else 240,
            }
            result = profile_with_power(sample, case) if power else sample(case)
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
            usage = f", GPU {result['gpu_watts']:.2f} W" if power else ""
            print(
                f"{version} {name} {width}x{height}: {result['fps']:.1f} fps, "
                f"P95 {result['p95_ms']:.2f} ms, P99 {result['p99_ms']:.2f} ms{usage}",
                flush=True,
            )
    return results
