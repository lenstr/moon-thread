"""The pearl city's westbound avenue, lanterns and open colonnaded palace."""

from math import cos, pi, sin, tau
from typing import TypedDict

from reef import (
    FLORA,
    GILT,
    GOLD,
    LIGHT,
    PEARL,
    STONE,
    Vec,
    add,
    bulb,
    floor_y,
    mix,
    ring,
    tube,
)

# Material zero in a reef batch is solid nacre. Both the collision map
# and the renderer distinguish it from the dark basalt below the houses.
NACRE = 0
IVORY: Vec = (1.0, 0.88, 0.76)
OPAL: Vec = (0.73, 0.91, 1.0)
TURQUOISE: Vec = (0.06, 0.78, 0.79)
ROSE: Vec = (1.0, 0.32, 0.57)
IRIS: Vec = (0.60, 0.39, 0.96)
BLUE: Vec = (0.18, 0.36, 0.67)
AMBER: Vec = (1.0, 0.66, 0.23)
PALE: Vec = (1.0, 0.91, 0.59)
SEA: Vec = (0.18, 0.98, 0.89)


class City(TypedDict):
    bed: Vec
    lamps: list[Vec]
    singers: Vec
    palace: Vec


def up(p: Vec, height: float) -> Vec:
    return p[0], p[1] + height, p[2]


def polar(p: Vec, angle: float, radius: float, height: float = 0) -> Vec:
    return add(p, (cos(angle) * radius, height, sin(angle) * radius))


def turned(
    p: Vec,
    profile: list[tuple[float, float]],
    color: Vec,
    sides: int = 20,
    material: int = NACRE,
) -> None:
    tube(
        [up(p, h) for h, _ in profile],
        [radius for _, radius in profile],
        color,
        material,
        sides,
    )


def band(p: Vec, radius: float, width: float = 0.055, steps: int = 24) -> None:
    ring(p, radius, width, GILT, steps=steps)


def island(p: Vec, radius: float) -> None:
    """The stone reaches the sand. The upper, convex disk is swimmable."""
    height = p[1] - floor_y(p[0], p[2]) + 3
    turned(
        p,
        [(-height, radius * 0.7), (-3, radius * 0.74), (-1, radius), (-0.25, radius)],
        BLUE,
        material=STONE,
    )
    bulb(up(p, -0.5), (radius * 1.04, 0.59, radius * 1.04), OPAL, NACRE, 24)
    band(up(p, -0.24), radius, 0.11)


def roof(p: Vec, radius: float, height: float, color: Vec, circuit: int) -> None:
    """A ribbed shell with gold seams curling up to a pearl finial."""
    profile = [(0, 1.04), (0.15, 1), (0.42, 0.8), (0.69, 0.4), (0.92, 0.14), (1, 0.01)]
    if color[1] > 0.62:
        profile = [
            (0, 1.04),
            (0.22, 0.84),
            (0.47, 0.93),
            (0.74, 0.77),
            (0.89, 0.44),
            (1, 0.01),
        ]
    elif color[0] > 0.76:
        profile = [
            (0, 1.04),
            (0.12, 0.95),
            (0.28, 0.72),
            (0.54, 0.42),
            (0.78, 0.23),
            (1, 0.01),
        ]
    turned(p, [(h * height, r * radius) for h, r in profile], color, 24)
    band(p, radius * 1.04, 0.085)
    for i in range(12):
        angle = i * tau / 12
        seam = [polar(p, angle + h * 0.68, r * radius, h * height) for h, r in profile]
        tube(seam, [0.075, 0.061, 0.055, 0.042, 0.035, 0.02], GILT, GOLD)
        bulb(up(seam[0], -0.11), (0.105, 0.18, 0.105), PALE, LIGHT, emission=-circuit)
    tip = up(p, height)
    bulb(tip, (0.22, 0.23, 0.22), IVORY, PEARL, 10)
    tube([tip, up(tip, 0.83)], [0.105, 0.012], GILT, GOLD)


def window(p: Vec, angle: float, width: float, circuit: int, color: Vec) -> None:
    """A jewel pane with a raised frame and a little split fan above it."""
    tangent = angle + pi / 2
    border = []
    for i in range(17):
        a = i * tau / 16
        border.append(polar(p, tangent, width * cos(a), 1.45 * width * sin(a)))
    tube(border, [0.056] * len(border), GILT, GOLD)
    # A shallow lantern extends out of the wall through the gold frame.
    bulb(
        polar(p, angle, -0.13),
        (width, 1.46 * width, width),
        color,
        LIGHT,
        10,
        emission=-circuit,
    )
    for vertical in (False, True):
        bar = []
        for i in range(-4, 5):
            a = i * pi / 8
            point = polar(p, angle, width * cos(a) - 0.105)
            if vertical:
                bar.append(up(point, width * 1.46 * sin(a)))
            else:
                bar.append(polar(point, tangent, width * sin(a)))
        tube(bar, [0.033] * len(bar), GILT, GOLD)
    for i in (-1, 0, 1):
        tip = polar(p, tangent, i * width * 0.65, (1.98 - 0.36 * abs(i)) * width)
        tube([up(p, width), tip], [0.104, 0.022], IVORY, PEARL)
    bead = up(p, -1.65 * width)
    bulb(bead, (0.113, 0.178, 0.113), IVORY, PEARL)


