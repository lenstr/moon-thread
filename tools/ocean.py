#!/usr/bin/env -S uv run --script
# /// script
# requires-python = ">=3.13"
# ///
"""Bake the open ocean. Positions in chart.json are also used by the game."""

import json
from math import cos, exp, hypot, pi, sin, sqrt, tau
from pathlib import Path

import city
import cottage
import districts
import grove
import reef as r
from reef import (
    FLORA,
    GILT,
    GOLD,
    ICE,
    JADE,
    LIGHT,
    LILAC,
    PEARL,
    PINK,
    STONE,
    SUN,
    Vec,
    add,
    bulb,
    cross,
    floor_y,
    mesh,
    mix,
    mul,
    ring,
    rng,
    rock,
    sub,
    tube,
    uniform,
    unit,
)

ASSETS = Path(__file__).resolve().parents[1] / "assets"
CHART = json.loads((ASSETS / "chart.json").read_text())
CLEARINGS = districts.clearings(CHART["districts"], ASSETS / "fauna.json")
SLATE = (0.53, 0.68, 0.89)
MARBLE = (0.85, 0.87, 0.98)
PATINA = (0.27, 0.61, 0.62)
EMBER = (1.0, 0.47, 0.18)
BERRY = (1.0, 0.21, 0.51)
LAGOON = (0.15, 0.98, 0.91)
UP = (0, 1, 0)


def column(x, top, z, width, tint=SLATE):
    base = floor_y(x, z) - 1.8
    length = max(0.7, top - base)
    rock((x, top - length / 2, z), (width, length / 2, width), tint, 11, 0.23)
    for i in range(5):
        a = i * 2.4
        h = length * uniform(0.47, 0.93)
        pos = (x + width * cos(a), base + h / 2, z + width * sin(a))
        rock(pos, (width * 0.48, h * 0.53, width * 0.42), tint, 7, 0.18)


def petal(origin, a, length, width, height, color, *, bow=0.28, steps=10):
    """Cupped, ribbed leaves with a scalloped lip and a pale central seam."""
    row_axis = (cos(a), 0, sin(a))
    across = (-sin(a), 0, cos(a))
    rows = []
    for i in range(steps + 1):
        t = i / steps
        centre = add(origin, mul(row_axis, length * t**1.25))
        centre = add(centre, (0, height * (t + bow * sin(pi * t)), 0))
        w = width * (0.012 + sin(pi * t**1.39) ** 0.62)
        row = []
        for j in range(7):
            u = (j - 3) / 3
            p = add(centre, mul(across, u * w))
            p = add(p, (0, w * (0.35 * u * u + 0.06 * cos(10 * u + 7 * t)), 0))
            tint = mix(mul(color, 0.22), color, sqrt(t))
            tint = mix(tint, (1.0, 0.85, 0.7), 0.57 * t**5 + (0.24 if j == 3 else 0))
            row.append((p, tint, t**2))
        rows.append(row)
    first = mesh.count
    mesh.patch(rows, FLORA, False)
    mesh.record(first, r.Shape.PETAL, *origin, a, length, width, height, *color, bow)


def lotus(origin: Vec, radius: float, color: Vec, large=False):
    for i in range(16 if large else 8):
        a = 2.4 * i
        inner = i % 2 == 0
        length = radius * (0.65 if inner else 1)
        height = radius * (0.85 if inner else 0.42)
        petal(
            origin,
            a,
            length,
            radius * 0.34,
            height,
            color,
            bow=-0.26,
            steps=17 if large else 10,
        )
    for i in range(12 if large else 6):
        a = 2.4 * i
        h = radius * uniform(0.36, 0.75)
        tip = add(origin, (0.2 * radius * cos(a), h, 0.2 * radius * sin(a)))
        tube([origin, tip], [radius * 0.022, radius * 0.011], GILT, GOLD)
        bead = radius * 0.045
        bulb(tip, (bead, 2 * bead, bead), SUN, LIGHT, 7, emission=4.5)


