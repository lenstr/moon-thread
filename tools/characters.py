#!/usr/bin/env -S uv run --script
# /// script
# requires-python = ">=3.15"
# ///
"""Build the three swimmers and Lumi's magnifier in local space (+Y up, -Z forward).

The surface parameter v runs along the moving part. Seam vertices carry both
UV endpoints but share the same derivatives. No runtime tessellation is needed.
"""

import sys
from array import array
from collections.abc import Callable
from dataclasses import dataclass
from math import cos, exp, pi, sin, sqrt, tau
from pathlib import Path
from struct import pack
from typing import BinaryIO

from prepare import atomic_output

type Vec = tuple[float, float, float]
type Curve = Callable[[float], Vec]
type Surface = Callable[[float, float], Vec]
type Weight = Callable[[float, float], float]
type Width = float | Callable[[float], float]

X = (1.0, 0.0, 0.0)
Y = (0.0, 1.0, 0.0)
Z = (0.0, 0.0, 1.0)


def add(a: Vec, b: Vec) -> Vec:
    return a[0] + b[0], a[1] + b[1], a[2] + b[2]


def sub(a: Vec, b: Vec) -> Vec:
    return a[0] - b[0], a[1] - b[1], a[2] - b[2]


def scale(a: Vec, f: float) -> Vec:
    return a[0] * f, a[1] * f, a[2] * f


def unit(a: Vec) -> Vec:
    length = sqrt(sum(t * t for t in a))
    if length <= 1e-12:
        raise ValueError(f"Collapsed surface normal {a}")
    return scale(a, 1 / length)


def cross(a: Vec, b: Vec) -> Vec:
    return (
        a[1] * b[2] - a[2] * b[1],
        a[2] * b[0] - a[0] * b[2],
        a[0] * b[1] - a[1] * b[0],
    )


def lerp(a: Vec, b: Vec, t: float) -> Vec:
    return add(a, scale(sub(b, a), t))


def line(a: Vec, b: Vec) -> Curve:
    return lambda t: lerp(a, b, t)


def arch(a: Vec, b: Vec, c: Vec) -> Curve:
    def curve(t: float) -> Vec:
        return lerp(lerp(a, b, t), lerp(b, c, t), t)

    return curve


@dataclass(frozen=True)
class Paint:
    hex_rgb: int
    material: int = 0
    alpha: float = 1.0
    glow: float = 0.0

    @property
    def rgb(self) -> Vec:
        return (
            ((self.hex_rgb >> 16) & 255) / 255,
            ((self.hex_rgb >> 8) & 255) / 255,
            (self.hex_rgb & 255) / 255,
        )


SKIN = Paint(0xFFE7E0)
PEACH = Paint(0xFFAF99)
ROSE = Paint(0xF04D82)
BLUSH = Paint(0xFF8F9F)
PINK = Paint(0xFFD0CB)
IVORY = Paint(0xFFF4DC)
INK = Paint(0x462143)
PEARL = Paint(0xFFE9F5, 1)
GOLD = Paint(0xFFD473, 2)
LIGHT = Paint(0xFFE395, 3, glow=2.0)
GLINT = Paint(0xFFF3EF, 3, glow=1.5)
KNIT = Paint(0xFFF5FA, 4)
EYE = Paint(0x12223D, 5)
# Rigid groups in lumi_pose. Tail sections have their own skinning pass.
BLINK = -1.0
TAIL = -2.0
HEAD = -3.0
LEFT_ARM = -4.0
WAND_ARM = -5.0


