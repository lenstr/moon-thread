#!/usr/bin/env -S uv run --script
# /// script
# requires-python = ">=3.15"
# dependencies = ["pillow==12.2.0", "playwright==1.66.1", "selenium==4.55.0"]
# ///
"""Exercise Chromium touch input and responsive layouts on the real WebGPU device."""

import argparse
import json
import math
from contextlib import nullcontext
from pathlib import Path
from tempfile import TemporaryDirectory
from typing import Any

from playwright.sync_api import Page, sync_playwright
from verify_web import browser_binary, frames, state, temporary_site, wait_for_game
from web_checks import PLAYER_BOOK, TEST_BOOK, expect

OUTPUT = Path("build/mobile-checks")
Point = tuple[float, float]


def snapshot(page: Page, name: str) -> None:
    page.screenshot(path=OUTPUT / f"{name}.png", scale="css")


def center(page: Page, selector: str) -> Point:
    box = page.locator(selector).bounding_box()
    if not box:
        raise RuntimeError(f"No control {selector}")
    return box["x"] + box["width"] / 2, box["y"] + box["height"] / 2


def check_bounds(page: Page, selector: str) -> None:
    errors = page.locator(selector).evaluate_all(
        """items => {
            const issues = [];
            const visible = items.filter(item => item.getClientRects().length);
            for (const [index, item] of visible.entries()) {
                const b = item.getBoundingClientRect();
                const name = item.id || item.textContent.trim();
                if (b.left < -1 || b.right > innerWidth + 1 ||
                    b.top < -1 || b.bottom > innerHeight + 1) {
                    issues.push(name + " is off screen");
                }
                if (b.width < 44 || b.height < 44) {
                    issues.push(name + " is too small");
                }
                for (const other of visible.slice(index + 1)) {
                    const o = other.getBoundingClientRect();
                    if (Math.min(o.right, b.right) - Math.max(o.left, b.left) > 1 &&
                        Math.min(o.bottom, b.bottom) - Math.max(o.top, b.top) > 1) {
                        issues.push(name + " overlaps " + other.id);
                    }
                }
            }
            return issues;
        }"""
    )
    expect(not errors, str(errors))


def resize(page: Page, w: int, h: int) -> None:
    page.set_viewport_size({"width": w, "height": h})
    page.wait_for_function(
        """([w, h]) => {
            const ocean = document.querySelector("#ocean");
            return innerWidth === w && innerHeight === h &&
                Math.abs(ocean.width - ocean.height * w / h) < 2;
        }""",
        arg=[w, h],
    )
    frames(page, 4)
    pixels = page.evaluate("ocean.width * ocean.height")
    expect(pixels <= 1536 * 1024 + 2048, "Unexpected mobile framebuffer allocation")


