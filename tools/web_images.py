"""Pack the native mip levels side by side for a single browser decode."""

import io
import struct
from pathlib import Path

from PIL import Image

type Region = tuple[int, int, int, int]


def read_atlas(data: bytes) -> tuple[int, int, int, Region]:
    magic, width, height, _, count = struct.unpack_from("<4s4I", data)
    if magic != b"MTA2":
        raise ValueError("Unexpected HUD atlas")
    start = 20 * (1 + count)
    for code, x, y, w, h in struct.iter_unpack("<I4H8x", data[20:start]):
        # The HTML menu has its own responsive title image. Keep the same
        # coordinates for all other shared illustrations, icons and letters.
        if code == 0x460 + 1:
            return width, height, start, (x, y, x + w, y + h)
    raise ValueError("Missing title in interface.atlas")


def pack_image(path: Path) -> tuple[bytes, int, list[Region]]:
    data = path.read_bytes()
    title = None
    if path.suffix == ".atlas":
        width, height, offset, title = read_atlas(data)
        levels = 3
    else:
        width, height = struct.unpack_from("<II", data)
        levels = max(width, height).bit_length()
        offset = 8
    header = data[:offset] if title else b""
    regions = []
    # Keep neighbouring images in separate WebP macroblocks. The second
    # column contains all smaller levels down to the last texel.
    column = (width + 15) // 16 * 16
    row = 0
    for level in range(levels):
        w = max(1, width >> level)
        h = max(1, height >> level)
        if level == 0:
            regions.append((0, 0, w, h))
        else:
            regions.append((column, row, w, h))
            row += (h + 15) // 16 * 16
    size = column + max(1, width // 2), max(height, row)
    sheet = Image.new("RGBA" if title else "RGB", size)
    for level, (x, y, w, h) in enumerate(regions):
        end = offset + 4 * w * h
        pixels = Image.frombytes("RGBA", (w, h), data[offset:end])
        if title:
            left, top, right, bottom = title
            bounds = left >> level, top >> level, right >> level, bottom >> level
            pixels.paste((0, 0, 0, 0), bounds)
        sheet.paste(pixels, (x, y))
        offset = end
    if offset != len(data):
        raise ValueError(f"Incorrect mip chain for {path}")

    encoded = io.BytesIO()
    if title:
        # Chroma subsampling blurs the tiny gold lines on the blue map.
        # Keep every colour sample within two steps and preserve the exact
        # alpha mask of each letter, even at the smallest level.
        ramp = [min(255, 4 * round(v / 4)) for v in range(256)]
        sheet = sheet.point(ramp * 3 + list(range(256)))
        sheet.save(encoded, format="WEBP", lossless=True, method=4)
    else:
        quality = 95 if path.name == "material-0" else 90
        sheet.save(encoded, format="WEBP", quality=quality, method=5)
    return header + encoded.getvalue(), len(header), regions
