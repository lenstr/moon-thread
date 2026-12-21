#!/usr/bin/env -S uv run --script
# /// script
# requires-python = ">=3.15"
# ///
"""A dusk-blue manta with paired cephalic fins and embroidered wings."""

from math import cos, exp, pi, sin, sqrt, tau
from pathlib import Path

from characters import (
    EYE,
    GLINT,
    GOLD,
    IVORY,
    LIGHT,
    PEARL,
    Mesh,
    Paint,
    Vec,
    add,
    arch,
)
from prepare import atomic_output

DUSK = Paint(0x31468C)
OCEAN = Paint(0x247D9B)
BAND = Paint(0x77E0E2, 1)
ROSE = Paint(0xFA7EBE)
LUMEN = Paint(0x6EFAFF, 3, glow=2.3)


def wing(a: float, b: float, side: float = 1) -> Vec:
    r = abs(a)
    sweep = r**1.59
    chord = 1.53 * (1.001 - r**1.29) ** 1.32
    ridge = 0.41 * r**3 - 0.21 * sin(pi * r) + 0.09 * b
    height = (0.046 + 0.42 * exp(-16 * r * r)) * sqrt(1.001 - b * b)
    return 3.65 * a, ridge + side * height, chord * b + 0.79 * sweep


def back(m: Mesh) -> None:
    m.patch(lambda u, v: wing(2 * u - 1, 2 * v - 1), 88, 32, DUSK, flip=True)
    m.patch(lambda u, v: wing(2 * u - 1, 2 * v - 1, -1), 88, 32, PEARL)
    for edge in (-1, 1):
        m.tube(lambda t, edge=edge: wing(2 * t - 1, edge), 0.027, GOLD, 96, 7)
    # The same position function places the spots, piping and cloth.
    for sign in (-1, 1):
        for end in (-1, 1):

            def hem(u: float, v: float, sign=sign, end=end) -> Vec:
                a = sign * (0.14 + 0.85 * u)
                w = 0.23 + 0.077 * cos(29 * a)
                return add(wing(a, end * (0.965 - v * w)), (0, 0.011, 0))

            m.patch(hem, 54, 7, OCEAN, flip=sign == end)
            m.tube(lambda t: hem(t, 1), 0.024, BAND, 57, 6)
        for k in range(5):
            for i in range(10 - k):
                a = sign * (0.24 + 0.068 * i + 0.018 * sin(k * 3.7))
                b = (k - 2) * 0.214 + 0.10 * cos(i * 1.88)
                point = add(wing(a, b), (0, 0.012, 0))
                large = (i + 2 * k) % 4 == 1
                radius = 0.051 if large else 0.019
                m.bead(point, (radius, 0.019, radius), LUMEN if large else IVORY, 7)
        for j in range(4):
            a = 0.286 + j * 0.138

            def moon(t: float, a=a, sign=sign) -> Vec:
                angle = t * tau
                r = 1 + 0.26 * cos(4 * angle)
                u = sign * (a + 0.046 * r * cos(angle))
                return add(wing(u, 0.18 * r * sin(angle)), (0, 0.021, 0))

            m.tube(moon, 0.014, GOLD, 25, 5)
    for radius, color in ((0.60, GOLD), (0.52, ROSE), (0.40, LUMEN)):

        def saddle(t: float, radius=radius) -> Vec:
            p = wing(radius * sin(t * tau) / 3.65, radius * cos(t * tau) / 1.53)
            return add(p, (0, 0.024, 0))

        m.tube(saddle, 0.026, color, 48, 7)


def face(m: Mesh) -> None:
    for side in (-1, 1):
        horn = arch(
            (0.71 * side, -0.02, -1.02),
            (1.07 * side, 0.16, -1.53),
            (0.64 * side, 0.30, -1.86),
        )
        m.tube(horn, lambda t: 0.151 - t * 0.127, BAND, 21, 12)
        m.bead(horn(1), 0.064, LUMEN, 8)
        m.bead((0.45 * side, 0.094, -1.18), (0.17, 0.18, 0.116), DUSK, 22)
        m.bead((0.45 * side, 0.106, -1.258), (0.113, 0.13, 0.084), EYE, 18)
        m.bead((0.45 * side - 0.038, 0.16, -1.32), 0.041, GLINT, 10)
        m.bead(
            (0.61 * side, -0.056, -1.203),
            (0.156, 0.04, 0.029),
            ROSE,
            12,
            yaw=-side * 0.42,
        )
    m.tube(
        arch((-0.19, -0.103, -1.512), (0, -0.23, -1.55), (0.19, -0.103, -1.512)),
        0.015,
        EYE,
    )


def tail(m: Mesh) -> None:
    path = arch((0, -0.06, 1.21), (0, -0.64, 2.45), (0, -0.36, 4.65))
    m.tube(path, lambda v: 0.027 + 0.13 * (1 - v) ** 2, DUSK, 42, 9)
    for i in range(13):
        t = i / 13
        m.bead(path(t), 0.047 + 0.124 * (1 - t) ** 2, GOLD if i % 2 else BAND, 9)
    m.bead(path(1), (0.118, 0.079, 0.26), LIGHT, 15)


def main():
    m = Mesh()
    back(m)
    face(m)
    tail(m)
    path = Path(__file__).resolve().parents[1] / "assets" / "manta.mesh"
    with atomic_output(path) as stream:
        m.write(stream, 42000)


if __name__ == "__main__":
    main()
