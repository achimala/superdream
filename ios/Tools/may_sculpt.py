"""Procedural May sculpt based on the supplied trainer and Emerald sprite references.

Primitive mesh builders adapted from the local Ridge sculpt (PR #43).
Coordinates in millimetres. No sprites, textures or models are embedded.
"""

import numpy as np
from math import cos, sin, pi

V = lambda *v: np.array(v, float)


def unit(v):
    return v / np.maximum(np.linalg.norm(v, axis=-1, keepdims=True), 1.0e-10)


def rot(x=0, y=0, z=0):
    a, b, c = np.radians([x, y, z])
    return (
        np.array([[cos(c), -sin(c), 0], [sin(c), cos(c), 0], [0, 0, 1]])
        @ np.array([[cos(b), 0, sin(b)], [0, 1, 0], [-sin(b), 0, cos(b)]])
        @ np.array([[1, 0, 0], [0, cos(a), -sin(a)], [0, sin(a), cos(a)]])
    )


def signed(x, e):
    return np.sign(x) * abs(x) ** e


parts = []
bone = "body"


def surf(color, p, cap=True):
    m, n, _ = p.shape
    i = np.arange((m - 1) * n)
    j = i // n * n + (i + 1) % n
    f = np.vstack([np.c_[i, j, j + n], np.c_[i, j + n, i + n]])
    if cap:
        t = np.arange(1, n - 1)
        f = np.vstack([f, np.c_[t * 0, t + 1, t], (m - 1) * n + np.c_[t * 0, t, t + 1]])
    parts.append((bone, color, p.reshape(-1, 3), f))


def loft(c, rows, n=20, e=1, r=None, o=(0, 0, 0)):
    a = 2 * pi * np.arange(n) / n
    rings = []
    for row in rows:
        y, w, d, x, z = (list(row) + [0, 0])[:5]
        rings.append(np.stack([x + w * signed(np.sin(a), e), y + a * 0, z + d * signed(np.cos(a), e)], 1))
    p = np.array(rings)
    if r is not None:
        p = p @ r.T
    surf(c, p + o)


def orb(c, o, b, n=14, k=9, e=1, r=None):
    w, h, d = b
    rows = [
        (h * signed(sin(t), e), w * cos(t) ** e, d * cos(t) ** e) for t in np.linspace(-1.535, 1.535, k)
    ]
    loft(c, rows, n, e, r, o)


def rod(c, a, b, width, n=10):
    a = np.array(a)
    b = np.array(b)
    y = unit(b - a)
    x = unit(np.cross(y, [0, 0, 1] if abs(y[2]) < 0.9 else [1, 0, 0]))
    z = np.cross(x, y)
    w, v = width if isinstance(width, tuple) else (width, width)
    loft(c, [(0, w, w), (np.linalg.norm(b - a), v, v)], n, r=np.array([x, y, z]).T, o=a)


def line(c, points, width, n=8):
    for a, b in zip(points, points[1:]):
        rod(c, a, b, width, n)
    for a in points[1:-1]:
        orb(c, a, [width] * 3, n, 5)


def spike(c, a, b, w, d):
    a = np.array(a)
    b = np.array(b)
    y = unit(b - a)
    x = unit(np.cross(y, [0, 0, 1] if abs(y[2]) < 0.87 else [0, 1, 0]))
    z = np.cross(x, y)
    L = np.linalg.norm(b - a)
    loft(
        c,
        [
            (-12, w * 0.66, d * 0.66),
            (L * 0.18, w, d),
            (L * 0.55, w * 0.65, d * 0.74),
            (L * 0.91, w * 0.18, d * 0.22),
            (L, 1, 1),
        ],
        10,
        0.83,
        np.array([x, y, z]).T,
        a,
    )


# Distinct light and shadow planes keep the outfit legible on a phone.
ink, navy, denim = "192037", "24334d", "374868"
skin, blush, tan = "ffca9e", "ff9878", "d97b56"
hair, chestnut, honey, shadow = "914f36", "ae6946", "d58a55", "58322e"
white, mint, ice = "fffcf0", "dbffbd", "a6d9cd"
jade, leaf, lime, pine = "15b961", "64e438", "bbff63", "08764c"
red, orange, wine, light = "ed343b", "ff5441", "a71f36", "ff8064"
gold = "ffe377"

