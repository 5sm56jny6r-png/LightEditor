#!/usr/bin/env python3
"""Fits the built-in camera looks to what the cameras really produce.

    calibrate.py CAMERA fetch       download the sample RAWs and check their hashes
    calibrate.py CAMERA validate    how close the reference pictures are to the camera's JPEGs
    calibrate.py CAMERA fit         fit every look, and score it against the current preset
    calibrate.py CAMERA report      side-by-side pictures, and the presets as Swift
    calibrate.py CAMERA all         the four in order

CAMERA is a file in scripts/looks/cameras/. docs/LOOK-CALIBRATION.md explains the method and
how to add a camera. Run it through `just calibrate-looks`, which sets up Python.
"""
import argparse
import hashlib
import json
import os
import subprocess
import sys
import urllib.request
from concurrent.futures import ProcessPoolExecutor
from pathlib import Path

import numpy as np

import chart
import color
import report
import fuji
import rawbins
import sony

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
CACHE = Path(os.environ.get("LOOKS_CACHE", Path.home() / "Library/Caches/LightEditor-looks"))
FIXTURES = Path(os.environ.get("EDITORCORE_RAW_FIXTURES", ROOT / "Fixtures"))
# References and renders are compared on this grid; a cell is averaged to one color.
LONG_EDGE, CELL = 480, 6
CELLS_PER_SCENE = 260
# The chart counts as much as this many photos.
CHART_WEIGHT = 3
AGENT = "look-calibration/1.0"


class Camera:
    def __init__(self, name):
        self.name = name
        self.info = json.loads((HERE / "cameras" / f"{name}.json").read_text())
        self.work = ROOT / "build/looks" / name
        self.work.mkdir(parents=True, exist_ok=True)
        self.model = self.info["model"]
        self.looks = self.info["looks"]
        self.monochrome = set(self.info.get("monochrome", []))

    def path(self, sample):
        """Where a sample's RAW is: the repo's fixtures, or the download cache."""
        if "fixture" in sample:
            return FIXTURES / sample["fixture"]
        return CACHE / sample.get("file", f"{sample['name']}.{self.info['extension']}")

    def samples(self, use=None):
        """The samples on disk, optionally only those for `use` ("fit" or "validate")."""
        for sample in self.info["samples"]:
            if use and use not in sample.get("use", ["fit", "validate"]):
                continue
            if self.path(sample).exists():
                yield sample
            else:
                print(f"  {sample['name']}: not on disk, skipped" + (f" ({sample['source']})" if "source" in sample else ""))

    def measurements(self):
        return CACHE / self.info["measurements"]["file"] if "measurements" in self.info else None


def as_shot(model, path, look, measurements):
    """Our picture of a RAW exactly as it was shot, linear sRGB, to hold against its JPEG."""
    if model == "sony":
        return sony.render(path, look, as_shot=True)
    return fuji.render(look, measurements, fuji.sensor(path, measurements))


def grid_size(shape):
    height, width = shape[:2]
    scale = LONG_EDGE / max(width, height)
    return round(width * scale / CELL) * CELL, round(height * scale / CELL) * CELL