class Mesh:
    def __init__(self) -> None:
        self.vertices = array("f")
        self.solid = array("I")
        self.translucent = array("I")
        self.part = 0

    @property
    def count(self) -> int:
        return len(self.vertices) // 16

    def patch(
        self,
        surface: Surface,
        width: int,
        height: int,
        paint: Paint,
        *,
        wrap: bool = False,
        flip: bool = False,
        motion: float | Weight = 0.0,
        uv: tuple[float, float] = (1.0, 1.0),
    ) -> None:
        first = self.count
        stride = width + 1
        indices = self.solid if paint.alpha == 1.0 else self.translucent
        points = [
            surface(i / width, j / height)
            for j in range(height + 1)
            for i in range(stride)
        ]
        for j in range(height + 1):
            v = j / height
            for i in range(stride):
                u = i / width
                k = j * stride + i
                prev = (i - 1) % width if wrap else max(0, i - 1)
                following = (i + 1) % width if wrap else min(width, i + 1)
                du = sub(points[j * stride + following], points[j * stride + prev])
                dv = sub(
                    points[k + stride * (j < height)], points[k - stride * (j > 0)]
                )
                normal = unit(cross(dv, du) if flip else cross(du, dv))
                weight = motion(u, v) if callable(motion) else motion
                self.vertices.extend(
                    (
                        *points[k],
                        *normal,
                        u * uv[0],
                        v * uv[1],
                        *paint.rgb,
                        paint.alpha,
                        paint.material,
                        weight,
                        paint.glow,
                        self.part,
                    )
                )
                if i < width and j < height:
                    a = first + k
                    b, c = a + 1, a + stride
                    d = c + 1
                    indices.extend((a, c, b, c, d, b) if flip else (a, b, c, c, b, d))

    def bead(
        self,
        center: Vec,
        radii: Vec | float,
        paint: Paint,
        n: int = 12,
        *,
        tilt: float = 0.0,
        yaw: float = 0.0,
        motion: float = 0.0,
    ) -> None:
        rx, ry, rz = radii if isinstance(radii, tuple) else (radii,) * 3

        def surface(u: float, v: float) -> Vec:
            lat = (v - 0.5) * (pi - 0.001)
            x = rx * cos(lat) * sin(tau * u)
            y = ry * sin(lat)
            z = rz * cos(lat) * cos(tau * u)
            x, y = x * cos(tilt) - y * sin(tilt), y * cos(tilt) + x * sin(tilt)
            x, z = x * cos(yaw) - z * sin(yaw), z * cos(yaw) + x * sin(yaw)
            return add(center, (x, y, z))

        self.patch(surface, n, max(4, n // 2), paint, wrap=True, motion=motion)

    def tube(
        self,
        path: Curve,
        radius: Width,
        paint: Paint,
        steps: int = 12,
        sides: int = 6,
        *,
        motion: float | Weight = 0.0,
    ) -> None:
        frames = []
        last = X
        for j in range(steps + 1):
            t = j / steps
            d = unit(sub(path(min(1, t + 0.001)), path(max(0, t - 0.001))))
            if not j and abs(d[0]) > 0.9:
                last = Z
            b = unit(cross(d, last))
            a = unit(cross(b, d))
            last = a
            w = radius(t) if callable(radius) else radius
            frames.append((path(t), scale(a, w), scale(b, w)))

        def surface(u: float, v: float) -> Vec:
            center, a, b = frames[round(v * steps)]
            return add(center, add(scale(a, cos(tau * u)), scale(b, sin(tau * u))))

        self.patch(surface, sides, steps, paint, wrap=True, motion=motion)

    def write(self, stream: BinaryIO, limit: int) -> None:
        assert self.count <= limit, (self.count, limit)
        stream.write(pack("<III", self.count, len(self.solid), len(self.translucent)))
        for data in self.vertices, self.solid, self.translucent:
            if sys.byteorder != "little":
                data.byteswap()
            data.tofile(stream)
        print(
            f"{self.count:,} vertices, {len(self.solid) // 3:,} opaque and "
            f"{len(self.translucent) // 3:,} translucent triangles"
        )


def face(mesh: Mesh) -> None:
    def skin_depth(x: float, y: float) -> float:
        return 0.301 * sqrt(1 - (x / 0.36) ** 2 - ((y - 0.07) / 0.268) ** 2)

    start = len(mesh.vertices)
    mesh.bead((0, 0.07, -0.04), (0.36, 0.268, 0.301), SKIN, 64)
    # A gentle pink wash where the feathery gills emerge on either side.
    for k in range(start, len(mesh.vertices), 16):
        x, y = mesh.vertices[k], mesh.vertices[k + 1]
        flush = (abs(x) / 0.36) ** 3 * exp(-(((y - 0.065) / 0.164) ** 2))
        mesh.vertices[k + 9] -= 0.21 * flush
        mesh.vertices[k + 10] -= 0.112 * flush

    for side in (-1, 1):
        for x, y, radius in (
            (0.235, 0.089, 0.011),
            (0.264, 0.039, 0.018),
            (0.295, 0.080, 0.012),
            (0.192, 0.042, 0.007),
            (0.290, -0.026, 0.007),
        ):
            z = -0.04 + skin_depth(x, y)
            mesh.bead((x * side, y, z - 0.002), radius, IVORY, 8)

        angle = side * 0.335
        center = (side * 0.138, 0.061, -0.312)
        mesh.bead(center, (0.065, 0.082, 0.024), INK, 34, yaw=angle, motion=BLINK)
        iris_start = len(mesh.vertices)
        mesh.bead(
            (side * 0.140, 0.059, -0.324),
            (0.060, 0.075, 0.022),
            Paint(0x035276, 5),
            24,
            yaw=angle,
            motion=BLINK,
        )
        mesh.bead(
            (side * 0.142, 0.038, -0.333),
            (0.051, 0.051, 0.017),
            Paint(0x08C6C9, 5),
            32,
            yaw=angle,
            motion=BLINK,
        )
        for k in range(iris_start, len(mesh.vertices), 16):
            height = mesh.vertices[k + 1]
            glow = exp(-(((height - 0.007) / 0.043) ** 2))
            mesh.vertices[k + 9] = 0.212 + 0.658 * glow
            mesh.vertices[k + 10] = 0.354 + 0.487 * glow
        mesh.bead(
            (side * 0.140, 0.071, -0.339),
            (0.040, 0.055, 0.018),
            EYE,
            22,
            yaw=angle,
            motion=BLINK,
        )
        mesh.bead(
            (side * 0.139 - 0.015, 0.095, -0.356 - 0.006 * side),
            (0.016, 0.019, 0.009),
            GLINT,
            yaw=angle,
            motion=BLINK,
        )
        mesh.bead(
            (side * 0.139 + 0.033, 0.038, -0.351 + 0.011 * side),
            0.007,
            GLINT,
            8,
            motion=BLINK,
        )
        # Tiny specks sit on the rounded lower iris, behind a four-point glint.
        for i in range(15):
            a = -1.21 + 2.42 * i / 14
            r = 0.034 + 0.009 * sin(13.71 * i) ** 2
            x, y = sin(a) * r, -cos(a) * r
            z = -0.334 - 0.017 * sqrt(1 - (r / 0.051) ** 2) + x * angle
            spark = Paint(0x42DBE0 if i % 4 else 0x8EFFEF, 3, glow=1.52)
            mesh.bead(
                (side * 0.142 + x, 0.038 + y, z),
                0.0010 + i % 3 * 0.00044,
                spark,
                6,
                motion=BLINK,
            )
        center_star = (side * 0.138 + 0.013, 0.022, -0.355 + 0.004 * side)
        for axis in (X, Y):
            mesh.tube(
                line(
                    add(center_star, scale(axis, -0.014)),
                    add(center_star, scale(axis, 0.014)),
                ),
                lambda t: 0.0007 + 0.0047 * (1 - abs(2 * t - 1)) ** 2,
                GLINT,
                8,
                6,
                motion=BLINK,
            )

        # A soft tapered upper lash extends the silhouette a little at the corners.
        mesh.tube(
            arch(
                (side * 0.14, 0.133, -0.326),
                (side * 0.18, 0.137, -0.307),
                (side * 0.212, 0.11, -0.298),
            ),
            lambda t: 0.008 - 0.006 * t,
            INK,
            8,
            motion=BLINK,
        )
        mesh.bead(
            (side * 0.213, -0.014, -0.263),
            (0.057, 0.026, 0.010),
            BLUSH,
            16,
            yaw=side * 0.62,
        )
        for i in range(3):
            x = 0.192 + 0.015 * i
            mesh.bead((side * x, -0.012, -0.29 + i * 0.010), 0.0048, IVORY, 6)

        def brow(t: float, side=side) -> Vec:
            x = side * (0.116 + 0.057 * t)
            y = 0.162 + 0.009 * sin(pi * t)
            return x, y, -0.041 - skin_depth(x, y)

        mesh.tube(brow, lambda t: 0.002 + 0.004 * sin(pi * t), Paint(0xA55864), 10)
    mesh.tube(
        arch((-0.049, 0.019, -0.332), (0, -0.041, -0.331), (0.049, 0.019, -0.332)),
        0.007,
        INK,
        16,
    )
    for sign in (-1, 1):
        mesh.bead((sign * 0.049, 0.019, -0.332), 0.007, INK, 8)


def gills(mesh: Mesh) -> None:
    for side in (-1, 1):
        for y, length, rise in (
            (0.121, 0.201, 0.091),
            (0.045, 0.270, 0.023),
            (-0.036, 0.228, -0.046),
            (-0.090, 0.158, -0.109),
        ):
            root = (side * 0.291, y, -0.080)
            bend = add(root, (side * length * 0.63, rise * 0.277, 0.046))
            tip = add(root, (side * length, rise, -0.012))
            shaft = arch(root, bend, tip)
            mesh.tube(shaft, lambda t: 0.014 - 0.010 * t, Paint(0xF6599B), 22, 10)
            mesh.bead(tip, 0.0045, PINK, 8)
            for i in range(10):
                fraction = 0.121 + 0.085 * i
                start = shaft(fraction)
                end = shaft(fraction + 0.240 - 0.068 * fraction)
                height = (0.017 + 0.028 * sin(pi * fraction)) * (length / 0.218) ** 0.53
                height *= 1 + 0.088 * sin(i * 6.97)
                tangent = unit(sub(end, start))
                normal = (-tangent[1] * side, tangent[0] * side, 0)
                for direction in (-1, 1):
                    edge = add(end, scale(normal, direction * height))
                    control = add(lerp(start, edge, 0.55), (0, 0, 0.016))
                    path = arch(add(start, (0, 0, 0.006)), control, edge)
                    width = 0.0071 + length * 0.013
                    begin = len(mesh.vertices)
                    mesh.tube(
                        path,
                        lambda v, width=width: (
                            width * (0.001 + sin(pi * (0.20 + 0.80 * v))) ** 0.54
                        ),
                        BLUSH,
                        12,
                        9,
                    )
                    for k in range(begin, len(mesh.vertices), 16):
                        v = mesh.vertices[k + 7]
                        tone = 0.38 * fraction + 0.54 * v + 0.07 * sin(8 * i)
                        if direction < 0:
                            tone += 0.086
                        mesh.vertices[k + 9] = 0.329 + 0.495 * tone
                        mesh.vertices[k + 10] = 0.646 + 0.130 * tone


def gold_crescent(mesh: Mesh, side: int) -> None:
    # A convex strip between two nested arcs, angled to sit on the sloping crown.
    def moon(u: float, v: float) -> Vec:
        outer = 0.84 + v * (tau - 1.68)
        inner = 1.79 + v * (tau - 3.58)
        x = (1 - u) * 0.103 * cos(outer) + u * (0.086 + 0.078 * cos(inner))
        y = (1 - u) * 0.103 * sin(outer) + u * 0.078 * sin(inner)
        thickness = 0.018 * sin(pi * u) * sin(pi * v)
        return (-0.029 + x, 0.473 + y, -0.002 + side * (0.304 - y * 0.624 + thickness))

    mesh.patch(moon, 12, 48, Paint(0xFFC25D, 2), flip=side > 0)
    for edge in (0.0, 1.0):
        mesh.tube(lambda t, edge=edge: moon(edge, t), 0.0075, GOLD, 52, 8)
        mesh.tube(
            lambda t, edge=edge: moon(0.126 + 0.748 * edge, t), 0.0016, LIGHT, 48, 5
        )
    for i in range(17):
        mesh.bead(moon(0.45, 0.12 + 0.76 * i / 16), 0.0025, GOLD, 6)
    mesh.bead((0.032, 0.477, side * 0.31), 0.023, PEARL, 16)


def witch_hat(mesh: Mesh) -> None:
    def brim(u: float, v: float) -> Vec:
        angle = tau * u
        radius = 0.307 + 0.18 * v
        x = radius * sin(angle)
        y = 0.287 - 0.046 * v + 0.045 * x
        y += (0.010 + 0.021 * v * v) * sin(3 * angle + 0.3)
        return x, y, -0.021 + radius * cos(angle) * 0.91

    mesh.patch(brim, 72, 10, KNIT, wrap=True, flip=True, uv=(2, 0.13))
    mesh.tube(lambda t: brim(t, 1), 0.021, PINK, 132, 10)
    # Three intertwining strands close after an integer number of turns.
    for i, tint in enumerate((Paint(0xFFBECC), Paint(0xFF9EAD), Paint(0xFFE0E6))):
        phase = i * tau / 3

        def cord(t: float, phase=phase, twist=0.0, loft=0.0) -> Vec:
            angle = tau * t
            turn = 32 * angle + phase
            flyaway = 117 * angle + twist
            offset = 0.016 * cos(turn) + loft * cos(flyaway)
            return add(
                brim(t, 1),
                (
                    offset * sin(angle),
                    0.016 * sin(turn) + loft * sin(flyaway),
                    offset * cos(angle),
                ),
            )

        mesh.tube(cord, 0.015, tint, 416, 9)
        for twist in (0.0, pi):
            mesh.tube(
                lambda t, twist=twist: cord(t, twist=twist, loft=0.014),
                0.0024,
                PINK,
                720,
                4,
            )

    for i in range(192):
        t = i / 192
        root = brim(t, 1)
        offset = 0.061 + 0.006 * cos(9.78 * i)
        direction = (sin(t * tau), 0, cos(t * tau))
        p = add(add(root, scale(direction, offset)), (0, 0.024 * sin(i * 25.71), 0))
        mesh.tube(arch(brim(t - 0.007, 1), p, brim(t + 0.007, 1)), 0.00115, PINK, 5, 4)

    def crown(u: float, v: float) -> Vec:
        angle = tau * u
        bend = (v**2.25) * 2.28
        radius = (0.392 * (1 - v) ** 1.48 + 0.017) * (1 + 0.018 * sin(14 * angle))
        x = -0.432 * v**2.5
        y = 0.27 + 0.506 * sin(v * 2.12)
        z = -0.02 + 0.095 * v
        return (
            x + radius * sin(angle) * cos(bend),
            y + radius * sin(angle) * sin(bend) + 0.013 * cos(3 * angle) * (1 - v),
            z + 0.916 * radius * cos(angle),
        )

    mesh.patch(crown, 84, 36, KNIT, wrap=True, uv=(2, 0.91))
    # Cables lifted out of the knit. Opposite phases swap the upper strand at
    # each crossing. Leave the two meridians under the crescent unobstructed.
    for i in range(8):
        middle = (i + 0.5) / 8
        for phase in (0, pi):

            def ply(t: float, middle=middle, phase=phase) -> Vec:
                v = 0.104 + 0.647 * t
                twist = t * 5.5 * pi + phase
                u = middle + sin(twist) * (0.008 + t * 0.012)
                tangent = sub(crown(u + 0.001, v), crown(u - 0.001, v))
                slope = sub(crown(u, v + 0.001), crown(u, v - 0.001))
                outward = unit(cross(tangent, slope))
                lift = (0.005 + 0.008 * cos(twist)) * (1 - 0.45 * t)
                return add(crown(u, v), scale(outward, lift))

            thread = Paint(0xF87CA3 if phase else 0xFFA9B8)
            mesh.tube(ply, lambda t: 0.0115 * (1 - 0.52 * t), thread, 54)

        def necklace(t: float, middle=middle) -> Vec:
            p = ply(t, middle, pi)
            offset = (sin(middle * tau), 0.52, cos(middle * tau))
            return add(p, scale(offset, 0.012 * (1.0 - 0.3 * t)))

        mesh.tube(necklace, 0.0038, GOLD, 60, 6)
        for j in range(9):
            p = necklace(0.04 + 0.101 * j)
            mesh.bead(
                p, 0.012 if j % 3 == 1 else 0.0058, PEARL if j % 3 == 1 else GOLD, 8
            )

    for height, color, size in (
        (0.036, GOLD, 0.013),
        (0.07, ROSE, 0.032),
        (0.105, GOLD, 0.011),
    ):
        mesh.tube(lambda t, height=height: crown(t, height), size, color, 80, 8)
    for i in range(32):
        p = crown(i / 32, 0.077)
        mesh.bead(
            (p[0] * 1.086, p[1], p[2] * 1.092), 0.018 if i % 4 == 0 else 0.010, PEARL, 8
        )
    for i in range(16):

        def festoon(t: float, i=i) -> Vec:
            p = crown((i + t) / 16, 0.082 - 0.044 * sin(t * pi))
            return (p[0] * 1.081, p[1], (p[2] + 0.02) * 1.093 - 0.02)

        mesh.tube(festoon, 0.0045, GOLD, 12, 4)
        mesh.bead(festoon(0.5), 0.011, PEARL, 8)
    for i in range(13):
        u = 0.15 + i * 0.059
        v = 0.413 + 0.136 * sin(u * 3 * pi)
        p = crown(u, v)
        mesh.bead(p, 0.012 if i % 3 else 0.017, GOLD if i % 2 else PEARL, 10)
    for side in (-1, 1):
        gold_crescent(mesh, side)
    tip = crown(0.5, 1.0)
    mesh.bead(tip, 0.031, GOLD, 20)
    mesh.tube(
        lambda t: add(tip, (0.013 * sin(t * tau), -0.042 + 0.016 * cos(t * tau), 0)),
        0.0037,
        GOLD,
        24,
    )
    pendant = add(tip, (0, -0.106, 0))
    mesh.bead(pendant, 0.056, PEARL, 32)
    mesh.bead(add(tip, (0, -0.056, 0)), (0.024, 0.010, 0.024), GOLD, 20)
    for i in range(9):
        a = i * tau / 9
        mesh.bead(add(pendant, (0.024 * cos(a), 0.050, 0.024 * sin(a))), 0.006, GOLD, 8)
    for side in (-1, 1):
        mesh.bead(add(pendant, (-0.018, 0.025, 0.045 * side)), 0.009, GLINT, 10)


def petal_skirt(mesh: Mesh) -> None:
    for layer, (start, width, length, paint) in enumerate(
        (
            (-0.432, 0.350, 0.222, PINK),
            (-0.364, 0.343, 0.184, Paint(0xFF88A5, 1)),
            (-0.266, 0.310, 0.185, Paint(0xF65589)),
        )
    ):
        for i in range(10):
            base = (i + layer * 0.5) * tau / 10

            def petal(
                u: float, v: float, base=base, width=width, start=start, length=length
            ) -> Vec:
                w = u * 2 - 1
                angle = base + w * (0.4 - 0.05 * v)
                radius = 0.19 + (width - 0.19) * sin(1.38 * v)
                radius += (0.007 * w + 0.007 * cos(w * pi)) * v
                y = start - length * v * (1 - 0.21 * w * w) + 0.009 * cos(3 * base)
                return (
                    sin(angle) * radius,
                    y,
                    -0.084 * (y + 0.22) + cos(angle) * radius * 0.886,
                )

            mesh.patch(petal, 8, 7, paint, flip=True)
            mesh.tube(lambda t: petal(t, 1), 0.004, GOLD, 8, 4)
            mesh.bead(petal(0.5, 1), 0.012, PEARL, 8)
            for stitch in range(6):
                u = 0.15 + stitch * 0.14
                bead = petal(u, 0.893)
                mesh.bead(bead, 0.006, IVORY if layer else BLUSH, 6)

            def piping(t: float) -> Vec:
                v = 0.971 - 0.051 * abs(sin(5 * pi * t))
                return petal(t, v)

            mesh.tube(piping, 0.0036, PEARL, 30, 4)


def tail_surface(u: float, v: float, lift: float = 0.0) -> Vec:
    # Rest space is straight down from the inside of the skirt. The same
    # distance along -Y drives the skin, the scales and the embroidery.
    radius = 0.064 + 0.109 * (1 - v) + 0.04 * sin(tau * v**1.25)
    angle = tau * u
    return (
        (radius + lift) * sin(angle),
        -0.80 * v,
        (0.89 * radius + lift) * cos(angle),
    )


def tail_scales(mesh: Mesh) -> None:
    orchid = Paint(0xCA3E9F, 7)
    lagoon = Paint(0x08B9BB, 7)
    mesh.patch(tail_surface, 40, 24, lagoon, wrap=True, flip=True, motion=TAIL)
    for row in range(7):
        start = 0.082 + row * 0.105
        count = 10 if row < 5 else 8
        for column in range(count):
            middle = (column + 0.5 * (row % 2)) / count

            def scale_tile(
                u: float, v: float, middle=middle, start=start, count=count
            ) -> Vec:
                w = 2 * u - 1
                around = middle + 0.5 * w / count
                along = start + v * (0.112 + 0.044 * (1 - w * w))
                relief = 0.002 + 0.009 * v + 0.004 * (1 - w * w) * sin(pi * v)
                return tail_surface(around, along, relief)

            first = mesh.count
            mesh.patch(scale_tile, 6, 4, orchid, flip=True, motion=TAIL)
            shade = min(1.0, row / 5 + 0.08 * sin(column * 2.4 + row))
            dye = lerp(orchid.rgb, lagoon.rgb, max(0.0, shade))
            for index in range(first, mesh.count):
                offset = 16 * index
                u, v = mesh.vertices[offset + 6 : offset + 8]
                nacre = 0.13 * sin(pi * u) + 0.52 * v**8
                color = lerp(dye, PEARL.rgb, nacre)
                mesh.vertices[offset + 8 : offset + 11] = array("f", color)
            if (column + row) % 3 == 0:
                mesh.bead(scale_tile(0.5, 0.80), 0.008, GOLD, 6, motion=TAIL)


def tail_fluke(mesh: Mesh, side: int) -> None:
    # Each lobe is a pleated lens with two faces. Let the leading edge
    # sweep out early and the tips curl back towards one another.
    def lobe(u: float, v: float) -> Vec:
        angle = tau * u
        fullness = sin(pi * (0.001 + 0.998 * v) ** 0.87)
        width = 0.002 + 0.126 * fullness**1.05
        lateral = width * cos(angle)
        spread = 0.30 * v + 0.072 * sin(pi * v)
        rib = 0.033 + 0.007 * cos(4 * pi * cos(angle))
        fold = 0.026 * sin(tau * v) - 0.14 * lateral
        return (
            side * (spread + lateral),
            -0.80 - (0.376 - 0.006 * side) * v + 0.19 * lateral,
            fold + rib * fullness * sin(angle),
        )

    mint = Paint(0x50F9D5, 7)
    iris = Paint(0x9E49ED, 7)
    first = mesh.count
    mesh.patch(lobe, 28, 20, mint, wrap=True, flip=side < 0, motion=TAIL)
    for index in range(first, mesh.count):
        offset = 16 * index
        u, v = mesh.vertices[offset + 6 : offset + 8]
        across = 0.5 + 0.5 * cos(tau * u)
        base = lerp(iris.rgb, mint.rgb, across)
        tip = lerp(PINK.rgb, IVORY.rgb, across)
        mesh.vertices[offset + 8 : offset + 11] = array("f", lerp(base, tip, v**2))
    for u in (0.0, 0.19, 0.31, 0.5, 0.69, 0.81):
        rim = u in (0.0, 0.5)
        mesh.tube(
            lambda t, u=u: lobe(u, t),
            0.006 if rim else 0.0035,
            GOLD if rim else PEARL,
            20,
            4,
            motion=TAIL,
        )
    for u in (0.25, 0.75):
        for i in range(4):
            mesh.bead(
                lobe(u, 0.41 + 0.11 * i), 0.011 - 0.0015 * i, PEARL, 7, motion=TAIL
            )
    mesh.bead(lobe(0, 1), 0.016, LIGHT, 8, motion=TAIL)


def mermaid_tail(mesh: Mesh) -> None:
    tail_scales(mesh)
    for v in (0.885, 0.948):
        mesh.tube(lambda u, v=v: tail_surface(u, v), 0.009, GOLD, 24, 6, motion=TAIL)
    for i in range(10):
        mesh.bead(tail_surface(i / 10, 0.917, 0.005), 0.011, PEARL, 6, motion=TAIL)
    mesh.bead((0, -0.80, 0), 0.066, Paint(0x10ADA6, 7), 12, motion=TAIL)
    for side in (-1, 1):
        tail_fluke(mesh, side)


def body(mesh: Mesh) -> None:
    mermaid_tail(mesh)
    mesh.bead((0, -0.328, 0), (0.192, 0.222, 0.169), ROSE, 26)
    petal_skirt(mesh)
    for side in (-1, 1):
        joint = LEFT_ARM if side < 0 else WAND_ARM
        palm = (0.363, -0.285, -0.184) if side > 0 else (-0.393, -0.366, 0.02)
        arm = arch((side * 0.13, -0.222, 0.001), (side * 0.268, -0.26, -0.035), palm)
        mesh.tube(arm, lambda t: 0.094 - 0.039 * t, KNIT, 12, 14, motion=joint)
        mesh.bead(arm(0.76), 0.080, GOLD, 12, motion=joint)
        mesh.bead(palm, (0.085, 0.092, 0.083), SKIN, 18, motion=joint)
        mesh.bead(add(palm, (-0.041 * side, 0.041, -0.032)), 0.043, SKIN, motion=joint)

    def cape(u: float, v: float) -> Vec:
        angle = u * tau
        r = 0.146 + 0.127 * v
        return (
            sin(angle) * r,
            -0.129 - v * (0.184 + cos(angle * 10) * 0.02),
            cos(angle) * r * 0.877,
        )

    mesh.patch(cape, 64, 8, KNIT, flip=True, wrap=True, uv=(1.17, 0.15))
    mesh.tube(lambda t: cape(t, 1), 0.009, GOLD, 80)
    for i in range(40):
        u = i / 40
        mesh.bead(cape(u, 0.85), 0.0085, PEARL if i % 4 else GOLD, 6)
    for side in (-1, 1):
        mesh.bead((0, -0.24, side * 0.209), (0.069, 0.071, 0.041), GOLD, 16)
        mesh.bead((0, -0.236, side * 0.231), 0.044, PEARL, 16)
        for i in range(12):
            a = i * tau / 12
            mesh.bead(
                (sin(a) * 0.055, -0.238 + cos(a) * 0.055, side * 0.235), 0.009, GOLD, 6
            )


def veil(mesh: Mesh) -> None:
    # Keep both ribbons on the left of the brooch. Only a little depth is
    # needed here, since the pitch of the swimmer lifts the ends as she dives.
    for side in (-1, 1):

        def ribbon(u: float, v: float, side=side) -> Vec:
            w = u * 2 - 1
            phase = 2.71 * pi * v + 0.43 * side
            width = (0.017 + 0.117 * sin(pi * v) ** 0.79) * (1 - 0.22 * sin(phase))
            fold = 0.57 * cos(phase) + 0.15 * side
            lift = (0.093 + 0.031 * v) * sin(phase) * sin(pi * v * 0.78)
            drop = v * (0.227 - 0.183 * side)
            return (
                -0.021 - (1.211 + side * 0.093) * v + w * width * fold,
                -0.239 - drop + lift + w * width * cos(fold),
                0.251
                + v * (0.376 - 0.075 * side)
                + width * (w * sin(fold) - 0.33 * w * w),
            )

        def billow(u: float, v: float) -> float:
            return v**1.48

        fabric = 0xF69CDC if side > 0 else 0xD5A1FF
        mesh.patch(ribbon, 8, 48, Paint(fabric, 7, 0.32), motion=billow)
        for edge in (0.0, 1.0):
            mesh.tube(
                lambda t, edge=edge: ribbon(edge, t),
                0.004,
                Paint(0xFFE1AC, 3, 0.74, 1.14),
                48,
                4,
                motion=billow,
            )

        def embroidery(v: float, side=side) -> Vec:
            return ribbon(0.51 + 0.277 * sin(v * 15 + side), v)

        mesh.tube(embroidery, 0.0026, LIGHT, 40, 4, motion=billow)
        for i in range(24):
            v = (i + 1) / 25
            u = 0.5 + 0.386 * sin(v * 18 + side)
            mesh.bead(
                ribbon(u, v), 0.0035 if i % 3 else 0.006, GOLD, 5, motion=billow(0, v)
            )
        for i in range(8):
            v = (i + 1) / 9
            p = embroidery(v)
            mesh.bead(p, 0.0105, GLINT, 6, motion=billow(0, v))
            if i % 2:
                for axis in (X, Y):
                    mesh.tube(
                        line(add(p, scale(axis, -0.03)), add(p, scale(axis, 0.03))),
                        lambda t: 0.001 + 0.008 * (1 - abs(t * 2 - 1)),
                        LIGHT,
                        2,
                        4,
                        motion=billow(0, v),
                    )


def wand(mesh: Mesh) -> None:
    mesh.part = 1
    handle = (0.245, -0.408, -0.115)
    star = (0.665, 0.03, -0.36)
    mesh.tube(line(handle, star), 0.014, GOLD, 6, 12)
    mesh.bead(handle, 0.025, PEARL)
    for t in (0.061, 0.712, 0.766):
        mesh.bead(lerp(handle, star, t), 0.024, GOLD)
    points = []
    for i in range(10):
        radius = 0.146 if i % 2 == 0 else 0.069
        angle = i * pi / 5 + 0.16
        points.append(add(star, (radius * sin(angle), radius * cos(angle), 0.0)))
    for i, a in enumerate(points):
        b = points[(i + 1) % 10]
        mesh.tube(line(a, b), 0.006, LIGHT, 2, 6)
        mesh.bead(a, 0.0065, GLINT, 6)
        for side in (-1, 1):
            tip = add(star, (0, 0, side * 0.061))

            def facet(u: float, v: float, a=a, b=b, tip=tip) -> Vec:
                return lerp(lerp(a, b, u), tip, 0.998 * v)

            paint = Paint(0xFF74BB if i % 2 else 0xFFC2DC, 3, glow=2.72)
            mesh.patch(facet, 2, 2, paint, flip=side > 0)
            mesh.tube(line(a, tip), 0.003, GLINT, 2, 4)


def sorceress() -> Mesh:
    mesh = Mesh()
    for part in (face, gills, witch_hat):
        part(mesh)
    # Freckles, gills and hat jewels turn together. Keep the blink marker.
    for weight in range(13, len(mesh.vertices), 16):
        if mesh.vertices[weight] == 0:
            mesh.vertices[weight] = HEAD
    for part in (body, veil, wand):
        part(mesh)
    return mesh


def magnifier() -> Mesh:
    """Local origin at the palm. The post pass magnifies the open aperture."""
    m = Mesh()
    jade = Paint(0x108593, 1)
    turquoise = Paint(0x68F4DB, 3, glow=1.6)
    center = (1.36, 0.0, 0.0)

    def rim(t: float, radius: float, z: float) -> Vec:
        angle = tau * t
        return add(center, (radius * cos(angle), radius * sin(angle), z))

    m.tube(line((-0.18, 0, 0), (0.65, 0, 0)), 0.052, GOLD, 5, 14)
    m.tube(
        line((-0.15, 0, 0), (0.398, 0, 0)),
        lambda t: 0.057 + 0.011 * cos(t * tau),
        jade,
        18,
        14,
    )
    for x in (-0.148, 0.362, 0.417, 0.54):
        m.bead((x, 0, 0), (0.029, 0.076, 0.076), GOLD, 14)
    m.bead((-0.195, 0, 0), 0.068, PEARL, 14)
    m.bead((0.512, 0, 0), (0.114, 0.078, 0.078), ROSE, 14)
    m.bead((0.512, 0, 0.068), 0.034, LIGHT, 10)
    m.tube(lambda t: rim(t, 0.757, 0), 0.049, GOLD, 112, 12)
    m.tube(lambda t: rim(t, 0.757, 0.042), 0.022, jade, 112, 8)
    m.tube(lambda t: rim(t, 0.712, 0.018), 0.010, turquoise, 96, 6)
    m.tube(lambda t: rim(t, 0.792, 0.029), 0.013, GOLD, 96, 6)
    for i in range(24):
        m.bead(rim(i / 24, 0.757, 0.062), 0.018 if i % 3 else 0.027, PEARL, 7)
    for i in range(4):
        m.bead(rim(i / 4 + 0.125, 0.757, 0.047), 0.061, GOLD, 11)
        m.bead(rim(i / 4 + 0.125, 0.757, 0.082), 0.044, ROSE, 10)
        m.bead(rim(i / 4 + 0.125, 0.757, 0.124), 0.016, GLINT, 7)
    return m


def baby_ray() -> Mesh:
    mesh = Mesh()

    def flap(u: float, v: float) -> float:
        return abs(u * 2 - 1) ** 1.65

    def wing(u: float, v: float, side: int = 1) -> Vec:
        a = u * 2 - 1
        b = v * 2 - 1
        sweep = abs(a) ** 1.75
        span = 0.222 * (1.001 - sweep) ** 0.63
        arch = 0.175 * sweep * sweep - 0.074 * sin(pi * sweep)
        thickness = (0.008 + 0.108 * exp(-a * a * 11)) * (1.001 - b * b) ** 0.5
        return (a * 0.525, arch + side * thickness, span * b + 0.123 * sweep)

    mesh.patch(wing, 40, 20, Paint(0xFF79A3, 1), flip=True, motion=flap)
    mesh.patch(lambda u, v: wing(u, v, -1), 40, 20, IVORY, motion=flap)
    for v in (0, 1):
        mesh.tube(
            lambda t, v=v: wing(t, v),
            0.005,
            PINK,
            52,
            5,
            motion=lambda u, t: flap(t, 0),
        )

    for side in (-1, 1):
        mesh.bead((0.093 * side, 0.052, -0.162), (0.028, 0.031, 0.024), EYE, 16)
        mesh.bead((0.093 * side - 0.007, 0.064, -0.184), 0.007, GLINT, 8)
        mesh.bead(
            (side * 0.124, 0.022, -0.187),
            (0.023, 0.011, 0.008),
            ROSE,
            10,
            yaw=side * 0.4,
        )
        for row in range(3):
            for i in range(7 - row):
                u = 0.5 + side * (0.103 + 0.051 * i + 0.02 * row)
                v = 0.27 + 0.19 * row + 0.047 * sin(1.7 * i)
                center = wing(u, v)
                radius = 0.006 + 0.007 * (i % 3 == 1)
                mesh.bead(center, radius, IVORY, 6, motion=flap(u, v))
    mesh.tube(
        arch((-0.042, 0.01, -0.224), (0, -0.029, -0.232), (0.042, 0.01, -0.224)),
        0.0043,
        INK,
        10,
    )
    path = arch((0, -0.004, 0.18), (0.048, -0.162, 0.442), (-0.081, -0.089, 0.764))
    mesh.tube(
        path,
        lambda v: 0.003 + 0.021 * (1 - v) ** 2,
        Paint(0xFF78A1, 1),
        24,
        8,
        motion=lambda u, v: v * v,
    )
    mesh.bead(path(1), (0.012, 0.012, 0.021), PEARL, 8, motion=1)
    return mesh


def moon_jelly() -> Mesh:
    mesh = Mesh()
    # Interior first. A thin pink rosette can be seen through the outer dome.
    lilac = Paint(0xE984FF, 6, 0.64, 1.34)
    rose = Paint(0xFF76BA, 6, 0.85, 1.86)
    rim = Paint(0xFFB1BE, 6, 0.88, 2.75)
    glint = Paint(0xFFE7BD, 6, 0.95, 4.1)
    blue = Paint(0x9FE5FF, 6, 0.52, 1.55)
    mesh.bead((0, 0.161, 0), (0.184, 0.085, 0.184), rose, 14)
    for i in range(4):
        phase = i * pi / 2

        def clover(t: float, phase=phase) -> Vec:
            angle = tau * t
            x = 0.129 + 0.112 * cos(angle)
            z = 0.082 * sin(angle)
            return (
                x * cos(phase) - z * sin(phase),
                0.362 - 1.14 * (x * x + z * z),
                x * sin(phase) + z * cos(phase),
            )

        center = (0.13 * cos(phase), 0.353, 0.13 * sin(phase))
        mesh.patch(
            lambda u, v, center=center: lerp(center, clover(u), 0.001 + 0.999 * v),
            20,
            3,
            rose,
            wrap=True,
        )
        mesh.tube(clover, 0.013, rim, 24, 5)

    for i in range(4):
        phase = i * pi / 2

        def ruffle(u: float, v: float, phase=phase) -> Vec:
            swirl = phase + 1.67 * pi * v
            taper = 0.078 + 0.101 * (1 - v)
            d = (u - 0.5) * 2
            radius = 0.14 + d * taper + 0.026 * sin(v * 40 + d)
            y = 0.193 - v * (1.17 + 0.19 * sin(phase)) + abs(d) * 0.062 * sin(v * 56)
            return radius * sin(swirl), y, radius * cos(swirl)

        mesh.patch(ruffle, 6, 52, lilac if i % 2 else blue, motion=lambda u, v: v)
        mesh.tube(lambda t: ruffle(1, t), 0.008, rim, 52, 4, motion=lambda u, v: v)
        mesh.patch(
            lambda u, v: ruffle(u * 0.085, v),
            1,
            52,
            rose,
            motion=lambda u, v: v,
        )

    for i in range(18):
        phi = i * tau / 18

        def filament(t: float, phi=phi) -> Vec:
            angle = phi + 0.72 * t + 0.105 * sin(9.1 * t + phi)
            radius = 0.407 + 0.04 * cos(phi + t * 10) - 0.154 * t
            y = 0.027 - t * (1.27 + 0.36 * cos(phi * 5 + 0.78))
            return radius * sin(angle), y, radius * cos(angle)

        mesh.tube(
            filament,
            lambda v: 0.0014 + 0.005 * (1 - v),
            rose if i % 3 else blue,
            21,
            4,
            motion=lambda u, v: v,
        )
        if i % 2:
            mesh.bead(filament(1), 0.009, rim, 5, motion=1)

    def bell(u: float, v: float) -> Vec:
        theta = u * tau
        latitude = v * (pi / 2 - 0.004)
        fold = cos(14 * theta) * (1 - v) ** 3
        radius = (0.491 + 0.018 * fold) * cos(latitude)
        return (
            radius * sin(theta),
            0.425 * sin(latitude) + 0.034 * fold,
            radius * cos(theta),
        )

    def lace(u: float, v: float) -> Vec:
        angle = u * tau
        x, y, z = bell(u, 0)
        wave = cos(angle * 28)
        gather = 1 - (0.052 + 0.047 * wave) * v
        return x * gather, y - (0.078 - 0.021 * wave) * v, z * gather

    mesh.patch(lace, 112, 4, Paint(0xFF8FD5, 6, 0.45, 1.53), wrap=True, motion=0.155)
    mesh.patch(
        lambda u, v: lace(u, 0.855 + 0.145 * v),
        112,
        1,
        rim,
        wrap=True,
        motion=0.155,
    )
    mesh.patch(
        bell,
        70,
        18,
        Paint(0xB49BFF, 6, 0.42, 0.92),
        wrap=True,
        motion=lambda u, v: 0.155 * (1 - v),
    )
    mesh.tube(lambda t: bell(t, 0), 0.009, rim, 112, 5, motion=0.155)
    for i in range(14):
        mesh.tube(
            lambda t, i=i: bell(i / 14, t * 0.89),
            0.0026,
            rose,
            12,
            4,
            motion=lambda u, v: 0.155 * (1 - v),
        )
        mesh.bead(bell((i + 0.5) / 14, 0.047), 0.0105, rim, 5, motion=0.15)
        # Two fine radial threads between the raised ribs.
        for offset in (0.323, 0.677):
            middle = (i + offset) / 14
            mesh.patch(
                lambda u, v, middle=middle: bell(
                    middle + 0.0015 * (u - 0.5), 0.646 * v
                ),
                1,
                11,
                Paint(0xFFA8DC, 6, 0.4, 1.65),
                motion=lambda u, v: 0.155 * (1 - v * 0.646),
            )
        # Keep the four rays tangent to the bell. Each mark is one small fan
        # of triangles rather than a pair of crossed tubes.
        for j in range(3):
            center_u = (i + 0.18 + j * 0.315) / 14
            center_v = 0.097 + 0.176 * j + 0.063 * sin(i * 5 + j * 2.4)
            radius = 0.029 if j == 0 else 0.013 + 0.007 * cos(i + j)

            def sparkle(u: float, v: float, x=center_u, y=center_v, r=radius) -> Vec:
                a = u * tau
                size = (1.0 if round(u * 8) % 2 == 0 else 0.29) * (1 - 0.997 * v)
                du = cos(a) * size * r / (3.08 * cos(y * pi / 2))
                dv = sin(a) * size * r / 0.58
                return scale(bell(x + du, y + dv), 1.012)

            mesh.patch(sparkle, 8, 1, glint, wrap=True, motion=0.155 * (1 - center_v))
    return mesh


def main() -> None:
    target = Path(__file__).resolve().parents[1] / "assets" / "characters.mesh"
    with atomic_output(target) as stream:
        hero = sorceress()
        assert len(hero.solid) + len(hero.translucent) <= 230_000 * 3
        hero.write(stream, 150_000)
        baby_ray().write(stream, 10_000)
        moon_jelly().write(stream, 12_000)
    with atomic_output(target.with_name("lens.mesh")) as stream:
        magnifier().write(stream, 9_000)


if __name__ == "__main__":
    main()
