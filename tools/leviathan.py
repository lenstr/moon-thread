#!/usr/bin/env -S uv run --script
# /// script
# requires-python = ">=3.15"
# ///
"""Build the Moon Stag in local space, with the snout facing -Z.

The two long feelers stream beneath the mantle. A line of photophores along
the lateral line repeats the forked shape of the antlers. Signed weights
separate the flight of the mantle from the travelling wave along the tail.
"""

from math import cos, exp, pi, sin, sqrt, tau
from pathlib import Path
from random import Random

from characters import Mesh, Paint, Vec, add, arch, lerp

NIGHT = Paint(0x151C4A)
SIDE = Paint(0x19436C)
FIN = Paint(0x236080)
BELLY = Paint(0x4C7992)
HORN = Paint(0x527394)
CREST = Paint(0x72A0AE, 1)
INK = Paint(0x08112F, 5)
EYE = Paint(0x65FFE7, 3, glow=4.0)
STAR = Paint(0x70F4F9, 3, glow=3.8)
SPARK = Paint(0x81CEFF, 3, glow=2.8)


def ease(t: float) -> float:
    t = min(1.0, max(0.0, t))
    return t * t * (3 - 2 * t)


def spine(z: float) -> Vec:
    curl = ease((z + 2) / 12)
    return 0.92 * curl * sin(0.592 * z), 0.31 * sin(0.536 * z) - 0.04, z


def skin(angle: float, z: float) -> Vec:
    # Rounded muzzle, high forehead, a dip in the neck and taper to the tail.
    nose = sqrt(1.0001 - exp(-2.87 * (z + 9)))
    brow = exp(-(((z + 6.84) / 1.21) ** 2))
    shoulder = exp(-(((z + 2.55) / 2.02) ** 2))
    girth = 1.04 - 0.932 * ease((z + 2) / 14.44)
    width = nose * (girth + 0.412 * brow + 0.252 * shoulder)
    height = nose * (girth * 0.815 + 0.223 * brow + 0.211 * shoulder)
    height *= 0.659 + 0.341 * ease((z + 9) / 1.77)
    return add(spine(z), (width * sin(angle), height * cos(angle), 0))


def body(mesh: Mesh) -> None:
    first = len(mesh.vertices)
    mesh.patch(
        lambda u, v: skin(u * tau, -9 + 21.74 * v**1.43),
        48,
        114,
        NIGHT,
        wrap=True,
        flip=True,
    )
    for k in range(first, len(mesh.vertices), 16):
        angle = mesh.vertices[k + 6] * tau
        z = mesh.vertices[k + 2]
        stripe = 0.5 + 0.5 * sin(5.2 * z + 3 * sin(angle))
        depth = -cos(angle)
        color = lerp(NIGHT.rgb, SIDE.rgb, ease((depth + 0.90) * 1.12))
        color = lerp(color, BELLY.rgb, ease((depth - 0.16) * 1.39) * 0.82)
        for channel, value in enumerate(color):
            mesh.vertices[k + 8 + channel] = value * (0.937 + 0.063 * stripe)
    for i in range(-4, 5):

        def pleat(t: float, i=i) -> Vec:
            angle = pi + i * 0.175 * (1 - 0.806 * t**1.52)
            return skin(angle, -8.958 + t * (13.81 - 0.19 * i * i))

        mesh.tube(pleat, lambda t: 0.007 + 0.018 * sin(pi * t), SIDE, 44, 4)