def check_quality(page: Page) -> None:
    initial = state(page)
    expect(initial["mobile"] and initial["samples"] == 1, "Missing phone preset")
    for w, h in ((320, 568), (568, 320), (390, 844)):
        resize(page, w, h)
        page.tap("#graphics")
        check_bounds(page, "#quality button")
        snapshot(page, f"graphics-{w}")
        page.tap("#quality [data-close]")

    page.tap("#graphics")
    page.tap('[data-quality="quality"]')
    page.wait_for_function("moonCheck.state().samples === 4")
    expect(not state(page)["mobile"], "Full preset kept the light shader")
    page.reload()
    wait_for_game(page)
    expect(state(page)["samples"] == 4, "Quality was lost on reload")
    expect(
        page.evaluate("!localStorage.getItem('moon-thread:graphics')"),
        "Changed the real graphics preference",
    )
    before_downloads = page.evaluate("performance.getEntriesByType('resource').length")
    page.evaluate("""() => {
        window.releasedTargets = [];
        const destroy = GPUTexture.prototype.destroy;
        GPUTexture.prototype.destroy = function() {
            releasedTargets.push(this.label);
            return destroy.call(this);
        };
    }""")
    page.tap("#play")
    ticks(page, 8)
    page.keyboard.press("Escape")
    before = state(page)
    for mode in ("battery", "quality", "smooth", "auto"):
        page.tap("#graphics")
        page.tap(f'[data-quality="{mode}"]')
        frames(page, 3)
        after = state(page)
        expected = 1 if mode in {"auto", "quality"} else 0.75
        expect(
            abs(after["width"] - before["width"] * expected) <= 1,
            f"Wrong resolution for {mode}",
        )
        expect(after["mobile"] == (mode != "quality"), f"Wrong shader for {mode}")
        for field in ("tick", "phase", "position", "pin", "pearls"):
            expect(after[field] == before[field], f"{mode} changed {field}")
    expect(
        page.evaluate("""() => releasedTargets.includes("MSAA color") &&
            releasedTargets.includes("Scene HDR") && releasedTargets.includes("Sun shadow")"""),
        "Superseded frame targets were left for garbage collection",
    )
    expect(
        page.evaluate(
            """start => performance.getEntriesByType("resource").slice(start)
                .every(entry => !entry.name.includes("/assets/"))""",
            before_downloads,
        ),
        "Changing quality reloaded the mesh",
    )
    page.reload()
    wait_for_game(page)


def check_cadence(page: Page) -> None:
    result = page.evaluate("""async () => {
        const { Graphics } = await import("./quality.js");
        const g = new Graphics(true);
        const rates = [];
        for (const mode of ["auto", "battery", "quality"]) {
            for (const hz of [60, 90, 120]) {
                g.select(mode);
                let submitted = 0;
                for (let i = 0; i < hz * 2; i++) {
                    if (g.due(i * 1000 / hz)) {
                        submitted++;
                    }
                }
                rates.push(submitted);
            }
        }
        g.select("auto");
        g.adapt(1500);
        const densities = [g.density];
        for (let i = 0; i < 120; i++) {
            g.adapt(25);
        }
        densities.push(g.density);
        for (let i = 0; i < 600; i++) {
            g.adapt(16.7);
        }
        densities.push(g.density);
        for (let i = 0; i < 600; i++) {
            g.adapt(16.7);
        }
        densities.push(g.density);
        return { rates, densities };
    }""")
    expect(result["rates"] == [120, 120, 120, 60, 60, 60, 120, 180, 240], str(result))
    expect(result["densities"] == [2, 1.75, 1.75, 2], str(result))


def check_layouts(page: Page) -> None:
    initial = state(page)
    expect(
        initial["mobile"] and initial["samples"] == 1, "Expected mobile WebGPU settings"
    )
    for w, h in [
        (320, 568),
        (568, 320),
        (390, 844),
        (844, 390),
        (768, 1024),
        (1024, 768),
    ]:
        resize(page, w, h)
        snapshot(page, f"title-{w}")
        check_bounds(page, "#menu button")
    resize(page, 390, 844)
    page.tap("#help")
    expect(page.is_visible("#touch-guide"), "Expected the touch guide")
    snapshot(page, "touch-guide")
    page.tap('[data-guide="keyboard"]')
    expect(page.is_visible("#keyboard-guide"), "Could not switch to keyboard help")
    page.tap('[data-guide="touch"]')
    page.tap("#close")
    page.tap("#play")
    page.wait_for_function(
        "moonCheck.state().tick >= 80 && moonCheck.audio().state === 'running'"
    )
    page.wait_for_selector("#touch")
    expect(state(page)["met"] == 1, "No animal was recorded on a tall screen")
    check_bounds(page, "#touch button, #stick")
    snapshot(page, "first-dive")
    # Tap the stingray itself, rotate during its story and dismiss with
    # the close button. Unheard animals still tell their story by text offline.
    page.touchscreen.tap(344, 466)
    page.wait_for_function("moonCheck.state().speaker === 2")
    if page.evaluate("navigator.onLine"):
        page.wait_for_function("moonCheck.audio().narrator === 2")
    else:
        page.wait_for_function("moonCheck.audio().unavailable")
    snapshot(page, "story-portrait")
    resize(page, 568, 320)
    snapshot(page, "story-landscape")
    resize(page, 480, 320)
    snapshot(page, "story-landscape-small")
    resize(page, 320, 568)
    snapshot(page, "story-small")
    expect(state(page)["speaker"] == 2, "Rotation interrupted the ray")
    page.touchscreen.tap(284, 90)
    page.wait_for_function("moonCheck.state().speaker === 0")
    resize(page, 390, 844)


