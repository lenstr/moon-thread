#!/usr/bin/env -S uv run --script
# /// script
# requires-python = ">=3.13"
# dependencies = ["fonttools==4.69.1", "mapbox-earcut==2.1.0", "numpy==2.5.5"]
# ///
"""Bake Russian captions as screen-space meshes. No font or shaping at runtime.

The UI uses a 1280 × 720 coordinate system, Y down. All triangles are blended.
Every vertex carries the prompt ID, so the shader can display the common legend
and exactly one caption without any CPU-side text layout or buffer updates.

Nunito variable font source and OFL license:
https://github.com/google/fonts/tree/main/ofl/nunito
"""

from math import ceil, cos, hypot, pi, sin, sqrt, tau
from pathlib import Path

import mapbox_earcut
import numpy as np
from characters import Mesh, Paint
from fontTools.pens.basePen import BasePen
from fontTools.ttLib import TTFont

type Point = tuple[float, float]
type Ring = list[Point]

ASSETS = Path(__file__).resolve().parents[1] / "assets"
PAPER = Paint(0xFFF9E9)
GOLD = Paint(0xFFDA8C)
INK = Paint(0x1B2340)
HINTS = (
    ("WASD или стрелки", "Плыть"),
    ("Пробел", "Вверх"),
    ("C", "Вниз"),
    ("ЛКМ", "Обзор"),
    ("E", "Магия"),
    ("P", "Демо"),
    ("H", "Скрыть"),
)


class OutlinePen(BasePen):
    """Flatten the TrueType curves at the target size to within 0.1 pixel."""

    def __init__(self, glyphs, scale: float) -> None:
        super().__init__(glyphs)
        self.scale = scale
        self.contours: list[Ring] = []
        self.path: Ring = []

    def transform(self, p: Point) -> Point:
        return self.scale * p[0], -self.scale * p[1]

    def _moveTo(self, pt) -> None:
        self.path = [self.transform(pt)]

    def _lineTo(self, pt) -> None:
        self.path.append(self.transform(pt))

    def _qCurveToOne(self, pt1, pt2) -> None:
        x0, y0 = self.path[-1]
        x1, y1 = self.transform(pt1)
        x2, y2 = self.transform(pt2)
        deviation = hypot(x0 - 2 * x1 + x2, y0 - 2 * y1 + y2) / 4
        steps = max(1, ceil(sqrt(deviation / 0.1)))
        for i in range(1, steps + 1):
            t = i / steps
            u = 1 - t
            self.path.append(
                (
                    u * u * x0 + 2 * u * t * x1 + t * t * x2,
                    u * u * y0 + 2 * u * t * y1 + t * t * y2,
                )
            )

    def _closePath(self) -> None:
        if self.path[0] == self.path[-1]:
            self.path.pop()
        self.contours.append(self.path)


def edges(ring: Ring):
    return zip(ring, ring[1:] + ring[:1], strict=True)


def clockwise(ring: Ring) -> bool:
    # Screen space flips the usual sign of the signed area.
    return sum(x * v - y * u for (x, y), (u, v) in edges(ring)) > 0


def contains(ring: Ring, point: Point) -> bool:
    x, y = point
    inside = False
    for (ax, ay), (bx, by) in edges(ring):
        if (ay > y) != (by > y) and ax + (bx - ax) * (y - ay) / (by - ay) > x:
            inside = not inside
    return inside


def rounded_rect(
    x: float, y: float, width: float, height: float, radius: float
) -> Ring:
    points = []
    steps = max(4, ceil(radius * 0.56))
    for corner, (dx, dy) in enumerate(((1, -1), (1, 1), (-1, 1), (-1, -1))):
        cx = x + dx * (width * 0.5 - radius)
        cy = y + dy * (height * 0.5 - radius)
        for i in range(steps + 1):
            angle = (corner - 1 + i / steps) * pi / 2
            points.append((cx + radius * cos(angle), cy + radius * sin(angle)))
    return points


class Canvas:
    def __init__(self) -> None:
        self.mesh = Mesh()
        self.prompt = 0

    def vertex(self, point: Point, paint: Paint, alpha: float) -> None:
        self.mesh.vertices.extend(
            (
                *point,
                0,
                0,
                0,
                1,
                0,
                0,
                *paint.rgb,
                alpha,
                20,
                self.prompt,
                0,
                0,
            )
        )

    def fill(self, contours: list[Ring], paint: Paint) -> None:
        # A glyph can have multiple disjoint components (ё) and holes (В).
        holes = [ring for ring in contours if not clockwise(ring)]
        for ring in contours:
            if clockwise(ring):
                inner = [h for h in holes if contains(ring, h[0])]
                self.polygon([ring, *inner], paint)

    def polygon(self, rings: list[Ring], paint: Paint) -> None:
        """A narrow coverage fringe keeps outlines smooth without MSAA."""
        start = self.mesh.count
        points: Ring = []
        ends = []
        fringe: Ring = []
        for ring in rings:
            normals = []
            for (x0, y0), (x1, y1) in edges(ring):
                length = hypot(x1 - x0, y1 - y0)
                normals.append(((y1 - y0) / length, (x0 - x1) / length))
            for i, (x, y) in enumerate(ring):
                ax, ay = normals[i - 1]
                bx, by = normals[i]
                length = max(0.7, 1 + ax * bx + ay * by)
                nx = (ax + bx) / length
                ny = (ay + by) / length
                points.append((x - 0.37 * nx, y - 0.37 * ny))
                fringe.append((x + 0.37 * nx, y + 0.37 * ny))
            ends.append(len(points))

        faces = mapbox_earcut.triangulate_float32(
            np.asarray(points, dtype=np.float32), np.asarray(ends, dtype=np.uint32)
        )
        for p in points:
            self.vertex(p, paint, paint.alpha)
        for p in fringe:
            self.vertex(p, paint, 0)
        self.mesh.translucent.extend((faces + start).tolist())
        offset = 0
        for ring in rings:
            for i in range(len(ring)):
                a = start + offset + i
                b = start + offset + (i + 1) % len(ring)
                c = a + len(points)
                d = b + len(points)
                self.mesh.translucent.extend((a, b, d, d, c, a))
            offset += len(ring)

    def panel(self, x, y, width, height, radius, fill, border) -> None:
        outer = rounded_rect(x, y, width, height, radius)
        self.polygon([outer], fill)
        inner = rounded_rect(x, y, width - 2.4, height - 2.4, radius - 1.2)
        self.polygon([outer, inner[::-1]], border)

    def moon(self, x: float, y: float) -> None:
        arc = []
        for i in range(25):
            a = 0.8 + (tau - 1.6) * i / 24
            arc.append((x + 9 * cos(a), y + 9 * sin(a)))
        for i in range(1, 18):
            a = 1.7 + (tau - 3.4) * (1 - i / 18)
            arc.append((x + 7.15 + 6.51 * cos(a), y + 6.51 * sin(a)))
        self.polygon([arc], GOLD)
        star = []
        for i in range(8):
            a = pi * i / 4
            r = 4.7 if i % 2 == 0 else 1.55
            star.append((x + 6 + r * cos(a), y - 1 + r * sin(a)))
        self.polygon([star], PAPER)


