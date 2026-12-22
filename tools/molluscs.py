"""Soft arms, spiral shells and fluted mantles for the outer reefs."""

from math import cos, exp, pi, sin, sqrt, tau

from characters import GLINT, GOLD, PEARL, ROSE, Mesh, Paint, Vec, add, arch
from sea_shapes import (
    AMBER,
    BUBBLE,
    INK,
    IRIS_BLUE,
    MILK,
    SIDES,
    SUN,
    VIOLET,
    blade,
    coat,
    eyes,
    smile,
    spot,
    torso,
)

PLUM = Paint(0x8142B2, 0, glow=-2)
PINK = Paint(0xE967B1, 0, glow=-2)
MAUVE = Paint(0xC45799, 0, glow=-2)
LILAC = Paint(0xDF99EE)
PAPAYA = Paint(0xF99A3B)
BLOOD_ORANGE = Paint(0xBE4B26)
ROSE_GOLD = Paint(0xFFA975, 1)
LAVENDER = Paint(0xD4DBFF, 1)
PALE = Paint(0xFEE7B1)


def octopus(m: Mesh) -> None:
    m.bead((0, 0.199, 0), (0.476, 0.48, 0.477), MAUVE, 48)
    m.bead((0, 0.108, -0.063), (0.444, 0.336, 0.45), PINK, 37)
    eyes(m, 0.211, 0.157, -0.418, 0.121, front=0.789, iris=AMBER, blink=True)
    smile(m, (0, 0.054, -0.514), 0.085, 0.019)
    for s in SIDES:
        m.bead(
            (s * 0.301, 0.036, -0.372), (0.081, 0.036, 0.034), ROSE, 14, yaw=s * 0.62
        )
    for i in range(45):
        a = i * 2.399963
        t = 0.092 + i / 45 * 0.972
        pos = (0.47 * cos(a) * sin(t), 0.199 + 0.474 * cos(t), 0.47 * sin(a) * sin(t))
        spot(m, pos, 0.021 + 0.013 * cos(i * 2.34), LILAC if i % 4 else MILK)
    for i in range(8):
        a = (i + 0.5) * tau / 8

        def arm(t: float, a: float = a) -> Vec:
            twist = a + 0.328 * sin(4.63 * t)
            radius = 0.218 + 0.639 * t + 0.13 * sin(t * pi)
            bend = -0.073 - 0.454 * sin(pi * 0.873 * t) + 0.21 * cos(2 * a) * t * t
            return (radius * sin(twist), bend, radius * cos(twist))

        def thickness(t: float) -> float:
            return 0.139 * (1 - 0.918 * t**1.37)

        m.tube(
            arm,
            thickness,
            MAUVE if i % 2 else PINK,
            32,
            12,
            motion=lambda u, t: 2 + 0.91 * t * t,
        )
        for j in range(13):
            t = 0.227 + j * 0.059
            p = add(arm(t), (0, -thickness(t) * 0.67, -thickness(t) * 0.69))
            spot(m, p, 0.041 * (1 - 0.8 * t), MILK, weight=2 + 0.91 * t * t)
        end = arm(1)
        spot(m, end, 0.019, LILAC, weight=2.91)


def tentacles(m: Mesh, at: Vec, reach: float, spread: float, paint: Paint) -> None:
    for i in range(10):
        a = tau * i / 10
        long = i in (2, 7)
        length = reach if long else reach * (0.58 + 0.1 * (i % 3))

        def tentacle(t: float, a: float = a, length: float = length) -> Vec:
            w = 0.074 + spread * (0.43 + 0.63 * t)
            turn = a + 0.51 * sin(t * 4.44)
            return add(
                at, (w * cos(turn), w * sin(turn) + 0.071 * sin(5 * t), -length * t)
            )

        m.tube(
            tentacle,
            lambda t: 0.051 - 0.042 * t,
            paint,
            17,
            8,
            motion=lambda u, t: 2 + 0.884 * t * t,
        )
        if long:
            m.bead(tentacle(1), (0.047, 0.051, 0.097), PINK, 13, motion=2.884)
        for j in range(6):
            t = 0.26 + 0.104 * j
            spot(
                m,
                add(tentacle(t), (0, -0.021, 0)),
                0.019 * (1 - 0.74 * t),
                MILK,
                weight=2 + 0.884 * t * t,
            )


