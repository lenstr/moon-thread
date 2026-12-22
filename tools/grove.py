"""Plant small reef colonies in clustered beds and directly on the rock faces."""

from math import cos, hypot, pi, sin, tau
from pathlib import Path
from random import Random
from struct import pack

import reef as r
from prepare import atomic_output

type Instance = tuple[float, float, float, float]


def sponge():
    for k in range(6):
        x, z = 0.31 * sin(k * 2.4), 0.26 * cos(k * 2.4)
        h = 0.49 + 0.27 * cos(4.12 * k)
        radius = 0.101 + 0.041 * sin(k * 1.49)
        rows = []
        for y, rad, tint in (
            (-0.31, 0.76, (0.32, 0.13, 0.31)),
            (0.47, 1.09, (0.97, 0.21, 0.27)),
            (0.93, 1.02, (1.0, 0.55, 0.12)),
            (1, 0.91, (1.0, 0.84, 0.53)),
            (0.98, 0.71, (1.0, 0.41, 0.08)),
            (0.57, 0.15, (0.36, 0.13, 0.16)),
        ):
            row = []
            for j in range(9):
                a = tau * j / 9
                pos = (
                    x * (1 + y * 0.35) + radius * rad * cos(a),
                    y * h + 0.018 * sin(3 * a),
                    z * (1 + y * 0.4) + radius * rad * sin(a),
                )
                row.append((pos, tint, max(0, y) * 0.19))
            rows.append(row)
        r.mesh.patch(rows, r.FLORA)


def grass():
    for i in range(13):
        a = i * 2.4
        x, z = 0.29 * sin(a), 0.29 * cos(a)
        height = 0.89 + 0.47 * cos(i * 5.18)
        rows = []
        for j in range(8):
            t = j / 7
            w = 0.059 * (0.021 + sin(t * pi) ** 0.6)
            y = height * t - 0.26
            bend = 0.15 * sin(5.4 * t + a) + 1.76 * t**2
            tint = r.mix((0.07, 0.22, 0.38), (0.23, 0.92, 0.65), t)
            row = []
            for sign in (-1, 0, 1):
                u = x * (0.52 + bend) + sign * w * cos(a + 0.56 * t)
                v = z * (0.52 + bend) - sign * w * sin(a + 0.56 * t)
                p = (u, y + w * (1 - abs(sign)), v)
                row.append((p, tint, 0.82 * t**2))
            rows.append(row)
        r.mesh.patch(rows, r.FLORA, False)


def shelves():
    for i in range(7):
        a = i * 2.4
        x, z = 0.38 * sin(a), 0.41 * cos(a)
        y = 0.18 + i * 0.12
        radius = 0.39 + 0.12 * sin(i * 3.11)
        path = [(0, -0.29, 0), (x, y - 0.21, z), (x, y, z)]
        r.tube(path, [0.14, 0.083, 0.13], (0.47, 0.12, 0.39), r.FLORA, 5)
        rows = []
        for size, height, color in (
            (0.18, -0.09, (0.24, 0.12, 0.36)),
            (0.99, -0.039, r.PINK),
            (1, 0.03, (1, 0.78, 0.57)),
            (0.83, 0.04, (1, 0.23, 0.35)),
            (0.005, 0, (0.61, 0.11, 0.46)),
        ):
            row = []
            for j in range(14):
                b = tau * j / 14
                rad = size * radius * (1 + 0.1 * cos(5 * b))
                p = (
                    x + rad * cos(b),
                    y + height + 0.07 * sin(4 * b) * size,
                    z + rad * sin(b),
                )
                row.append((p, color, 0.12))
            rows.append(row)
        r.mesh.patch(rows, r.FLORA)


def rays():
    """A pale, lace-like fan, silhouetted against the dark stone."""
    ribs = []
    for i in range(15):
        a = (i - 7) * 0.157
        length = 1.47 + 0.24 * sin(i * 8.7)
        path = []
        for j in range(8):
            t = j / 7
            p = (
                length * t * sin(a + 0.07 * sin(i + j)),
                length * t * cos(a) - 0.2,
                0.11 * sin(i + t),
            )
            path.append(p)
        r.tube(
            path,
            [0.046 - j * 0.005 for j in range(8)],
            r.PINK,
            r.FLORA,
            4,
            tip=r.LILAC,
            sway=0.4,
        )
        ribs.append(path)
    for j in (3, 5, 6):
        r.tube([path[j] for path in ribs], [0.013] * 15, r.LILAC, r.FLORA, 3)


