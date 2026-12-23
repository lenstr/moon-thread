#!/usr/bin/env -S uv run --script
# /// script
# requires-python = ">=3.15"
# dependencies = ["pillow==12.2.0", "resvg-py==0.5.0"]
# ///
"""Pack the shared UI artwork, scalable controls and Nunito glyphs for WebGPU."""

import io
import struct
from pathlib import Path
from xml.etree import ElementTree

import resvg_py
from PIL import Image, ImageDraw, ImageFont
from prepare import atomic_output
from ui_assets import UI, treasures

ASSETS = Path(__file__).resolve().parents[1] / "assets"
EM = 48
ICON_BASE = 0x460
WIDTH = 2048
HEIGHT = 1536
# Reserve the last four 64 px cells beside the Cyrillic glyphs for small
# controls. This keeps the existing 6 × 6 grid and texture dimensions.
LETTER_CELLS = 24 * 8 - 4


class Atlas:
    def __init__(self) -> None:
        self.sheet = Image.new("RGBA", (WIDTH, HEIGHT))
        self.entries = bytearray()

    def insert(
        self,
        code: int,
        image: Image.Image,
        x: int,
        y: int,
        left: int = 0,
        top: int = 0,
        advance: float = 0,
    ) -> None:
        if x + image.width > WIDTH or y + image.height > HEIGHT:
            raise ValueError(f"Outside the UI atlas: {code}")
        self.sheet.paste(image, (x, y))
        self.entries.extend(
            struct.pack("<I4H2hf", code, x, y, *image.size, left, top, advance)
        )

    def save(self) -> None:
        with atomic_output(ASSETS / "interface.atlas") as stream:
            stream.write(
                struct.pack(
                    "<4s4I", b"MTA2", WIDTH, HEIGHT, EM, len(self.entries) // 20
                )
            )
            stream.write(self.entries)
            for scale in (1, 2, 4):
                size = WIDTH // scale, HEIGHT // scale
                stream.write(self.sheet.resize(size, Image.Resampling.BOX).tobytes())


def letters(atlas: Atlas) -> None:
    font = ImageFont.truetype(ASSETS / "fonts/Nunito.ttf", EM)
    font.set_variation_by_axes([760])
    alphabet = "".join(chr(i) for i in range(32, 127))
    alphabet += "".join(chr(i) for i in range(ord("А"), ord("я") + 1))
    alphabet += "Ёё×·"
    if len(alphabet) > LETTER_CELLS:
        raise ValueError("The letter grid in the shared atlas is full")
    for index, character in enumerate(alphabet):
        left, top, right, bottom = map(int, font.getbbox(character, anchor="ls"))
        size = right - left + 6, bottom - top + 6
        if max(size) > 60:
            raise ValueError(f"Glyph exceeds atlas cell: {character}")
        mask = Image.new("RGBA", size, (255, 255, 255, 0))
        ImageDraw.Draw(mask).text(
            (3 - left, 3 - top), character, font=font, anchor="ls", fill="white"
        )
        atlas.insert(
            ord(character),
            mask,
            2 + index % 24 * 64,
            1026 + index // 24 * 64,
            left - 3,
            top - 3,
            font.getlength(character),
        )


def illustrations(atlas: Atlas) -> None:
    for index, name in enumerate(("basin", "title")):
        with Image.open(UI / f"{name}.png") as art:
            art.thumbnail((1016, 1016), Image.Resampling.LANCZOS)
            atlas.insert(ICON_BASE + index, art, index * 1024 + 4, 4)
    for index, (_, item) in enumerate(treasures()):
        atlas.insert(
            ICON_BASE + 2 + index,
            item,
            1030 + (index % 5) * 204,
            615 + (index // 5) * 206,
        )


def controls(atlas: Atlas) -> None:
    source = (UI / "symbols.svg").read_text()
    symbols = ElementTree.fromstring(source)
    if len(symbols) > 36 + 4:
        raise ValueError("The control grid in the shared atlas is full")
    for i, symbol in enumerate(symbols):
        name = symbol.attrib["id"]
        size = 72 if i < 36 else 56
        svg = f"""<svg xmlns="http://www.w3.org/2000/svg" width="{size}" height="{size}"
            viewBox="0 0 24 24" fill="none" color="white" stroke="white"
            stroke-width="2" stroke-linecap="round" stroke-linejoin="round">
            {source}
            <use href="#{name}" width="24" height="24"/>
        </svg>"""
        data = resvg_py.svg_to_bytes(svg_string=svg, skip_system_fonts=True)
        with Image.open(io.BytesIO(data)) as icon:
            if not icon.getbbox():
                raise ValueError(f"Empty symbol {name}")
            if i < 36:
                x, y = 1540 + (i % 6) * 84, 1028 + (i // 6) * 84
            else:
                cell = LETTER_CELLS + i - 36
                x, y = 4 + cell % 24 * 64, 1028 + cell // 24 * 64
            atlas.insert(ICON_BASE + 11 + i, icon, x, y)


def main() -> None:
    atlas = Atlas()
    letters(atlas)
    illustrations(atlas)
    controls(atlas)
    atlas.save()


if __name__ == "__main__":
    main()
