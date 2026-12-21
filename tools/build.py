#!/usr/bin/env -S uv run --script
# /// script
# requires-python = ">=3.12"
# ///
"""Build from the checkout root without modifying the installed Odin tree."""

import argparse
import platform
import subprocess
from pathlib import Path

from prepare import host_target


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "command", choices=["build", "test", "test-gpu", "check", "profile", "bake-web"]
    )
    parser.add_argument("--target")
    args = parser.parse_args()
    Path("build").mkdir(exist_ok=True)
    gpu_test = args.command == "test-gpu"
    profile = args.command == "profile"
    if profile and platform.system() != "Darwin":
        parser.error("The Metal profiling suite requires macOS.")
    action = "test" if gpu_test or profile else args.command
    if args.command == "bake-web":
        action = "build"
    package = "src/gpu" if gpu_test else "src"
    command = [
        "odin",
        action,
        package,
        "-collection:deps=.deps",
        "-vet",
        "-strict-style",
    ]
    if args.target:
        if args.command != "check":
            parser.error("--target is only supported for check")
        subprocess.run(
            [
                "uv",
                "run",
                "--script",
                "tools/prepare.py",
                "--target",
                args.target,
                "--check-vendor",
            ],
            check=True,
        )
        command.append(f"-target:{args.target}")
    if args.target or platform.system() == "Linux":
        command.append(f"-collection:vendor=.deps/check/{args.target or host_target()}")
    if args.command == "build":
        binary = "moon.exe" if platform.system() == "Windows" else "moon"
        command += ["-o:speed", f"-out:build/{binary}"]
    if args.command == "bake-web":
        Path("build/web-raw").mkdir(exist_ok=True)
        command += ["-o:speed", "-define:MOON_BAKE_WEB=true", "-out:build/bake-web"]
    if action == "test":
        command += [
            "-o:speed",
            "-define:ODIN_TEST_ALWAYS_REPORT_MEMORY=true",
            "-define:ODIN_TEST_FAIL_ON_BAD_MEMORY=true",
            "-define:ODIN_TEST_THREADS=1",
        ]
    if profile:
        # A separate polling test runner would inflate process CPU time.
        command += [
            "-define:MOON_PROFILE=true",
            "-define:ODIN_TEST_INLINE=true",
            "-define:ODIN_TEST_NAMES=main.profile_replays",
            "-out:build/profile",
        ]
    if platform.system() == "Darwin" and not args.target:
        libs = subprocess.check_output(
            ["pkg-config", "--libs-only-L", "sdl3"], text=True
        )
        if libs.strip():
            command.append(f"-extra-linker-flags:{libs.strip()}")
    subprocess.run(command, check=True)
    if args.command == "bake-web":
        subprocess.run(["build/bake-web"], check=True)


if __name__ == "__main__":
    main()
