"""Cetaceans, dugong, pinnipeds and an otter carrying a little shell."""

from math import cos, exp, sin, sqrt, tau

from characters import GLINT, GOLD, ROSE, Mesh, Paint, Vec, add, arch, line
from sea_shapes import (
    AMBER,
    CORAL,
    EYELID,
    INK,
    IRIS_BLUE,
    LAGOON,
    MILK,
    NAVY,
    SIDES,
    VIOLET,
    blade,
    eyes,
    smile,
    smooth,
    spot,
    tail,
    torso,
)

SEA = Paint(0x56B1CF)
SKY = Paint(0x87CAEC)
DARK = Paint(0x142447)
SNOW = Paint(0xF5FDFF)
IVORY = Paint(0xFFF0C8)
BLUE = Paint(0x2698C2)
TAN = Paint(0xA36043, 0, glow=-2)
SAND = Paint(0xECAF75, 0, glow=-2)
CHOCOLATE = Paint(0x693738, 0, glow=-2)
SILVER = Paint(0xA9C6D9, 0, glow=-2)
SMOKE = Paint(0x617587)
COCOA = Paint(0x8B5351, 0, glow=-2)
VANILLA = Paint(0xFFE7BD, 0, glow=-2)
STEEL = Paint(0x354A72)


def flippers(
    m: Mesh, width: float, reach: float, color: Paint, *, z: float = -0.32
) -> None:
    for s in SIDES:
        base = (width * s, -0.073, z)
        tip = (reach * s, -0.211, z + 0.45)

        def palm(
            u: float, v: float, base: Vec = base, tip: Vec = tip, s: int = s
        ) -> Vec:
            a = tau * u
            curve = arch(base, (s * reach, -0.148, z + 0.144), tip)
            size = max(0.001, (1.001 - v * v) ** 0.5) * (1 - 0.22 * v)
            p = curve(v)
            return add(
                p,
                (
                    s * 0.051 * size * sin(a),
                    0.041 * size * sin(a),
                    0.127 * size * cos(a),
                ),
            )

        def wave(u: float, v: float) -> float:
            return 3 + 0.59 * v

        m.patch(palm, 16, 17, color, wrap=True, motion=wave)
        m.tube(
            lambda t, palm=palm: palm(0.47, t),
            lambda t: 0.008 - 0.004 * t,
            MILK,
            17,
            5,
            motion=wave,
        )


def blowhole(m: Mesh, at: Vec) -> None:
    m.bead(at, (0.046, 0.009, 0.021), NAVY, 14)
    for s in SIDES:
        m.tube(
            arch(
                add(at, (s * 0.037, 0.002, 0)),
                add(at, (s * 0.063, 0, 0.026)),
                add(at, (0, 0.001, 0.031)),
            ),
            0.0065,
            SKY,
            9,
            5,
        )


def dolphin(m: Mesh) -> None:
    def markings(x: float, y: float, z: float) -> Paint:
        division = -0.041 + 0.12 * exp(-(((z - 0.108) / 0.296) ** 2))
        if y < division - 0.071:
            return MILK
        return SKY if y < division else SEA

    torso(
        m,
        [
            (-1.04, 0.015, 0.021, -0.078),
            (-0.977, 0.067, 0.053, -0.072),
            (-0.786, 0.091, 0.066, -0.059),
            (-0.721, 0.124, 0.144, -0.006),
            (-0.575, 0.199, 0.202, 0.028),
            (-0.294, 0.232, 0.238, 0.052),
            (0.067, 0.211, 0.216, 0.041),
            (0.434, 0.142, 0.144, 0.012),
            (0.731, 0.073, 0.081, -0.02),
            (0.88, 0.02, 0.028, 0),
        ],
        SEA,
        marks=markings,
        stroke=-1,
        texture=-2,
    )
    blade(
        m,
        (0, 0.162, -0.057),
        (0, 0.109, 0.391),
        (0, 0.487, 0.187),
        BLUE,
        bow=(0, -0.093, -0.061),
    )
    tail(m, 0.756, 0.374, 0.308, SEA, flat=True, fork=0.63)
    flippers(m, 0.147, 0.471, SEA)
    eyes(m, 0.17, 0.035, -0.603, 0.087, front=0.28, iris=LAGOON, blink=True)
    blowhole(m, (0, 0.280, -0.237))
    for s in SIDES:
        m.tube(
            arch(
                (0, -0.087, -1.041),
                (s * 0.109, -0.096, -0.808),
                (s * 0.167, -0.053, -0.64),
            ),
            0.0085,
            INK,
            18,
            6,
        )
        for i in range(8):
            z = -0.281 + 0.069 * i
            spot(
                m,
                (s * (0.213 - 0.033 * (i / 7) ** 2), 0.136 + 0.023 * sin(i), z),
                0.011 + 0.004 * cos(i),
                SNOW,
            )


