#!/usr/bin/env -S uv run --script
# /// script
# requires-python = ">=3.12"
# ///
"""Prepare a project-local Odin collection and verified native libraries."""

import argparse
import hashlib
import platform
import subprocess
from collections.abc import Iterator
from contextlib import contextmanager
from pathlib import Path
from tempfile import TemporaryDirectory
from typing import BinaryIO
from urllib.request import urlopen
from zipfile import ZipFile

ROOT = Path(__file__).resolve().parents[1]
DEPS = ROOT / ".deps"

# Release archive checksums from the respective GitHub Releases assets.
# Keep wgpu-native in lockstep with the version in vendor/wgpu/wgpu.odin.
WGPU_VERSION = "29.0.1.1"
WGPU_TARGETS = {
    "darwin_arm64": (
        "macos-aarch64",
        "a5797a37b1adf720bcd5dcffb291edbbd5b7b14be0a3874c28e6393a655a7a3e",
    ),
    "darwin_amd64": (
        "macos-x86_64",
        "8e2f7378548ddd0e2cf21e7d864dda46e953f0af724855a33778b85ead206d41",
    ),
    "linux_arm64": (
        "linux-aarch64",
        "015fcdf1dbae82e614a783cc38017e5399ae0927a889fe9b69c9b664bc61b47a",
    ),
    "linux_amd64": (
        "linux-x86_64",
        "95a4d90c071005a98d03eab348beaa6b07e16eb00d1dcdb9f8348f75eb97ec5a",
    ),
    "windows_amd64": (
        "windows-x86_64-msvc",
        "7e67d7445c42aeb85e30f88930fd8d7d83ee769e3390aeb1ada75ebf3cf78132",
    ),
}
SDL_VERSION = "3.4.22"
SDL_SHA256 = "8e2abf2c6a0d91593b1cc9af6da5368f916da7fc8defae1bb1921247ba30954b"


def host_target() -> str:
    architecture = platform.machine().lower()
    aliases = {"x86_64": "amd64", "aarch64": "arm64"}
    arch = aliases.get(architecture, architecture)
    return f"{platform.system().lower()}_{arch}"


@contextmanager
def atomic_output(path: Path) -> Iterator[BinaryIO]:
    """Publish a complete file, even when the game is reading the previous build."""
    path.parent.mkdir(parents=True, exist_ok=True)
    with TemporaryDirectory(dir=path.parent, prefix=".building-") as directory:
        temporary = Path(directory) / path.name
        with temporary.open("wb") as stream:
            yield stream
        temporary.replace(path)


def install(path: Path, data: bytes) -> None:
    """Replace only changed files."""
    if path.is_file() and path.read_bytes() == data:
        return
    with atomic_output(path) as stream:
        stream.write(data)


def vendor_bindings() -> Path:
    root = subprocess.check_output(["odin", "root"], text=True).strip()
    vendor = Path(root) / "vendor"
    wgpu = (vendor / "wgpu" / "wgpu.odin").read_text(encoding="utf-8")
    if f"/tag/v{WGPU_VERSION}" not in wgpu:
        raise SystemExit(
            "Incompatible wgpu bindings. Use the Odin version in mise.toml."
        )

    for package in ("wgpu", "wgpu/sdl3glue", "sdl3"):
        for source in (vendor / package).glob("*.odin"):
            data = source.read_bytes()
            if package == "wgpu/sdl3glue":
                data = data.replace(b'"vendor:wgpu"', b'"deps:wgpu"')
                data = data.replace(b'"vendor:sdl3"', b'"deps:sdl3"')
            install(DEPS / package / source.name, data)
    install(DEPS / "sdl3/LICENSE.txt", (vendor / "sdl3/LICENSE.txt").read_bytes())
    return vendor


def archive(url: str, expected_hash: str) -> Path:
    path = DEPS / "downloads" / url.rsplit("/", 1)[1]
    if (
        path.is_file()
        and hashlib.sha256(path.read_bytes()).hexdigest() == expected_hash
    ):
        return path
    print(f"Downloading {url}", flush=True)
    with urlopen(url, timeout=60) as response:
        payload = response.read()
    if hashlib.sha256(payload).hexdigest() != expected_hash:
        raise SystemExit(f"SHA256 mismatch for {path.name}")
    install(path, payload)
    return path


