#!/usr/bin/env -S uv run --script
# /// script
# requires-python = ">=3.12"
# ///
"""Build from the checkout root without modifying the installed Odin tree."""

import argparse
import os
import platform
import shutil
import subprocess
from pathlib import Path
from tempfile import TemporaryDirectory

from incremental import Build, locked_build
from prepare import host_target


def sources(*, web: bool = False) -> list[Path]:
    paths = [Path("assets/chart.json"), Path("assets/fauna.json")]
    paths.extend(Path("src").rglob("*.wgsl"))
    for source in Path("src").rglob("*.odin"):
        if source.stem.endswith("_js") and not web:
            continue
        if web and (
            source.stem.endswith("_darwin")
            or source.read_bytes().startswith(b"#+build !js")
        ):
            continue
        paths.append(source)
    return paths


def compile_odin(
    build: Build,
    command: list[str],
    output: Path,
    inputs: list[Path],
    *,
    web_path: str | None = None,
) -> None:
    env = os.environ.copy()
    if web_path:
        env["PATH"] = web_path
    tools = ["odin"]
    if web_path:
        tools.append("wasm-ld")
    elif platform.system() != "Windows":
        tools.append("ld")
    for tool in tools:
        executable = shutil.which(tool, path=env["PATH"])
        if not executable:
            raise SystemExit(f"Missing tool: {tool}")
        inputs.append(Path(executable).resolve())
    for directory in ("wgpu", "sdl3"):
        inputs.extend(Path(".deps", directory).rglob("*.odin"))
    if not web_path:
        inputs.extend(Path(".deps/wgpu/lib").rglob("*.a"))
    inputs.extend([Path("tools/build.py"), Path("mise.toml")])

    def compile_binary() -> None:
        with TemporaryDirectory(dir="build") as directory:
            binary = Path(directory) / output.name
            build.run([*command, f"-out:{binary}"], env=env)
            binary.replace(output)

    build.step(str(output), inputs, [output], compile_binary, [host_target(), *command])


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
    if args.command in ("bake-web", "dev-build"):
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
    if args.command == "bake-web":
        subprocess.run(["build/bake-web"], check=True)


if __name__ == "__main__":
    main()
