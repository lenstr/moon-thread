#!/usr/bin/env -S uv run --script
# /// script
# requires-python = ">=3.15"
# ///
"""A sea turtle, built in a local frame facing -Z. Positive weights move the fins."""

from math import cos, pi, sin, sqrt, tau
from pathlib import Path

from characters import EYE, GLINT, LIGHT, Mesh, Paint, Vec, add, arch
from prepare import atomic_output

SKIN = Paint(0x50C9B0)
JADE = Paint(0x229886)
BELLY = Paint(0xFFE7AA)
GOLD = Paint(0xF9BC68, 2)
SHELL = Paint(0x13485A)
SPOTS = Paint(0x237B77)
CELLS = (Paint(0x36A593), Paint(0x67C694), Paint(0x228B8E), Paint(0x329F88))


def plate(x: float, z: float, offset=0.0) -> Vec:
    r = (x / 0.81) ** 2 + (z / 1.01) ** 2
    return x, 0.045 + 0.473 * sqrt(max(0.01, 1 - r)) + offset, z


def carapace(m: Mesh) -> None:
    m.bead((0, -0.035, 0.0), (0.786, 0.28, 1.01), BELLY, 40)
    m.bead((0, 0.04, 0), (0.81, 0.473, 1.01), SHELL, 52)
    for i, y in enumerate((0.045, 0.088)):
        m.tube(
            lambda t, y=y: (
                0.81 * sin(t * tau),
                y + 0.02 * sin(t * tau * 15),
                cos(t * tau),
            ),
            0.043 if i == 0 else 0.018,
            BELLY if i == 0 else GOLD,
            84,
        )
    for row in range(-2, 3):
        for col in range(-2, 3):
            x = col * 0.342
            z = (row + 0.5 * (col % 2)) * 0.405
            if (x / 0.71) ** 2 + (z / 0.905) ** 2 > 1:
                continue

            def cell(u: float, v: float, x=x, z=z) -> Vec:
                a = u * tau
                k = max(0.001, v) * 0.85 / cos((a % (pi / 3)) - pi / 6)
                return plate(
                    x + 0.215 * k * cos(a),
                    z + 0.224 * k * sin(a),
                    0.032 * (1 - v) + 0.008,
                )

            m.patch(cell, 24, 5, CELLS[(row + col * 2) % 4], wrap=True)
            m.tube(lambda t: cell(t, 0.92), 0.009, GOLD, 24, 5)
            if col == 0:
                m.tube(lambda t: cell(t, 0.47), 0.007, BELLY, 24, 4)
                m.bead(plate(x, z, 0.035), 0.034, LIGHT, 8)


def flippers(m: Mesh, side: int) -> None:
    for hind in (False, True):
        size = 0.62 if hind else 1.0

        def fin(u: float, v: float, size=size, hind=hind) -> Vec:
            w = 0.31 * (0.006 + sin(pi * v**0.72) ** 0.72) * size
            x = 0.44 + size * (1.14 * v + 0.35 * sin(v * pi))
            z = (
                (0.43 if hind else -0.52)
                + (0.77 if hind else 0.44) * v
                - 0.84 * size * sin(v * 3)
            )
            return (
                side * x,
                -0.045 + w * sin(tau * u) * 0.26 - 0.29 * v * v,
                z + w * cos(tau * u),
            )

        m.patch(fin, 16, 23, SKIN, wrap=True, motion=lambda u, v: v**1.25)
        for i in range(2, 11):
            v = i / 12
            for u in (0.11, 0.34):
                p = add(fin(u, v), (0, 0.001, 0))
                m.bead(p, (0.042, 0.012, 0.064), SPOTS, 7, motion=v**1.25)
        m.tube(lambda t: fin(0, t), 0.014, BELLY, 23, 5, motion=lambda u, v: v**1.25)


def head(m: Mesh):
    m.bead((0, -0.06, -0.89), (0.27, 0.22, 0.47), JADE, 20)
    m.bead((0, 0.08, -1.23), (0.375, 0.354, 0.40), SKIN, 40)
    m.bead((0, -0.05, -1.33), (0.334, 0.235, 0.34), BELLY, 30)
    for side in (-1, 1):
        m.bead((side * 0.226, 0.137, -1.525), (0.103, 0.139, 0.083), EYE, 24)
        m.bead((side * 0.23, 0.175, -1.602), 0.033, GLINT, 12)
        m.bead((side * 0.203, 0.097, -1.601), 0.014, GLINT, 8)
        m.bead((side * 0.069, 0.041, -1.639), (0.013, 0.02, 0.012), SHELL)
        for i in range(3):
            m.bead(
                (side * (0.284 + 0.024 * i), 0.004, -1.51 + i * 0.04), 0.021, BELLY, 8
            )
        for i in range(4):
            m.bead(
                (side * (0.06 + 0.055 * i), 0.424 - 0.024 * i, -1.21 - 0.06 * (i % 2)),
                (0.034, 0.014, 0.041),
                SPOTS,
                8,
            )
    m.tube(
        arch((-0.15, -0.054, -1.637), (0, -0.134, -1.704), (0.15, -0.054, -1.637)),
        0.012,
        SHELL,
    )


def main():
    m = Mesh()
    carapace(m)
    head(m)
    for side in (-1, 1):
        flippers(m, side)
    target = Path(__file__).resolve().parents[1] / "assets" / "turtle.mesh"
    with atomic_output(target) as stream:
        m.write(stream, 48000)


if __name__ == "__main__":
    main()
