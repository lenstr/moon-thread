#!/usr/bin/env -S uv run --script
# /// script
# requires-python = ">=3.15"
# dependencies = ["pillow==12.2.0", "resvg-py==0.5.0"]
# ///
"""Compile the shared Odin game for the browser and copy its matching JS bindings."""

import argparse
import io
import json
import os
import shutil
import subprocess
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

from generate_assets import generate
from incremental import Build, locked_build
from odin_build import compile_odin, sources
from PIL import Image
from prepare import install
from ui_assets import UI, treasures
from web_assets import WEB, package_all
from web_bake import bake, compile_baker

TREASURES = ("garden", "wreck", "spiral", "beacon", "pearl", "wand")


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


def compile_game(build: Build, output: Path, release: bool) -> None:
    linker = "--export-table"
    if release:
        linker += " --strip-all"
    compile_odin(
        build,
        [
            "odin",
            "build",
            "src",
            "-target:js_wasm32",
            "-collection:deps=.deps",
            "-vet",
            "-strict-style",
            "-source-code-locations:filename",
            "-o:speed" if release else "-o:minimal",
            "-webkit-switch-workaround",
            "-target-features:simd128",
            f"-extra-linker-flags:{linker}",
        ],
        output,
        sources(web=True),
        web_path=linker_path(),
    )


def game_page() -> bytes:
    # Local references update in the same frame as the button's label. They
    # also avoid a separate network request when an offline menu changes.
    symbols = (UI / "symbols.svg").read_text()
    symbols = symbols.replace("<svg ", '<svg hidden aria-hidden="true" ')
    symbols = symbols.replace('<symbol id="', '<symbol id="mt-')
    template = Path("web/index.html").read_text()
    return template.replace("<!-- game symbols -->", symbols).encode()


def web_art(build: Build) -> None:
    def publish(name: str, image: Image.Image) -> None:
        data = io.BytesIO()
        image.save(data, format="WEBP", quality=91, method=5)
        install(WEB / f"{name}.webp", data.getvalue())

    def title() -> None:
        with Image.open(UI / "title.png") as logo:
            logo.thumbnail((1360, 960), Image.Resampling.LANCZOS)
            publish("title", logo)

    def icons() -> None:
        for name, art in treasures():
            if name in TREASURES:
                publish(name, art)

    script = Path("tools/web_build.py")
    build.step("title", [script, UI / "title.png"], [WEB / "title.webp"], title)
    build.step(
        "treasures",
        [script, Path("tools/ui_assets.py"), UI / "treasures.png"],
        [WEB / f"{name}.webp" for name in TREASURES],
        icons,
    )


def publish_site(build: Build, site: Path, binary: Path) -> None:
    root = Path(subprocess.check_output(["odin", "root"], text=True).strip())
    files = {
        "game.wasm": binary,
        "odin.js": root / "core/sys/wasm/js/odin.js",
        "wgpu.js": root / "vendor/wgpu/wgpu.js",
        "ODIN-LICENSE.txt": root / "LICENSE",
        "Nunito.ttf": Path("assets/fonts/Nunito.ttf"),
        "OFL.txt": Path("assets/fonts/OFL.txt"),
    }
    for source in Path("web").iterdir():
        if source.suffix in {".js", ".css", ".svg"}:
            files[source.name] = source
    for name in ("title", *TREASURES):
        files[f"{name}.webp"] = WEB / f"{name}.webp"
    manifest = WEB / "assets.json"
    for key in json.loads(manifest.read_bytes()):
        name = f"assets/{key}.bin"
        files[name] = WEB / name
    files["assets.json"] = manifest
    for name, source in files.items():
        target = site / name
        if not target.is_file() or build.digest(target) != build.digest(source):
            install(target, source.read_bytes())
    install(site / "index.html", game_page())
    for path in site.rglob("*"):
        if (
            path.is_file()
            and path.relative_to(site).as_posix() not in files
            and path != site / "index.html"
        ):
            path.unlink()


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--release", action="store_true")
    parser.add_argument("--assets", action="store_true")
    args = parser.parse_args()
    site = Path("build/web-release" if args.release else "build/web")
    # wasm-ld stores the output basename in the module's name section.
    binary = Path("build/wasm", site.name, "game.wasm")
    binary.parent.mkdir(parents=True, exist_ok=True)
    # Neither compiler needs the generated meshes. Start both alongside
    # the Python generators and wait for each result at its first use.
    with locked_build() as build, ThreadPoolExecutor(max_workers=3) as pool:
        baker = pool.submit(compile_baker, build)
        site_jobs = []
        if not args.assets:
            site_jobs.append(pool.submit(compile_game, build, binary, args.release))
            site_jobs.append(pool.submit(web_art, build))
        generate(build)
        baker.result()
        bake(build)
        package_all(build)
        if site_jobs:
            for job in site_jobs:
                job.result()
            publish_site(build, site, binary)


if __name__ == "__main__":
    main()
