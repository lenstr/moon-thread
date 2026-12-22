#!/usr/bin/env -S uv run --script
# /// script
# requires-python = ">=3.15"
# dependencies = ["pillow==12.2.0", "playwright==1.66.1", "selenium==4.55.0"]
# ///
"""Verify real service workers, staged rollouts and recovery under a Pages project path."""

import argparse
import json
import mimetypes
import re
import shutil
import subprocess
from collections import Counter
from collections.abc import Iterator
from contextlib import contextmanager
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from tempfile import TemporaryDirectory
from threading import Event, Thread
from urllib.parse import urlsplit

from check_pages import check_site, release, worker_parts
from pages import PAGES, RELEASE_MARKER, digest, integrity, seal
from playwright.sync_api import BrowserContext, Page, sync_playwright
from verify_web import (
    DEVICE_PROBE,
    browser_binary,
    check_recovery,
    collect_pearl,
    frames,
    state,
    wait_for_game,
)
from web_assets import sha256
from web_checks import PLAYER_BOOK, TEST_BOOK, expect

OUTPUT = Path("build/pwa-checks")
BASE = "/moon-thread/"
INTERRUPT_AT = 512 * 1024 + 211


def next_build(destination: Path, source: Path = PAGES) -> str:
    # Benchmark a one-document update with the worker that actually
    # shipped in the given release, including a previous version.
    _, template = worker_parts(source)
    copy_for_update(source, destination)
    document = destination / "index.html"
    document.write_text(
        document.read_text().replace("<body>", '<body data-updated="true">')
    )
    return seal(destination, template)


class Rollout:
    def __init__(self) -> None:
        self.site = PAGES
        self.stale = False
        self.corrupt = ""
        self.count: Counter[str] = Counter()
        self.break_once: set[str] = set()
        self.interrupted = Event()
        self.disconnect = Event()
        self.resumed: dict[str, int] = {}

    def file(self, path: str) -> Path | None:
        if not path.startswith(BASE) or ".." in path:
            return None
        name = path.removeprefix(BASE) or "index.html"
        if name.startswith("/"):
            return None
        root = PAGES if self.stale and name == "index.html" else self.site
        return root / name

    def transfers(self) -> int:
        return sum(n for name, n in self.count.items() if name.endswith(".bin"))

    def check_payloads(self) -> None:
        expected = Counter(path.name for path in (self.site / "assets").glob("*.bin"))
        actual = Counter({k: n for k, n in self.count.items() if k.endswith(".bin")})
        expect(
            expected == actual,
            f"Extra or missing downloads: {actual - expected}, {expected - actual}",
        )


@contextmanager
def local_site(rollout: Rollout) -> Iterator[str]:
    class Handler(BaseHTTPRequestHandler):
        def do_GET(self) -> None:
            path = urlsplit(self.path).path
            file = rollout.file(path)
            if not file or not file.is_file():
                self.send_error(404)
                return
            rollout.count[file.name] += 1
            mime = mimetypes.guess_type(file)[0] or "application/octet-stream"
            resource = file.name.split(".", 1)[0]
            broken = resource in rollout.break_once
            if broken:
                rollout.break_once.remove(resource)
            start = 0
            length = file.stat().st_size
            requested = self.headers.get("Range", "")
            match = re.fullmatch(r"bytes=(\d+)-", requested)
            if match:
                offset = int(match.group(1))
                if offset >= length:
                    self.send_error(416)
                    return
                rollout.resumed[resource] = offset
                # Simulate both a byte-serving CDN and an origin which
                # ignores Range and returns the complete response.
                if resource != "terrain":
                    start = offset
            self.send_response(206 if start else 200)
            self.send_header("Content-Type", mime)
            self.send_header("Content-Length", str(length - start))
            self.send_header("Accept-Ranges", "bytes")
            if start:
                self.send_header(
                    "Content-Range", f"bytes {start}-{length - 1}/{length}"
                )
            cold = file.name in {"sw.js", "index.html", rollout.corrupt}
            self.send_header("Cache-Control", "no-store" if cold else "max-age=600")
            self.end_headers()
            try:
                with file.open("rb") as stream:
                    if file.name == rollout.corrupt:
                        self.wfile.write(bytes([stream.read(1)[0] ^ 1]))
                        shutil.copyfileobj(stream, self.wfile)
                        return
                    if broken:
                        self.wfile.write(stream.read(INTERRUPT_AT))
                        self.wfile.flush()
                        if not rollout.break_once:
                            rollout.interrupted.set()
                        # A loopback server can close before the browser has
                        # observed even its first bytes. The test releases
                        # both connections once real progress is visible.
                        rollout.disconnect.wait(timeout=15)
                        self.close_connection = True
                        return
                    stream.seek(start)
                    shutil.copyfileobj(stream, self.wfile)
            except (BrokenPipeError, ConnectionResetError):
                # The browser can cancel in-flight downloads after an integrity error.
                return

        def log_message(self, format: str, *args: object) -> None:
            pass

    mimetypes.add_type("application/manifest+json", ".webmanifest")
    mimetypes.add_type("application/wasm", ".wasm")
    with ThreadingHTTPServer(("127.0.0.1", 0), Handler) as server:
        server.request_queue_size = 128
        thread = Thread(target=server.serve_forever, daemon=True)
        thread.start()
        try:
            yield f"http://127.0.0.1:{server.server_port}{BASE}"
        finally:
            server.shutdown()
            thread.join()


