# /// script
# requires-python = ">=3.11"
# dependencies = ["numpy", "pillow", "scipy"]
# ///
"""Build a Y-up, degree-zero 3D Gaussian PLY from the supplied chalet photograph."""

import sys
from pathlib import Path

import numpy as np
from PIL import Image
from scipy.spatial.transform import Rotation

OUT = Path(__file__).resolve().parent
photo = (
    np.asarray(Image.open(sys.argv[1]).convert("RGB").resize((1536, 1024)), dtype=float)
    / 255
)
rng = np.random.default_rng(941)
records = []
step = 0.028
W, D, FLOOR, EAVE, RISE = 3.85, 2.85, 2.63, 4.45, 2.10
SPAN, LENGTH = 4.83, 3.77
SH = 0.28209479177387814


def sample(x, y):
    x, y = np.broadcast_arrays(np.clip(x, 0, 1534), np.clip(y, 0, 1022))
    i, j = x.astype(int), y.astype(int)
    a, b = (x - i)[..., None], (y - j)[..., None]
    return (1 - b) * ((1 - a) * photo[j, i] + a * photo[j, i + 1]) + b * (
        (1 - a) * photo[j + 1, i] + a * photo[j + 1, i + 1]
    )


def quad(corners):
    p = np.array(corners)

    def texture(u, v):
        q = (1 - v)[..., None] * ((1 - u)[..., None] * p[0] + u[..., None] * p[1]) + v[
            ..., None
        ] * ((1 - u)[..., None] * p[3] + u[..., None] * p[2])
        return sample(q[..., 0], q[..., 1])

    return texture


def vec(x, y, z):
    return np.stack(np.broadcast_arrays(x, y, z), axis=-1)


def unit(v):
    return v / np.maximum(1.0e-10, np.linalg.norm(v, axis=-1, keepdims=True))


def surface(position, color, width, height, *, mask=None, spacing=step):
    nx, ny = (
        max(2, int(np.ceil(width / spacing))),
        max(2, int(np.ceil(height / spacing))),
    )
    j, i = np.indices((ny, nx))
    u = ((i + 0.5 + rng.uniform(-0.10, 0.10, i.shape)) / nx).ravel()
    v = ((j + 0.5 + rng.uniform(-0.10, 0.10, j.shape)) / ny).ravel()
    if mask is not None:
        keep = mask(u, v)
        u, v = u[keep], v[keep]
    p = position(u, v)
    eps = 0.00005
    a = (position(u + eps, v) - position(u - eps, v)) / (2 * eps * nx)
    b = (position(u, v + eps) - position(u, v - eps)) / (2 * eps * ny)
    n = unit(np.cross(a, b))
    # Principal axes of the two tangents, also valid on skewed quads.
    t = 0.5 * np.arctan2(2 * (a * b).sum(1), (a * a).sum(1) - (b * b).sum(1))
    axis = a * np.cos(t)[:, None] + b * np.sin(t)[:, None]
    secondary = b * np.cos(t)[:, None] - a * np.sin(t)[:, None]
    basis = np.stack((unit(axis), unit(np.cross(n, axis)), n), axis=-1)
    ok = np.abs(np.linalg.det(basis)) > 0.9
    q = Rotation.from_matrix(basis[ok]).as_quat()[:, [3, 0, 1, 2]]
    radii = vec(
        0.68 * np.linalg.norm(axis, axis=1),
        0.68 * np.linalg.norm(secondary, axis=1),
        0.15 * spacing,
    )
    rgb = color(u, v)
    rows = np.column_stack(
        (
            p[ok],
            np.zeros((ok.sum(), 3)),
            (np.clip(rgb[ok], 0, 1) - 0.5) / SH,
            np.full(ok.sum(), 4.2),
            np.log(np.maximum(radii[ok], 0.0008)),
            q,
        )
    )
    records.append(rows.astype("<f4"))


def rectangle(p0, p1, p2, p3, tex, **kw):
    a, b, c, d = np.array([p0, p1, p2, p3], float)

    def point(u, v):
        return (1 - v)[:, None] * ((1 - u)[:, None] * a + u[:, None] * b) + v[
            :, None
        ] * ((1 - u)[:, None] * d + u[:, None] * c)

    surface(
        point,
        tex,
        max(np.linalg.norm(b - a), np.linalg.norm(c - d)),
        max(np.linalg.norm(d - a), np.linalg.norm(c - b)),
        **kw,
    )


