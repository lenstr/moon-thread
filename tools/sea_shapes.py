"""Anatomical surfaces shared by the small animals. The nose points down -Z."""

from collections.abc import Callable, Sequence
from math import atan2, cos, pi, sin, sqrt, tau

from characters import (
    EYE,
    GLINT,
    IVORY,
    Mesh,
    Paint,
    Surface,
    Vec,
    add,
    arch,
    lerp,
    line,
)

NAVY = Paint(0x132A56)
MILK = Paint(0xFFF6DB)
AQUA = Paint(0x2BBFC8)
SUN = Paint(0xFFBD27)
CORAL = Paint(0xF46954)
INK = Paint(0x252044)
BUBBLE = Paint(0xA7F2FF, 3, glow=1.6)
SIDES = (-1, 1)
TURQUOISE = Paint(0x24E2F8)
LAGOON = Paint(0x5DDCA8)
AMBER = Paint(0xFFAB54)
IRIS_BLUE = Paint(0x6EABFF)
VIOLET = Paint(0xDB8DFF)
# Motion groups in wildlife_skin. Eyelids store a displacement in UV and
# the fractional part of the weight, so they also work on tilted heads.
EYELID = 6.0
SHIMMER = 5.0

# Cross sections run from the nose to the tail. Each gives z, x and y radii
# and the height of the spine. Extra rings control lips and the tail stock.
type Section = tuple[float, float, float, float]
type Markings = Callable[[float, float, float], Paint]


def smooth(t: float) -> float:
    x = max(0.0, min(1.0, t))
    return x * x * (3 - 2 * x)


def coat(mesh: Mesh, first: int, markings: Markings) -> None:
    data = mesh.vertices
    for i in range(first * 16, len(data), 16):
        paint = markings(data[i], data[i + 1], data[i + 2])
        data[i + 8], data[i + 9], data[i + 10] = paint.rgb
        data[i + 12] = paint.material
        data[i + 14] = paint.glow


def torso(
    m: Mesh,
    rings: Sequence[Section],
    paint: Paint,
    *,
    belly: Paint | None = None,
    marks: Markings | None = None,
    stroke: float = 1.0,
    sides: int = 40,
    steps: int = 7,
    texture: float = -1,
) -> Surface:
    """Interpolate curved profiles, allowing an asymmetric forehead and belly."""
    count = len(rings) - 1

    def profile(v: float, field: int) -> float:
        i = min(count - 1, int(v * count))
        t = v * count - i
        a, b = rings[i][field], rings[i + 1][field]
        before = (b - rings[max(0, i - 1)][field]) * 0.5
        after = (rings[min(i + 2, count)][field] - a) * 0.5
        slope = (1 - t) * before - t * after
        return a + (b - a) * smooth(t) + slope * t * (1 - t)

    def skin(u: float, v: float) -> Vec:
        a = tau * u
        return (
            max(0.001, profile(v, 1)) * cos(a),
            profile(v, 3) + max(0.001, profile(v, 2)) * sin(a),
            profile(v, 0),
        )

    start = m.count
    m.patch(
        skin,
        sides,
        count * steps,
        paint,
        wrap=True,
        motion=lambda u, v: stroke * smooth((profile(v, 0) - 0.06) / 0.84),
    )
    # Close both ends. The forward face is visible when a swimmer turns
    # towards the lens, even on models with a very narrow snout.
    for sign, (z, rx, ry, y) in ((-1, rings[0]), (1, rings[-1])):

        def cap(
            u: float,
            v: float,
            z: float = z,
            x_radius: float = rx,
            y_radius: float = ry,
            center: float = y,
            side: int = sign,
        ) -> Vec:
            angle = tau * u
            arc = pi * 0.5 * 0.999 * v
            r = cos(arc)
            bulge = 0.18 * min(x_radius, y_radius)
            return (
                x_radius * cos(angle) * r,
                center + y_radius * sin(angle) * r,
                z + side * bulge * sin(arc),
            )

        m.patch(
            cap,
            sides,
            3,
            paint,
            wrap=True,
            flip=sign < 0,
            motion=stroke * smooth((z - 0.06) / 0.84),
        )
    if marks:
        coat(m, start, marks)
    elif belly:
        coat(m, start, lambda x, y, z: belly if y < -0.07 + 0.035 * z else paint)
    for k in range(start * 16, len(m.vertices), 16):
        if m.vertices[k + 12] in (0, 1):
            m.vertices[k + 14] = texture
    return skin