def flower_box(p: Vec, size: float) -> None:
    bulb(p, (0.88 * size, 0.44 * size, 0.88 * size), IRIS, NACRE, 10)
    band(up(p, 0.16 * size), 0.83 * size, 0.05, 14)
    for j in range(13):
        a = j * 2.4
        h = size * (0.94 + 0.48 * sin(j * 4.8))
        tip = polar(p, a, 0.81 * size, h)
        tube(
            [p, polar(p, a, 0.45 * size, 0.44 * h), tip],
            [0.07 * size, 0.17 * size, 0.014 * size],
            TURQUOISE,
            FLORA,
            5,
            tip=SEA,
            sway=0.68,
        )
        if j % 2 == 0:
            bulb(
                tip,
                (0.14 * size, 0.22 * size, 0.14 * size),
                ROSE if j % 4 else PALE,
                PEARL,
                7,
                motion=0.68,
            )


def home(p: Vec, radius: float, height: float, tile: Vec, circuit: int) -> None:
    island(p, radius * 1.32)
    wall = mix(IVORY, tile, 0.21)
    turned(
        p,
        [
            (0, radius * 1.10),
            (0.58, radius),
            (height - 0.44, radius),
            (height, radius * 1.09),
        ],
        wall,
    )
    band(up(p, 0.52), radius)
    band(up(p, height - 0.38), radius)
    for i in range(8):
        angle = i * tau / 8
        window(
            polar(p, angle, radius, height - 1.42),
            angle,
            0.47,
            circuit,
            AMBER if i % 2 else PALE,
        )
        flute = polar(p, angle + pi / 8, radius)
        tube([flute, up(flute, height)], [0.16, 0.09], tile, PEARL, 7)
    if height > 5.7:
        band(up(p, height - 2.65), radius + 0.05, 0.12)
        for i in range(6):
            a = i * tau / 6
            window(polar(p, a, radius, 1.87), a, 0.55, circuit, SEA)
    # A shell canopy over each doorway facing the avenue.
    face = -pi / 2 if p[2] > 0 else pi / 2
    door = polar(p, face, radius, 0.82)
    bulb(door, (0.68, 1.21, 0.29), BLUE, PEARL, 14)
    for sign in (-1, 1):
        start = add(door, (sign * 0.67, -0.75, 0))
        tube([start, up(start, 1.1)], [0.085, 0.085], GILT, GOLD)
        bulb(
            polar(add(door, (sign * 0.12, 0, 0)), face, 0.30),
            (0.067, 0.067, 0.067),
            GILT,
            GOLD,
        )
        flower_box(polar(p, face + sign * 0.83, radius + 0.33, 0.34), 0.72)
    arch(up(door, 0.35), 0, 0.67, 0.91, 0.095, IVORY)
    for j in range(-3, 4):
        a = face + 0.35 * j
        tube(
            [up(door, 1.51), polar(door, a, 0.69, 1.41), polar(door, a, 1.05, 1.17)],
            [0.06, 0.21, 0.076],
            tile if j % 2 else IVORY,
            PEARL,
            6,
        )
    roof(up(p, height), radius * 1.23, radius * 1.48, tile, circuit)


def arch(
    p: Vec, angle: float, half: float, rise: float, width: float, color: Vec
) -> None:
    points = []
    for i in range(21):
        a = i * pi / 20
        points.append(polar(p, angle, half * cos(a), rise * sin(a)))
    tube(points, [width] * len(points), color, NACRE, 10)
    for side in (-1, 1):
        trim = [polar(q, angle + pi / 2, side * width) for q in points]
        tube(trim, [0.052] * len(trim), GILT, GOLD)
    bulb(up(p, rise), (width * 1.35, width * 1.85, width * 1.35), IVORY, PEARL, 10)


