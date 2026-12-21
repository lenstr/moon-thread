#!/usr/bin/env -S uv run --script
# /// script
# requires-python = ">=3.15"
# ///
"""Build a silver reef fish with a forked tail and bands of yellow and teal."""

from math import cos, exp, pi, sin, tau
from pathlib import Path

from characters import EYE, GLINT, Mesh, Paint, Vec

SILVER = Paint(0xD5F9FF, 1)
SUN = Paint(0xFFBD27, 1)
PEEL = Paint(0xF78527)
BLUE = Paint(0x045E90, 1)


def tail_weight(z: float) -> float:
    return min(1.0, max(0.0, (z + 0.21) / 0.70) ** 1.53)


def flank(mesh: Mesh, start: float, end: float, paint: Paint, rows: int) -> None:
    def section(u: float, v: float) -> Vec:
        t = start + (end - start) * v
        phi = tau * u
        # The curved banding follows the gill plate towards the belly.
        angle = pi * (t - 0.5) * 0.998
        height = cos(angle) * (1.0 - 0.52 * t)
        x = 0.118 * height * sin(phi)
        y = 0.218 * height * cos(phi)
        z = (
            -0.085
            + 0.415 * sin(angle)
            + height * (0.046 * sin(phi) ** 2 + 0.046 * cos(phi))
        )
        return x, y, z

    mesh.patch(
        section,
        16,
        rows,
        paint,
        wrap=True,
        flip=True,
        motion=lambda u, v: tail_weight(section(u, v)[2]),
    )


def fork(u: float, v: float) -> Vec:
    h = u * 2 - 1
    x = 0.008 * sin(tau * u * 4) * v
    y = (0.029 + 0.147 * v) * h
    z = 0.245 + v * (0.132 + 0.14 * abs(h) ** 1.6 - 0.021 * h**10)
    return x, y, z


def fin(mesh: Mesh, side: int) -> None:
    def sail(u: float, v: float) -> Vec:
        x = v * 0.013 * sin(u * 3 * pi)
        y = side * (
            0.037 + 0.08 * sin(u * pi) + v * 0.127 * exp(-((u - 0.42) ** 2) * 6.3)
        )
        return x, y, -0.333 + 0.507 * u + 0.193 * v

    def paddle(u: float, v: float) -> Vec:
        return (
            side * (0.07 + 0.106 * v),
            -0.022 - 0.073 * v + 0.052 * u,
            -0.17 + 0.119 * v + 0.041 * u,
        )

    for shape in (sail, paddle):
        mesh.patch(
            shape,
            8,
            3,
            SUN,
            flip=side > 0,
            motion=lambda u, v, shape=shape: tail_weight(shape(u, v)[2]),
        )


def reef_fish() -> Mesh:
    mesh = Mesh()
    stripes = (
        (0.29, SILVER, 6),
        (0.345, BLUE, 2),
        (0.486, SILVER, 4),
        (0.578, SUN, 3),
        (0.625, BLUE, 2),
        (0.761, SILVER, 3),
        (1.0, PEEL, 4),
    )
    start = 0.0
    for end, paint, rows in stripes:
        flank(mesh, start, end, paint, rows)
        start = end

    for side in (-1, 1):
        fin(mesh, side)
        mesh.bead((side * 0.066, 0.042, -0.362), 0.039, SUN, 8)
        mesh.bead((side * 0.076, 0.045, -0.365), 0.034, EYE, 8)
        mesh.bead((side * 0.104, 0.056, -0.375), 0.008, GLINT, 5)
    mesh.patch(fork, 12, 4, SUN, motion=lambda u, v: tail_weight(fork(u, v)[2]))
    return mesh


def main() -> None:
    target = Path(__file__).resolve().parents[1] / "assets" / "fish.mesh"
    target.parent.mkdir(exist_ok=True)
    with target.open("wb") as stream:
        reef_fish().write(stream, 1300)


if __name__ == "__main__":
    main()