bone = "head"
# Soft triangular chin, rounded cheeks and a swept bob.
loft(
    skin,
    [
        (937, 26, 28, 0, 66),
        (954, 84, 76, 0, 51),
        (998, 146, 122, 0, 36),
        (1049, 183, 166, 0, 18),
        (1120, 199, 186),
        (1190, 196, 180),
        (1280, 166, 149),
        (1337, 70, 75),
    ],
    36,
    0.95,
)
loft(
    shadow,
    [
        (913, 118, 66, 0, -128),
        (957, 196, 104, 0, -116),
        (1081, 228, 162, 0, -67),
        (1200, 220, 186, 0, -48),
        (1283, 200, 163, 0, -39),
        (1372, 110, 98),
    ],
    32,
)
loft(
    hair,
    [
        (928, 125, 70, 0, -134),
        (981, 206, 125, 0, -113),
        (1096, 236, 168, 0, -76),
        (1206, 228, 194, 0, -51),
        (1290, 206, 175, 0, -42),
        (1378, 120, 105),
    ],
    32,
)
for s in (-1, 1):
    orb(skin, (s * 193, 1065, 13), (36, 48, 30))
    orb(tan, (s * 203, 1067, 33), (15, 22, 10))
    # Bob turns out beside the cheek and splits into curled ends.
    for j in range(3):
        z = 80 - j * 93
        strand = [
            (935 + 16 * j, 3, 5, s * (241 - j * 16), z - 27),
            (956 + 14 * j, 49, 32, s * (253 - j * 13), z - 12),
            (984 + 10 * j, 66, 50, s * (271 - j * 14), z),
            (1028, 69, 67, s * (260 - j * 10), z),
            (1090, 59, 68, s * (217 - j * 5), z + 2),
            (1164, 34, 41, s * (178 - j * 5), z - 7),
            (1212, 19, 29, s * (157 - j * 6), z - 17),
        ]
        loft([chestnut, hair, hair][j], strand, 18)
        spike(
            shadow, (s * (268 - j * 13), 994, z - 27), (s * (223 - j * 15), 923 + 15 * j, z - 53), 38, 29
        )
    spike(honey, (s * 235, 1073, 138), (s * 286, 1007, 144), 8, 4)
    # Blue irises, dark upper lids and paired catchlights.
    r = rot(y=s * 19, z=s * 3)
    o = V(s * 85, 1096, 171)

    def eye(c, p, b):
        orb(c, o + r @ p, b, 16, 10, 1, r)

    eye(ink, [0, 4, 0], [44, 64, 14])
    eye(white, [0, -2, 2], [42, 59, 15])
    eye(ink, [-s * 5, 1, 13], [27, 52, 10])
    eye("3489bd", [-s * 5, -7, 17], [23, 42, 9])
    eye("153961", [-s * 5, 9, 21], [18, 33, 7])
    eye("72deff", [-s * 5, -32, 23], [14, 9, 5])
    eye(white, [-s * 5 - 7, 25, 28], [9, 13, 4])
    eye(white, [-s * 5 + 10, -12, 28], [4, 5, 3])
    spike(ink, (s * 114, 1140, 165), (s * 141, 1158, 151), 9, 7)
    line(shadow, [(s * 45, 1162, 184), (s * 79, 1179, 174), (s * 119, 1180, 151)], 5)
    orb(blush, (s * 133, 1048, 142), (20, 6, 4), 12, 7, 1, rot(y=s * 40))
orb(skin, (0, 1064, 184), (8, 9, 10), 10, 7)
line(
    "893537", [(-42, 1026, 175), (-26, 1019, 176), (0, 1016, 178), (25, 1020, 177), (43, 1031, 176)], 3.8
)