def antlers(mesh: Mesh, side: int) -> None:
    """Each swept main beam carries three tines plus a split brow tine."""
    beam = arch(
        (side * 0.751, 0.598, -6.84),
        (side * 1.72, 2.18, -6.43),
        (side * 1.578, 2.44, -3.39),
    )

    def branch(path, base: float) -> None:
        mesh.tube(path, lambda t: base * (1.008 - t) ** 0.78, HORN, 18, 8)
        mesh.tube(
            lambda t: path(0.73 + t * 0.27),
            lambda t: base * (0.288 - 0.27 * t) ** 0.78,
            CREST,
            7,
        )
        mesh.bead(path(1), 0.042, SPARK, 6)

    branch(beam, 0.216)
    for t, tip, reach in (
        (0.17, (1.004, 2.357, -6.557), -0.37),
        (0.41, (1.984, 2.675, -5.275), 0.48),
        (0.68, (2.154, 2.616, -4.148), 0.42),
    ):
        start = beam(t)
        end = (side * tip[0], tip[1], tip[2])
        elbow = add(lerp(start, end, 0.52), (side * reach, 0.144, -0.233))
        tine = arch(start, elbow, end)
        branch(tine, 0.132 - t * 0.049)
        if t < 0.6:
            fork = tine(0.397)
            fork_tip = add(fork, (side * 0.31, 0.338, 0.612))
            branch(arch(fork, add(fork, (side * 0.352, 0.122, 0.277)), fork_tip), 0.062)

    for i in range(5):
        t = 0.13 + 0.135 * i
        mesh.bead(add(beam(t), (side * (0.17 - 0.127 * t), 0.003, 0)), 0.048, SPARK, 7)


def face(mesh: Mesh, side: int) -> None:
    def smile(t: float) -> Vec:
        angle = 1.815 + 0.115 * sin(pi * t) - 0.07 * t**3
        return skin(side * angle, -8.983 + 1.992 * t**1.69)

    mesh.tube(smile, lambda t: 0.009 + 0.032 * sin(pi * t), INK, 24, 7)
    eye = skin(side * 1.441, -7.364)
    mesh.bead(eye, (0.134, 0.273, 0.425), INK, 20, yaw=-side * 0.31)
    mesh.bead(
        add(eye, (side * 0.056, 0, -0.023)),
        (0.127, 0.191, 0.321),
        EYE,
        24,
        yaw=-side * 0.31,
    )
    mesh.bead(add(eye, (side * 0.163, 0.05, -0.083)), 0.063, STAR, 10)
    for angle in (0.197, 0.392, 0.587):

        def diadem(t: float, angle=angle) -> Vec:
            a = side * (0.012 + angle * sin(t * pi * 0.68))
            z = -8.288 + 1.382 * t - angle * 0.412
            return skin(a, z)

        mesh.tube(diadem, lambda t: 0.012 + 0.026 * sin(pi * t), FIN, 18, 6)
        mesh.bead(diadem(0.657), 0.049, SPARK, 6)
    brow = arch(
        add(eye, (-side * 0.212, 0.048, -0.509)),
        add(eye, (side * 0.102, 0.418, -0.128)),
        add(eye, (side * 0.043, 0.277, 0.718)),
    )
    mesh.tube(brow, lambda t: 0.013 + 0.067 * sin(pi * t), FIN, 19, 8)
    for i in range(3):
        mesh.bead(
            skin(side * (1.622 - i * 0.047), -6.987 + i * 0.173),
            0.056 - i * 0.009,
            STAR,
            7,
        )
    mesh.bead(
        skin(side * 0.724, -8.541), (0.084, 0.052, 0.146), INK, 10, tilt=-side * 0.66
    )


def feeler(mesh: Mesh, side: int) -> None:
    root = skin(side * 1.804, -8.418)

    def path(t: float) -> Vec:
        x = side * (2.913 * t + 1.408 * sin(1.074 * pi * t))
        y = -1.47 * (1 - (1 - t) ** 3) - 0.631 * sin(t * 2.636 * pi)
        z = 8.361 * t**1.69 - 0.344 * sin(2.23 * pi * t)
        return add(root, (x, y, z))

    mesh.tube(path, lambda t: 0.029 + 0.061 * (1 - t) ** 3, FIN, 52, 8)
    mesh.tube(
        lambda t: path(0.766 + 0.234 * t), lambda t: 0.031 + 0.020 * t * t, CREST, 15, 7
    )
    mesh.bead(path(1), 0.086, STAR, 10)
    for i in range(4):
        mesh.bead(path(0.879 + 0.031 * i), 0.045, SPARK, 6)