def pillar(base: Vec, h: float, radius: float = 0.5) -> None:
    turned(
        base,
        [
            (0, 1.6 * radius),
            (0.6, 1.18 * radius),
            (1, radius),
            (h - 0.7, radius),
            (h, 1.55 * radius),
        ],
        IVORY,
        12,
    )
    for y in (0.6, h - 0.56):
        band(up(base, y), radius * 1.18, 0.085, 14)
    for i in range(6):
        foot = polar(base, i * tau / 6, radius)
        tube([up(foot, 1), up(foot, h - 0.5)], [0.065, 0.032], TURQUOISE, PEARL)


def palace(center: Vec) -> None:
    island(center, 9.2)
    for side in (-1, 1):
        # Raised beds around the natural outcrop beside the palace.
        bed = add(center, (-1, 0.27, side * 5.72))
        bulb(bed, (1.75, 0.71, 1.24), OPAL, NACRE, 18)
        for j in (-1, 0, 1):
            flower_box(add(bed, (j * 0.99, 0.70, 0)), 0.93 if j else 1.28)
    for i in range(16):
        a = i * tau / 16
        outer = polar(center, a, 6.29, 0.061)
        for side in (-1, 1):
            path = [
                polar(center, a, 3.7, 0.084),
                polar(center, a + 0.145 * side, 4.52, 0.083),
                outer,
            ]
            tube(path, [0.044, 0.068, 0.025], GILT, GOLD)
        bulb(polar(center, a, 4.36, 0.083), (0.156, 0.068, 0.156), IRIS, PEARL, 8)
    for r in (3.4, 3.65, 6.35, 8.16):
        band(up(center, 0.076), r, 0.055, 60)
    # Leave an entire bay open in front and behind the throne. Adjacent
    # towers are freestanding, with water between them and the arcade.
    pillars = 8
    for i in range(pillars):
        angle = tau * i / pillars
        base = polar(center, angle + pi / pillars, 7.3)
        pillar(base, 6.4, 0.46)
        spring = polar(center, angle, 7.3 * cos(pi / pillars), 6.4)
        arch(spring, angle + pi / 2, 7.3 * sin(pi / pillars), 2.75, 0.43, OPAL)
        jewel = polar(spring, angle, 0.4, 1.41)
        bulb(jewel, (0.22, 0.43, 0.22), PALE, LIGHT, 10, emission=-3)
        for j in range(3):
            drop = polar(jewel, angle + pi / 2, (j - 1) * 0.63, 0.78)
            bulb(drop, (0.11, 0.2, 0.11), SEA, LIGHT, emission=-3)
    crown = up(center, 9.04)
    turned(crown, [(-0.74, 7.55), (0, 7.92), (1.07, 7.55)], OPAL, 48)
    band(up(crown, -0.7), 7.61, 0.134, 56)
    band(up(crown, 0.36), 7.87, 0.096, 56)
    for i in range(32):
        p = polar(crown, i * tau / 32, 7.87, -0.18)
        bulb(p, (0.23, 0.27, 0.23), PALE, LIGHT, 8, emission=-3)
    # A fan of turquoise ribs over an opaline central dome.
    dome = [(0.54 + 5.6 * sin(j * pi / 24), 7.72 * cos(j * pi / 24)) for j in range(13)]
    turned(crown, dome, OPAL, 48)
    # A suspended crown of pearl drops marks the centre of the hall.
    for i in range(14):
        a = i * tau / 14
        drop = polar(crown, a, 2.38, -1.02 + 0.48 * cos(2 * a))
        tube(
            [up(crown, 5.63), polar(crown, a, 2.31, 0.53), drop],
            [0.051, 0.046, 0.032],
            GILT,
            GOLD,
        )
        bulb(drop, (0.21, 0.45, 0.21), PALE if i % 2 else SEA, LIGHT, 10, emission=-3)
    band(up(crown, 0.53), 2.31, 0.1)
    for i in range(24):
        a = i * tau / 24
        rib = [
            polar(crown, a, 7.72 * cos(j * pi / 24), 0.54 + 5.6 * sin(j * pi / 24))
            for j in range(13)
        ]
        tube(
            rib,
            [0.235 - 0.013 * j for j in range(13)],
            TURQUOISE if i % 2 else IRIS,
            PEARL,
            8,
        )
        for j in (3, 5, 7):
            bulb(rib[j], (0.22, 0.22, 0.22), IVORY, PEARL, 8)
    finial = up(crown, 6.28)
    band(finial, 1.29, 0.15)
    bulb(up(finial, 1.33), (1.32, 1.34, 1.32), PALE, LIGHT, 24, emission=-3)
    for i in range(9):
        a = i * tau / 9
        tube(
            [
                polar(finial, a, 0.82),
                polar(finial, a, 1.52, 0.6),
                polar(finial, a, 1.77, 2.1),
            ],
            [0.36, 0.43, 0.012],
            GILT,
            GOLD,
            8,
        )

    for side in (-1, 1):
        for x, z, height in ((4.1, 8.6, 9.2), (-4, 9.25, 11.6), (-8.7, 4.7, 13.3)):
            pos = add(center, (x, -0.45, side * z))
            home(pos, 1.89, height, ROSE if x > 0 else IRIS, 3)
        # A wing of lower arched galleries reaches toward the houses.
        for j in range(3):
            # Keep the old pearl at (-54, 7, 15) and its camera orbit clear.
            pos = add(center, (-0.55, -0.6, side * (11.4 + j * 3.55)))
            island(pos, 2.05)
            pillar(pos, 4.5, 0.35)
            spring = add(pos, (0, 4.5, -side * 1.775))
            arch(spring, pi / 2, 1.775, 1.98, 0.29, IVORY)
            roof(up(pos, 6.4), 1.42, 2.42, TURQUOISE, 3)