def crop_to(image, aspect):
    height, width = image.shape[:2]
    if width / height > aspect:
        n = round(height * aspect)
        return image[:, (width - n) // 2:(width - n) // 2 + n]
    n = round(width / aspect)
    return image[(height - n) // 2:(height - n) // 2 + n]


# --- fetch ---

def sha256(path):
    digest = hashlib.sha256()
    with open(path, "rb") as file:
        while block := file.read(1 << 20):
            digest.update(block)
    return digest.hexdigest()


def fetch(camera):
    wanted = [(s["url"], camera.path(s), s["sha256"]) for s in camera.info["samples"] if "url" in s]
    if "measurements" in camera.info:
        wanted.append((camera.info["measurements"]["url"], camera.measurements(), camera.info["measurements"]["sha256"]))
    failed = 0
    for url, path, digest in wanted:
        if not path.exists():
            path.parent.mkdir(parents=True, exist_ok=True)
            part = path.with_suffix(".part")
            request = urllib.request.Request(url, headers={"User-Agent": AGENT})
            with urllib.request.urlopen(request, timeout=120) as response, open(part, "wb") as file:
                while block := response.read(1 << 20):
                    file.write(block)
            part.rename(path)
        good = sha256(path) == digest
        failed += not good
        print(f"  {'ok ' if good else 'BAD'} {path.name}")
    if failed:
        sys.exit(f"{failed} files don't match their hash; delete them and fetch again")


# --- validate ---

def _validate(job):
    model, path, look, measurements = job
    camera = rawbins.camera_jpeg(path)
    width, height = grid_size(camera.shape)
    made = crop_to(as_shot(model, path, look, measurements), camera.shape[1] / camera.shape[0])
    shot, made = (color.blocks(color.shrink(image, width, height), CELL) for image in (camera, made))
    usable = shot.max(-1) < 0.97
    p, q = color.lab(shot)[usable], color.lab(made)[usable]
    error = color.delta_e(p, q)
    return error.mean(), np.median(error), np.percentile(error, 95), (q - p).mean(0)


def validate(camera):
    """Renders each RAW in the look it was shot in and compares with its embedded JPEG."""
    if camera.model == "jpeg":
        print("  the references are the camera's own JPEGs; nothing to validate")
        return
    samples = [s for s in camera.samples("validate") if s.get("look")]
    jobs = [(camera.model, camera.path(s), s["look"], camera.measurements()) for s in samples]
    rows = []
    with ProcessPoolExecutor(max_workers=6) as pool:
        for sample, (mean, median, high, bias) in zip(samples, pool.map(_validate, jobs)):
            rows.append({"name": sample["name"], "look": sample["look"], "mean": mean, "median": median, "p95": high, "bias": bias.tolist(), "note": sample.get("note", "")})
            print(f"  {sample['name']:24} {sample['look']:21} ΔE00 mean {mean:5.2f} median {median:5.2f} p95 {high:5.2f}"
                  f"   ΔL {bias[0]:+5.1f} Δa {bias[1]:+5.1f} Δb {bias[2]:+5.1f}  {sample.get('note', '')}")
    (camera.work / "validation.json").write_text(json.dumps(rows, indent=1))


# --- fit ---

def swift(camera, job):
    """Runs one step of LookCalibrationTests: the app's own decoder and render graph."""
    (camera.work / "job.json").write_text(json.dumps(job))
    package = ["--package-path", str(ROOT / "Packages/EditorCore")]
    subprocess.run(["swift", "build", "--build-tests", *package], check=True, stdout=subprocess.DEVNULL)
    result = subprocess.run(["swift", "test", "--skip-build", *package, "--filter", "LookCalibrationTests"],
                            env={**os.environ, "LOOK_CALIBRATION": str(camera.work)}, capture_output=True, text=True)
    if result.returncode:
        sys.exit(result.stdout[-4000:] + result.stderr[-4000:])


def _references(job):
    """The RAW in every look on the grid, and which cells the sensor clipped."""
    model, path, looks, measurements, width, height, out = job
    fitted = lambda image: color.shrink(crop_to(image, width / height), width, height)
    raw = rawbins.camera_rgb(path)[0]
    clipped = color.blocks(fitted((raw.max(-1, keepdims=True) > 0.9).astype(float)), CELL)[..., 0] > 0.01
    if model == "jpeg":
        images = [fitted(rawbins.camera_jpeg(path))]
    elif model == "sony":
        light = fitted(sony.sensor(path))
        images = [sony.render(path, look, light=light) for look in looks]
    else:
        light = fitted(fuji.sensor(path, measurements, lens=False))
        images = [fuji.render(look, measurements, light) for look in looks]
    missing = np.full((height, width, 3), np.nan)
    np.savez(out, clipped=clipped, images=np.array([missing if i is None else i for i in images], np.float32))


def pick_cells(base, images, clipped, seed):
    """Flat, unclipped cells spread over the scene's colors: a plain sample would be mostly
    gray wall. Returns their indices."""
    def cells(image):
        h, w = image.shape[0] // CELL, image.shape[1] // CELL
        return image.reshape(h, CELL, w, CELL, -1).transpose(0, 2, 1, 3, 4).reshape(h * w, CELL * CELL, -1)
    tones = cells(color.srgb_encode(base))
    spread = tones.std(1).max(-1)
    lab = color.lab(cells(images[0]).mean(1))
    usable = ~clipped.reshape(-1) & (spread < 0.05)
    bins = (lab // np.array([12, 14, 14])).astype(int)
    order = np.random.default_rng(seed).permutation(len(bins))
    # Round robin over color bins: every bin's first cell, then every bin's second, …
    seen, rank = {}, np.full(len(bins), 1 << 30)
    for index in order:
        if usable[index]:
            key = tuple(bins[index])
            rank[index] = seen[key] = seen.get(key, -1) + 1
    picked = np.argsort(rank, kind="stable")[:min(CELLS_PER_SCENE, usable.sum())]
    return picked


def prepare(camera):
    """Decodes every fitting RAW with the app and pairs its cells with every reference."""
    samples = list(camera.samples("fit"))
    raws = []
    for sample in samples:
        shape = rawbins.camera_jpeg(camera.path(sample)).shape
        width, height = grid_size(shape)
        path = camera.path(sample)
        if sample.get("chart"):
            path = camera.work / f"chart.{camera.info['extension']}"
            if not path.exists():
                chart.write(camera.path(sample), path)
        raws.append({"name": sample["name"], "path": str(path), "width": width, "height": height})
    missing = [r for r in raws if not (camera.work / f"{r['name']}.base").exists()]
    if missing:
        # Reference pictures are made from the sensor's own frame; JPEGs have lens corrections.
        swift(camera, {"step": "decode", "raws": missing, "lensCorrection": camera.model == "jpeg"})
    looks = list(camera.looks)
    jobs = [(camera.model, r["path"], looks, camera.measurements(), r["width"], r["height"], camera.work / f"{r['name']}.npz") for r in raws]
    if camera.model == "jpeg":
        jobs = [(m, p, [s["look"]], *rest) for (m, p, _, *rest), s in zip(jobs, samples)]
    with ProcessPoolExecutor(max_workers=6) as pool:
        list(pool.map(_references, jobs))
    return samples, raws


def load(camera, raw):
    base = np.fromfile(camera.work / f"{raw['name']}.base", np.float32).reshape(raw["height"], raw["width"], 4)[..., :3]
    kept = np.load(camera.work / f"{raw['name']}.npz")
    return base, kept["images"], kept["clipped"]


def fit(camera):
    samples, raws = prepare(camera)
    looks = list(camera.looks)
    rows, targets, scenes, weights, groups = [], [], [], [], {}
    for index, (sample, raw) in enumerate(zip(samples, raws)):
        base, images, clipped = load(camera, raw)
        picked = chart.cells() if sample.get("chart") else pick_cells(base, images, clipped, index)
        rows.append(color.blocks(base, CELL).reshape(-1, 3)[picked])
        lab = np.array([color.lab(color.blocks(image, CELL)).reshape(-1, 3)[picked] for image in images])
        if camera.model == "jpeg":
            full = np.full((len(looks), len(picked), 3), np.nan)
            full[looks.index(sample["look"])] = lab[0]
            lab = full
        targets.append(lab)
        # Photos of one scene count once, together, and are held out together. The chart (-1)
        # is never held out: scores are for photos.
        scene = -1 if sample.get("chart") else groups.setdefault(sample.get("scene", sample["name"]), len(groups))
        scenes += [scene] * len(picked)
        weights += [1 / len(picked)] * len(picked)
    base, targets, scenes, weights = np.concatenate(rows), np.concatenate(targets, 1), np.array(scenes), np.array(weights)
    if camera.model != "jpeg":
        for scene in set(scenes.tolist()):
            weights[scenes == scene] *= (CHART_WEIGHT if scene < 0 else 1) / weights[scenes == scene].sum()
    np.concatenate([base, np.ones((len(base), 1))], 1).astype("<f4").tofile(camera.work / "cells.base")
    np.savez(camera.work / "cells.npz", base=base, targets=targets, scenes=scenes, weights=weights)
    entries = []
    for index, look in enumerate(looks):
        known = np.isfinite(targets[index, :, 0])
        np.nan_to_num(targets[index]).astype("<f4").tofile(camera.work / f"cells-{index}.lab")
        (weights * known).astype("<f4").tofile(camera.work / f"cells-{index}.weight")
        entries.append({"name": look, "target": f"cells-{index}.lab", "weights": f"cells-{index}.weight", "monochrome": look in camera.monochrome})
    print(f"  {len(base)} colors from {len(raws)} photos of {len(groups)} scenes")
    swift(camera, {"step": "fit", "looks": entries, "base": "cells.base", "scenes": scenes.tolist(), "folds": min(5, len(groups))})
    print_scores(camera)


def results(camera):
    for look in camera.looks:
        result = json.loads((camera.work / f"{look}.fit.json").read_text())
        yield look, result


def print_scores(camera):
    kept = np.load(camera.work / "cells.npz")
    photos = kept["scenes"] >= 0
    print(f"  mean ΔE00 to the camera   {'no preset':>10} {'current':>8} {'new':>6} {'held out':>9} {'chart now':>10} {'chart new':>10}")
    for index, (look, result) in enumerate(results(camera)):
        weights = kept["weights"] * np.isfinite(kept["targets"][index, :, 0])
        def mean(key, of=photos):
            return np.average(result[key], weights=weights * of) if result.get(key) and (weights * of).sum() else float("nan")
        print(f"  {look:25} {mean('plain'):10.2f} {mean('start'):8.2f} {mean('fitted'):6.2f} {mean('heldOut'):9.2f} {mean('start', ~photos):10.2f} {mean('fitted', ~photos):10.2f}")


COMMANDS = {"fetch": fetch, "validate": validate, "fit": fit, "report": lambda camera: report.write(camera, swift, load, grid_size)}

if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("camera", choices=sorted(p.stem for p in (HERE / "cameras").glob("*.json")))
    parser.add_argument("command", choices=[*COMMANDS, "all"])
    arguments = parser.parse_args()
    camera = Camera(arguments.camera)
    for name in COMMANDS if arguments.command == "all" else [arguments.command]:
        print(name)
        COMMANDS[name](camera)