def shell(origin, radius, angle, color):
    """Two ribbed valves around a secret. The upper one is tipped backwards."""
    # Negative motion tags this static decoration for the near-camera
    # cutaway pass, including the raised gold rim. See gpu.can_cut_away.
    cutaway = -1.0
    for lid in (False, True):
        rows = []
        border = []
        for i in range(12):
            t = i / 11
            row = []
            for j in range(49):
                a = (j / 48 - 0.5) * 2.56
                rib = cos(58.9 * a)
                r0 = (0.18 + 1.43 * t) * (1 + 0.025 * rib - 0.17 * a * a)
                w = sin(a) * r0
                y = 0.07 * t + 0.17 * t * w * w + 0.046 * rib * t
                z = cos(a) * r0
                if lid:
                    y, z = z * 0.98 - y, -z * 0.27
                z -= 0.81
                x = cos(angle) * w + sin(angle) * z
                z = cos(angle) * z - sin(angle) * w
                pos = add(origin, mul((x, y, z), radius))
                tint = mix(color, (1.0, 0.90, 0.7), 0.42 * t + 0.23 * (1 + rib))
                row.append((pos, tint, cutaway))
                if i == 11:
                    border.append(pos)
            rows.append(row)
        mesh.patch(rows, PEARL, False)
        tube(
            border,
            [radius * 0.028] * len(border),
            GILT,
            GOLD,
            sway=cutaway,
            start_sway=cutaway,
        )


def ringway():
    """The five arches can be entered from either side or from above."""
    path = CHART["gates"]
    for i, p in enumerate(path):
        delta = sub(path[min(i + 1, 4)], path[max(0, i - 1)])
        normal = unit((delta[0], 0, delta[2]))
        lateral = cross(UP, normal)
        radius = 4.65
        for sign in (-1, 1):
            foot = add(p, mul(lateral, radius * sign))
            x, y, z = foot
            column(x, y - 2.35, z, 1.5)
            top = (x, y + 0.11, z)
            tube([add(top, (0, -3, 0)), top], [0.74, 0.37], MARBLE, STONE, 12)
            ring(top, 0.52, 0.105, GILT)
            r.coral(add(foot, (0.54, -2.42, 0)), 1.66, PINK, 0.7, 4)
        ring(p, radius, 0.34, PATINA, normal, STONE, 80)
        for size in (4.28, 4.91):
            ring(p, size, 0.074, GILT, normal, GOLD, 96)
        for j in range(32):
            a = tau * j / 32
            spoke = add(mul(lateral, sin(a)), (0, cos(a), 0))
            pin = add(p, mul(spoke, 4.62))
            length = 1.3 if j % 4 == 0 else 0.51
            tube([pin, add(pin, mul(spoke, length))], [0.22, 0.015], SUN, GOLD, 7)
            for sign in (-1, 1):
                gem = add(pin, mul(normal, 0.33 * sign))
                bulb(gem, (0.12, 0.13, 0.12), ICE, LIGHT, 7)
        for j in range(i + 1):
            point = add(p, mul(lateral, (j - i / 2) * 0.84))
            bulb(
                add(point, (0, 5.86, 0)), (0.29, 0.36, 0.29), SUN, LIGHT, 12, emission=4
            )
        if i < 4:
            for j in range(1, 13):
                q = mix(p, path[i + 1], j / 13)
                q = add(q, (0, 0.36 * sin(j * 0.53), 0))
                bulb(q, (0.067, 0.067, 0.067), ICE, LIGHT, 5, emission=3.0)


def coral_crown():
    """Giant flowers above the turtle nursery. A low route runs between them."""
    for x, y, z, size, tint in (
        (31, 0, -30, 2.7, LILAC),
        (37, 7, -39, 7.3, PINK),
        (51, 2, -21, 6.4, EMBER),
        (56, 8, -51, 7.2, BERRY),
        (75, 12, -65, 10.1, PINK),
        (85, 4, -51, 7.2, LILAC),
        (67, 1, -35, 4.3, JADE),
        (48, 0, -63, 3.4, PINK),
    ):
        column(x, y, z, size * 0.6)
        root = (x, y - 0.32, z)
        lotus(root, size, tint, True)
        r.rocky_rim(x, y, z, 0.69 * size)
        for j in range(5):
            a = j * 2.4
            p = add(root, mul((cos(a), -0.07, sin(a)), size * 0.45))
            r.coral(p, size * 0.64, rng.choice([PINK, JADE, LILAC]), a, 4)
    for i in range(23):
        a = tau * i / 23
        x, z = 57 + 24 * cos(a), -41 + 24 * sin(a)
        h = floor_y(x, z)
        if h < -6:
            r.kelp((x, h - 0.24, z), min(10, -h * 0.81), a, rng.choice([PINK, JADE]))
    shell((33, 1.1, -27), 1.98, -0.5, PINK)
    column(33, 1.19, -27, 1.82)


