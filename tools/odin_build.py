"""Common Odin compiler flags and incremental binary publication."""

import os
import platform
import shutil
import subprocess
from pathlib import Path
from tempfile import TemporaryDirectory

from incremental import Build
from prepare import host_target


def sources(*, web: bool = False) -> list[Path]:
    paths = [Path("assets/chart.json"), Path("assets/fauna.json")]
    paths.extend(Path("src").rglob("*.wgsl"))
    for source in Path("src").rglob("*.odin"):
        if source.stem.endswith("_js") and not web:
            continue
        if web and (
            source.stem.endswith("_darwin")
            or source.read_bytes().startswith((b"#+build !js", b"#+build darwin"))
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
    inputs.append(Path("tools/odin_build.py"))
    if not web_path and output.is_file() and not os.access(output, os.X_OK):
        build.steps.pop(str(output), None)

    def compile_binary() -> None:
        with TemporaryDirectory(dir="build") as directory:
            binary = Path(directory) / output.name
            build.run([*command, f"-out:{binary}"], env=env)
            binary.replace(output)

    build.step(str(output), inputs, [output], compile_binary, [host_target(), *command])


def native_command(action: str, package: str, target: str | None = None) -> list[str]:
    flags = [
        "odin",
        action,
        package,
        "-collection:deps=.deps",
        "-vet",
        "-strict-style",
    ]
    if target or platform.system() == "Linux":
        flags.append(f"-collection:vendor=.deps/check/{target or host_target()}")
    if platform.system() == "Darwin" and not target:
        libs = subprocess.check_output(
            ["pkg-config", "--libs-only-L", "sdl3"], text=True
        )
        if libs.strip():
            flags.append(f"-extra-linker-flags:{libs.strip()}")
    return flags
