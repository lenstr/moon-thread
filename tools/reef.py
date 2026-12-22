"""Geometry primitives, seabed and tidal observatory for the ocean baker.

Y is up. The hero starts at (0, 1.35, 0), looking down -Z. All variation is
baked at build time, including plant motion weights and contact darkening.
"""

from array import array
from math import cos, exp, pi, sin, sqrt, tau
from pathlib import Path
from random import Random
from struct import Struct, pack
from sys import byteorder

from prepare import atomic_output
from web_reef import ReefProgram, Shape

type Vec = tuple[float, float, float]

PEARL = 1
GOLD = 2
LIGHT = 3
STONE = 8
SAND = 9
FLORA = 10

GILT = (1.0, 0.73, 0.31)
SUN = (1.0, 0.81, 0.43)
ICE = (0.32, 0.96, 1.0)
PINK = (1.0, 0.36, 0.56)
LILAC = (0.78, 0.56, 1.0)
JADE = (0.27, 0.91, 0.74)

rng = Random(2471)
uniform = rng.uniform


def add(a: Vec, b: Vec) -> Vec:
    return a[0] + b[0], a[1] + b[1], a[2] + b[2]


def sub(a: Vec, b: Vec) -> Vec:
    return a[0] - b[0], a[1] - b[1], a[2] - b[2]


def mul(v: Vec, k: float) -> Vec:
    return v[0] * k, v[1] * k, v[2] * k


def mix(a: Vec, b: Vec, t: float) -> Vec:
    return add(mul(a, 1 - t), mul(b, t))


def unit(v: Vec) -> Vec:
    x, y, z = v
    length = sqrt(x * x + y * y + z * z)
    if length < 1e-10:
        return 0.0, 1.0, 0.0
    return mul(v, 1.0 / length)


def cross(a: Vec, b: Vec) -> Vec:
    x, y, z = a
    u, v, w = b
    return y * w - z * v, z * u - x * w, x * v - y * u


def smooth(a: float, b: float, x: float) -> float:
    x = max(0.0, min(1.0, (x - a) / (b - a)))
    return x * x * (3 - 2 * x)


class Mesh:
    vertex = Struct("<16f")

    def __init__(self) -> None:
        self.data = bytearray()
        self.indices = array("I")
        self.program = ReefProgram()

    @property
    def count(self) -> int:
        return len(self.data) // self.vertex.size

    def append(
        self, p: Vec, normal: Vec, color: Vec, material: int, motion=0.0, emission=0.0
    ):
        self.data.extend(
            self.vertex.pack(
                *p,
                *normal,
                0,
                0,
                *color,
                1.0,
                material,
                motion,
                emission,
                0,
            )
        )

    def record(self, first: int, shape: Shape, *values: float) -> None:
        self.program.record(first, self.count - first, shape, *values)

    def strip(self, n: int, wrap=True):
        """Join the two most recently appended rows of the patch."""
        start = self.count - 2 * n
        for i in range(n if wrap else n - 1):
            a = start + i
            b = start + (i + 1) % n
            self.indices.extend((a, b, a + n, a + n, b, b + n))

    def patch(self, rows, material, wrap=True):
        height, width = len(rows), len(rows[0])
        for i, row in enumerate(rows):
            above = rows[min(i + 1, height - 1)]
            below = rows[max(i - 1, 0)]
            for j, (position, color, motion) in enumerate(row):
                left = j - 1 if (wrap or j > 0) else 0
                right = (j + 1) % width if wrap else min(j + 1, width - 1)
                across = sub(row[right][0], row[left][0])
                along = sub(above[j][0], below[j][0])
                self.append(
                    position, unit(cross(across, along)), color, material, motion
                )
            if i:
                self.strip(width, wrap)

    def save(self, path: Path):
        # Keep enough space for actors, schools, billboards and UI in the 256 MiB buffer.
        assert self.count <= 2_800_000, self.count
        assert len(self.indices) <= 3 * 5_200_000, len(self.indices) // 3
        assert self.indices.itemsize == 4 and max(self.indices) < self.count
        if byteorder != "little":
            self.indices.byteswap()
        with atomic_output(path) as target:
            target.write(pack("<III", self.count, len(self.indices), 0))
            target.write(self.data)
            self.indices.tofile(target)
        print(
            f"{path.name}: {self.count:,} vertices, {len(self.indices) // 3:,} triangles"
        )


mesh = Mesh()