def shipwreck():
    """A split caravel with a broken prow, torn square sails and a carved stern."""
    centre = (81, -20.6, -127)
    wood = (0.66, 0.32, 0.19)
    trim = (0.97, 0.68, 0.31)
    for side in (-1, 1):
        planks = []
        for j in range(13):
            row = []
            for i in range(53):
                t = i / 52
                u = j / 12
                x = 33 * (t - 0.5)
                curve = 2.6 * (2 * t - 1) ** 4
                y = 6.2 * u + curve + 0.05 * cos(i * 0.81)
                z = side * (0.33 + 5.8 * sin(pi * t) ** 0.48 * sin(1.81 * u))
                base = add(centre, (x, y, z))
                tint = mix(wood, trim, 0.08 + 0.18 * (j % 2))
                row.append((base, tint, 0))
                if j == 12 or j == 7:
                    bulb(base, (0.062, 0.062, 0.062), GILT, GOLD, 5)
            planks.append(row)
            if j in (0, 8, 12):
                tube([p[0] for p in row], [0.14] * len(row), trim, GOLD, 6)
        mesh.patch(planks, STONE, False)
        for i in range(1, 15):
            t = i / 15
            x = 33 * (t - 0.5)
            y = 2.6 * (2 * t - 1) ** 4
            path = []
            for j in range(9):
                a = j / 8
                z = side * (0.41 + 5.8 * sin(pi * t) ** 0.48 * sin(1.81 * a))
                path.append(add(centre, (x, y + a * 6.2, z)))
            tube(path, [0.16] * 9, wood, STONE, 6)
            if i % 2:
                p = add(path[-1], (0, -2.0, 0.26 * side))
                ring(p, 0.46, 0.08, GILT, (0, 0, 1), GOLD, 20)
                bulb(p, (0.34, 0.34, 0.1), ICE, LIGHT, 10)
    for j in range(10):
        x = 67 + j * 3.2
        column(x, -19.3, -127, 2.45)
    for i, (x, height) in enumerate(((70, 18), (79, 29), (91, 23))):
        y, z = -18, -127.0
        mast = (x, y + height, z)
        tube([(x, y - 3, z), mast], [0.5, 0.16], wood, STONE, 13)
        for off in (-1, 1):
            end = (x + off * 6.85, -13.6, z + 2.95 * off)
            tube([mast, end], [0.057, 0.09], GILT, GOLD, 5)
        for j in range(2 if i else 1):
            boom = add(mast, (0, -1.5 - j * 8, 0))
            w = 3.9 + 1.22 * j
            tube(
                [sub(boom, (w, 0, 0)), add(boom, (w, 0, 0))],
                [0.16, 0.11],
                wood,
                STONE,
                12,
            )
            rows = []
            for v in range(15):
                row = []
                for u in range(33):
                    f, g = (u / 16 - 1), v / 14
                    tear = (1 + 0.55 * sin(73 * f) + 0.41 * cos(f * 14)) * g**8
                    depth = (1.0 - f * f) * (1.3 + 0.93 * sin(g * pi))
                    p = add(boom, (w * f - 1.65 * g, -7 * g + tear, depth))
                    tint = (0.94, 0.82, 0.64) if u % 8 else (0.86, 0.3, 0.16)
                    row.append((p, mix(tint, (0.26, 0.6, 0.67), g**2 * 0.47), g * 1.53))
                rows.append(row)
            mesh.patch(rows, FLORA, False)
        # Double swallowtail pennant.
        for sign in (-1, 1):
            rows = []
            for j in range(2):
                row = []
                for k in range(14):
                    t = k / 13
                    p = add(
                        mast,
                        (
                            5 * t,
                            -0.6 + sign * (0.67 * j + t * (1 - 0.8 * j)),
                            sin(t * 6),
                        ),
                    )
                    row.append((p, (1.0, 0.16 + 0.16 * j, 0.24), t * 1.78))
                rows.append(row)
            mesh.patch(rows, FLORA, False)
    tube([(94, -13.2, -127), (104, -7.3, -127)], [0.36, 0.04], GILT, GOLD)
    for j in range(29):
        x, z = uniform(63, 101), -127 + rng.choice([-1, 1]) * uniform(5, 13)
        r.kelp((x, floor_y(x, z), z), uniform(4, 12), j, PATINA)