def grain(u, v):
    return sample(776 + 35 * v, 744 + 106 * u)


def stone(u, v):
    return sample(456 + 84 * u, 702 + 155 * v)


def white(u, v):
    return sample(420 + 65 * u, 432 - 30 * u + 18 * v)


def timber(u, v):
    return sample(1009 + 60 * u, 517 + 24 * v)


def box(center, dims, front, other=grain, top=None, yaw=0):
    x, y, z = center
    dx, dy, dz = np.array(dims) / 2
    ca, sa = np.cos(yaw), np.sin(yaw)

    def pt(a, b, c):
        return (x + a * ca + c * sa, y + b, z - a * sa + c * ca)

    for a, b, c, d, paint in [
        ((-dx, -dy, dz), (dx, -dy, dz), (dx, dy, dz), (-dx, dy, dz), front),
        ((dx, -dy, -dz), (-dx, -dy, -dz), (-dx, dy, -dz), (dx, dy, -dz), other),
        ((-dx, -dy, -dz), (-dx, -dy, dz), (-dx, dy, dz), (-dx, dy, -dz), other),
        ((dx, -dy, dz), (dx, -dy, -dz), (dx, dy, -dz), (dx, dy, dz), other),
        ((-dx, dy, dz), (dx, dy, dz), (dx, dy, -dz), (-dx, dy, -dz), top or other),
        ((-dx, -dy, -dz), (dx, -dy, -dz), (dx, -dy, dz), (-dx, -dy, dz), other),
    ]:
        rectangle(*[pt(*p) for p in (a, b, c, d)], paint)


def ellipsoid(center, radii, tex, phase=0):
    x, y, z = center
    a, b, c = radii

    def shape(u, v):
        t = 2 * np.pi * u
        l = np.pi * (v - 0.5)
        k = 1 + 0.025 * np.sin(3 * t + phase) * np.cos(l) * np.cos(2 * l)
        return vec(
            x + a * np.cos(l) * np.cos(t) * k,
            y + b * np.sin(l) * k,
            z + c * np.cos(l) * np.sin(t) * k,
        )

    surface(shape, tex, 2 * np.pi * max(a, c), np.pi * max(a, b, c), spacing=0.033)


# Reproject the visible facade. Fill the strip concealed by the projecting balcony
# with wood so its photographed railing does not reappear behind the modeled one.
def front_color(u, v):
    px = 463 + 661 * u
    py = 903 + 8 * u - v
    rgb = sample(px, py)
    hidden = (px > 576) & (px < 1104) & (py > 535) & (py < 680)
    rgb[hidden] = timber((u[hidden] * 12) % 1, (py[hidden] / 67) % 1)
    base = (
        ((px < 722) & (py > 838))
        | ((px >= 718) & (px < 1010) & (py > 876))
        | ((px >= 1005) & (py > 865))
    )
    rgb[base] = stone((u[base] * 8) % 1, (py[base] / 127) % 1)
    return rgb


def gable(u):
    return EAVE + RISE * (1 - np.abs(2 * u - 1))


side_lower = quad([(340, 827), (458, 846), (458, 687), (340, 709)])
side_upper = quad([(322, 686), (459, 658), (459, 555), (322, 600)])
for sign in (1, -1):

    def face(u, v, sgn=sign):
        return vec(sgn * W * (2 * u - 1), v * gable(u), sgn * D)

    def paint(u, v, sgn=sign):
        h = v * gable(u)
        if sgn == 1:
            return front_color(u, h * 88.8)
        # Mirror adjoining patches to make continuous masonry and timber on the rear.
        mirror = lambda f: 1 - np.abs(f % 2 - 1)
        low = stone(mirror(u * 7.1), mirror(h * 0.66))
        boards = u * 29
        high = timber(mirror(boards * 0.5), mirror(h * 0.67))
        high *= (
            0.86
            + 0.13 * np.sin(np.floor(boards) * 23.1)
            - 0.19 * np.exp(-(((boards % 1) / 0.09) ** 2))
        )[:, None]
        return np.where((h < FLOOR)[:, None], low, high)

    surface(face, paint, 2 * W, EAVE + RISE)
    for bottom, top, tex in [(0, FLOOR, side_lower), (FLOOR, EAVE, side_upper)]:
        surface(
            lambda u, v, s=sign, y=bottom, h=top - bottom: vec(
                s * W, y + h * v, s * D * (1 - 2 * u)
            ),
            tex,
            2 * D,
            top - bottom,
        )


