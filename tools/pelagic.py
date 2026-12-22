"""Open-water silhouettes, from a hammerhead's wide brows to a flying fish's wings."""

from math import cos, exp, pi, sin, sqrt

from characters import PEARL, Mesh, Paint, Vec, add, arch, line
from sea_shapes import (
    AMBER,
    AQUA,
    BUBBLE,
    CORAL,
    INK,
    IRIS_BLUE,
    LAGOON,
    MILK,
    NAVY,
    SIDES,
    SUN,
    barb,
    blade,
    coat,
    eyes,
    smile,
    spot,
    tail,
    torso,
)

MIST = Paint(0xE2F8FF)
BLUE = Paint(0x1870B4)
STEEL = Paint(0x5086AE)
JADE = Paint(0x59D4B2)
PEACOCK = Paint(0x18BCD8)


def gill_slits(m: Mesh, x: float, z: float, height: float) -> None:
    for side in SIDES:
        for i in range(5):
            p = z + 0.053 * i
            h = height * (1 - i * 0.104)
            m.tube(
                arch(
                    (side * x * 0.849, h, p),
                    (side * x * 1.21, 0.017, p + 0.042),
                    (side * x * 0.883, -h * 0.67, p + 0.017),
                ),
                lambda v: 0.003 + 0.009 * sin(pi * v),
                NAVY,
                12,
                5,
            )


def shark_tail(m: Mesh, color: Paint) -> None:
    blade(
        m,
        (0, 0.029, 0.66),
        (0, -0.038, 0.951),
        (0, 0.44, 1.235),
        color,
        bow=(0.013, -0.089, 0.012),
        start=0.76,
        motion=1,
        rays=True,
    )
    blade(
        m,
        (0, -0.069, 0.673),
        (0, 0.028, 0.96),
        (0, -0.236, 1.064),
        color,
        bow=(-0.011, 0.036, -0.007),
        start=0.76,
        motion=1,
        rays=True,
    )
    blade(
        m, (0, 0.043, 0.464), (0, 0.047, 0.717), (0, 0.172, 0.685), color, motion=0.62
    )
    for s in SIDES:
        blade(
            m,
            (0.13 * s, -0.056, 0.226),
            (0.09 * s, -0.087, 0.396),
            (0.214 * s, -0.09, 0.592),
            color,
            bow=(0.023 * s, 0.02, 0),
            motion=0.3,
        )


def shark(m: Mesh) -> None:
    def countershade(x: float, y: float, z: float) -> Paint:
        return MILK if y < -0.044 + 0.016 * sin(z * 18) else STEEL

    torso(
        m,
        [
            (-1.01, 0.012, 0.014, -0.023),
            (-0.895, 0.167, 0.089, -0.008),
            (-0.641, 0.271, 0.204, 0.004),
            (-0.341, 0.312, 0.253, 0.03),
            (-0.01, 0.291, 0.258, 0.026),
            (0.394, 0.178, 0.174, 0.017),
            (0.756, 0.063, 0.078, 0.01),
            (0.922, 0.011, 0.036, 0.059),
        ],
        STEEL,
        marks=countershade,
    )
    blade(
        m,
        (0, 0.223, -0.27),
        (0, 0.164, 0.291),
        (0, 0.621, 0.039),
        STEEL,
        bow=(0.036, -0.042, -0.067),
    )
    shark_tail(m, STEEL)
    eyes(m, 0.229, 0.038, -0.712, 0.082, front=0.27, iris=IRIS_BLUE)
    for s in SIDES:
        blade(
            m,
            (s * 0.221, -0.077, -0.426),
            (s * 0.242, -0.04, -0.136),
            (s * 0.872, -0.189, 0.169),
            STEEL,
            bow=(s * 0.048, 0.01, -0.032),
            start=3,
            motion=3.41,
        )
        m.tube(
            arch(
                (0.133 * s, -0.061, -0.902),
                (0.231 * s, -0.135, -0.758),
                (0.259 * s, -0.069, -0.591),
            ),
            0.013,
            INK,
            16,
            6,
        )
        for i in range(6):
            spot(
                m,
                (s * (0.22 - 0.011 * i), 0.134 + 0.018 * cos(i), -0.353 + 0.083 * i),
                0.011,
                MIST,
            )
    gill_slits(m, 0.302, -0.414, 0.134)