def spiral():
    """The giant nautilus marks the end of a pearl trail on the western shelf."""
    origin = add(CHART["conch"], (0, 3.2, -6.4))
    rows = []
    ridge = []
    for j in range(289):
        t = j / 288
        angle = tau * (2.31 * t - 0.15)
        radius = 0.48 * exp(3.47 * t)
        width = 0.15 + 0.59 * radius
        axis = (cos(angle), sin(angle), 0)
        centre = add(origin, mul(axis, radius))
        row = []
        for i in range(42):
            phi = tau * i / 42
            w = width * (1 + 0.022 * cos(190 * t + 0.4 * cos(phi)))
            p = add(centre, add(mul(axis, w * cos(phi)), (0, 0, w * sin(phi))))
            band = max(0.0, cos(126 * t - 2 * cos(phi))) ** 5
            tint = mix((1.0, 0.75, 0.49), (0.87, 0.18, 0.1), band)
            row.append((p, tint, 0))
            if i == 10:
                ridge.append(p)
        rows.append(row)
        if j in (277, 287, 288):
            path = [v for v, _, _ in row]
            tube(path + [path[0]], [0.19] * (len(path) + 1), GILT, GOLD)
    mesh.patch(rows, PEARL)
    tube(ridge, [0.066] * len(ridge), SUN, LIGHT, 6, emission=2.3)
    for p in ridge[::7]:
        bulb(p, (0.19, 0.19, 0.19), ICE, LIGHT, 8)
    for i in range(9):
        x = origin[0] + 3.4 * (i - 4)
        top = -14.8 - abs(i - 4)
        column(x, top, origin[2] - 1.86, 2.92)
        r.coral((x, top, origin[2] - 0.94), 3.27, LILAC, i, 4)
    for i in range(5):
        a = i * 1.26
        p = add(CHART["conch"], (4.4 * cos(a), -3.2, 4.4 * sin(a)))
        column(*p, 1.02)
        lotus(p, 1.85, BERRY)


def fumarole(x, y, z, width, tint):
    base = floor_y(x, z) - 0.59
    path = [(x, base, z), (x, y - 3.6, z), (x, y - 1.2, z), (x, y, z)]
    tube(path, [2.41 * width, 1.34 * width, 0.91 * width, width], SLATE, STONE, 14)
    ring(path[-1], width, 0.15 * width, tint, material=LIGHT)
    for i in range(10):
        a = tau * i / 10
        pos = add(path[-1], (width * cos(a), 0, width * sin(a)))
        top = add(
            pos, (width * 0.24 * cos(a), uniform(0.14, 1.1), width * 0.24 * sin(a))
        )
        shank = add(pos, (0, -min(3, (y - base) * 0.6), 0))
        tube(
            [shank, pos, top],
            [0.41 * width, 0.21 * width, 0.018],
            tint,
            FLORA,
            6,
            tip=ICE,
        )
        bulb(top, (0.069, 0.18, 0.069), tint, LIGHT, 6, emission=6)


def thermal_garden():
    for idx, p in enumerate(CHART["chimes"]):
        color = (LAGOON, BERRY, SUN)[idx]
        x, y, z = p
        fumarole(x, y - 2.9, z, 2.3, color)
        for j in range(idx + 1):
            q = (x, y - 4.28 - 1.28 * j, z)
            ring(q, 3.09 + 0.36 * j, 0.135, color, material=LIGHT)
        for j in range(7):
            a = tau * j / 7
            root = (x + 3.8 * cos(a), y - 9.5, z + 3.8 * sin(a))
            fumarole(*root, uniform(0.28, 0.72), color)
    # Downward trails of cave pearls draw the eye from the high lip to the vents.
    for i in range(34):
        a = i * 2.4
        x, z = 34 * cos(a), -149 + 47 * sin(a)
        h = floor_y(x, z)
        r.pinnacle((x, h - 2, z), uniform(6, 27), uniform(2.1, 4.2))
        if i % 2:
            continue
        color = rng.choice([ICE, LILAC, PINK])
        for j in range(12):
            t = j / 12
            pos = (x * (1 - 0.24 * t), h + 14 - 23 * t, z - sin(a) * t * 9)
            bulb(pos, (0.19, 0.31, 0.19), color, LIGHT, 6, emission=4.5)
    for i in range(24):
        a, radius = uniform(0, tau), uniform(13, 30)
        x, z = radius * cos(a), -149 + radius * sin(a)
        h = floor_y(x, z)
        r.mooncap((x, h - 0.1, z), uniform(2, 6), rng.choice([LILAC, ICE]))


