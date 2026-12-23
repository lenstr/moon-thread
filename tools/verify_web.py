#!/usr/bin/env -S uv run --script
# /// script
# requires-python = ">=3.15"
# dependencies = ["pillow==12.2.0", "playwright==1.66.1", "selenium==4.55.0"]
# ///
"""Verify the shipped web build on a real WebGPU adapter in a disposable profile."""

import argparse
import json
import os
import shutil
from collections.abc import Iterator
from contextlib import contextmanager, nullcontext
from pathlib import Path
from threading import Thread
from typing import Any

from PIL import Image, ImageStat
from playwright.sync_api import Browser, FloatRect, Page, Playwright, sync_playwright
from web_checks import (
    HEIGHT,
    OUTPUT,
    PLAYER_BOOK,
    SAMPLE,
    TEST_BOOK,
    WIDTH,
    atlas_power,
    compare_recordings,
    compare_scene,
    expect,
    profile_routes,
)
from web_firefox import check_firefox
from web_server import server


@contextmanager
def temporary_site(root: Path = Path("build/web-release")) -> Iterator[str]:
    with server(0, root) as http:
        worker = Thread(target=http.serve_forever, daemon=True)
        worker.start()
        try:
            yield f"http://127.0.0.1:{http.server_port}/?verify"
        finally:
            http.shutdown()
            worker.join()


def browser_binary(pw: Playwright) -> Path:
    location = os.environ.get("MOON_BROWSER")
    if location:
        return Path(location).expanduser()
    for path in [
        Path("/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"),
        Path("/Applications/Brave Browser.app/Contents/MacOS/Brave Browser"),
        Path("/Applications/Chromium.app/Contents/MacOS/Chromium"),
        Path(pw.chromium.executable_path),
    ]:
        if path.is_file():
            return path
    raise SystemExit(
        "Install Chrome or Brave, or set MOON_BROWSER to a Chromium executable."
    )


def state(page: Page) -> dict[str, Any]:
    return page.evaluate("moonCheck.state()")


def frames(page: Page, count: int) -> None:
    page.evaluate(
        """count => new Promise(resolve => {
            function next() {
                if (--count === 0) {
                    resolve();
                } else {
                    requestAnimationFrame(next);
                }
            }
            requestAnimationFrame(next);
        })""",
        count,
    )


def wait_for_assets(page: Page, *, restoring: bool) -> None:
    # A restore without a warm HTTP cache can fetch the whole scene again.
    # Give each percentage point its own deadline on a slow connection.
    threshold = 0.01
    while True:
        progress = page.wait_for_function(
            """({next, restoring}) => {
                const menu = document.querySelector("#menu");
                const ready = restoring
                    ? !menu.hidden && menu.classList.contains("paused")
                    : window.moonCheck;
                if (ready || !document.querySelector("#problem").hidden) {
                    return "finished";
                }
                // device.lost runs asynchronously. Ignore the previous
                // upload's completed progress bar until the new one opens.
                if (restoring && !menu.classList.contains("restoring")) {
                    return false;
                }
                const value = document.querySelector("#progress").value;
                return value >= next && value;
            }""",
            arg={"next": threshold, "restoring": restoring},
            timeout=45000,
        )
        value = progress.json_value()
        progress.dispose()
        if value == "finished":
            break
        threshold = value + 0.01
    expect(page.is_hidden("#problem"), page.inner_text("#message"))


def wait_for_game(page: Page) -> None:
    wait_for_assets(page, restoring=False)
    page.evaluate("document.fonts.ready")
    frames(page, 3)


def hold(page: Page, key: str, ticks: int) -> None:
    page.keyboard.down(key)
    end = state(page)["tick"] + ticks
    page.wait_for_function("tick => moonCheck.state().tick >= tick", arg=end)
    page.keyboard.up(key)


def check_lens(page: Page) -> None:
    """Open with the mouse, correct a mistake, then cancel a second round."""
    initial = page.evaluate("moonCheck.audio().starts")
    page.mouse.click(WIDTH - 50, HEIGHT - 50)
    page.wait_for_function("moonCheck.state().lens.phase === 'Asking'")
    frozen = state(page)
    lens = frozen["lens"]
    expect(len(set(lens["choices"])) == 3, "Duplicate animal cards")
    answer = lens["choices"].index(lens["animal"])
    wrong = (answer + 1) % 3
    page.screenshot(path=OUTPUT / "lens.png")
    page.keyboard.press(str(wrong + 1))
    page.wait_for_function("i => moonCheck.state().lens.missed[i]", arg=wrong)
    page.keyboard.press(str(wrong + 1))
    page.keyboard.press("ArrowLeft")
    page.mouse.wheel(0, -180)
    frames(page, 5)
    retry = state(page)
    expect(retry["lens"]["focus"] == answer, "Wrong keyboard focus after a hint")
    for field in ("tick", "position", "yaw", "pitch", "zoom", "pearls", "phase"):
        expect(frozen[field] == retry[field], f"Lens changed {field}")
    page.keyboard.press("Enter")
    page.wait_for_function("moonCheck.state().lens.phase === 'Leaving'")
    page.wait_for_function("moonCheck.state().lens.phase === 'Closed'")
    expect(state(page)["lens"]["solved"] == 1, "The animal did not swim away")
    after = page.evaluate("moonCheck.audio().starts")
    for index, count in ((3, 2), (8, 1), (9, 1), (10, 1), (11, 1)):
        expect(after[index] - initial[index] == count, f"Wrong lens sound {index}")
    page.keyboard.press("l")
    page.wait_for_function("moonCheck.state().lens.phase === 'Asking'")
    expect(state(page)["lens"]["animal"] != lens["animal"], "Repeated encounter")
    page.keyboard.press("Escape")
    expect(state(page)["lens"]["phase"] == "Closed", "Escape did not put the lens away")
    expect(page.is_hidden("#menu"), "Closing the lens opened the pause screen")


