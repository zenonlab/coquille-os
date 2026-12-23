"""Draws the wallpaper a new PC starts with, `fond-livre.jpg`: night, mist, ridges, a lake and one thin neon horizon.

Computed from nothing but this file (no picture taken anywhere, so no licence and nobody's image), in the desktop's own
colours (Tokyo Night). Redone by hand only, when the drawing changes:  python outils/generer-fond.py fond-livre.jpg
Needs numpy and Pillow, on the machine that draws only: the OS receives the picture, never this program's libraries.
"""
import sys

import numpy as np
from PIL import Image

W, H = 3840, 2160
HORIZON = 0.64  # share of the height: the shore of the lake
rng = np.random.default_rng(7)  # fixed: the same picture every time


def rgb(code):
    """An sRGB colour in linear light: mixes and glows are then the ones the eye expects."""
    c = np.array([int(code[i:i + 2], 16) for i in (0, 2, 4)], dtype=np.float32) / 255
    return np.where(c <= 0.04045, c / 12.92, ((c + 0.055) / 1.055) ** 2.4)


def ridge(base, height, rough, seed):
    """The skyline of one range (share of the height, per column): octaves of smooth noise."""
    r = np.random.default_rng(seed)
    x, y, gain = np.linspace(0, 1, W), np.zeros(W), 1.0
    for octave in range(8):
        n = 3 * 2 ** octave + 2
        knots, at = r.uniform(-1, 1, n), x * (n - 2)
        i = at.astype(int)
        f = at - i
        f = f * f * (3 - 2 * f)
        y += gain * (knots[i] * (1 - f) + knots[np.minimum(i + 1, n - 1)] * f)
        gain *= rough
    return base - height * (y - y.min()) / (y.max() - y.min())


def main():
    y = (np.arange(H, dtype=np.float32) / H)[:, None]
    x = (np.arange(W, dtype=np.float32) / W)[None, :]
    # Sky: night above, a cold dusk near the shore, stronger where the moon has set its light.
    stops = [(0.0, "0e0f17"), (0.30, "16182a"), (0.50, "262b49"), (HORIZON, "46568a")]
    sky = np.stack([np.interp(y[:, 0], [s[0] for s in stops], [rgb(s[1])[k] for s in stops]) for k in range(3)], -1)
    picture = np.repeat(sky[:, None, :].astype(np.float32), W, axis=1)
    side = np.exp(-((x - 0.68) / 0.30) ** 2)
    low = np.exp(-((y - HORIZON) / 0.16) ** 2)
    picture += (side * low)[..., None] * rgb("7aa2f7") * 0.42
    # Stars: few, faint, none in the glow.
    for _ in range(420):
        sx, sy = rng.integers(2, W - 2), int(rng.uniform(0, 0.46) ** 1.15 * H) + 2
        light = rng.uniform(0.04, 0.42) ** 1.6 * (1 - sy / H * 1.7)
        picture[sy, sx] += light
        picture[[sy - 1, sy + 1, sy, sy], [sx, sx, sx - 1, sx + 1]] += light * 0.35
    # Moon: a full disc, soft halo.
    d = np.sqrt(((x - 0.68) * W) ** 2 + ((y - 0.27) * H) ** 2)
    radius = 0.043 * H
    picture += (np.exp(-np.maximum(d - radius, 0) / (0.075 * H)) * 0.075)[..., None] * rgb("a9c4ff")
    unlit = picture.copy()  # what the lake mirrors: its moon is a path of light, not a second disc
    disc = np.clip(radius - d + 0.5, 0, 1)[..., None]
    picture = picture * (1 - disc) + disc * rgb("dfe6ff") * 0.86
    # Ranges, far to near: each one darker, its foot lost in the mist.
    mist = rgb("4f639c") + rgb("7dcfff") * 0.05
    for base, height, rough, seed, colour in ((0.63, 0.17, 0.47, 21, "3a4670"), (0.64, 0.135, 0.50, 5, "2a3254"),
                                              (0.645, 0.085, 0.52, 33, "1c2138"), (0.65, 0.045, 0.55, 12, "11131f")):
        top = ridge(base, height, rough, seed)[None, :]
        inside = np.clip((y - top) * H + 0.5, 0, 1)
        foot = np.clip((y - top) / (HORIZON - top + 1e-6), 0, 1) ** 2.2
        near = (0.65 - base) * 18 + 0.10
        shade = rgb(colour)[None, None, :] * (1 - (foot * near)[..., None]) + mist * (foot * near * (0.55 + 0.6 * side))[..., None]
        picture, unlit = (p * (1 - inside[..., None]) + shade * inside[..., None] for p in (picture, unlit))
    # Lake: the sky and its ranges upside down, darker, stretched, rippled more and more towards the eye.
    shore = int(HORIZON * H)
    rows = np.arange(shore, H)
    depth = (rows - shore) / (H - shore)
    ripple = np.sin(rows * 0.21 + 3 * np.sin(rows * 0.037)) * depth * 26 + np.sin(rows * 0.9) * depth * 9
    source = np.clip(shore - 1 - (rows - shore) * 1.18 + ripple, 0, shore - 1).astype(int)
    lake = unlit[source] * (0.62 - 0.30 * depth[:, None, None]) + rgb("16161e") * (0.35 * depth[:, None, None])
    # The moon on the water: short flat strokes, wider and rarer towards the eye.
    strokes = np.zeros((H - shore, W), dtype=np.float32)
    for _ in range(330):
        at = rng.uniform(0.02, 1) ** 1.3
        cy, cx = at * (H - shore), 0.68 * W + rng.normal(0, 0.006 + 0.020 * at) * W
        long, thick = rng.uniform(14, 46) * (0.6 + 2.0 * at), rng.uniform(0.8, 1.6) * (0.8 + 1.6 * at)
        r0, r1 = max(int(cy - 5 * thick), 0), min(int(cy + 5 * thick) + 1, H - shore)
        dy, dx = (np.arange(r0, r1)[:, None] - cy) / thick, (np.arange(W)[None, :] - cx) / long
        strokes[r0:r1] += np.exp(-dy ** 2 - dx ** 2) * rng.uniform(0.05, 0.30) * (1 - at) ** 0.8
    picture[shore:] = lake + np.minimum(strokes, 0.55)[..., None] * rgb("c3d2ff")
    # The one neon line, where the water meets the land; it fades at both ends.
    line = np.exp(-((y * H - shore) / 1.6) ** 2) * 0.55 + np.exp(-np.abs(y * H - shore) / 16) * 0.10
    picture += (line * np.exp(-((x - 0.60) / 0.27) ** 2))[..., None] * rgb("7dcfff")
    # Back to sRGB, with half a step of noise: dark gradients never show their bands.
    picture = np.clip(picture, 0, 1)
    out = np.where(picture <= 0.0031308, picture * 12.92, 1.055 * picture ** (1 / 2.4) - 0.055) * 255
    out += rng.triangular(-1, 0, 1, (H, W, 1))
    Image.fromarray(np.clip(out + 0.5, 0, 255).astype(np.uint8)).save(sys.argv[1], quality=90, subsampling=0, optimize=True)


main()