def skybridge(center, radius, count, phase):
    for i in range(count):
        a = tau * i / count + phase
        angle = a + tau / count
        p = add(center, (radius * cos(a), 0.0, radius * sin(a)))
        q = add(center, (radius * cos(angle), 0.0, radius * sin(angle)))
        column(p[0], p[1] - 7, p[2], 2.31)
        tube([add(p, (0, -9, 0)), p], [1.71, 0.96], MARBLE, STONE, 14)
        if i % 4:
            r.archway(p, q, 0.82, 5.61)
        ring(p, 1.36, 0.15, GILT)
        if i % 3 == 1:
            r.tower(*p, 2.47)
        else:
            lotus(p, 2.68, LAGOON)


def passages():
    """Two pairs of star windows. Gold shuttles point at the matching current."""
    for i, p in enumerate(CHART["passages"]):
        tint = LAGOON if i < 2 else LILAC
        normal = unit((-p[0], 0, -72 - p[2]))
        lateral = cross(UP, normal)
        for k in range(2):
            radius = 4.7 + k * 0.9
            ring(p, radius, 0.19, PATINA, normal, STONE, 96)
            ring(p, radius - 0.2, 0.067, tint, normal, LIGHT, 96)
            ring(p, radius + 0.19, 0.07, GILT, normal, GOLD, 96)
        for j in range(16):
            a = tau * j / 16
            heading = add(mul(lateral, cos(a)), (0, sin(a), 0))
            tip = 6.25 if j % 4 else 8.53
            axis = add(p, mul(heading, tip))
            tube([add(p, mul(heading, 4.6)), axis], [0.26, 0.018], GILT, GOLD, 9)
            bulb(axis, (0.15, 0.15, 0.15), tint, LIGHT, 8, emission=4)
            points = []
            for v in range(15):
                b = a + tau * (v / 14) / 16
                d = 4.24 - 0.71 * sin(pi * v / 14)
                points.append(add(p, add(mul(lateral, d * cos(b)), (0, d * sin(b), 0))))
            tube(points, [0.086] * len(points), SUN, GOLD, 6)
        for side in (-1, 1):
            foot = add(p, add(mul(lateral, 4.87 * side), (0, -4.85, 0)))
            column(*foot, 1.94)
            r.tower(*foot, 1.34)


def landmarks():
    skybridge((3, 5, -218), 17, 10, 0.2)
    skybridge((128, -1, -56), 17, 8, 0.62)
    skybridge((-63, 2, -185), 14, 7, -0.5)
    skybridge((4, 6, 70), 14, 7, 0.09)
    # Arches with open centres and a falling trail of light.
    for x, y, z, width in (
        (-53, 12, 19, 11),
        (29, 9, 48, 12),
        (88, 8, 32, 13),
        (120, 2, -120, 13),
        (-127, 6, -62, 16),
        (-43, 8, -99, 13),
        (36, 11, -74, 15),
        (76, 11, -173, 21),
        (-54, -3, -158, 12),
    ):
        for side in (-1, 1):
            column(x + side * width, y + 0.2, z, 3.82)
            r.coral((x + side * width, y, z), 6.26, PINK, 0.56, 4)
        r.archway((x - width, y, z), (x + width, y, z), 1.43, 11.6)
        for j in range(7):
            p = (x + width * (j - 3) * 0.24, y - 1.3, z + 1.59)
            trail = uniform(2.8, 10.1)
            end = add(p, (0, -trail, 0))
            tube([p, end], [0.064, 0.024], GILT, GOLD, 5)
            bulb(end, (0.19, 0.49, 0.19), LAGOON, LIGHT, 7, emission=3.9)
    # Surface kelp forms a scalloped green skyline to the south-west.
    for i in range(64):
        x, z = uniform(-112, -62), uniform(-27, 38)
        if hypot(x - CHART["manta"][0], z - CHART["manta"][2]) < 18:
            continue
        if x * x + (z + 72) ** 2 < 149**2:
            r.kelp(
                (x, floor_y(x, z), z),
                uniform(14, 32),
                i,
                rng.choice([JADE, ICE, PATINA]),
            )


