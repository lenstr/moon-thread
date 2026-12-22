#!/usr/bin/env -S uv run --script
# /// script
# requires-python = ">=3.15"
# dependencies = ["pillow==12.2.0"]
# ///
"""Compile the shared Odin game for the browser and copy its matching JS bindings."""

import argparse
import hashlib
import io
import os
import shutil
import subprocess
from collections.abc import Iterator
from pathlib import Path
from tempfile import TemporaryDirectory

from PIL import Image
from prepare import install
from ui_assets import UI, treasures

WEB = Path("build/web")
STAMP = Path("build/web.stamp")


def tracked_files() -> Iterator[Path]:
    yield Path("mise.toml")
    for folder in ("src", "tools", "assets", "web", WEB):
        for path in sorted(Path(folder).rglob("*")):
            if any(part.startswith(".") for part in path.parts):
                continue
            if path.suffix in {".mesh", ".atlas", ".pyc"}:
                continue
            if path.is_file():
                yield path


def fingerprint() -> bytes:
    # A launch can reuse the complete build only if both its sources and
    # every served file still match. Generated desktop meshes are not inputs.
    digest = hashlib.sha256()
    for path in tracked_files():
        digest.update(path.as_posix().encode() + b"\0")
        with path.open("rb") as stream:
            digest.update(hashlib.file_digest(stream, "sha256").digest())
    return digest.digest()


def linker_path() -> str:
    path = os.environ["PATH"]
    if shutil.which("wasm-ld"):
        return path
    if shutil.which("brew"):
        prefix = Path(subprocess.check_output(["brew", "--prefix"], text=True).strip())
        for package in ("lld", "lld@22", "lld@21"):
            directory = prefix / "opt" / package / "bin"
            if shutil.which("wasm-ld", path=str(directory)):
                return f"{directory}{os.pathsep}{path}"
    raise SystemExit("Install wasm-ld (brew install lld) before building the web game.")


def compile_game(output: Path) -> None:
    subprocess.run(
        [
            "odin",
            "build",
            "src",
            "-target:js_wasm32",
            "-collection:deps=.deps",
            "-vet",
            "-strict-style",
            "-source-code-locations:filename",
            "-o:speed",
            "-webkit-switch-workaround",
            "-extra-linker-flags:--export-table",
            f"-out:{output}",
        ],
        env={**os.environ, "PATH": linker_path()},
        check=True,
    )


def game_page() -> bytes:
    # Local references update in the same frame as the button's label. They
    # also avoid a separate network request when an offline menu changes.
    symbols = (UI / "symbols.svg").read_text()
    symbols = symbols.replace("<svg ", '<svg hidden aria-hidden="true" ')
    symbols = symbols.replace('<symbol id="', '<symbol id="mt-')
    template = Path("web/index.html").read_text()
    return template.replace("<!-- game symbols -->", symbols).encode()


def web_art() -> None:
    def publish(name: str, image: Image.Image) -> None:
        data = io.BytesIO()
        image.save(data, format="WEBP", quality=91, method=5)
        install(WEB / f"{name}.webp", data.getvalue())

    with Image.open(UI / "title.png") as logo:
        logo.thumbnail((1360, 960), Image.Resampling.LANCZOS)
        publish("title", logo)
    for name, art in treasures():
        if name in {"garden", "wreck", "spiral", "beacon", "pearl", "wand"}:
            publish(name, art)


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--ensure", action="store_true", help="Reuse an unchanged build"
    )
    args = parser.parse_args()
    if args.ensure:
        if not STAMP.is_file() or STAMP.read_bytes() != fingerprint():
            subprocess.run(["mise", "run", "web-build"], check=True)
        return
    WEB.mkdir(parents=True, exist_ok=True)
    with TemporaryDirectory(dir="build") as directory:
        binary = Path(directory) / "game.wasm"
        compile_game(binary)
        install(WEB / "game.wasm", binary.read_bytes())
    root = Path(subprocess.check_output(["odin", "root"], text=True).strip())
    install(WEB / "odin.js", (root / "core/sys/wasm/js/odin.js").read_bytes())
    install(WEB / "wgpu.js", (root / "vendor/wgpu/wgpu.js").read_bytes())
    install(WEB / "ODIN-LICENSE.txt", (root / "LICENSE").read_bytes())
    install(WEB / "Nunito.ttf", Path("assets/fonts/Nunito.ttf").read_bytes())
    install(WEB / "OFL.txt", Path("assets/fonts/OFL.txt").read_bytes())
    web_art()
    install(WEB / "index.html", game_page())
    for source in Path("web").iterdir():
        if source.suffix in {".js", ".css", ".svg"}:
            install(WEB / source.name, source.read_bytes())
    install(STAMP, fingerprint())


if __name__ == "__main__":
    main()