def version(page: Page) -> str | None:
    return page.locator('meta[name="moon-release"]').get_attribute("content")


def snap(page: Page, name: str) -> None:
    page.screenshot(path=OUTPUT / f"{name}.png", scale="css")


def check_install(page: Page, url: str) -> None:
    page.wait_for_function("navigator.serviceWorker.controller !== null", timeout=90000)
    page.wait_for_function("!document.querySelector('#edition').hidden")
    expect(
        page.evaluate("navigator.serviceWorker.ready.then(r => r.scope)") == url,
        "Wrong PWA scope",
    )
    metadata = page.evaluate("""async () => {
        const response = await fetch(document.querySelector('link[rel="manifest"]').href);
        const manifest = await response.json();
        for (const icon of manifest.icons) {
            const image = new Image();
            image.src = icon.src;
            await image.decode();
            if (icon.sizes !== image.width + "x" + image.height) {
                throw new Error("Icon size mismatch: " + icon.src);
            }
        }
        return manifest;
    }""")
    expect(
        metadata["display"] == "standalone" and metadata["start_url"] == "./",
        "Broken manifest",
    )
    cdp = page.context.new_cdp_session(page)
    cdp.send("Page.enable")
    installability = cdp.send("Page.getInstallabilityErrors")
    print("Installability", installability, flush=True)
    expect(
        not installability["installabilityErrors"],
        "Browser reported an installation problem",
    )
    expect(page.is_hidden("#new-version"), "Unexpected update on first launch")
    snap(page, "title")
    # Exercise the install button without adding an app to the host computer.
    page.evaluate("""() => {
        const offer = new Event("beforeinstallprompt", { cancelable: true });
        offer.prompt = async () => { window.promptCalled = true; };
        dispatchEvent(offer);
    }""")
    page.click("#install")
    expect(page.evaluate("window.promptCalled"), "Install request was ignored")
    page.evaluate("dispatchEvent(new Event('appinstalled'))")
    expect(page.is_hidden("#install"), "Installation still offered after appinstalled")


def play_from_home_screen(page: Page, url: str) -> None:
    # start_url has no diagnostic flag and must work from a cold navigation.
    # This profile is disposable and never opens an existing player journal.
    page.goto(url)
    page.wait_for_selector("#play")
    expect(
        page.evaluate("typeof window.moonCheck === 'undefined'"),
        "Diagnostic API on the public page",
    )
    page.keyboard.press("Enter")
    page.wait_for_selector("#menu", state="hidden")
    frames(page, 5)
    page.keyboard.press("Tab")
    page.wait_for_selector("#ocean.atlas")
    page.keyboard.press("Escape")
    page.wait_for_selector("#ocean:not(.atlas)")
    page.keyboard.press("Escape")
    page.wait_for_selector("#play")
    expect("Продолжить" in page.inner_text("#play"), "Public game failed to pause")


