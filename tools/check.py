#!/usr/bin/env -S uv run --script
# /// script
# requires-python = ">=3.15"
# ///
"""Choose local checks from the complete worktree diff, including new files."""

import argparse
import json
import os
import shlex
import subprocess
from pathlib import Path

# Rules are additive. A mixed commit must still test every affected boundary.
GROUPS = {
    "verify": {
        "tools/verify.py",
        "src/performance.odin",
        "src/pacing.odin",
        "src/gpu/renderer.odin",
        "src/gpu/pipeline.odin",
        "src/gpu/draw.odin",
    },
    "verify-fauna": {
        "assets/fauna.json",
        "src/fauna.odin",
        "src/lens.odin",
        "src/lens_scene.odin",
        "tools/fauna.py",
        "tools/sea_shapes.py",
        "tools/fauna_gallery.html",
    },
    "verify-voices": {
        "assets/audio/voices.json",
        "tools/record_voices.py",
        "tools/web_audio.py",
        "web/voices.js",
        "tools/verify_fauna.py",
    },
    "verify-build": {
        "mise.toml",
        "tools/build.py",
        "tools/web_build.py",
        "tools/web_bake.py",
        "tools/generate_assets.py",
        "tools/incremental.py",
        "tools/odin_build.py",
        "tools/prepare.py",
        "tools/verify_build.py",
    },
    "verify-pwa": {
        "tools/pages.py",
        "tools/check_pages.py",
        "tools/verify_pwa.py",
        "tools/web_audio.py",
        "tools/web_assets.py",
        "tools/web_images.py",
        "web/main.js",
        "web/engine.js",
        "src/assets_js.odin",
        "Dockerfile",
        ".dockerignore",
        ".github/workflows/pages.yml",
    },
    "verify-web": {
        "web/engine.js",
        "web/main.js",
        "web/audio.js",
        "web/journal.js",
        "web/voices.js",
        "src/journal.odin",
        "src/journal_js.odin",
        "src/web_js.odin",
        "src/assets_js.odin",
        "tools/verify_web.py",
        "src/gpu/backend_js.odin",
        "src/gpu/renderer.odin",
        "src/gpu/pipeline.odin",
        "src/gpu/draw.odin",
        "tools/web_firefox.py",
        "tools/web_checks.py",
    },
    "verify-mobile": {
        "web/touch.js",
        "web/touch.css",
        "web/style.css",
        "web/index.html",
        "web/controls.js",
        "src/controls.odin",
        "src/input_js.odin",
        "src/interface.odin",
        "src/lens_ui.odin",
        "src/chart_ui.odin",
        "src/encounter_ui.odin",
        "src/gpu/mobile.odin",
        "web/quality.js",
        "assets/chart.json",
        "tools/verify_mobile.py",
    },
    "verify-app": {"src/bundle_darwin.odin", "tools/bundle.py"},
}
MODELS = {
    "src/companion.odin": {"Ray", "Turtle", "Crab"},
    "tools/characters.py": {"Ray", "Jellyfish", "Turtle"},
    "tools/verify_fauna.py": {"Ray", "Turtle", "Crab"},
    "tools/manta.py": {"Manta"},
    "tools/turtle.py": {"Turtle"},
    "tools/whale.py": {"Whale"},
    "tools/fish.py": {"Fish"},
}


def changed_files(base: str) -> set[str]:
    # Report both ends of a rename so moving a file cannot drop its checks.
    commands = [
        ["diff", "--name-only", "--no-renames", "-z", base, "--"],
        ["ls-files", "--others", "--exclude-standard", "-z"],
    ]
    paths = set()
    for command in commands:
        names = subprocess.check_output(["git", *command]).split(b"\0")
        paths.update(os.fsdecode(name) for name in names if name)
    return paths


