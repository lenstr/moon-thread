"""Reef fish with individual markings, silhouettes, gills and fin rays."""

from math import cos, pi, sin, sqrt, tau

from characters import GLINT, GOLD, ROSE, Mesh, Paint, Vec, add, arch
from sea_shapes import (
    AMBER,
    AQUA,
    BUBBLE,
    CORAL,
    INK,
    IRIS_BLUE,
    MILK,
    NAVY,
    SIDES,
    SUN,
    TURQUOISE,
    VIOLET,
    barb,
    blade,
    coat,
    eyes,
    feeler,
    smile,
    smooth,
    spot,
    tail,
    torso,
)

ORANGE = Paint(0xFA681D)
PEACH = Paint(0xFFBB82)
OCEAN = Paint(0x1674D2)
REEF = Paint(0x16AA88)
AZURE = Paint(0x439BFC)
LEMON = Paint(0xFFE243)
SILVER = Paint(0xD5F9FF, 1)
RUBY = Paint(0xA72A41)
JADE = Paint(0x3CE8C6)
LILAC = Paint(0xAD73EC)


def cheek(
    m: Mesh,
    w: float,
    y: float,
    z: float,
    radius: float,
    *,
    blush: Paint = PEACH,
    iris: Paint = TURQUOISE,
) -> None:
    eyes(m, w, y, z, radius, front=0.32, iris=iris)
    for s in SIDES:
        m.bead((s * (w + 0.025), y - radius, z + 0.08), (0.03, 0.036, 0.076), blush, 14)
        for i in range(3):
            spot(
                m,
                (
                    s * (w + 0.057),
                    y - radius + 0.015 * sin(i * 3),
                    z + 0.04 + 0.034 * i,
                ),
                0.0095,
                MILK,
            )


def silk_fins(m: Mesh, width: float, color: Paint, *, height: float = 0.49) -> None:
    for s in SIDES:
        blade(
            m,
            (s * width, 0.054, -0.24),
            (s * width, -0.16, -0.19),
            (s * (width + 0.27), -0.22, 0.23),
            color,
            bow=(s * 0.025, -0.079, 0.042),
            start=3,
            motion=3.67,
            rays=True,
        )
        for i in range(3):
            pt = (s * (width + 0.01), 0.132 + 0.026 * i, 0.014 + 0.064 * i)
            spot(m, pt, 0.013 + 0.006 * i, SILVER)
    for s in SIDES:
        blade(
            m,
            (0, s * height * 0.51, -0.22),
            (0, s * 0.105, 0.61),
            (0, s * height * 1.14, 0.28),
            color,
            bow=(0.014, s * 0.067, 0.04),
            rays=True,
        )


def gills(m: Mesh, w: float, y: float, z: float, color: Paint = GOLD) -> None:
    for side in SIDES:
        m.tube(
            arch(
                (w * 0.70 * side, y + 0.246, z - 0.05),
                (w * 1.29 * side, y, z + 0.10),
                (w * 0.77 * side, y - 0.232, z - 0.04),
            ),
            0.01,
            color,
            16,
            5,
        )


def clownfish(m: Mesh) -> None:
    def pattern(x: float, y: float, z: float) -> Paint:
        band = min(
            abs(z + 0.351 + 0.28 * y),
            abs(z - 0.133 + 0.054 * cos(11 * y)),
            abs(z - 0.666),
        )
        if band < 0.074:
            return MILK
        return INK if band < 0.116 else ORANGE

    torso(
        m,
        [
            (-0.86, 0.014, 0.032, -0.045),
            (-0.78, 0.208, 0.18, -0.008),
            (-0.55, 0.291, 0.302, 0.015),
            (-0.21, 0.337, 0.363, 0.022),
            (0.19, 0.284, 0.322, 0.03),
            (0.51, 0.164, 0.215, 0.013),
            (0.78, 0.068, 0.123, 0),
            (0.87, 0.014, 0.049, 0),
        ],
        ORANGE,
        marks=pattern,
        steps=10,
    )
    cheek(m, 0.246, 0.052, -0.589, 0.116)
    smile(m, (0, -0.071, -0.857), 0.107, 0.018)
    silk_fins(m, 0.287, ORANGE, height=0.418)
    tail(m, 0.74, 0.336, 0.383, ORANGE, fork=-0.22)
    for sign in SIDES:

        def crest(u: float, v: float, side: int = sign) -> Vec:
            arc = sin(pi * u) ** 0.68
            height = 0.179 + (0.128 + arc * 0.226) * v
            return (0.019 * sin(u * 4.3) * v, side * height, -0.468 + 0.967 * u)

        m.patch(crest, 32, 8, ORANGE)
        m.tube(lambda t, crest=crest: crest(t, 1), 0.018, INK, 32, 7)
        for i in range(10):
            m.tube(
                lambda t, u=(i + 1) / 11, crest=crest: crest(u, 0.97 * t),
                0.006,
                PEACH,
                9,
                4,
            )


