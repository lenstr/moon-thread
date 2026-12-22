#!/usr/bin/env -S uv run --script
# /// script
# requires-python = ">=3.15"
# dependencies = ["pillow==12.2.0", "playwright==1.66.1", "selenium==4.55.0"]
# ///
"""Measure the static site, first launch, offline reload and a real PWA update."""

import argparse
import json
from collections import Counter
from pathlib import Path
from statistics import median
from tempfile import TemporaryDirectory
from typing import Any

from check_pages import check_site, release, worker_parts
from pages import PAGES
from playwright.sync_api import Page, Playwright, sync_playwright
from verify_pwa import (
    Rollout,
    apply_update,
    check_cache,
    local_site,
    next_build,
    version,
)
from verify_web import browser_binary, collect_pearl, wait_for_game
from web_checks import PLAYER_BOOK, TEST_BOOK, expect

OUTPUT = Path("build/web-measurements")


def response_bytes(root: Path, requests: Counter[str]) -> int:
    sizes = {
        file.name: file.stat().st_size for file in root.rglob("*") if file.is_file()
    }
    return sum(sizes[name] * count for name, count in requests.items())


def measure_update(page: Page, rollout: Rollout, new: Path) -> Counter[str]:
    # Empty the HTTP cache to distinguish service worker reuse from
    # a normal cache hit. The new page must be playable offline.
    target = release(new)
    expect(target != version(page), "Unchanged benchmark update")
    before = rollout.count.copy()
    rollout.site = new
    context = page.context
    context.new_cdp_session(page).send("Network.clearBrowserCache")
    context.set_offline(False)
    page.wait_for_selector("#update", timeout=60000)
    delta = rollout.count - before
    context.set_offline(True)
    apply_update(page, target)
    expect(
        not page.evaluate("k => localStorage.getItem(k)", PLAYER_BOOK), "Player data"
    )
    return delta


def check_delta(previous: Path, current: Path, delta: Counter[str]) -> None:
    old, _ = worker_parts(previous)
    new, _ = worker_parts(current)
    expected = Counter(
        Path(name).name
        for name, value in new.items()
        if not name.startswith("voices/") and old.get(name) != value
    )
    assets = delta.copy()
    del assets["sw.js"]
    expect(
        assets == expected,
        f"Extra requests: {assets - expected}. Missing: {expected - assets}",
    )


def sample(
    pw: Playwright,
    root: Path,
    mbps: float,
    latency_ms: int,
    upgrade: Path | None = None,
) -> dict[str, int | float]:
    rollout = Rollout()
    rollout.site = root
    with (
        TemporaryDirectory() as work,
        local_site(rollout) as url,
        pw.chromium.launch_persistent_context(
            Path(work) / "profile",
            executable_path=browser_binary(pw),
            viewport={"width": 390, "height": 844},
            has_touch=True,
            is_mobile=True,
            device_scale_factor=3,
            headless=True,
            args=["--mute-audio"],
        ) as context,
    ):
        page = context.pages[0]
        page.set_default_timeout(120000)
        if mbps:
            session = context.new_cdp_session(page)
            session.send("Network.enable")
            session.send(
                "Network.emulateNetworkConditions",
                {
                    "offline": False,
                    "latency": latency_ms,
                    "downloadThroughput": mbps * 1_000_000 / 8,
                    "uploadThroughput": mbps * 1_000_000 / 8,
                },
            )
        page.goto(url + "?verify")
        wait_for_game(page)
        cold = page.evaluate("moonCheck.readyMs")
        heap = page.evaluate("moonCheck.memory()")
        page.wait_for_function("navigator.serviceWorker.controller !== null")
        rollout.check_payloads()
        install = response_bytes(root, rollout.count)
        page.click("#play")
        page.wait_for_function("moonCheck.audio().rms > 0.0001")
        collect_pearl(page)
        page.keyboard.press("Escape")
        book = page.evaluate("k => localStorage.getItem(k)", TEST_BOOK)
        context.set_offline(True)
        page.reload()
        wait_for_game(page)
        warm = page.evaluate("moonCheck.readyMs")
        expect(version(page) == release(root), "Wrong offline release")
        destination = upgrade or Path(work) / "next"
        if not upgrade:
            next_build(destination, root)
        delta = measure_update(page, rollout, destination)
        if upgrade:
            check_delta(root, upgrade, delta)
            check_cache(page, url, upgrade)
        expect(
            book and book == page.evaluate("k => localStorage.getItem(k)", TEST_BOOK),
            "Update lost the saved pearl",
        )
        return {
            "cold_ms": round(cold, 1),
            "offline_ms": round(warm, 1),
            "wasm_bytes": heap,
            "install_bytes": install,
            "update_bytes": response_bytes(destination, delta),
        }


def measure(
    pw: Playwright, root: Path, count: int, mbps: float, latency_ms: int
) -> dict[str, Any]:
    version_id = check_site(root)
    files = [p for p in root.rglob("*") if p.is_file()]
    results = []
    for _ in range(count):
        result = sample(pw, root, mbps, latency_ms)
        print(version_id, result, flush=True)
        results.append(result)
    summary = {k: median(r[k] for r in results) for k in results[0]}
    print("Median", summary, flush=True)
    return {
        "release": version_id,
        "package_bytes": sum(file.stat().st_size for file in files),
        "on_demand_bytes": sum(
            file.stat().st_size for file in (root / "voices").glob("*.opus")
        ),
        "largest_file_bytes": max(file.stat().st_size for file in files),
        "median": summary,
        "runs": results,
    }


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--site", type=Path, default=PAGES)
    parser.add_argument("--baseline", type=Path, help="Previous unpacked Pages release")
    parser.add_argument("--runs", type=int, default=3)
    parser.add_argument(
        "--mbps", type=float, default=20, help="Zero disables throttling"
    )
    parser.add_argument("--latency-ms", type=int, default=50)
    args = parser.parse_args()
    if args.runs < 1 or args.mbps < 0 or args.latency_ms < 0:
        parser.error("Use positive run count and non-negative network settings")
    OUTPUT.mkdir(parents=True, exist_ok=True)
    with sync_playwright() as pw:
        report: dict[str, Any] = {
            "browser": browser_binary(pw).name,
            "mbps": args.mbps,
            "latency_ms": args.latency_ms if args.mbps else 0,
        }
        for name, root in (("baseline", args.baseline), ("current", args.site)):
            if root:
                report[name] = measure(pw, root, args.runs, args.mbps, args.latency_ms)
        if args.baseline and release(args.baseline) != release(args.site):
            transition = sample(pw, args.baseline, 0, 0, upgrade=args.site)
            report["migration_bytes"] = transition["update_bytes"]
            print("Upgrade from baseline, bytes", report["migration_bytes"])
    path = OUTPUT / "report.json"
    path.write_text(json.dumps(report, indent=2) + "\n")
    print(f"Web measurements saved to {path}")


if __name__ == "__main__":
    main()