def bulb(
    p: Vec, radii: Vec, color: Vec, material=FLORA, sides=6, motion=0.0, emission=2.0
):
    """Small ellipsoid. Add each pole only once."""
    rx, ry, rz = radii
    rings = max(3, sides // 2)
    bottom = mesh.count
    mesh.append(add(p, (0, -ry, 0)), (0, -1, 0), color, material, motion, emission)
    for i in range(1, rings):
        lat = -pi / 2 + pi * i / rings
        for j in range(sides):
            lon = tau * j / sides
            a, b, c = cos(lon) * cos(lat), sin(lat), -sin(lon) * cos(lat)
            pos = add(p, (rx * a, ry * b, rz * c))
            normal = unit((a / rx, b / ry, c / rz))
            mesh.append(pos, normal, color, material, motion, emission)
        if i > 1:
            mesh.strip(sides)
    top = mesh.count
    mesh.append(add(p, (0, ry, 0)), (0, 1, 0), color, material, motion, emission)
    for j in range(sides):
        k = (j + 1) % sides
        mesh.indices.extend(
            (
                bottom,
                bottom + 1 + k,
                bottom + 1 + j,
                top,
                top - sides + j,
                top - sides + k,
            )
        )
    mesh.record(
        bottom, Shape.BULB, *p, *radii, *color, material, motion, emission, sides
    )


def tube(
    path,
    radii,
    color,
    material=FLORA,
    sides=5,
    tip=None,
    sway=0.0,
    emission=0.0,
    start_sway=0.0,
):
    """Carry a local frame along the curve to avoid twisting thin branches."""
    first = mesh.count
    bearing = abs(unit(sub(path[1], path[0]))[2])
    axis = (0, 0, 1) if bearing < 0.9 else (1, 0, 0)
    stable = abs(bearing - 0.9) > 0.00001
    end = len(path) - 1
    for i, (p, radius) in enumerate(zip(path, radii, strict=True)):
        tangent = unit(sub(path[min(end, i + 1)], path[max(0, i - 1)]))
        normal_axis = cross(tangent, axis)
        if max(map(abs, normal_axis)) < 0.001:
            stable = False
        side = unit(normal_axis)
        axis = cross(side, tangent)
        value = mix(color, tip, i / end) if tip else color
        weight = start_sway + (sway - start_sway) * (i / end) ** 2
        for j in range(sides):
            angle = -tau * j / sides
            normal = add(mul(side, cos(angle)), mul(axis, sin(angle)))
            pos = add(p, mul(normal, radius))
            mesh.append(pos, normal, value, material, weight, emission)
        if i:
            mesh.strip(sides)
    # A right-angle turn may flip the local frame after rounding. Keep
    # the exact mesh in that case, as for the hand-shaped surfaces.
    if not stable:
        return
    # Store successive displacements in the local frame. Taking differences
    # of world-space f32 positions would twist small stems far from the origin.
    points = [*path[0], radii[0]]
    for i in range(1, len(path)):
        points.extend((*sub(path[i], path[i - 1]), radii[i]))
    mesh.record(
        first,
        Shape.TUBE,
        sides,
        material,
        start_sway,
        sway,
        emission,
        *color,
        *(tip or color),
        *points,
    )


def ring(p, radius, thickness, color, normal=(0, 1, 0), material=GOLD, steps=48):
    normal = unit(normal)
    axis = unit(cross((1, 0, 0), normal))
    span = cross(normal, axis)
    path = []
    for i in range(steps + 1):
        angle = tau * i / steps
        offset = add(mul(span, cos(angle)), mul(axis, sin(angle)))
        path.append(add(p, mul(offset, radius)))
    tube(path, [thickness] * len(path), color, material, 7, emission=1.65)


def floor_y(x, z):
    """Metres relative to the cradle. The mesh also serves as the collision field."""
    shelf = -7.5 * smooth(8, 25, -z)
    open_water = smooth(10, 39, abs(x)) + smooth(40, 77, -z) + smooth(8, 31, z)
    dunes = 2.9 * sin(0.117 * x + 0.6 * sin(0.09 * z)) * cos(0.105 * z)
    dunes += 1.6 * sin(0.27 * z + 0.15 * x) + 0.7 * cos(0.45 * x - 0.24 * z)
    basin = -18.4 + dunes - 6.3 * smooth(68, 130, -z)
    # A shallow shelf, then two steep terraces breaking into the blue hole.
    basin += 13.4 * exp(-(((x - 71) / 46) ** 2 + ((z + 32) / 39) ** 2))
    trench = ((x + 4 * sin(0.08 * z)) / 47) ** 2 + ((z + 147) / 63) ** 2
    basin -= 29 * exp(-1.61 * trench) + 23 * exp(-4.4 * trench)
    basin -= 7 * exp(-(((x - 86) / 28) ** 2 + ((z + 145) / 23) ** 2))
    basin += 0.38 * sin(1.13 * z + 0.44 * x)
    return shelf + min(1.0, open_water) * (basin - shelf)


def sand():
    rows = []
    # The outer rows stretch below the impassable current, beyond viewing range.
    apron = [205, 215, 230, 250, 280, 320, 380, 450]
    axis = [-v for v in reversed(apron)] + list(range(-200, 201)) + apron
    for v in reversed(axis):
        row = []
        z = v - 72
        for x in axis:
            h = floor_y(x, z)
            path = exp(-(((x - 0.4 * sin(z * 0.68)) / 2.5) ** 2)) * (
                1 - smooth(11, 34, abs(z))
            )
            shelter = exp(-((x / 1.26) ** 2 + (z / 0.85) ** 2))
            band = 0.5 + 0.27 * sin(x * 0.29 + z * 0.19) + 0.20 * cos(z * 0.36)
            base = mix((0.2, 0.37, 0.6), (0.62, 0.94, 0.95), band)
            base = mix(base, (0.18, 0.19, 0.38), smooth(22, 57, -h))
            tint = mix(base, (1.0, 0.93, 0.83), path)
            row.append(((x, h, z), mul(tint, 1.0 - 0.65 * shelter), 0))
        rows.append(row)
    first = mesh.count
    mesh.patch(rows, SAND, wrap=False)
    # A row on either side keeps the normals continuous across uploads.
    width = len(axis)
    for start in range(0, width, 36):
        end = min(start + 36, width)
        ring = rows[max(0, start - 1) : end + 1]
        heights = [p[1] for row in ring for p, _, _ in row]
        mesh.program.record(
            first + start * width,
            (end - start) * width,
            Shape.SAND,
            start,
            width,
            *axis,
            *heights,
        )


def cradle():
    """Porcelain valves with fluted ribs, nacre edges, and a string of pearls."""
    for lid in (False, True):
        rows = []
        lip = []
        for j in range(28):
            r = 0.015 + 0.985 * j / 27
            row = []
            for i in range(144):
                angle = tau * i / 144
                ridge = (0.5 + 0.5 * cos(angle * 15)) ** 1.5
                dist = r * (0.965 + 0.065 * ridge)
                x = 1.29 * dist * cos(angle)
                z = -0.94 * dist * sin(angle)
                height = 0.11 + 0.4 * dist**2 + 0.075 * r * ridge
                if lid:
                    # Back leaf stays below the sight line to the heroine.
                    x *= 1.02
                    height = 0.42 - 0.38 * z + 0.1 * ridge * r
                    z = z * 0.52 - 0.65 + 0.18 * r * r
                pos = (x, height, z)
                color = mix(
                    (1.0, 0.57, 0.75), (1.0, 0.92, 0.84), ridge * 0.62 + 0.38 * (1 - r)
                )
                row.append((pos, color, 0))
                if j == 27:
                    lip.append(pos)
            rows.append(row)
        mesh.patch(rows[::-1], PEARL)
        lip.append(lip[0])
        tube(lip, [0.026] * len(lip), (1.0, 0.84, 0.63), PEARL, sides=7)
        if not lid:
            for i in range(0, 144, 5):
                bulb(lip[i], (0.041, 0.041, 0.041), (1.0, 0.89, 0.86), PEARL, 8)
            underside = []
            for i in range(10):
                height = 0.002 + 0.044 * i
                radius = 0.44 + i * 0.081
                ring_row = []
                for j in range(144):
                    angle = tau * j / 144
                    x = radius * cos(angle)
                    z = -radius * 0.73 * sin(angle)
                    y = height + 0.095 * (0.5 + 0.5 * cos(15 * angle)) * i / 9
                    ring_row.append(((x, y, z), (0.87, 0.48, 0.68), 0))
                underside.append(ring_row)
            mesh.patch(underside, PEARL)


def rock(center, size, tint, sides=12, taper=0.3):
    """Irregular columns of blue basalt, worn along their horizontal seams."""
    rx, ry, rz = size
    phase = uniform(0, tau)
    dx = uniform(-0.15, 0.15)
    dz = uniform(-0.12, 0.12)
    rows = []
    for height, scale in (
        (-1.0, 0.42),
        (-0.81, 0.94),
        (-0.36, 1.0),
        (-0.11, 0.94),
        (-0.06, 1.02),
        (0.4, 0.94),
        (0.78, 0.85),
        (0.95, 0.67),
        (1.0, 0.03),
    ):
        row = []
        for j in range(sides):
            a = tau * j / sides
            lobe = cos(3 * a + phase) + 0.6 * cos(5 * a + phase + height)
            radius = scale * (1.0 - taper * height) * (1.0 + 0.12 * lobe)
            x = rx * (radius * cos(a) + dx * height)
            y = ry * (height + 0.075 * scale * sin(3 * a - phase))
            z = rz * (-radius * sin(a) + dz * height)
            color = mul(tint, min(1, 0.78 + 0.19 * height + 0.055 * lobe))
            row.append((add(center, (x, y, z)), color, 0))
        rows.append(row)
    first = mesh.count
    mesh.patch(rows, STONE)
    mesh.record(first, Shape.ROCK, *center, *size, *tint, taper, phase, dx, dz)


def cliffs():
    """Only two buttresses frame the shell. The entire horizon is open."""
    shade = (0.86, 0.93, 1.0)
    for sign in (-1, 1):
        for i in range(5):
            z = 6.1 - 1.96 * i
            h = uniform(1.3, 3.75)
            x = sign * (6.6 + uniform(0, 1.3))
            rock((x, h * 0.25, z), (2.5, h * 0.94 + 1.4, 2.33), shade, sides=18)
            rock((x * 0.79, 0.37, z), (1.6, uniform(0.56, 1.65), 1.83), shade, sides=15)


def coral(root, size, color, angle, depth=4):
    """Grow a candelabrum with curved, tapering stems and swollen polyp tips."""
    direction = (cos(angle), 0, sin(angle))
    side = (-sin(angle), 0, cos(angle))
    close = root[2] > -13 and abs(root[0]) < 6
    foreground = -4.5 < root[2] < 2.4 and abs(root[0]) < 3.8
    tip_color = mix(color, (1.0, 0.79, 0.61), 0.43)

    def branch(origin, lean, length, radius, count, previous):
        bend = uniform(-0.15, 0.15)
        axis = add(mul(direction, sin(lean)), (0, cos(lean), 1.35 * bend))
        end = add(origin, mul(axis, length))
        # Both daughters leave the fork along the parent's tangent. A slight
        # turn back toward the surface rounds the silhouette at the ends.
        tangent = unit(add(axis, (0, 0.45, 0)))
        first = add(origin, mul(mix(previous, axis, 0.35), 0.4 * length))
        last = sub(end, mul(tangent, 0.45 * length))
        path, radii = [], []
        segments = 4 if close else 2
        for i in range(segments + 1):
            t = i / segments
            left = mix(mix(origin, first, t), mix(first, last, t), t)
            right = mix(mix(first, last, t), mix(last, end, t), t)
            bow = mul(side, sin(pi * t) * bend * length * 0.49)
            path.append(add(mix(left, right, t), bow))
            radii.append(radius * (1.0 - 0.3 * t - 0.17 * sin(pi * t)))
        start_weight = 0.28 * ((depth - count) / (depth + 1)) ** 2
        end_weight = 0.28 * ((depth - count + 1) / (depth + 1)) ** 2
        bottom = mix(color, tip_color, 1 / (count + 2))
        if count == depth:
            bottom = mul(color, 0.64)
        tip = mix(color, tip_color, 1 / (count + 1))
        tube(
            path,
            radii,
            bottom,
            sides=10 if foreground else 7 if close else 5,
            tip=tip,
            start_sway=start_weight,
            sway=end_weight,
        )
        if count == 0:
            chance = rng.random()
            material = LIGHT if chance < 0.35 else FLORA
            r = radius * (0.77 + 0.32 * chance)
            bulb(
                end,
                (r, 1.33 * r, r),
                tip,
                material,
                10 if foreground else 7 if close else 4,
                end_weight,
                1.65,
            )
            if foreground and chance > 0.42:
                # The luminous inner disk is visible at eye level as well
                # as from above, even on the more horizontal fingertips.
                centre = add(end, mul(tangent, r * 1.14))
                bulb(
                    centre,
                    (r * 0.52, r * 0.51, r * 0.52),
                    SUN,
                    LIGHT,
                    6,
                    end_weight,
                    1.6,
                )
            if close and (foreground or chance < 0.62):
                # Shorter spurs share the last stem's motion at their join.
                for sign in (-1, 1):
                    spur = unit(add(mul(direction, sign), (0, 0.86, bend * 4)))
                    bud = add(path[-3], mul(spur, length * (0.33 + 0.22 * chance)))
                    elbow = add(mix(path[-3], bud, 0.55), (0, -0.062 * length, 0))
                    start = start_weight + (end_weight - start_weight) * 0.25
                    tube(
                        [path[-3], elbow, bud],
                        [0.56 * r, 0.38 * r, 0.31 * r],
                        color,
                        sides=5,
                        tip=tip,
                        start_sway=start,
                        sway=end_weight,
                    )
                    bulb(
                        bud,
                        (0.61 * r, 0.79 * r, 0.61 * r),
                        mix(tip, SUN, 0.31),
                        material,
                        7 if foreground else 5,
                        end_weight,
                        1.5,
                    )
            return
        if foreground:
            for j in range(1, 4):
                turn = j * 2.36 + lean
                offset = add(mul(direction, cos(turn)), mul(side, sin(turn)))
                bud = add(path[j], mul(offset, radii[j] * 0.89))
                r = 0.31 * radius
                weight = (
                    start_weight + (end_weight - start_weight) * (j / segments) ** 2
                )
                bulb(bud, (r, r * 1.35, r), tip_color, FLORA, 6, weight)
        split = uniform(0.28, 0.66)
        for sign in (-1, 1):
            branch(
                end,
                0.58 * lean + sign * split,
                length * uniform(0.66, 0.94),
                radius * 0.71,
                count - 1,
                tangent,
            )

    branch(root, uniform(-0.25, 0.25), size * 0.29, size * 0.048, depth, (0, 1, 0))


def feather(p, height, color):
    lean = uniform(-0.47, 0.47)
    angle = uniform(-0.5, 0.5)
    path = []
    for i in range(17):
        t = i / 16
        offset = (lean * t * t + 0.06 * sin(t * pi), t, angle * t)
        path.append(add(p, mul(offset, height)))
    tube(
        path,
        [height * (0.012 - 0.009 * i / 16) for i in range(17)],
        color,
        tip=ICE,
        sway=0.36,
    )
    for i, origin in enumerate(path[2:-1], start=2):
        t = i / 16
        length = 0.125 * height * sin(pi * t) ** 0.7
        for sign in (-1, 1):
            tip = add(origin, (sign * length, 0.62 * length, angle * sign * length))
            tube(
                [origin, tip],
                [height * 0.009, height * 0.003],
                color,
                LIGHT,
                3,
                tip=mix(color, ICE, t),
                start_sway=0.36 * t * t,
                sway=0.36 * t * t,
                emission=0.87,
            )
    bulb(path[-1], (0.023 * height,) * 3, SUN, LIGHT, 5, 0.36, 3.8)


def anemone(p, size):
    color = rng.choice([PINK, LILAC, (1.0, 0.56, 0.36), (0.31, 0.68, 1.0)])
    near = -7.0 < p[2] < 3 and abs(p[0]) < 4
    for i in range(16):
        a = i * 2.4
        reach = 0.42 * size * sqrt(i / 16)
        d = (cos(a), 0, sin(a))
        length = size * (uniform(0.8, 1.1) - 0.34 * i / 16)
        end = add(add(p, mul(d, reach)), (size * 0.1, length, 0))
        mid = add(add(p, mul(d, reach * 0.35)), (0, length * 0.57, 0))
        tip = mix(color, (1, 0.88, 0.64), uniform(0.3, 0.96))
        radius = size * 0.052
        path = [add(p, mul(d, reach * 0.36)), mid, end]
        radii = [2 * radius, radius, 0.61 * radius]
        if near:
            path.insert(1, add(mix(path[0], mid, 0.5), mul(d, -0.07 * length)))
            path.insert(3, add(mix(mid, end, 0.64), mul(d, 0.043 * length)))
            radii = [2 * radius, 1.33 * radius, radius, 0.64 * radius, 0.53 * radius]
        tube(path, radii, color, sides=8 if near else 5, tip=tip, sway=0.22)
        bulb(end, (radius,) * 3, tip, LIGHT, 9 if near else 5, 0.22, 1.55)


def fronds(p, size):
    for i in range(8):
        angle = i * 2.39
        lean = uniform(0.28, 0.65)
        height = size * uniform(0.45, 1.14)
        color = rng.choice([JADE, ICE, (0.61, 0.87, 0.45), (0.37, 0.82, 0.73)])
        rows = []
        for j in range(9):
            t = j / 8
            w = height * (0.001 + sin(pi * t) ** 0.65 * 0.086)
            a = angle + 1.65 * t
            x = height * (lean * cos(angle) * t * t + 0.068 * sin(t * 7))
            z = height * lean * sin(angle) * t * t
            row = []
            for side in (-1, 0, 1):
                pos = (
                    x + side * w * cos(a),
                    t * height + (1 - abs(side)) * w * 0.35,
                    z + side * w * sin(a),
                )
                tint = mul(color, 0.34 + 0.60 * t + 0.06 * abs(side))
                row.append((add(p, pos), tint, t * t * 0.85))
            rows.append(row)
        mesh.patch(rows, FLORA, False)


def beds():
    for sign in (-1, 1):
        for i in range(18):
            z = 2.0 - i * 1.63
            x = sign * (1.9 + 0.12 * i + uniform(0.0, 0.86))
            h = floor_y(x, z) - 0.08
            size = uniform(0.81, 1.45) * (1 + i / 21)
            if i == 0:
                x = sign * 2.32
                size *= 0.67
            if i in (0, 3, 7, 10, 14):
                feather((x, h, z), 1.26 * size, ICE if sign < 0 else LILAC)
                feather((x + 0.38, h, z + 0.1), 0.84 * size, ICE)
            if i % 2:
                for k in range(3):
                    base = (x + sign * (0.22 * k), h, z + uniform(-0.33, 0.33))
                    tint = rng.choice([PINK, (1, 0.45, 0.26), (1, 0.43, 0.68), LILAC])
                    coral(
                        base,
                        size * (1 + 0.38 * k),
                        tint,
                        uniform(-0.78, 0.78),
                        4 if k == 1 else 3,
                    )
            fronds((x + sign * 0.32, h, z), size)
            anemone((x - sign * 0.28, h, z + 0.44), 0.52 * size)
            for _ in range(4):
                offset = uniform(-0.79, 0.79)
                radius = uniform(0.16, 0.53) * size
                rock(
                    (x + offset, h - 0.18, z - 0.45),
                    (radius, radius * 0.8, radius * 0.94),
                    (0.79, 0.96, 1),
                    8,
                )
        for i in range(110):
            x = sign * uniform(0.6, 3.68)
            z = uniform(-10, 3.5)
            shade = rng.choice([(1, 0.76, 0.54), (0.64, 0.96, 1), (0.96, 0.88, 1)])
            r = uniform(0.017, 0.065)
            bulb((x, floor_y(x, z) + 0.01, z), (r, r * 0.56, r * 1.22), shade, PEARL, 6)


def mooncap(p: Vec, size: float, color: Vec):
    """A pale stalk with a glowing, ribbed bell and a scalloped edge."""
    dx, dz = uniform(-0.2, 0.2), uniform(-0.16, 0.16)
    head = add(p, mul((dx, 1, dz), size))
    joint = add(p, mul((dx * 0.2, 0.6, dz), size))
    tube(
        [p, joint, head],
        [size * v for v in (0.023, 0.011, 0.017)],
        mul(color, 0.55),
        LIGHT,
        4,
        tip=color,
    )
    rows = []
    for r, h, light in (
        (0.01, 0.0, 0.55),
        (0.136, -0.024, 1.0),
        (0.119, 0.038, 0.7),
        (0.064, 0.081, 0.44),
        (0.002, 0.097, 0.76),
    ):
        row = []
        for i in range(12):
            a = tau * i / 12
            ridge = 0.019 * (i % 2)
            offset = (r * cos(a), h + ridge * r / 0.14, -r * sin(a))
            tint = mix(color, (1.0, 0.88, 0.91), 0.22 * (i % 2))
            row.append((add(head, mul(offset, size)), mul(tint, light), 0))
        rows.append(row)
    first = mesh.count
    mesh.patch(rows, LIGHT)
    mesh.record(first, Shape.CAP, *head, size, *color)


def pinnacle(base: Vec, height: float, radius: float):
    """Slender fingers of rock rising from the fractured rim of a shelf."""
    bend = uniform(-0.13, 0.13)
    phase = uniform(0, tau)
    tint = rng.choice([(0.51, 0.6, 0.89), (0.56, 0.77, 0.88), (0.58, 0.69, 0.95)])
    for i in range(7):
        a = phase + 2.4 * i
        h = height if i == 0 else height * uniform(0.24, 0.85)
        r = radius * (0.7 if i == 0 else uniform(0.21, 0.47))
        offset = 0 if i == 0 else radius * uniform(0.43, 0.91)
        path = []
        radii = []
        for level, scale in (
            (-0.18, 1.6),
            (0.33, 1.0),
            (0.54, 0.72),
            (0.6, 0.81),
            (0.83, 0.45),
            (0.96, 0.25),
            (1.0, 0.025),
        ):
            x = h * bend * level + offset * cos(a)
            path.append(add(base, (x, level * h, offset * sin(a))))
            radii.append(r * scale * uniform(0.84, 1.1))
        sides = 4 if base[2] < -58 else 6
        tube(path, radii, mul(tint, 0.73), STONE, sides, tip=tint)


def garden(p: Vec, scale: float, *, near=False):
    """A patch of glowworms, stalks and polyps rooted in the same limestone bed."""
    tint = rng.choice([PINK, LILAC, (1.0, 0.5, 0.74), (0.4, 0.62, 1.0)])
    accent = mix(tint, ICE, uniform(0.1, 0.86))
    if near:
        coral(p, scale * 1.2, tint, uniform(-0.5, 0.5), 5)
        anemone(add(p, (0.24 * scale, 0, 0)), scale * 0.64)
        fronds(add(p, (-0.4 * scale, 0, 0)), 1.15 * scale)
    elif rng.random() < 0.48:
        coral(p, scale * uniform(1.0, 1.6), tint, uniform(-0.9, 0.9), 4)
    for i in range(rng.randint(3, 7)):
        pos = add(p, mul((uniform(-0.61, 0.61), 0, uniform(-0.3, 0.3)), scale))
        mooncap(pos, uniform(0.48, 1.65) * scale, accent if i % 2 else tint)
    for i in range(21):
        offset = uniform(-0.8, 0.8)
        r = uniform(0.036, 0.17) * scale
        pos = add(p, mul((offset, 0.065, uniform(-0.48, 0.48)), scale))
        shade = mix(tint, accent, rng.random())
        bulb(pos, (r, 1.34 * r, r), shade, PEARL if i % 5 else LIGHT, 8 if near else 5)
        if i % 3 == 0:
            bead = 0.3 * r
            bulb(add(pos, (0, 1.56 * r, 0)), (bead, bead, bead), SUN, LIGHT, 4)


def rocky_rim(x, top, z, radius):
    """Cracked outcrops and colonies of luminous polyps at the water's edge."""
    for i in range(13):
        a = tau * i / 13
        w = radius * uniform(0.13, 0.36)
        p = (x + 0.78 * radius * cos(a), top - w * 0.82, z + 0.78 * radius * sin(a))
        rock(p, (w, 0.99 * w, w), (0.63, 0.83, 0.96), 7, 0.05)
        if i % 2:
            continue
        color = rng.choice([PINK, ICE, LILAC, (1.0, 0.66, 0.36)])
        for j in range(7):
            height = w * uniform(0.21, 0.81)
            offset = uniform(-0.49, 0.49) * w
            root = add(p, (offset, 0.85 * w, 0.21 * w * sin(j)))
            end = add(root, (offset * 0.62, height, 0))
            tube([root, end], [0.068 * w, 0.02 * w], color, FLORA, 4, tip=ICE)
            bead = 0.057 * w
            bulb(end, (bead, 1.45 * bead, bead), color, LIGHT, 4, emission=4.2)


def island(x, top, z, radius):
    base = floor_y(x, z) - 1.2
    depth = max(0.8, top - base)
    color = rng.choice([(0.69, 0.74, 0.95), (0.75, 0.94, 1.0), (0.66, 0.84, 0.93)])
    rock((x, top - depth * 0.51, z), (radius, depth * 0.51, radius), color, 14, 0.11)
    rock((x, top - 0.42, z), (radius * 0.91, 0.45, radius), color, 16, 0.04)
    garden((x - radius * 0.25, top - 0.055, z + radius * 0.27), radius * 0.46)
    rocky_rim(x, top, z, radius)


def shelves():
    for sign in (-1, 1):
        for i in range(4):
            z = 0.25 - i * 1.56
            x = sign * (4.38 + uniform(-0.31, 0.21))
            top = uniform(1.25, 2.56)
            # A thin overhang above a tapering support.
            rock(
                (x + 0.56 * sign, top - 1.2, z),
                (1.53, 1.19, 1.04),
                (0.77, 0.91, 1),
                12,
                0.05,
            )
            rock((x, top - 0.24, z), (1.23, 0.25, 1.09), (0.74, 0.85, 0.92), 16, 0.0)
            garden((x - sign * 0.44, top - 0.068, z), uniform(0.68, 1.36), near=True)
            if i in (0, 3):
                feather(
                    (x - sign * 0.7, top - 0.09, z + 0.24), uniform(1.05, 2.15), LILAC
                )
        for i in range(5):
            z = 1.5 - i * 1.72
            x = sign * uniform(1.92, 2.65)
            garden((x, floor_y(x, z) - 0.04, z), uniform(0.35, 0.63))


def sea_fans():
    """The ribs splay out from one anchor and join into a delicate lattice."""
    for side in (-1, 1):
        for x, y, z, size in (
            (3.68, 2.08, -2.6, 1.41),
            (3.77, 1.6, -4.25, 1.8),
            (6.6, 0.01, -8.45, 1.8),
            (2.27, 0, -0.5, 1.08),
        ):
            base = (side * x, y, z)
            color = rng.choice([PINK, LILAC, (1, 0.62, 0.41)])
            size *= 0.76
            if y > 0:
                root = add(base, (side * 0.6, -0.46, 0))
                rock(root, (0.95, 0.31, 0.55), (0.73, 0.82, 0.89), 13, 0.0)
                tube(
                    [root, add(base, (side * 0.1, -0.19, 0)), base],
                    [0.11, 0.073, 0.036],
                    color,
                    FLORA,
                    8,
                )
            else:
                base = (side * x, floor_y(x * side, z) - 0.024, z)
            curves = []
            for i in range(29):
                turn = (i - 14) / 14
                angle = turn * 0.81 - side * 0.56
                path = []
                radii = []
                for j in range(11):
                    t = j / 10
                    a = angle + 0.033 * sin(1.7 * i + j * 2.1)
                    length = (
                        size
                        * t
                        * (0.98 + 0.036 * sin(1.96 * i + t) + 0.057 * sin(0.43 * i))
                    )
                    offset = (length * sin(a), length * cos(a), size * 0.22 * turn * t)
                    path.append(add(base, offset))
                    radii.append(size * (0.004 + 0.014 * (1 - t) ** 2))
                tube(path, radii, color, FLORA, 4, tip=(1.0, 0.8, 0.64))
                r = size * 0.013
                bulb(path[-1], (r, r, r), color, LIGHT, 4, emission=3.0)
                curves.append(path)
            for j in range(3, 10):
                path = [line[j] for line in curves]
                tube(path, [0.004 * size] * len(path), color, LIGHT, 3)


def shell_fragments():
    for side in (-1, 1):
        for i in range(18):
            x = side * uniform(0.65, 2.15)
            z = uniform(-10.2, 1.68)
            if x * x + z * z < 1.68:
                continue
            angle = uniform(0, tau)
            size = uniform(0.074, 0.24)
            rows = []
            for j in range(6):
                t = 0.02 + 0.98 * j / 5
                row = []
                for k in range(21):
                    rib = 0.5 + 0.5 * cos(k * pi)
                    a = angle + 0.079 * (k - 10)
                    reach = size * t * (1 + 0.065 * rib)
                    px, pz = x + reach * cos(a), z + reach * sin(a)
                    py = (
                        floor_y(px, pz)
                        + 0.01
                        + size * (0.31 * sin(pi * t) + 0.16 * t * rib)
                    )
                    tint = mix(
                        (0.93, 0.39, 0.31), (1.0, 0.81, 0.64), 0.58 * t + 0.42 * rib
                    )
                    row.append(((px, py, pz), tint, 0))
                rows.append(row)
            mesh.patch(rows, GOLD if i % 3 == 0 else PEARL, False)


def archway(start: Vec, end: Vec, depth: float, drop=2.3):
    """Vaulted aqueduct span between two pillars."""
    right = unit(sub(end, start))
    forward = cross(right, (0, 1, 0))
    rim = []
    bands = []
    for level in (1, 0.94, 0.88, 0):
        row = []
        for i in range(21):
            t = 0.5 - 0.5 * cos(pi * i / 20)
            point = add(
                mix(start, end, t),
                (0, -level * drop * (1 - 0.81 * sin(pi * i / 20)), 0),
            )
            row.append(point)
        bands.append(row)
        if level == 1:
            rim = row
    for side in (-1, 1):
        rows = []
        for j, band in enumerate(bands):
            tint = (0.54, 0.79, 0.86) if j == 2 else (0.72, 0.89, 0.88)
            rows.append(
                [(add(point, mul(forward, depth * side)), tint, 0) for point in band]
            )
        mesh.patch(rows, STONE, False)
        tube(
            [add(p, mul(forward, depth * side)) for p in rim],
            [depth * 0.078] * 21,
            GILT,
            GOLD,
            4,
        )
    mesh.patch(
        [
            [
                (add(point, mul(forward, depth * s)), (0.68, 0.81, 0.81), 0)
                for point in rim
            ]
            for s in (-1, 1)
        ],
        STONE,
        False,
    )
    tube([start, end], [depth * 1.12] * 2, (0.86, 0.84, 0.68), STONE, 6)


def tower(x, y, z, scale):
    """A domed tide lantern with corner posts and a pierced arcade."""
    origin = (x, y, z)
    marble = (0.66, 0.81, 0.86)
    patina = (0.25, 0.54, 0.65)

    def lathe(levels, color, material):
        points = [add(origin, (0, scale * height, 0)) for height, _ in levels]
        tube(points, [r * scale for _, r in levels], color, material, 18)

    lathe([(-0.4, 0.89), (0.0, 1.06), (0.14, 1.06), (0.36, 0.79)], marble, STONE)
    lathe(
        [
            (1.85, 0.77),
            (1.96, 1.0),
            (2.06, 1.01),
            (2.15, 0.84),
            (2.3, 0.76),
            (2.54, 0.55),
            (2.69, 0.25),
            (2.9, 0.07),
        ],
        patina,
        PEARL,
    )
    lathe([(2.81, 0.16), (3.0, 0.12), (3.55, 0.012)], GILT, GOLD)
    for height, radius in ((0.15, 1.05), (2.07, 1.0), (2.79, 0.19)):
        ring(
            add(origin, (0, height * scale, 0)),
            scale * radius,
            0.048 * scale,
            GILT,
            steps=18,
        )
    for i in range(6):
        angle = tau * i / 6
        axis = (cos(angle), 0, sin(angle))
        post = add(origin, mul(axis, 0.74 * scale))
        path = [add(post, (0, h * scale, 0)) for h in (0.24, 0.46, 1.46, 1.59, 2.0)]
        tube(
            path,
            [r * scale for r in (0.19, 0.115, 0.105, 0.18, 0.15)],
            marble,
            STONE,
            7,
        )
        edge = (0.74 * cos(angle + tau / 6), 2.0, 0.74 * sin(angle + tau / 6))
        archway(path[-1], add(origin, mul(edge, scale)), 0.13 * scale, 0.5 * scale)
    bulb(
        add(origin, (0, 1.21 * scale, 0)),
        mul((0.2, 0.41, 0.2), scale),
        SUN,
        LIGHT,
        10,
        emission=4,
    )


def skyline():
    """The upper and lower roads cross at different depths."""
    for initial, z, y, dz, count in ((-25, -44, 2.5, 0.18, 5), (5, -56, 1.5, 1.13, 6)):
        for i in range(count):
            x = initial + 5.58 * i
            level = y + 0.42 * i
            p = (x, level, z + dz * i)
            tube([(x, -10, p[2]), p], [0.83, 0.36], (0.71, 0.79, 0.96), STONE, 7)
            if i < count - 1:
                archway(p, add(p, (5.58, 0.42, dz)), 0.42, 3.3)
            if i in (0, count - 1):
                tower(*p, uniform(0.86, 1.54))
            else:
                tube(
                    [p, add(p, (0, 1.23, 0))], [0.4, 0.01], (0.73, 0.85, 0.93), STONE, 7
                )
                bulb(add(p, (0, 1.23, 0)), (0.09, 0.16, 0.09), SUN, LIGHT)
    for i in range(11):
        a = tau * i / 11
        x, z = 3 + 3.85 * cos(a), -36 + 3.85 * sin(a)
        top = -1.6 + 1.4 * cos(2 * a + 0.92)
        island(x, top, z, uniform(0.93, 1.48))


def ornament():
    """Nested gold horizons, compass rose and enamel details on the dais."""
    for radius in (1.42, 1.57, 2.63, 2.72, 3.17):
        ring((3, 1.495, -36), radius, 0.022, GILT, steps=78)
    for i in range(24):
        angle = tau * i / 24
        d = (cos(angle), 0, sin(angle))
        side = (-sin(angle), 0, cos(angle))
        point = (3, 1.5, -36)
        offset = mul(side, 0.145)
        base = add(point, mul(d, 1.68))
        mid = add(point, mul(d, 2.13))
        tip = add(point, mul(d, 2.49))
        path = [base, add(mid, offset), tip, sub(mid, offset), base]
        tube(path, [0.014] * len(path), SUN, GOLD, 5)
        bulb(mid, (0.067, 0.043, 0.067), ICE if i % 2 else SUN, LIGHT)
    for i in range(12):
        a = tau * i / 12
        center = (3, 5, -36)
        d = (cos(a), sin(a), 0)
        gem = add(center, mul(d, 2.72))
        ring(add(gem, (0, 0, 0.14)), 0.117, 0.025, GILT, (0, 0, 1), GOLD, 16)
        bulb(
            add(gem, (0, 0, 0.15)), (0.106, 0.106, 0.087), (0.37, 0.79, 0.92), PEARL, 10
        )
        path = []
        for j in range(17):
            t = j / 16
            angle = a + t * tau / 12
            direction = (cos(angle), sin(angle), 0)
            radius = 2.69 - 0.27 * sin(t * pi)
            path.append(add(center, mul(direction, radius)))
        tube(path, [0.023] * 17, GILT, GOLD)


def observatory():
    marble = (0.92, 0.88, 0.71)
    for i in range(-4, 5):
        x = 3 + i * 5.2
        y = 0.29 + i * 0.18
        z = -36 - i * 1.25
        if i != 4:
            archway((x, y, z), (x + 5.2, y + 0.18, z - 1.25), 0.4)
        if i:
            tube(
                [(x, -10, z), (x, y - 1.1, z), (x, y, z), (x, y + 0.15, z)],
                [0.67, 0.34, 0.49, 0.44],
                marble,
                STONE,
                10,
            )
            if abs(i) in (2, 4):
                tower(x, y + 0.2, z, 1.23 if i > 0 else 0.85)
                continue
            ring((x, y + 0.2, z), 0.43, 0.065, GILT, steps=12)
            tube([(x, y, z), (x, y + 1.35, z)], [0.26, 0.03], GILT, GOLD, 8)
            bulb((x, y + 1.36, z), (0.14, 0.14, 0.14), ICE, LIGHT)
    for i in range(17):
        angle = i * 2.4
        x = 3 + 2.31 * cos(angle)
        z = -36 + 2.31 * sin(angle)
        rock(
            (x, -4.75, z),
            (uniform(1.1, 2.1), uniform(4.5, 6.1), 1.78),
            (0.79, 0.9, 1),
            10,
        )
    path = [(3, y, -36) for y in (-7.8, 0.20, 0.43, 0.51, 0.64, 1.1, 1.26, 1.46)]
    tube(path, [3.0, 3.18, 3.52, 3.52, 3.22, 3.26, 3.58, 3.58], marble, STONE, 66)
    tube([(3, 1.451, -36), (3, 1.48, -36)], [3.59, 0.002], marble, STONE, 66)
    for height in (0.54, 1.21, 1.45):
        ring((3, height, -36), 3.53, 0.077, GILT)
    for i in range(12):
        angle = tau * i / 12
        if sin(angle) > 0.41:
            continue
        x = 3 + 2.91 * cos(angle)
        z = -36 + 2.91 * sin(angle)
        path = [(x, y, z) for y in (1.42, 1.64, 1.73, 3.05, 3.23, 3.4, 3.94)]
        tube(path, [0.29, 0.30, 0.18, 0.17, 0.29, 0.28, 0.01], marble, STONE, 14)
        ring((x, 3.34, z), 0.29, 0.046, GILT, steps=15)
        bulb((x, 3.94, z), (0.08, 0.14, 0.08), SUN, LIGHT)
    center = (3, 5, -36)
    tube(
        [(3, 1.4, -36), (3, 1.78, -36), (3, 2.6, -36)],
        [1.35, 0.68, 0.25],
        GILT,
        GOLD,
        20,
    )
    ring(center, 2.72, 0.15, GILT, (0, 0, 1), steps=96)
    ring(center, 2.58, 0.035, SUN, (0, 0, 1), LIGHT, 96)
    ring(center, 2.39, 0.079, GILT, (1, -0.52, 0.34), steps=74)
    ring(center, 2.22, 0.079, GILT, (-0.34, -0.8, 0.48), steps=74)
    ring(center, 1.63, 0.052, GILT, (0.32, -1, 0.15), steps=64)
    ring(center, 0.79, 0.028, SUN, (0, 0, 1), LIGHT)
    bulb(center, (0.48, 0.48, 0.48), SUN, LIGHT, 26, emission=6)
    for i in range(32):
        angle = tau * i / 32
        d = (cos(angle), sin(angle), 0)
        origin = add(center, mul(d, 2.74))
        radius = 0.43 if i % 8 == 0 else 0.18
        tube([origin, add(origin, mul(d, radius))], [0.088, 0.004], GILT, GOLD, 7)
        if i % 4 == 0:
            bulb(add(center, mul(d, 2.3)), (0.13, 0.13, 0.13), SUN, LIGHT, 8)


def kelp(p, height, angle, tint):
    """Twisted, fluted ribbons. The centre vein carries only a few flecks of light."""
    for leaf in range(7):
        lean = uniform(-0.49, 0.49)
        length = uniform(0.54, 1.22) * height
        rows = []
        for i in range(25):
            t = i / 24
            width = (0.003 + 0.048 * sin(pi * t) ** 0.71) * min(length, 9.0)
            theta = angle + leaf * 2.4 + t * 2.35
            bend = 0.072 * sin(t * 7 + leaf) * t + lean * t * t
            centre = add(p, mul((bend, t, 0.18 * t * sin(leaf)), length))
            row = []
            weight = 0.92 * t * t
            for j in range(-2, 3):
                u = j / 2
                curl = abs(u) ** 2 * sin(35 * t + leaf)
                w = width * u * (1 + 0.24 * curl)
                offset = (
                    w * cos(theta),
                    width * (0.46 * curl - 0.23 * u * u),
                    w * sin(theta),
                )
                shade = mix((0.045, 0.26, 0.39), tint, t**0.69)
                edge = 0.31 * abs(u) ** 3 + (0.22 if j == 0 else 0)
                row.append((add(centre, offset), mix(shade, ICE, edge), weight))
            rows.append(row)
            if i in (12, 17, 20, 22) and leaf % 2:
                r = length * 0.007
                bulb(centre, (r, 1.62 * r, r), ICE, LIGHT, 5, weight, 3.2)
        first = mesh.count
        mesh.patch(rows, FLORA, False)
        mesh.record(first, Shape.KELP, *p, length, angle, leaf, lean, *tint)


def moon_shrine():
    """Inlaid nacre crescent over a dark recess, chosen to echo the wizard's hat."""
    centre = (-2.32, 2.65, 7.73)
    rows = []
    outer, inner = [], []
    for i in range(85):
        t = i / 84
        a = (t - 0.5) * 4.29
        radial = (cos(a), sin(a), 0)
        width = 0.007 + 0.365 * sin(pi * t) ** 1.42
        seam = add(centre, mul(radial, 1.36 - width))
        outer.append(add(seam, mul(radial, width)))
        inner.append(sub(seam, mul(radial, width)))
        row = []
        for j in range(20):
            b = tau * j / 20
            local = add(mul(radial, width * cos(b)), (0, 0, width * 0.52 * sin(b)))
            ridge = 0.5 + 0.5 * cos(42 * pi * t)
            pos = add(seam, mul(local, 1 + 0.045 * ridge))
            tint = mix((1.0, 0.39, 0.42), (1.0, 0.94, 0.62), 0.44 + 0.38 * ridge)
            row.append((pos, tint, 0))
        rows.append(row)
        if i % 3 == 0:
            r = 0.042 + width * 0.07
            bulb(
                add(outer[-1], mul(radial, 0.052)),
                (r, r, r),
                SUN,
                LIGHT if i % 6 else PEARL,
                8,
            )
    mesh.patch(rows, LIGHT)
    for edge in (outer, inner):
        tube(edge, [0.029] * len(edge), GILT, GOLD, 8)
    # A hanging star marks the cut-out. A second, smaller trail is set in
    # the surrounding rock like the points of a constellation.
    star = add(centre, (-0.34, 0.13, -0.10))
    tube([outer[-1], star], [0.009, 0.009], GILT, GOLD)
    bulb(star, (0.14, 0.15, 0.14), (1.0, 0.72, 0.38), LIGHT, 12, emission=4.2)
    for i in range(8):
        a = tau * i / 8
        d = (cos(a), sin(a), 0)
        length = 0.39 if i % 2 == 0 else 0.24
        tube(
            [star, add(star, mul(d, length))],
            [0.106, 0.004],
            SUN,
            LIGHT,
            8,
            emission=3.0,
        )
    for i in range(41):
        a = tau * i / 41
        point = add(centre, (1.63 * cos(a), 1.63 * sin(a), 0.16))
        r = 0.018 if i % 4 else 0.047
        bulb(point, (r, r, r), ICE if i % 4 else SUN, LIGHT, 6, emission=2.3)


def back_reef():
    """Leave a channel between the shell and the southern ruins."""
    slate = (0.62, 0.71, 0.98)
    for i in range(21):
        a = pi * (i / 20 - 0.5)
        x, z = 6.7 * sin(a), 5.85 + 4.74 * cos(a)
        if abs(x) < 4.5:
            continue
        height = uniform(2.4, 4.15)
        rock((x, height * 0.34, z), (1.61, height * 0.83, 1.66), slate, 17, 0.12)
        rock((x * 0.95, 0.5, z - 0.44), (1.2, 1.04, 1.06), slate, 13)
        top = uniform(0.79, 3.4)
        rock(
            (x * 0.85, top / 2 - 0.15, z - 1.42),
            (1.12, top / 2 + 0.16, 1.17),
            slate,
            15,
            0.1,
        )
        p = (x * 0.85, top - 0.08, z - 1.65)
        garden(p, uniform(0.67, 1.08))
        kelp(p, uniform(1.0, 2.4), a, rng.choice([JADE, ICE, LILAC]))
    for i in range(19):
        a = pi * (i / 18 - 0.5)
        x, z = 4.6 * sin(a), 3.88 + 3.58 * cos(a)
        p = (x, floor_y(x, z) - 0.07, z)
        if i % 2:
            coral(p, uniform(0.9, 1.52), rng.choice([PINK, LILAC]), a * 0.47, 3)
        else:
            height = uniform(1.3, 2.52) if abs(x) > 3.4 or x > 0 else 0.86
            kelp(p, height, a, JADE)
        anemone(add(p, (0.2, 0, -0.28)), uniform(0.41, 0.68))
        garden(add(p, (-0.39, 0, -0.11)), uniform(0.32, 0.74))
    for i in range(10):
        x = uniform(-3.92, -0.92)
        rock((x, -0.15, 7.8), (0.67, uniform(0.67, 1.08), 0.63), slate, 10)
    moon_shrine()
    for sign in (-1, 1):
        x = sign * 2.1
        kelp((x, floor_y(x, 0.77) - 0.02, 0.77), 0.96, 0.44, JADE)
        kelp((x * 1.27, floor_y(x * 1.27, -1.47) - 0.04, -1.47), 1.73, 1.51, ICE)


def lagoon():
    for part in (
        sand,
        cradle,
        cliffs,
        observatory,
        ornament,
        beds,
        shelves,
        skyline,
        sea_fans,
        shell_fragments,
        back_reef,
    ):
        part()
        print(part.__name__, mesh.count, len(mesh.indices) // 3)