class Fingers:
    """Use native touch events, including cancellation of an entire gesture."""

    def __init__(self, page: Page) -> None:
        self.cdp = page.context.new_cdp_session(page)

    def send(self, kind: str, *points: Point) -> None:
        self.cdp.send(
            "Input.dispatchTouchEvent",
            {
                "type": "touch" + kind,
                "touchPoints": [
                    {"x": x, "y": y, "id": i + 1, "force": 0.6}
                    for i, (x, y) in enumerate(points)
                ],
            },
        )


def ticks(page: Page, amount: int) -> None:
    page.wait_for_function(
        "target => moonCheck.state().tick >= target",
        arg=state(page)["tick"] + amount,
    )


def check_lens(page: Page) -> None:
    """Touch events must hit the same named answers even after rotating."""
    x, y = center(page, "#lens")
    rise_x, rise_y = center(page, "#rise")
    expect(abs(x - rise_x) < 1 and 44 < rise_y - y < 85, "Lens moved away from arrows")
    page.tap("#lens")
    page.wait_for_selector("#touch", state="hidden")
    page.wait_for_function("moonCheck.state().lens.phase === 'Asking'")
    frozen = state(page)
    lens = frozen["lens"]
    answer = lens["choices"].index(lens["animal"])
    wrong = (answer + 1) % 3
    snapshot(page, "lens-portrait")
    page.touchscreen.tap(195, 634 + wrong * 75)
    page.wait_for_function("i => moonCheck.state().lens.missed[i]", arg=wrong)
    resize(page, 844, 390)
    snapshot(page, "lens-hint")
    after = state(page)
    expect(after["tick"] == frozen["tick"], "Dive advanced during the quiz")
    expect(after["lens"]["choices"] == lens["choices"], "Rotation replaced the cards")
    page.touchscreen.tap(186 + answer * 236, 335)
    page.wait_for_function("moonCheck.state().lens.phase === 'Leaving'")
    snapshot(page, "lens-farewell")
    page.wait_for_selector("#touch")
    expect(state(page)["lens"]["solved"] == 1, "The animal stayed after a correct tap")
    check_bounds(page, "#touch button, #stick")
    page.tap("#lens")
    page.wait_for_function("moonCheck.state().lens.phase === 'Asking'")
    resize(page, 320, 568)
    snapshot(page, "lens-small")
    page.touchscreen.tap(288, 32)
    page.wait_for_selector("#touch")
    expect(state(page)["lens"]["solved"] == 1, "Closing counted as a correct answer")
    check_bounds(page, "#touch button, #stick")
    resize(page, 390, 844)


