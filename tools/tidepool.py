"""The inhabitants of the sand, fronds and dark water."""

from math import cos, exp, sin, sqrt, tau

from characters import GLINT, GOLD, ROSE, Mesh, Paint, Vec, add, arch, line
from sea_shapes import (
    BUBBLE,
    CORAL,
    LAGOON,
    SHIMMER,
    SIDES,
    SUN,
    barb,
    blade,
    eyes,
    feeler,
    smile,
    spot,
)

PEACH = Paint(0xFFA55A, 0, glow=-2)
SHELL = Paint(0xFFE7AF)
SALMON = Paint(0xFB5949, 0, glow=-2)
LEAF = Paint(0x83CC51, 0, glow=-1)
MOSS = Paint(0x117E64)
LIME = Paint(0xD6EC59)
VIOLET = Paint(0x5D37AD, 1)
LAVENDER = Paint(0xB8B8FF, 1)


def starfish(m: Mesh) -> None:
    m.bead((0, 0, 0), (0.38, 0.224, 0.38), SALMON, 35)
    for i in range(5):
        a = tau * i / 5
        d = (sin(a), 0, cos(a))
        across = (cos(a), 0, -sin(a))

        def section(u: float, v: float, d: Vec = d, across: Vec = across) -> Vec:
            w = 0.23 * (1 - 0.943 * v**1.25)
            reach = 0.141 + 0.815 * v
            x = w * cos(tau * u)
            height = w * 0.821 * sin(tau * u) + 0.094 * v**3
            return (d[0] * reach + across[0] * x, height, d[2] * reach + across[2] * x)

        m.patch(
            section, 24, 20, SALMON, wrap=True, motion=lambda u, v: 2 + 0.71 * v * v
        )
        for j in range(11):
            v = 0.17 + j * 0.073
            h = 0.033 * (1 - 0.62 * v)
            for u in (0.149, 0.25, 0.351):
                spot(
                    m,
                    section(u, v),
                    h,
                    PEACH if u != 0.25 else SHELL,
                    weight=2 + 0.71 * v * v,
                )
        for edge in (0.0, 0.5):
            m.tube(
                lambda t, edge=edge, section=section: section(edge, t),
                0.012,
                PEACH,
                25,
                6,
                motion=lambda u, v: 2 + 0.71 * v * v,
            )
    eyes(m, 0.135, 0.194, -0.062, 0.087, front=0.97, tilt=0.94)
    for s in SIDES:
        m.bead((s * 0.19, 0.173, -0.181), (0.058, 0.024, 0.041), ROSE, 17)
    m.tube(
        arch((-0.068, 0.188, -0.161), (0, 0.184, -0.264), (0.068, 0.188, -0.161)),
        0.013,
        Paint(0x7F3142),
        16,
        6,
    )


def urchin(m: Mesh) -> None:
    shell = Paint(0x321557, 0, glow=-2)
    m.bead((0, 0, 0), (0.52, 0.494, 0.52), shell, 38)
    for i in range(191):
        y = 2 * (i + 0.5) / 191 - 1
        radius = sqrt(1 - y * y)
        x, z = radius * cos(i * 2.399963), radius * sin(i * 2.399963)
        if z < -0.56 and -0.39 < y < 0.49 and abs(x) < 0.68:
            continue
        length = 0.814 + 0.153 * cos(i * 2.61)
        root = (x * 0.481, y * 0.459, z * 0.481)
        tip = (x * length, y * length * 0.93, z * length)
        pigment = VIOLET if i % 3 else Paint(0xA969CD)
        m.tube(
            line(root, tip),
            lambda t: 0.051 - 0.047 * t,
            pigment,
            6,
            6,
            motion=lambda u, v: 2 + 0.174 * v,
        )
        if i % 3 == 0:
            spot(m, tip, 0.019, BUBBLE, weight=2.174)
        if i % 2 == 0:
            spot(m, root, 0.061, Paint(0xBF69F1, 1))
    eyes(m, 0.203, 0.069, -0.463, 0.131, front=0.76)
    smile(m, (0, -0.074, -0.522), 0.095, 0.014)
    for s in SIDES:
        m.bead(
            (0.296 * s, -0.056, -0.424), (0.072, 0.037, 0.018), ROSE, 14, yaw=0.65 * s
        )