def mane(mesh: Mesh, side: int) -> None:
    # The long backward-facing fins at the jaw frame a luminous gill slit.
    for i in range(3):
        base = skin(side * (1.246 + i * 0.444), -6.475)
        tip = add(
            base, (side * (0.988 - 0.104 * i), 0.533 - 0.501 * i, 1.961 - 0.229 * i)
        )
        lead = arch(base, add(base, (side * 0.853, 0.355 - 0.322 * i, 0.386)), tip)
        trail = arch(
            add(base, (-side * 0.079, -0.236, -0.012)),
            add(base, (side * 0.267, -0.212 - i * 0.293, 0.766)),
            tip,
        )
        mesh.patch(
            lambda u, v, lead=lead, trail=trail: lerp(
                lead(v * 0.999), trail(v * 0.999), u
            ),
            4,
            16,
            SIDE if i % 2 else FIN,
        )
        mesh.tube(lead, lambda t: 0.059 * (1.01 - t) ** 0.64, FIN, 16)
        mesh.bead(lead(0.568), 0.054, STAR, 6)


def mantle(mesh: Mesh, side: int) -> None:
    def wing(u: float, v: float) -> Vec:
        # A long shallow leading edge and a double scallop on the trailing edge.
        angle = u * tau
        tip = v**1.83
        front = -4.972 + 2.75 * v + 3.46 * tip**2
        rear = (
            1.383 - 1.10 * sin(v * pi) + 0.318 * sin(5 * pi * v) * (1 - v) - 0.128 * v
        )
        chord = rear - front
        depth = (1 - cos(angle)) * 0.5
        x = side * (0.701 + 4.712 * v)
        y = -0.035 - 0.57 * sin(v * pi) + 1.396 * tip**2
        y += (0.322 - 0.178 * depth) * sin(angle) * (1.001 - v) ** 0.56
        y += (1 - v) * (0.173 * sin(depth * 2.87 * pi + v * 1.31) - 0.223 * depth)
        return x, y, front + depth * chord

    def fold(v: float) -> float:
        return -ease((v - 0.088) / 0.912)

    for start, color in ((0.0, SIDE), (0.5, FIN)):
        mesh.patch(
            lambda u, v, start=start: wing(start + u * 0.5, v),
            28,
            42,
            color,
            flip=side < 0,
            motion=lambda u, v: fold(v),
        )
    for u in (0, 0.5):
        mesh.tube(
            lambda t, u=u: wing(u, t),
            lambda t: 0.014 + 0.052 * (1 - t),
            FIN,
            46,
            6,
            motion=lambda u, v: fold(v),
        )

    for i in range(5):

        def rib(t: float, i=i) -> float:
            return 0.048 + i * 0.067 + (0.205 + i * 0.052) * t

        for sign in (-1, 1):
            mesh.tube(
                lambda t, sign=sign: wing(sign * (0.084 + t * 0.414), rib(t)),
                lambda t: 0.009 + 0.022 * sin(pi * t),
                NIGHT,
                23,
                4,
                motion=lambda u, v: fold(rib(v)),
            )
    for i in range(14):
        v = 0.243 + i * 0.053
        for sign in (-1, 1):
            u = 0.146 + 0.044 * sin(i * 0.74)
            mesh.bead(
                wing(sign * u, v),
                0.064 if i % 4 == 0 else 0.031,
                STAR if i % 4 == 0 else SPARK,
                6,
                motion=fold(v),
            )


def pelvic_fin(mesh: Mesh, side: int) -> None:
    root = skin(side * 2.166, 1.08)
    tip = add(root, (side * 1.632, -0.839, 4.228))
    start = arch(root, add(root, (side * 1.336, -0.956, 0.412)), tip)
    end = arch(skin(side * 2.265, 3.292), add(root, (side * 0.538, -0.219, 2.351)), tip)

    def fan(u: float, v: float) -> Vec:
        p = lerp(start(v * 0.999), end(v * 0.999), u)
        return add(p, (0, 0.174 * sin(pi * u) * (1 - v), 0))

    mesh.patch(fan, 8, 24, SIDE, flip=side > 0)
    mesh.tube(start, lambda t: 0.019 + 0.076 * (1 - t), FIN, 24, 7)
    for i in range(7):
        mesh.bead(fan(0.27, 0.177 + 0.119 * i), 0.055 - 0.004 * i, SPARK, 7)