def beluga(m: Mesh) -> None:
    torso(
        m,
        [
            (-1.007, 0.014, 0.025, -0.104),
            (-0.926, 0.162, 0.113, -0.103),
            (-0.792, 0.221, 0.162, -0.082),
            (-0.738, 0.267, 0.277, 0.024),
            (-0.563, 0.325, 0.359, 0.067),
            (-0.246, 0.331, 0.337, 0.029),
            (0.153, 0.279, 0.241, 0.001),
            (0.525, 0.165, 0.146, -0.004),
            (0.823, 0.054, 0.078, 0),
            (0.89, 0.021, 0.022, 0),
        ],
        SNOW,
        belly=Paint(0xC2E8FF),
        stroke=-1,
        texture=-2,
    )
    eyes(m, 0.254, 0.015, -0.706, 0.088, front=0.43, iris=VIOLET, blink=True)
    smile(m, (0, -0.107, -1.014), 0.125, 0.055)
    flippers(m, 0.235, 0.543, SNOW)
    tail(m, 0.75, 0.414, 0.32, SNOW, flat=True)
    for s in SIDES:
        m.bead(
            (0.267 * s, -0.042, -0.627),
            (0.033, 0.035, 0.077),
            Paint(0xFFB8C6),
            18,
            yaw=s * 0.357,
        )
        m.tube(
            arch((s * 0.062, 0.248, 0.094), (s * 0.019, 0.237, 0.28), (0, 0.146, 0.5)),
            0.014,
            SKY,
            16,
            5,
            motion=-0.19,
        )
    blowhole(m, (0, 0.354, -0.207))


def narwhal(m: Mesh) -> None:
    gray = Paint(0x6396B6)
    torso(
        m,
        [
            (-0.86, 0.031, 0.042, -0.007),
            (-0.795, 0.216, 0.222, 0.019),
            (-0.6, 0.289, 0.294, 0.023),
            (-0.22, 0.31, 0.303, 0.028),
            (0.204, 0.261, 0.232, 0.015),
            (0.672, 0.13, 0.114, 0),
            (0.87, 0.037, 0.058, 0.013),
        ],
        gray,
        belly=MILK,
        stroke=-1,
        texture=-2,
    )
    eyes(m, 0.252, 0.051, -0.671, 0.095, front=0.3, blink=True)
    tail(m, 0.71, 0.362, 0.309, SKY, flat=True, fork=0.57)
    flippers(m, 0.20, 0.547, gray)
    for s in SIDES:
        for i in range(34):
            x = (i + 0.5) / 34
            z = -0.53 + x * 0.899
            y = 0.082 + 0.123 * (0.53 + 0.47 * sin(i * 2.39))
            w = 0.311 - 0.248 * (z + 0.171) ** 2
            inside = max(0.3, 1 - ((y - 0.019) / w) ** 2)
            spot(
                m,
                (s * w * sqrt(inside), y, z),
                0.015 + 0.01 * cos(i * 3),
                SNOW if i % 3 else STEEL,
                weight=-smooth((z - 0.06) / 0.84),
            )

    def tusk(t: float) -> Vec:
        return (0, 0.067 + 0.079 * t, -0.789 - t * 1.217)

    m.tube(tusk, lambda t: 0.084 * (1 - 0.941 * t), IVORY, 36, 16)

    def twist(t: float) -> Vec:
        thickness = 0.082 * (1 - 0.945 * t)
        return add(tusk(t), (cos(t * 52) * thickness, sin(t * 52) * thickness, 0))

    m.tube(twist, lambda t: 0.014 * (1 - 0.87 * t), GOLD, 122, 6)
    spot(m, tusk(1), 0.012, GLINT)
    smile(m, (0, -0.088, -0.852), 0.109, 0.037)


