#!/usr/bin/env -S uv run --script
# /// script
# requires-python = ">=3.15"
# ///
"""Bake a ten-metre humpback. Local forward is −Z, the flukes lie in XZ.

Positive animation weights move the tail stock. Negative weights fold the
long pectoral fins independently. Matching surfaces use the same deformation.
"""

from math import cos, dist, pi, sin, tau
from pathlib import Path
from random import Random

from characters import EYE, GLINT, Mesh, Paint, Vec, add, cross, lerp, scale, sub, unit

BACK = Paint(0x28559B)
BLUE = Paint(0x468DCD)
MIST = Paint(0x9CCBEE)
BELLY = Paint(0xECF6F5)
GROOVE = Paint(0x89B4CC)
LIP = Paint(0x143865)
SPOT = Paint(0xC5E7FA, 1)
# Each cross section holds longitudinal position, width, dorsal and ventral
# radii and offset of the spine. Closer sections round off the broad snout.
SECTIONS = (
    (-5.000, 0.006, 0.005, 0.003, 0.060),
    (-4.948, 0.282, 0.081, 0.154, 0.058),
    (-4.768, 0.548, 0.175, 0.345, 0.040),
    (-4.300, 0.807, 0.358, 0.561, 0.025),
    (-3.510, 0.989, 0.572, 0.797, 0.000),
    (-2.560, 1.080, 0.855, 1.012, 0.000),
    (-1.430, 1.128, 1.034, 1.089, 0.000),
    (-0.210, 1.035, 1.041, 0.963, 0.042),
    (0.940, 0.766, 0.864, 0.783, 0.050),
    (1.830, 0.517, 0.695, 0.639, 0.019),
    (2.670, 0.315, 0.454, 0.473, -0.024),
    (3.360, 0.192, 0.248, 0.268, -0.041),
    (3.970, 0.177, 0.162, 0.150, -0.036),
    (4.359, 0.068, 0.037, 0.031, -0.009),
)


def smooth(t: float) -> float:
    x = max(0.0, min(1.0, t))
    return x * x * (3 - 2 * x)


def section(v: float):
    parameter = (len(SECTIONS) - 1) * v
    i = min(len(SECTIONS) - 2, int(parameter))
    t = parameter - i
    a = SECTIONS[max(i - 1, 0)]
    b = SECTIONS[i]
    c = SECTIONS[i + 1]
    d = SECTIONS[min(i + 2, len(SECTIONS) - 1)]
    for p, q, r, s in zip(a, b, c, d, strict=True):
        m0 = (r - p) * 0.5
        m1 = (s - q) * 0.5
        yield q + (r - q) * smooth(t) + t * (1 - t) * ((1 - t) * m0 - t * m1)


def hull(angle: float, v: float) -> Vec:
    z, width, upper, lower, center = section(v)
    height = cos(angle)
    return width * sin(angle), center + height * (upper if height > 0 else lower), z


def body(mesh: Mesh) -> None:
    start = len(mesh.vertices)
    mesh.patch(lambda u, v: hull(tau * u, v), 80, 90, BACK, wrap=True, flip=True)
    for k in range(start, len(mesh.vertices), 16):
        _, _, z = mesh.vertices[k : k + 3]
        angle = tau * mesh.vertices[k + 6]
        depth = -cos(angle)
        lower = smooth((depth - 0.165 - 0.235 * smooth((z + 4.4) / 2.4)) * 14)
        lower *= 1 - smooth((z - 0.8) / 2.9)
        color = lerp(BACK.rgb, BLUE.rgb, smooth((depth + 1) * 0.82))
        color = lerp(color, MIST.rgb, smooth((depth + 0.12) * 2.1) * 0.78)
        color = lerp(color, BELLY.rgb, lower)
        for channel, value in enumerate(color):
            mesh.vertices[k + 8 + channel] = value

    # Paired ventral pleats converge at the narrow end of the white bib.
    for i in range(-9, 10):

        def pleat(t: float, i=i) -> Vec:
            v = 0.049 + t * (0.614 - 0.097 * (i / 9) ** 2)
            angle = pi + i * 0.112 * (1 - 0.67 * t**3)
            return hull(angle, v)

        mesh.tube(pleat, lambda t: 0.004 + 0.009 * sin(t * pi), GROOVE, 38, 5)


def head(mesh: Mesh, side: int) -> None:
    def mouth(t: float) -> Vec:
        angle = side * (1.745 + 0.143 * sin(t * pi) - 0.192 * t**4)
        return hull(angle, 0.006 + 0.349 * t)

    mesh.tube(mouth, lambda t: 0.010 + 0.015 * sin(pi * t), LIP, 35, 7)
    eye = hull(side * 1.50, 0.387)
    mesh.bead(eye, (0.072, 0.154, 0.170), LIP, 20)
    mesh.bead(add(eye, (side * 0.041, 0, -0.006)), (0.063, 0.124, 0.126), EYE, 18)
    mesh.bead(add(eye, (side * 0.098, 0.043, -0.047)), 0.026, GLINT, 8)
    mesh.bead(add(eye, (side * 0.093, -0.052, 0.043)), 0.011, GLINT, 6)

    # Tubercles around the rostrum, and two blowhole slits above the eyes.
    for i in range(9):
        v = 0.066 + i * 0.029
        mesh.bead(
            hull(side * (1.181 + 0.19 * sin(i * 0.6)), v), 0.039 + i * 0.002, BLUE, 8
        )
        if side > 0:
            mesh.bead(hull(0, v), 0.032 + 0.014 * cos(i * 0.73), BACK, 8)
    mesh.tube(
        lambda t: hull(side * (0.033 + 0.073 * t), 0.391 + t * 0.016),
        lambda t: 0.006 + 0.022 * sin(t * pi),
        LIP,
        9,
    )


