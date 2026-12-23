"""Lumi's shell bed and an open house on the first corner of Pearl Street."""

from math import cos, pi, sin, tau

from city import (
    AMBER,
    IRIS,
    IVORY,
    NACRE,
    OPAL,
    PALE,
    ROSE,
    SEA,
    TURQUOISE,
    arch,
    band,
    flower_box,
    island,
    pillar,
    polar,
    roof,
    turned,
    up,
    window,
)
from reef import GILT, GOLD, LIGHT, PEARL, Vec, add, bulb, mix, tube

YARN = 4
PLUM: Vec = (0.50, 0.19, 0.58)
BLUSH: Vec = (1.0, 0.61, 0.79)
LILAC: Vec = (0.75, 0.50, 1.0)


def piping(p: Vec, width: float, depth: float, thickness: float, tint: Vec) -> None:
    points = [
        add(p, (width * cos(i * tau / 48), 0, depth * sin(i * tau / 48)))
        for i in range(49)
    ]
    tube(points, [thickness] * len(points), tint, PEARL, 7)


def star(p: Vec, radius: float) -> None:
    for i in range(5):
        a = i * tau / 5
        point = add(p, (radius * sin(a), radius * cos(a), 0))
        tube([p, point], [radius * 0.35, 0.009], PALE, LIGHT, 7, emission=2.3)
    bulb(p, (radius * 0.38, radius * 0.38, radius * 0.23), PALE, LIGHT, 9, emission=2.3)


def bed(p: Vec) -> None:
    # The origin sits on the seam of the mattress. Low curved feet leave
    # a gap under the shell. Its collidable base supports the soft layers.
    for sign in (-1, 1):
        for side in (-1, 1):
            foot = add(p, (sign * 1.25, -1.05, side * 0.56))
            turned(
                foot,
                [(0, 0.18), (0.12, 0.22), (0.32, 0.08), (0.67, 0.14)],
                GILT,
                10,
                GOLD,
            )
            bulb(up(foot, 0.25), (0.165, 0.15, 0.165), IVORY, PEARL, 9)
    bulb(up(p, -0.4), (2.05, 0.42, 1.10), PLUM, NACRE, 28)
    piping(up(p, -0.37), 2.06, 1.1, 0.065, GILT)
    bulb(up(p, -0.10), (1.98, 0.33, 1.05), BLUSH, YARN, 32)
    piping(up(p, -0.065), 1.98, 1.05, 0.04, IVORY)
    # Fluted headboard, shell lips and pearl edging.
    for i in range(-6, 7):
        a = i * 0.19
        foot = add(p, (-1.43, -0.32, 0.08 * i))
        tip = add(p, (-1.87 - 0.13 * cos(a), 0.12 + 1.12 * cos(a), 1.04 * sin(a)))
        middle = mix(foot, tip, 0.70)
        color = mix(ROSE, BLUSH, 0.68 if i % 2 else 0.25)
        tube([foot, middle, tip], [0.095, 0.197, 0.107], color, NACRE, 9)
        bulb(tip, (0.117, 0.123, 0.123), IVORY, PEARL, 9)
    pillow = add(p, (-0.84, 0.22, -0.035))
    bulb(pillow, (0.71, 0.205, 0.74), IVORY, YARN, 26)
    piping(pillow, 0.703, 0.74, 0.035, GILT)
    for i in range(22):
        bead = polar(pillow, i * tau / 22, 0.72)
        bulb(bead, (0.07, 0.075, 0.075), BLUSH, YARN, 8)
    # A folded quilt across the lower half of the bed with a rolled cuff.
    blanket = add(p, (0.64, 0.045, 0))
    bulb(blanket, (1.33, 0.283, 1.07), IRIS, YARN, 40, emission=-1)
    tube(
        [
            add(p, (-0.13, -0.09, -1.02)),
            add(p, (-0.20, 0.26, -0.77)),
            add(p, (-0.24, 0.317, 0)),
            add(p, (-0.20, 0.26, 0.77)),
            add(p, (-0.13, -0.09, 1.02)),
        ],
        [0.053, 0.089, 0.092, 0.089, 0.053],
        BLUSH,
        YARN,
        10,
        emission=-1,
    )
    for j in range(28):
        a = j * pi / 27
        seat = add(blanket, (1.32 * cos(a), -0.02, 1.066 * sin(a)))
        end = up(seat, -0.17 - 0.063 * cos(a * 8))
        tube([seat, end], [0.027, 0.023], BLUSH, YARN)
        bulb(end, (0.061, 0.078, 0.061), IVORY, PEARL, 8)
    # A footboard low enough to see the tail from the doorway.
    for j in range(-4, 5):
        angle = j * 0.22
        tip = add(p, (1.95 * cos(angle), 0.10 + 0.3 * cos(angle), sin(angle)))
        tube([up(tip, -0.53), tip], [0.12, 0.08], BLUSH, NACRE, 8)
        bulb(tip, (0.094, 0.10, 0.10), GILT, PEARL, 8)


