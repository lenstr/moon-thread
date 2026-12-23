#!/usr/bin/env -S uv run --script
# /// script
# requires-python = ">=3.13"
# dependencies = ["pillow==12.2.0"]
# ///
"""Exercise the actual wgpu renderer with deterministic simulation inputs."""

import json
import statistics
import subprocess
import sys
import wave
from pathlib import Path
from typing import Any

from PIL import Image, ImageChops, ImageStat

MOON = Path("build") / ("moon.exe" if sys.platform == "win32" else "moon")
OUTPUT = Path("build/checks")


def run(*options: str) -> dict[str, Any]:
    result = subprocess.run(
        [MOON, "--headless", "--replay", *options],
        check=True,
        stdout=subprocess.PIPE,
        text=True,
    )
    state = json.loads(result.stdout)
    if not 0 < state["frame_arena_peak"] <= 16384:
        raise RuntimeError(f"Unexpected frame storage: {state}")
    return state


def shot(name: str, tick: int, *options: str) -> dict[str, Any]:
    path = OUTPUT / f"{name}.png"
    state = run(
        "--width=1216", "--height=684", f"--shot={path}", f"--frame={tick}", *options
    )
    with Image.open(path) as image:
        if image.size != (1216, 684) or image.mode != "RGBA":
            raise RuntimeError(f"Bad framebuffer format for {path}")
        luma = image.convert("L")
        light = ImageStat.Stat(luma)
        if light.stddev[0] < 9 or not 11 < light.mean[0] < 247:
            raise RuntimeError(f"Flat or blank image at {path}")
        debug = any(opt.startswith("--debug") for opt in options)
        black_pixels = sum(luma.histogram()[:3])
        if not debug and black_pixels > 0.06 * image.width * image.height:
            raise RuntimeError(f"Black regions in {path}")
    if state["tick"] != tick or state["frames"]:
        raise RuntimeError(f"Replay ended on the wrong tick: {state}")
    return state


def check_stats(name: str, tick: int, *, atlas: bool = False) -> None:
    """Only the performance panel may change in a diagnostic still."""
    options = ["--map"] if atlas else []
    state = shot(name, tick, *options)
    stats = shot(f"{name}-stats", tick, "--stats", *options)
    if any(v != state[k] for k, v in stats.items() if k != "frame_arena_peak"):
        raise RuntimeError(f"Different replay state with --stats at {name}")
    with (
        Image.open(OUTPUT / f"{name}.png") as plain,
        Image.open(OUTPUT / f"{name}-stats.png") as overlay,
    ):
        delta = ImageChops.difference(plain.convert("RGB"), overlay.convert("RGB"))
        # Bound the panel with a few pixels of tolerance for rounding.
        bounds = (405, 2, 811, 36) if atlas else (895, 103, 1202, 584)
        region = delta.crop(bounds).convert("L")
        if ImageStat.Stat(region).mean[0] < 12:
            raise RuntimeError(f"Missing performance panel at {name}")
        delta.paste((0, 0, 0), bounds)
        if any(delta.convert("L").histogram()[2:]):
            raise RuntimeError(f"Diagnostics changed the scene at {name}")
        if not atlas:
            # The graph contains live data, so compare contrast rather than PNGs.
            graph = overlay.crop((918, 185, 1176, 221)).convert("L")
            if ImageStat.Stat(graph).stddev[0] < 10:
                raise RuntimeError("The live frame-time graph is empty")


def check_lens() -> None:
    """Compare the swimmers inside the glass, independently of the answer row."""
    portraits: list[Image.Image] = []
    for index, name in enumerate(("turtle", "ray", "whale", "jelly", "fish"), 1):
        path = OUTPUT / f"lens-{name}.png"
        state = run(
            "--width=1216",
            "--height=684",
            f"--lens={index}",
            "--frame=105",
            f"--shot={path}",
        )
        if state["tick"] != 0:
            raise RuntimeError(f"The dive advanced while looking at {name}")
        with Image.open(path) as image:
            subject = image.crop((624, 248, 810, 360)).convert("L")
        for previous in portraits:
            delta = ImageChops.difference(subject, previous)
            if ImageStat.Stat(delta).mean[0] < 8:
                raise RuntimeError(
                    f"Indistinguishable swimmer inside the lens at {name}"
                )
        portraits.append(subject)
    resumed = OUTPUT / "lens-resumed.png"
    state = run(
        "--width=1216",
        "--height=684",
        "--lens=1",
        "--frame=397",
        "--no-hud",
        f"--shot={resumed}",
    )
    if (
        state["tick"] != 6
        or resumed.read_bytes() != (OUTPUT / "awakening.png").read_bytes()
    ):
        raise RuntimeError("The farewell changed the original dive")


def check_sound() -> None:
    for source in json.loads(Path("assets/audio/production.json").read_text()):
        path = Path("assets/audio") / source["file"]
        with wave.open(str(path)) as clip:
            if (clip.getnchannels(), clip.getframerate(), clip.getsampwidth()) != (
                1,
                44100,
                2,
            ):
                raise RuntimeError(f"Unsupported WAV format: {path}")
            if clip.getnframes() < 44100:
                raise RuntimeError(f"Truncated audio: {path}")