def check_offline(page: Page, url: str, expected: str) -> None:
    context = page.context
    context.set_offline(True)
    try:
        page.goto(url + "index.html?verify&offline")
        wait_for_game(page)
        expect(version(page) == expected, "Did not load the expected version offline")
        expect(state(page)["pearls"] == 1, "Offline launch lost saved data")
        page.click("#play")
        page.wait_for_function(
            "moonCheck.audio().state === 'running' && moonCheck.audio().rms > 0.0001"
        )
        expect(page.evaluate("moonCheck.audio().files") == 7, "Missing offline audio")
        page.keyboard.press("Tab")
        frames(page, 4)
        expect(state(page)["map_open"], "Offline atlas did not open")
        snap(page, "offline")
        check_recovery(page)
        expect(state(page)["pearls"] == 1, "Offline GPU recovery lost the journal")
        play_from_home_screen(page, url)
    finally:
        context.set_offline(False)


def reject_incomplete(page: Page, reason: str) -> None:
    result = page.evaluate("""async () => {
        const registration = await navigator.serviceWorker.ready;
        const observed = new Promise((resolve, reject) => {
            const timer = setTimeout(() => reject(new Error("No update detected")), 15000);
            registration.addEventListener("updatefound", () => {
                const worker = registration.installing;
                worker.addEventListener("statechange", () => {
                    if (worker.state === "redundant" || worker.state === "installed") {
                        clearTimeout(timer);
                        resolve(worker.state);
                    }
                });
            }, { once: true });
        });
        await registration.update();
        return await observed;
    }""")
    expect(result == "redundant", f"Partial release was not discarded: {result}")
    expect(
        page.evaluate("navigator.serviceWorker.ready.then(r => !r.waiting)"),
        "Incomplete worker waiting",
    )
    expect(page.is_hidden("#new-version"), "Offered an incomplete update")
    print(f"{reason} rejected, active release retained", flush=True)


def apply_update(page: Page, expected: str) -> None:
    with page.expect_navigation(wait_until="domcontentloaded"):
        page.click("#update")
    wait_for_game(page)
    expect(version(page) == expected, "Wrong release after accepting the update")
    expect(page.is_hidden("#new-version"), "Update banner persisted after activation")
    expect(state(page)["pearls"] == 1, "New release lost the player's discovery")


def check_cache(page: Page, url: str, root: Path) -> None:
    """Compare every stored byte and reject obsolete or duplicate files."""
    expected = {
        file.relative_to(root).as_posix(): integrity(digest(file))
        for file in root.rglob("*")
        if file.is_file() and file.name != "sw.js" and file.parent != root / "voices"
    }
    cached = page.evaluate(
        """async url => {
            const cache = await caches.open("moon-thread:" + url + ":files");
            const files = [];
            for (const key of await cache.keys()) {
                const response = await cache.match(key);
                const bytes = await response.arrayBuffer();
                const sha = await crypto.subtle.digest("SHA-256", bytes);
                const hash = "sha256-" + btoa(String.fromCharCode(...new Uint8Array(sha)));
                files.push([key.url.slice(url.length).split("?")[0], hash]);
            }
            return files;
        }""",
        url,
    )
    heard = [(name, value) for name, value in cached if name.startswith("voices/")]
    for name, value in heard:
        path = root / "voices" / Path(name).name
        expect(
            path.is_file() and value == integrity(digest(path)),
            "Unexpected cached recording",
        )
    core = [(name, value) for name, value in cached if not name.startswith("voices/")]
    expect(len(core) == len(expected), "Wrong number of stored responses")
    expect(dict(core) == expected, "Stored responses differ from the release")


def heard_stories(page: Page) -> list[str]:
    return page.evaluate("""async () => {
        const scope = new URL("./", location.href).href;
        const cache = await caches.open("moon-thread:" + scope + ":files");
        const keys = await cache.keys();
        return keys.map(item => item.url).filter(url => url.includes("/voices/"));
    }""")


