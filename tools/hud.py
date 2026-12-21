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

import json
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
    ("Shift", "Быстрее"),
    ("Q", "Рывок"),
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
    gap = 15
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


# Keep these IDs aligned with prompt() and notify() in explore.odin.
CAPTIONS = {
    1: ("", "Где звенит колокольчик?"),
    2: ("E", "Ответить на звон"),
    3: ("", "Сад медуз  ·  Найдите три лунных купола"),
    4: ("", "Сад медуз  ·  1 из 3"),
    5: ("", "Сад медуз  ·  2 из 3"),
    6: ("E", "Вплести свет медузы"),
    7: ("", "Маяк готов  ·  Вернитесь к золотому диску или исследуйте дальше"),
    8: ("E", "Зажечь маяк"),
    9: ("", "Друзья увидели свет!  ·  Можно продолжить путешествие"),
    10: ("", "Проплывите сквозь пять колец в любом порядке"),
    11: ("", "Кольца  ·  1 из 5"),
    12: ("", "Кольца  ·  2 из 5"),
    13: ("", "Кольца  ·  3 из 5"),
    14: ("", "Кольца  ·  4 из 5"),
    15: ("E", "Позвать потерявшегося черепашонка"),
    16: ("", "Проводите малыша к маме  ·  Следуйте за нитью"),
    17: ("", "Черепаха кого-то ищет  ·  Загляните в ракушку у розовых цветов"),
    18: ("Q", "Разбейте три розовые печати рывком"),
    19: ("", "Печати  ·  1 из 3"),
    20: ("", "Печати  ·  2 из 3"),
    21: ("E", "Повторите песню  ·  Золото, бирюза, розовый"),
    22: ("E", "Песня источников  ·  Теперь бирюзовый"),
    23: ("E", "Песня источников  ·  Последним звучит розовый"),
    24: ("", "Мелодия сбилась  ·  Начните с золота"),
    25: ("", "Замрите у светящейся спирали и прислушайтесь"),
    26: ("", "Слышите?  ·  Ещё немного тишины"),
    27: ("", "Найдена жемчужина"),
    28: ("Q", "Три жемчужины  ·  Теперь доступны два рывка подряд"),
    29: ("", "Шесть жемчужин  ·  Плавание стало быстрее"),
    30: ("", "Двенадцать жемчужин  ·  Палочка видит дальше"),
    31: ("", "Двадцать четыре жемчужины  ·  Сила течения"),
    32: ("", "Все жемчужины собраны  ·  Радужный шлейф"),
    33: ("", "Маяку нужны любые три огня"),
    34: ("", "За кромкой рифа сильное течение  ·  Поверните к лагуне"),
    35: ("C", "Подводный источник  ·  Удерживайте, чтобы нырнуть"),
    36: ("", "Маяк зажжён  ·  Можно продолжить путешествие"),
    37: ("", "Выберите свой путь  ·  Для маяка нужны любые три огня"),
    38: ("E", "Послать свет на поиски секретов"),
    40: ("", "Огонь сада  ·  Медузы засияли вместе"),
    41: ("", "Огонь течения  ·  Рывок восстанавливается быстрее"),
    42: ("", "Огонь кораллов  ·  Семья снова вместе"),
    43: ("", "Огонь корабля  ·  Последняя печать разбита"),
    44: ("", "Огонь глубин  ·  Океан подхватил мелодию"),
    45: ("", "Огонь тишины  ·  Наутилус ответил"),
    46: ("", "Снова у раковины  ·  Находки сохранены"),
    47: ("", "Продолжение путешествия  ·  Открытия восстановлены"),
    50: ("", "Открыто  ·  Сад лунных медуз"),
    51: ("", "Открыто  ·  Кольца прилива"),
    52: ("", "Открыто  ·  Коралловые лилии"),
    53: ("", "Открыто  ·  Затонувшая каравелла"),
    54: ("", "Открыто  ·  Поющие источники"),
    55: ("", "Открыто  ·  Дом наутилуса"),
}