def check_gestures(page: Page) -> None:
    fingers = Fingers(page)
    page.touchscreen.tap(194, 86)
    page.wait_for_function("moonCheck.state().phase === 'Swim'")
    page.wait_for_function("moonCheck.audio().rms > 0.0001")
    ticks(page, 25)
    snapshot(page, "call-mermaids")
    page.touchscreen.tap(194, 86)
    page.wait_for_function("moonCheck.audio().starts[7] === 1")
    ticks(page, 112)
    snapshot(page, "duet")
    page.wait_for_function("moonCheck.audio().starts[7] === 2")
    expect(state(page)["lights"] == 0, "A duet changed lighthouse progress")
    check_lens(page)
    x, y = center(page, "#stick")
    up = center(page, "#rise")
    stick = x, y - 53
    before = state(page)
    fingers.send("Start", (x, y))
    fingers.send("Move", stick)
    fingers.send("Start", stick, up)
    fingers.send("Start", stick, up, (136, 291))
    fingers.send("Move", stick, up, (197, 308))
    ticks(page, 20)
    snapshot(page, "three-fingers")
    moving = state(page)
    expect(moving["position"][2] < before["position"][2] - 0.5, "No forward movement")
    expect(moving["position"][1] > before["position"][1] + 0.5, "No ascent")
    expect(moving["yaw"] < -0.3, "Simultaneous camera drag failed")
    expect(page.is_visible("#stick.fast"), "Did not accelerate at the edge")
    fingers.send("Cancel")
    ticks(page, 52)
    rest = state(page)
    ticks(page, 10)
    drift = math.dist(rest["position"], state(page)["position"])
    expect(drift < 0.02 and not page.is_visible("#stick.fast"), f"Stick drift {drift}")
    fingers.send("Start", center(page, "#dive"))
    ticks(page, 28)
    fingers.send("End")
    expect(state(page)["position"][1] < rest["position"][1] - 1, "Could not dive")
    # Start on open water above the butterflyfish. Its moving Listen
    # button can take the first pointer before the pinch begins.
    fingers.send("Start", (160, 184), (220, 184))
    fingers.send("Move", (128, 184), (256, 184))
    fingers.send("End")
    ticks(page, 4)
    expect(state(page)["zoom"] < rest["zoom"] - 0.5, "Pinch did not zoom")
    page.tap("#cast")
    ticks(page, 4)
    expect(state(page)["sonar"] > 0, "Magic did not send a pulse")
    page.tap("#dash")
    page.wait_for_function("moonCheck.state().dash > 0")
    ticks(page, 35)
    snapshot(page, "swim")


def check_field_guide(page: Page) -> None:
    tap = page.touchscreen.tap
    tap(32, 32)
    page.wait_for_selector("#ocean.atlas")
    tap(102, 38)
    page.wait_for_function("moonCheck.state().guide.open")
    frames(page, 3)
    for cursor in (5, 10):
        tap(352, 185)
        page.wait_for_function("n => moonCheck.state().guide.cursor === n", arg=cursor)
        frames(page, 3)
    snapshot(page, "guide-portrait")
    resize(page, 844, 390)
    snapshot(page, "guide-landscape")
    tap(412, 218)
    page.wait_for_function("!moonCheck.state().map_open")
    target = state(page)
    expect(target["guide"]["tracked"] == "Puffer", "Tap selected the wrong animal")
    expect(target["pin"] == 9, "Did not set the animal route")
    ticks(page, 14)
    expect(state(page)["goal"] != target["goal"], "Target stopped swimming")
    tap(32, 32)
    page.wait_for_selector("#ocean.atlas")
    tap(755, 38)
    page.wait_for_function("moonCheck.state().pin === 0")
    resize(page, 390, 844)


def check_atlas(page: Page) -> None:
    tap = page.touchscreen.tap
    tap(32, 32)
    page.wait_for_function("moonCheck.state().map_open")
    page.wait_for_selector("#touch", state="hidden")
    frames(page, 4)
    snapshot(page, "atlas")
    idle = state(page)
    frames(page, 12)
    expect(idle == state(page), "Mobile atlas kept drawing frames")
    tap(352, 546)
    frames(page, 3)
    expect(state(page)["selection"] == 1, "Could not cycle the compact map")
    tap(195, 650)
    frames(page, 3)
    expect(not state(page)["map_open"] and state(page)["pin"] == 1, "No course")
    tap(32, 32)
    frames(page, 4)
    resize(page, 320, 568)
    snapshot(page, "atlas-320")
    resize(page, 568, 320)
    snapshot(page, "atlas-568")
    resize(page, 844, 390)
    expect(state(page)["map_open"], "Rotation closed the atlas")
    snapshot(page, "atlas-wide")
    tap(755, 38)
    frames(page, 4)
    expect(
        not state(page)["map_open"] and state(page)["pin"] == 0, "Could not remove pin"
    )
    tap(32, 32)
    frames(page, 4)
    tap(170, 140)
    frames(page, 4)
    expect(state(page)["pin"] == 8, "No custom waypoint on a touch screen")
    snapshot(page, "course")