def check_story_cache(page: Page) -> None:
    """Only the ray's recording should survive a cold, offline restart here."""
    page.wait_for_function("moonCheck.state().met === 1")
    expect(not heard_stories(page), "Installation downloaded optional dialogue")
    page.keyboard.press("m")
    page.keyboard.press("b")
    page.wait_for_function("moonCheck.state().speaker === 2")
    frames(page, 5)
    expect(page.evaluate("moonCheck.audio().stories") == 0, "Muted voice started")
    expect(not heard_stories(page), "Muted game downloaded a new voice")
    page.keyboard.press("b")
    page.keyboard.press("m")
    page.context.set_offline(True)
    try:
        page.keyboard.press("b")
        page.wait_for_function("moonCheck.audio().unavailable")
        expect(state(page)["speaker"] == 2, "Unheard story lost its subtitle offline")
        page.keyboard.press("b")
        page.wait_for_function("moonCheck.state().speaker === 0")
    finally:
        page.context.set_offline(False)
    page.keyboard.press("b")
    page.wait_for_function("moonCheck.audio().narrator === 2")
    first = heard_stories(page)
    expect(len(first) == 1 and "/voice-Ray." in first[0], "Wrong cached voice")
    page.context.set_offline(True)
    try:
        page.reload()
        wait_for_game(page)
        expect(state(page)["phase"] == "Waking", "Seeing the ray skipped the opening")
        page.click("#play")
        page.wait_for_function("moonCheck.state().animal === 'Скат'")
        page.keyboard.press("b")
        page.wait_for_function("moonCheck.audio().narrator === 2")
        snap(page, "offline-story")
        page.keyboard.press("b")
        expect(
            heard_stories(page) == first and state(page)["met"] == 1,
            "Duplicate offline encounter",
        )
    finally:
        page.context.set_offline(False)
    print(
        "Story text offline, one voice on demand and a cold offline replay OK",
        flush=True,
    )


def change_model(root: Path, name: str) -> str:
    """Change one gzip header without touching the actual vertex data."""
    manifest = root / "assets.json"
    files = json.loads(manifest.read_text())
    entry = files[name]
    old = root / entry["url"]
    data = bytearray(old.read_bytes())
    expect(data[:2] == b"\x1f\x8b", "Expected gzip model")
    data[4] ^= 1
    old.write_bytes(data)
    checksum = digest(old)
    entry["integrity"] = integrity(checksum)
    if entry.get("blocks"):
        entry["blocks"][0] = sha256(bytes(data[: entry["block_bytes"]]))
    entry["url"] = f"assets/{name}.{checksum.hex()}.bin"
    new = root / entry["url"]
    old.rename(new)
    manifest.write_text(json.dumps(files, indent=2) + "\n")
    return new.name


def copy_for_update(source: Path, destination: Path) -> None:
    shutil.copytree(source, destination)
    (destination / "sw.js").unlink()
    document = destination / "index.html"
    document.write_text(document.read_text().replace(release(source), RELEASE_MARKER))


def check_one_model(page: Page, url: str, rollout: Rollout, destination: Path) -> None:
    copy_for_update(rollout.site, destination)
    model = change_model(destination, "jelly")
    target = seal(destination)
    page.context.new_cdp_session(page).send("Network.clearBrowserCache")
    before = rollout.count.copy()
    rollout.site = destination
    page.evaluate(
        "navigator.serviceWorker.ready.then(r => r.update()).then(() => true)"
    )
    page.wait_for_selector("#update", timeout=45000)
    delta = rollout.count - before
    del delta["sw.js"]
    expected = {"index.html": 1, "assets.json": 1, model: 1}
    expect(delta == expected, f"Unexpected downloads for one model: {delta}")
    apply_update(page, target)
    check_cache(page, url, destination)
    print("Single model update reused all other packages", flush=True)