def squid(m: Mesh) -> None:
    torso(
        m,
        [
            (-0.29, 0.125, 0.133, 0),
            (-0.19, 0.236, 0.241, 0),
            (0.023, 0.203, 0.208, 0),
            (0.189, 0.229, 0.217, 0),
            (0.681, 0.154, 0.146, 0),
            (1.073, 0.022, 0.021, 0),
        ],
        MAUVE,
        belly=LILAC,
        stroke=0.26,
        texture=-2,
    )
    eyes(m, 0.182, 0.053, -0.219, 0.126, front=0.43)
    tentacles(m, (0, 0, -0.237), 1.01, 0.161, LILAC)
    for s in SIDES:
        blade(
            m,
            (0.13 * s, 0.021, 0.36),
            (0.01 * s, 0.02, 1.046),
            (0.482 * s, 0.052, 0.894),
            PINK,
            bow=(s * 0.056, 0.071, -0.001),
            start=3,
            motion=3.62,
            rays=True,
        )
        for j in range(13):
            z = 0.089 + j * 0.053
            spot(
                m,
                (s * (0.22 - 0.126 * z * z), 0.043 + 0.031 * cos(j), z),
                0.014,
                BUBBLE if j % 2 else MILK,
                weight=0.26 * z,
            )


def cuttlefish(m: Mesh) -> None:
    def stripes(x: float, y: float, z: float) -> Paint:
        if y < 0:
            return MILK
        return (
            ROSE_GOLD
            if cos(z * 32 + 0.014 * sin(y * 15) + 8 * abs(x)) > 0.05
            else BLOOD_ORANGE
        )

    m.bead((0, 0.009, 0.222), (0.448, 0.258, 0.685), PAPAYA, 60)
    coat(m, 0, stripes)
    m.bead((0, -0.015, -0.386), (0.347, 0.218, 0.314), ROSE_GOLD, 34)
    for side in SIDES:

        def fringe(u: float, v: float, s: int = side) -> Vec:
            a = 0.21 + u * 2.95
            wave = sin(a * 14.19)
            return (
                s * (0.414 + v * 0.204) * sin(a),
                -0.029 + v * 0.051 * wave,
                0.222 - (0.637 + 0.179 * v) * cos(a),
            )

        m.patch(fringe, 73, 9, SUN, motion=lambda u, v: 2 + 0.278 * v)
        m.tube(lambda t, fringe=fringe: fringe(t, 1), 0.018, PEARL, 92, 6, motion=2.278)
        for i in range(13):
            spot(m, fringe((i + 0.35) / 14, 0.975), 0.021, GLINT, weight=2.27)
    eyes(m, 0.234, 0.039, -0.557, 0.126, front=0.58, iris=IRIS_BLUE)
    tentacles(m, (0, -0.062, -0.602), 0.47, 0.128, PAPAYA)


def nautilus(m: Mesh) -> None:
    def shell(u: float, v: float) -> Vec:
        a = (v - 1) * tau * 1.617 + pi * 0.839
        body = 0.49 * exp((v - 1) * 2.36)
        w = 0.372 * exp((v - 1) * 2.66) * (1 + 0.018 * cos(183 * v))
        outer = body + w * cos(u * tau)
        return w * 1.21 * sin(u * tau), 0.151 + outer * sin(a), 0.111 + outer * cos(a)

    m.patch(shell, 38, 124, MILK, wrap=True)
    data = m.vertices
    for i in range(0, len(data), 16):
        u, v = data[i + 6], data[i + 7]
        phase = 98 * v + 1.85 * cos(tau * u)
        if sin(phase) > 0.038:
            data[i + 8], data[i + 9], data[i + 10] = BLOOD_ORANGE.rgb
    m.tube(lambda t: shell(t, 1), 0.029, GOLD, 52, 7)
    for s in SIDES:
        m.tube(lambda t, s=s: shell(0.25 if s == 1 else 0.75, t), 0.022, PAPAYA, 130, 6)
    m.bead((0, 0.047, -0.431), (0.33, 0.31, 0.324), PAPAYA, 32)
    eyes(m, 0.212, 0.049, -0.621, 0.107, front=0.59)
    for i in range(13):
        a = (i - 6) * 0.182
        p = (0.246 * sin(a), -0.036 - 0.167 * cos(a), -0.581)
        tip = (0.53 * sin(a), -0.496 + 0.134 * sin(i), -0.923 + 0.14 * cos(i))
        m.tube(
            arch(p, (p[0], -0.124, -0.991), tip),
            lambda t: 0.048 - 0.039 * t,
            PALE if i % 2 else PAPAYA,
            20,
            7,
            motion=lambda u, v: 2 + 0.66 * v * v,
        )