def orca(m: Mesh) -> None:
    def markings(x: float, y: float, z: float) -> Paint:
        white = -0.131 + 0.131 * exp(-(((z - 0.22) / 0.21) ** 2))
        if y < white:
            return SNOW
        if z > 0.13 and z < 0.361 and y > 0.16:
            return SMOKE
        return DARK

    torso(
        m,
        [
            (-0.966, 0.045, 0.058, -0.04),
            (-0.874, 0.224, 0.151, -0.016),
            (-0.632, 0.309, 0.252, 0.019),
            (-0.272, 0.314, 0.298, 0.05),
            (0.111, 0.245, 0.224, 0.028),
            (0.511, 0.164, 0.143, 0),
            (0.774, 0.058, 0.065, 0),
            (0.86, 0.01, 0.025, 0),
        ],
        DARK,
        marks=markings,
        stroke=-1,
        texture=-2,
    )
    for s in SIDES:
        m.bead(
            (0.292 * s, 0.102, -0.377), (0.052, 0.073, 0.152), SNOW, 26, yaw=s * 0.115
        )
        m.bead(
            (s * 0.228, -0.10, 0.062), (0.064, 0.062, 0.197), SNOW, 21, yaw=-s * 0.18
        )
    eyes(m, 0.269, 0.012, -0.675, 0.075, front=0.29, iris=IRIS_BLUE, blink=True)
    blade(
        m,
        (0, 0.258, -0.278),
        (0, 0.133, 0.251),
        (0, 0.781, 0.017),
        DARK,
        bow=(0.014, -0.055, -0.05),
    )
    tail(m, 0.717, 0.413, 0.303, DARK, flat=True, fork=0.613)
    flippers(m, 0.217, 0.59, DARK, z=-0.471)
    smile(m, (0, -0.086, -0.972), 0.143, 0.046)
    blowhole(m, (0, 0.343, -0.299))


def whiskers(m: Mesh, base: Vec, length: float, count: int = 5) -> None:
    for s in SIDES:
        for i in range(count):
            angle = (i - (count - 1) * 0.5) * 0.24
            p = (s * (base[0] + 0.018 * sin(i * 2.3)), base[1] + 0.016 * i, base[2])
            tip = add(p, (length * s * cos(angle), length * sin(angle) - 0.092, -0.041))
            m.tube(
                arch(p, add(p, (s * length * 0.64, 0.061, -0.125)), tip),
                lambda t: 0.007 - 0.005 * t,
                IVORY,
                13,
                5,
                motion=lambda u, v: 2 + 0.199 * v,
            )


def muzzle(m: Mesh, center: Vec, size: float, fur: Paint) -> None:
    for s in SIDES:
        p = add(center, (s * 0.083 * size, -0.009 * size, 0))
        m.bead(p, (0.122 * size, 0.094 * size, 0.086 * size), fur, 25)
        for i in range(3):
            spot(
                m,
                add(
                    p,
                    (
                        s * 0.03 * size * cos(2 * i),
                        0.027 * size * sin(2 * i),
                        -0.084 * size,
                    ),
                ),
                0.009 * size,
                CHOCOLATE,
            )
    m.bead(
        add(center, (0, 0.057 * size, -0.069 * size)),
        (0.073 * size, 0.052 * size, 0.047 * size),
        INK,
        24,
    )
    spot(
        m,
        add(center, (-0.023 * size, 0.071 * size, -0.109 * size)),
        0.013 * size,
        GLINT,
    )
    smile(m, add(center, (0, -0.053 * size, -0.078 * size)), 0.047 * size, 0.014 * size)
    whiskers(m, add(center, (0.11 * size, -0.052 * size, -0.082 * size)), size * 0.27)


