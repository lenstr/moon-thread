#!/usr/bin/env -S uv run --script
# /// script
# requires-python = ">=3.15"
# ///
"""Build the portable Opus encoder used only while packaging the web game."""

import hashlib
import os
import subprocess
import sys
import tarfile
from pathlib import Path
from tempfile import TemporaryDirectory
from urllib.error import URLError

from prepare import DEPS, archive, host_target, install

VERSION = "1.6.1"
SOURCE = f"pool/main/o/opus/opus_{VERSION}.orig.tar.xz"
SHA256 = "001ac615b9f8f8994b229ad2b1a5969ed12ab48b0d154d0af1016a5899cd6ba1"
CFLAGS = "-O2 -ffp-contract=off -fno-fast-math"
OPTIONS = (
    "--disable-static",
    "--disable-asm",
    "--disable-rtcd",
    "--disable-intrinsics",
    "--disable-doc",
    "--disable-extra-programs",
)


def source_archive() -> Path:
    # Both mirrors carry the same upstream tarball. Fail closed if its
    # checksum differs. Only network failures should switch mirrors.
    try:
        return archive(f"https://deb.debian.org/debian/{SOURCE}", SHA256)
    except (URLError, TimeoutError):
        return archive(f"https://archive.ubuntu.com/ubuntu/{SOURCE}", SHA256)


def prepare_encoder() -> Path:
    # FFmpeg's CPU setting does not control libopus' own selection of
    # vector routines. Build one scalar path, including on Apple Silicon.
    if sys.platform == "darwin":
        library = "libopus.0.dylib"
    elif sys.platform == "linux":
        library = "libopus.so.0"
    else:
        raise SystemExit("The web audio encoder requires macOS or Linux.")
    key = "\n".join([SHA256, CFLAGS, *OPTIONS])
    revision = hashlib.sha256(key.encode()).hexdigest()[:16]
    target = DEPS / "opus" / host_target() / revision / library
    if not target.is_file():
        source = source_archive()
        print(f"Building libopus {VERSION} for {host_target()}", flush=True)
        with TemporaryDirectory() as work:
            with tarfile.open(source) as tar:
                tar.extractall(work, filter="data")
            root = Path(work) / f"opus-{VERSION}"
            subprocess.run(
                ["./configure", "--quiet", *OPTIONS],
                cwd=root,
                env={**os.environ, "CFLAGS": CFLAGS},
                check=True,
            )
            subprocess.run(["make", "-s", "-j4", "libopus.la"], cwd=root, check=True)
            install(target, (root / ".libs" / library).read_bytes())
    return target.parent


def encode(path: Path, library_dir: Path, *, dialogue: bool = False) -> bytes:
    # Scope the alternate library to this subprocess. Use the same
    # resampling precision and Ogg stream serial across FFmpeg 8 and 9.
    loader = "DYLD_LIBRARY_PATH" if sys.platform == "darwin" else "LD_LIBRARY_PATH"
    return subprocess.check_output(
        [
            "ffmpeg",
            "-v",
            "error",
            "-nostdin",
            "-cpuflags",
            "0",
            "-i",
            str(path),
            "-map_metadata",
            "-1",
            "-af",
            "aresample=48000:internal_sample_fmt=dblp:dither_method=none",
            "-sample_fmt:a",
            "s16",
            "-c:a",
            "libopus",
            # Keep short, expressive lines in CELT mode. At this bitrate
            # the default speech mode attenuates some quiet characters.
            "-application",
            "lowdelay" if dialogue else "audio",
            "-b:a",
            "40k" if dialogue else "96k",
            "-flags:a",
            "+bitexact",
            "-fflags",
            "+bitexact",
            "-serial_offset",
            "0",
            "-f",
            "opus",
            "-",
        ],
        env={**os.environ, loader: str(library_dir)},
    )


if __name__ == "__main__":
    prepare_encoder()