def check_story(page: Page) -> None:
    page.mouse.click(902, 428)
    page.wait_for_function("moonCheck.audio().narrator === 2")
    expect(state(page)["speaker"] == 2, "Tapped ray and heard the wrong story")
    page.screenshot(path=OUTPUT / "ray-speaking.png")
    page.keyboard.press("m")
    page.wait_for_function("moonCheck.audio().muted && moonCheck.audio().rms < 0.00001")
    expect(
        page.evaluate("moonCheck.audio().narrator") == 2, "Mute interrupted the line"
    )
    page.keyboard.press("m")
    page.wait_for_function("!moonCheck.audio().muted && moonCheck.audio().rms > 0.0001")
    page.mouse.click(1165, 49)
    page.wait_for_function("moonCheck.audio().state === 'suspended'")
    paused = state(page)["tick"]
    frames(page, 4)
    expect(state(page)["tick"] == paused, "Subtitle expired on pause")
    page.click("#play")
    page.wait_for_function("moonCheck.audio().state === 'running'")
    expect(page.evaluate("moonCheck.audio().stories") == 1, "Pause restarted a story")
    page.keyboard.press("Escape")
    page.wait_for_function("moonCheck.audio().narrator === 0")
    expect(page.is_hidden("#menu"), "Closing the story paused the dive")
    page.keyboard.press("b")
    page.wait_for_function("moonCheck.audio().stories === 2")
    page.keyboard.press("l")
    page.wait_for_function("moonCheck.state().lens.phase === 'Asking'")
    expect(state(page)["speaker"] == 0, "Lens gave away the name")
    expect(
        page.evaluate("moonCheck.audio().narrator") == 0, "Story leaked into the quiz"
    )
    page.keyboard.press("l")


def check_controls(page: Page) -> None:
    keyboard = page.keyboard
    page.screenshot(path=OUTPUT / "title.png")
    page.click("#help")
    expect(page.is_visible("#guide"), "Missing keyboard help")
    keyboard.press("Escape")
    audio = page.evaluate("moonCheck.audio()")
    expect(audio["state"] == "idle" and audio["voices"] == 0, "Audio before a gesture")
    expect(audio["files"] == 7, "Some audio assets failed to decode")
    compare_recordings(page.evaluate("moonCheck.recordings()"))
    page.click("#play")
    page.wait_for_function("moonCheck.state().tick >= 80")
    expect(state(page)["animal"] == "Скат", "The ray has no name by the shell")
    expect(state(page)["met"] == 1, "The first encounter was not recorded once")
    page.screenshot(path=OUTPUT / "first-encounter.png")
    page.wait_for_function(
        "moonCheck.audio().state === 'running' && moonCheck.audio().rms > 0.0001"
    )
    expect(
        page.evaluate("moonCheck.audio().starts.slice(0, 3)") == [1, 1, 2],
        "Music or calls missing",
    )
    check_story(page)
    before_spell = page.evaluate("moonCheck.audio().starts[3]")
    keyboard.press("e")
    page.wait_for_function("moonCheck.state().phase === 'Swim'")
    page.wait_for_function("moonCheck.audio().starts[4] === 1")
    expect(
        page.evaluate("moonCheck.audio().starts[3]") == before_spell + 1,
        "Missing wand sound",
    )
    keyboard.press("e")
    page.wait_for_function("moonCheck.audio().starts[7] === 2")
    expect(
        page.evaluate("moonCheck.audio().starts.slice(7)") == [2, 0, 2, 3, 1],
        "Missing or repeated note in the mermaids' duet",
    )
    check_lens(page)
    expect(state(page)["met"] == 1, "Solving the quiz gave a free discovery")
    keyboard.press("m")
    page.wait_for_function("moonCheck.audio().muted && moonCheck.audio().rms < 0.00001")
    keyboard.press("m")
    page.wait_for_function("!moonCheck.audio().muted && moonCheck.audio().rms > 0.0001")
    hold(page, "w", 16)
    expect(state(page)["position"][2] < -0.5, "W did not move forward")
    hold(page, "ArrowRight", 20)
    expect(state(page)["position"][0] > 0, "ArrowRight did not move right")
    hold(page, "Space", 24)
    expect(state(page)["position"][1] > 2, "Space did not ascend")
    hold(page, "c", 30)
    expect(state(page)["position"][1] < 2, "C did not dive")
    page.mouse.move(350, 240)
    page.mouse.down()
    page.mouse.move(442, 280, steps=4)
    page.mouse.up()
    page.mouse.wheel(0, -70)
    frames(page, 8)
    view = state(page)
    expect(view["yaw"] < -0.3 and view["pitch"] > 0.2, "Camera drag was lost")
    expect(view["zoom"] < 3.8, "Mouse wheel did not change camera distance")
    keyboard.press("q")
    page.wait_for_function("moonCheck.state().dash > 0")
    keyboard.press("h")
    expect(not state(page)["hud"], "HUD was not hidden")
    keyboard.press("h")
    keyboard.press("F1")
    expect(state(page)["debug"] == 1, "Debug render mode was not enabled")
    keyboard.press("Tab")
    frames(page, 3)
    atlas = state(page)
    expect(atlas["map_open"] and atlas["debug"] == 0, "Atlas did not open")
    frames(page, 12)
    expect(atlas == state(page), "Idle atlas advanced or redrew")
    keyboard.press("ArrowRight")
    expect(state(page)["selection"] == 1, "Atlas selection failed")
    keyboard.press("s")
    keyboard.press("Enter")
    expect(state(page)["pin"] == 2, "Atlas course was not set")
    keyboard.press("Tab")
    # Picking uses the last rendered dial. Wait until it is visible before
    # sending a native click that can otherwise precede requestAnimationFrame.
    page.wait_for_selector("#ocean.atlas")
    page.mouse.click(285, 340)
    expect(state(page)["pin"] == 8, "Mouse did not place a free pin")
    keyboard.press("x")
    expect(state(page)["pin"] == 0, "X did not clear the course")
    keyboard.press("Tab")
    keyboard.press("l")
    keyboard.press("ArrowLeft")
    keyboard.press("ArrowUp")
    frames(page, 3)
    guide = state(page)["guide"]
    expect(guide["open"] and guide["cursor"] == 44, "Guide did not wrap between pages")
    page.screenshot(path=OUTPUT / "animals.png")
    keyboard.press("Enter")
    expect(state(page)["guide"]["tracked"] == "Shark", "Wrong field-guide route")
    keyboard.press("x")
    keyboard.press("Escape")
    paused = state(page)
    page.wait_for_function("moonCheck.audio().state === 'suspended'")
    frames(page, 6)
    expect(page.is_visible("#menu") and paused == state(page), "Esc did not pause")
    keyboard.press("Escape")
    frames(page, 8)
    expect(state(page)["tick"] > paused["tick"], "Esc did not resume")
    page.wait_for_function("moonCheck.audio().state === 'running'")
    keyboard.press("f")
    page.wait_for_function("document.fullscreenElement !== null")
    keyboard.press("f")
    page.wait_for_function("document.fullscreenElement === null")
    keyboard.press("r")
    frames(page, 5)
    expect(abs(state(page)["position"][2]) < 0.01, "R did not reset the dive")