def hind_flippers(m: Mesh, color: Paint) -> None:
    for s in SIDES:
        blade(
            m,
            (s * 0.016, 0.02, 0.583),
            (s * 0.128, -0.01, 0.653),
            (s * 0.319, 0.026, 0.964),
            color,
            bow=(s * 0.023, -0.082, 0.1),
            start=-0.61,
            motion=-0.95,
            rays=True,
        )
        for i in range(4):
            q = (s * (0.111 + i * 0.055), -0.034, 0.966 + 0.045 * sin(i))
            m.tube(
                arch((0.061 * s, -0.019, 0.694), (s * 0.119, -0.107, 0.848), q),
                lambda t: 0.029 - 0.015 * t,
                color,
                14,
                7,
                motion=-0.891,
            )
            spot(m, q, 0.016, MILK, weight=-0.891)


def seal(m: Mesh) -> None:
    coat = torso(
        m,
        [
            (-0.59, 0.123, 0.158, 0.096),
            (-0.383, 0.288, 0.287, 0.021),
            (-0.03, 0.333, 0.319, -0.02),
            (0.318, 0.271, 0.269, -0.064),
            (0.546, 0.167, 0.153, -0.046),
            (0.749, 0.078, 0.081, -0.022),
        ],
        SILVER,
        belly=MILK,
        stroke=-1,
        texture=-2,
    )
    for i in range(89):
        v = 0.25 + 0.55 * (i + 0.5) / 89
        a = i * 2.399963
        if sin(a) < -0.34:
            continue
        x, y, z = coat(a / tau, v)
        spot(
            m,
            (0.98 * x, 0.98 * y, z),
            0.022 + 0.011 * sin(1.33 * i),
            SMOKE,
            weight=-smooth((z - 0.06) / 0.84),
        )
    m.bead((0, 0.109, -0.522), (0.335, 0.319, 0.342), SILVER, 44)
    eyes(m, 0.16, 0.148, -0.795, 0.091, front=0.84, iris=IRIS_BLUE, blink=True)
    muzzle(m, (0, 0.044, -0.847), 0.95, VANILLA)
    hind_flippers(m, SMOKE)
    flippers(m, 0.229, 0.518, SMOKE, z=-0.29)


def sea_lion(m: Mesh) -> None:
    torso(
        m,
        [
            (-0.582, 0.146, 0.112, 0.433),
            (-0.496, 0.237, 0.253, 0.309),
            (-0.342, 0.296, 0.396, 0.108),
            (-0.112, 0.337, 0.321, -0.048),
            (0.242, 0.249, 0.203, -0.106),
            (0.622, 0.086, 0.102, -0.136),
        ],
        CHOCOLATE,
        belly=TAN,
        stroke=-1,
        texture=-2,
    )
    m.bead((0, 0.437, -0.545), (0.27, 0.262, 0.275), TAN, 40)
    for s in SIDES:
        m.bead(
            (s * 0.239, 0.509, -0.47),
            (0.074, 0.131, 0.055),
            CHOCOLATE,
            19,
            tilt=s * 0.57,
        )
        m.bead(
            (s * 0.254, 0.509, -0.512), (0.048, 0.086, 0.045), SAND, 17, tilt=s * 0.57
        )
        blade(
            m,
            (s * 0.185, 0.135, -0.341),
            (s * 0.203, -0.126, -0.281),
            (s * 0.547, -0.167, 0.514),
            CHOCOLATE,
            bow=(s * 0.04, -0.045, 0.074),
            start=3,
            motion=3.56,
        )
        for i in range(3):
            m.tube(
                arch(
                    (s * 0.248, 0.009, -0.313),
                    (s * (0.31 + 0.041 * i), -0.109, 0.095),
                    (s * 0.532, -0.18, 0.493),
                ),
                0.013,
                TAN,
                18,
                5,
                motion=lambda u, v: 3 + 0.56 * v,
            )
    eyes(m, 0.134, 0.471, -0.759, 0.082, front=0.76, iris=LAGOON, blink=True)
    muzzle(m, (0, 0.377, -0.819), 0.98, SAND)
    hind_flippers(m, CHOCOLATE)