def butterfly(m: Mesh) -> None:
    def stripes(x: float, y: float, z: float) -> Paint:
        if abs(z + 0.47 + 0.088 * y) < 0.092 or abs(z - 0.282 - 0.30 * y) < 0.09:
            return NAVY
        if z > 0.53 or y > 0.39 or y < -0.397:
            return SUN
        return MILK

    torso(
        m,
        [
            (-0.91, 0.013, 0.024, -0.075),
            (-0.79, 0.086, 0.117, -0.026),
            (-0.59, 0.182, 0.332, 0.019),
            (-0.218, 0.256, 0.502, 0.006),
            (0.139, 0.264, 0.51, 0),
            (0.46, 0.19, 0.33, 0.017),
            (0.66, 0.105, 0.172, 0.003),
            (0.804, 0.014, 0.066, 0),
        ],
        MILK,
        marks=stripes,
        steps=10,
    )
    tail(m, 0.696, 0.317, 0.37, SUN, fork=0.025)
    silk_fins(m, 0.244, SUN, height=0.57)
    cheek(m, 0.172, 0.078, -0.541, 0.119)
    m.bead((0, -0.068, -0.899), (0.081, 0.036, 0.057), CORAL, 15)
    for s in SIDES:
        m.bead((s * 0.199, 0.190, 0.338), (0.042, 0.108, 0.107), MILK, 18)
        m.bead((s * 0.221, 0.190, 0.338), (0.033, 0.077, 0.077), NAVY, 18)
        for i in range(5):
            spot(
                m, (s * 0.266, 0.111 + 0.016 * sin(i), -0.178 + i * 0.057), 0.013, GOLD
            )


def tang(m: Mesh) -> None:
    def coat_color(x: float, y: float, z: float) -> Paint:
        if z > 0.37 and abs(y) < 0.17:
            return LEMON
        if (
            y > 0.259 - 0.19 * z
            or abs(y - 0.13 + 0.20 * sin(5.2 * z)) < 0.064
            and z > -0.27
        ):
            return NAVY
        return OCEAN

    torso(
        m,
        [
            (-0.9, 0.005, 0.033, 0),
            (-0.779, 0.157, 0.211, 0),
            (-0.53, 0.237, 0.345, 0.034),
            (-0.185, 0.27, 0.39, 0.042),
            (0.21, 0.225, 0.353, 0.015),
            (0.567, 0.116, 0.173, 0),
            (0.77, 0.03, 0.069, 0),
        ],
        OCEAN,
        marks=coat_color,
    )
    tail(m, 0.638, 0.332, 0.392, LEMON, fork=0.18)
    cheek(m, 0.188, 0.105, -0.636, 0.124, blush=AQUA, iris=AMBER)
    silk_fins(m, 0.234, AZURE, height=0.426)
    smile(m, (0, -0.051, -0.894), 0.075, 0.024)
    for s in SIDES:
        blade(
            m,
            (s * 0.293, 0.018, -0.217),
            (s * 0.259, -0.105, -0.151),
            (s * 0.489, -0.186, 0.163),
            LEMON,
            bow=(0, -0.023, 0.022),
            motion=3.67,
            start=3,
        )
        m.bead((s * 0.102, 0.019, 0.607), (0.025, 0.037, 0.103), MILK, 14, motion=0.72)