def check_browser_menus(page: Page) -> None:
    keyboard = page.keyboard
    keyboard.press("Escape")
    page.screenshot(path=OUTPUT / "pause.png")
    empty = page.locator("#menu :visible > svg use").evaluate_all(
        "icons => icons.filter(icon => !icon.getBBox().width).map(icon => icon.getAttribute('href'))"
    )
    expect(not empty, f"Missing menu icons {empty}")
    page.click("#hints")
    expect(not state(page)["hud"], "Pause menu did not turn off hints")
    page.click("#hints")
    page.click("#sound")
    expect(page.evaluate("moonCheck.audio().muted"), "Menu mute failed")
    page.click("#sound")
    page.click("#atlas")
    frames(page, 4)
    expect(state(page)["map_open"], "Pause menu did not open the atlas")
    keyboard.press("Escape")
    keyboard.press("Escape")
    original = state(page)
    for route in ("lagoon", "trench", "wander"):
        page.click("#tours")
        if route == "lagoon":
            page.screenshot(path=OUTPUT / "routes.png")
            keyboard.press("Enter")
        else:
            page.click(f'[data-route="{route}"]')
        frames(page, 6)
        demo = state(page)
        expect(demo["replay"] and not demo["map_open"], f"Could not start {route}")
        expect(demo["deep"] == (route == "trench"), f"Wrong deep flag in {route}")
        expect(demo["wander"] == (route == "wander"), f"Wrong wander flag in {route}")
        keyboard.press("Escape")
    page.click("#home")
    player = state(page)
    expect(
        not player["replay"] and player["position"] == original["position"], "Lost dive"
    )
    keyboard.press("Escape")
    with page.expect_download() as download:
        page.click("#capture")
    expect(download.value.suggested_filename.endswith(".png"), "No PNG from menu")
    expect(page.is_hidden("#menu"), "Menu covered the capture")


def check_demos(page: Page) -> None:
    for key, deep, wander in [
        ("p", False, False),
        ("Shift+p", True, False),
        ("Alt+p", False, True),
    ]:
        original = state(page)
        page.keyboard.press(key)
        frames(page, 8)
        demo = state(page)
        expect(demo["replay"] and (demo["deep"], demo["wander"]) == (deep, wander), key)
        page.keyboard.press("p")
        restored = state(page)
        expect(not restored["replay"], f"Could not leave {key}")
        expect(restored["position"] == original["position"], "Manual dive was lost")
    page.keyboard.press("p")
    page.keyboard.down("ArrowUp")
    page.wait_for_function("!moonCheck.state().replay")
    frames(page, 5)
    page.keyboard.up("ArrowUp")
    expect(not state(page)["replay"], "Movement did not interrupt the demonstration")


def check_panel(page: Page) -> dict[str, Any]:
    page.keyboard.press("F4")
    frames(page, 200)
    stats = state(page)
    expect(
        stats["stats"]
        and stats["frames"]["mean"]["interval"] > 0
        and stats["intervals"] == 180,
        "Missing F4 frame history",
    )
    expect(stats["frame_arena_peak"] <= 16384, "Frame arena grew unexpectedly")
    if page.evaluate("moonCheck.timestamps"):
        expect(stats["gpu_samples"] > 0, "No GPU timestamp pairs")
    page.screenshot(path=OUTPUT / "stats.png")
    page.keyboard.press("Tab")
    frames(page, 3)
    with page.expect_download(timeout=15000) as captured:
        page.keyboard.press("F2")
    path = OUTPUT / "atlas-stats.png"
    captured.value.save_as(path)
    with Image.open(path) as image:
        expect(image.size == (WIDTH, HEIGHT), "F2 used a different resolution")
        expect(
            ImageStat.Stat(image.convert("L")).stddev[0] > 10,
            "F2 produced a blank frame",
        )
    page.set_viewport_size({"width": 1051, "height": 619})
    page.wait_for_function("moonCheck.state().width === 1051")
    expect(state(page)["map_open"], "Resize closed the atlas")
    page.set_viewport_size({"width": WIDTH, "height": HEIGHT})
    page.wait_for_function("moonCheck.state().width === 1216")
    page.keyboard.press("Escape")
    page.keyboard.press("F4")
    expect(not state(page)["stats"], "F4 did not turn off")
    return stats


