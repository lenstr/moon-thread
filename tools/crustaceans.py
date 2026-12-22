"""Jointed legs and nippers. The eyes and claw tips follow the front of the shell."""

from math import cos, sin, sqrt, tau

from characters import GOLD, ROSE, Mesh, Paint, Vec, add, arch, lerp
from sea_shapes import (
    CORAL,
    MILK,
    SIDES,
    barb,
    eyes,
    feeler,
    smile,
    spot,
)

RED = Paint(0xDB3B42, 0, glow=-2)
SHELL = Paint(0xEF6140, 0, glow=-2)
BLUSH = Paint(0xFF9771)
SUNSET = Paint(0xFF9C24)
PLUM = Paint(0x954DA0)
PALE = Paint(0xFFE1C1)


def legs(
    m: Mesh,
    root_width: float,
    length: float,
    z: float,
    pitch: float,
    paint: Paint,
    *,
    count: int = 4,
    height: float = 0,
) -> None:
    for s in SIDES:
        for i in range(count):
            angle = (i - (count - 1) * 0.5) * 0.298
            root = (root_width * s, height, z + pitch * i)
            dx = length * cos(angle) * s
            dz = length * sin(angle)
            knee = add(root, (dx * 0.70, 0.132, dz * 0.59))
            ankle = add(root, (dx, -0.083, dz * 0.93))
            toe = add(root, (0.93 * dx, -0.286, dz))
            size = 0.054 if length > 0.35 else 0.032
            m.tube(
                arch(root, add(root, (dx * 0.39, -0.07, 0)), knee),
                lambda v, w=size: w * (1 - 0.18 * v),
                paint,
                9,
                7,
                motion=lambda u, v: 4 + 0.27 * v,
            )
            spot(m, knee, size * 1.1, SUNSET, weight=4.27)
            m.tube(
                arch(knee, ankle, toe),
                lambda v, w=size: w * (1 - 0.91 * v * v),
                paint,
                14,
                7,
                motion=lambda u, v: 4.27 + 0.66 * v,
            )
            spot(m, lerp(knee, ankle, 0.5), size * 0.86, PALE, weight=4.49)


def pincers(
    m: Mesh, arm: float, base: Vec, paint: Paint, *, uneven: bool = False
) -> None:
    for s in SIDES:
        w = arm * (0.79 if uneven and s == 1 else 1)
        p = (s * base[0], base[1], base[2])
        elbow = add(p, (0.41 * s * w, 0.136 * w, -0.069 * w))
        palm = add(p, (s * 0.447 * w, 0.386 * w, -0.371 * w))
        m.tube(arch(p, elbow, palm), 0.084 * w, paint, 17, 11)
        m.bead(palm, (w * 0.20, w * 0.187, w * 0.17), paint, 24)
        for side in SIDES:
            root = add(palm, (0.077 * side * w, 0.03 * w, -0.023 * w))
            bend = add(palm, (side * 0.239 * w, 0.253 * w, -0.116 * w))
            tip = add(palm, (side * 0.049 * w, 0.403 * w, -0.061 * w))
            path = arch(root, bend, tip)
            m.tube(path, lambda v, w=w: 0.117 * w * (1 - 0.891 * v**1.5), paint, 16, 10)
            m.tube(
                lambda t, path=path: path(0.76 + 0.24 * t),
                lambda t, w=w: w * (0.054 - 0.041 * t),
                PALE,
                8,
                7,
            )
            for i in range(3):
                pos = add(path(0.38 + i * 0.123), (-0.068 * side * w, 0, 0))
                spot(m, pos, 0.021 * w, MILK)
        for i in range(3):
            spot(
                m,
                add(palm, ((i - 1) * 0.048 * w, -0.032 * w, -0.162 * w)),
                0.017 * w,
                BLUSH,
            )


def crab(m: Mesh) -> None:
    m.bead((0, 0, 0.031), (0.629, 0.327, 0.441), SHELL, 48)
    m.bead((0, -0.099, -0.064), (0.496, 0.234, 0.411), BLUSH, 32)
    for i in range(48):
        a = tau * i / 48
        pos = (0.609 * cos(a), 0.045, 0.423 * sin(a) + 0.031)
        spot(m, pos, 0.023, SUNSET if i % 4 else PALE)
    for s in SIDES:
        p = (s * 0.208, 0.341, -0.235)
        m.tube(
            arch((s * 0.18, 0.13, -0.19), (s * 0.232, 0.277, -0.174), p),
            0.083,
            RED,
            13,
            9,
        )
        m.bead(p, 0.132, RED, 20)
        m.bead((s * 0.286, -0.007, -0.388), (0.094, 0.049, 0.043), ROSE, 19)
        for j in range(4):
            spot(
                m,
                (s * (0.226 + j * 0.037), 0.017 * sin(j * 2.7), -0.424 + j * 0.013),
                0.011,
                MILK,
            )
    eyes(m, 0.208, 0.354, -0.306, 0.118, front=0.97)
    smile(m, (0, -0.018, -0.467), 0.121, 0.021)
    legs(m, 0.423, 0.542, -0.171, 0.131, RED, height=-0.126)
    pincers(m, 0.98, (0.428, -0.008, -0.151), RED)