def hammerhead(m: Mesh) -> None:
    blue = Paint(0x447897)
    torso(
        m,
        [
            (-0.892, 0.088, 0.07, 0),
            (-0.771, 0.241, 0.106, 0),
            (-0.464, 0.207, 0.142, 0),
            (-0.185, 0.239, 0.189, 0.022),
            (0.208, 0.199, 0.158, 0.014),
            (0.629, 0.092, 0.103, 0.01),
            (0.889, 0.036, 0.081, 0),
        ],
        blue,
        belly=MIST,
    )
    m.bead((0, 0, -0.771), (0.706, 0.126, 0.184), blue, 40)
    for s in SIDES:
        m.bead((s * 0.621, 0, -0.758), (0.175, 0.145, 0.173), blue, 26)
        m.bead((s * 0.629, -0.064, -0.775), (0.146, 0.088, 0.155), MIST, 20)
        blade(
            m,
            (s * 0.141, -0.048, -0.36),
            (s * 0.17, -0.08, -0.13),
            (s * 0.587, -0.132, 0.205),
            blue,
            bow=(s * 0.06, -0.032, -0.065),
            start=3,
            motion=3.59,
        )
        for j in range(8):
            x = 0.16 + j * 0.05
            spot(m, (s * x, 0.123 * sqrt(1 - (x / 0.708) ** 2), -0.803), 0.013, PEARL)
    eyes(m, 0.684, 0.043, -0.893, 0.087, front=0.77)
    smile(m, (0, -0.046, -0.951), 0.133, 0.008)
    blade(
        m,
        (0, 0.136, -0.24),
        (0, 0.131, 0.206),
        (0, 0.603, 0.122),
        blue,
        bow=(0.019, -0.02, -0.04),
    )
    shark_tail(m, blue)
    gill_slits(m, 0.217, -0.448, 0.091)


def sawfish(m: Mesh) -> None:
    mist = Paint(0x548A95)
    torso(
        m,
        [
            (-0.707, 0.082, 0.057, 0),
            (-0.525, 0.224, 0.108, 0),
            (-0.211, 0.276, 0.127, 0.014),
            (0.292, 0.189, 0.102, 0.018),
            (0.738, 0.108, 0.103, 0.03),
            (1.128, 0.041, 0.046, 0.023),
        ],
        mist,
        belly=MIST,
    )
    m.bead((0, 0, -1.053), (0.10, 0.038, 0.607), Paint(0x9CC8C4), 36)
    m.tube(line((0, 0.03, -0.612), (0, 0.02, -1.628)), 0.012, MILK, 15, 5)
    for s in SIDES:
        for i in range(16):
            z = -0.681 - 0.059 * i
            x = 0.088 - 0.015 * i / 16
            barb(m, (x * 0.52 * s, 0, z), ((x + 0.087) * s, 0, z - 0.023), 0.021, MILK)
        blade(
            m,
            (s * 0.181, 0.03, -0.469),
            (s * 0.163, -0.017, 0.087),
            (s * 0.645, -0.04, 0.22),
            mist,
            bow=(s * 0.062, 0.05, -0.068),
            start=3,
            motion=3.57,
            rays=True,
        )
        for i in range(11):
            a = i / 11
            spot(
                m,
                (s * 0.128, 0.12 - 0.055 * a, -0.312 + a * 0.674),
                0.02,
                MIST,
                weight=0.15 * a,
            )
    eyes(m, 0.134, 0.097, -0.457, 0.076, front=0.59)
    for z in (0.12, 0.63):
        blade(
            m, (0, 0.078, z - 0.045), (0, 0.062, z + 0.243), (0, 0.318, z + 0.144), mist
        )
    tail(m, 1.02, 0.224, 0.33, mist, fork=0.4)