# The back has two ground-floor windows and one smaller loft window under the ridge.
rear_window = quad([(548, 803), (697, 803), (697, 697), (548, 697)])
for x, y, width, height in [
    (-1.92, 1.53, 1.60, 1.14),
    (1.92, 1.53, 1.60, 1.14),
    (0, 4.55, 1.19, 0.93),
]:
    box((x, y, -D - 0.07), (width, height, 0.14), rear_window, grain, yaw=np.pi)
    box(
        (x, y - height / 2 - 0.025, -D - 0.12),
        (width + 0.13, 0.10, 0.27),
        grain,
        grain,
        white,
    )
box((0, FLOOR, -D - 0.055), (2 * W + 0.14, 0.22, 0.17), grain, grain, yaw=np.pi)


# Ground floor glazing, shutters, door and window reveals sit proud of the masonry.
def front_patch(x0, y0, x1, y1, depth, extra=0.0):
    xx = lambda px: ((px - 463) / 661 * 2 - 1) * W
    yy = lambda py: (907 - py) / 88.8
    box(
        ((xx(x0) + xx(x1)) / 2, (yy(y0) + yy(y1)) / 2, D + depth / 2 + extra),
        (xx(x1) - xx(x0), yy(y0) - yy(y1), depth),
        quad([(x0, y1), (x1, y1), (x1, y0), (x0, y0)]),
        grain,
    )


for bounds in [
    (547, 697, 704, 804),
    (921, 701, 1081, 806),
    (759, 690, 903, 876),
    (612, 438, 800, 534),
    (824, 442, 1004, 550),
]:
    front_patch(*bounds, 0.095)
front_patch(728, 704, 756, 763, 0.18)
for x0, x1 in [(571, 721), (976, 1088)]:
    front_patch(x0, 791, x1, 836, 0.34)
    for j in range(5):
        x = ((x0 + (j + 0.56) * (x1 - x0) / 5 - 463) / 661 * 2 - 1) * W
        ellipsoid((x, 1.23 + 0.027 * np.sin(j), D + 0.21), (0.19, 0.11, 0.18), white, j)

# Balcony platform, carved balustrade, side returns and snow on its handrail.
bx0, bx1, bz0, bz1 = -2.15, 3.17, D - 0.02, D + 1.04
board = quad([(646, 645), (1097, 662), (1097, 640), (646, 624)])
box(
    ((bx0 + bx1) / 2, 2.87, (bz0 + bz1) / 2),
    (bx1 - bx0 + 0.18, 0.25, bz1 - bz0 + 0.12),
    board,
)
rail = quad([(647, 628), (1097, 641), (1097, 577), (647, 558)])


def balcony_rail(xa, xb, za, zb, tex):
    length = np.hypot(xb - xa, zb - za)

    def line(u, v):
        return vec(xa + (xb - xa) * u, 3.00 + 0.73 * v, za + (zb - za) * u)

    def cut(u, v):
        f = (u * round(length / 0.33)) % 1 - 0.5
        return (
            (
                abs(f)
                > 0.105
                * np.sin(np.pi * v) ** 1.7
                * (0.55 + 0.45 * np.cos(4 * np.pi * (v - 0.31)))
            )
            | (v < 0.09)
            | (v > 0.92)
        )

    surface(line, tex, length, 0.73, mask=cut, spacing=0.021)
    dx, dz = max(abs(xb - xa), 0.12), max(abs(zb - za), 0.12)
    for y, h in [(3.03, 0.085), (3.74, 0.105)]:
        box(((xa + xb) / 2, y, (za + zb) / 2), (dx + 0.055, h, dz + 0.055), grain)

    def snowrail(u, v):
        theta = np.pi * v
        return vec(
            xa + (xb - xa) * u + (zb - za) / length * 0.09 * np.cos(theta),
            3.79 + (0.065 + 0.028 * np.sin(13 * u) ** 2) * np.sin(theta),
            za + (zb - za) * u - (xb - xa) / length * 0.09 * np.cos(theta),
        )

    surface(snowrail, white, length, 0.32, spacing=0.023)