def collect_pearl(page: Page) -> None:
    keyboard = page.keyboard
    keyboard.press("r")
    keyboard.down("s")
    keyboard.down("a")
    page.wait_for_function("moonCheck.state().position[0] < -2.35")
    keyboard.up("a")
    page.wait_for_function("moonCheck.state().pearls > 0")
    keyboard.up("s")


def check_second_story(page: Page) -> None:
    """Swim to the crab from the shell and look past Lumi's shoulder."""
    keyboard = page.keyboard
    keyboard.press("r")
    page.wait_for_function("moonCheck.state().tick >= 80")
    if state(page)["phase"] == "Answer":
        keyboard.press("e")
    page.wait_for_function("moonCheck.state().phase === 'Swim'")
    for key in ("Tab", "l", "ArrowRight", "ArrowDown", "ArrowDown", "Enter"):
        keyboard.press(key)
    expect(state(page)["guide"]["tracked"] == "Crab", "Wrong field-guide route")
    keyboard.down("w")
    try:
        page.wait_for_function("moonCheck.state().position[2] <= -4.7")
    finally:
        keyboard.up("w")
    frames(page, 24)
    expect(state(page)["animal"] != "Краб", "Named a crab hidden behind Lumi")
    page.mouse.move(735, 344)
    page.mouse.down()
    page.mouse.move(587, 444, steps=9)
    page.mouse.up()
    page.wait_for_function("moonCheck.state().animal === 'Краб'")
    keyboard.press("b")
    page.wait_for_function("moonCheck.audio().narrator === 8")
    page.screenshot(path=OUTPUT / "crab-speaking.png")
    expect(state(page)["met"] >= 2, "The second storyteller was not recorded")
    keyboard.press("b")
    page.wait_for_function("moonCheck.audio().narrator === 0")


def check_journal(page: Page) -> None:
    keyboard = page.keyboard
    collect_pearl(page)
    saved = page.evaluate("key => localStorage.getItem(key)", TEST_BOOK)
    expect(json.loads(saved)["pearls"][0], "Pearl behind the shell was not saved")
    count = sum(json.loads(saved)["met"])
    expect(count >= 1, "Missing wildlife in the saved journal")
    expect(
        page.evaluate("key => localStorage.getItem(key)", PLAYER_BOOK) is None,
        "Check mode wrote the player journal",
    )
    page.reload()
    wait_for_game(page)
    restored = state(page)
    expect(restored["writable"] and restored["pearls"] == 1, "Reload lost the pearl")
    expect(restored["met"] == count, "Reload lost the wildlife list")
    expect(
        restored["tick"] == 0 and restored["position"][2] == 0,
        "Reload did not start at the shell",
    )
    keyboard.press("Enter")
    frames(page, 5)
    keyboard.press("p")
    page.wait_for_function("moonCheck.state().tick >= 245")
    expect(
        state(page)["replay"] and state(page)["pearls"] == 0, "Demo inherited progress"
    )
    expect(
        page.evaluate("key => localStorage.getItem(key)", TEST_BOOK) == saved,
        "Demo overwrote progress",
    )
    keyboard.press("p")
    expect(state(page)["pearls"] == 1, "Leaving the demo lost the pearl")
    expect(state(page)["met"] == count, "Demo changed the discovery count")


def check_city(page: Page) -> None:
    """Follow the selected thread from the shell without setting world coordinates."""
    keyboard = page.keyboard
    keyboard.press("r")
    keyboard.press("Tab")
    page.wait_for_function("moonCheck.state().map_open")
    frames(page, 3)
    page.screenshot(path=OUTPUT / "city-map.png")
    page.mouse.click(815, 516)
    page.wait_for_function("moonCheck.state().pin === 10")
    before = state(page)
    page.mouse.move(840, 315)
    page.mouse.down()
    page.mouse.move(447, 315, steps=9)
    page.mouse.up()
    keyboard.press("n")
    for i, stop in enumerate((-15.5, -28, -46.1), 1):
        keyboard.down("w")
        try:
            page.wait_for_function("x => moonCheck.state().position[0] < x", arg=stop)
        finally:
            keyboard.up("w")
        keyboard.press("e")
        page.wait_for_function("n => moonCheck.state().lanterns === n", arg=i)
        page.wait_for_function(
            "t => moonCheck.state().tick >= t", arg=state(page)["tick"] + 80
        )
        page.screenshot(path=OUTPUT / f"city-{i}.png")
    final = state(page)
    expect(final["pin"] == 0 and final["duet_start"] > 0, "Missing palace duet")
    expect(final["lights"] == before["lights"], "Lanterns counted as beacon lights")
    page.reload()
    wait_for_game(page)
    restored = state(page)
    expect(
        restored["writable"] and restored["lanterns"] == 3, "City went dark on reload"
    )
    expect(restored["pearls"] == before["pearls"], "Lost the previous journal")
    page.click("#play")