def blade(
    m: Mesh,
    fore: Vec,
    rear: Vec,
    tip: Vec,
    paint: Paint,
    *,
    bow: Vec = (0, 0, 0),
    motion: float = 0,
    start: float = 0,
    rays: bool = False,
) -> None:
    """A cupped fin. Vary thickness and the trailing edge instead of using flat triangles."""

    def surface(u: float, v: float) -> Vec:
        root = lerp(fore, rear, u)
        t = v * 0.996
        position = lerp(root, tip, t)
        bend = sin(t * 3.141593) * (0.65 + 1.45 * u)
        return add(position, (bow[0] * bend, bow[1] * bend, bow[2] * bend))

    def weight(u: float, v: float) -> float:
        return start + (motion - start) * smooth(v)

    m.patch(surface, 12, 12, paint, motion=weight)
    for edge in (0.0, 1.0):
        m.tube(
            lambda t, edge=edge: surface(edge, t),
            lambda t: 0.014 - 0.008 * t,
            paint,
            14,
            6,
            motion=weight,
        )
    if rays:
        for i in range(1, 5):

            def rib(t: float, u: float = i / 5) -> Vec:
                return surface(u, t * 0.88)

            m.tube(
                rib,
                lambda v: 0.008 - 0.005 * v,
                MILK,
                7,
                4,
                motion=lambda u, v: weight(u, v * 0.88),
            )


def tail(
    m: Mesh,
    z: float,
    span: float,
    length: float,
    color: Paint,
    *,
    flat: bool = False,
    fork: float = 0.46,
    hinge: float = 0.06,
) -> None:
    """A forked caudal fin, horizontal for cetaceans and vertical for fish."""
    direction = -1.0 if flat else 1.0

    def fan(u: float, v: float) -> Vec:
        s = 2 * u - 1
        edge = 1 - fork * (1 - s * s)
        end = z + length * (v * edge + abs(s) ** 1.45 * 0.90 * (1 - v))
        lateral = s * span * (0.96 + 0.055 * v)
        curve = 0.038 * sin(3.141593 * v) * (1 - s * s)
        return (lateral, curve, end) if flat else (curve, lateral, end)

    first = m.count
    m.patch(fan, 36, 10, color)
    m.tube(lambda t: fan(t, 0), 0.021, color, 32, 7)
    m.tube(lambda t: fan(t, 1), 0.011, MILK, 32, 6)
    for i in range(1, 16):
        m.tube(
            lambda t, u=i / 16: fan(u, t * 0.89),
            lambda t: 0.0065 - 0.004 * t,
            MILK,
            6,
            4,
        )
    # Continue the backbone's bend through both the membrane and each ray.
    for k in range(first * 16, len(m.vertices), 16):
        m.vertices[k + 13] = direction * smooth(
            (m.vertices[k + 2] - hinge) / (0.90 - hinge)
        )


