"""Run Firefox with a disposable geckodriver profile. Headless Firefox lacks a Mac GPU."""

import os
from pathlib import Path
from typing import Any

from selenium import webdriver
from selenium.common.exceptions import WebDriverException
from selenium.webdriver import ActionChains
from selenium.webdriver.common.by import By
from selenium.webdriver.common.keys import Keys
from selenium.webdriver.firefox.webdriver import WebDriver
from selenium.webdriver.support.ui import WebDriverWait
from web_checks import (
    OUTPUT,
    PLAYER_BOOK,
    SAMPLE,
    TEST_BOOK,
    atlas_power,
    compare_recordings,
    compare_scene,
    expect,
    profile_routes,
)


def open_firefox() -> WebDriver:
    os.environ.setdefault("SE_AVOID_STATS", "true")
    options = webdriver.FirefoxOptions()
    path = Path("/Applications/Firefox.app/Contents/MacOS/firefox")
    if path.exists():
        options.binary_location = str(path)
    options.set_preference("media.volume_scale", "0")
    # Firefox can exit once after updating itself before Marionette attaches.
    try:
        return webdriver.Firefox(options=options)
    except WebDriverException as error:
        if "unexpectedly closed with status 0" not in str(error):
            raise
        return webdriver.Firefox(options=options)


def wait_for_game(driver: WebDriver) -> None:
    threshold = 0.01
    while True:
        progress = WebDriverWait(driver, 45).until(
            lambda d, step=threshold: d.execute_script(
                """if (window.moonCheck || !document.querySelector("#problem").hidden) {
                    return "finished";
                }
                const value = document.querySelector("#progress").value;
                return value >= arguments[0] && value;""",
                step,
            )
        )
        if progress == "finished":
            break
        threshold = progress + 0.01
    expect(
        driver.execute_script("return Boolean(window.moonCheck)"),
        driver.find_element(By.ID, "message").text,
    )
    if driver.execute_script("return document.hidden"):
        driver.maximize_window()
    WebDriverWait(driver, 10).until(
        lambda d: d.execute_script("return !document.hidden")
    )


def key(driver: WebDriver, value: str) -> None:
    ActionChains(driver).send_keys(value).perform()


def check_dive(driver: WebDriver) -> dict[str, Any]:
    js = driver.execute_script
    wait = WebDriverWait(driver, 12, poll_frequency=0.04)
    wait.until(lambda _: js("return moonCheck.state().tick >= 80"))
    expect(js("return moonCheck.state().animal") == "Скат", "Firefox missed the ray")
    expect(js("return moonCheck.state().met") == 1, "Firefox missed a discovery")
    wait.until(lambda _: js("return moonCheck.audio().rms > 0.0001"))
    expect(js("return moonCheck.audio().starts[2]") == 2, "Two calls expected")
    key(driver, "b")
    wait.until(lambda _: js("return moonCheck.audio().narrator === 2"))
    driver.save_screenshot(str(OUTPUT / "firefox-story.png"))
    key(driver, "b")
    wait.until(lambda _: js("return moonCheck.audio().narrator === 0"))
    key(driver, "n")
    wait.until(lambda _: js("return moonCheck.state().solar_phase >= .5"))
    driver.save_screenshot(str(OUTPUT / "firefox-moon.png"))
    key(driver, "n")
    wait.until(lambda _: js("return moonCheck.state().solar_phase < .02"))
    key(driver, "e")
    wait.until(lambda _: js("return moonCheck.state().phase === 'Swim'"))
    wait.until(lambda _: js("return moonCheck.audio().starts[4] === 1"))
    key(driver, "e")
    wait.until(lambda _: js("return moonCheck.audio().starts[7] === 2"))
    expect(
        js("return moonCheck.audio().starts.slice(7)") == [2, 0, 2, 3, 1],
        "Firefox missed a note in the mermaids' duet",
    )
    key(driver, "l")
    wait.until(lambda _: js("return moonCheck.state().lens.phase === 'Asking'"))
    lens = js("return moonCheck.state().lens")
    driver.save_screenshot(str(OUTPUT / "firefox-lens.png"))
    for _ in range(lens["choices"].index(lens["animal"]) + 1):
        key(driver, Keys.ARROW_RIGHT)
    key(driver, Keys.ENTER)
    wait.until(lambda _: js("return moonCheck.state().lens.phase === 'Closed'"))
    expect(js("return moonCheck.state().lens.solved") == 1, "Firefox missed the answer")
    key(driver, Keys.TAB)
    key(driver, "l")
    key(driver, Keys.ARROW_RIGHT)
    key(driver, Keys.ARROW_DOWN)
    key(driver, Keys.ENTER)
    expect(
        js("return moonCheck.state().guide.tracked === 'Clownfish'"),
        "Firefox selected the wrong animal",
    )
    key(driver, "x")
    # Swim diagonally behind the shell, then keep the last heading to the pearl.
    ActionChains(driver).key_down("s").key_down("a").perform()
    wait.until(lambda _: js("return moonCheck.state().position[0] < -2.35"))
    ActionChains(driver).key_up("a").perform()
    wait.until(lambda _: js("return moonCheck.state().pearls > 0"))
    ActionChains(driver).key_up("s").perform()
    expect(js("return moonCheck.state().pearls") == 1, "Firefox missed the pearl")
    expect(
        js("return localStorage.getItem(arguments[0])", PLAYER_BOOK) is None,
        "Check mode wrote the player journal",
    )
    saved = js("return localStorage.getItem(arguments[0])", TEST_BOOK)
    key(driver, Keys.TAB)
    wait.until(lambda _: js("return moonCheck.state().map_open"))
    key(driver, Keys.ARROW_RIGHT)
    key(driver, Keys.ENTER)
    expect(js("return moonCheck.state().pin") == 1, "Firefox atlas navigation failed")
    driver.refresh()
    wait_for_game(driver)
    expect(js("return moonCheck.state().pearls") == 1, "Firefox lost saved discoveries")
    driver.find_element(By.ID, "play").click()
    key(driver, "p")
    wait.until(
        lambda _: js("return moonCheck.state().replay && moonCheck.state().tick >= 40")
    )
    expect(
        js("return localStorage.getItem(arguments[0])", TEST_BOOK) == saved,
        "Firefox demo wrote the journal",
    )
    key(driver, Keys.F4)
    wait.until(lambda _: js("return moonCheck.state().intervals >= 175"))
    if js("return moonCheck.timestamps"):
        expect(js("return moonCheck.state().gpu_samples") > 0, "GPU timestamps missing")
    driver.save_screenshot(str(OUTPUT / "firefox-stats.png"))
    stats = js("return moonCheck.state()")
    key(driver, Keys.F4)
    return stats