def check_bedtime(page: Page) -> None:
    keyboard = page.keyboard
    keyboard.press("r")
    keyboard.press("Tab")
    keyboard.press("ArrowUp")
    keyboard.press("Enter")
    page.wait_for_function("moonCheck.state().pin === 11")
    for key, axis, end in (("a", 0, -15.05), ("w", 2, -7.46)):
        keyboard.down(key)
        try:
            page.wait_for_function(
                "([i,end]) => moonCheck.state().position[i] < end", arg=[axis, end]
            )
        finally:
            keyboard.up(key)
        frames(page, 14)
    before = state(page)
    page.screenshot(path=OUTPUT / "bedroom.png")
    keyboard.press("e")
    page.wait_for_function(
        "moonCheck.state().resting && moonCheck.state().solar_phase >= .5"
    )
    page.screenshot(path=OUTPUT / "asleep.png")
    keyboard.press("Escape")
    page.wait_for_selector("#play")
    frozen = state(page)["tick"]
    frames(page, 8)
    expect(state(page)["tick"] == frozen, "Sleep continued on pause")
    page.click("#play")
    page.wait_for_function("!moonCheck.state().resting")
    morning = state(page)
    expect(0.8 <= morning["solar_phase"] < 0.82, "Lumi did not wake in the morning")
    expect(morning["pin"] == 0, "Home pin stayed set")
    for field in ("pearls", "lanterns", "lights"):
        expect(morning[field] == before[field], f"Rest changed {field}")
    page.screenshot(path=OUTPUT / "morning.png")
    hold(page, "s", 26)
    expect(
        state(page)["position"][2] > morning["position"][2] + 0.7, "Cannot leave bed"
    )


def check_read_only(page: Page) -> None:
    # A different tab changed the journal. Make a discovery and confirm
    # that the old tab cannot overwrite the more recent value.
    newer = page.evaluate("key => localStorage.getItem(key)", TEST_BOOK)
    page.evaluate("key => localStorage.removeItem(key)", TEST_BOOK)
    page.reload()
    wait_for_game(page)
    expect(state(page)["pearls"] == 0, "Stale profile setup failed")
    page.evaluate(
        "([key, value]) => localStorage.setItem(key, value)", [TEST_BOOK, newer]
    )
    page.click("#play")
    collect_pearl(page)
    expect(not state(page)["writable"], "Unexpected overwrite of a concurrent save")
    expect(
        page.evaluate("key => localStorage.getItem(key)", TEST_BOOK) == newer,
        "The more recent journal was lost",
    )

    # A broken entry is left intact even after another discovery.
    page.evaluate("key => localStorage.setItem(key, '{broken')", TEST_BOOK)
    page.reload()
    wait_for_game(page)
    expect(not state(page)["writable"], "Invalid journal accepted")
    page.click("#play")
    collect_pearl(page)
    expect(state(page)["phase"] == "Swim", "Unavailable storage blocked swimming")
    expect(
        page.evaluate("key => localStorage.getItem(key)", TEST_BOOK) == "{broken",
        "Invalid journal was overwritten",
    )


def check_outer_duet(page: Page) -> None:
    """Ride south to the Amber Shoals using only the ordinary controls."""
    keyboard = page.keyboard
    keyboard.press("r")
    keyboard.press("v")
    page.wait_for_function("moonCheck.state().riding")
    page.mouse.click(966, 49)
    page.wait_for_function("moonCheck.state().solar_phase >= .5")
    page.screenshot(path=OUTPUT / "moon-ride.png")
    keyboard.press("Escape")
    page.wait_for_selector("#play")
    paused = state(page)["solar_phase"]
    frames(page, 6)
    expect(state(page)["solar_phase"] == paused, "Sky moved while paused")
    page.click("#play")
    keyboard.press("n")
    page.wait_for_function("moonCheck.state().solar_phase < .02")
    expect(state(page)["riding"], "Dawn interrupted the ride")
    page.mouse.move(1020, 350)
    page.mouse.down()
    page.mouse.move(235, 350, steps=8)
    page.mouse.up()
    keyboard.down("Shift")
    try:
        keyboard.down("Space")
        page.wait_for_function("moonCheck.state().position[1] > 15")
        keyboard.up("Space")
        keyboard.down("w")
        page.wait_for_function("moonCheck.state().position[2] > 101.4", timeout=25000)
    finally:
        keyboard.up("Space")
        keyboard.up("w")
        keyboard.up("Shift")
    keyboard.press("v")
    keyboard.down("c")
    try:
        page.wait_for_function("moonCheck.state().position[1] < 3.65")
    finally:
        keyboard.up("c")
    frames(page, 24)
    expect(state(page)["choir"] == 2, "Missed the pair at the Amber Shoals")
    before = page.evaluate("moonCheck.audio().starts.slice(7)")
    keyboard.press("e")
    page.wait_for_function("moonCheck.state().duet_start > 0")
    page.wait_for_function(
        "moonCheck.state().tick - moonCheck.state().duet_start >= 84"
    )
    page.screenshot(path=OUTPUT / "amber-duet.png")
    page.wait_for_function("moonCheck.state().duet_start === 0")
    after = page.evaluate("moonCheck.audio().starts.slice(7)")
    notes = [b - a for a, b in zip(before, after, strict=True)]
    expect(notes == [2, 0, 2, 3, 1], f"Incomplete outer duet: {notes}")


def capture_scene(
    page: Page, name: str, route: int, tick: int, atlas: bool = False, hud: bool = False
) -> float:
    actual = page.evaluate("args => moonCheck.shot(...args)", [route, tick, atlas, hud])
    frames(page, 2)
    page.screenshot(path=OUTPUT / f"{name}.png")
    return compare_scene(name, actual, route, tick, atlas, hud)


def check_viewport(page: Page, width: int, height: int) -> FloatRect:
    page.wait_for_function(
        """([width, height]) => {
            const canvas = document.querySelector("#ocean");
            return canvas.width === width && canvas.height === height;
        }""",
        arg=[width, height],
    )
    box = page.locator("#ocean").bounding_box()
    view = page.viewport_size
    if not box or not view:
        raise RuntimeError("Missing canvas or viewport")
    scale = min(view["width"] / width, view["height"] / height)
    for axis, extent in (("x", width), ("y", height)):
        side = "width" if axis == "x" else "height"
        size = scale * extent
        expect(abs(box[side] - size) < 0.1, f"Stretched canvas {side}")
        expect(abs(box[axis] - (view[side] - size) / 2) < 0.1, "Off-centre canvas")
    return box