def check_voice_update(
    page: Page, url: str, rollout: Rollout, destination: Path
) -> None:
    """Repackage the same Opus packets and replace just one story."""
    copy_for_update(rollout.site, destination)
    manifest = destination / "assets.json"
    entries = json.loads(manifest.read_text())
    ray = entries["voice-Ray"]
    old = destination / ray["url"]
    expect(heard_stories(page) == [url + ray["url"]], "Lost the unchanged voice")
    refreshed = subprocess.check_output(
        [
            "ffmpeg",
            "-v",
            "error",
            "-nostdin",
            "-i",
            old,
            "-c:a",
            "copy",
            "-metadata",
            "title=Ray",
            "-f",
            "opus",
            "-",
        ]
    )
    old.write_bytes(refreshed)
    checksum = digest(old)
    ray["integrity"] = integrity(checksum)
    ray["size"] = ray["download"] = len(refreshed)
    ray["url"] = f"voices/voice-Ray.{checksum.hex()}.opus"
    new = destination / ray["url"]
    old.rename(new)
    manifest.write_text(json.dumps(entries, indent=2) + "\n")
    target = seal(destination)
    before = rollout.count.copy()
    rollout.site = destination
    page.evaluate(
        "navigator.serviceWorker.ready.then(r => r.update()).then(() => true)"
    )
    page.wait_for_selector("#update", timeout=45000)
    delta = rollout.count - before
    del delta["sw.js"]
    expect(delta == {"index.html": 1, "assets.json": 1}, f"Early voice update: {delta}")
    apply_update(page, target)
    expect(not heard_stories(page), "Obsolete recording retained")
    page.click("#play")
    page.wait_for_function("moonCheck.state().animal === 'Скат'")
    # A bad CDN response must leave the text playable and the cache empty.
    rollout.corrupt = new.name
    page.keyboard.press("b")
    page.wait_for_function("moonCheck.audio().unavailable")
    expect(not heard_stories(page), "Corrupt story cached")
    page.keyboard.press("b")
    page.wait_for_function("moonCheck.state().speaker === 0")
    rollout.corrupt = ""
    page.keyboard.press("b")
    page.wait_for_function("moonCheck.audio().narrator === 2")
    expect(rollout.count[new.name] == 2, "Wrong number of voice requests")
    expect(heard_stories(page) == [url + ray["url"]], "Wrong version of voice")
    check_cache(page, url, destination)
    print("Story update on demand, corrupt voice rejected and retried", flush=True)


def check_partial_update(
    page: Page, url: str, rollout: Rollout, destination: Path, saved: str
) -> None:
    # Publish two changed packages. Only the second response is corrupt.
    current = release(rollout.site)
    copy_for_update(rollout.site, destination)
    first = change_model(destination, "lumi")
    second = change_model(destination, "whale")
    target = seal(destination)
    rollout.site = destination
    rollout.corrupt = second
    session = page.context.new_cdp_session(page)
    session.send("Network.clearBrowserCache")
    reject_incomplete(page, "Corrupt model")
    expect(rollout.count[first] == rollout.count[second] == 1, "Missing patch files")
    check_offline(page, url, current)
    page.context.set_offline(True)
    try:
        # Keep the HTTP cache empty so only verified Cache Storage entries
        # can avoid another network request after the failed installation.
        session.send("Network.clearBrowserCache")
        before = rollout.count.copy()
        rollout.corrupt = ""
        page.goto(url + "?verify")
        wait_for_game(page)
        page.context.set_offline(False)
        page.wait_for_selector("#update", timeout=45000)
        delta = rollout.count - before
        del delta["sw.js"]
        expect(delta == {second: 1}, f"Downloaded twice after interruption: {delta}")
        page.context.set_offline(True)
        apply_update(page, target)
        check_cache(page, url, destination)
        expect(
            page.evaluate("key => localStorage.getItem(key)", TEST_BOOK) == saved,
            "Partial update lost discoveries",
        )
    finally:
        page.context.set_offline(False)
    print("Kept the working release and retried only the corrupt model", flush=True)