def moon(p: Vec, size: float) -> None:
    chain = []
    radii = []
    for i in range(23):
        angle = 1.08 + i * 4.12 / 22
        chain.append(add(p, (size * cos(angle), size * sin(angle), 0)))
        radii.append(size * (0.018 + 0.34 * sin(i * pi / 22)))
    tube(chain, radii, AMBER, LIGHT, 10, emission=2.7)
    star(add(p, (size * 0.46, size * 0.16, 0)), size * 0.58)


def nightstand(base: Vec) -> None:
    turned(
        base,
        [(0, 0.49), (0.15, 0.55), (0.41, 0.36), (0.82, 0.43), (0.9, 0.56)],
        TURQUOISE,
        16,
    )
    band(up(base, 0.15), 0.53, 0.042, 16)
    bulb(up(base, 0.93), (0.62, 0.096, 0.62), OPAL, NACRE, 16)
    bulb(up(base, 1.13), (0.23, 0.18, 0.23), GILT, GOLD, 12)
    moon(up(base, 1.65), 0.37)


def house(base: Vec) -> None:
    island(base, 4.23)
    # Matched columns at the sides of the open doorway. Rear pillars frame
    # the windows, so the bed can be seen against water through the gaps.
    for i in range(6):
        a = i * pi / 3
        pillar(polar(base, a, 3.98), 4.15, 0.29)
        b = a + pi / 6
        start = polar(base, b, 3.98 * cos(pi / 6), 4.15)
        arch(start, b + pi / 2, 1.99, 1.36, 0.28, OPAL)
        if sin(b) < -0.1:
            low = polar(base, b, 3.84)
            turned(
                low,
                [(0, 1.1), (1.36, 1.4), (2.81, 1.17), (4.68, 0.73), (5.48, 0.06)],
                IRIS,
                16,
            )
            window(polar(low, b + pi, 1.24, 2.50), b + pi, 0.73, 1, SEA)
    crown = up(base, 5.46)
    roof(crown, 4.22, 3.86, ROSE, 1)
    moon(add(crown, (0, 0.57, 4.28)), 0.53)
    for side in (-1, 1):
        flower_box(add(base, (side * 2.85, 0.35, 2.18)), 0.86)
        for j in range(3):
            start = add(crown, (side * (0.98 + 0.66 * j), -0.17, 1.65))
            end = up(start, -0.76 - 0.37 * (j % 2))
            tube([start, end], [0.02, 0.016], GILT, GOLD)
            star(end, 0.16 + 0.048 * j)


def build(p: Vec) -> None:
    base = up(p, -1.20)
    house(base)
    # Two gold stitches surround a rug under the bed.
    bulb(up(base, 0.096), (3.1, 0.06, 2.48), TURQUOISE, YARN, 36)
    for size in (2.31, 2.43):
        piping(up(base, 0.124), size * 1.26, size, 0.027, GILT)
    nightstand(add(base, (-2.56, 0.14, 1.0)))
    flower_box(add(base, (2.48, 0.44, -1.11)), 0.85)
    bed(p)