def angel(m: Mesh) -> None:
    body = torso(
        m,
        [
            (-0.78, 0.015, 0.037, -0.06),
            (-0.67, 0.126, 0.184, -0.018),
            (-0.447, 0.214, 0.366, 0.022),
            (-0.091, 0.267, 0.488, 0.018),
            (0.25, 0.195, 0.369, 0.018),
            (0.52, 0.109, 0.149, 0),
            (0.664, 0.037, 0.076, 0),
        ],
        Paint(0x574DBE),
        belly=Paint(0x3676CC),
    )
    for s in SIDES:
        blade(
            m,
            (0, s * 0.325, -0.234),
            (0, s * 0.153, 0.454),
            (0, s * 0.926, 0.668),
            OCEAN,
            bow=(0, s * 0.139, -0.047),
            rays=True,
        )
        m.tube(
            arch((0, s * 0.376, -0.227), (0, s * 0.844, 0.199), (0, s * 0.939, 0.67)),
            0.019,
            SUN,
            23,
            6,
        )
        for i in range(3):

            def stripe(t: float, i: int = i, s: int = s) -> Vec:
                # The gold seams follow the actual curved sides of the fish.
                u = (t - 0.5) * 0.418
                v = 0.349 + 0.108 * i + 0.073 * sin(pi * t)
                x, y, z = body(u, v)
                return s * x, y, z

            m.tube(
                stripe,
                lambda t: 0.008 + 0.009 * sin(pi * t),
                LEMON if i == 1 else GOLD,
                26,
                7,
                motion=lambda u, v, stripe=stripe: smooth((stripe(v)[2] - 0.06) / 0.84),
            )
        feeler(
            m,
            (0.066 * s, -0.297, -0.149),
            (0.118 * s, -0.761, 0.273),
            (0.074 * s, -0.699, 0.814),
            SUN,
        )
    tail(m, 0.583, 0.235, 0.358, LEMON, fork=0.08)
    cheek(m, 0.157, 0.059, -0.544, 0.105, blush=ROSE, iris=VIOLET)
    m.bead((0, -0.074, -0.777), (0.061, 0.039, 0.037), PEACH, 12)


def boxfish(m: Mesh) -> None:
    lemon = Paint(0xFFD742)

    def signed_root(n: float) -> float:
        return (1 if n >= 0 else -1) * sqrt(abs(n))

    def hull(u: float, v: float) -> Vec:
        a, b = u * tau, (v - 0.5) * 3.1399
        r = sqrt(cos(b))
        return (
            0.426 * r * signed_root(cos(a)),
            0.382 * r * signed_root(sin(a)),
            0.654 * signed_root(sin(b)),
        )

    m.patch(hull, 48, 38, Paint(0xFFDA32, 0, glow=-1), wrap=True)
    for i in range(16):
        for j in range(1, 8):
            pos = hull((i + 0.5 * (j % 2)) / 16, 0.072 + j * 0.107)
            if pos[2] > -0.50:
                spot(m, pos, 0.034 + 0.010 * sin(i * 1.23 + j), NAVY)
    eyes(m, 0.324, 0.183, -0.535, 0.125, iris=IRIS_BLUE)
    m.bead((0, -0.116, -0.643), (0.149, 0.091, 0.087), ORANGE, 22)
    smile(m, (0, -0.108, -0.731), 0.079, 0.017)
    for s in SIDES:
        blade(
            m,
            (s * 0.415, -0.05, -0.21),
            (s * 0.391, -0.23, -0.074),
            (s * 0.652, -0.188, 0.25),
            lemon,
            bow=(s * 0.045, -0.066, 0.037),
            start=3,
            motion=3.63,
            rays=True,
        )
        blade(
            m,
            (0, s * 0.37, 0.21),
            (0, s * 0.21, 0.588),
            (0, s * 0.58, 0.573),
            lemon,
            rays=True,
        )
    m.bead((0, 0, 0.687), (0.141, 0.143, 0.29), lemon, 18, motion=0.67)
    tail(m, 0.817, 0.224, 0.32, lemon, fork=-0.16)


