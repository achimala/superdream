"""Bake May on the trainer skeleton and motion curves adapted from Ridge (#43)."""

import json
from math import cos, sin, pi, sqrt

from PIL import Image
import numpy as np

import may_sculpt as sculpt
from may_sculpt import V, unit, rot, parts, rod, orb, ink, orange, jade


def joint(a, b, direction):
    y = unit(a - b)
    x = unit(np.cross(y, direction))
    return np.column_stack((x, y, np.cross(x, y)))


def bend(a, b, pole, L, M):
    v = b - a
    d = np.linalg.norm(v)
    axis = v / d
    k = np.clip((L**2 - M**2 + d**2) / (2 * d), 0.24 * d, 0.74 * d)
    return a + axis * k + unit(pole - axis * np.dot(axis, pole)) * sqrt(max(0, L * L - k * k))


def pose(mode, i, pedals):
    phase = (i - 1) * pi / 6 if i else 0
    walk = mode == 0 and i > 0
    fish = mode == 137
    call = mode == 3
    bike = mode in (1, 63)
    swim = mode in (2, 111)
    battle = mode == 410
    ride = 1 if i == 0 else [0, 0.08, 0.42, 0.8, 1][min(i - 1, 4)]
    if mode == 111:
        ride = 1
    swing = cos(phase) if walk else 0
    h = 526 - (22 * swing**2 if walk else 0)
    yaw = 6 * swing
    lean = 4 if walk else 0
    shift = 0
    if battle:
        yaw = [-14, -18, -28, -48, -60, -20, 22, 47, 51, 48, 37, 29, 25][i]
        lean = [0, 5, 8, 7, -8, -6, 11, 26, 28, 21, 15, 7, 5][i]
        h = 497 - 17 * abs(sin(i * pi / 6))
    if bike:
        h += ride * 154
        lean = ride * (24 if mode == 1 else 19)
        shift = -161 * ride
    if swim:
        h += ride * 100
        lean = ride * (8 + 3 * cos(phase))
    if call:
        yaw = -18 * sin(phase * 0.5)
    if fish:
        yaw = -14
        lean = 5 - 11 * (i == 1)
    spine = rot(x=lean, y=yaw)
    pelvis = V(0, h, shift)
    p = {"body": (pelvis - spine @ V(0, 526, 0), spine)}
    neck = pelvis + spine @ V(0, 410, 0)
    head = rot(x=lean * 0.24, y=yaw * 0.28, z=1.6 * swing)
    p["head"] = (neck - head @ V(0, 936, 0), head)
    for s in (-1, 1):
        label = str(s)
        hip = pelvis + V(s * 90, 0, 0)
        t = phase + (pi if s < 0 else 0)
        foot = V(s * 110, 86, 0)
        footangle = 0
        if walk:
            raiseby = max(0, -sin(t))
            foot = V(s * 94, 86 + 110 * raiseby, 148 * cos(t))
            footangle = 28 * raiseby - 5 * cos(t)
        if battle:
            foot = V(s * 177, 86, s * (75 + 9 * min(8, i)))
        if swim:
            foot = foot * (1 - ride) + ride * V(s * 255, 294 + 18 * sin(phase), 71)
            footangle = 22 * ride
        if bike:
            v = pedals[mode][i, s > 0 and 1 or 0]
            foot = foot * (1 - ride) + ride * (v + V(0, 88, -35))
        knee = bend(hip, foot, V(s * (0.55 if swim else 0.14), 0, 1), 235, 209)
        for b, a, end, L in [("thigh", hip, knee, 235), ("shin", knee, foot, 209)]:
            r = joint(a, end, V(0, 0, 1) if abs((a - end)[1]) > 55 else V(0, -1, 0))
            if b == "thigh":
                y = unit(a - end)
                z = unit(np.cross(V(1, 0, 0), y))
                r = np.column_stack((np.cross(y, z), y, z))
            r[:, 1] *= np.linalg.norm(end - a) / L
            p[b + label] = (a, r)
        p["shoe" + label] = (foot, rot(x=footangle, y=s * 9 if not bike else 0))
        sh = pelvis + spine @ V(s * 185, 309, 0)
        palm = sh + V(s * 62, -374, 42 - s * 174 * swing)
        if walk:
            palm[1] += 60 * swing**2
        if battle:
            if s == -1:
                palm = pelvis + V(
                    *[
                        (-287, 503, 317),
                        (-298, 443, 297),
                        (-397, 417, 193),
                        (-486, 444, 8),
                        (-436, 596, -244),
                        (-372, 785, 29),
                        (-167, 756, 436),
                        (142, 490, 517),
                        (294, 314, 441),
                        (272, 240, 385),
                        (159, 169, 348),
                        (-39, 89, 292),
                        (-134, 58, 224),
                    ][i]
                )
            else:
                palm = sh + V(113, -295, 135) + V(13, 183, 138) * sin(i * 0.46)
        if bike:
            palm = palm * (1 - ride) + ride * V(
                s * (165 if mode == 1 else 180), 720 if mode == 1 else 798, 319 if mode == 1 else 281
            )
        if swim:
            palm = (1 - ride) * palm + ride * V(s * 227, 637, 305 + 19 * sin(phase))
        if call and s < 0:
            a = [0, 0.18, 0.42, 0.79, 0.96, 1, 1, 0.97, 0.95, 0.8, 0.55, 0.31, 0.06][i]
            palm = sh + V(-71, -365 * cos(a * 1.94), 355 * sin(a * 1.94) + 30)
        if fish:
            tip = V(-266, 1331, 999) if i == 1 else V(-231, 937, 1224)
            anchor = V(-116, 841, 333) if i == 1 else V(-116, 705, 345)
            palm = anchor - s * unit(tip - anchor) * 68
            if s < 0:
                p["rod"] = (
                    anchor,
                    joint(tip, anchor, V(1, 0, 0)) @ np.diag([1, np.linalg.norm(tip - anchor) / 900, 1]),
                )
        elbow = bend(sh, palm, V(s * 0.68, -0.8, -1), 188, 215)
        for b, a, end, L in [("arm", sh, elbow, 178), ("fore", elbow, palm, 211)]:
            y = unit(a - end)
            z = unit(np.cross(V(1, 0, 0), y))
            r = np.column_stack((np.cross(y, z), y, z))
            r[:, 1] *= np.linalg.norm(end - a) / L
            p[b + label] = (a, r)
        if s < 0:
            grip = (palm + unit(palm - elbow) * 31 + V(0, 12, 34)) * 0.001
    return p, grip