def check_portrait(browser: Browser, url: str) -> float:
    # A tiled Retina window should use its full height in play. A benchmark
    # with a prescribed 16:9 target must instead fit inside the window.
    page = browser.new_page(
        viewport={"width": 694, "height": 888}, device_scale_factor=2
    )
    page.goto(url)
    wait_for_game(page)
    check_viewport(page, 1388, 1776)
    error = capture_scene(page, "portrait", 1, 3220, hud=True)
    page.reload()
    wait_for_game(page)
    page.click("#play")
    page.evaluate("moonCheck.replay(1, 3220, 1920, 1080)")
    frames(page, 4)
    box = check_viewport(page, 1920, 1080)
    page.screenshot(path=OUTPUT / "portrait-benchmark.png")
    page.keyboard.press("Tab")
    frames(page, 3)
    page.mouse.click(
        box["x"] + box["width"] * 900 / 1280,
        box["y"] + box["height"] * 190 / 720,
    )
    expect(state(page)["pin"] == 1, "Atlas click ignored the canvas position")
    page.set_viewport_size({"width": 1294, "height": 481})
    frames(page, 4)
    check_viewport(page, 1920, 1080)
    page.close()
    return error


def check_streaming(browser: Browser, url: str) -> None:
    """Hold the mesh between verified blocks, then corrupt a later block."""
    page = browser.new_page(viewport={"width": 390, "height": 844})
    page.add_init_script("""{
        const fetchResource = window.fetch.bind(window);
        window.fetch = async (url, options) => {
            const response = await fetchResource(url, options);
            if (String(url).startsWith("assets/moon.wav.")) {
                window.musicArrived = true;
            }
            if (!String(url).startsWith("assets/lumi.")) {
                return response;
            }
            const data = new Uint8Array(await response.arrayBuffer());
            const boundary = 512 * 1024;
            return new Response(new ReadableStream({
                start(controller) {
                    window.sendMesh = () => controller.enqueue(data.subarray(0, boundary));
                    window.corruptMesh = () => {
                        data[boundary + 13] ^= 1;
                        controller.enqueue(data.subarray(boundary, boundary + 1024 * 1024));
                        controller.close();
                    };
                },
            }));
        };
    }""")
    page.goto(url)
    page.wait_for_function("window.sendMesh !== undefined && window.musicArrived")
    frames(page, 8)
    value = page.locator("#progress").evaluate("bar => bar.value")
    page.evaluate("window.sendMesh()")
    page.wait_for_function(
        "before => document.querySelector('#progress').value > before + 0.005",
        arg=value,
    )
    expect(page.is_hidden("#play"), "Game started with a partial mesh")
    expect("МиБ" in page.inner_text("#percent"), "Missing progress in bytes")
    page.screenshot(path=OUTPUT / "partial-download.png")
    page.evaluate("window.corruptMesh()")
    page.wait_for_selector("#problem")
    expect("lumi" in page.inner_text("#message"), "Missed a corrupt mesh block")
    page.close()


# Retire only the GPUDevice of a disposable test page. This exercises the
# browser's actual lost promise, without interrupting the shared GPU process.
DEVICE_PROBE = """
if (new URLSearchParams(location.search).has("verify")) {
    const request = GPUAdapter.prototype.requestDevice;
    const write = GPUQueue.prototype.writeBuffer;
    window.deviceCount = 0;
    GPUAdapter.prototype.requestDevice = async function(options) {
        const device = await request.call(this, options);
        window.deviceCount++;
        window.dropDevice = () => device.destroy();
        window.sceneUploads = {};
        return device;
    };
    GPUQueue.prototype.writeBuffer = function(buffer, offset, data, start = 0, count) {
        if (buffer.label === "Scene vertices" || buffer.label === "Scene indices") {
            const upload = window.sceneUploads[buffer.label] ??= {size: buffer.size, spans: []};
            const unit = data.BYTES_PER_ELEMENT ?? 1;
            const bytes = count === undefined ? data.byteLength - start * unit : count * unit;
            upload.spans.push([offset, bytes]);
        }
        return write.apply(this, arguments);
    };
}
"""


def check_mesh_uploads(page: Page) -> None:
    # A correct total byte count can conceal both a hole in a multi-block
    # model and an overwrite of the next instance when streams interleave.
    uploads = page.evaluate("window.sceneUploads")
    for label in ("Scene vertices", "Scene indices"):
        upload = uploads[label]
        cursor = 0
        for offset, size in sorted(upload["spans"]):
            expect(offset == cursor, f"{label}: expected byte {cursor}, got {offset}")
            cursor += size
        expect(cursor == upload["size"], f"Incomplete upload of {label}")


def check_recovery(page: Page) -> None:
    memory = page.evaluate("moonCheck.memory()")
    collision_requests = """() => performance.getEntriesByType("resource")
        .filter(entry => entry.name.includes("/assets/terrain.")).length"""
    collision_count = page.evaluate(collision_requests)
    before = page.evaluate("""() => {
        const state = moonCheck.state();
        dropDevice();
        return state;
    }""")
    wait_for_assets(page, restoring=True)
    page.wait_for_function("deviceCount === 2 && moonCheck.state().submitted > 0")
    check_mesh_uploads(page)
    after = state(page)
    for field in (
        "tick",
        "position",
        "phase",
        "leg",
        "replay",
        "pin",
        "pearls",
        "map_open",
        "lens",
        "stats",
    ):
        expect(after[field] == before[field], f"Device loss reset {field}")
    expect(
        page.evaluate("moonCheck.memory()") == memory, "Device loss grew Wasm memory"
    )
    expect(
        page.evaluate(collision_requests) == collision_count,
        "Restoring graphics downloaded collision data",
    )
    page.click("#play")
    if before["map_open"]:
        page.keyboard.press("Escape")
    page.wait_for_function(
        "tick => moonCheck.state().tick > tick && moonCheck.audio().state === 'running'",
        arg=before["tick"],
    )