def puffer(m: Mesh) -> None:
    upper = Paint(0xFFAB34, 0, glow=-2)
    m.bead((0, 0, 0), (0.67, 0.675, 0.724), upper, 44)
    coat(m, 0, lambda x, y, z: MILK if y < -0.18 else upper)
    for i in range(112):
        y = 2 * (i + 0.5) / 112 - 1
        r = sqrt(1 - y * y)
        x, z = r * cos(i * 2.39996), r * sin(i * 2.39996)
        if z < -0.58 and abs(y) < 0.49:
            continue
        p = (x * 0.661, y * 0.67, z * 0.716)
        tip = (x * 0.819, y * 0.837, z * 0.911)
        barb(m, p, tip, 0.05, MILK if y > 0.12 else PEACH)
        if i % 3 == 0:
            spot(m, p, 0.059, Paint(0xBD581F))
    eyes(m, 0.367, 0.145, -0.554, 0.174, front=0.64)
    for s in SIDES:
        m.bead(
            (s * 0.475, -0.084, -0.510), (0.11, 0.057, 0.055), CORAL, 16, yaw=s * 0.62
        )
        blade(
            m,
            (s * 0.63, 0.17, -0.053),
            (s * 0.63, -0.18, 0.06),
            (s * 0.81, -0.14, 0.39),
            ORANGE,
            bow=(s * 0.051, 0.015, 0.03),
            start=3,
            motion=3.65,
            rays=True,
        )
    smile(m, (0, -0.063, -0.725), 0.106, 0.013)
    tail(m, 0.63, 0.24, 0.35, SUN, fork=-0.16)


def lionfish(m: Mesh) -> None:
    def stripes(x: float, y: float, z: float) -> Paint:
        return MILK if cos(26 * z + 3.1 * y) > 0.27 else RUBY

    torso(
        m,
        [
            (-0.87, 0.033, 0.061, -0.12),
            (-0.69, 0.251, 0.225, -0.033),
            (-0.44, 0.266, 0.263, 0.018),
            (-0.091, 0.264, 0.292, 0.039),
            (0.38, 0.132, 0.179, 0),
            (0.71, 0.038, 0.071, 0),
        ],
        RUBY,
        marks=stripes,
        steps=14,
    )
    tail(m, 0.573, 0.23, 0.365, PEACH, fork=-0.17)
    for j in range(12):
        z = -0.6 + j * 0.097
        p = (0, 0.212 + 0.04 * sin(j * 0.36), z)
        end = (0, 0.46 + 0.43 * sin(0.27 * (j + 1)), z + 0.079 + j * 0.012)
        barb(m, p, end, 0.04, CORAL)
        spot(m, end, 0.019, MILK)
    for s in SIDES:
        for i in range(10):
            angle = 0.3 + i * 0.255
            p = (s * 0.196, 0.08 - i * 0.026, -0.274)
            tip = (
                s * (0.426 + 0.358 * sin(angle)),
                0.52 * cos(angle) - 0.104,
                0.057 + 0.458 * sin(angle),
            )
            curve = arch(p, (s * 0.684, 0.51 * cos(angle), 0.071), tip)
            m.tube(
                curve,
                lambda t: 0.051 * (1 - 0.77 * t),
                RUBY,
                12,
                7,
                motion=lambda u, v: 3 + 0.59 * v,
            )
            for k in range(4):
                t = 0.23 + k * 0.218
                spot(m, curve(t), 0.056 * (1 - 0.72 * t), MILK, weight=3 + 0.59 * t)
        feeler(
            m,
            (s * 0.174, 0.171, -0.563),
            (s * 0.254, 0.509, -0.739),
            (s * 0.173, 0.48, -0.567),
            CORAL,
        )
    cheek(m, 0.231, 0.044, -0.593, 0.124)
    m.bead((0, -0.147, -0.812), (0.135, 0.046, 0.09), PEACH, 20)


