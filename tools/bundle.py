#!/usr/bin/env -S uv run --script
# /// script
# requires-python = ">=3.12"
# ///
"""Package the compiled Apple Silicon game as a self-contained macOS app."""

import argparse
import platform
import plistlib
import shutil
import subprocess
from pathlib import Path
from tempfile import TemporaryDirectory

ROOT = Path(__file__).resolve().parents[1]
BUILD = ROOT / "build"
TITLE = "Лунная нить"
APP = BUILD / f"{TITLE}.app"
FRAMEWORKS = "@executable_path/../Frameworks"


def install_sdl(executable: Path, contents: Path) -> Path:
    links = subprocess.check_output(["otool", "-L", executable], text=True)
    names = [line.strip().split(" (")[0] for line in links.splitlines()[1:]]
    linked = next(name for name in names if Path(name).name.startswith("libSDL3."))
    source = Path(linked)
    if not source.is_absolute():
        libdir = subprocess.check_output(
            ["pkg-config", "--variable=libdir", "sdl3"], text=True
        ).strip()
        source = Path(libdir) / source.name
    library = contents / "Frameworks" / source.name
    library.parent.mkdir()
    shutil.copyfile(source, library)
    library.chmod(0o755)
    local = f"@rpath/{library.name}"
    subprocess.run(["install_name_tool", "-id", local, library], check=True)

    # Replace Odin's default runpath instead of searching next to the executable.
    commands = subprocess.check_output(["otool", "-l", executable], text=True)
    paths = ["-add_rpath", FRAMEWORKS]
    if "path @loader_path (offset" in commands:
        paths = ["-rpath", "@loader_path", FRAMEWORKS]
    subprocess.run(
        ["install_name_tool", *paths, "-change", linked, local, executable],
        check=True,
    )
    return library


def create_icon(png: Path, resources: Path, scratch: Path) -> str:
    iconset = scratch / "Moon.iconset"
    iconset.mkdir()
    for points in (16, 32, 128, 256, 512):
        for scale, suffix in ((1, ""), (2, "@2x")):
            pixels = str(points * scale)
            target = iconset / f"icon_{points}x{points}{suffix}.png"
            subprocess.run(
                ["sips", "-z", pixels, pixels, png, "--out", target],
                stdout=subprocess.DEVNULL,
                check=True,
            )
    icon = resources / "Moon.icns"
    subprocess.run(["iconutil", "-c", "icns", iconset, "-o", icon], check=True)
    return icon.name


def build_app(binary: Path, scratch: Path) -> Path:
    app = scratch / APP.name
    contents = app / "Contents"
    executable = contents / "MacOS" / "moon"
    executable.parent.mkdir(parents=True)
    shutil.copyfile(binary, executable)
    executable.chmod(0o755)
    library = install_sdl(executable, contents)

    resources = contents / "Resources"
    assets = ROOT / "assets"
    for pattern in ("*.mesh", "audio/*.wav", "textures/*.png", "fonts/OFL.txt"):
        for asset in assets.glob(pattern):
            target = resources / "assets" / asset.relative_to(assets)
            target.parent.mkdir(parents=True, exist_ok=True)
            shutil.copyfile(asset, target)
    shutil.copyfile(ROOT / ".deps/sdl3/LICENSE.txt", resources / "SDL3-LICENSE.txt")

    info = {
        "CFBundleDevelopmentRegion": "ru",
        "CFBundleDisplayName": TITLE,
        "CFBundleExecutable": executable.name,
        "CFBundleIdentifier": "games.moonthread.prototype",
        "CFBundleInfoDictionaryVersion": "6.0",
        "CFBundleName": TITLE,
        "CFBundlePackageType": "APPL",
        "CFBundleShortVersionString": "0.1.0",
        "CFBundleVersion": "1",
        "LSApplicationCategoryType": "public.app-category.adventure-games",
        "NSHighResolutionCapable": True,
    }
    png = assets / "icon.png"
    if png.is_file():
        info["CFBundleIconFile"] = create_icon(png, resources, scratch)
    (contents / "Info.plist").write_bytes(plistlib.dumps(info))

    for item in (library, app):
        subprocess.run(["codesign", "--force", "--sign", "-", item], check=True)
    subprocess.run(["codesign", "--verify", "--deep", "--strict", app], check=True)
    return app


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--binary", type=Path, default=BUILD / "moon")
    args = parser.parse_args()
    if platform.system() != "Darwin":
        parser.error("The app bundle requires macOS and the Xcode command line tools.")
    if not args.binary.is_file() or not (ROOT / "assets/hud.mesh").is_file():
        parser.error("Run mise run build before packaging.")
    subprocess.run(["lipo", args.binary, "-verify_arch", "arm64"], check=True)
    BUILD.mkdir(exist_ok=True)
    with TemporaryDirectory(dir=BUILD) as directory:
        scratch = Path(directory)
        staged = build_app(args.binary, scratch)
        if APP.exists():
            APP.rename(scratch / "previous.app")
        staged.rename(APP)
    print(APP)


if __name__ == "__main__":
    main()