def shelters():
    """Each find has a different silhouette. Leave three metres clear around it."""
    for i, centre in enumerate(CHART["pearls"]):
        if i in (0, 3, 4, 24):
            continue
        x, y, z = centre
        color = (PINK, ICE, BERRY, LILAC, JADE)[i % 5]
        if i % 4 == 2 and i not in (2, 14):
            for sign in (-1, 1):
                column(x + sign * 5.35, y + 3.95, z, 1.94)
                lotus((x + sign * 5.35, y + 3.91, z), 2.98, color)
            r.archway((x - 5.35, y + 4, z), (x + 5.35, y + 4, z), 0.97, 3.56)
            continue
        root = (x, y - 1.68, z)
        if y - floor_y(x, z) > 2.32:
            column(*root, 2.36)
        if i % 4 == 1 or i == 2:
            shell(root, 1.78, i * 0.87, color)
        elif i % 4 == 0:
            lotus(root, 2.86, color)
        else:
            ring(root, 1.94, 0.15, GILT)
            for j in range(7):
                a = tau * j / 7
                p = (x + 1.79 * cos(a), y - 1.82, z + 1.79 * sin(a))
                r.coral(p, uniform(0.65, 2.12), color, a * 0.68, 3)
        r.rocky_rim(x, y - 1.65, z, 1.87)
    for x, y, z in CHART["vents"]:
        base = floor_y(x, z)
        for j in range(13):
            a = tau * j / 13
            p = (x + 3.75 * cos(a), base + 0.36, z + 3.75 * sin(a))
            stem = add(p, (0.32 * cos(a), uniform(0.91, 3.41), 0.32 * sin(a)))
            tube(
                [add(p, (0, -3, 0)), p, stem],
                [0.78, 0.31, 0.035],
                PATINA,
                FLORA,
                7,
                tip=ICE,
            )
            bulb(stem, (0.12, 0.37, 0.12), ICE, LIGHT, 6, emission=4)
        ring((x, y, z), 3.6, 0.08, LAGOON, material=LIGHT)


def wild_reef():
    protected = [CHART["child"], CHART["mother"], CHART["conch"]]
    for key in ("gates", "pearls", "seals", "chimes", "vents", "passages"):
        protected.extend(CHART[key])
    for i in range(-10, 11):
        for j in range(-10, 11):
            x = i * 17 + uniform(-6, 6)
            z = j * 17 + uniform(-6, 6) - 72
            distance = hypot(x, z + 72)
            if distance > 184 or (abs(x) < 30 and -62 < z < 17):
                continue
            if any(hypot(a - x, c - z) < 9 for a, _, c in protected):
                continue
            if hypot(x + 83, z - 20) < 19 or hypot(x - 113, z + 94) < 17:
                continue
            if abs(x - 26) < 16 and -220 < z < -179:
                continue
            if 24 < x < 97 and -62 < z < -20:
                continue
            if 55 < x < 109 and -140 < z < -111:
                continue
            h = floor_y(x, z)
            if h < -44:
                continue
            width = uniform(2.1, 5.6)
            height = uniform(3.2, 15.1)
            if distance > 163:
                height *= 1.8
            # The old outside wall now has eight open approaches. Keep the
            # random sequence for the established reef, lower only these beds.
            entrance = any(hypot(a - x, c - z) < 36 for a, _, c in CHART["districts"])
            if entrance:
                height = min(3.6, height)
                width *= 0.62
                # Leave room to look around a small animal on the sand.
                for cx, _, cz in CLEARINGS:
                    radius = hypot(x - cx, z - cz)
                    if radius < 5.3 + width:
                        shift = (5.3 + width) / max(radius, 0.001)
                        x, z = cx + shift * (x - cx), cz + shift * (z - cz)
                h = floor_y(x, z)
            top = min(13.2, h + height)
            tint = rng.choice([PINK, LILAC, ICE, JADE, EMBER])
            column(x, top, z, width)
            p = (x, top - 0.22, z)
            size = width * uniform(0.56, 1.24)
            if i % 4 == 1 or i == 2:
                r.pinnacle(p, 2.1 * size, size * 0.66)
            elif j % 3 == 0:
                lotus(p, size, tint)
            elif i % 2:
                r.kelp(p, size * 1.83, j, JADE)
            else:
                r.coral(p, size * 1.68, tint, i, 4)
            for k in range(7):
                a = 2.4 * k
                rad = uniform(0.21, 0.68) * width
                root = add(p, (rad * cos(a), -0.07 * width, rad * sin(a)))
                if k % 3 == 0:
                    r.mooncap(root, uniform(0.56, 2.1), tint)
                else:
                    petal(root, a, 1.2, 0.51, uniform(1.13, 3.5), tint, steps=6)
            # Kelp and rubble at the foot of the table, with a second layer
            # of smaller silhouettes about halfway to the neighbouring reef.
            for k in range(9):
                a = k * 2.4
                rad = width + uniform(1.2, 6.1)
                u, v = x + rad * cos(a), z + rad * sin(a)
                if entrance and any(
                    hypot(u - cx, v - cz) < 4.7 for cx, _, cz in CLEARINGS
                ):
                    u, v = x + width * cos(a), z + width * sin(a)
                q = (u, floor_y(u, v) - 0.29, v)
                rock(q, (1.34, uniform(0.55, 2.48), 1.12), SLATE, 7)
                if k % 3 == 0:
                    r.coral(q, uniform(1.36, 3.66), tint, a, 3)
    for i in range(159):
        angle = tau * i / 159
        radius = uniform(212, 244)
        x, z = radius * cos(angle), -72 + radius * sin(angle)
        floor = floor_y(x, z)
        r.pinnacle((x, floor - 2, z), uniform(15, 44), uniform(5, 11))


