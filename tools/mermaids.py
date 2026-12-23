#!/usr/bin/env -S uv run --script
# /// script
# requires-python = ">=3.15"
# ///
"""Two lagoon singers. Local +Y is up, -Z is forward, and the waist is the origin."""

from dataclasses import dataclass
from math import cos, exp, pi, sin, sqrt, tau
from pathlib import Path

from characters import (
    BLINK,
    EYE,
    GLINT,
    GOLD,
    INK,
    IVORY,
    LIGHT,
    PEARL,
    Mesh,
    Paint,
    Vec,
    add,
    arch,
    lerp,
)
from prepare import atomic_output

# These weights identify rigid parts in mermaid_skin in ocean.wgsl.
# Along the tail they run from 0 to 1.5, along a lock of hair from 2 to 3.
WAVE = -2.0
REACH = -3.0
SMILE = -4.0


@dataclass(frozen=True)
class Singer:
    name: str
    side: int
    skin: Paint
    cheeks: Paint
    hair: Paint
    streak: Paint
    tips: Paint
    scales: Paint
    fins: Paint
    sleeve: Paint
    iris: Paint


def dye(color: int) -> Paint:
    # Negative emission marks dyed vertices in the matte material.
    return Paint(color, glow=-1)


CORA = Singer(
    name="cora",
    side=1,
    skin=Paint(0xFFD8B6),
    cheeks=Paint(0xFB7B77),
    hair=dye(0xCB3F56),
    streak=dye(0xFF8152),
    tips=dye(0xFFBE70),
    scales=Paint(0x0B9C9D, 7),
    fins=Paint(0x7DF7D2, 7),
    sleeve=dye(0x237884),
    iris=Paint(0x107993, 5),
)
LILA = Singer(
    name="lila",
    side=-1,
    skin=Paint(0xD28C68),
    cheeks=Paint(0xBF4F57),
    hair=dye(0x422D8A),
    streak=dye(0x8452CA),
    tips=dye(0xE994FC),
    scales=Paint(0xA13AAE, 7),
    fins=Paint(0xFF95D0, 7),
    sleeve=dye(0x7E4497),
    iris=Paint(0x7240A8, 5),
)


def tint(m: Mesh, vertex: int, color: Vec) -> None:
    at = vertex * 16 + 8
    for channel, value in enumerate(color):
        m.vertices[at + channel] = value


def face(m: Mesh, who: Singer) -> None:
    start = m.count
    m.bead((0, 0.605, -0.055), (0.315, 0.301, 0.282), who.skin, 40)
    for i in range(start, m.count):
        x, y, z = m.vertices[i * 16 : i * 16 + 3]
        if z < -0.18:
            blush = exp(-(((abs(x) - 0.201) / 0.064) ** 2 + ((y - 0.501) / 0.037) ** 2))
            tint(m, i, lerp(who.skin.rgb, who.cheeks.rgb, blush))
    for side in (-1, 1):
        yaw = side * 0.386
        x = side * 0.122
        m.bead(
            (x, 0.577, -0.309), (0.061, 0.080, 0.022), INK, 20, yaw=yaw, motion=BLINK
        )
        m.bead(
            (x, 0.574, -0.318),
            (0.055, 0.072, 0.019),
            who.iris,
            18,
            yaw=yaw,
            motion=BLINK,
        )
        m.bead(
            (x, 0.584, -0.326), (0.043, 0.055, 0.017), EYE, 16, yaw=yaw, motion=BLINK
        )
        m.bead((x - 0.014, 0.610, -0.344 - 0.006 * side), 0.016, GLINT, 9, motion=BLINK)
        m.bead((x + 0.019, 0.548, -0.341 + 0.008 * side), 0.008, GLINT, 7, motion=BLINK)
        m.tube(
            arch(
                (side * 0.161, 0.609, -0.308),
                (side * 0.19, 0.607, -0.283),
                (side * 0.202, 0.631, -0.276),
            ),
            lambda t: 0.008 - 0.006 * t,
            INK,
            6,
            5,
            motion=BLINK,
        )
        m.tube(
            arch(
                (side * 0.079, 0.689, -0.323),
                (side * 0.13, 0.715, -0.306),
                (side * 0.168, 0.682, -0.282),
            ),
            lambda t: 0.002 + 0.006 * sin(pi * t),
            who.hair,
            9,
            5,
        )
        for j in range(3):
            dx = 0.173 + 0.022 * j
            dy = 0.496 + 0.011 * (j % 2)
            dz = -0.055 - 0.282 * sqrt(
                1 - (dx / 0.315) ** 2 - ((dy - 0.605) / 0.301) ** 2
            )
            m.bead((side * dx, dy, dz), 0.006, IVORY, 6)
        m.bead((side * 0.30, 0.549, -0.032), (0.054, 0.073, 0.045), who.skin, 12)
        m.bead((side * 0.331, 0.50, -0.091), 0.023, GOLD, 8)
        m.bead((side * 0.332, 0.461, -0.094), (0.023, 0.039, 0.026), PEARL, 10)
    m.tube(
        arch((-0.053, 0.484, -0.310), (0, 0.419, -0.304), (0.053, 0.484, -0.310)),
        0.007,
        INK,
        12,
        5,
        motion=SMILE,
    )