def seahorse(m: Mesh) -> None:
    amber = Paint(0xF5A52C, 0, glow=-1)
    m.bead((0, 0.445, -0.138), (0.213, 0.203, 0.286), amber, 36)
    m.bead((0, 0.039, 0.037), (0.177, 0.324, 0.198), PEACH, 36)
    m.bead((0, 0.019, -0.048), (0.153, 0.291, 0.148), SHELL, 32)
    for i in range(9):
        a = (i - 4) * 0.06
        w = 0.143 * sqrt(1 - (a / 0.309) ** 2)
        m.tube(
            arch((-w, a, -0.033), (0, a, -0.344 + 0.99 * a * a), (w, a, -0.033)),
            0.013,
            PEACH,
            15,
            6,
        )
    m.tube(
        arch((0, 0.047, 0.124), (0, 0.267, 0.315), (0, 0.436, -0.044)),
        0.125,
        amber,
        22,
        18,
    )
    m.tube(
        arch((0, 0.414, -0.259), (0, 0.428, -0.467), (0, 0.348, -0.53)),
        0.072,
        amber,
        19,
        15,
    )
    m.bead((0, 0.347, -0.538), (0.079, 0.071, 0.061), CORAL, 20)
    eyes(m, 0.159, 0.467, -0.261, 0.092, front=0.29, iris=LAGOON)

    def curl(t: float) -> Vec:
        # The root leaves the belly downwards before spiralling inwards.
        a = 0.55 - 8.86 * t
        r = 0.321 - 0.273 * t
        return 0, -0.405 + r * sin(a), 0.285 - r * cos(a)

    m.tube(
        curl,
        lambda t: 0.093 - 0.071 * t,
        amber,
        71,
        16,
        motion=lambda u, v: 2 + 0.51 * v,
    )
    for i in range(29):
        t = i / 29
        for s in SIDES:
            spot(
                m,
                add(curl(t), (s * (0.083 - 0.063 * t), 0, 0)),
                0.019 - 0.01 * t,
                SHELL,
                weight=2 + 0.51 * t,
            )
    for i in range(8):
        root = (0, 0.59 - 0.047 * i, -0.253 + 0.068 * i)
        tip = (0, 0.742 - 0.054 * i, -0.202 + 0.074 * i)
        barb(m, root, tip, 0.053, PEACH)
        spot(m, tip, 0.024, SUN)
    for s in SIDES:
        blade(
            m,
            (s * 0.117, 0.131, 0.137),
            (s * 0.117, -0.131, 0.109),
            (s * 0.179, 0.061, 0.469),
            CORAL,
            bow=(s * 0.067, 0.014, 0.002),
            rays=True,
            start=3,
            motion=3.79,
        )
        for i in range(6):
            spot(m, (s * 0.18, 0.12 - 0.048 * i, 0.051), 0.015, GOLD)


def sea_dragon(m: Mesh) -> None:
    def spine(t: float) -> Vec:
        return (0.096 * sin(t * 9), 0.217 * cos(8 * t) - 0.21 * t, -0.507 + 1.546 * t)

    m.tube(
        spine,
        lambda t: 0.047 + 0.121 * exp(-(((t - 0.369) / 0.24) ** 2)) - 0.024 * t,
        LEAF,
        57,
        20,
        motion=lambda u, v: 2 + 0.68 * v * v,
    )
    m.bead((0, 0.233, -0.568), (0.167, 0.178, 0.225), LEAF, 34)
    m.tube(
        arch((0, 0.195, -0.669), (0, 0.173, -0.86), (0, 0.083, -1.053)),
        0.057,
        MOSS,
        16,
        12,
    )
    m.bead((0, 0.075, -1.043), (0.073, 0.055, 0.064), LIME, 15)
    eyes(m, 0.127, 0.263, -0.669, 0.073, front=0.41)
    for i in range(21):
        t = 0.04 + i * 0.046
        p = spine(t)
        side = -1 if i % 2 else 1
        if i % 3:
            h = 0.252 + 0.113 * cos(i * 2.36)
            root = add(p, (0.078 * side, h * 0.47, 0.056))
            end = add(p, (side * 0.242, h + 0.071, 0.233))
        else:
            root = add(p, (0.074 * side, -0.088, 0.043))
            end = add(p, (side * 0.219, -0.32, 0.161))
        motion = 2 + 0.68 * t * t
        m.tube(line(p, root), 0.024, MOSS, 9, 6, motion=motion)
        blade(
            m,
            root,
            add(root, (0.021 * side, 0, 0.139)),
            end,
            LIME if i % 3 else LEAF,
            bow=(0.027 * side, 0.019, -0.067),
            start=motion,
            motion=2.91,
            rays=True,
        )
        spot(m, end, 0.019, SUN, weight=2.91)
    for side in SIDES:
        for i in range(15):
            t = 0.11 + 0.033 * i
            p = spine(t)
            width = 0.047 + 0.121 * exp(-(((t - 0.369) / 0.24) ** 2)) - 0.024 * t
            spot(m, add(p, (width * side, 0, 0)), 0.021, SHELL, weight=2 + 0.68 * t * t)


def comb_jelly(m: Mesh) -> None:
    indigo = Paint(0x435A9F, 1, glow=-2)
    m.bead((0, 0, 0), (0.397, 0.65, 0.397), indigo, 46)
    rainbow = (0xFFA5A4, 0xFFCE55, 0xCFFF81, 0x4FFFC0, 0x80F2FF, 0xAAAEFF, 0xFF8FDE)
    for i in range(8):
        a = tau * i / 8

        def meridian(t: float, a: float = a) -> Vec:
            b = (t - 0.5) * 2.97
            radius = 0.398 * cos(b)
            return radius * cos(a), 0.652 * sin(b), radius * sin(a)

        m.tube(meridian, 0.013, LAVENDER, 29, 6)
        for j in range(24):
            p = meridian((j + 0.5) / 24)
            hue = rainbow[(j // 2 + i) % len(rainbow)]
            size = 0.029 + 0.014 * cos(3.21 * (j / 24 - 0.5))
            m.bead(p, (size, 0.017, size), Paint(hue, 3, glow=1.93), 10, motion=SHIMMER)
    for s in SIDES:
        feeler(
            m,
            (0.196 * s, -0.459, 0),
            (0.46 * s, -0.784, -0.05),
            (0.152 * s, -0.899, 0.156),
            LAVENDER,
        )
        spot(m, (0.152 * s, -0.899, 0.156), 0.032, GLINT, weight=2.76)
    m.bead((0, 0.631, 0), (0.121, 0.057, 0.121), LAVENDER, 18)