def lantern_wood():
    """A coral tree hung with amber seed pods, above the sleeping manta."""
    pod = (1.0, 0.39, 0.09)
    bark = (0.46, 0.24, 0.59)
    x, y, z = CHART["manta"]
    trunk_x, trunk_z = x - 5, z + 6
    base = floor_y(trunk_x, trunk_z)
    column(x, y - 5.4, z, 3.8)
    lotus((x, y - 5.58, z), 5.61, LILAC, large=True)
    for i in range(13):
        a = i * 2.4
        reach = uniform(12, 21)
        end_y = uniform(13, 21.3)
        path = []
        radii = []
        for j in range(23):
            t = j / 22
            spread = 1.65 + 0.77 * sin(13 * t + a) + reach * t**4
            bend = a + 1.61 * (1 - t)
            path.append(
                (
                    trunk_x + spread * cos(bend),
                    base + (end_y - base) * (1 - (1 - t) ** 1.56),
                    trunk_z + spread * sin(bend),
                )
            )
            radii.append(1.71 * (1 - t) + 0.16)
        tube(path, radii, bark, STONE, 11)
        for k in range(4):
            seed = path[18 + k]
            angle = a + (-1) ** k * 1.08
            twig = [seed]
            for j in range(1, 9):
                t = j / 8
                twig.append(
                    add(
                        seed, (5 * t * cos(angle), 2.2 * sin(2 * t), 5 * t * sin(angle))
                    )
                )
            tube(twig, [0.41 - 0.04 * j for j in range(9)], PINK, PEARL, 7)
            for j in range(4):
                leaf = add(twig[-1], (0, 0.17 * j, 0))
                petal(
                    leaf,
                    angle + j * 2.4,
                    3.42,
                    0.92,
                    1.05,
                    BERRY if i % 2 else LILAC,
                    steps=6,
                )
            tip = add(twig[-1], (0, -uniform(1.55, 6.66), 0))
            tube([twig[-1], tip], [0.058, 0.016], GILT, GOLD, 6)
            bulb(tip, (0.50, 0.88, 0.50), pod, LIGHT, 10, emission=4.5)
            for h in (-0.62, 0.62):
                ring(add(tip, (0, h, 0)), 0.38, 0.061, GILT)
            tail = add(tip, (0, -1.37, 0))
            bulb(tail, (0.081, 0.29, 0.081), SUN, LIGHT, 6, emission=4.6)
    for i in range(25):
        a = i * 2.4
        q = (trunk_x + 12 * cos(a), trunk_z + 12 * sin(a))
        p = (q[0], floor_y(*q) - 0.62, q[1])
        tube([p, (trunk_x, base + 6, trunk_z)], [0.39, 1.42], bark, STONE, 9)
        r.coral(p, uniform(3.2, 8.6), PINK, a, 4)


def singing_harp():
    """Five playable threads lie in the same vertical plane as the frame."""
    x, y, z = CHART["harp"]
    palette = [PINK, SUN, LAGOON, LILAC, ICE]
    for side in (-1, 1):
        p = (x + side * 11, y - 5, z)
        column(*p, 3.16)
        lotus(p, 4.1, LILAC)
        path = []
        for j in range(33):
            t = j / 32
            s = (11 + 3.74 * sin(t * pi)) * side
            path.append((x + s, y - 8 + t * 21, z))
        tube(path, [0.83 - j * 0.016 for j in range(33)], PATINA, STONE, 16)
        for off in (-1, 1):
            border = [
                add(q, (0, 0, off * (0.84 - 0.016 * i))) for i, q in enumerate(path)
            ]
            tube(border, [0.136] * len(border), GILT, GOLD, 9)
        r.coral(path[-1], 6, PINK, 2.5 * side, 4)
    for upper in (False, True):
        beam = []
        for i in range(65):
            t = (i - 32) / 32
            height = (
                13 - 5.28 * cos(1.57 * t) + sin(4.4 * t)
                if upper
                else -8 - 1.6 * cos(1.57 * t)
            )
            beam.append((x + t * 11, y + height, z))
        tube(beam, [0.68] * len(beam), GILT, GOLD, 12)
        for j in range(65):
            bulb(
                add(beam[j], (0, 0, 0.63)),
                (0.13, 0.13, 0.13),
                SUN,
                LIGHT,
                6,
                emission=2.7,
            )
    for i, tint in enumerate(palette):
        v = (i - 2) * 4
        h = 13 - 5.28 * cos(1.57 * v / 11) + sin(4.4 * v / 11)
        high = (x + v, y + h, z)
        low = (x + v, y - 8 - 1.6 * cos(1.57 * v / 11), z)
        tube([high, low], [0.055, 0.055], tint, LIGHT, 8, emission=3.68)
        for anchor in (high, low):
            bulb(anchor, (0.97, 1.17, 0.97), GILT, GOLD, 13)
            for sign in (-1, 1):
                bulb(
                    add(anchor, (0, 0, 0.84 * sign)),
                    (0.51, 0.51, 0.39),
                    tint,
                    LIGHT,
                    10,
                    emission=3.4,
                )