def wgpu_library(target: str) -> None:
    machine, checksum = WGPU_TARGETS[target]
    release = f"wgpu-{machine}-release"
    url = f"https://github.com/gfx-rs/wgpu-native/releases/download/v{WGPU_VERSION}/{release}.zip"
    member = (
        "lib/wgpu_native.lib"
        if target.startswith("windows")
        else "lib/libwgpu_native.a"
    )
    with ZipFile(archive(url, checksum)) as package:
        install(DEPS / "wgpu/lib" / release / member, package.read(member))


def windows_sdl() -> None:
    url = (
        "https://github.com/libsdl-org/SDL/releases/download/"
        f"release-{SDL_VERSION}/SDL3-devel-{SDL_VERSION}-VC.zip"
    )
    folder = f"SDL3-{SDL_VERSION}/lib/x64"
    with ZipFile(archive(url, SDL_SHA256)) as package:
        install(DEPS / "sdl3/SDL3.lib", package.read(f"{folder}/SDL3.lib"))
        install(ROOT / "build/SDL3.dll", package.read(f"{folder}/SDL3.dll"))


STB_LIBRARIES = ("stb_image", "stb_image_resize2", "stb_image_write")


def linux_stb(vendor: Path, dest: Path, target: str) -> None:
    """Odin's Linux releases ship STB as C sources. Never modify ODIN_ROOT."""
    cc, ar = ["cc"], ["ar"]
    if target != host_target():
        arch = "aarch64" if target == "linux_arm64" else "x86_64"
        cc = ["zig", "cc", "-target", f"{arch}-linux-gnu"]
        ar = ["zig", "ar"]

    for name in STB_LIBRARIES:
        source = vendor / "stb/src" / f"{name}.c"
        header = source.with_suffix(".h")
        lib = dest / "stb/lib" / f"{name}.a"
        if lib.exists() and lib.stat().st_mtime_ns >= max(
            source.stat().st_mtime_ns, header.stat().st_mtime_ns
        ):
            continue
        with TemporaryDirectory() as work:
            obj = Path(work) / f"{name}.o"
            output = Path(work) / lib.name
            subprocess.run([*cc, "-O2", "-fPIC", "-c", source, "-o", obj], check=True)
            subprocess.run([*ar, "rcs", output, obj], check=True)
            install(lib, output.read_bytes())


def check_vendor(vendor: Path, target: str) -> None:
    """Resolve Odin's compile-time STB file checks for the selected target."""
    dest = DEPS / "check" / target
    for package in ("vulkan", "x11/xlib", "stb/image"):
        for source in (vendor / package).glob("*.odin"):
            install(dest / package / source.name, source.read_bytes())

    if target.startswith("linux"):
        linux_stb(vendor, dest, target)
    elif (
        target.startswith("windows") and not (vendor / "stb/lib/stb_image.lib").exists()
    ):
        # Windows import libraries are present in the official Windows release.
        release = archive(
            "https://github.com/odin-lang/Odin/releases/download/dev-2026-12/"
            "odin-windows-amd64-dev-2026-12.zip",
            "d2eb99e47200927217e45a7be8de807178bf635111ff43041795290fa2ddaea8",
        )
        with ZipFile(release) as package:
            for name in STB_LIBRARIES:
                path = f"stb/lib/{name}.lib"
                install(dest / path, package.read(f"dist/vendor/{path}"))
    else:
        for name in STB_LIBRARIES:
            path = (
                f"stb/lib/darwin/{name}.a"
                if target.startswith("darwin")
                else f"stb/lib/{name}.lib"
            )
            install(dest / path, (vendor / path).read_bytes())


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--target", choices=WGPU_TARGETS, help="Odin target (defaults to host)"
    )
    parser.add_argument(
        "--check-vendor",
        action="store_true",
        help="Prepare a target-specific vendor collection for odin check",
    )
    args = parser.parse_args()
    if args.check_vendor and not args.target:
        parser.error("--check-vendor requires --target")
    target = args.target or host_target()
    if target not in WGPU_TARGETS:
        parser.error(f"unsupported target {target}")
    vendor = vendor_bindings()
    wgpu_library(target)
    if args.check_vendor or (target == host_target() and target.startswith("linux")):
        check_vendor(vendor, target)
    if target.startswith("windows"):
        windows_sdl()
    print(f"Prepared wgpu-native {WGPU_VERSION} and SDL3 bindings for {target}")


if __name__ == "__main__":
    main()
