#!/usr/bin/env -S uv run --script
# /// script
# requires-python = ">=3.15"
# dependencies = ["pillow==12.2.0", "playwright==1.66.1", "selenium==4.55.0"]
# ///
"""Inspect every encounter, from the shell to the reef and inside the lens."""

import argparse
import json
import subprocess
from contextlib import nullcontext
from html import escape
from pathlib import Path
from typing import Any

from PIL import Image, ImageChops, ImageStat
from playwright.sync_api import Page, sync_playwright
from verify import MOON
from verify_mobile import resize
from verify_web import browser_binary, state, temporary_site, wait_for_game
from web_checks import PLAYER_BOOK, TEST_BOOK, compare_recordings, expect

OUTPUT = Path("build/animal-checks")
FAUNA = json.loads(Path("assets/fauna.json").read_text())


def capture(path: Path, *options: str) -> dict[str, Any]:
    result = subprocess.run(
        [
            MOON,
            "--headless",
            "--width=1216",
            "--height=684",
            f"--shot={path}",
            *options,
        ],
        capture_output=True,
        text=True,
        check=False,
    )
    if result.returncode:
        raise RuntimeError(f"{path}: {result.stderr}")
    info = json.loads(result.stdout)
    expect(0 < info["frame_arena_peak"] <= 16384, f"Frame storage overflow at {path}")
    return info


def inside(path: Path) -> Image.Image:
    with Image.open(path) as image:
        # Keep the gold rim, answer lettering and success sparkles outside
        # the measurement. They should never mask a missing actor.
        return image.crop((624, 224, 796, 360)).convert("RGB")


def change(a: Image.Image, b: Image.Image) -> float:
    return sum(ImageStat.Stat(ImageChops.difference(a, b)).mean) / 3


def gallery(*, touch: bool) -> None:
    """Keep local comparisons out of the web release and the offline cache."""
    template = Path(__file__).with_name("fauna_gallery.html").read_text()
    options = [
        f'<option value="{escape(entry["id"])}">{escape(entry["name"])}</option>'
        for entry in FAUNA
    ]
    html = template.replace("<!-- animals -->", "\n            ".join(options))
    if touch:
        button = '<button data-view="touch">Сенсорный экран</button>'
        html = html.replace("<!-- touch -->", button)
    (OUTPUT / "index.html").write_text(html)


def check_native(animals: set[str] | None = None) -> None:
    # Keep partial captures out of the full gallery, including dives.json.
    output = OUTPUT if animals is None else Path("build/animal-focus")
    output.mkdir(parents=True, exist_ok=True)
    portraits = []
    results = []
    for i, entry in enumerate(FAUNA, 1):
        if animals is not None and entry["id"] not in animals:
            continue
        path = output / f"lens-{i}.png"
        pose = output / f"turn-{i}.png"
        subject = entry["name"]
        info = capture(path, f"--lens={i}", "--frame=105")
        expect(info["tick"] == 0, "Lens advanced the dive")
        capture(pose, f"--lens={i}", "--replay", "--frame=282")
        portrait = inside(path)
        motion = change(portrait, inside(pose))
        expect(motion > 2.0, f"No visible motion for {subject}")
        for previous in portraits:
            expect(
                change(portrait, previous) > 4.0,
                f"Repeated or empty portrait of {subject}",
            )
        portraits.append(portrait)
        dive = capture(output / f"dive-{i}.png", f"--observe={i}")
        story = capture(output / f"story-{i}.png", f"--story={i}", "--frame=57")
        expect(
            story["speaker"] == i and story["met"] == 1, f"Wrong narrator for {subject}"
        )
        expect(
            dive["phase"] == "Swim" and dive["tick"] > 0, f"Did not swim to {subject}"
        )
        results.append(
            {
                "name": subject,
                "arrival": dive["tick"],
                "position": dive["position"],
                "motion": round(motion, 2),
            }
        )
        print(i, subject, "at", dive["tick"], "ticks", flush=True)
    (output / "dives.json").write_text(
        json.dumps(results, ensure_ascii=False, indent=2) + "\n"
    )
    if animals is None:
        gallery(touch=False)
    print(f"Checked {len(results)} animals. Captures in {output}.")


def play_round(page: Page, index: int, seen: set[str]) -> None:
    portrait = index % 2 == 0
    if portrait:
        resize(page, 390, 844)
    else:
        resize(page, 844, 390)
    page.tap("#lens")
    page.wait_for_function("moonCheck.state().lens.phase === 'Asking'")
    question = state(page)["lens"]
    name = question["animal"]
    choices = question["choices"]
    expect(len(set(choices)) == 3 and choices.count(name) == 1, "Invalid choices")
    expect(name not in seen, f"Repeated {name} on round {index + 1}")
    seen.add(name)
    page.screenshot(path=OUTPUT / f"touch-{name}.png", scale="css")
    answer = choices.index(name)
    if portrait:
        page.touchscreen.tap(195, 634 + 75 * answer)
    else:
        page.touchscreen.tap(186 + 236 * answer, 335)
    page.wait_for_function("moonCheck.state().lens.phase === 'Leaving'")
    page.wait_for_selector("#lens")
    expect(state(page)["lens"]["solved"] == index + 1, f"Answer lost on {name}")
    print(index + 1, name, flush=True)