def pedal_tracks(base):
    """Read the local base bicycle geometry to align the original rider."""
    pedals = {}
    for mode in (1, 63):
        _, raw, bike = bicycle(base, mode)
        vs = (
            np.frombuffer(raw, "<i2", bike["stride"] * bike["poses"] // 2, bike["vertex"]).reshape(
                bike["poses"], -1, 10
            )[:, :, :3]
            / 0.768
        )
        masks = [(vs[0, :, 0] * side > 80) & (vs[0, :, 1] < 470) for side in (-1, 1)]
        if any(not mask.any() for mask in masks):
            raise ValueError(f"No bicycle pedal geometry in slot {mode}")
        pedals[mode] = np.array([[pose[mask].mean(0) for mask in masks] for pose in vs])
    return pedals


def bicycle(base, mode):
    folder = base / "humans" / str({1: 90, 63: 91}[mode])
    scene = json.loads((folder / "scene.json").read_text())
    raw = (folder / "scene.bin").read_bytes()
    bike = scene["chunks"][-1].copy()
    if (
        len(raw) != scene["bytes"]
        or bike["tex"] != 0
        or bike["actor"] != 1
        or bike["poses"] != 19
        or bike["stride"] % 20
        or bike.get("skin") is not None
        or bike["start"] != bike["vertex"] + bike["poses"] * bike["stride"]
        or bike["start"] + 4 * bike["count"] != len(raw)
    ):
        raise ValueError(f"Unsupported local bicycle geometry in slot {mode}")
    return scene, raw, bike


sculpt.bone = "rod"
rod(ink, (0, -167, 0), (0, 155, 0), 15)
rod(orange, (0, 151, 0), (0, 898, 0), (12, 4))
for j in range(5):
    rod(ink, (0, 150 + j * 183, 0), (0, 164 + j * 183, 0), 13 - j * 1.5)
