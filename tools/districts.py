"""Eight outer reefs. Each has a clear swim lane between the inner sand and its skyline."""

import json
from math import cos, pi, sin, tau
from pathlib import Path
from random import Random

import reef as r
from reef import (
    GILT,
    GOLD,
    ICE,
    JADE,
    LIGHT,
    LILAC,
    PEARL,
    PINK,
    SUN,
    Vec,
    add,
    bulb,
    floor_y,
    mix,
    mul,
    ring,
    rock,
    tube,
)

AMBER: Vec = (1, 0.46, 0.12)
VIOLET: Vec = (0.46, 0.32, 0.98)
FROST: Vec = (0.69, 0.93, 1)
LEAF: Vec = (0.61, 0.94, 0.29)
ROSE: Vec = (1, 0.55, 0.76)
SLATE: Vec = (0.42, 0.56, 0.73)


class Bank:
    def __init__(self, center: Vec, index: int):
        self.center = center
        self.outward = r.unit((center[0], 0, center[2] + 72))
        self.tangent = (self.outward[2], 0.0, -self.outward[0])
        self.rng = Random(2351 + 37 * index)

    def at(self, along: float, y: float, back: float = 0) -> Vec:
        """Local metres along the reef, up from the entrance and away from the lagoon."""
        p = add(self.center, mul(self.tangent, along))
        return add(add(p, (0, y, 0)), mul(self.outward, back))

    def pedestal(self, p: Vec, width: float, color: Vec) -> None:
        x, y, z = p
        h = max(0.7, y - floor_y(x, z) + 1.6)
        rock((x, y - h / 2, z), (width, h / 2, width), mix(SLATE, color, 0.4), 12)
        rock(p, (width * 1.14, 0.76, width), color, 14, 0.08)
        for side in (-1, 1):
            root = add(p, mul(self.tangent, side * width * 0.81))
            root = add(root, (0, -self.rng.uniform(1.7, 4.2), 0))
            rock(root, (width * 0.54, 2.95, width * 0.61), SLATE, 9)
            r.anemone(add(root, (0, 2.8, 0)), 1.1)

    def path(self, color: Vec) -> None:
        # A pair of rows bends towards the local light and depth from open water.
        for side in (-1, 1):
            for j in range(10):
                back = -3 - j * 2.55
                p = self.at(side * (3.4 + j * 0.36), 0.58 * sin(j * 0.75), back)
                u = j / 9
                y = max(floor_y(p[0], p[2]) + 3.2, p[1] * (1 - 0.56 * u))
                point = (p[0], y, p[2])
                bulb(point, (0.12, 0.29, 0.12), color, LIGHT, 7, emission=4.2)
                if j % 3 == 0:
                    tube([point, add(point, (0, -1.32, 0))], [0.07, 0.01], GILT, GOLD)


def clearings(centers: list[Vec], catalogue: Path) -> list[Vec]:
    """Keep the sand around each bottom dweller clear of rocks and tall kelp."""
    homes = []
    for i, entry in enumerate(json.loads(catalogue.read_text())):
        if entry.get("habit") != "Bottom":
            continue
        x, y, z = entry["at"]
        if i >= 10:
            district = (i - 10) // 5
            x, _, z = Bank(centers[district], district).at(x, y, z)
        homes.append((x, floor_y(x, z) + y, z))
    return homes


def sun_shelves(bank: Bank) -> None:
    """Ochre table corals build terraces below a luminous sun wheel."""
    for i, x in enumerate((-28, -19, -10, 0, 10, 19, 28)):
        base = bank.at(x, -5 + 2.8 * cos(i * 2.7), 7.5)
        bank.pedestal(base, 3.5, AMBER)
        for j in range(4):
            angle = j * 2.4 + i
            tip = add(base, (1.4 * cos(angle), 1.8 + j * 1.12, 1.4 * sin(angle)))
            tube([base, tip], [0.44, 0.22], AMBER, PEARL, 7)
            width = 3.0 - j * 0.34
            bulb(tip, (width, 0.31, width), mix(PINK, SUN, j / 4), PEARL, 15)
            ring(tip, width, 0.043, SUN, material=LIGHT, steps=32)
    center = bank.at(0, 6, 8)
    normal = add(bank.outward, (0, 0.04, 0))
    ring(center, 4.4, 0.39, GILT, normal)
    ring(center, 3.96, 0.085, SUN, normal, LIGHT)
    for i in range(24):
        a = tau * i / 24
        d = add(mul(bank.tangent, cos(a)), (0, sin(a), 0))
        tip = add(center, mul(d, 6.05 + (i % 2)))
        tube([add(center, mul(d, 4.52)), tip], [0.38, 0.07], AMBER, GOLD, 7)
        bulb(tip, (0.13, 0.18, 0.13), SUN, LIGHT)


