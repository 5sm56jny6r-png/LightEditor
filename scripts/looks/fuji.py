"""Renders any color film simulation from an X-Trans V RAF, using openly licensed
measurements of an X-T5.

The measurements are LightCraft's `X-T5.json` (https://github.com/storytold/lightcraft, MIT
or Apache-2.0): 3D lookups from white-balanced camera RGB to the camera's output, fitted to
62 RAWs that an X-T5 converted in every simulation. They hold no Fujifilm data. The file is
downloaded into the calibration cache, not stored in the repo.

The measurements have no monochrome simulations. Those were measured here, from X100VI
photos of one scene (the same sensor and processor): how much each channel counts, the tone
curve, and Sepia's tint. They match the camera's JPEGs to a mean of 0.5 L* or less.
"""
import base64
import json
import subprocess
import zlib
from functools import lru_cache

import numpy as np

import rawbins
from color import ADOBE_TO_SRGB, ADOBE_TO_XYZ, D50_TO_D65, lab, linear_from_lab

# The app's preset names and the measurements' ids.
IDS = {"Provia": "provia", "Velvia": "velvia", "Astia": "astia", "Classic Chrome": "classic-chrome",
       "Classic Neg.": "classic-neg", "Nostalgic Neg.": "nostalgic-neg", "Pro Neg. Hi": "pro-neg-hi",
       "Pro Neg. Std": "pro-neg-std", "Eterna": "eterna", "Eterna Bleach Bypass": "eterna-bleach-bypass",
       "Reala Ace": "reala-ace"}

# The measurements render neutral sensor values this much greener (a*) than the cameras'
# own JPEGs, in every simulation: 0.8 to 1.3 over the validation photos.
GREEN_BIAS = 1.0
# Red, green and blue (linear Adobe RGB) in the picture without a color filter.
MONOCHROME_MIX = (0.26, 0.66, 0.08)
# L* at these stops from sensor white, without grain.
MONOCHROME_STOPS = (-9.7, -9.2, -8.6, -8.1, -7.5, -7.0, -6.45, -5.9, -5.35, -4.8, -4.25, -3.7, -3.15, -2.6, -2.05, -1.5)
MONOCHROME = {
    "Acros": (1.0, 1.4, 2.0, 2.7, 6.2, 12.5, 16.6, 22.8, 31.2, 41.9, 53.3, 65.5, 75.5, 85.6, 93.7, 99.0),
    "Monochrome": (1.2, 1.7, 2.6, 3.1, 9.7, 13.9, 18.1, 24.6, 32.5, 42.5, 53.2, 64.9, 75.0, 84.6, 93.3, 98.7),
    "Sepia": (1.1, 1.8, 2.6, 3.8, 6.2, 11.4, 18.0, 25.0, 33.5, 43.1, 54.3, 65.4, 75.7, 85.1, 93.5, 98.5),
}
# Sepia's a* and b* at these L*.
SEPIA_TINT = ((0, 5, 15, 25, 35, 45, 55, 65, 75, 85, 95, 100),
              (0, 3.4, 10.1, 11.5, 10.6, 10.2, 9.6, 8.5, 8.1, 7.1, 3.9, 0),
              (0, 3.2, 16.7, 18.8, 17.7, 16.0, 15.3, 14.8, 14.4, 12.1, 7.7, 0))
LOOKS = [*IDS, *MONOCHROME]


@lru_cache(maxsize=1)
def _measurements(path):
    file = json.loads(open(path).read())
    planes, side = file["input"]["lightness"][2], file["input"]["ab"][2]
    grids = {}
    for look in file["looks"]:
        data = np.frombuffer(zlib.decompress(base64.b64decode(look["packed"])), np.uint8).astype(np.uint16)
        half = data.size // 2
        code = data[:half] << 8 | data[half:]
        delta = (code >> 1) ^ (0 - (code & 1)).astype(np.uint16)
        grid = delta.reshape(3, planes, side, side)
        for axis in (3, 2, 1):
            grid = np.cumsum(grid, axis, dtype=np.uint16)
        grids[look["id"]] = np.moveaxis(grid, 0, -1) * file["node_step"] + file["node_offset"]
    return file, grids