def prompts(canvas: Canvas, font: TTFont) -> None:
    title = Typeface(font, 19, 800)
    keycap = Typeface(font, 17, 900)
    for prompt, (key, text) in CAPTIONS.items():
        canvas.prompt = prompt
        y = 633
        icon = max(28, keycap.width(key) + 10) if key else 22
        width = icon + 11 + title.width(text)
        x = 640 - width / 2
        canvas.panel(
            640,
            y,
            width + 40,
            46,
            22,
            Paint(0x121C39, alpha=0.89),
            Paint(0xFFDA99, alpha=0.86),
        )
        if key:
            canvas.panel(x + icon / 2, y, icon, 27, 8, GOLD, PAPER)
            keycap.text(canvas, x + (icon - keycap.width(key)) / 2, y, key, INK)
        else:
            canvas.moon(x + 10, y)
        title.text(canvas, x + icon + 11, y, text, PAPER)


def star(x: float, y: float, radius: float, arms=4, rotation=0.0) -> Ring:
    points = []
    for i in range(arms * 2):
        a = i * pi / arms + rotation
        r = radius * (0.38 if i % 2 else 1)
        points.append((x + r * cos(a), y + r * sin(a)))
    return points


def oval(x, y, w, h, count=40):
    return [
        (x + w * cos(i * tau / count), y + h * sin(i * tau / count))
        for i in range(count)
    ]


def instruments(canvas: Canvas, font: TTFont):
    small = Typeface(font, 16, 750)
    number = Typeface(font, 17, 850)
    edge = Paint(0x8ED7EE, alpha=0.63)
    backdrop = Paint(0x081B39, alpha=0.80)
    canvas.prompt = 60
    canvas.panel(158, 36, 272, 40, 19, backdrop, edge)
    canvas.moon(47, 36)
    small.text(canvas, 64, 36, "Огни", PAPER)
    for i in range(6):
        x = 118 + 15.3 * i
        canvas.prompt = 60
        canvas.polygon([star(x, 36, 7)], Paint(0x486184))
        canvas.prompt = 61 + i
        canvas.polygon([star(x, 36, 7)], GOLD)
    canvas.prompt = 60
    canvas.polygon([oval(223, 36, 6, 6)], Paint(0x86F1FF))
    canvas.polygon([oval(221, 34, 2, 2)], PAPER)
    small.text(canvas, 255, 36, "/36", PAPER)
    canvas.panel(1155, 36, 204, 40, 19, backdrop, edge)
    small.text(canvas, 1111, 36, "м", PAPER)
    small.text(canvas, 1143, 36, "Рывок", PAPER)
    for i in range(2):
        canvas.prompt = 60
        x = 1210 + 21 * i
        canvas.polygon([star(x, 36, 9.2)], Paint(0x496084))
        canvas.prompt = 70 + i
        canvas.polygon([star(x, 36, 9.2)], Paint(0x85F9F4))
    # Pre-baked digit slots. The shader selects the matching digit at runtime.
    for slot, x in enumerate((239, 249, 1076, 1087, 1098)):
        for i in range(10):
            canvas.prompt = 80 + slot * 10 + i
            number.text(canvas, x - number.width(str(i)) / 2, 36, str(i), PAPER)
    canvas.prompt = 131
    canvas.polygon([[(0, -9), (8, 8), (0, 4), (-8, 8)]], GOLD)


def main() -> None:
    canvas = Canvas()
    with TTFont(ASSETS / "fonts" / "Nunito.ttf") as font:
        legend(canvas, font)
        prompts(canvas, font)
        instruments(canvas, font)
    with (ASSETS / "hud.mesh").open("wb") as stream:
        canvas.mesh.write(stream, 630_000)


if __name__ == "__main__":
    main()