def check_device_loss(browser: Browser, url: str) -> None:
    page = browser.new_page(
        viewport={"width": WIDTH, "height": HEIGHT}, service_workers="block"
    )
    page.add_init_script(DEVICE_PROBE)
    # A missing adapter on the first attempt should be retried without
    # relying on optional timestamp queries or power preferences.
    page.add_init_script("""const request = GPU.prototype.requestAdapter;
        window.attempts = 0;
        GPU.prototype.requestAdapter = function(options) {
            if (++attempts === 1) {
                return Promise.resolve(null);
            }
            return request.call(this, options);
        };""")
    page.goto(url)
    wait_for_game(page)
    expect(page.evaluate("attempts === 2"), "Missing adapter was not retried")
    page.click("#tours")
    page.click('[data-route="trench"]')
    page.keyboard.press("F4")
    page.wait_for_function("moonCheck.state().tick > 90 && moonCheck.state().stats")
    # Simulate a slow restore while the game is stopped. An immediate second
    # loss must still trigger the manual retry, even after a long download.
    page.evaluate("""() => {
        const now = performance.now.bind(performance);
        performance.now = () => now() + (window.deviceCount >= 2 ? 31000 : 0);
    }""")
    check_recovery(page)
    page.wait_for_function("moonCheck.state().gpu_samples > 0 || !moonCheck.timestamps")
    page.keyboard.press("l")
    page.wait_for_function("moonCheck.state().lens.phase === 'Asking'")
    lens = state(page)["lens"]
    wrong = (lens["choices"].index(lens["animal"]) + 1) % 3
    page.keyboard.press(str(wrong + 1))
    page.wait_for_function("i => moonCheck.state().lens.missed[i]", arg=wrong)
    # Lose the device between mapAsync resolving and the next animation
    # frame reading the range. A random drop rarely hits that interval.
    page.evaluate("""() => {
        if (!moonCheck.timestamps) {
            dropDevice();
            return;
        }
        const map = GPUBuffer.prototype.mapAsync;
        GPUBuffer.prototype.mapAsync = function(...args) {
            const ready = map.apply(this, args);
            if (this.label === "Timestamp readback") {
                GPUBuffer.prototype.mapAsync = map;
                ready.then(() => dropDevice());
            }
            return ready;
        };
    }""")
    page.wait_for_function(
        "deviceCount > 2 || !document.querySelector('#problem').hidden"
    )
    expect(page.evaluate("deviceCount === 2"), "Repeated loss caused an automatic loop")
    expect("Восстановить" in page.inner_text("#retry"), "Missing manual recovery")
    tick = state(page)["tick"]
    page.route(
        "**/assets/geometry.*",
        lambda route: route.fulfill(status=200, body=b"Corrupt geometry"),
        times=1,
    )
    page.click("#retry")
    page.wait_for_selector("#problem")
    error = page.inner_text("#message")
    expect("geometry" in error, f"Missed a failed restore upload: {error}")
    page.click("#retry")
    wait_for_assets(page, restoring=True)
    expect(page.evaluate("deviceCount === 4"), "Manual recovery failed")
    expect(state(page)["tick"] == tick, "Manual recovery changed the game")
    recovered = state(page)["lens"]
    expect(
        recovered["choices"] == lens["choices"] and recovered["missed"][wrong],
        "Manual recovery lost the question or the hint",
    )
    page.click("#play")
    page.keyboard.press("Escape")
    page.wait_for_function("tick => moonCheck.state().tick > tick", arg=tick)
    page.wait_for_function("moonCheck.state().gpu_samples > 0 || !moonCheck.timestamps")
    page.close()


def check_failure_modes(browser: Browser, url: str) -> None:
    page = browser.new_page()
    page.add_init_script("Object.defineProperty(navigator, 'gpu', {value: undefined})")
    page.goto(url)
    page.wait_for_selector("#problem")
    expect(
        "не предоставляет WebGPU" in page.inner_text("#message"),
        "Missing WebGPU was not explained",
    )
    page.close()

    page = browser.new_page()
    page.add_init_script("GPU.prototype.requestAdapter = async () => null")
    page.goto(url)
    page.wait_for_selector("#problem")
    expect(
        "адаптер" in page.inner_text("#message"), "Missing adapter was not explained"
    )
    page.close()

    page = browser.new_page()
    page.route(
        "**/assets/geometry.*",
        lambda route: route.fulfill(status=200, body=b"Corrupt geometry"),
        times=1,
    )
    page.goto(url)
    page.wait_for_selector("#problem")
    expect(
        "geometry" in page.inner_text("#message"), "Corrupt assets were not identified"
    )
    page.click("#retry")
    wait_for_game(page)
    page.close()

    page = browser.new_page()
    page.route(
        "**/assets/moon.wav.*",
        lambda route: route.fulfill(status=200, body=b"Corrupt music"),
    )
    page.goto(url)
    wait_for_game(page)
    expect(page.is_hidden("#sound"), "Audio controls remained after a failed decode")
    page.click("#play")
    page.wait_for_function("moonCheck.state().tick >= 5")
    expect(page.is_hidden("#problem"), "A missing recording blocked the game")
    page.close()

    # Timestamp counters and persistent storage are both optional.
    page = browser.new_page(viewport={"width": WIDTH, "height": HEIGHT})
    page.add_init_script(
        """Object.defineProperty(window, 'localStorage', {
            get() {
                throw new Error('Storage disabled');
            },
        });
        const requestDevice = GPUAdapter.prototype.requestDevice;
        GPUAdapter.prototype.requestDevice = function() {
            return requestDevice.call(this, { requiredFeatures: [] });
        };"""
    )
    page.goto(url)
    wait_for_game(page)
    expect(not state(page)["writable"], "Blocked storage reported as writable")
    expect(not page.evaluate("moonCheck.timestamps"), "Unexpected GPU timestamps")
    page.keyboard.press("Enter")
    page.keyboard.press("F4")
    frames(page, 75)
    data = state(page)
    expect(data["gpu_samples"] == 0 and data["intervals"] > 0, "F4 fallback failed")
    expect(page.is_hidden("#problem"), page.inner_text("#message"))
    page.close()


