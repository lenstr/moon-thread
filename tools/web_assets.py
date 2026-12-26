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
import shutil
import sys
from collections.abc import Callable
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
from typing import NotRequired, TypedDict

from incremental import Build, locked_build
from prepare import install
from web_audio import encode, prepare_encoder
from web_bake import MATERIALS, NATIVE, RAW, SCENE
from web_images import Region, pack_image

WEB = Path("build/web-shared")
METADATA = Path("build/web-metadata")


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
    narrator: NotRequired[int]


def sha256(data: bytes) -> str:
    return base64.b64encode(hashlib.sha256(data).digest()).decode("ascii")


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
    if path.name.startswith("material-") or path.suffix == ".atlas":
        image, header, regions = pack_image(path)
        name, entry = publish(path.name, image, "webp")
        entry["header"] = header
        entry["regions"] = regions
        return name, entry
    return publish(path.name, path.read_bytes(), "gzip")


def cached(
    build: Build,
    name: str,
    inputs: list[Path],
    encode_asset: Callable[[], tuple[str, Asset]],
) -> tuple[str, Asset]:
    metadata = METADATA / f"{name}.json"
    payload = WEB / "assets" / f"{name}.bin"

    def write() -> None:
        key, entry = encode_asset()
        if key != name:
            raise ValueError(f"Unexpected resource: {key}")
        install(metadata, json.dumps(entry).encode())

    build.step(
        f"pack/{name}",
        [*inputs, Path("tools/web_assets.py"), Path("tools/prepare.py")],
        [metadata, payload],
        write,
        [sys.version],
    )
    return name, json.loads(metadata.read_bytes())


def package_all(build: Build) -> None:
    parts = json.loads((RAW / "parts.json").read_text())
    # Preserve the existing manifest order, including the narrator indices.
    sources = [RAW / part["name"] for part in parts]
    sources.extend(RAW / name for name in SCENE)
    sources.extend(NATIVE / f"material-{i}" for i in range(len(MATERIALS)))
    sources.append(Path("assets/interface.atlas"))
    audio = Path("assets/audio")
    clips = json.loads((audio / "production.json").read_text())
    animals = json.loads(Path("assets/fauna.json").read_text())
    roles = json.loads((audio / "voices.json").read_text())["roles"]
    if set(roles) != {animal["id"] for animal in animals}:
        raise ValueError("The voice cast must match the field guide")
    library_dir = prepare_encoder()
    ffmpeg = shutil.which("ffmpeg")
    if not ffmpeg:
        raise SystemExit("Install FFmpeg before building the web game.")
    encoder = [
        Path("tools/web_audio.py"),
        Path(ffmpeg).resolve(),
        *library_dir.glob("libopus*"),
    ]

    def pack(path: Path) -> tuple[str, Asset]:
        inputs = [path]
        if path.name.startswith("material-") or path.suffix == ".atlas":
            inputs.append(Path("tools/web_images.py"))
        return cached(build, path.name, inputs, lambda: package(path))

    def recording(
        path: Path, name: str, expected: str, dialogue: bool
    ) -> tuple[str, Asset]:
        def compress() -> tuple[str, Asset]:
            data = encode(path, library_dir, dialogue=dialogue)
            return publish(name, data, "opus")

        key, entry = cached(build, name, [path, *encoder], compress)
        if entry["integrity"] != expected:
            raise ValueError(f"Unexpected Opus output for {name}: {entry['integrity']}")
        return key, entry

    def clip(item: dict[str, str]) -> tuple[str, Asset]:
        path = audio / item["file"]
        return recording(path, path.name, item["web_integrity"], False)

    def voice(index: int) -> tuple[str, Asset]:
        animal = animals[index]
        name = animal["id"]
        role = roles[name]
        if hashlib.sha256(animal["story"].encode()).hexdigest() != role["line_hash"]:
            raise ValueError(f"Re-record the new text for {name}")
        path = audio / "voices" / f"{name}.wav"
        key, entry = recording(path, f"voice-{name}", role["web_integrity"], True)
        entry["narrator"] = index
        return key, entry

    with ThreadPoolExecutor(max_workers=8) as pool:
        manifest = dict(pool.map(pack, sources))
        manifest.update(pool.map(clip, clips))
        voices = dict(pool.map(voice, range(len(animals))))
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
    initial = sum(item["download"] for item in manifest.values())
    manifest.update(voices)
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
    print(f"On demand: {len(voices)} stories, {(packed - initial) / 2**20:.2f} MiB")


if __name__ == "__main__":
    with locked_build() as build:
        package_all(build)
