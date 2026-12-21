#!/usr/bin/env -S uv run --script
# /// script
# requires-python = ">=3.15"
# ///
"""Package only runtime assets. Every payload can be served by a static HTTP server."""

import base64
import gzip
import hashlib
import json
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

from prepare import install

WEB = Path("build/web")
RAW = Path("build/web-raw")
SCENE = (
    "geometry",
    "terrain",
    "vertices",
    "indices",
    "plants",
    "material-0",
    "material-1",
    "material-2",
)


def package(path: Path) -> tuple[str, dict[str, int | str]]:
    data = path.read_bytes()
    if not data:
        raise ValueError(f"Empty resource: {path}")
    compressed = gzip.compress(data, compresslevel=6, mtime=0)
    digest = base64.b64encode(hashlib.sha256(compressed).digest()).decode("ascii")
    install(WEB / "assets" / f"{path.name}.gz", compressed)
    return path.name, {
        "size": len(data),
        "download": len(compressed),
        "integrity": f"sha256-{digest}",
    }


def main() -> None:
    sources = [RAW / name for name in SCENE]
    sources.append(Path("assets/performance.atlas"))
    audio = Path("assets/audio")
    clips = json.loads((audio / "production.json").read_text())
    sources.extend(audio / clip["file"] for clip in clips)
    with ThreadPoolExecutor(max_workers=4) as pool:
        manifest = dict(pool.map(package, sources))
    install(WEB / "assets.json", (json.dumps(manifest, indent=2) + "\n").encode())
    raw = sum(int(item["size"]) for item in manifest.values())
    packed = sum(int(item["download"]) for item in manifest.values())
    print(
        f"Web assets: {len(manifest)} files, {raw / 2**20:.2f} → {packed / 2**20:.2f} MiB"
    )


if __name__ == "__main__":
    main()
