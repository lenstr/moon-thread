#!/usr/bin/env -S uv run --script
# /// script
# requires-python = ">=3.15"
# ///
"""Measure complete mise commands in disposable copies with dependencies installed."""

import argparse
import os
import shutil
import subprocess
import tarfile
import time
from pathlib import Path
from tempfile import TemporaryDirectory

EDITS = {
    "odin": ("src/captions.odin", "Где звенит", "Там звенит"),
    "wgsl": ("src/post.wgsl", "36.;", "37.;"),
    "css": ("web/style.css", "", "body { opacity: .99; }\n"),
    "fish": ("tools/fish.py", "0xD5F9FF", "0xD6F9FF"),
}


def checkout(root: Path, *, baseline: bool = False) -> None:
    shutil.copytree(".deps", root / ".deps")
    folders = ["tools", "assets", "src", "web", "pwa"]
    if baseline:
        command = ["git", "archive", "e9bf134", "mise.toml", *folders]
        with subprocess.Popen(command, stdout=subprocess.PIPE) as archive:
            with tarfile.open(fileobj=archive.stdout, mode="r|") as files:
                files.extractall(root, filter="data")
            if archive.wait():
                raise RuntimeError("Cannot export the original build")
        return
    for folder in folders:
        shutil.copytree(
            folder,
            root / folder,
            ignore=shutil.ignore_patterns("__pycache__", "*.mesh", "*.atlas"),
        )
    shutil.copyfile("mise.toml", root / "mise.toml")


def edit(root: Path, label: str) -> None:
    name, before, after = EDITS[label]
    path = root / name
    original = path.read_text()
    assert before in original
    path.write_text(original.replace(before, after, 1))


def run(root: Path, task: str) -> float:
    start = time.perf_counter()
    subprocess.run(
        ["mise", "run", task],
        cwd=root,
        env={**os.environ, "MISE_TRUSTED_CONFIG_PATHS": str(root)},
        check=True,
    )
    return time.perf_counter() - start


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--baseline", action="store_true", help="Measure the original e9bf134 tree"
    )
    parser.add_argument("tasks", nargs="*")
    args = parser.parse_args()
    native = "build" if args.baseline else "dev-build"
    Path("build").mkdir(exist_ok=True)
    for task in args.tasks or [native, "web-build"]:
        with TemporaryDirectory(dir="build") as directory:
            root = Path(directory).resolve()
            checkout(root, baseline=args.baseline)
            for label in ("clean", "repeat", *EDITS):
                if label in EDITS:
                    edit(root, label)
                elapsed = run(root, task)
                print(f"{task} {label} {elapsed:.3f} s", flush=True)


if __name__ == "__main__":
    main()