def lantern(p: Vec, circuit: int) -> None:
    # Negative emission in the static light material selects a circuit.
    # Values 4..6 are the touchstones themselves, visible before ignition.
    pedestal = up(p, -1.14)
    turned(pedestal, [(-3, 0.52), (-1.4, 0.19), (-0.4, 0.32), (0, 0.77)], TURQUOISE, 14)
    band(pedestal, 0.77, 0.093)
    for i in range(8):
        a = tau * i / 8
        tube(
            [
                polar(p, a, 0.39, -1.15),
                polar(p, a, 0.77, -0.83),
                polar(p, a, 0.97, -0.26),
            ],
            [0.15, 0.23, 0.008],
            ROSE if i % 2 else GILT,
            PEARL,
            7,
        )
    bulb(p, (0.65, 0.65, 0.65), PALE, LIGHT, 18, emission=-(circuit + 3))
    ring(p, 1.15, 0.047, GILT, (1, 0, 0.0001), steps=36)


def avenue() -> None:
    for side in (-1, 1):
        for x, z, base, size, h, color in (
            (-18, 7.7, 1.7, 2.16, 4.65, TURQUOISE),
            (-25.1, 8.6, 1.2, 2.64, 6.45, ROSE),
            (-32.4, 7.1, 2.2, 1.98, 5.1, IRIS),
            (-19.6, 15, -1.9, 2.07, 5.8, IRIS),
            (-28.7, 16.4, 1.6, 2.42, 7.6, TURQUOISE),
            (-40, 16.5, 0.8, 2.33, 6.5, ROSE),
            (-44, 21.3, 0.6, 2.1, 5.3, TURQUOISE),
            (-59, 18.3, 0.25, 2.64, 8.5, IRIS),
        ):
            if side < 0 and x == -18:
                # The open house faces the first lantern from this side.
                continue
            tint = mix(color, ROSE if side < 0 else TURQUOISE, 0.19)
            home((x, base, side * z), size, h, tint, 1 if x > -26 else 2)
        for i in range(10):
            if side < 0 and i == 0:
                continue
            x = -14.6 - i * 2.7
            p = (x, 2.1, side * 3.65)
            turned(
                p,
                [(-0.75, 0.39), (0.14, 0.19), (1.6, 0.09), (1.82, 0.34)],
                GILT,
                8,
                GOLD,
            )
            bulb(
                up(p, 2.2),
                (0.26, 0.48, 0.26),
                AMBER,
                LIGHT,
                9,
                emission=-1 if i < 5 else -2,
            )
            bulb(up(p, 2.76), (0.12, 0.12, 0.12), IVORY, PEARL)
            band(up(p, 1.82), 0.34, 0.04, 12)
            if i % 2:
                flower_box(add(p, (1.24, 0.11, side * 0.26)), 0.7)
    # A promenade of overlapping pale shells, with gaps on both sides
    # to swim beneath the bridges and back up between the towers.
    for i in range(8):
        p = (-15 - i * 3.32, 1.49 + i * 0.128, 0.0)
        bulb(p, (3.4, 0.48, 4.35), mix(OPAL, TURQUOISE, 0.39), NACRE, 24)
        if i % 2 == 0:
            turned(p, [(-24, 1.75), (-2.2, 0.98), (0, 3.0)], BLUE, 14, STONE)
        for j in range(13):
            a = j * pi / 12
            bulb(
                add(p, (-1.56 * sin(a), 0.42, cos(a) * 2.45)),
                (0.093, 0.09, 0.093),
                IVORY,
                PEARL,
            )


def build(chart: City) -> None:
    avenue()
    palace(chart["palace"])
    for i, p in enumerate(chart["lamps"], 1):
        lantern(p, i)