orb(jade, (0, -34, 41), (34, 48, 41))


def bake(mode, pedals=None):
    order = list(dict.fromkeys(b for b, *_ in parts if b != "rod" or mode == 137))
    attrs = []
    faces = []
    ofs = 0
    groups = []
    for b in order:
        start = ofs
        for key, color, v, f in parts:
            if b != key:
                continue
            attrs.extend([tuple(bytes.fromhex(color))] * len(v))
            faces.append(f + ofs)
            ofs += len(v)
        groups.append((b, np.vstack([v for key, _, v, f in parts if key == b]), slice(start, ofs)))
    triangles = np.vstack(faces).astype("<u4")
    colors = np.array(attrs, np.uint8)
    atlas, inds = np.unique(colors, axis=0, return_inverse=True)
    uv = (np.c_[inds % 8, inds // 8] * 128 + 64).astype("<i2")
    pixels = np.zeros((8, 8, 3), np.uint8)
    pixels.reshape(-1, 3)[: len(atlas)] = atlas
    texture = Image.fromarray(pixels.repeat(64, 0).repeat(64, 1))
    poses = 19 if mode in (1, 63, 2) else 13
    frames = []
    grips = []
    for i in range(poses):
        transforms, grip = pose(mode, i, pedals)
        grips.append(grip.tolist())
        points = []
        for key, v, sl in groups:
            o, r = transforms[key]
            # Some Accelerate/BLAS builds retain harmless FP flags after matmul;
            # check the actual coordinate result before any integer conversion.
            with np.errstate(divide="ignore", over="ignore", invalid="ignore"):
                transformed = v @ r.T + o
                if key == "body":
                    # Blend the lower tunic into the hips. Its hem stays outside the
                    # shorts through the turn and forward bend at the end of the throw.
                    hip = V(0, 526, 0)
                    lower = v - hip + o + r @ hip
                    follow = np.clip((670 - v[:, 1]) / 140, 0, 1)[:, None]
                    transformed += (lower - transformed) * follow
                if key.startswith("thigh"):
                    origin, spine = transforms["body"]
                    hips = origin + spine @ V(0, 526, 0)
                    local = transformed - hips
                    height = local[:, 1]
                    radius = np.linalg.norm(local[:, [0, 2]] / [174, 113], axis=1)
                    factor = 1 + np.clip((height + 120) / 45, 0, 1) * (1 / np.maximum(radius, 1) - 1)
                    transformed[:, [0, 2]] = hips[[0, 2]] + local[:, [0, 2]] * factor[:, None]
            if not np.isfinite(transformed).all():
                raise ValueError(f"Non-finite transformed geometry in mode {mode}")
            points.append(transformed)
        points = np.vstack(points)
        if mode == 410:
            points *= 1.08
            grips[-1] = (grip * 1.08).tolist()
        a, b, c = points[triangles].transpose(1, 0, 2)
        flat = unit(np.cross(b - a, c - a))
        normal = np.zeros_like(points)
        for j in range(3):
            np.add.at(normal, triangles[:, j], flat)
        normal = unit(normal)
        frame = np.zeros((ofs, 20), np.uint8)
        quantized = np.rint(points * 0.768)
        if not np.isfinite(normal).all() or np.max(np.abs(quantized)) > 32767:
            raise ValueError(f"Invalid quantized geometry in mode {mode}")
        frame.view("<i2")[:, :3] = quantized
        frame.view("<i2")[:, 3:5] = uv
        frame[:, 10:13] = np.rint(128 + 127 * normal)
        frame[:, 14:17] = 160
        frames.append(frame)
    chunk = dict(
        vertex=0,
        start=ofs * poses * 20,
        stride=ofs * 20,
        count=triangles.size,
        poses=poses,
        tex=1,
        actor=1,
        material=8,
        left=-1,
        right=1,
        near=-1,
        far=1.5,
        top=1.95,
    )
    return chunk, b"".join(frame.tobytes() for frame in frames) + triangles.tobytes(), texture, grips
