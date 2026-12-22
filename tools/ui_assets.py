"""Shared crops for the illustrated game controls and map landmarks."""

from collections.abc import Iterator
from pathlib import Path

from PIL import Image

UI = Path(__file__).resolve().parents[1] / "assets/ui"
TREASURES = (
    "garden",
    "rings",
    "turtles",
    "wreck",
    "chimes",
    "spiral",
    "beacon",
    "pearl",
    "wand",
)


def treasures() -> Iterator[tuple[str, Image.Image]]:
    # Preserve the edges of the pearl and the hanging crescent where the
    # hand-painted objects come close to the seam between the last two rows.
    with Image.open(UI / "treasures.png") as sheet:
        columns = [0, 410, 818, sheet.width]
        rows = [0, 392, 792, sheet.height]
        for index, name in enumerate(TREASURES):
            y, x = divmod(index, 3)
            item = sheet.crop((columns[x], rows[y], columns[x + 1], rows[y + 1]))
            item.thumbnail((192, 192), Image.Resampling.LANCZOS)
            yield name, item