def sea_fans(bank: Bank) -> None:
    for i, x in enumerate((-27, -18, -9, 0, 9, 18, 27)):
        p = bank.at(x, -7.5 + 2.1 * cos(2 * i), 8)
        bank.pedestal(p, 2.4, ROSE)
        size = 10.1 + 3.1 * sin(1.3 * i)
        tint = (PINK, AMBER, ROSE)[i % 3]
        for j in range(15):
            a = (j / 14 - 0.5) * 2.29
            d = add(mul(bank.tangent, sin(a) * 0.72), (0, cos(a), 0))
            stem = []
            for k in range(6):
                t = k / 5
                wave = 0.47 * sin(j * 2.6 + k) * t
                stem.append(add(add(p, mul(d, t * size)), mul(bank.outward, wave)))
            tube(stem, [0.27, 0.21, 0.16, 0.11, 0.08, 0.04], tint, PEARL, 6, tip=SUN)
            for k in range(2, 6):
                tip = add(stem[k], mul(bank.tangent, size * 0.041 * (-1) ** k))
                tube([stem[k - 1], tip], [0.126, 0.036], tint, PEARL, 5)
                bulb(tip, (0.083, 0.12, 0.083), SUN, LIGHT)


def ice_bridges(bank: Bank) -> None:
    previous: Vec | None = None
    for i, x in enumerate((-29, -15, 0, 15, 29)):
        p = bank.at(x, 6.4 + cos(i * 1.1), 8)
        bank.pedestal(p, 3.4, FROST)
        rock(add(p, (0, 1.39, 0)), (4.8, 2.8, 4.1), FROST, 7)
        if previous is None:
            previous = p
            continue
        r.archway(previous, p, 2.41, 5.2)
        for j in range(1, 14):
            root = mix(previous, p, j / 14)
            end = add(root, (0, -bank.rng.uniform(2.4, 6.7), 0))
            tube(
                [root, mix(root, end, 0.54), end],
                [0.81, 0.53, 0.011],
                FROST,
                PEARL,
                6,
                tip=ICE,
            )
            bulb(end, (0.089, 0.16, 0.089), ICE, LIGHT, emission=4)
        previous = p


def kelp_forest(bank: Bank) -> None:
    for i in range(27):
        p = bank.at((i - 13) * 2.34, -9 + 1.4 * sin(i), bank.rng.uniform(6, 11))
        bank.pedestal(p, 1.63, JADE)
        r.kelp(p, bank.rng.uniform(13, 24), i * 2.39, (LEAF, JADE, ICE)[i % 3])
        for j in range(4):
            fruit = add(p, (0.7 * sin(j), 1.4 + j * 1.43, 0.7 * cos(j)))
            bulb(fruit, (0.23, 0.49, 0.23), SUN, LIGHT, 7, emission=3.1)


def midnight_garden(bank: Bank) -> None:
    for i in range(23):
        x = (i - 11) * 2.67
        p = bank.at(x, -4.6 + 2 * cos(i), 8)
        bank.pedestal(p, 1.69, VIOLET)
        glow = (ICE, LILAC, PINK)[i % 3]
        h = bank.rng.uniform(5.3, 14.8)
        crown = add(p, (0, h, 0))
        tip = add(add(crown, (0, -1.41, 0)), mul(bank.outward, -2.35))
        tube(
            [p, add(p, (0, h * 0.84, 0)), crown, tip],
            [0.52, 0.33, 0.2, 0.08],
            VIOLET,
            PEARL,
            7,
        )
        bulb(tip, (0.63, 1.13, 0.63), glow, LIGHT, 10, emission=3.1)
        ring(tip, 0.91, 0.055, GILT, (0.6, 1, 0.13), steps=18)
        for j in range(3):
            r.mooncap(add(p, (sin(j), 0.15, cos(j))), 4.2, glow)