def check_mobile_menus(page: Page) -> None:
    page.touchscreen.tap(812, 32)
    page.wait_for_selector("#play")
    check_bounds(page, "#menu button")
    page.wait_for_function("moonCheck.audio().state === 'suspended'")
    snapshot(page, "pause-wide")
    resize(page, 320, 568)
    check_bounds(page, "#menu button")
    snapshot(page, "pause-320")
    page.tap("#hints")
    page.tap("#play")
    page.wait_for_selector("#pause-touch")
    page.tap("#pause-touch")
    page.tap("#hints")
    page.tap("#tours")
    page.tap('[data-route="wander"]')
    page.wait_for_selector("#leave-tour")
    check_bounds(page, "#stick, #touch button")
    page.wait_for_function("moonCheck.state().wander && moonCheck.state().tick > 100")
    snapshot(page, "wander-320")
    page.tap("#leave-tour")
    ticks(page, 5)
    expect(not state(page)["replay"] and state(page)["pin"] == 8, "Lost manual dive")


def check_city_touch(page: Page) -> None:
    page.evaluate("key => localStorage.removeItem(key)", TEST_BOOK)
    resize(page, 390, 844)
    page.reload()
    wait_for_game(page)
    page.tap("#play")
    page.wait_for_selector("#stick")
    page.touchscreen.tap(32, 32)
    page.wait_for_function("moonCheck.state().map_open")
    frames(page, 3)
    snapshot(page, "city-map")
    page.touchscreen.tap(195, 650)
    page.wait_for_function("moonCheck.state().pin === 10")
    page.wait_for_selector("#stick")
    x, y = center(page, "#stick")
    finger = Fingers(page)
    finger.send("Start", (x, y))
    finger.send("Move", (x - 54, y))
    page.wait_for_function("moonCheck.state().position[0] < -15.6")
    finger.send("End")
    ticks(page, 22)
    page.tap("#cast")
    page.wait_for_function("moonCheck.state().lanterns === 1")
    page.reload()
    wait_for_game(page)
    expect(state(page)["lanterns"] == 1, "The first street went dark")
    resize(page, 320, 568)


def check_bedtime_touch(page: Page) -> None:
    resize(page, 390, 844)
    page.tap("#play")
    page.wait_for_selector("#stick")
    tap = page.touchscreen.tap
    tap(32, 32)
    page.wait_for_function("moonCheck.state().map_open")
    frames(page, 3)
    tap(37, 546)
    frames(page, 3)
    snapshot(page, "bedroom-atlas")
    tap(195, 650)
    page.wait_for_function("moonCheck.state().pin === 11")
    page.wait_for_selector("#stick")
    x, y = center(page, "#stick")
    finger = Fingers(page)
    for dx, dy, axis, stop in ((-54, 0, 0, -14.5), (0, -54, 2, -7.34)):
        finger.send("Start", (x, y))
        finger.send("Move", (x + dx, y + dy))
        page.wait_for_function(
            "([i,x]) => moonCheck.state().position[i] < x", arg=[axis, stop]
        )
        finger.send("End")
        ticks(page, 22)
    snapshot(page, "bedroom")
    page.tap("#cast")
    page.wait_for_function(
        "moonCheck.state().resting && moonCheck.state().solar_phase >= .5"
    )
    page.wait_for_selector("#touch", state="hidden")
    snapshot(page, "asleep")
    asleep = state(page)["tick"]
    tap(195, 86)
    page.wait_for_function("!moonCheck.state().resting")
    page.wait_for_selector("#stick")
    expect(state(page)["tick"] - asleep < 246, "Sunrise tap did not shorten sleep")
    expect(state(page)["solar_phase"] >= 0.8, "Missing sunrise")
    snapshot(page, "morning")
    resize(page, 320, 568)


