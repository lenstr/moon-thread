"""Bake full-precision native buffers and compact web assets with the same Odin tool."""

import json
import sys
from pathlib import Path
from tempfile import TemporaryDirectory

from generate_assets import meshes, reef_files
from incremental import Build
from odin_build import compile_odin, native_command
from prepare import install

NATIVE = Path("build/scene")
RAW = Path("build/web-raw")
BAKER = Path("build/bake-web")

# bake_web shares package main with the game. Track the geometry, collision,
# initializers, model constants, and GPU layouts it consumes, not the menus,
# input, audio, or embedded shaders. Keep this list with the bake entry point.
BAKE_SOURCES = (
    "main",
    "bake",
    "mesh",
    "mesh_codec",
    "vertex_parts",
    "web_geometry",
    "reef_codec",
    "reef_plants",
    "reef_sand",
    "camera",
    "game",
    "explore",
    "fauna",
    "mermaids",
    "choirs",
    "city",
    "bedtime",
    "scene",
    "school",
    "secrets",
    "gpu/actors",
    "gpu/material",
    "gpu/mips",
    "gpu/mobile",
    "gpu/renderer",
    "gpu/swarm",
    "gpu/visibility",
)
MATERIALS = ("knit", "basalt", "sand")
SCENE = ("geometry", "terrain", "indices", "plants")


def geometry_files(root: Path) -> list[Path]:
    index = root / "parts.json"
    parts = json.loads(index.read_bytes())
    return [
        index,
        *(root / name for name in SCENE),
        *(root / part["name"] for part in parts),
    ]


def compile_baker(build: Build) -> None:
    command = native_command("build", "src")
    command += ["-o:speed", "-define:MOON_BAKE_WEB=true"]
    if sys.platform == "darwin":
        command.append("-use-separate-modules")
    inputs = [Path("src", name + ".odin") for name in BAKE_SOURCES]
    inputs.extend(
        [
            Path("assets/chart.json"),
            Path("assets/fauna.json"),
            Path("tools/web_bake.py"),
        ]
    )
    compile_odin(build, command, BAKER, inputs)


def bake(build: Build, *, native: bool = False) -> None:
    NATIVE.mkdir(parents=True, exist_ok=True)
    directory = NATIVE if native else RAW
    name = "native" if native else "geometry"

    def outputs(root: Path) -> list[Path]:
        if native:
            return [root / part for part in (*SCENE, "vertices")]
        return geometry_files(root)

    def geometry() -> None:
        # The baker writes relative to its working directory. Publish only
        # complete, validated buffers and retain unchanged files byte-for-byte.
        with TemporaryDirectory(dir="build") as temporary:
            work = Path(temporary)
            (work / "assets").symlink_to(Path("assets").resolve())
            output = work / directory
            output.mkdir(parents=True)
            if not native:
                (work / "build/reef").symlink_to(Path("build/reef").resolve())
            build.run([str(BAKER.resolve()), name], cwd=work)
            for path in outputs(output):
                target = directory / path.name
                if native:
                    path.replace(target)
                else:
                    install(target, path.read_bytes())

    inputs = [BAKER, *meshes()]
    if not native:
        inputs.extend(reef_files())
    build.step(
        name,
        inputs,
        lambda: outputs(directory),
        geometry,
    )
    for index, material in enumerate(MATERIALS):
        target = NATIVE / f"material-{index}"
        build.step(
            target.name,
            [BAKER, Path(f"assets/textures/{material}.png")],
            [target],
            lambda target=target: build.run([str(BAKER), target.name]),
        )