def pearl_caves(bank: Bank) -> None:
    previous: Vec | None = None
    for i, x in enumerate((-30, -18, -6, 6, 18, 30)):
        base = bank.at(x, 4.5 + 1.62 * cos(i), 7.7)
        bank.pedestal(base, 3.15, LILAC)
        if previous is not None:
            crest = add(mix(previous, base, 0.5), (0, 2.3, 0))
            rock(crest, (6.6, 2.9, 6.6), LILAC, 15)
            for j in range(13):
                pendant = mix(previous, base, j / 12)
                drop = 1.7 + 4.5 * (2 * j / 12 - 1) ** 2
                p = add(pendant, (0, -drop, 0))
                tube([crest, p], [0.06, 0.03], GILT, GOLD)
                width = 0.63 if j % 3 == 0 else 0.35
                bulb(p, (width, width, width), ROSE if j % 2 else FROST, PEARL, 12)
                bulb(add(p, (0, -width, 0)), (0.1, 0.12, 0.1), PINK, LIGHT, 6)
        previous = base


def stone_sails(bank: Bank) -> None:
    for i, x in enumerate((-30, -22, -13, -5, 5, 13, 22, 30)):
        p = bank.at(x, -4, 8.6)
        bank.pedestal(p, 3.24, SLATE)
        height = 11 + sin(i) * 3.57
        tip = add(p, (0, height, 0))
        foot = add(p, mul(bank.tangent, 5.83))
        tube([p, tip], [0.42, 0.19], SLATE, PEARL, 9)
        bulb(tip, (0.29, 0.59, 0.29), SUN, LIGHT, 9, emission=4)
        for j in range(12):
            a = mix(p, tip, j / 12)
            b = mix(foot, tip, j / 12)
            curve = [
                add(mix(a, b, k / 8), mul(bank.outward, -1.9 * sin(k * pi / 8)))
                for k in range(9)
            ]
            tube(curve, [0.46] * 9, ICE if j % 3 else FROST, PEARL, 6)
        tube([p, foot, tip], [0.16, 0.15, 0.08], GILT, GOLD, 7)


def lily_meadow(bank: Bank) -> None:
    for i in range(32):
        p = bank.at((i - 16) * 1.98, -8 + 1.51 * cos(i), bank.rng.uniform(6.7, 11))
        bank.pedestal(p, 1.43, LEAF)
        h = bank.rng.uniform(5, 15)
        head = add(p, (0.77 * sin(i), h, 0.8 * cos(i)))
        tube([p, mix(p, head, 0.58), head], [0.43, 0.23, 0.16], JADE, PEARL)
        for j in range(10):
            a = j * tau / 10
            leaf = add(head, (1.96 * cos(a), 0.78, 1.96 * sin(a)))
            tube(
                [head, mix(head, leaf, 0.6), leaf],
                [0.06, 0.58, 0.022],
                PINK if i % 2 else LILAC,
                PEARL,
                7,
                tip=FROST,
            )
        bulb(head, (0.69, 0.95, 0.69), SUN, LIGHT, 10, emission=3)


def build(centers: list[Vec]) -> None:
    reefs = (
        (sun_shelves, SUN),
        (sea_fans, PINK),
        (ice_bridges, ICE),
        (kelp_forest, JADE),
        (midnight_garden, LILAC),
        (pearl_caves, ROSE),
        (stone_sails, FROST),
        (lily_meadow, LEAF),
    )
    for index, (center, (grow, tint)) in enumerate(zip(centers, reefs, strict=True)):
        bank = Bank(center, index)
        grow(bank)
        bank.path(tint)