def sea_snail(m: Mesh) -> None:
    m.bead((0, -0.281, -0.039), (0.34, 0.176, 0.816), Paint(0x48C6B3, 0, glow=-2), 37)
    m.bead((0, -0.191, -0.561), (0.286, 0.251, 0.298), Paint(0x6CE6BF), 34)
    for side in SIDES:
        root = (side * 0.156, -0.087, -0.664)
        m.tube(
            arch(root, (side * 0.19, 0.01, -0.691), (side * 0.223, 0.114, -0.71)),
            lambda t: 0.064 - 0.023 * t,
            Paint(0x66D9B6),
            13,
            10,
        )
    eyes(m, 0.222, 0.142, -0.719, 0.105, front=0.85)
    smile(m, (0, -0.198, -0.864), 0.085, 0.027)

    def spiral(t: float) -> Vec:
        a = t * tau * 3.23
        width = 0.318 * (1 - 0.949 * t)
        return (width * sin(a), -0.123 + 0.91 * t, 0.189 + width * cos(a) + 0.21 * t)

    m.tube(spiral, lambda t: 0.281 * (1 - 0.93 * t), PLUM, 122, 22)
    for row in range(3):

        def stripe(t: float, row: int = row) -> Vec:
            a = t * tau * 3.23
            w = (0.595 - 0.021 * abs(row - 1)) * (1 - 0.938 * t)
            return (
                w * sin(a),
                -0.123 + 0.91 * t + 0.069 * (row - 1),
                0.189 + w * cos(a) + 0.21 * t,
            )

        m.tube(stripe, lambda t: 0.032 - 0.024 * t, GOLD if row == 1 else LILAC, 139, 7)
        if row == 1:
            for i in range(21):
                spot(m, stripe(0.067 + i * 0.041), 0.029, MILK)


def sea_bunny(m: Mesh) -> None:
    fuzz = Paint(0xFFF7DA, 0, glow=-2)
    m.bead((0, 0, 0), (0.401, 0.338, 0.715), fuzz, 46)
    m.bead((0, 0.036, -0.442), (0.369, 0.328, 0.318), fuzz, 38)
    for i in range(106):
        z = -0.283 + i * 0.009
        a = i * 2.39996
        width = sqrt(max(0.01, 1 - (z / 0.72) ** 2))
        if sin(a) < -0.3:
            continue
        p = (0.393 * width * cos(a), 0.334 * width * sin(a), z)
        spot(m, p, 0.016 + 0.022 * (i % 7 == 0), INK if i % 4 == 0 else MILK)
    for s in SIDES:
        for i in range(11):
            a = i / 10
            p = (s * (0.16 + 0.131 * a), 0.26 + 0.392 * a, -0.48 + 0.131 * a)
            w = 0.034 + 0.041 * sin(pi * a)
            m.bead(p, (w, 0.042, w), INK if i > 5 else LILAC, 13, tilt=-s * 0.39)
        for j in range(4):
            p = (0.14 * s, 0.117, 0.498)
            end = (s * (0.196 + 0.08 * cos(j)), 0.314 + 0.13 * sin(j), 0.731 - 0.04 * j)
            m.tube(
                arch(p, add(p, (0.046 * s, 0.11, 0.14)), end),
                lambda t: 0.049 - 0.029 * t,
                INK,
                17,
                8,
                motion=lambda u, v: 2 + 0.69 * v * v,
            )
        m.bead(
            (s * 0.211, -0.014, -0.694), (0.072, 0.037, 0.019), ROSE, 20, yaw=s * 0.63
        )
    eyes(m, 0.161, 0.114, -0.722, 0.084, front=0.86, iris=VIOLET)
    smile(m, (0, 0.008, -0.771), 0.07, 0.008)


def clam(m: Mesh) -> None:
    def valve(u: float, v: float, upper: bool) -> Vec:
        a = (u - 0.5) * 2.85
        r = (0.16 + 0.835 * v) * (1 + 0.026 * cos(58 * a))
        x = r * sin(a)
        z = 0.243 - r * cos(a)
        ribs = 0.064 * v * cos(37 * a)
        y = 0.069 - 0.356 * v * sin(v * pi * 0.77) + 0.164 * x * x + ribs
        if upper:
            y, z = 0.57 * v + 0.145 * cos(a) + ribs, 0.361 + 0.37 * r * cos(a)
        return x, y - 0.17, z

    for upper in (True, False):

        def shell(u: float, v: float, upper: bool = upper) -> Vec:
            return valve(u, v, upper)

        m.patch(shell, 108, 16, LAVENDER if upper else PLUM)
        m.tube(lambda t, shell=shell: shell(t, 1), 0.024, GOLD, 107, 6)
        for i in range(12):
            m.tube(
                lambda t, shell=shell, u=(i + 0.5) / 12: shell(u, t),
                0.014,
                PEARL,
                18,
                5,
            )

    def lip(u: float, v: float) -> Vec:
        a = (u - 0.5) * 2.93
        r = 0.739 + 0.174 * cos(v * tau)
        return (
            0.915 * sin(a) * r,
            -0.017 + 0.112 * sin(tau * v) + 0.12 * sin(21 * a),
            0.152 - 0.739 * r * cos(a),
        )

    m.patch(lip, 92, 13, Paint(0x168E9E, 1))
    for j in range(53):
        spot(m, lip((j + 0.5) / 53, 0.269), 0.027, BUBBLE if j % 3 else SUN)
    m.bead((0, 0.113, 0.015), 0.246, PEARL, 32)
    spot(m, (-0.078, 0.207, -0.187), 0.04, GLINT)