def starfish(m: Mesh, anchor: Vec) -> None:
    def star(u: float, v: float) -> Vec:
        angle = tau * u
        radius = (0.068 + 0.035 * cos(5 * angle)) * (0.01 + 0.99 * v)
        return add(
            anchor, (radius * sin(angle), radius * cos(angle), -0.036 * (1 - v * v))
        )

    m.patch(star, 40, 4, GOLD, wrap=True)
    m.tube(lambda t: star(t, 0.88), 0.005, IVORY, 40, 4)
    m.bead(add(anchor, (0, 0, -0.044)), 0.027, LIGHT, 10)


def hair(m: Mesh, who: Singer) -> None:
    side = who.side
    m.bead((0, 0.66, 0.037), (0.36, 0.34, 0.325), who.hair, 32)
    # Sweep the fringe across the forehead in three overlapping curls.
    for j in range(3):
        start = (side * (0.168 - 0.034 * j), 0.923, -0.112)
        end = (side * (-0.302 + 0.045 * j), 0.677 + 0.077 * j, -0.131 - 0.036 * j)
        curl = arch(start, (-side * 0.142, 0.799 + 0.067 * j, -0.50 + 0.063 * j), end)
        m.tube(
            curl,
            lambda t: 0.016 + 0.093 * sin(pi * t) ** 0.54,
            who.hair if j == 0 else who.streak,
            17,
            10,
        )
        m.tube(
            lambda t, curl=curl: add(curl(t), (0, 0.036, -0.085 * sin(pi * t))),
            lambda t: 0.003 + 0.009 * sin(pi * t),
            who.tips,
            17,
            5,
        )
    m.bead(
        (side * 0.242, 0.748, -0.182),
        (0.103, 0.188, 0.117),
        who.streak,
        18,
        tilt=side * 0.39,
    )

    for i in range(7):
        k = (i - 3) / 3
        length = (1.03 if who is CORA else 0.81) - 0.18 * abs(k) + 0.09 * cos(5 * i)

        def lock(t: float, k=k, length=length) -> Vec:
            turn = t * (7.5 if who is CORA else 10.2) + k * 2.1
            tip = (
                k * (0.253 + 0.177 * sin(t * 2.1)) + 0.074 * sin(turn),
                0.755 - length * t,
                0.158 - 0.228 * k * k + t * 0.45 + 0.083 * cos(turn),
            )
            # Start each strand inside the crown, including the two curls
            # passing by the temples. No open tube ends are visible from above.
            root = (k * 0.167, 0.825, 0.092)
            return lerp(root, tip, 1 - max(0, 1 - t / 0.32) ** 2)

        def thickness(t: float) -> float:
            return 0.003 + 0.145 * (1 - t**1.65) ** 0.75

        start = m.count
        m.tube(lock, thickness, who.hair, 22, 10, motion=lambda u, v: 2 + v)
        for index in range(start, m.count):
            u, v = m.vertices[index * 16 + 6 : index * 16 + 8]
            weight = 0.20 + 0.19 * sin(3 * tau * u + 2.8 * v)
            base = lerp(who.hair.rgb, who.streak.rgb, weight)
            tint(m, index, lerp(base, who.tips.rgb, v * v))
        if i % 2 == 0:
            m.tube(
                lambda t, k=k: add(
                    lock(t), (k * 0.64 * thickness(t), 0, 0.78 * thickness(t))
                ),
                lambda t: 0.003 + 0.009 * sin(pi * t),
                who.streak,
                22,
                5,
                motion=lambda u, v: 2 + v,
            )
    if who is LILA:
        for edge in (-1, 1):
            m.bead((0.267 * edge, 0.89, 0.04), (0.172, 0.166, 0.173), who.hair, 20)
            for j in range(3):
                m.bead(
                    (edge * (0.254 + 0.065 * j), 0.973 - 0.051 * j, -0.073),
                    0.039,
                    who.streak,
                    10,
                )
            m.bead((edge * 0.301, 0.882, -0.12), 0.040, PEARL, 10)
    else:
        for i in range(5):
            a = (i - 2) * 0.39
            m.bead(
                (0.18 * sin(a), 0.961 + 0.014 * cos(a), -0.094),
                (0.036, 0.107 - abs(a) * 0.042, 0.022),
                GOLD,
                10,
                tilt=-a,
            )
    for j in range(11):
        a = (j - 5) * 0.209
        m.bead(
            (0.307 * sin(a), 0.88 + 0.049 * abs(sin(a)), -0.282 * cos(a)),
            0.019,
            PEARL,
            7,
        )
    starfish(m, (side * 0.229, 0.798, -0.304))