def check_firefox(url: str, profile: bool, power: bool) -> dict[str, Any]:
    with open_firefox() as driver:
        driver.set_window_size(1280, 800)
        driver.set_script_timeout(45)
        driver.get(url)
        wait_for_game(driver)
        js = driver.execute_script
        version = f"Firefox {driver.capabilities['browserVersion']}"
        ready = js("return moonCheck.readyMs")
        memory = js("return moonCheck.memory()")
        print(f"{version}, Wasm {memory / 2**20:.2f} MiB", flush=True)
        expect(js("return moonCheck.audio().state") == "idle", "Audio before a gesture")
        compare_recordings(js("return moonCheck.recordings()"))
        driver.find_element(By.ID, "play").click()
        if profile:

            def measure(options: dict[str, int]) -> dict[str, Any]:
                script = f"({SAMPLE})(arguments[0]).then(arguments[1], e => arguments[1](String(e)))"
                result = driver.execute_async_script(script, options)
                if not isinstance(result, dict):
                    raise TypeError(result)
                return result

            measurements: dict[str, Any] = {
                "runs": profile_routes(measure, version, power),
                "ready_ms": ready,
            }
            if power:
                key(driver, Keys.TAB)
                driver.execute_async_script(
                    """const done = arguments[0];
                    requestAnimationFrame(() => requestAnimationFrame(() => done(true)));"""
                )
                measurements["atlas"] = atlas_power(
                    lambda: js("return moonCheck.state()")
                )
            return measurements

        stats = check_dive(driver)
        results = {}
        for route, tick, name in [
            (0, 355, "mermaids"),
            (0, 3900, "home"),
            (0, 7200, "midnight"),
            (1, 5450, "deep-home"),
            (2, 5400, "gifts"),
        ]:
            atlas = route == 2
            label = f"firefox-{name}"
            actual = driver.execute_async_script(
                """const done = arguments[3];
                moonCheck.shot(arguments[0], arguments[1], arguments[2], arguments[2]).then(
                    state => requestAnimationFrame(() => requestAnimationFrame(() => done(state))),
                    error => done(String(error))
                );""",
                route,
                tick,
                atlas,
            )
            if not isinstance(actual, dict):
                raise TypeError(actual)
            driver.save_screenshot(str(OUTPUT / f"{label}.png"))
            results[name] = compare_scene(label, actual, route, tick, atlas, atlas)
        expect(memory == js("return moonCheck.memory()"), "Wasm heap grew during play")
        return {
            "browser": version,
            "ready_ms": ready,
            "memory": memory,
            "stats": stats,
            "errors": results,
        }
