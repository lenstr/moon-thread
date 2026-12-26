#!/usr/bin/env -S uv run --script
# /// script
# requires-python = ">=3.12"
# ///
"""Build from the checkout root without modifying the installed Odin tree."""

import argparse
import platform
import subprocess
from pathlib import Path

from incremental import locked_build
from odin_build import compile_odin, native_command, sources


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "command",
        choices=[
            "build",
            "dev-build",
            "test",
            "test-gpu",
            "check",
            "profile",
            "bake-web",
        ],
    )
    parser.add_argument("--target")
    args = parser.parse_args()
    Path("build").mkdir(exist_ok=True)
    gpu_test = args.command == "test-gpu"
    profile = args.command == "profile"
    if profile and platform.system() != "Darwin":
        parser.error("The Metal profiling suite requires macOS.")
    action = "test" if gpu_test or profile else args.command
    if args.command in ("bake-web", "build", "dev-build", "profile"):
        from web_bake import bake, compile_baker

        with locked_build() as build:
            compile_baker(build)
            bake(build, native=args.command != "bake-web")
        if args.command == "bake-web":
            return
    if args.command == "dev-build":
        action = "build"
    package = "src/gpu" if gpu_test else "src"
    command = native_command(action, package, args.target)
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
    if args.command in ("build", "dev-build"):
        binary = "moon"
        command.append("-o:speed")
        if args.command == "dev-build":
            binary += "-dev"
            command.append("-use-separate-modules")
        if platform.system() == "Windows":
            binary += ".exe"
        with locked_build() as build:
            compile_odin(build, command, Path("build", binary), sources())
        return
    subprocess.run(command, check=True)


if __name__ == "__main__":
    main()