def main() -> None:
    OUTPUT.mkdir(parents=True, exist_ok=True)
    check_sound()
    report = {}
    scenes = [
        ("awakening", 6, "Waking", 0, 0),
        ("star", 117, "Answer", 0, 0),
        ("mermaids", 355, "Swim", 0, 0),
        ("reef", 377, "Swim", 0, 0),
        ("whale", 600, "Swim", 1, 0),
        ("school", 870, "Swim", 2, 0),
        ("leviathan", 1030, "Swim", 2, 0),
        ("gates", 1300, "Swim", 3, 1),
        ("lilies", 2500, "Swim", 3, 2),
        ("family", 2920, "Swim", 3, 2),
        ("beacon", 3500, "Beacon", 3, 3),
        ("home", 3890, "Home", 3, 3),
        ("moonlight", 7200, "Home", 3, 3),
    ]
    for name, tick, phase, count, lights in scenes:
        state = shot(name, tick, "--no-hud")
        if (state["phase"], state["stitches"], state["lights"]) != (
            phase,
            count,
            lights,
        ):
            raise RuntimeError(f"Unexpected state at {name}: {state}")
        report[name] = state
    check_lens()
    for name, tick, lights in (
        ("spiral", 1290, 0),
        ("chimes", 2750, 1),
        ("updraft", 3220, 2),
        ("caravel", 4260, 2),
        ("deep-home", 5450, 3),
    ):
        state = shot(name, tick, "--deep", "--no-hud")
        if state["lights"] != lights or state["stitches"] != 0:
            raise RuntimeError(f"Unexpected state at {name}: {state}")
        report[name] = state
    if report["deep-home"]["phase"] != "Home":
        raise RuntimeError("The second route did not reach the beacon")
    for name, tick in (
        ("lanterns", 1250),
        ("weaver", 1700),
        ("passage", 2480),
        ("crystal", 3150),
        ("harp", 4210),
        ("manta", 5150),
    ):
        report[name] = shot(name, tick, "--wander", "--no-hud")
    if not report["weaver"]["riding"] or report["passage"]["color"] != 2:
        raise RuntimeError("The manta or the weaver interaction was lost")
    shot("current", 415, "--camera=-155,11,-72,-170,11,-72", "--no-hud")
    shot("gifts", 5400, "--wander", "--map")
    shot("shell-view", 117, "--camera=5.3,1.35,-12.1,-.42,1.3,0", "--no-hud")
    with Image.open(OUTPUT / "shell-view.png") as image:
        # The shell at the first blue pearl once filled this entire area.
        through_shell = image.crop((555, 285, 661, 399)).convert("L")
        if ImageStat.Stat(through_shell).stddev[0] < 20:
            raise RuntimeError("The blue shell is hiding Lumi")
    check_stats("atlas", 2210, atlas=True)
    check_stats("hud", 117)
    for page in ("title", "guide", "routes", "pause"):
        shot(page, 117, f"--{page}")
    menus = {
        (OUTPUT / f"{page}.png").read_bytes()
        for page in ("title", "guide", "routes", "pause", "hud")
    }
    if len(menus) != 5:
        raise RuntimeError("Two native interface screens are identical")
    shot("repeat", 600, "--no-hud")
    if (OUTPUT / "repeat.png").read_bytes() != (OUTPUT / "whale.png").read_bytes():
        raise RuntimeError("Two local renders of the same view produced different PNGs")
    if (OUTPUT / "hud.png").read_bytes() == (OUTPUT / "star.png").read_bytes():
        raise RuntimeError("No visible UI")
    for mode, name in enumerate(("normals", "albedo", "shadows", "depth"), 1):
        shot(name, 117, f"--debug={mode}")
    shot("portrait", 117, "--camera=0.63,1.58,1.91,-0.43,1.51,0", "--no-hud")
    runs = [run("--width=1920", "--height=1080", "--bench=3900") for _ in range(3)]
    report["trench"] = run("--width=1920", "--height=1080", "--deep", "--bench=5450")
    if not all(
        item["phase"] == "Home" and item["lights"] == 3
        for item in [*runs, report["trench"]]
    ):
        raise RuntimeError("The benchmark failed to finish the game")
    tour = run("--width=1920", "--height=1080", "--wander", "--bench=5400")
    expected = {
        "phase": "Swim",
        "lights": 0,
        "pearls": 5,
        "manta": True,
        "riding": True,
        "crystal": True,
        "strings": 5,
        "passages": 1,
        "dyes": 1,
    }
    if any(tour[key] != value for key, value in expected.items()):
        raise RuntimeError(f"Unexpected discoveries on the free swim: {tour}")
    report["tour"] = tour
    median = statistics.median(item["ms_per_frame"] for item in runs)
    report["runs"] = runs
    report["median_ms"] = median
    (OUTPUT / "report.json").write_text(json.dumps(report, indent=2) + "\n")
    print(f"Replay and captures OK. Median at 1920 × 1080: {median:.3f} ms/frame.")


if __name__ == "__main__":
    main()