def check_updates(page: Page, url: str, rollout: Rollout, saved: str) -> None:
    original = version(page)
    context = page.context
    marker = "sibling-game-cache"
    page.evaluate("name => caches.open(name).then(() => true)", marker)
    with TemporaryDirectory() as directory:
        new = Path(directory) / "next"
        updated = next_build(new)
        expect(
            original != updated, "Rebuilding after a change did not change the release"
        )
        page.goto(url + "?verify")
        wait_for_game(page)
        page.wait_for_function("!document.querySelector('#edition').hidden")
        rollout.stale = True
        rollout.site = new
        reject_incomplete(page, "Stale HTML")
        expect(version(page) == original, "Failed update reloaded the page")
        check_offline(page, url, str(original))
        page.goto(url + "?verify")
        wait_for_game(page)
        page.click("#play")
        frames(page, 4)
        page.keyboard.press("Escape")
        page.wait_for_selector("#play")
        expect(page.is_hidden("#new-version"), "Offered stale HTML")

        second = context.new_page()
        second.goto(url + "?verify")
        wait_for_game(second)
        second.click("#play")
        second.keyboard.press("p")
        second.wait_for_function("moonCheck.state().tick >= 10")
        # A release sharing the same models should not fetch them again, even
        # when the temporary profile no longer has the HTTP disk cache.
        session = context.new_cdp_session(page)
        session.send("Network.clearBrowserCache")
        context.set_offline(True)
        rollout.stale = False
        previous = rollout.count.copy()
        context.set_offline(False)
        page.wait_for_selector("#new-version", timeout=45000)
        snap(page, "new-version")
        expect(page.is_visible("#later"), "No option to postpone the update")
        expect(version(page) == original, "Ready update forced a restart")
        rollout.check_payloads()
        delta = rollout.count - previous
        del delta["sw.js"]
        expect(delta == {"index.html": 1}, f"Unchanged shell downloaded: {delta}")
        print("HTML update requested only the document and worker", flush=True)
        for size in [(320, 568), (568, 320), (390, 844)]:
            page.set_viewport_size({"width": size[0], "height": size[1]})
            frames(page, 4)
            snap(page, "update-" + str(size[0]))
            expect(
                page.evaluate("menu.scrollHeight <= menu.clientHeight + 1"),
                f"Clipped pause card at {size}",
            )
            for name in ("#later", "#update"):
                box = page.locator(name).bounding_box()
                expect(
                    bool(box and box["y"] + box["height"] <= size[1]),
                    f"{name} outside {size}",
                )
        page.click("#later")
        expect(
            page.is_hidden("#later") and page.is_visible("#update"),
            "No deferred update shortcut",
        )
        page.click("#play")
        page.wait_for_function("moonCheck.state().tick > 0")
        expect(page.is_hidden("#new-version"), "An update obscured gameplay")
        page.keyboard.press("Escape")
        context.set_offline(True)
        try:
            # Even a cold offline launch must remember a fully downloaded update.
            page.reload()
            wait_for_game(page)
            page.wait_for_selector("#update")
            for width, height in ((320, 568), (568, 320), (390, 844)):
                page.set_viewport_size({"width": width, "height": height})
                frames(page, 4)
                snap(page, f"title-update-{width}")
                expect(
                    page.evaluate("""() => {
                        const banner = document.querySelector("#new-version").getBoundingClientRect();
                        const title = document.querySelector(".logo").getBoundingClientRect();
                        const sound = document.querySelector("#tools").getBoundingClientRect();
                        return banner.bottom < title.top && banner.right < sound.left;
                    }"""),
                    f"Update covers the title or audio controls on {width}",
                )
            expect(version(page) == original, "Pending update switched without consent")
            before = state(second)
            apply_update(page, updated)
            frames(second, 5)
            after = state(second)
            expect(
                version(second) == original
                and after["replay"]
                and after["tick"] > before["tick"],
                "Accepting an update interrupted the other tab",
            )
            second.keyboard.press("Escape")
            second.wait_for_selector("#update")
            apply_update(second, updated)
            page.wait_for_function("caches.keys().then(keys => keys.length === 2)")
            names = page.evaluate("caches.keys()")
            expect(marker in names, "Removed a sibling game's cache")
            check_cache(page, url, new)
            expect(
                page.evaluate("key => localStorage.getItem(key)", TEST_BOOK) == saved,
                "Update mutated the journal",
            )
        finally:
            context.set_offline(False)
            second.close()
        print(
            f"Two tabs, deferred restart, offline activation and cache isolation OK: {updated}",
            flush=True,
        )
        check_one_model(page, url, rollout, Path(directory) / "model")
        check_partial_update(page, url, rollout, Path(directory) / "partial", saved)
        check_voice_update(page, url, rollout, Path(directory) / "voice")


def check_interruption(context: BrowserContext) -> None:
    broken = Rollout()
    broken.break_once.update({"lumi", "terrain"})
    with local_site(broken) as url:
        page = context.new_page()
        page.goto(url + "?verify")
        try:
            expect(broken.interrupted.wait(timeout=10), "Both transfers must start")
            page.wait_for_function("document.querySelector('#progress').value > 0")
            frames(page, 4)
        finally:
            broken.disconnect.set()
        wait_for_game(page)
        for resource in ("lumi", "terrain"):
            offset = broken.resumed.get(resource, 0)
            expect(
                0 < offset <= INTERRUPT_AT,
                f"Bad resume offset for {resource}: {offset}",
            )
        page.click("#play")
        page.wait_for_function("moonCheck.state().tick >= 8")
        page.keyboard.press("Tab")
        page.wait_for_selector("#ocean.atlas")
        expect(page.is_hidden("#problem"), "A broken response prevented play")
        print(
            "Recovered interrupted downloads using HTTP 206 and 200",
            broken.resumed,
            flush=True,
        )
        page.close()


