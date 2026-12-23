#!/usr/bin/env -S uv run --script
# /// script
# requires-python = ">=3.15"
# dependencies = ["pillow==12.2.0", "playwright==1.66.1", "selenium==4.55.0"]
# ///
"""Exercise a short dive with the existing release checks and isolated profiles."""

import argparse
from concurrent.futures import ThreadPoolExecutor
from contextlib import nullcontext

from playwright.sync_api import Browser, Page, sync_playwright
from selenium.webdriver.common.by import By
from verify import run
from verify_fauna import capture
from verify_mobile import Fingers, center, check_bounds, resize, ticks
from verify_web import (
    browser_binary,
    capture_scene,
    check_controls,
    state,
    temporary_site,
    wait_for_game,
)
from web_checks import HEIGHT, OUTPUT, PLAYER_BOOK, WIDTH, expect
from web_firefox import check_dive, open_firefox
from web_firefox import wait_for_game as wait_for_firefox


def touch(page: Page) -> None:
    page.tap("#play")
    page.wait_for_selector("#stick")
    check_bounds(page, "#stick, #touch button")
    x, y = center(page, "#stick")
    before = state(page)
    finger = Fingers(page)
    finger.send("Start", (x, y))
    try:
        finger.send("Move", (x, y - 53))
        ticks(page, 25)
        expect(
            state(page)["position"][2] < before["position"][2] - 0.5,
            "Stick did not move Lumi",
        )
    finally:
        finger.send("End")
    resize(page, 844, 390)
    check_bounds(page, "#stick, #touch button")
    page.screenshot(path=OUTPUT / "smoke-touch.png", scale="css")


def chromium(browser: Browser, url: str, *, mobile: bool) -> None:
    size = (390, 844) if mobile else (WIDTH, HEIGHT)
    page = browser.new_page(
        viewport={"width": size[0], "height": size[1]},
        is_mobile=mobile,
        has_touch=mobile,
        device_scale_factor=3 if mobile else 1,
    )
    errors: list[str] = []
    page.on("pageerror", lambda exc: errors.append(str(exc)))
    page.on(
        "console", lambda msg: errors.append(msg.text) if msg.type == "error" else None
    )
    page.set_default_timeout(12000)
    page.goto(url, timeout=60000)
    wait_for_game(page)
    memory = page.evaluate("moonCheck.memory()")
    if mobile:
        touch(page)
    else:
        check_controls(page)
        capture_scene(page, "smoke-swim", 0, 377)
    expect(not errors, "\n".join(errors))
    expect(page.evaluate("moonCheck.memory()") == memory, "Wasm memory grew")
    expect(
        page.evaluate("key => localStorage.getItem(key)", PLAYER_BOOK) is None,
        "Player journal changed",
    )
    page.close()


def firefox(url: str) -> None:
    with open_firefox() as driver:
        driver.set_window_size(1280, 800)
        driver.get(url)
        wait_for_firefox(driver)
        driver.find_element(By.ID, "play").click()
        check_dive(driver)
        print("Firefox dive OK", flush=True)


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--url", help="Published release matching the local binary")
    args = parser.parse_args()
    OUTPUT.mkdir(parents=True, exist_ok=True)
    site = (
        nullcontext(args.url.rstrip("/") + "/?verify") if args.url else temporary_site()
    )
    with site as url, ThreadPoolExecutor(max_workers=1) as pool:
        other = pool.submit(firefox, url)
        turn = capture(OUTPUT / "smoke-turn.png", "--swim", "--frame=330")
        expect(turn["tick"] == 330 and turn["phase"] == "Swim", "Turn failed")
        # A change in glide can skip the wreck scene while the final
        # lighthouse state still passes the CPU replay.
        wreck = run("--deep", "--frame=4260", "--width=640", "--height=360")
        expect(wreck["lights"] == 2 and wreck["stitches"] == 0, "Wreck timing changed")
        with (
            sync_playwright() as pw,
            pw.chromium.launch(
                executable_path=browser_binary(pw), args=["--mute-audio"]
            ) as browser,
        ):
            chromium(browser, url, mobile=False)
            chromium(browser, url, mobile=True)
            print("Metal, Chromium and touch OK", flush=True)
        other.result()


if __name__ == "__main__":
    main()
