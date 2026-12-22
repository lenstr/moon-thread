#!/usr/bin/env -S uv run --script
# /// script
# requires-python = ">=3.15"
# dependencies = ["pillow==12.2.0"]
# ///
"""Package only runtime assets. Every payload can be served by a static HTTP server."""

import base64
import gzip
import hashlib
import json
import subprocess
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
from typing import NotRequired, TypedDict

from prepare import install
from web_images import Region, pack_image

WEB = Path("build/web")
RAW = Path("build/web-raw")
SCENE = (
    "geometry",
    "terrain",
    "indices",
    "plants",
    "material-0",
    "material-1",
    "material-2",
)


# Independently verify downloaded bytes before sending them to gzip.
# No extra HTTP requests and at most one partial block per active stream.
BLOCK_BYTES = 512 * 1024


class Asset(TypedDict):
    size: int
    download: int
    integrity: str
    encoding: str
    header: NotRequired[int]
    regions: NotRequired[list[Region]]
    mesh: NotRequired[dict[str, int]]
    block_bytes: NotRequired[int]
    blocks: NotRequired[list[str]]


def sha256(data: bytes) -> str:
    return base64.b64encode(hashlib.sha256(data).digest()).decode("ascii")


def opus(path: Path) -> bytes:
    # Ogg normally gets a random stream serial. A stable serial keeps the
    # same sound in the offline cache even after a completely clean build.
    return subprocess.check_output(
        [
            "ffmpeg",
            "-v",
            "error",
            "-nostdin",
            "-i",
            str(path),
            "-map_metadata",
            "-1",
            "-c:a",
            "libopus",
            "-b:a",
            "96k",
            "-flags:a",
            "+bitexact",
            "-fflags",
            "+bitexact",
            "-f",
            "opus",
            "-",
        ]
    )


def publish(name: str, data: bytes, encoding: str) -> tuple[str, Asset]:
    if not data:
        raise ValueError(f"Empty resource: {name}")
    compressed = (
        gzip.compress(data, compresslevel=6, mtime=0) if encoding == "gzip" else data
    )
    install(WEB / "assets" / f"{name}.bin", compressed)
    entry: Asset = {
        "encoding": encoding,
        "size": len(data),
        "download": len(compressed),
        "integrity": "sha256-" + sha256(compressed),
    }
    if len(compressed) > BLOCK_BYTES:
        entry["block_bytes"] = BLOCK_BYTES
        entry["blocks"] = [
            sha256(compressed[start : start + BLOCK_BYTES])
            for start in range(0, len(compressed), BLOCK_BYTES)
        ]
    return name, entry


def package(path: Path) -> tuple[str, Asset]:
    if path.suffix == ".wav":
        return publish(path.name, opus(path), "opus")
    if path.name.startswith("material-") or path.suffix == ".atlas":
        image, header, regions = pack_image(path)
        name, entry = publish(path.name, image, "webp")
        entry["header"] = header
        entry["regions"] = regions
        return name, entry
    return publish(path.name, path.read_bytes(), "gzip")


def main() -> None:
    parts = json.loads((RAW / "parts.json").read_text())
    sources = [RAW / part["name"] for part in parts]
    sources.extend(RAW / name for name in SCENE)
    sources.append(Path("assets/interface.atlas"))
    audio = Path("assets/audio")
    clips = json.loads((audio / "production.json").read_text())
    sources.extend(audio / clip["file"] for clip in clips)
    with ThreadPoolExecutor(max_workers=4) as pool:
        manifest = dict(pool.map(package, sources))
    offset = 0
    for part in parts:
        name = part.pop("name")
        entry = manifest[name]
        if part["offset"] != offset or part["bytes"] <= 0:
            raise ValueError(f"Inconsistent vertex range for {name}")
        if not part["procedural"] and part["bytes"] != entry["size"] * part["copies"]:
            raise ValueError(f"Inconsistent model copies for {name}")
        entry["mesh"] = part
        offset += part["bytes"]
    install(WEB / "assets.json", (json.dumps(manifest, indent=2) + "\n").encode())
    # Do not keep retired monolithic buffers in a local incremental build.
    for path in (WEB / "assets").iterdir():
        if path.suffix == ".gz" or (
            path.suffix == ".bin" and path.stem not in manifest
        ):
            path.unlink()
    raw = sum(int(item["size"]) for item in manifest.values())
    packed = sum(int(item["download"]) for item in manifest.values())
    print(
        f"Web assets: {len(manifest)} files, {raw / 2**20:.2f} → {packed / 2**20:.2f} MiB"
    )


if __name__ == "__main__":
    main()
