#!/usr/bin/env -S uv run --script
# /// script
# requires-python = ">=3.15"
# ///
"""Exercise real mise builds, including failures, entirely in disposable copies."""

import hashlib
import json
import os
import re
import subprocess
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
from tempfile import TemporaryDirectory

from measure_build import EDITS, checkout, edit


def run(root: Path, task: str, *, fail: bool = False) -> list[str]:
    result = subprocess.run(
        ["mise", "run", task],
        check=False,
        cwd=root,
        env={**os.environ, "MISE_TRUSTED_CONFIG_PATHS": str(root), "NO_COLOR": "1"},
        stdout=subprocess.PIPE,
        stderr=subprocess.STDOUT,
        text=True,
    )
    if bool(result.returncode) != fail:
        raise RuntimeError(result.stdout)
    steps = re.findall(r"Built (\S+) in [\d.]+s", result.stdout)
    print(
        task, "failed as expected" if fail else "OK", len(steps), steps[:6], flush=True
    )
    return steps


def digest(path: Path) -> str:
    with path.open("rb") as stream:
        return hashlib.file_digest(stream, "sha256").hexdigest()


def snapshot(root: Path) -> dict[str, str]:
    files = list((root / "assets").glob("*.mesh"))
    files.append(root / "assets/interface.atlas")
    files.extend((root / "build/scene").glob("material-*"))
    for folder in ("reef", "web-raw", "web"):
        files.extend(
            path for path in (root / "build" / folder).rglob("*") if path.is_file()
        )
    return {str(path.relative_to(root)): digest(path) for path in files}


def check_edits(root: Path) -> None:
    run(root, "web-build")
    run(root, "dev-build")
    assert not run(root, "web-build")
    assert not run(root, "dev-build")
    site = root / "build/web"
    wasm = site / "game.wasm"
    moon = root / "build/moon-dev"
    for label in ("odin", "wgsl"):
        old = digest(wasm)
        native = digest(moon)
        edit(root, label)
        assert run(root, "web-build") == ["build/wasm/web/game.wasm"]
        assert digest(wasm) != old
        assert run(root, "dev-build") == ["build/moon-dev"]
        assert digest(moon) != native
    edit(root, "css")
    obsolete = root / "web/obsolete.js"
    obsolete.write_text("// temporary")
    assert not run(root, "web-build")
    assert (site / "style.css").read_bytes() == (root / "web/style.css").read_bytes()
    assert (site / obsolete.name).exists()
    obsolete.unlink()
    assert not run(root, "dev-build")
    fish = root / "tools/fish.py"
    modified = fish.stat().st_mtime_ns
    edit(root, "fish")
    os.utime(fish, ns=(modified, modified))
    assert set(run(root, "web-build")) == {"fish", "geometry", "pack/grove"}
    assert not (site / obsolete.name).exists()
    scene = root / "build/scene"
    previous = digest(scene / "vertices")
    assert run(root, "dev-build") == ["native"]
    assert digest(scene / "vertices") != previous
    assert not run(root, "dev-build")
    expected = digest(scene / "indices")
    (scene / "indices").write_bytes(b"partial")
    assert run(root, "dev-build") == ["native"]
    assert digest(scene / "indices") == expected


def check_recovery(root: Path) -> None:
    build = root / "build"
    original = snapshot(root)
    (build / "web-shared/assets/voice-Crab.bin").unlink()
    (build / "web/assets.json").write_text("bad")
    (build / "web/game.wasm").unlink()
    (build / "web-raw/parts.json").write_text("{")
    (root / "assets/lens.mesh").unlink()
    (build / "reef/reef-banks").unlink()
    steps = run(root, "web-build")
    assert set(steps) == {"pack/voice-Crab", "geometry", "characters", "ocean"}
    assert snapshot(root) == original
    # Abort after replacing an output. Returning to the previous input must
    # not let its old cache entry certify the interrupted write.
    fish = root / "tools/fish.py"
    source = fish.read_text()
    fish.write_text(
        source
        + '\nPath("assets/fish.mesh").write_bytes(b"partial")\nraise KeyboardInterrupt\n'
    )
    run(root, "assets", fail=True)
    assert (root / "assets/fish.mesh").read_bytes() == b"partial"
    fish.write_text(source)
    with ThreadPoolExecutor(max_workers=2) as pool:
        first, second = pool.map(
            lambda task: run(root, task), ["dev-build", "web-build"]
        )
    assert first + second == ["fish"]
    assert snapshot(root) == original
    voices = root / "assets/audio/voices.json"
    original_roles = voices.read_bytes()
    roles = json.loads(original_roles)
    roles["roles"]["Crab"]["web_integrity"] = "sha256-invalid"
    voices.write_text(json.dumps(roles))
    run(root, "web-build", fail=True)
    voices.write_bytes(original_roles)
    assert not run(root, "web-build")
    shared = root / "tools/characters.py"
    shared.write_text(shared.read_text() + "\n# shared input\n")
    steps = run(root, "web-build")
    assert set(steps) == {
        "characters",
        "fauna",
        "fish",
        "turtle",
        "whale",
        "manta",
        "mermaids",
        "leviathan",
    }
    assert snapshot(root) == original


def check_release(root: Path) -> None:
    build = root / "build"
    fast = digest(build / "web/game.wasm")
    assert set(run(root, "pages")) == {"build/wasm/web-release/game.wasm", "pages"}
    release = digest(build / "web-release/game.wasm")
    assert fast != release
    assert digest(build / "pages/game.wasm") == release
    assert digest(build / "web/game.wasm") == fast
    assert not run(root, "pages")
    worker = build / "pages/sw.js"
    version = digest(worker)
    worker.unlink()
    assert run(root, "pages") == ["pages"]
    assert digest(worker) == version
    assert not run(root, "web-build")


def main() -> None:
    Path("build").mkdir(exist_ok=True)
    with TemporaryDirectory(dir="build") as directory:
        root = Path(directory).resolve()
        checkout(root)
        check_edits(root)
        check_recovery(root)
        check_release(root)
        with TemporaryDirectory(dir="build") as clean_directory:
            clean = Path(clean_directory).resolve()
            checkout(clean)
            for label in EDITS:
                edit(clean, label)
            run(clean, "web-build")
            assert snapshot(root) == snapshot(clean)
    print("Incremental and clean outputs match.")


if __name__ == "__main__":
    main()