@lru_cache(maxsize=64)
def _tags(path):
    """The RAW's exposure bias in stops, and how bright its lens leaves each radius."""
    out = subprocess.run(["exiftool", "-j", "-n", "-RawExposureBias", "-VignettingParams", str(path)],
                         capture_output=True, text=True, check=True).stdout
    tags = json.loads(out)[0]
    lens = [float(v) for v in str(tags.get("VignettingParams", "")).split()]
    if len(lens) != 19:
        return float(tags["RawExposureBias"]), None
    # One scale, then nine radii (1 is the corner) and the percentage of light at each.
    return float(tags["RawExposureBias"]), ([0] + lens[1:10], [1] + [v / 100 for v in lens[10:]])


def _lens_gain(shape, lens):
    """Undoes the lens's dark corners, as the camera does in its JPEG."""
    if lens is None:
        return 1
    height, width = shape[:2]
    y, x = np.mgrid[:height, :width]
    radius = np.hypot(x - (width - 1) / 2, y - (height - 1) / 2) / np.hypot(width / 2, height / 2)
    return 1 / np.interp(radius ** 2, np.square(lens[0]), lens[1])[..., None]


def _monochrome(xyz, name):
    light = xyz @ (np.linalg.inv(ADOBE_TO_XYZ) @ D50_TO_D65).T @ np.array(MONOCHROME_MIX)
    L = np.interp(np.log2(np.maximum(light, 1e-5)), MONOCHROME_STOPS, MONOCHROME[name])
    a, b = (np.interp(L, SEPIA_TINT[0], tint) for tint in SEPIA_TINT[1:]) if name == "Sepia" else (0 * L, 0 * L)
    return np.clip(linear_from_lab(np.stack([L, a, b], -1)), 0, 1)


def sensor(path, measurements, lens=True):
    """White-balanced camera RGB at the measurements' exposure; `lens` evens out dark corners."""
    file, _ = _measurements(str(measurements))
    rgb, balance = rawbins.camera_rgb(path)
    # The camera underexposes its RAWs by a known amount that depends on ISO and dynamic range.
    bias, corners = _tags(str(path))
    return np.clip(rgb, 0, 1) * balance * 2 ** (file["raw_exposure_bias"] - bias) * _lens_gain(rgb.shape, corners if lens else None)


def render(name, measurements, light):
    """`sensor`'s result in film simulation `name`, linear sRGB 0…1."""
    file, grids = _measurements(str(measurements))
    xyz = light @ np.array(file["input"]["forward_matrix"]).T
    if name in MONOCHROME:
        return _monochrome(xyz, name)
    t = xyz / np.array(file["input"]["white"])
    d = 6 / 29
    f = np.where(t > d ** 3, np.cbrt(np.maximum(t, 1e-9)), t / (3 * d * d) + 4 / 29)
    at = np.stack([116 * f[..., 1] - 16, 500 * (f[..., 0] - f[..., 1]), 200 * (f[..., 1] - f[..., 2])], -1)
    axes = [file["input"]["lightness"], file["input"]["ab"], file["input"]["ab"]]
    grid = grids[IDS[name]]
    low, part = [], []
    for i, (start, end, count) in enumerate(axes):
        x = (np.clip(at[..., i], start, end) - start) / (end - start) * (count - 1)
        k = np.minimum(x.astype(int), count - 2)
        low.append(k); part.append((x - k)[..., None])
    out = 0
    for corner in np.ndindex(2, 2, 2):
        weight = 1
        for c, p in zip(corner, part):
            weight = weight * (p if c else 1 - p)
        out = out + weight * grid[low[0] + corner[0], low[1] + corner[1], low[2] + corner[2]]
    out = lab(np.clip(out, 0, 1) ** (563 / 256) @ ADOBE_TO_SRGB.T)
    out[..., 1] += GREEN_BIAS * np.clip(np.minimum(out[..., 0], 100 - out[..., 0]) / 10, 0, 1)
    return np.clip(linear_from_lab(out), 0, 1)