def crystal_cave():
    """A swim-through geode with two open ends and a narrow skylight."""
    x, y, z = CHART["cavern"]
    for row in range(-5, 6):
        cz = z + 3.12 * row
        for sign in (-1, 1):
            wall_x = x + sign * uniform(8.7, 9.5)
            column(wall_x, y + 6, cz, 3.62)
            for j in range(6):
                spread = uniform(-1.93, 1.93)
                bottom = (wall_x - sign * 2.45, uniform(y - 6, y + 3), cz + spread)
                tip = add(
                    bottom, (-sign * uniform(1.33, 2.91), uniform(0.3, 3.7), 0.41)
                )
                hue = rng.choice([ICE, LAGOON, LILAC])
                tube(
                    [bottom, mix(bottom, tip, 0.74), tip],
                    [0.78, 0.56, 0.012],
                    hue,
                    PEARL,
                    6,
                )
                bulb(tip, (0.12, 0.16, 0.12), hue, LIGHT, 6, emission=3.4)
            if row:
                b = (x + sign * 3.41, y + 7, cz)
                rock(b, (6.28, 3.33, 3.42), SLATE, 13)
                q = add(b, (sign * 1.5, 2.55, 0))
                lotus(q, uniform(1.97, 4.37), LILAC)
            if abs(row) == 5:
                r.coral((wall_x, y + 5.15, cz), 8.8, ICE, 1.3, 4)
        if abs(row) in (3, 5):
            ring((x, y - 2, cz), 6.69, 0.26, GILT, (0, 0, 1), GOLD, 64)
            ring((x, y - 2, cz), 6.25, 0.068, ICE, (0, 0, 1), LIGHT, 64)
    column(x, y - 2.4, z, 1.92)
    lotus((x, y - 2.47, z), 2.48, LILAC)
    jewel = (x, y, z)
    for sign in (-1, 1):
        tip = add(jewel, (0, sign * 1.45, 0))
        tube([jewel, tip], [0.69, 0.014], ICE, LIGHT, 6, emission=4.6)
    for i in range(3):
        ring(jewel, 1.64 + i * 0.13, 0.049, GILT, (sin(i * 2.09), 1, cos(i * 2.09)))


def outer_banks() -> None:
    districts.build(CHART["districts"])


def pearl_city() -> None:
    city.build(CHART["city"])
    cottage.build(CHART["city"]["bed"])


def main():
    sections = {
        r.lagoon: "reef-lagoon",
        thermal_garden: "reef-gardens",
        shelters: "reef-passages",
        wild_reef: "reef-wild",
        crystal_cave: "reef-cavern",
        outer_banks: "reef-banks",
        pearl_city: "reef-city",
    }
    for part in (
        r.lagoon,
        ringway,
        coral_crown,
        shipwreck,
        spiral,
        thermal_garden,
        landmarks,
        passages,
        shelters,
        wild_reef,
        lantern_wood,
        singing_harp,
        crystal_cave,
        outer_banks,
        pearl_city,
    ):
        part()
        if part in sections:
            mesh.program.finish_section(sections[part], mesh.count)
        print(part.__name__, mesh.count, len(mesh.indices) // 3)
    mesh.program.finish()
    mesh.save(ASSETS / "reef.mesh")
    grove.bake(mesh, ASSETS / "grove.mesh", CLEARINGS)


if __name__ == "__main__":
    main()