# Centre-parted fringe and tapered temple locks.
for s in (-1, 1):
    loft(
        chestnut,
        [
            (1093, 2, 2, s * 159, 144),
            (1148, 26, 24, s * 138, 148),
            (1192, 53, 31, s * 104, 153),
            (1221, 67, 30, s * 77, 156),
            (1275, 75, 32, s * 75, 101),
            (1348, 53, 35, s * 86, 95),
        ],
        20,
    )
    spike(hair, (s * 32, 1222, 186), (s * 120, 1167, 164), 25, 17)
    spike(chestnut, (s * 32, 1224, 194), (s * 111, 1178, 174), 18, 13)
    spike(honey, (s * 70, 1212, 186), (s * 148, 1181, 169), 9, 4)
    spike(hair, (s * 159, 1190, 91), (s * 173, 1034, 105), 42, 32)
# Emerald bandanna, piping and the two leaf-like tied ends.
loft(
    jade,
    [
        (1223, 230, 212, 0, -24),
        (1240, 246, 243, 0, -30),
        (1314, 244, 237, 0, -33),
        (1379, 198, 200, 0, -41),
        (1426, 142, 147, 0, -47),
        (1451, 65, 68, 0, -48),
        (1458, 2, 2, 0, -48),
    ],
    36,
)


def trim(c, rows):
    a = np.arange(48) * pi / 24
    rings = []
    for y, w, d in rows:
        rings.append(
            np.stack([w * np.sin(a), y + 39 * np.cos(a) + 9 * np.cos(2 * a), -23 + d * np.cos(a)], 1)
        )
    surf(c, np.array(rings), False)


trim(pine, [(1168, 242, 238), (1182, 251, 244), (1265, 263, 266), (1276, 259, 262)])
trim(leaf, [(1176, 253, 248), (1190, 258, 253), (1251, 267, 269), (1269, 264, 267)])
trim(lime, [(1179, 256, 251), (1186, 259, 254)])
orb(white, (-8, 1267, 235), (86, 62, 15), 26, 14, 0.91, rot(z=24))
orb(jade, (-8, 1269, 246), (53, 38, 10), 22, 10, 0.88, rot(z=24))
orb(white, (-8, 1270, 256), (20, 15, 6), 18, 8)
orb(pine, (0, 1255, -248), (63, 60, 55))
for s in (-1, 1):
    base = V(s * 23, 1268, -251)
    r = rot(x=-26, y=s * 12, z=-s * 58)
    loft(leaf, [(0, 24, 17), (58, 57, 31), (179, 75, 39), (265, 53, 24), (341, 4, 3)], 18, 0.83, r, base)
    loft(
        jade,
        [(5, 14, 9, 0, 16), (68, 36, 13, 0, 24), (160, 28, 12, 0, 34), (263, 1, 1, 0, 12)],
        14,
        1,
        r,
        base,
    )

bone = "body"
loft(skin, [(836, 72, 70), (983, 66, 73)])
loft(navy, [(468, 143, 94), (529, 169, 113), (574, 156, 97)], 22, 0.83)
loft(
    wine,
    [
        (455, 211, 149),
        (478, 207, 150),
        (606, 141, 108),
        (697, 133, 103),
        (824, 176, 115),
        (865, 164, 103),
        (898, 80, 74),
    ],
    26,
    0.9,
)
loft(
    red,
    [
        (469, 211, 153),
        (517, 191, 139),
        (621, 143, 112),
        (705, 141, 111),
        (819, 181, 122),
        (867, 167, 108),
        (898, 89, 80),
    ],
    26,
    0.9,
)
loft(white, [(460, 212, 153), (473, 213, 154)], 26, 0.9)
loft(navy, [(844, 102, 90), (880, 117, 107), (939, 132, 110)], 22)
loft(denim, [(929, 130, 110), (946, 134, 115)], 22)
line(
    white,
    [
        (0, 470, 154),
        (0, 534, 138),
        (0, 635, 114),
        (0, 706, 113),
        (0, 817, 124),
        (0, 870, 109),
        (0, 938, 116),
    ],
    6,
)
rod(gold, (0, 861, 116), (0, 897, 117), 9)
for s in (-1, 1):
    orb(wine, (s * 136, 673, -1), (27, 91, 79), 16, 10, 0.72)