def eyes(
    m: Mesh,
    x: float,
    y: float,
    z: float,
    radius: float,
    *,
    front: float = 0.48,
    iris: Paint = TURQUOISE,
    rim: Paint = IVORY,
    blink: bool = False,
    tilt: float = 0,
) -> None:
    """Glazed irises, a dark pupil and the two reflections also used for Lumi."""
    norm = sqrt(front * front + (1 - front) ** 2)
    for side in SIDES:
        start_eye = m.count
        nx = side * (1 - front) / norm
        nz = -front / norm
        angle = atan2(nx, -nz)

        def place(
            across: float,
            up: float,
            depth: float,
            side: int = side,
            nx: float = nx,
            nz: float = nz,
        ) -> Vec:
            return (
                side * x + radius * (nx * depth - nz * across),
                y + radius * up,
                z + radius * (nz * depth + nx * across),
            )

        def lens(w: float, h: float, d: float) -> Vec:
            return (w * radius, h * radius, d * radius)

        m.bead(place(0, 0, 0), lens(1.02, 1.08, 0.64), rim, 22, yaw=angle)
        m.bead(place(0, 0.01, 0.26), lens(0.969, 1.01, 0.50), INK, 22, yaw=angle)
        start = m.count
        m.bead(
            place(0, -0.045, 0.39),
            lens(0.86, 0.917, 0.45),
            Paint(0x09758F, 5),
            24,
            yaw=angle,
        )
        for k in range(start * 16, len(m.vertices), 16):
            low = smooth((y - m.vertices[k + 1]) / radius + 0.22)
            r, g, b = lerp(INK.rgb, iris.rgb, 0.15 + 0.85 * low)
            m.vertices[k + 8], m.vertices[k + 9], m.vertices[k + 10] = r, g, b
        m.bead(place(0, 0.14, 0.62), lens(0.619, 0.68, 0.28), EYE, 20, yaw=angle)
        m.bead(
            place(-0.26, 0.41, 0.88), lens(0.237, 0.264, 0.098), GLINT, 12, yaw=angle
        )
        m.bead(place(0.31, -0.23, 0.86), lens(0.091, 0.106, 0.066), IVORY, 9, yaw=angle)
        for j in range(4):
            a = (j - 1.5) * 0.28
            spot(
                m, place(0.659 * sin(a), -0.69 * cos(a), 0.699), 0.045 * radius, BUBBLE
            )
        data = m.vertices
        for i in range(start_eye * 16, len(data), 16):
            if blink:
                # All six layers meet at the same gently curved lash line.
                across = (nx * (data[i + 2] - z) - nz * (data[i] - x * side)) / radius
                lid = y + radius * (0.13 * across**2 - 0.016)
                data[i + 6] = 0.0
                data[i + 7] = 0.96 * (data[i + 1] - lid)
                data[i + 13] = EYELID
            if tilt:
                for k, cy, cz in ((i, y, z), (i + 3, 0, 0)):
                    dy, dz = data[k + 1] - cy, data[k + 2] - cz
                    data[k + 1] = cy + dy * cos(tilt) - dz * sin(tilt)
                    data[k + 2] = cz + dz * cos(tilt) + dy * sin(tilt)


def smile(
    m: Mesh, center: Vec, width: float, depth: float = 0, color: Paint = INK
) -> None:
    x, y, z = center
    a = (x - width, y, z + depth)
    b = (x + width, y, z + depth)
    m.tube(arch(a, (x, y - 0.76 * width, z - depth), b), 0.013, color, 16, 7)


def spot(m: Mesh, at: Vec, radius: float, color: Paint, *, weight: float = 0) -> None:
    m.bead(at, radius, color, 7, motion=weight)


def barb(
    m: Mesh, start: Vec, end: Vec, size: float, color: Paint, *, wave: float = 0
) -> None:
    m.tube(
        line(start, end), lambda t: size * (1.0 - 0.955 * t), color, 5, 6, motion=wave
    )


def feeler(
    m: Mesh, start: Vec, bend: Vec, end: Vec, color: Paint, width: float = 0.024
) -> None:
    m.tube(
        arch(start, bend, end),
        lambda t: width * (1 - 0.84 * t),
        color,
        12,
        5,
        motion=lambda u, v: 2 + 0.76 * v * v,
    )