def check_first_ride(page: Page) -> None:
    page.evaluate("key => localStorage.removeItem(key)", TEST_BOOK)
    page.reload()
    wait_for_game(page)
    page.tap("#play")
    page.wait_for_selector("#ride")
    expect(not state(page)["manta"], "Fresh dive already knows the manta")
    page.tap("#ride")
    page.wait_for_function(
        "moonCheck.state().riding && moonCheck.state().phase === 'Swim'"
    )
    ticks(page, 85)
    expect(state(page)["animal"] != "Скат", "The companion badge covers the rider")
    # On a narrow phone the moon has its own slot between pearls and depth.
    page.touchscreen.tap(169, 32)
    page.wait_for_function("moonCheck.state().solar_phase >= .5")
    expect(state(page)["riding"], "Night interrupted the ride")
    snapshot(page, "night-320")
    resize(page, 390, 844)
    page.touchscreen.tap(209, 32)
    page.wait_for_function("moonCheck.state().solar_phase < .02")
    expect(state(page)["riding"], "Sunrise interrupted the ride")
    for w, h in ((390, 844), (320, 568), (568, 320), (640, 280), (844, 390)):
        resize(page, w, h)
        check_bounds(page, "#stick, #touch button")
        x, y = center(page, "#ride")
        lens_x, lens_y = center(page, "#lens")
        expect(
            x > w / 2 and math.hypot(x - lens_x, y - lens_y) < 90,
            "Manta left the arrows",
        )
        expect(
            page.get_attribute("#ride", "aria-pressed") == "true", "No riding indicator"
        )
        snapshot(page, f"first-ride-{w}")
    page.tap("#lens")
    page.wait_for_selector("#ride", state="hidden")
    page.keyboard.press("Escape")
    page.tap("#ride")
    page.wait_for_function("!moonCheck.state().riding")
    page.tap("#ride")
    page.wait_for_function("moonCheck.state().riding")
    page.reload()
    wait_for_game(page)
    expect(state(page)["manta"] and not state(page)["riding"], "Incorrect saved ride")
    resize(page, 320, 568)


def check_unlocks(page: Page) -> None:
    # The disposable check journal provides earned skills without requiring
    # someone to swim the entire outer world for every orientation.
    earned = {"manta_bond": True, "dyes": [True, False, False, False]}
    page.evaluate(
        "([key,value]) => localStorage.setItem(key, value)",
        [TEST_BOOK, json.dumps(earned)],
    )
    page.reload()
    wait_for_game(page)
    page.tap("#play")
    page.wait_for_selector("#ride")
    page.tap("#ride")
    page.wait_for_function("moonCheck.state().riding")
    page.tap("#yarn")
    page.wait_for_function("moonCheck.state().color === 1")
    check_bounds(page, "#stick, #touch button")
    snapshot(page, "skills")
    resize(page, 667, 375)
    check_bounds(page, "#stick, #touch button")
    snapshot(page, "skills-wide")
    page.tap("#ride")
    page.wait_for_function("!moonCheck.state().riding")
    page.reload()
    wait_for_game(page)
    expect(state(page)["color"] == 1 and state(page)["manta"], "Lost unlocked skills")