def run(context: BrowserContext, url: str, rollout: Rollout | None) -> None:
    context.set_default_timeout(20000)
    page = context.pages[0]
    page.add_init_script(DEVICE_PROBE)
    errors: list[str] = []
    page.on("pageerror", lambda exc: errors.append(str(exc)))
    page.on(
        "console",
        lambda msg: (
            print(msg.text[:210], flush=True)
            if msg.type in ("error", "warning")
            else None
        ),
    )
    try:
        page.goto(url + "?verify", timeout=90000)
        wait_for_game(page)
        original = version(page)
        expect(bool(original), "No published PWA version")
        check_install(page, url)
        if rollout:
            print("Initial payload requests", rollout.transfers(), flush=True)
            rollout.check_payloads()
            expect(
                not any(name.endswith(".opus") for name in rollout.count),
                "Voice fetched on startup",
            )
            for name in ("game.wasm", "Nunito.ttf", "title.webp"):
                expect(
                    rollout.count[name] == 1, f"Fetched {name} twice on first launch"
                )
        page.click("#play")
        check_story_cache(page)
        collect_pearl(page)
        saved = page.evaluate("key => localStorage.getItem(key)", TEST_BOOK)
        expect(json.loads(saved)["pearls"][0], "Pearl did not persist")
        check_offline(page, url, str(original))
        if rollout:
            check_updates(page, url, rollout, saved)
            check_interruption(context)
        expect(
            page.evaluate("key => localStorage.getItem(key)", PLAYER_BOOK) is None,
            "Player journal changed",
        )
        expect(not errors, str(errors))
        print(f"Offline WebGPU, audio and journal OK: {original}", flush=True)
    except Exception:
        snap(page, "failure")
        raise


def check_browser(
    url: str, rollout: Rollout | None = None, reference: Path | None = None
) -> None:
    OUTPUT.mkdir(parents=True, exist_ok=True)
    # A disposable persistent profile enables the real installability checks.
    # An incognito context, even a fresh one, always prohibits PWA installation.
    with TemporaryDirectory() as profile, sync_playwright() as pw:
        browser = pw.chromium.launch_persistent_context(
            profile,
            viewport={"width": 1216, "height": 684},
            executable_path=browser_binary(pw),
            headless=True,
            args=["--mute-audio"],
        )
        try:
            run(browser, url, rollout)
            if reference:
                page = browser.pages[0]
                expect(
                    version(page) == release(reference), "Unexpected published release"
                )
                check_cache(page, url, reference)
                print("Installed files match the Pages artifact", flush=True)
        finally:
            browser.close()


def check_artifact(root: Path) -> None:
    check_site(root)
    rollout = Rollout()
    rollout.site = root
    with local_site(rollout) as url:
        # A release candidate is read-only. Only the local rollout test
        # should switch the server to synthetic updates from build/pages.
        check_browser(url, reference=root)
        for script in ("verify_mobile.py", "verify_web.py"):
            subprocess.run(
                ["uv", "run", "--script", f"tools/{script}", "--url", url],
                check=True,
            )


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    source = parser.add_mutually_exclusive_group()
    source.add_argument("--url", help="Smoke-test an existing deployment")
    parser.add_argument(
        "--reference", type=Path, help="Compare a live cache with this artifact"
    )
    source.add_argument(
        "--artifact",
        type=Path,
        metavar="DIR",
        help="Check PWA, touch and desktop browsers against an extracted Pages site",
    )
    args = parser.parse_args()
    if args.reference:
        if not args.url:
            parser.error("--reference requires --url")
        check_site(args.reference)
    if args.url:
        check_browser(args.url, reference=args.reference)
    elif args.artifact:
        check_artifact(args.artifact)
    else:
        rollout = Rollout()
        with local_site(rollout) as url:
            check_browser(url, rollout)


if __name__ == "__main__":
    main()