for xa, xb, za, zb, tex in [
    (bx0, bx1, bz1, bz1, rail),
    (bx0, bx0, bz0, bz1, quad([(580, 637), (647, 625), (647, 558), (580, 571)])),
    (bx1, bx1, bz1, bz0, rail),
]:
    balcony_rail(xa, xb, za, zb, tex)
for x in np.linspace(bx0 + 0.14, bx1 - 0.14, 5):
    box((x, 2.69, D + 0.48), (0.16, 0.18, 1.18), grain)
    box((x, 2.53, D + 0.19), (0.16, 0.17, 0.52), grain)


# Roof deck, fascia and rounded continuous snow cornices on the front and back gables.
def deck(x):
    return EAVE + RISE - RISE / W * (np.abs(x)) + 0.04


def snow_height(x, z):
    return (
        EAVE
        + RISE
        - RISE / W * (np.sqrt(x * x + 0.06) - 0.12)
        + 0.44
        + 0.035 * np.sin(2.4 * x + 0.6 * z)
        + 0.023 * np.sin(3 * z - 0.6 * x)
        + 0.012 * np.cos(4 * x + 1.6 * z)
    )


roof_photo = quad([(826, 250), (380, 512), (251, 494), (589, 329)])
for s in (-1, 1):

    def top(u, v, sgn=s):
        x = sgn * SPAN * u
        z = LENGTH * (1 - 2 * v)
        return vec(x, snow_height(x, z), z)

    def roof_tex(u, v, sgn=s):
        c = roof_photo(u, v)
        return np.clip(c * (1.035 if sgn == 1 else 1), 0, 1)

    surface(top, roof_tex, np.hypot(SPAN, RISE), 2 * LENGTH)
    surface(
        lambda u, v, s=s: vec(
            s * SPAN * u, deck(s * SPAN * u) - 0.10, LENGTH * (1 - 2 * v)
        ),
        timber,
        SPAN * 1.2,
        2 * LENGTH,
        spacing=0.04,
    )
    for d in (-1, 1):
        trim = quad(
            [(852, 320), (403, 552), (398, 535), (853, 297)]
            if s == -1
            else [(854, 320), (1241, 572), (1249, 555), (857, 297)]
        )
        surface(
            lambda u, v, s=s, d=d: vec(
                s * SPAN * u, deck(SPAN * u) - 0.19 + 0.25 * v, d * LENGTH
            ),
            trim,
            SPAN * 1.2,
            0.25,
            spacing=0.022,
        )

        def lip(u, v, s=s, d=d):
            x = s * SPAN * u
            theta = np.pi * v
            base = deck(x) + 0.035
            dh = snow_height(x, d * LENGTH) - base
            return vec(
                x,
                base + 0.5 * dh * (1 + np.cos(theta)),
                d * (LENGTH + 0.16 * np.sin(theta)),
            )

        edge = quad(
            [(852, 240), (389, 509), (380, 534), (853, 286)]
            if s == -1
            else [(849, 240), (1267, 513), (1257, 546), (855, 286)]
        )
        surface(lip, edge, SPAN * 1.2, 0.62, spacing=0.024)

    def eave(u, v, s=s):
        z = LENGTH * (1 - 2 * u)
        theta = np.pi * v
        base = deck(SPAN) - 0.035
        h = snow_height(s * SPAN, z) - base
        droop = 0.04 * (0.5 + 0.5 * np.cos(4 * z + 0.8)) ** 2
        return vec(
            s * (SPAN + (0.20 + droop) * np.sin(theta)),
            base + 0.5 * h * (1 + np.cos(theta)) - droop * np.sin(theta / 2),
            z,
        )

    surface(
        eave,
        lambda u, v: roof_photo(0.88 + 0.10 * v, u) * (0.98 - 0.07 * v[:, None]),
        2 * LENGTH,
        0.73,
    )
    for d in (-1, 1):

        def rounded_corner(u, v, s=s, d=d):
            phi = np.pi * u / 2
            theta = np.pi * v
            wave = 0.04 * (0.5 + 0.5 * np.cos(4 * d * LENGTH + 0.8)) ** 2
            edge_weight = np.cos(phi) ** 2
            base = deck(SPAN) + 0.035 - 0.07 * edge_weight
            h = snow_height(s * SPAN, d * LENGTH) - base
            return vec(
                s * (SPAN + (0.20 + wave) * np.sin(theta) * np.cos(phi)),
                base
                + 0.5 * h * (1 + np.cos(theta))
                - edge_weight * wave * np.sin(theta / 2),
                d * (LENGTH + 0.16 * np.sin(theta) * np.sin(phi)),
            )

        surface(rounded_corner, white, 0.35, 0.76, spacing=0.021)
    box((s * SPAN, deck(SPAN) - 0.09, 0), (0.14, 0.20, 2 * LENGTH), grain)
    for z in np.linspace(-D, D, 6):
        box((s * (W + 0.36), deck(W + 0.55) - 0.18, z), (0.78, 0.22, 0.18), grain)