def billfish(m: Mesh, sail: bool) -> None:
    def tint(x: float, y: float, z: float) -> Paint:
        if y < -0.04:
            return MIST
        if abs(y - 0.012) < 0.023:
            return SUN
        return BLUE if sail else STEEL

    torso(
        m,
        [
            (-0.872, 0.034, 0.028, 0.01),
            (-0.625, 0.197, 0.133, 0.019),
            (-0.4, 0.221, 0.196, 0.03),
            (-0.146, 0.212, 0.21, 0.019),
            (0.276, 0.164, 0.161, 0),
            (0.705, 0.055, 0.062, 0),
            (0.839, 0.025, 0.052, 0),
        ],
        BLUE,
        marks=tint,
        steps=9,
    )
    length = 1.377 if sail else 1.676
    m.tube(
        line((0, 0.037, -0.658), (0, 0.073, -length)),
        lambda v: 0.068 * (1 - 0.928 * v),
        BLUE,
        22,
        12,
    )
    m.tube(
        line((0, -0.014, -0.69), (0, 0.057, -length)),
        lambda v: 0.032 * (1 - 0.91 * v),
        MIST,
        22,
        9,
    )
    eyes(m, 0.172, 0.054, -0.578, 0.094, front=0.38, iris=IRIS_BLUE if sail else LAGOON)
    for s in SIDES:
        blade(
            m,
            (0.163 * s, -0.029, -0.359),
            (0.141 * s, -0.099, -0.153),
            (0.481 * s, -0.167, 0.446),
            PEACOCK,
            bow=(s * 0.054, 0.008, -0.034),
            start=3,
            motion=3.62,
            rays=True,
        )
        for i in range(10):
            z = -0.319 + i * 0.078
            spot(
                m,
                (s * (0.207 - 0.143 * (i / 10) ** 2), 0.093 - 0.018 * i / 10, z),
                0.012,
                PEARL,
            )
    tail(m, 0.767, 0.398, 0.366, BLUE, fork=0.7)
    if not sail:
        blade(
            m,
            (0, 0.143, -0.456),
            (0, 0.126, 0.075),
            (0, 0.541, -0.206),
            STEEL,
            bow=(0, -0.03, -0.067),
            rays=True,
        )
        return

    def canvas(u: float, v: float) -> Vec:
        h = 0.17 + 0.276 * sin(pi * u) + 0.279 * exp(-(((u - 0.152) / 0.31) ** 2))
        return (
            0.026 * sin(14 * u + 1.6 * v),
            0.16 - 0.129 * u + h * v,
            -0.468 + 1.02 * u + 0.123 * v,
        )

    m.patch(canvas, 48, 13, BLUE)
    m.tube(lambda t: canvas(t, 1), 0.012, PEACOCK, 41, 6)
    for k in range(17):
        m.tube(lambda t, u=k / 16: canvas(u, t), 0.008, PEACOCK, 10, 5)
        for i in range(3):
            p = canvas((k + 0.49) / 17, 0.289 + i * 0.274 + 0.05 * cos(k))
            spot(m, p, 0.014, BUBBLE if i == 2 else AQUA)


def swordfish(m: Mesh) -> None:
    billfish(m, False)


def sailfish(m: Mesh) -> None:
    billfish(m, True)