# Lime waist belt, off-centre buckle and a pouch on the back.
loft(pine, [(542, 183, 136), (600, 161, 125)], 26, 0.81, rot(z=6), V(60, 0, 0))
loft(leaf, [(550, 185, 138), (594, 166, 126)], 26, 0.81, rot(z=6), V(60, 0, 0))
orb(pine, (12, 573, 131), (45, 32, 12), 14, 9, 0.48)
orb(lime, (12, 573, 140), (35, 23, 10), 14, 9, 0.45)
orb(white, (12, 573, 150), (18, 15, 5))
orb(pine, (-38, 573, -141), (153, 103, 71), 20, 12, 0.64, rot(z=7))
orb(leaf, (-38, 576, -149), (149, 99, 68), 20, 12, 0.66, rot(z=7))
orb(jade, (-36, 569, -188), (127, 67, 38), 20, 10, 0.6, rot(z=7))
line(pine, [(-139, 580, -219), (-53, 595, -227), (57, 607, -220)], 5)
rod(gold, (44, 603, -225), (48, 574, -228), 8)

for s in (-1, 1):
    bone = "arm" + str(s)
    loft(red, [(-135, 65, 63), (-93, 70, 70), (-38, 77, 76), (6, 68, 64), (35, 46, 48), (47, 21, 21)], 16)
    loft(wine, [(-143, 66, 65), (-127, 68, 68)], 16)
    loft(skin, [(-186, 44, 44), (-110, 52, 53)], 14)
    orb(skin, (0, -175, 0), (47, 50, 48))
    bone = "fore" + str(s)
    loft(skin, [(-183, 36, 38), (-56, 47, 50), (0, 45, 46), (12, 34, 34)], 14)
    loft(white, [(-182, 52, 53), (-166, 53, 54), (-103, 50, 50), (-94, 56, 56)], 16)
    loft(ice, [(-165, 54, 55), (-149, 55, 56)], 16)
    orb(navy, (0, -207, 0), (54, 64, 57), 14, 10, 0.82)
    orb(denim, (s * 20, -206, 0), (41, 43, 59), 14, 9, 0.76)
    for j in range(4):
        orb(ink, (-8, -243, 35 - j * 24), (34, 30 - (j == 3) * 9, 16), 10, 7)
    orb(ink, (-s * 36, -210, 41), (24, 38, 23), 12, 8, 0.95, rot(x=20))
    bone = "thigh" + str(s)
    loft(navy, [(-171, 83, 86), (-93, 82, 82), (-43, 65, 56), (20, 63, 59)], 18, 0.8)
    loft(ink, [(-177, 86, 88), (-159, 86, 90)], 18, 0.81)
    orb(denim, (s * 82, -102, 3), (10, 58, 39), 12, 8, 0.55)
    loft(skin, [(-235, 59, 64), (-163, 73, 73)], 16)
    bone = "shin" + str(s)
    loft(skin, [(-166, 43, 49), (-68, 57, 58), (-12, 60, 63), (14, 56, 58), (36, 39, 39)], 16)
    loft(ink, [(-193, 49, 53), (-140, 57, 59), (-103, 59, 64)], 16)
    loft(navy, [(-111, 61, 65), (-91, 62, 64)], 16)
    bone = "shoe" + str(s)
    loft(ink, [(-86, 70, 115, 0, 34), (-74, 79, 129, 0, 32), (-48, 83, 129, 0, 32)], 20, 0.72)
    loft(white, [(-68, 81, 132, 0, 32), (-44, 84, 134, 0, 32), (-32, 80, 129, 0, 32)], 20, 0.72)
    loft(
        red,
        [(-37, 81, 129, 0, 32), (-6, 80, 120, 0, 27), (10, 75, 92, 0, 8), (39, 64, 73, 0, -5)],
        20,
        0.75,
    )
    loft(wine, [(17, 70, 74, 0, -3), (41, 71, 75, 0, -4)], 16)
    orb(ink, (0, -22, 115), (73, 28, 51), 16, 8, 0.8)
    for j in range(2):
        rod(mint, (-44, 21 - j * 12, 83 + j * 18), (44, 21 - j * 12, 83 + j * 18), 8)
