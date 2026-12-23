#!/usr/bin/env -S uv run --script
# /// script
# requires-python = ">=3.15"
# dependencies = ["pillow==12.2.0", "resvg-py==0.5.0"]
# ///
"""Run independent generators concurrently and track their local Python imports."""

import ast
import sys
from concurrent.futures import ThreadPoolExecutor
from functools import cache
from pathlib import Path

from incremental import Build, locked_build

TOOLS = Path("tools")
ASSETS = Path("assets")
REEF = Path("build/reef")
MODELS = {
    "ocean": ["reef", "grove"],
    "fauna": ["wildlife"],
    "characters": ["characters", "lens"],
    "mermaids": ["cora", "lila"],
    "whale": ["whale"],
    "leviathan": ["leviathan"],
    "fish": ["fish"],
    "manta": ["manta"],
    "turtle": ["turtle"],
}
DATA = {
    "ocean": ["chart.json", "fauna.json"],
    "fauna": ["fauna.json"],
    "hud": [
        "fonts/Nunito.ttf",
        "ui/basin.png",
        "ui/title.png",
        "ui/treasures.png",
        "ui/symbols.svg",
    ],
}


@cache
def imports(script: Path) -> set[Path]:
    sources = {script}
    for node in ast.parse(script.read_bytes()).body:
        if isinstance(node, ast.Import):
            modules = [alias.name for alias in node.names]
        elif isinstance(node, ast.ImportFrom) and node.module:
            modules = [node.module]
        else:
            continue
        for module in modules:
            path = TOOLS / f"{module}.py"
            if path.is_file():
                sources.update(imports(path))
    return sources


def meshes() -> list[Path]:
    return [ASSETS / f"{name}.mesh" for names in MODELS.values() for name in names]


def reef_files() -> list[Path]:
    sections = REEF / "sections"
    return [sections, *(REEF / name for name in sections.read_text().splitlines())]


def generate(build: Build) -> None:
    def bake(name: str) -> None:
        script = TOOLS / f"{name}.py"
        inputs = [*imports(script), *(ASSETS / path for path in DATA.get(name, []))]
        outputs = [ASSETS / f"{part}.mesh" for part in MODELS.get(name, [])]
        if name == "hud":
            inputs.append(TOOLS / "generate_assets.py")
            outputs.append(ASSETS / "interface.atlas")

        def run() -> None:
            build.run(
                [
                    sys.executable,
                    "-B",
                    "-X",
                    "pycache_prefix=build/no-cache",
                    str(script),
                ]
            )

        build.step(
            name,
            inputs,
            (lambda: outputs + reef_files()) if name == "ocean" else outputs,
            run,
            [sys.version],
        )

    with ThreadPoolExecutor(max_workers=8) as pool:
        list(pool.map(bake, [*MODELS, "hud"]))


if __name__ == "__main__":
    with locked_build() as build:
        generate(build)