def tunic(m: Mesh, who: Singer) -> None:
    m.bead((0, 0.344, -0.018), (0.087, 0.13, 0.086), who.skin, 15)

    def bodice(u: float, v: float) -> Vec:
        angle = tau * u
        flare = max(0, 0.45 - v) / 0.45
        radius = 0.123 + 0.049 * v + 0.101 * flare**2
        radius += 0.015 * cos(10 * angle) * flare
        y = -0.067 + 0.405 * v + 0.032 * flare * cos(10 * angle)
        return radius * sin(angle), y, radius * 0.85 * cos(angle) - 0.017 * v

    m.patch(bodice, 50, 13, who.sleeve, wrap=True)
    for level, size in ((0.015, 0.012), (0.32, 0.009), (0.39, 0.012), (0.975, 0.013)):
        m.tube(lambda t, level=level: bodice(t, level), size, GOLD, 50, 5)
    m.bead((0, 0.324, -0.017), (0.163, 0.04, 0.141), IVORY, 20)
    m.bead((0, 0.292, -0.157), (0.058, 0.07, 0.023), GOLD, 14)
    m.bead((0, 0.292, -0.171), (0.039, 0.05, 0.021), who.fins, 12)
    m.bead((-0.012, 0.311, -0.189), 0.011, GLINT, 7)
    for i in range(10):
        x, y, z = bodice((i + 0.5) / 10, 0.032)
        m.bead((x, y - 0.012, z), 0.017, PEARL, 7)
    for side in (-1, 1):
        waving = side == who.side
        motion = WAVE if waving else REACH
        shoulder = (side * 0.138, 0.275, -0.011)
        elbow = (side * 0.373, 0.081 if waving else 0.231, -0.052)
        hand = (side * (0.469 if waving else 0.334), 0.427 if waving else 0.033, -0.184)
        arm = arch(shoulder, elbow, hand)
        m.bead(shoulder, (0.095, 0.094, 0.107), who.fins, 14)
        m.tube(arm, lambda t: 0.069 - 0.022 * t, who.sleeve, 14, 10, motion=motion)
        m.bead(arm(0.86), 0.061, GOLD, 10, motion=motion)
        m.bead(
            hand, (0.063, 0.074, 0.059), who.skin, 14, tilt=-side * 0.53, motion=motion
        )
        m.bead(
            add(hand, (-side * 0.051, 0.009, -0.026)), 0.030, who.skin, 9, motion=motion
        )