def walrus(m: Mesh) -> None:
    torso(
        m,
        [
            (-0.681, 0.259, 0.26, 0.073),
            (-0.42, 0.416, 0.397, 0.05),
            (-0.132, 0.455, 0.442, -0.05),
            (0.31, 0.35, 0.321, -0.09),
            (0.628, 0.136, 0.178, -0.06),
            (0.737, 0.081, 0.079, -0.04),
        ],
        COCOA,
        belly=TAN,
        stroke=-1,
        texture=-2,
    )
    m.bead((0, 0.165, -0.539), (0.394, 0.352, 0.329), TAN, 42)
    eyes(m, 0.21, 0.246, -0.784, 0.084, front=0.77, iris=AMBER, blink=True)
    for s in SIDES:
        base = (s * 0.191, 0.057, -0.913)
        tip = (s * 0.221, -0.534, -1.048)
        m.tube(
            arch(base, (s * 0.274, -0.11, -0.974), tip),
            lambda t: 0.069 * (1 - 0.89 * t * t),
            IVORY,
            24,
            16,
        )
        m.bead((s * 0.147, 0.133, -0.84), (0.194, 0.124, 0.141), SAND, 31)
        for i in range(12):
            x = s * (0.034 + 0.023 * i)
            y = 0.124 + 0.047 * sin(i * 2.4)
            m.tube(
                arch(
                    (x, y, -0.951),
                    (x * 1.138, y - 0.111, -1.018),
                    (x * 1.35, y - 0.194, -0.99),
                ),
                lambda v: 0.012 - 0.008 * v,
                IVORY,
                9,
                5,
                motion=lambda u, v: 2 + 0.22 * v,
            )
    m.bead((0, 0.204, -0.932), (0.096, 0.062, 0.053), CHOCOLATE, 18)
    flippers(m, 0.309, 0.72, COCOA)
    hind_flippers(m, TAN)