def selection(
    paths: set[str], extra: set[str], *, also: tuple[str, ...] = ()
) -> tuple[set[str], set[str]]:
    tasks = {task for task, files in GROUPS.items() if paths & files}
    tasks.update(also)
    models = extra.copy()
    if any(p.startswith("pwa/") for p in paths):
        tasks.add("verify-pwa")
    if any(p.startswith("assets/audio/voices/") for p in paths):
        tasks.add("verify-voices")
    if any(p.startswith("src/gpu/") or p.endswith(".wgsl") for p in paths):
        tasks.add("test-gpu")
    if paths & {"tools/check.py", "tools/test_check.py"}:
        tasks.add("check-rules")

    # Use the same model-to-module mapping as the baker, including helpers
    # shared by all species in one family.
    if any(p.startswith("tools/") for p in paths):
        from fauna import SCULPTORS

        for name, sculpt in SCULPTORS.items():
            if f"tools/{sculpt.__module__}.py" in paths:
                models.add(name)
    for path in paths:
        models.update(MODELS.get(path, set()))
        if path.startswith(("docs/", "references/")) or path.endswith(".md"):
            continue
        if path in {"tools/check.py", "tools/test_check.py"}:
            continue
        if path.endswith("_test.odin"):
            tasks.add("test-gpu" if path.startswith("src/gpu/") else "test")
            continue
        if path.startswith(("src/", "assets/")) and not path.endswith("_js.odin"):
            tasks.add("test")
        if path.startswith("tools/") and path not in {
            "tools/smoke.py",
            "tools/verify_fauna.py",
            "tools/verify_mobile.py",
            "tools/verify_pwa.py",
            "tools/verify_web.py",
            "tools/web_firefox.py",
            "tools/web_checks.py",
            "tools/verify_build.py",
        }:
            tasks.add("test")
        tasks.add("smoke")
    if "verify-fauna" in tasks:
        models.clear()
        tasks.discard("verify-voices")
    if "verify-web" in tasks:
        if paths & {
            "src/game.odin",
            "src/companion.odin",
            "src/tail.odin",
            "src/camera.odin",
        }:
            tasks.add("verify-mobile")
        tasks.discard("smoke")
    if "verify" in tasks:
        tasks.difference_update({"test", "test-gpu"})
    return tasks, models


def commands(tasks: set[str], models: set[str]) -> list[list[str]]:
    # One mise graph shares setup, assets and binaries. Keep the benchmark
    # alone and avoid running two builds of the same output concurrently.
    result = []
    jobs = [[task] for task in sorted(tasks - {"verify"})]
    if models:
        jobs.append(["verify-animal", *sorted(models)])
    if jobs:
        command = ["mise", "run", "-c", "-j", "3"]
        for index, job in enumerate(jobs):
            if index:
                command.append(":::")
            command.extend(job)
        result.append(command)
    if "verify" in tasks:
        result.append(["mise", "run", "verify"])
    return result


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--full", action="store_true", help="Run all full suites")
    parser.add_argument(
        "--base", default="HEAD", help="Compare the working tree with this commit"
    )
    parser.add_argument(
        "--plan", action="store_true", help="Print jobs without running them"
    )
    parser.add_argument(
        "--animal",
        action="append",
        default=[],
        help="Add an animal by its catalogue id",
    )
    parser.add_argument(
        "--also",
        action="append",
        choices=sorted(GROUPS),
        default=[],
        help="Include an additional suite for a cross-cutting change",
    )
    args = parser.parse_args()
    base = subprocess.check_output(
        ["git", "rev-parse", "--verify", "--end-of-options", args.base + "^{commit}"],
        text=True,
    ).strip()
    paths = changed_files(base)
    if args.animal:
        ids = {item["id"] for item in json.loads(Path("assets/fauna.json").read_text())}
        unknown = set(args.animal) - ids
        if unknown:
            parser.error(f"Unknown animals: {sorted(unknown)}")
    suites = (*GROUPS, "check-rules") if args.full else tuple(args.also)
    tasks, models = selection(paths, set(args.animal), also=suites)
    print(f"От {base[:8]} изменено файлов: {len(paths)}", flush=True)
    jobs = [["git", "diff", "--check", base, "--"], *commands(tasks, models)]
    for command in jobs:
        print(shlex.join(command), flush=True)
        if not args.plan:
            result = subprocess.run(command, check=False)
            if result.returncode:
                raise SystemExit(result.returncode)


if __name__ == "__main__":
    main()
