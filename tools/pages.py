#!/usr/bin/env -S uv run --script
# /// script
# requires-python = ">=3.15"
# dependencies = ["pillow==12.2.0"]
# ///
"""Pack the compiled browser game into a self-contained GitHub Pages release."""

import base64
import hashlib
import json
import shutil
from pathlib import Path
from tempfile import TemporaryDirectory

from incremental import locked_build
from PIL import Image

WEB = Path("build/web-release")
PAGES = Path("build/pages")
PWA = Path("pwa")
RELEASE_MARKER = "__MOON_RELEASE__"


def digest(path: Path) -> bytes:
    with path.open("rb") as stream:
        return hashlib.file_digest(stream, "sha256").digest()


def integrity(data: bytes) -> str:
    return "sha256-" + base64.b64encode(data).decode("ascii")


def icons(root: Path) -> None:
    output = root / "icons"
    output.mkdir()
    with Image.open("assets/icon.png") as original:
        source = original.convert("RGBA")
    for size in (180, 192):
        image = source.resize((size, size), Image.Resampling.LANCZOS)
        image.save(output / f"icon-{size}.png", optimize=True)
    large = source.resize((512, 512), Image.Resampling.LANCZOS)
    large.save(output / "icon-512.webp", quality=94, method=5)
    maskable = Image.new("RGB", (512, 512), "#081837")
    inner = source.resize((406, 406), Image.Resampling.LANCZOS)
    maskable.paste(inner, (53, 53), inner)
    maskable.save(output / "maskable-512.webp", quality=94, method=5)


def assets(root: Path) -> None:
    manifest = json.loads((WEB / "assets.json").read_text())
    output = root / "assets"
    output.mkdir()
    (root / "voices").mkdir()
    for name, entry in manifest.items():
        path = WEB / "assets" / f"{name}.bin"
        checksum = digest(path)
        if (
            integrity(checksum) != entry["integrity"]
            or path.stat().st_size != entry["download"]
        ):
            raise ValueError(f"Inconsistent web asset: {name}")
        # Keep the encoded payload opaque to HTTP content encoding. An unchanged
        # model retains its URL across releases, including on the Pages CDN.
        if "narrator" in entry:
            entry["url"] = f"voices/{name}.{checksum.hex()}.opus"
        else:
            entry["url"] = f"assets/{name}.{checksum.hex()}.bin"
        shutil.copyfile(path, root / entry["url"])
    (root / "assets.json").write_text(json.dumps(manifest, indent=2) + "\n")


def shell(root: Path) -> None:
    # Copy an allowlist. The local development output can contain stale
    # scripts or obsolete meshes left over from an earlier checkout.
    files = [
        "game.wasm",
        "odin.js",
        "wgpu.js",
        "Nunito.ttf",
        "OFL.txt",
        "ODIN-LICENSE.txt",
        "title.webp",
        "garden.webp",
        "wreck.webp",
        "spiral.webp",
        "beacon.webp",
        "pearl.webp",
        "wand.webp",
    ]
    files.extend(
        p.name for p in Path("web").iterdir() if p.suffix in {".js", ".css", ".svg"}
    )
    for name in files:
        shutil.copyfile(WEB / name, root / name)
    for name in ("manifest.webmanifest", "client.js", "pwa.css"):
        shutil.copyfile(PWA / name, root / name)
    head = f"""<meta name="moon-release" content="{RELEASE_MARKER}">
    <link rel="manifest" href="manifest.webmanifest">
    <link rel="apple-touch-icon" href="icons/icon-180.png">
    <link rel="stylesheet" href="pwa.css">
    <script type="module" src="client.js"></script>"""
    html = (WEB / "index.html").read_text()
    html = html.replace("<!-- app metadata -->", head)
    html = html.replace(
        "<!-- app controls -->", (PWA / "actions.html").read_text().strip()
    )
    if html.count(RELEASE_MARKER) != 1 or 'id="edition"' not in html:
        raise ValueError("Missing insertion point in the game template")
    (root / "index.html").write_text(html)


def seal(root: Path, template: str | None = None) -> str:
    """Version the worker and all delivered files without dates or checkout paths."""
    if template is None:
        template = (PWA / "worker.js").read_text()
    fingerprint = hashlib.sha256(template.encode())
    files: dict[str, str] = {}
    for path in sorted(root.rglob("*")):
        if path.is_file():
            name = path.relative_to(root).as_posix()
            checksum = digest(path)
            fingerprint.update(name.encode() + b"\0" + checksum)
            files[name] = integrity(checksum)
    version = fingerprint.hexdigest()[:20]
    index = root / "index.html"
    index.write_text(index.read_text().replace(RELEASE_MARKER, version))
    files["index.html"] = integrity(digest(index))
    precache = json.dumps(files, indent=4)
    worker = f'const RELEASE = "{version}";\nconst PRECACHE = {precache};\n\n{template}'
    (root / "sw.js").write_text(worker)
    return version


def package(root: Path) -> str:
    shell(root)
    icons(root)
    assets(root)
    return seal(root)


def publish() -> None:
    with TemporaryDirectory(dir="build") as directory:
        root = Path(directory) / "site"
        root.mkdir()
        version = package(root)
        size = sum(path.stat().st_size for path in root.rglob("*") if path.is_file())
        if PAGES.exists():
            shutil.rmtree(PAGES)
        root.rename(PAGES)
        print(f"Pages {version}: {size / 2**20:.2f} MiB in {PAGES}")


def main() -> None:
    with locked_build() as build:
        inputs = [Path("tools/pages.py"), Path("assets/icon.png")]
        for root in (WEB, PWA):
            inputs.extend(path for path in root.rglob("*") if path.is_file())

        def files() -> list[Path]:
            return [path for path in PAGES.rglob("*") if path.is_file()]

        build.step("pages", inputs, files, publish)


if __name__ == "__main__":
    main()