def check_recordings(page: Page) -> None:
    # This explicit diagnostic is the only consumer of every recording.
    # Check the browser decoder and each mapping before testing the quiz.
    audio = page.evaluate(
        """async animals => {
            const tracks = await (await fetch("assets.json")).json();
            const result = {};
            const decoder = new OfflineAudioContext(1, 1, 22050);
            for (const [index, id] of animals.entries()) {
                const name = "voice-" + id;
                const track = tracks[name];
                if (track.narrator !== index) {
                    throw new Error("Wrong speaker for " + name);
                }
                const url = track.url ?? "assets/" + name + ".bin";
                const response = await fetch(url, { integrity: track.integrity });
                const clip = await decoder.decodeAudioData(await response.arrayBuffer());
                const samples = clip.getChannelData(0);
                if (!response.ok || clip.numberOfChannels !== 1 || clip.duration > 11) {
                    throw new Error("Wrong format for " + name);
                }
                let energy = 0;
                for (const x of samples) {
                    energy += x * x;
                }
                result[id + ".wav"] = {
                    length: samples.length,
                    rms: Math.sqrt(energy / samples.length),
                };
            }
            return result;
        }""",
        [entry["id"] for entry in FAUNA],
    )
    compare_recordings(audio, dialogue=True)


def check_browser(url: str, *, voices_only: bool = False) -> None:
    with sync_playwright() as pw:
        browser = pw.chromium.launch(
            executable_path=browser_binary(pw), args=["--mute-audio"], headless=True
        )
        page = browser.new_page(
            viewport={"width": 390, "height": 844},
            has_touch=True,
            is_mobile=True,
            device_scale_factor=3,
        )
        page.set_default_timeout(12000)
        errors: list[str] = []
        page.on("pageerror", lambda exc: errors.append(str(exc)))
        page.on(
            "console",
            lambda msg: errors.append(msg.text) if msg.type == "error" else None,
        )
        page.goto(url, timeout=60000)
        wait_for_game(page)
        check_recordings(page)
        if voices_only:
            expect(not errors, "\n".join(errors))
            browser.close()
            return
        memory = page.evaluate("moonCheck.memory()")
        page.tap("#play")
        page.wait_for_function("moonCheck.state().tick>=80")
        before = page.evaluate("key=>localStorage.getItem(key)", TEST_BOOK)
        expect(sum(json.loads(before)["met"]) == 1, "Missing first encounter")
        seen: set[str] = set()
        for index in range(len(FAUNA)):
            play_round(page, index, seen)
        expect(seen == {entry["id"] for entry in FAUNA}, "Some animals never appeared")
        expect(
            memory == page.evaluate("moonCheck.memory()"), "The game grew its Wasm heap"
        )
        expect(page.evaluate("moonCheck.audio().state === 'running'"), "Audio stopped")
        expect(
            page.evaluate("key=>localStorage.getItem(key)", PLAYER_BOOK) is None,
            "Player journal changed",
        )
        expect(
            page.evaluate("key=>localStorage.getItem(key)", TEST_BOOK) == before,
            "Quiz changed the test journal",
        )
        expect(not errors, "\n".join(errors))
        browser.close()


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument(
        "--browser", action="store_true", help="Play all rounds by touch in Chromium"
    )
    mode.add_argument("--animals", nargs="+", choices=[entry["id"] for entry in FAUNA])
    mode.add_argument(
        "--voices-only",
        action="store_true",
        help="Compare Opus with WAV without playing the quiz",
    )
    parser.add_argument("--url", help="Check published quiz instead of local build")
    args = parser.parse_args()
    if args.url and args.animals:
        parser.error("--animals checks native models and cannot use --url")
    ids = {entry["id"] for entry in FAUNA}
    expect(len(ids) == len(FAUNA) == 50, "Expected 50 distinct animals")
    if args.browser or args.url or args.voices_only:
        OUTPUT.mkdir(parents=True, exist_ok=True)
        site = nullcontext(args.url + "?verify") if args.url else temporary_site()
        with site as url:
            check_browser(url, voices_only=args.voices_only)
        if args.voices_only:
            return
        if (OUTPUT / "dives.json").exists():
            gallery(touch=True)
        print(f"Checked {len(FAUNA)} animals. Captures in {OUTPUT}.")
    else:
        check_native(set(args.animals) if args.animals else None)


if __name__ == "__main__":
    main()
