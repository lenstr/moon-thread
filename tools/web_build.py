#!/usr/bin/env -S uv run --script
# /// script
# requires-python = ">=3.15"
# ///
"""Compile the shared Odin game for the browser and copy its matching JS bindings."""

import os
import shutil
import subprocess
from pathlib import Path

from prepare import install

WEB = Path("build/web")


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


def main() -> None:
    WEB.mkdir(parents=True, exist_ok=True)
    subprocess.run(
        [
            "odin",
            "build",
            "src",
            "-target:js_wasm32",
            "-collection:deps=.deps",
            "-vet",
            "-strict-style",
            "-o:speed",
            "-webkit-switch-workaround",
            "-extra-linker-flags:--export-table",
            f"-out:{WEB / 'game.wasm'}",
        ],
        env={**os.environ, "PATH": linker_path()},
        check=True,
    )
    root = Path(subprocess.check_output(["odin", "root"], text=True).strip())
    install(WEB / "odin.js", (root / "core/sys/wasm/js/odin.js").read_bytes())
    install(WEB / "wgpu.js", (root / "vendor/wgpu/wgpu.js").read_bytes())
    install(WEB / "ODIN-LICENSE.txt", (root / "LICENSE").read_bytes())
    install(WEB / "Nunito.ttf", Path("assets/fonts/Nunito.ttf").read_bytes())
    install(WEB / "OFL.txt", Path("assets/fonts/OFL.txt").read_bytes())
    for source in Path("web").iterdir():
        if source.suffix in {".html", ".js", ".css", ".svg"}:
            install(WEB / source.name, source.read_bytes())


if __name__ == "__main__":
    main()