def segments(
    m: Mesh, length: float, width: float, curve: float, a: Paint, b: Paint
) -> Vec:
    last = (0.0, 0.0, 0.0)
    for i in range(8):
        t = i / 7
        size = width * (1 - 0.619 * t)
        p = (0.0, curve * (0.45 - (t - 0.36) ** 2 * 2.5), -0.317 + length * t)
        m.bead(
            p,
            (size, 0.916 * size, length * 0.139),
            a if i % 2 == 0 else b,
            24,
            tilt=0.03 * sin(i),
            motion=0.75 * t * t,
        )
        for s in SIDES:
            spot(
                m,
                add(p, (s * size * 0.914, size * 0.361, 0)),
                size * 0.113,
                PALE,
                weight=0.75 * t * t,
            )
        last = p
    for s in (-1, 0, 1):
        m.bead(
            add(last, (s * 0.127, -0.021, 0.096)),
            (0.094, 0.036, 0.204),
            b,
            22,
            yaw=-s * 0.489,
            motion=0.81,
        )
    return last


def shrimp(m: Mesh) -> None:
    segments(m, 1.08, 0.208, 0.584, BLUSH, PALE)
    m.bead((0, 0.109, -0.39), (0.243, 0.256, 0.328), Paint(0xFF8377, 0, glow=-2), 34)
    for j in range(5):
        barb(
            m,
            (0, 0.307, -0.368 - 0.061 * j),
            (0, 0.421 - 0.027 * j, -0.527 - 0.061 * j),
            0.051,
            ROSE,
        )
    for s in SIDES:
        p = (s * 0.141, 0.219, -0.618)
        m.bead(p, 0.092, CORAL, 15)
        feeler(
            m,
            (s * 0.066, 0.211, -0.647),
            (s * 0.197, 1.112, -0.84),
            (s * 0.291, 0.448, 0.231),
            ROSE,
            0.025,
        )
        feeler(
            m,
            (s * 0.082, 0.118, -0.692),
            (s * 0.178, 0.16, -1.093),
            (s * 0.305, 0.005, -1.184),
            PALE,
            0.019,
        )
        for j in range(5):
            root = (s * 0.066, 0.033, -0.157 + j * 0.148)
            m.tube(
                arch(
                    root,
                    add(root, (s * 0.088, -0.21, 0.04)),
                    add(root, (s * 0.173, -0.27, 0.20)),
                ),
                lambda t: 0.026 - 0.02 * t,
                ROSE,
                10,
                6,
                motion=lambda u, v: 4 + 0.85 * v,
            )
    eyes(m, 0.155, 0.235, -0.656, 0.094, front=0.72)
    smile(m, (0, 0.081, -0.721), 0.069, 0.018)
    legs(m, 0.084, 0.269, -0.506, 0.09, BLUSH, count=3, height=0.041)


def lobster(m: Mesh) -> None:
    wine = Paint(0x992848, 0, glow=-2)
    segments(m, 1.19, 0.212, 0.074, wine, SHELL)
    m.bead((0, 0.028, -0.269), (0.291, 0.252, 0.403), RED, 40)
    for i in range(28):
        t = i / 28
        p = (0.252 * cos(t * tau), 0.026 + 0.23 * sin(t * tau), -0.343)
        spot(m, p, 0.022, PALE)
    for s in SIDES:
        for k in range(5):
            root = (s * 0.173, 0.18, -0.449 + 0.102 * k)
            barb(m, root, add(root, (s * 0.062, 0.119, -0.048)), 0.047, SUNSET)
        path = arch(
            (s * 0.143, 0.12, -0.567),
            (s * 0.609, 0.621, -1.034),
            (s * 0.789, 0.19, -1.859),
        )
        m.tube(
            path,
            lambda t: 0.042 - 0.036 * t,
            RED,
            48,
            8,
            motion=lambda u, v: 2 + 0.52 * v * v,
        )
        for j in range(12):
            t = 0.043 + j * 0.073
            spot(m, path(t), 0.047 - 0.038 * t, SUNSET, weight=2 + 0.52 * t * t)
        feeler(
            m,
            (s * 0.045, 0.091, -0.61),
            (s * 0.03, 0.201, -0.961),
            (s * 0.134, 0.064, -1.14),
            PALE,
        )
    legs(m, 0.154, 0.469, -0.379, 0.162, RED, count=5)
    eyes(m, 0.164, 0.093, -0.598, 0.093, front=0.678)
    smile(m, (0, -0.029, -0.662), 0.072, 0.013)


def hermit(m: Mesh) -> None:
    p = (0, 0.171, 0.194)
    m.bead(p, (0.536, 0.502, 0.59), Paint(0x8B70CF, 1), 44)
    for s in SIDES:

        def spiral(t: float, side: int = s) -> Vec:
            radius = 0.438 * (1 - 0.913 * t)
            a = t * tau * 2.12
            out = 0.47 * sqrt(max(0.021, 1 - (radius / 0.506) ** 2))
            return add(p, (side * (out + 0.059), radius * sin(a), radius * cos(a)))

        m.tube(spiral, lambda t: 0.071 - 0.044 * t, PALE, 76, 8)
        m.tube(
            lambda t, spiral=spiral, s=s: add(spiral(t), (0.039 * s, 0.029, 0)),
            0.017,
            GOLD,
            84,
            6,
        )
        m.bead((s * 0.147, 0.134, -0.578), (0.074, 0.141, 0.064), SUNSET, 16)
    m.bead((0, -0.056, -0.436), (0.34, 0.211, 0.241), CORAL, 32)
    eyes(m, 0.149, 0.209, -0.61, 0.093, front=0.974)
    smile(m, (0, -0.024, -0.682), 0.078, 0.014)
    legs(m, 0.211, 0.361, -0.349, 0.133, RED, count=3, height=-0.077)
    pincers(m, 0.69, (0.187, -0.126, -0.339), CORAL, uneven=True)