def check_game(
    browser: Browser, url: str, profile: bool, power: bool
) -> dict[str, Any]:
    if profile:
        page = browser.new_page(no_viewport=True)
    else:
        page = browser.new_page(viewport={"width": WIDTH, "height": HEIGHT})
        page.add_init_script(DEVICE_PROBE)
    page.set_default_timeout(12000)
    errors: list[str] = []
    page.on("pageerror", lambda exc: errors.append(str(exc)))
    page.on(
        "console", lambda msg: errors.append(msg.text) if msg.type == "error" else None
    )
    page.goto(url)
    wait_for_game(page)
    memory = page.evaluate("moonCheck.memory()")
    startup = page.evaluate("moonCheck.readyMs")
    initial = state(page)
    expect(not initial["mobile"] and initial["samples"] == 4, "Wrong desktop preset")
    print(f"Chromium {browser.version}, Wasm {memory / 2**20:.2f} MiB")
    if profile:
        page.click("#play")
        results = profile_routes(
            lambda opts: page.evaluate(SAMPLE, opts),
            f"Chromium {browser.version}",
            power,
        )
        measurements: dict[str, Any] = {"runs": results, "ready_ms": startup}
        if power:
            page.keyboard.press("Tab")
            frames(page, 3)
            measurements["atlas"] = atlas_power(lambda: state(page))
        expect(not errors, "\n".join(errors))
        page.close()
        return measurements
    check_mesh_uploads(page)
    check_controls(page)
    check_browser_menus(page)
    check_demos(page)
    stats = check_panel(page)
    check_second_story(page)
    check_journal(page)
    check_city(page)
    check_bedtime(page)
    check_read_only(page)
    check_outer_duet(page)
    scenes = {
        "shell": capture_scene(page, "shell", 0, 117, hud=True),
        "mermaids": capture_scene(page, "mermaids", 0, 355, hud=True),
        "whale": capture_scene(page, "whale", 0, 600),
        "home": capture_scene(page, "home", 0, 3900),
        "midnight": capture_scene(page, "midnight", 0, 7200),
        "trench": capture_scene(page, "trench", 1, 2750),
        "deep-home": capture_scene(page, "deep-home", 1, 5450),
        "passage": capture_scene(page, "passage", 2, 2480),
        "manta": capture_scene(page, "manta", 2, 5150),
        "gifts": capture_scene(page, "gifts", 2, 5400, atlas=True, hud=True),
    }
    expect(
        memory == page.evaluate("moonCheck.memory()"), "Wasm memory grew during play"
    )
    expect(not errors, "\n".join(errors))
    report = {
        "browser": browser.version,
        "ready_ms": startup,
        "memory": memory,
        "stats": stats,
        "errors": scenes,
    }
    page.close()
    scenes["portrait"] = check_portrait(browser, url)
    check_failure_modes(browser, url)
    check_device_loss(browser, url)
    if url.startswith("http://127.0.0.1:"):
        check_streaming(browser, url)
    return report


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--dev", action="store_true", help="Test the local development Wasm"
    )
    parser.add_argument("--window", action="store_true", help="Show the test browser")
    parser.add_argument(
        "--url", help="Check a published game against the local renderer"
    )
    parser.add_argument(
        "--browser", choices=("chromium", "firefox", "all"), default="all"
    )
    parser.add_argument(
        "--profile",
        action="store_true",
        help="Measure the visible game on three routes",
    )
    parser.add_argument(
        "--power",
        action="store_true",
        help="Include macmon GPU power and idle atlas measurements",
    )
    args = parser.parse_args()
    if args.power and not shutil.which("macmon"):
        parser.error("--power needs macmon on Apple Silicon")
    profile = args.profile or args.power
    OUTPUT.mkdir(parents=True, exist_ok=True)
    report = {}
    root = Path("build/web" if args.dev else "build/web-release")
    site = nullcontext(args.url + "?verify") if args.url else temporary_site(root)
    with site as url:
        if args.browser in {"chromium", "all"}:
            with sync_playwright() as pw:
                browser = pw.chromium.launch(
                    executable_path=browser_binary(pw),
                    args=["--mute-audio"],
                    headless=not (args.window or profile),
                )
                try:
                    report["chromium"] = check_game(browser, url, profile, args.power)
                finally:
                    browser.close()
        if args.browser in {"firefox", "all"}:
            report["firefox"] = check_firefox(url, profile, args.power)
    output = OUTPUT / ("profile.json" if profile else "report.json")
    if args.power:
        output = OUTPUT / "power.json"
    output.write_text(json.dumps(report, indent=2) + "\n")
    print(f"WebGPU checks passed. Report in {output}.")


if __name__ == "__main__":
    main()