def otter(m: Mesh) -> None:
    torso(
        m,
        [
            (-0.631, 0.114, 0.105, 0.093),
            (-0.426, 0.259, 0.218, 0.001),
            (-0.155, 0.298, 0.229, -0.022),
            (0.183, 0.314, 0.269, -0.016),
            (0.536, 0.173, 0.181, 0.019),
            (0.73, 0.094, 0.068, 0.036),
        ],
        CHOCOLATE,
        stroke=-0.5,
        texture=-2,
    )
    m.bead((0, 0.107, -0.036), (0.237, 0.126, 0.52), SAND, 30)
    head = m.count
    m.bead((0, 0.227, -0.573), (0.326, 0.318, 0.302), TAN, 44)
    m.bead((0, 0.23, -0.704), (0.298, 0.27, 0.198), SAND, 34)
    for s in SIDES:
        m.bead((s * 0.257, 0.396, -0.562), (0.099, 0.106, 0.066), CHOCOLATE, 22)
        m.bead((s * 0.263, 0.408, -0.605), (0.059, 0.064, 0.043), CORAL, 15)
    eyes(m, 0.137, 0.264, -0.866, 0.077, front=0.85, iris=AMBER, blink=True)
    muzzle(m, (0, 0.157, -0.891), 0.77, VANILLA)
    # On its back the otter turns towards the sky. Move the whiskers and
    # eye reflections rigidly with the skull, including their normals.
    pitch, yaw = 0.86, 0.68
    data = m.vertices
    for k in range(16 * head, len(data), 16):
        if data[k + 13] == EYELID:
            lift = data[k + 7]
            data[k + 6] = lift * sin(pitch) * sin(yaw)
            data[k + 7] = lift * cos(pitch)
            data[k + 13] = EYELID + lift * sin(pitch) * cos(yaw)
        for offset in (0, 3):
            i = k + offset
            cy, cz = (0.227, -0.573) if offset == 0 else (0.0, 0.0)
            x, y, z = data[i], data[i + 1] - cy, data[i + 2] - cz
            y, z = y * cos(pitch) - z * sin(pitch), z * cos(pitch) + y * sin(pitch)
            data[i] = x * cos(yaw) + z * sin(yaw)
            data[i + 1] = cy + y
            data[i + 2] = cz + z * cos(yaw) - x * sin(yaw)
    for s in SIDES:
        m.bead((s * 0.195, 0.221, 0.547), (0.117, 0.129, 0.229), TAN, 22, tilt=s * 0.28)
        for i in range(3):
            spot(m, (s * (0.134 + 0.054 * i), 0.307, 0.615), 0.039, SAND)
    # A scallop held against the chest between two paws.
    for i in range(9):
        a = (i - 4) * 0.26
        tip = (0.233 * sin(a), 0.303 + 0.114 * cos(a), 0.018 + 0.25 * cos(a))
        m.tube(
            line((0, 0.224, -0.15), tip),
            lambda t: 0.012 + 0.040 * t,
            ROSE if i % 2 else IVORY,
            12,
            8,
        )
        spot(m, tip, 0.023, GOLD)
    for s in SIDES:
        m.tube(
            arch(
                (s * 0.209, 0.028, -0.32),
                (s * 0.477, 0.202, -0.305),
                (s * 0.177, 0.322, -0.054),
            ),
            0.085,
            TAN,
            24,
            16,
        )
        m.bead((s * 0.149, 0.331, -0.047), (0.086, 0.08, 0.102), CHOCOLATE, 18)
        for i in range(3):
            spot(m, (s * (0.107 + 0.031 * i), 0.368, 0.031), 0.026, SAND)
    m.tube(
        arch((0, 0, 0.54), (0.251, -0.11, 0.932), (0.484, 0.028, 0.941)),
        lambda t: 0.128 - 0.087 * t,
        CHOCOLATE,
        28,
        15,
        motion=lambda u, v: 2 + 0.81 * v,
    )


def dugong(m: Mesh) -> None:
    grey = Paint(0x87A8B1, 0, glow=-2)
    torso(
        m,
        [
            (-0.891, 0.139, 0.118, -0.048),
            (-0.721, 0.288, 0.298, 0.037),
            (-0.286, 0.391, 0.375, 0.025),
            (0.135, 0.368, 0.348, 0.007),
            (0.527, 0.247, 0.211, -0.014),
            (0.88, 0.064, 0.089, 0),
            (0.94, 0.044, 0.053, 0),
        ],
        grey,
        belly=Paint(0xBFE1DC),
        stroke=-1,
        texture=-2,
    )
    m.bead((0, 0.019, -0.571), (0.308, 0.333, 0.306), grey, 40)
    m.bead((0, -0.098, -0.86), (0.304, 0.186, 0.188), SMOKE, 39)
    m.bead((0, -0.167, -0.935), (0.222, 0.119, 0.149), Paint(0xC8D6CA), 29)
    eyes(m, 0.208, 0.111, -0.792, 0.069, front=0.69, iris=LAGOON, blink=True)
    for s in SIDES:
        m.bead((s * 0.105, -0.051, -1.013), (0.039, 0.022, 0.023), INK, 13)
    smile(m, (0, -0.184, -1.087), 0.117, 0.027)
    whiskers(m, (0.168, -0.204, -1.018), 0.144, 4)
    flippers(m, 0.31, 0.553, SMOKE, z=-0.419)
    tail(m, 0.826, 0.412, 0.306, grey, flat=True, fork=0.49)
