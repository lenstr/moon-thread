"""Compute GitHub Actions cache keys from the inputs to the Docker tools stage."""

import hashlib
import tomllib
from pathlib import Path

from generate_assets import MODELS, TOOLS, imports
from web_bake import BAKE_SOURCES


def script_metadata(path: Path) -> bytes:
    # uv resolves the script environment from the PEP 723 header.
    text = path.read_text()
    start = text.index("# /// script")
    end = text.index("\n# ///", start)
    return text[start:end].encode()


def toolchain() -> str:
    versions = tomllib.loads(Path("mise.toml").read_text())["tools"]
    digest = hashlib.sha256(repr(sorted(versions.items())).encode())
    for name in ("Dockerfile", ".dockerignore", "tools/prepare.py", "tools/web_audio.py"):
        digest.update(Path(name).read_bytes())
    for name in ("hud", "pages", "generate_assets", "web_build"):
        digest.update(script_metadata(Path("tools", name + ".py")))
    return digest.hexdigest()


def resources() -> str:
    # This key decides when to *save* a fresh snapshot. On restore the
    # incremental builder checks every input and output, even on exact hits.
    paths = {
        path
        for path in Path("assets").rglob("*")
        if path.is_file() and path.suffix not in {".mesh", ".atlas"}
    }
    for name in (*MODELS, "hud", "web_build"):
        paths.update(imports(TOOLS / f"{name}.py"))
    paths.update(Path("src", name + ".odin") for name in BAKE_SOURCES)
    digest = hashlib.sha256()
    for path in sorted(paths):
        digest.update(str(path).encode() + b"\0")
        digest.update(hashlib.sha256(path.read_bytes()).digest())
    return digest.hexdigest()


if __name__ == "__main__":
    print(f"tools={toolchain()}")
    print(f"resources={resources()}")
