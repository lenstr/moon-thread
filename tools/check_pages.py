#!/usr/bin/env -S uv run --script
# /// script
# requires-python = ">=3.12"
# ///
"""Check the exact set of exported Pages files before uploading the artifact."""

import argparse
import base64
import hashlib
import json
import re
from pathlib import Path


def release(root: Path) -> str:
    html = (root / "index.html").read_text()
    match = re.search(r'name="moon-release" content="([a-f0-9]{20})"', html)
    if not match:
        raise ValueError("Missing HTML release marker")
    return match[1]


def worker_parts(root: Path) -> tuple[dict[str, str], str]:
    worker = (root / "sw.js").read_text()
    prefix = f'const RELEASE = "{release(root)}";\nconst PRECACHE = '
    if not worker.startswith(prefix):
        raise ValueError("Service worker and HTML releases do not match")
    manifest, end = json.JSONDecoder().raw_decode(worker, len(prefix))
    return manifest, worker[end:].removeprefix(";\n\n")


def check_site(root: Path) -> str:
    # Files added by the exporter must never become part of the public site.
    # Read only actual files under the export root, not paths from the manifest.
    files: dict[str, Path] = {}
    for path in root.rglob("*"):
        if path.is_symlink():
            raise ValueError(f"Unexpected symlink: {path}")
        if path.is_file() and path != root / "sw.js":
            files[path.relative_to(root).as_posix()] = path

    version = release(root)
    manifest, _ = worker_parts(root)
    if files.keys() != manifest.keys():
        extra = sorted(files.keys() - manifest.keys())
        missing = sorted(manifest.keys() - files.keys())
        raise ValueError(f"Extra files: {extra}. Missing files: {missing}")
    for name, path in files.items():
        with path.open("rb") as stream:
            checksum = hashlib.file_digest(stream, "sha256").digest()
        if manifest[name] != "sha256-" + base64.b64encode(checksum).decode("ascii"):
            raise ValueError(f"Checksum mismatch: {name}")
    optional = sum(name.startswith("voices/") for name in files)
    print(
        f"Verified {len(files) - optional} startup files and "
        f"{optional} on-demand stories for Pages {version}",
        flush=True,
    )
    return version


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("site", type=Path)
    check_site(parser.parse_args().site)