def sunfish(m: Mesh) -> None:
    colors = (Paint(0x4A7E9E), Paint(0x8ABDB8))

    def mottled(x: float, y: float, z: float) -> Paint:
        if y < -0.181:
            return MIST
        return colors[int(sin(16 * y + sin(28 * z)) + cos(22 * z) > 0.84)]

    torso(
        m,
        [
            (-0.758, 0.021, 0.036, 0.002),
            (-0.651, 0.131, 0.344, 0),
            (-0.394, 0.238, 0.561, 0.024),
            (0.018, 0.276, 0.608, 0),
            (0.31, 0.219, 0.55, 0),
            (0.477, 0.14, 0.399, 0),
            (0.562, 0.042, 0.328, 0),
        ],
        colors[0],
        marks=mottled,
        stroke=0.22,
    )
    eyes(m, 0.159, 0.119, -0.553, 0.087, front=0.33)
    m.bead((0, -0.012, -0.753), (0.067, 0.038, 0.044), CORAL, 16)
    for s in SIDES:
        blade(
            m,
            (0, 0.469 * s, -0.109),
            (0, 0.274 * s, 0.475),
            (0, 1.216 * s, 0.419),
            STEEL,
            bow=(0.035, -s * 0.042, -0.092),
            rays=True,
            motion=0.62,
        )
        blade(
            m,
            (0.197 * s, 0.03, -0.242),
            (0.221 * s, -0.12, -0.123),
            (0.401 * s, -0.29, 0.061),
            PEACOCK,
            bow=(0.023 * s, -0.045, 0.04),
            start=3,
            motion=3.54,
            rays=True,
        )
    for i in range(11):
        y = (i - 5) * 0.064
        m.bead(
            (0, y, 0.567 - 0.39 * y * y), (0.06, 0.069, 0.089), MIST, 10, motion=0.33
        )


def flying_fish(m: Mesh) -> None:
    torso(
        m,
        [
            (-0.92, 0.025, 0.019, 0),
            (-0.764, 0.173, 0.155, 0.014),
            (-0.409, 0.221, 0.182, 0.026),
            (0.22, 0.143, 0.138, 0.016),
            (0.57, 0.076, 0.068, 0),
            (0.753, 0.033, 0.049, 0),
        ],
        Paint(0x3998C1),
        belly=MIST,
    )
    eyes(m, 0.155, 0.071, -0.717, 0.097)
    for s in SIDES:

        def wing(u: float, v: float, sign: int = s) -> Vec:
            w = 0.21 + 0.93 * (1 - u**1.65)
            return (
                sign * (0.134 + 0.86 * v * w),
                0.112 * v + 0.051 * sin(u * pi) + 0.04 * sin(v * 6.28),
                -0.39 + 0.679 * u + v * (0.463 + 0.227 * sin(u * pi)),
            )

        def beat(u: float, v: float) -> float:
            return 3 + 0.862 * v

        m.patch(wing, 22, 15, Paint(0x428FF6), motion=beat)
        m.tube(lambda t, wing=wing: wing(t, 1), 0.024, SUN, 30, 7, motion=3.862)
        for j in range(11):
            m.tube(
                lambda t, u=j / 10, wing=wing: wing(u, t),
                0.009,
                MIST,
                14,
                5,
                motion=beat,
            )
            spot(m, wing(j / 10, 0.856), 0.021, BUBBLE, weight=beat(0, 0.856))
        blade(
            m,
            (s * 0.119, -0.06, 0.146),
            (s * 0.073, -0.063, 0.369),
            (s * 0.484, -0.07, 0.671),
            AQUA,
            bow=(0.054 * s, 0, 0.051),
            start=3,
            motion=3.83,
            rays=True,
        )
    tail(m, 0.64, 0.261, 0.357, BLUE, fork=0.47)