class Typeface:
    def __init__(self, font, size: float, weight: int) -> None:
        self.glyphs = font.getGlyphSet(location={"wght": weight})
        self.cmap = font.getBestCmap()
        self.scale = size / font["head"].unitsPerEm
        self.baseline = self.scale * font["OS/2"].sCapHeight * 0.45
        self.cache: dict[str, tuple[float, list[Ring]]] = {}

    def glyph(self, ch: str) -> tuple[float, list[Ring]]:
        if ch not in self.cache:
            glyph = self.glyphs[self.cmap[ord(ch)]]
            pen = OutlinePen(self.glyphs, self.scale)
            glyph.draw(pen)
            self.cache[ch] = glyph.width * self.scale, pen.contours
        return self.cache[ch]

    def width(self, text: str) -> float:
        return sum(self.glyph(ch)[0] for ch in text)

    def text(
        self, canvas: Canvas, x: float, y: float, text: str, color: Paint
    ) -> float:
        y += self.baseline
        for ch in text:
            width, contours = self.glyph(ch)
            canvas.fill(
                [[(x + dx, y + dy) for dx, dy in ring] for ring in contours], color
            )
            x += width
        return x


def legend(canvas: Canvas, font: TTFont) -> None:
    key = Typeface(font, 14, 830)
    label = Typeface(font, 15, 700)
    widths = [max(22, key.width(name) + 12) for name, _ in HINTS]
    gap = 20
    width = sum(widths) + sum(7 + label.width(word) for _, word in HINTS)
    width += gap * (len(HINTS) - 1)
    y = 685
    x = 640 - width / 2

    canvas.panel(
        640,
        y,
        width + 34,
        38,
        18,
        Paint(0x09193A, alpha=0.82),
        Paint(0xA8D9FF, alpha=0.30),
    )
    for (name, word), w in zip(HINTS, widths, strict=True):
        center = x + w / 2
        canvas.panel(
            center,
            y,
            w,
            22,
            6,
            Paint(0x576484, alpha=0.50),
            Paint(0xA9BCD9, alpha=0.77),
        )
        key.text(canvas, center - key.width(name) / 2, y, name, PAPER)
        x = label.text(canvas, x + w + 7, y, word, Paint(0xE2F2FF)) + gap


def prompts(canvas: Canvas, font: TTFont) -> None:
    title = Typeface(font, 20, 800)
    keycap = Typeface(font, 18, 900)
    messages = [
        ("", "Где звенит колокольчик?", ""),
        ("E", "Ответить на звон", ""),
        ("", "Лунные медузы", "  ·  0 / 3"),
        ("", "Лунные медузы", "  ·  1 / 3"),
        ("", "Лунные медузы", "  ·  2 / 3"),
        ("E", "Вплести свет", ""),
        ("", "Плывите к обсерватории", ""),
        ("E", "Зажечь маяк", ""),
        ("R", "Начать снова", ""),
    ]
    for prompt, (key, text, count) in enumerate(messages, 1):
        canvas.prompt = prompt
        y = 633
        icon = 28 if key else 22
        prefix = "Маяк зажжён  ·  " if key == "R" else ""
        width = icon + 11 + title.width(prefix + text + count)
        x = 640 - width / 2
        canvas.panel(
            640,
            y,
            width + 40,
            46,
            22,
            Paint(0x181A3E, alpha=0.89),
            Paint(0xFFDA99, alpha=0.91),
        )
        x = title.text(canvas, x, y, prefix, GOLD)
        if key:
            canvas.panel(x + 14, y, 28, 27, 8, GOLD, PAPER)
            keycap.text(canvas, x + 14 - keycap.width(key) / 2, y, key, INK)
        else:
            canvas.moon(x + 10, y)
        x = title.text(canvas, x + icon + 11, y, text, PAPER)
        title.text(canvas, x, y, count, GOLD)


def main() -> None:
    canvas = Canvas()
    with TTFont(ASSETS / "fonts" / "Nunito.ttf") as font:
        legend(canvas, font)
        prompts(canvas, font)
    with (ASSETS / "hud.mesh").open("wb") as stream:
        canvas.mesh.write(stream, 80_000)


if __name__ == "__main__":
    main()