def sails(mesh: Mesh) -> None:
    # A sequence of swept sail fins flows into the single crescent tail.
    for i in range(9):
        z = -4.764 + i * 1.752
        height = 0.438 + 0.855 * exp(-(((i - 2.14) / 2.34) ** 2))

        def spire(u: float, v: float, z=z, height=height) -> Vec:
            back = 1.668 * v**1.84 + 1.243 * v
            p = skin(0, z + back + 1.77 * u * (1.001 - v))
            lift = height * (v + 0.097 * sin(pi * v)) - 0.078 * (1 - v)
            return add(p, (0.139 * sin(pi * u) * sin(v * pi), lift, 0))

        mesh.patch(spire, 7, 14, FIN)
        mesh.tube(lambda t: spire(0, t), lambda t: 0.022 + 0.036 * (1 - t), SIDE, 16)
        for j in range(1, 4):
            mesh.tube(
                lambda t, j=j: spire(j / 4, t),
                lambda t: 0.006 + 0.014 * (1 - t),
                SIDE,
                13,
                4,
            )
        mesh.bead(spire(0, 0.897), 0.044, SPARK, 6)

    for sign in (-1, 1):

        def fin(u: float, v: float, sign=sign) -> Vec:
            front = 10.461 + 3.457 * v**1.51
            trailing = 12.86 + 1.14 * v**1.29 - 0.116 * sin(3 * pi * v) * sin(pi * v)
            z = front + (trailing - front) * u
            sweep = sign * (1.539 + 0.119 * sign) * v
            return add(spine(z), (0.24 * v * sin(pi * u), sweep, 0))

        mesh.patch(fin, 9, 22, FIN if sign > 0 else SIDE)
        mesh.tube(lambda t: fin(0, t), lambda t: 0.014 + 0.062 * (1 - t), SIDE, 22, 6)
        for i in range(6):
            mesh.bead(fin(0.713, 0.245 + 0.114 * i), 0.059 - i * 0.006, SPARK, 6)


def constellation(mesh: Mesh, side: int) -> None:
    rng = Random(170 + side)
    for i in range(51):
        t = i / 50
        z = -5.726 + 17.687 * t
        angle = 1.285 + 0.29 * sin(0.913 * z) + 0.109 * cos(z * 2.145)
        radius = (0.079 if i % 6 == 0 else 0.042) * (1.25 - 0.35 * t)
        mesh.bead(skin(side * angle, z), radius, STAR if i % 6 == 0 else SPARK, 7)
        if i % 6 in (0, 1, 5):
            for j in range(2):
                offset = 0.15 + 0.112 * j
                mesh.bead(
                    skin(side * (angle - offset), z + rng.uniform(-0.109, 0.117)),
                    radius * 0.51,
                    SPARK,
                    6,
                )


def leviathan() -> Mesh:
    mesh = Mesh()
    body(mesh)
    sails(mesh)
    for side in (-1, 1):
        face(mesh, side)
        antlers(mesh, side)
        feeler(mesh, side)
        mane(mesh, side)
        pelvic_fin(mesh, side)
        constellation(mesh, side)
    for k in range(0, len(mesh.vertices), 16):
        z = mesh.vertices[k + 2]
        mesh.vertices[k + 13] = max(0, min(1, (z + 3) / 17)) ** 1.62
    for side in (-1, 1):
        mantle(mesh, side)
    return mesh


if __name__ == "__main__":
    target = Path(__file__).resolve().parents[1] / "assets" / "leviathan.mesh"
    target.parent.mkdir(exist_ok=True)
    with target.open("wb") as stream:
        leviathan().write(stream, 75_000)