def check_insets(page: Page) -> None:
    resize(page, 844, 390)
    page.add_style_tag(content=":root { --left: 52px; --right: 52px; --bottom: 21px; }")
    page.evaluate("dispatchEvent(new Event('resize'))")
    frames(page, 4)
    check_bounds(page, "#menu button")
    snapshot(page, "title-insets")
    page.tap("#play")
    page.wait_for_selector("#touch")
    check_bounds(page, "#stick, #touch button")
    snapshot(page, "skills-insets")
    page.touchscreen.tap(84, 32)
    page.wait_for_function("moonCheck.state().map_open")
    frames(page, 3)
    snapshot(page, "atlas-insets")
    page.touchscreen.tap(754, 38)
    page.wait_for_function("!moonCheck.state().map_open")
    page.wait_for_selector("#stick")
    finger = Fingers(page)
    x, y = center(page, "#stick")
    finger.send("Start", (x, y))
    finger.send("Move", (x, y - 51))
    page.wait_for_selector("#stick.fast")
    resize(page, 390, 844)
    expect(
        not page.is_visible("#stick.fast"), "Pointer retained after orientation change"
    )
    finger.send("Cancel")
    page.add_style_tag(
        content=":root { --left: 0px; --right: 0px; --bottom: 34px; --top: 47px; }"
    )
    page.evaluate("dispatchEvent(new Event('resize'))")
    frames(page, 4)
    snapshot(page, "portrait-insets")
    page.touchscreen.tap(358, 79)
    page.wait_for_selector("#play")


def prepare_offline_play(page: Page) -> str | None:
    release = page.locator('meta[name="moon-release"]')
    if not release.count():
        return None

    # Reloading before the worker takes control can start another full
    # download. Exercise all four reloads from the installed cache.
    version = release.get_attribute("content")
    expect(bool(version), "Empty release identifier")
    page.wait_for_function("navigator.serviceWorker.controller !== null", timeout=90000)
    page.context.set_offline(True)
    print(f"Checking touch controls offline on {version}", flush=True)
    return version


def run(url: str) -> None:
    with TemporaryDirectory() as profile, sync_playwright() as pw:
        context = pw.chromium.launch_persistent_context(
            profile,
            executable_path=browser_binary(pw),
            args=["--mute-audio"],
            headless=True,
            viewport={"width": 390, "height": 844},
            has_touch=True,
            is_mobile=True,
            device_scale_factor=3,
        )
        page = context.pages[0]
        page.set_default_timeout(10000)
        errors: list[str] = []
        page.on("pageerror", lambda exc: errors.append(str(exc)))
        page.on(
            "console",
            lambda msg: errors.append(msg.text) if msg.type == "error" else None,
        )
        try:
            page.goto(url, timeout=60000)
            wait_for_game(page)
            startup = page.evaluate("moonCheck.readyMs")
            memory = page.evaluate("moonCheck.memory()")
            offline_release = prepare_offline_play(page)
            check_cadence(page)
            check_quality(page)
            check_layouts(page)
            check_gestures(page)
            check_field_guide(page)
            check_atlas(page)
            check_mobile_menus(page)
            check_city_touch(page)
            check_bedtime_touch(page)
            check_first_ride(page)
            check_unlocks(page)
            check_insets(page)
            if offline_release:
                release = page.locator('meta[name="moon-release"]')
                expect(
                    release.get_attribute("content") == offline_release,
                    "Offline reload opened a different release",
                )
            expect(page.evaluate("moonCheck.memory()") == memory, "Wasm heap grew")
            expect(
                page.evaluate("key => !localStorage.getItem(key)", PLAYER_BOOK),
                "Player book modified",
            )
            expect(not errors, str(errors))
            browser = context.browser
            assert browser is not None
            summary: dict[str, Any] = {
                "browser": browser.version,
                "ready_ms": startup,
                "reload_ms": page.evaluate("moonCheck.readyMs"),
                "offline_release": offline_release,
                "memory": memory,
                "dpr": page.evaluate("devicePixelRatio"),
            }
            print("Touch checks passed", json.dumps(summary), flush=True)
            (OUTPUT / "report.json").write_text(json.dumps(summary, indent=2) + "\n")
        except Exception:
            snapshot(page, "failure")
            print(errors)
            raise
        finally:
            context.close()


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--url", help="Check a published game in a disposable browser profile"
    )
    args = parser.parse_args()
    OUTPUT.mkdir(parents=True, exist_ok=True)
    site = nullcontext(args.url + "?verify") if args.url else temporary_site()
    with site as url:
        run(url)


if __name__ == "__main__":
    main()