def flounder(m: Mesh) -> None:
    m.bead((0, 0, 0), (0.522, 0.162, 0.791), Paint(0xB67A45, 0, glow=-1), 46)
    for i in range(52):
        a = i * 2.399963
        r = 0.90 * sqrt((i + 0.5) / 52)
        x, z = 0.519 * r * cos(a), 0.778 * r * sin(a)
        if z < -0.30:
            continue
        surface = 0.16 * sqrt(1 - r * r)
        w = 0.037 + 0.014 * sin(i)
        m.bead((x, surface, z), (w, 0.014, w * 1.2), MILK if i % 2 else CORAL, 10)
    for s in SIDES:

        def hem(u: float, v: float, sign: int = s) -> Vec:
            a = 0.21 + u * 2.77
            return (
                sign * sin(a) * (0.39 + 0.28 * v),
                0.035 * v * cos(42 * u),
                -(0.59 + 0.197 * v) * cos(a),
            )

        m.patch(hem, 52, 6, SUN, motion=lambda u, v: 2 + 0.54 * v)
        m.tube(lambda t, hem=hem: hem(t, 1), 0.015, MILK, 49, 6, motion=2.54)
    eyes(m, 0.127, 0.144, -0.396, 0.118, front=0.82, iris=AMBER, tilt=1.05)
    smile(m, (0, 0.042, -0.772), 0.12, 0.025)
    tail(m, 0.686, 0.27, 0.39, SUN, flat=True, fork=0.074, hinge=0.75)


def long_body(m: Mesh, snake: bool) -> None:
    def spine(t: float) -> Vec:
        return (
            0.184 * sin(9 * t),
            (0.248 if snake else 0.174) * sin(t * 9.5),
            -0.723 + 1.782 * t,
        )

    def width(t: float) -> float:
        return (0.129 if snake else 0.22) * (1 - 0.904 * t**1.91)

    def wiggle(u: float, t: float) -> float:
        return 2 + 0.797 * t

    def rings(x: float, y: float, z: float) -> Paint:
        if snake:
            return NAVY if cos(26.0 * z) > 0.038 else MILK
        return (
            Paint(0x245845)
            if cos(y * 34 + 12 * z) * sin(31 * z - 9 * x) > 0.24
            else JADE
        )

    m.tube(spine, width, Paint(0x6CB494), 108, 24, motion=wiggle)
    coat(m, 0, rings)
    head = Paint(0xF9B639, glow=-1) if snake else Paint(0x55B483, glow=-1)
    w = 0.159 if snake else 0.239
    m.bead((0, 0, -0.738), (w, w * 0.94, w * 1.53), head, 36)
    eyes(
        m,
        w * 0.7,
        0.047,
        -0.719 - w * 0.87,
        w * 0.382,
        front=0.54,
        iris=IRIS_BLUE if snake else AMBER,
    )
    smile(m, (0, -w * 0.22, -0.734 - w * 1.499), w * 0.523, 0.028)
    if snake:
        for s in SIDES:
            for i in range(7):
                a = 0.16 + 0.28 * i
                spot(m, (s * w * 0.84 * cos(a), w * 0.80 * sin(a), -0.857), 0.013, MILK)

        # A flattened paddle, with the same axis and bend as the last rings.
        def paddle(u: float, v: float) -> Vec:
            t = 0.885 + 0.115 * v
            p = spine(t)
            radius = 0.084 * sin(pi * (0.05 + 0.92 * v))
            return add(p, (0, radius * (2 * u - 1), 0))

        m.patch(paddle, 6, 21, NAVY, motion=lambda u, v: wiggle(u, 0.885 + 0.115 * v))
    else:

        def crest(u: float, v: float) -> Vec:
            at = spine(u)
            return add(at, (0, width(u) * (0.67 + 0.89 * v), 0))

        m.patch(crest, 69, 6, SUN, motion=lambda u, v: 2 + 0.797 * u)
        for s in SIDES:
            for i in range(12):
                z = -0.63 - i * 0.027
                y = 0.144 + 0.047 * sin(i * 1.88)
                spot(m, (s * 0.161, y, z), 0.016, MILK)


def moray(m: Mesh) -> None:
    long_body(m, False)


def sea_snake(m: Mesh) -> None:
    long_body(m, True)