def wrasse(m: Mesh) -> None:
    green = Paint(0x19B489)

    def pattern(x: float, y: float, z: float) -> Paint:
        if z < -0.359:
            return JADE if sin(44 * y + 6 * cos(9 * z)) > 0.625 else REEF
        if y > 0.193:
            return AQUA
        return green if sin(z * 24 + x * 3) < 0.66 else JADE

    torso(
        m,
        [
            (-0.91, 0.046, 0.069, -0.11),
            (-0.743, 0.239, 0.23, -0.023),
            (-0.602, 0.282, 0.388, 0.092),
            (-0.376, 0.301, 0.44, 0.121),
            (-0.04, 0.283, 0.38, 0.081),
            (0.424, 0.19, 0.244, 0.029),
            (0.69, 0.093, 0.132, 0),
            (0.806, 0.032, 0.069, 0),
        ],
        green,
        marks=pattern,
        steps=10,
    )
    tail(m, 0.69, 0.274, 0.32, JADE, fork=0.031)
    cheek(m, 0.24, 0.121, -0.576, 0.098)
    for s in SIDES:
        m.bead(
            (0, -0.103 + s * 0.043, -0.871),
            (0.16, 0.049, 0.097),
            PEACH if s == 1 else CORAL,
            18,
        )
        blade(
            m,
            (s * 0.265, 0.051, -0.212),
            (s * 0.269, -0.095, -0.17),
            (s * 0.417, -0.19, 0.33),
            JADE,
            bow=(0.03 * s, -0.046, 0.044),
            start=3,
            motion=3.5,
            rays=True,
        )
    gills(m, 0.30, 0.015, -0.276)
    for j in range(12):
        z = -0.27 + j * 0.077
        p = (0, 0.36 - 0.16 * j / 11, z)
        tip = (0, 0.61 - 0.34 * j / 11, z + 0.19)
        blade(m, p, add(p, (0, -0.138, 0.102)), tip, AZURE, bow=(0, 0.064, 0))


def angler(m: Mesh) -> None:
    night = Paint(0x5D46A4, 0, glow=-2)
    m.bead((0, 0.037, -0.103), (0.47, 0.476, 0.596), night, 44)
    m.bead((0, -0.177, -0.178), (0.431, 0.273, 0.54), Paint(0xA47CD5), 32)
    eyes(m, 0.316, 0.122, -0.503, 0.149, front=0.54)
    smile(m, (0, -0.104, -0.713), 0.25, 0.076)
    for s in SIDES:
        blade(
            m,
            (s * 0.39, 0.112, 0),
            (s * 0.403, -0.154, 0.013),
            (s * 0.578, -0.164, 0.42),
            LILAC,
            bow=(s * 0.065, -0.047, 0.027),
            start=3,
            motion=3.72,
            rays=True,
        )
        for i in range(8):
            a = i / 7 * 1.36
            spot(
                m,
                (
                    s * 0.469 * cos(a),
                    0.056 + 0.047 * sin(2 * a),
                    -0.103 + 0.592 * sin(a),
                ),
                0.023,
                BUBBLE,
            )
    stem = arch((0, 0.38, -0.228), (0, 1.26, -0.59), (0, 0.57, -0.992))
    m.tube(stem, 0.027, night, 29, 8)
    m.tube(lambda t: stem(0.86 + 0.14 * t), 0.032, GOLD, 12, 7)
    m.bead(stem(1), (0.146, 0.159, 0.146), Paint(0xFFCE38, 3, glow=3.5), 24)
    m.bead((0, 0.644, -1.092), 0.049, GLINT, 11)
    tail(m, 0.344, 0.263, 0.462, LILAC, fork=0.06)


def hatchetfish(m: Mesh) -> None:
    body = torso(
        m,
        [
            (-0.85, 0.022, 0.021, 0.19),
            (-0.706, 0.156, 0.316, -0.057),
            (-0.518, 0.221, 0.442, -0.162),
            (-0.194, 0.197, 0.482, -0.162),
            (0.112, 0.13, 0.326, -0.042),
            (0.374, 0.094, 0.108, 0.073),
            (0.566, 0.069, 0.066, 0.031),
            (0.76, 0.029, 0.048, 0),
        ],
        SILVER,
        belly=AZURE,
    )
    cheek(m, 0.143, 0.153, -0.61, 0.143, blush=LILAC)
    for s in SIDES:
        for i in range(12):
            x, y, z = body(-0.135 - 0.015 * sin(pi * i / 11), 0.202 + i * 0.036)
            weight = smooth((z - 0.06) / 0.84)
            spot(m, (s * x, y, z), 0.036 - 0.012 * i / 11, BUBBLE, weight=weight)
        blade(
            m,
            (s * 0.144, 0.06, -0.11),
            (s * 0.16, -0.09, 0.013),
            (s * 0.411, 0.11, 0.286),
            AQUA,
            rays=True,
            start=3,
            motion=3.7,
        )
    blade(m, (0, 0.184, -0.18), (0, 0.134, 0.33), (0, 0.549, 0.214), AZURE, rays=True)
    tail(m, 0.65, 0.242, 0.28, AZURE)