def lanterns():
    for i in range(8):
        a = 2.4 * i
        h = 0.83 + 0.54 * cos(a)
        start = (0.23 * cos(a), -0.24, 0.3 * sin(a))
        tip = (0.52 * cos(a), h, 0.44 * sin(a))
        path = [start, r.mix(start, tip, 0.8), tip]
        r.tube(
            path,
            [0.059, 0.022, 0.014],
            (0.27, 0.29, 0.74),
            r.FLORA,
            5,
            tip=r.ICE,
            sway=h,
        )
        color = r.ICE if i % 3 else r.LILAC
        r.bulb(tip, (0.093, 0.137, 0.093), color, r.LIGHT, 6, h, 3.72)


def starfish():
    for i in range(5):
        a = i * tau / 5
        end = (0.58 * cos(a), 0.02, 0.58 * sin(a))
        path = [(0, 0.092, 0), r.mul(end, 0.42), end]
        r.tube(path, [0.146, 0.091, 0.026], (1, 0.34, 0.12), r.FLORA, 6, tip=r.SUN)
        r.bulb(
            r.add(r.mul(end, 0.41), (0, 0.091, 0)),
            (0.03, 0.03, 0.03),
            r.SUN,
            r.PEARL,
            4,
        )


def placements(reef: r.Mesh, count: int) -> list[list[Instance]]:
    rng = Random(84072)
    sets: list[list[Instance]] = [[] for _ in range(count)]
    for i in range(2150):
        x, z = rng.uniform(-168, 168), rng.uniform(-237, 93)
        if hypot(x, z + 72) > 172 or (abs(x) < 6 and abs(z) < 11):
            continue
        species = rng.choice([0, 1, 1, 2, 3, 4, 5])
        for j in range(rng.randrange(5, 14)):
            u = x + rng.gauss(0, 1.94)
            v = z + rng.gauss(0, 1.64)
            h = r.floor_y(u, v)
            group = species if j % 4 else rng.randrange(count)
            if h < -32 and j % 3 == 0:
                group = 4
            height = rng.uniform(0.39, 1.7)
            if group == 1:
                height *= 1.21
            sets[group].append((u, h, v, height))
    # Sample actual edges of basalt rather than approximate cylinders.
    for i in range(0, reef.count, 3):
        data = r.Mesh.vertex.unpack_from(reef.data, i * r.Mesh.vertex.size)
        if data[12] != r.STONE or rng.random() > 0.13:
            continue
        x, h, z = data[:3]
        if hypot(x, z + 72) > 173 or (abs(x) < 22 and -53 < z < 12):
            continue
        if h < r.floor_y(x, z) + 0.2:
            continue
        group = rng.choice([0, 1, 2, 2, 3, 4])
        sets[group].append((x, h - 0.11, z, rng.uniform(0.27, 1.14)))
    # Continue past the original shelf without moving any of its beds.
    # At the outer edge only a thin strip of sand is left in the current.
    for i in range(430):
        angle = tau * (i + rng.random()) / 430
        radius = rng.uniform(173, 193)
        species = rng.choice([0, 1, 1, 2, 3, 4, 5])
        for _ in range(rng.randrange(6, 12)):
            u = radius * cos(angle) + rng.uniform(-1.9, 1.9)
            v = radius * sin(angle) + rng.uniform(-1.9, 1.9) - 72
            sets[species].append((u, r.floor_y(u, v), v, rng.uniform(0.61, 2.44)))
    return sets


def tile(p: Instance):
    return int((p[0] + 216) / 24) + 18 * int((p[2] + 288) / 24)


def bake(reef: r.Mesh, path: Path, clearings: list[r.Vec]):
    models = (sponge, grass, shelves, rays, lanterns, starfish)
    sets = placements(reef, len(models))
    for group in sets:
        group[:] = [
            p
            for p in group
            if all(
                hypot(p[0] - x, p[2] - z) > 3.5 + 0.55 * p[3] for x, _, z in clearings
            )
        ]
    assert sum(map(len, sets)) <= 49152
    with atomic_output(path) as stream:
        for generate in models:
            r.mesh = r.Mesh()
            generate()
            indices = r.mesh.indices
            stream.write(pack("<III", r.mesh.count, len(indices), 0))
            stream.write(r.mesh.data)
            stream.write(pack(f"<{len(indices)}I", *indices))
        stream.write(pack("<6I", *map(len, sets)))
        for instances in sets:
            instances.sort(key=tile)
            for record in instances:
                stream.write(pack("<4f", *record))
    r.mesh = reef
    print("Reef colonies", list(map(len, sets)))