for z in (-LENGTH, LENGTH):
    for x in [-3.7, -1.85, 0, 1.85, 3.7]:
        box((x, deck(x) - 0.20, z - np.sign(z) * 0.52), (0.24, 0.25, 1.07), grain)

# Chimney on the left slope: masonry shaft, open flue below the cap and a cushion of snow.
chimney = quad([(467, 341), (537, 322), (537, 283), (467, 289)])
cx, cz = -2.56, -1.40
bottom = deck(cx) - 0.62
height = 6.82 - bottom
for j in range(3):
    box(
        (cx, bottom + height * (j + 0.5) / 3, cz),
        (0.88, height / 3, 0.82),
        chimney,
        chimney,
    )
box((cx, 6.82, cz), (1.04, 0.14, 0.94), stone, stone)
soot = lambda u, v: timber(u, v) * 0.28
box((cx, 6.975, cz), (0.58, 0.22, 0.52), soot, soot)
for x in (-0.36, 0.36):
    for z in (-0.31, 0.31):
        box((cx + x, 6.96, cz + z), (0.12, 0.22, 0.12), stone, stone)
box((cx, 7.10, cz), (0.93, 0.14, 0.85), grain)
ellipsoid((cx, 7.17, cz), (0.72, 0.29, 0.68), white)

# Three snow-dusted entrance steps and a stack of cut firewood at the front.
for i in range(3):
    h = (3 - i) * 0.125
    box(
        (0.38, h / 2, D + 0.20 + i * 0.31),
        (2.19 + 0.20 * i, h, 0.48),
        stone,
        stone,
        white,
    )
endgrain = quad([(621, 901), (641, 901), (641, 882), (621, 882)])
for row in range(3):
    for j in range(5 - row):
        x = -2.82 + j * 0.28 + row * 0.14
        y = 0.165 + row * 0.245
        z = D + 0.42
        r = 0.15 + 0.012 * np.sin(j + row)
        bark = lambda u, v: grain(u, v) * 0.79
        surface(
            lambda u, v, x=x, y=y, r=r, z=z: vec(
                x + r * np.cos(2 * np.pi * u),
                y + r * np.sin(2 * np.pi * u),
                z + 0.63 * (v - 0.5),
            ),
            bark,
            2 * np.pi * r,
            0.63,
            spacing=0.025,
        )
        surface(
            lambda u, v, x=x, y=y, r=r, z=z: vec(
                x + (2 * u - 1) * r, y + (2 * v - 1) * r, z + 0.317
            ),
            endgrain,
            2 * r,
            2 * r,
            mask=lambda u, v: (2 * u - 1) ** 2 + (2 * v - 1) ** 2 < 1,
            spacing=0.019,
        )
for j in range(3):
    ellipsoid((-2.52 + j * 0.27, 0.83, D + 0.42), (0.27, 0.093, 0.39), white, j)

data = np.concatenate(records)
header = [
    "ply",
    "format binary_little_endian 1.0",
    "comment Y up. Front faces positive Z.",
    f"element vertex {len(data)}",
]
fields = [
    "x",
    "y",
    "z",
    "nx",
    "ny",
    "nz",
    "f_dc_0",
    "f_dc_1",
    "f_dc_2",
    "opacity",
    "scale_0",
    "scale_1",
    "scale_2",
    "rot_0",
    "rot_1",
    "rot_2",
    "rot_3",
]
header.extend("property float " + field for field in fields)
assert np.isfinite(data).all()
with (OUT / "Chalet.ply").open("wb") as f:
    f.write(("\n".join(header + ["end_header", ""])).encode("ascii"))
    data.tofile(f)
print(f"Saved {len(data):,} Gaussians")
