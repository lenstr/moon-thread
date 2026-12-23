#!/usr/bin/env -S uv run --script
# /// script
# requires-python = ">=3.12"
# ///
"""Package the compiled Apple Silicon game as a self-contained macOS app."""

import argparse
import json
import os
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
    patterns = (
        "*.mesh",
        "interface.atlas",
        "audio/*.wav",
        "audio/voices/*.wav",
        "textures/*.png",
        "fonts/OFL.txt",
    )
    for pattern in patterns:
        for asset in assets.glob(pattern):
            if asset.name == "hud.mesh":
                continue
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
        "CFBundleShortVersionString": "0.3.0",
        "CFBundleVersion": "3",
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


def verify_app(app: Path, binary: Path) -> None:
    """Compare the signed bundle outside the checkout with the local renderer."""
    executable = app / "Contents" / "MacOS" / "moon"
    voices = Path("assets/audio/voices")
    for animal in json.loads((ROOT / "assets/fauna.json").read_text()):
        filename = voices / (animal["id"] + ".wav")
        bundled = app / "Contents/Resources" / filename
        if (ROOT / filename).read_bytes() != bundled.read_bytes():
            raise RuntimeError(f"Different bundled voice at {filename}")
    print("Verified bundled recordings for the full field guide")
    cases = (
        ("title", "--title", 0),
        ("hud", "--replay", 117),
        ("mermaids", "--replay", 355),
        ("ice-duet", "--duet=4", 89),
        ("palace", "--duet=21", 89),
        ("bedtime", "--bedroom", 555),
        ("night", "--replay", 7200),
        ("lens", "--lens=1", 105),
        ("sea-dragon", "--lens=30", 105),
        ("sea-dragon-story", "--story=30", 57),
        ("ice-arches", "--observe=23", 0),
        ("abyss", "--deep", 2750),
        ("expedition", "--wander", 2480),
    )
    env = {**os.environ, "MTL_DEBUG_LAYER": "1"}
    with TemporaryDirectory() as directory:
        work = Path(directory)
        for label, route, tick in cases:
            reference = work / f"{label}-local.png"
            packaged = work / f"{label}-bundle.png"
            options = [
                "--headless",
                route,
                f"--frame={tick}",
                "--width=1216",
                "--height=684",
            ]
            states = []
            for command, output, cwd in (
                (binary.resolve(), reference, ROOT),
                (executable, packaged, work),
            ):
                data = subprocess.check_output(
                    [command, *options, f"--shot={output}"], cwd=cwd, env=env, text=True
                )
                state = json.loads(data)
                # The frame arena includes alignment padding local to each process.
                peak = state.pop("frame_arena_peak")
                if not 0 < peak <= 16384:
                    raise RuntimeError(f"Unexpected frame storage at {label}: {peak}")
                states.append(state)
            if (
                states[0] != states[1]
                or reference.read_bytes() != packaged.read_bytes()
            ):
                # Keep the actual pair for diagnosis. A second run on the
                # same GPU can round a boundary pixel the other way.
                proof = BUILD / "bundle-checks" / label
                proof.mkdir(parents=True, exist_ok=True)
                for image, snapshot in zip((reference, packaged), states, strict=True):
                    shutil.copyfile(image, proof / image.name)
                    (proof / f"{image.stem}.json").write_text(
                        json.dumps(snapshot, indent=2)
                    )
                reason = "gameplay" if states[0] != states[1] else "image"
                raise RuntimeError(
                    f"Different bundled {reason} at {label}. Compare {proof}"
                )
            print(f"Verified bundle at {label}, tick {tick}")
            if label == "hud":
                # Live counters vary, so require a visible change on this tick.
                panel = work / "performance.png"
                subprocess.run(
                    [executable, *options, "--stats", f"--shot={panel}"],
                    cwd=work,
                    env=env,
                    check=True,
                    stdout=subprocess.DEVNULL,
                )
                if panel.read_bytes() == packaged.read_bytes():
                    raise RuntimeError("Missing performance panel in the bundled game")
                print("Verified the bundled performance panel")


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--binary", type=Path, default=BUILD / "moon")
    parser.add_argument("--verify", action="store_true", help=verify_app.__doc__)
    args = parser.parse_args()
    if platform.system() != "Darwin":
        parser.error("The app bundle requires macOS and the Xcode command line tools.")
    required = (
        args.binary,
        ROOT / "assets/interface.atlas",
    )
    if not all(path.is_file() for path in required):
        parser.error("Run mise run build before packaging.")
    subprocess.run(["lipo", args.binary, "-verify_arch", "arm64"], check=True)
    BUILD.mkdir(exist_ok=True)
    with TemporaryDirectory(dir=BUILD) as directory:
        scratch = Path(directory)
        staged = build_app(args.binary, scratch)
        if args.verify:
            verify_app(staged, args.binary)
        if APP.exists():
            APP.rename(scratch / "previous.app")
        staged.rename(APP)
    print(APP)


if __name__ == "__main__":
    main()