def freckles(mesh: Mesh, side: int) -> None:
    # Project each mark into the skin parameterization. Estimate both conversion
    # factors separately so the dots stay round near the narrow tail.
    rng = Random(82 + side)
    for _ in range(52):
        v = rng.uniform(0.201, 0.822)
        a = side * rng.uniform(0.62, 1.738)
        if 0.348 < v < 0.423 and abs(a) > 1.21:
            continue
        radius = rng.uniform(0.015, 0.052)
        p = hull(a, v)
        along = hull(a, v + 0.001)
        around = hull(a + 0.001, v)
        du = radius * 0.001 / dist(p, around)
        dv = radius * 0.001 / dist(p, along)
        normal = unit(cross(sub(along, p), sub(around, p)))

        def mark(t: float, w: float, a=a, v=v, du=du, dv=dv, normal=normal) -> Vec:
            r = 0.001 + 0.999 * w
            point = hull(a + du * r * cos(tau * t), v + dv * r * sin(tau * t))
            return add(point, scale(normal, 0.002 + 0.003 * (1 - r * r)))

        mesh.patch(mark, 9, 2, SPOT, wrap=True)


def pectoral(mesh: Mesh, side: int) -> None:
    def fin(u: float, v: float) -> Vec:
        angle = tau * u
        chord = (0.338 + 0.183 * sin(v * pi)) * (1.001 - v**3) ** 0.59
        scallop = 0.038 * sin(pi * v) * cos(11 * tau * v)
        leading = cos(angle)
        x = side * (0.799 + 2.481 * v - 0.655 * v**3)
        y = -0.281 - 0.794 * v - 0.222 * sin(v * pi)
        y += 0.25 * chord * sin(angle) + leading * chord * 0.212
        z = -1.681 + 1.41 * v + 0.955 * v * v - leading * chord
        z -= scallop * max(0.0, leading) ** 6
        return x, y, z

    for offset, paint in ((0.0, BLUE), (0.5, BELLY)):
        mesh.patch(
            lambda u, v, offset=offset: fin(u * 0.5 + offset, v),
            12,
            72,
            paint,
            flip=side < 0,
            motion=lambda u, v: -(v**1.36),
        )
    for i in range(1, 11):
        t = i / 11
        mesh.bead(fin(0, t), 0.055 - 0.023 * t, SPOT, 8, motion=-(t**1.36))
    mesh.tube(
        lambda t: fin(0, t),
        lambda t: 0.039 * (1.01 - t) ** 0.38,
        BELLY,
        72,
        5,
        motion=lambda u, v: -(v**1.36),
    )


def fluke(mesh: Mesh, side: int) -> None:
    def foil(u: float, v: float) -> Vec:
        a = tau * u
        # The trailing edge retreats at the centre, forming the tail notch.
        front = 3.518 + 1.458 * v**1.84
        rear = 4.322 + 0.651 * v**2 + 0.191 * sin(v * 1.9 * pi) * (1 - v)
        rear += 0.034 * sin(v * 13 * pi) * sin(v * pi)
        chord = max(0.012, rear - front)
        x = side * (1.914 * v - 0.024)
        y = -0.062 + 0.293 * v**2 - 0.117 * sin(v * pi) + 0.151 * chord * sin(a)
        return x, y, front + chord * (0.5 - 0.5 * cos(a))

    for offset, paint in ((0.0, BACK), (0.5, MIST)):
        mesh.patch(
            lambda u, v, offset=offset: foil(u * 0.5 + offset, v),
            11,
            48,
            paint,
            flip=side < 0,
        )
    mesh.tube(lambda t: foil(0.5, t), 0.014, BELLY, 48, 5)
    for i in range(7):
        mesh.bead(foil(0.58 + 0.021 * sin(i * 2), 0.21 + 0.087 * i), 0.023, SPOT, 6)


def dorsal(mesh: Mesh) -> None:
    def shape(u: float, v: float) -> Vec:
        taper = 1.003 - v
        z = 1.799 + 0.328 * v - (0.56 - 0.24 * v) * taper * cos(tau * u)
        y = 0.492 + 0.58 * v**0.69 - 0.162 * (z - 1.799)
        return 0.086 * taper * sin(tau * u), y, z

    mesh.patch(shape, 18, 16, BACK, wrap=True, flip=True)


def center_and_rig(mesh: Mesh) -> None:
    # Include the edging on each fluke and the raised lips in the bounds.
    points = mesh.vertices
    bounds = [(min(points[i::16]), max(points[i::16])) for i in range(3)]
    center = [(lo + hi) * 0.5 for lo, hi in bounds]
    factor = 10 / (bounds[2][1] - bounds[2][0])
    for k in range(0, len(points), 16):
        for axis in range(3):
            points[k + axis] = (points[k + axis] - center[axis]) * factor
        if points[k + 13] == 0:
            z = points[k + 2]
            points[k + 13] = min(1, max(0, (z + 0.5) / 5.5)) ** 1.67


def whale() -> Mesh:
    mesh = Mesh()
    body(mesh)
    dorsal(mesh)
    for side in (-1, 1):
        head(mesh, side)
        freckles(mesh, side)
        fluke(mesh, side)
        pectoral(mesh, side)
    center_and_rig(mesh)
    return mesh


if __name__ == "__main__":
    target = Path(__file__).resolve().parents[1] / "assets" / "whale.mesh"
    target.parent.mkdir(exist_ok=True)
    with target.open("wb") as stream:
        whale().write(stream, 40_000)