def tail(m: Mesh, who: Singer) -> None:
    side = who.side

    def center(v: float) -> Vec:
        return (
            side * (0.56 * v**2 - 0.105 * sin(pi * v)),
            0.058 - 0.795 * sin(v * 1.52),
            0.062 * v + 0.162 * v * v,
        )

    def body(u: float, v: float, extra: float = 0) -> Vec:
        angle = tau * u
        r = 0.063 + 0.137 * (1 - v) + 0.032 * sin(tau * v)
        r -= 0.083 * max(0, 1 - v / 0.14)
        bend = 1.52 * v**1.5
        x = (r + extra) * sin(angle)
        z = (0.92 * r + extra) * cos(angle)
        return add(center(v), (x * cos(bend), side * x * sin(bend), z))

    start = m.count
    m.patch(body, 32, 26, who.scales, wrap=True, motion=lambda u, v: v)
    for index in range(start, m.count):
        u, v = m.vertices[index * 16 + 6 : index * 16 + 8]
        shine = 0.24 * cos(tau * u) ** 4 + 0.67 * v**1.8
        tint(m, index, lerp(who.scales.rgb, who.fins.rgb, shine))

    # Stagger the rows so each scallop meets the middle of the one above.
    for row in range(7):

        def line_height(t: float, row=row) -> float:
            return 0.155 + 0.084 * row + 0.023 * cos(10 * tau * t + pi * row)

        m.tube(
            lambda t: body(t, line_height(t), 0.002),
            0.0055,
            who.fins if row % 3 else GOLD,
            80,
            4,
            motion=lambda u, v: line_height(v),
        )
    for v in (0.87, 0.922):
        m.tube(lambda t, v=v: body(t, v, 0.002), 0.009, GOLD, 22, 5, motion=v)
    m.bead(center(1), 0.066, who.scales, 12, motion=1)
    for tip in (-1, 1):
        # Two broad lobes curve away from the narrow tail stock. Each is
        # a closed, folded surface with a luminous leading edge.
        def lobe(u: float, v: float, tip=tip) -> Vec:
            a = tau * u
            width = 0.003 + (0.132 + 0.018 * tip) * sin(pi * v**0.83) ** 0.8
            along = v * (0.432 - 0.041 * tip)
            out = 0.128 * sin(pi * v) + (0.24 + 0.087 * tip) * v
            lateral = width * cos(a)
            return add(
                center(1),
                (
                    side * (along - lateral * 0.53),
                    tip * (out + lateral * 0.86),
                    v * 0.087 + 0.26 * width * sin(a) + 0.033 * sin(tau * v),
                ),
            )

        def fin_motion(u: float, v: float) -> float:
            return 1 + 0.5 * v

        start = m.count
        m.patch(lobe, 18, 19, who.fins, wrap=True, motion=fin_motion)
        for index in range(start, m.count):
            u, v = m.vertices[16 * index + 6 : 16 * index + 8]
            glow = 0.27 + 0.65 * v + 0.065 * cos(7 * tau * u)
            tint(m, index, lerp(who.scales.rgb, who.fins.rgb, glow))
        for u, color in ((0, GOLD), (0.60, who.fins), (0.73, PEARL), (0.86, who.fins)):
            m.tube(
                lambda t, u=u: lobe(u, t),
                0.007 if u == 0 else 0.004,
                color,
                19,
                5,
                motion=fin_motion,
            )
        m.bead(lobe(0, 0.99), 0.019, LIGHT, 7, motion=1.495)


def main() -> None:
    assets = Path(__file__).resolve().parents[1] / "assets"
    for who in (CORA, LILA):
        m = Mesh()
        face(m, who)
        hair(m, who)
        tunic(m, who)
        tail(m, who)
        with atomic_output(assets / f"{who.name}.mesh") as output:
            m.write(output, 24000)


if __name__ == "__main__":
    main()
