#!/usr/bin/env python3
"""The colors of many real photos, to show to any camera.

    scenes.py    rebuild scenes.npz from the RAWs in scenes.json (downloads and deletes them one by one)

A calibration needs varied scenes, but few RAWs of one camera can be found. The light in a
scene doesn't depend on the camera, though. So this takes the colors of 130 CC0 photos from
raw.pixls.us, by all sorts of cameras, back to the light that hit the sensor (XYZ, through
each camera's matrix), and `chart.py` writes that light into the RAW of the camera being
calibrated. The app and the camera's look then see the scene as that camera would have.

scenes.npz holds, per photo, up to 60 flat, unclipped colors spread over what the scene
has, 100 colors at random (how the scene is exposed), and the median L* of the camera's JPEG.
"""
import json
import tempfile
from concurrent.futures import ProcessPoolExecutor
from pathlib import Path

import numpy as np
import rawpy

import color
import rawbins

HERE = Path(__file__).resolve().parent
FILE = HERE / "scenes.npz"
CELL = 6
COLORS, SAMPLE = 60, 100


def cells(image, size=CELL):
    """(cells, pixels, channels) of an image cut into square cells."""
    h, w = image.shape[0] // size, image.shape[1] // size
    return image[:h * size, :w * size].reshape(h, size, w, size, -1).transpose(0, 2, 1, 3, 4).reshape(h * w, size * size, -1)


def spread(lab, usable, count, seed):
    """Indices of up to `count` usable colors spread over the colors there are; a plain
    sample of a photo would be mostly gray wall."""
    bins = (lab // np.array([12, 14, 14])).astype(int)
    # Round robin over color bins: every bin's first color, then every bin's second, …
    seen, rank = {}, np.full(len(bins), 1 << 30)
    for index in np.random.default_rng(seed).permutation(len(bins)):
        if usable[index]:
            key = tuple(bins[index])
            rank[index] = seen[key] = seen.get(key, -1) + 1
    return np.argsort(rank, kind="stable")[:min(count, usable.sum())]


def flat(encoded):
    """Which cells of a gamma-encoded picture are one even color."""
    return encoded.std(1).max(-1) < 0.05


def measure(path, seed):
    """A photo's light on a small grid, and from it what scenes.npz holds."""
    with rawpy.imread(str(path)) as raw:
        to_camera = raw.rgb_xyz_matrix[:3].copy()
    rgb, balance = rawbins.camera_rgb(path)
    xyz = rgb * balance @ np.linalg.inv(to_camera / (to_camera @ color.WHITE)[:, None]).T
    scale = 480 / max(xyz.shape[:2])
    width, height = (round(n * scale / CELL) * CELL for n in (xyz.shape[1], xyz.shape[0]))
    clipped = color.shrink((rgb.max(-1, keepdims=True) > 0.9).astype(float), width, height) > 0.01
    lightness = float(np.median(color.lab(rawbins.camera_jpeg(path))[..., 0]))
    return condense(color.shrink(xyz, width, height), clipped, seed) + (lightness,)


def condense(xyz, clipped, seed):
    light = cells(xyz)
    mean = light.mean(1)
    linear = light / max(np.median(mean[:, 1]), 1e-5) * 0.18 @ np.linalg.inv(color.SRGB_TO_XYZ).T
    usable = ~cells(clipped).any((1, 2)) & flat(color.srgb_encode(linear))
    picked = spread(color.lab(linear.mean(1)), usable, COLORS, seed)
    sample = np.random.default_rng(seed).choice(len(mean), SAMPLE)
    return mean[picked].astype(np.float16), mean[sample].astype(np.float16)


def _scene(source):
    import calibrate   # for its download; calibrate imports this module
    with tempfile.TemporaryDirectory() as folder:
        path = Path(folder) / "scene.raw"
        calibrate.download(source["url"], path, source["sha256"])
        return measure(path, source["id"])


def build():
    sources = json.loads((HERE / "scenes.json").read_text())
    with ProcessPoolExecutor(4) as pool:
        found = list(pool.map(_scene, sources))
    np.savez_compressed(FILE, colors=np.concatenate([f[0] for f in found]), counts=[len(f[0]) for f in found],
                        samples=np.array([f[1] for f in found]), lightness=[f[2] for f in found])
    print(f"{len(found)} scenes, {sum(len(f[0]) for f in found)} colors")


def load():
    """[(colors, sample, lightness)] per scene, as XYZ where a white that fills the sensor is about 1."""
    kept = np.load(FILE)
    split = np.split(kept["colors"].astype(float), np.cumsum(kept["counts"])[:-1])
    return list(zip(split, kept["samples"].astype(float), kept["lightness"]))


if __name__ == "__main__":
    build()
