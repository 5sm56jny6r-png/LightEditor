"""Renders any of Sony's Creative Looks from an ARW, using the look tables in that ARW.

A Sony camera stores the parameters of all its Creative Looks in every ARW it writes, in
the maker data dcraw and ExifTool call SR2SubIFD. This module reads them and applies the
documented arithmetic, so one RAW gives a reference picture in each look. It needs only the
ARW: no Sony software or data is used, and nothing read from a file is stored in the repo.

The tag meanings and the order of the steps come from the documentation of
https://github.com/751K/sony-look-bridge (MIT, © its authors); the SR2 cipher is dcraw's.
This is a separate implementation in floating point, checked against the cameras' own JPEGs
(`calibrate.py photos`). It leaves out what isn't color: noise reduction, sharpening,
clarity and lens corrections. The Dynamic Range Optimizer isn't part of a look either; checks
against a camera's JPEG apply the curve it stored for that photo, but not its local part.
"""
import struct
from dataclasses import dataclass
from functools import lru_cache
from pathlib import Path

import numpy as np

import rawbins
from color import srgb_decode, srgb_encode

FULL = 16383.0
# The app's look codes and Sony's names for them in the file.
NAMES = {"ST": "Standard", "PT": "Portrait", "NT": "Neutral", "VV": "Vivid", "VV2": "VV2", "FL": "FL",
         "IN": "IN", "SH": "SH", "BW": "BW", "SE": "Sepia"}
CODES = {name: code for code, name in NAMES.items()}
# The Fade the camera starts these looks at (the others start at 0).
DEFAULT_FADE = {"IN": 3, "SH": 6}
# White balance weights of the look's color offsets: (warm, daylight, fluorescent, other) / 1024.
DAYLIGHT = (0, 1024, 0, 0)
WARM = (1024, 0, 0, 0)
FORMATS = {1: "B", 3: "H", 4: "I", 6: "b", 7: "B", 8: "h", 9: "i", 13: "I"}


# --- Reading the tags ---

def _ifd(data, offset, base=0):
    tags = {}
    for index in range(struct.unpack_from("<H", data, offset - base)[0]):
        tag, kind, count, inline = struct.unpack_from("<HHI4s", data, offset - base + 2 + 12 * index)
        code = FORMATS.get(kind, "s" if kind == 2 else "B")
        size = struct.calcsize("<" + code) * count
        at = struct.unpack("<I", inline)[0] - base
        raw = inline[:size] if size <= 4 else data[at:at + size]
        if len(raw) < size:
            continue
        tags[tag] = raw.split(b"\0")[0].decode("latin-1") if kind == 2 else list(struct.unpack(f"<{count}{code}", raw))
    return tags


def _decrypt(block, key):
    """dcraw's sony_decrypt."""
    pad = []
    for _ in range(4):
        key = (key * 48828125 + 1) & 0xFFFFFFFF
        pad.append(key)
    pad[3] = (pad[3] << 1 | (pad[0] ^ pad[2]) >> 31) & 0xFFFFFFFF
    for p in range(4, 127):
        pad.append(((pad[p - 4] ^ pad[p - 2]) << 1 | (pad[p - 3] ^ pad[p - 1]) >> 31) & 0xFFFFFFFF)
    pad = [int.from_bytes(v.to_bytes(4, "little"), "big") for v in pad] + [0]
    words = list(struct.unpack(f"<{len(block) // 4}I", block[:len(block) // 4 * 4]))
    for i in range(len(words)):
        p = 127 + i
        pad[p & 127] = pad[(p + 1) & 127] ^ pad[(p + 65) & 127]
        words[i] ^= pad[p & 127]
    return struct.pack(f"<{len(words)}I", *words)


@dataclass
class Tags:
    shot: dict          # what the camera used for this photo
    looks: dict         # code -> that look's own table
    shot_look: str | None
    fade: int


@lru_cache(maxsize=4)
def read(path):
    data = Path(path).read_bytes()
    first = _ifd(data, struct.unpack_from("<I", data, 4)[0])
    private = _ifd(data, struct.unpack("<I", bytes(first[0xC634][:4]))[0])
    offset, length, key = private[0x7200][0], private[0x7201][0], private[0x7221]
    key = key[0] if len(key) == 1 else struct.unpack("<I", bytes(key[:4]))[0]
    block = _decrypt(data[offset:offset + length], key)
    shot = _ifd(block, offset, offset)
    looks = {}
    for at in shot.get(0x74C0, []):
        tags = _ifd(block, at, offset)
        if tags.get(0x7770) in CODES:
            looks[CODES[tags[0x7770]]] = tags
    exif = _ifd(data, first[0x8769][0])
    # The maker note's own offsets count from the start of the file.
    note = struct.unpack_from("<I", data, _entry(data, first[0x8769][0], 0x927C) + 8)[0]
    maker = _ifd(data, note + 12 if data[note:note + 4] == b"SONY" else note)
    return Tags(shot, looks, CODES.get(maker.get(0xB020)), maker.get(0x2034, [0])[0])


def _entry(data, ifd, tag):
    for index in range(struct.unpack_from("<H", data, ifd)[0]):
        at = ifd + 2 + 12 * index
        if struct.unpack_from("<H", data, at)[0] == tag:
            return at
    raise KeyError(hex(tag))


# --- The look's color matrix, which changes with hue (tag 0x780f) ---

def _pair(word):
    """Two signed numbers packed in one word, in 1/1024ths."""
    def one(half):
        value = half >> 2
        return -(((value & 0x3FFE) ^ 0x3FFF)) / 1024 if half & 0x8000 else value / 1024
    return one(word >> 16), one(word & 0xFFFF)


@lru_cache(maxsize=64)
def _hue_matrices(blob):
    """1024 hues × (3×3 linear terms, 3×3 squared terms), interpolated between 16 knots."""
    words = struct.unpack("<69I", blob)
    knots = [words[0] >> 11 & 0x3FF, words[0] & 0x3FF]
    for word in words[1:5]:
        knots += [word >> 22, word >> 11 & 0x3FF, word & 0x3FF]
    knots += [words[5] >> 22, words[5] >> 11 & 0x3FF]
    nodes = np.array([[v for word in words[6 + 8 * g:14 + 8 * g] for v in _pair(word)] for g in range(6)])
    step = [v for word in words[54:62] for v in (word >> 18 & 0xFFF, word >> 2 & 0xFFF)]   # 1 / knot spacing
    red_sum, green_sum = _pair(words[62])
    curve = [words[63] >> 8 & 0xFF, words[63] & 0xFF]
    for word in words[64:67]:
        curve += [word >> 24, word >> 16 & 0xFF, word >> 8 & 0xFF, word & 0xFF]
    curve = np.array(curve + [words[67] >> 24, words[67] >> 16 & 0xFF]) / 128
    control = words[0] >> 26 & 3
    scale = 1 / 4096 / (2 << control) if control < 3 else 1 / 65536

    def terms(hue):
        left = max((k for k in range(16) if knots[k] <= hue), key=lambda k: knots[k], default=15)
        right = (left + 1) % 16
        from_left, to_right = (hue - knots[left]) % 1024, (knots[right] - hue) % 1024
        mix = lambda v: (v[..., left] * to_right + v[..., right] * from_left) * step[left] * scale
        return mix(nodes), mix(nodes * curve)

    out = np.empty((1024, 2, 3, 3))
    for hue in range(1024):
        n, s = terms(hue)
        # Each row's terms sum to a constant (linear) or zero (squared), so grays stay gray.
        out[hue, 0] = [[red_sum + n[0] + n[1], -n[0], -n[1]], [-n[2], green_sum + n[2] + n[3], -n[3]], [-n[4], -n[5], red_sum + n[4] + n[5]]]
        out[hue, 1] = [[-s[0] - s[1], s[0], s[1]], [s[2], -s[2] - s[3], s[3]], [s[4], s[5], -s[4] - s[5]]]
    return out


# --- Rendering ---

def _optimized(rgb, shot):
    """The Dynamic Range Optimizer's brightness curve for this photo: cubic Bézier pieces in stops."""
    knots, points = (np.array(shot.get(tag, [0])) / 1024 for tag in (0x781B, 0x781C))
    if not knots.any():
        return rgb
    u = np.linspace(0, 1, 33)
    weights = np.stack([(1 - u) ** 3, 3 * u * (1 - u) ** 2, 3 * u * u * (1 - u), u ** 3], -1)
    pieces = [i for i in range(len(knots) - 1) if knots[i + 1] > knots[i]]
    x = np.concatenate([knots[i] + u * (knots[i + 1] - knots[i]) for i in pieces])
    y = np.concatenate([weights @ points[3 * i:3 * i + 4] for i in pieces])
    level = np.log2(np.maximum(rgb @ np.array([0.1495, 0.2935, 0.057]), 1))
    return np.clip(rgb * 2 ** (np.interp(level, x, y) - level)[..., None], 0, FULL)


def _chroma_parameters(look, weights):
    base = np.array(look[0x7842])
    offsets = [np.array(look.get(tag, [0] * 8)) for tag in (0x7843, 0x7844, 0x7845, 0x7846)]
    return base + (sum(int(w) * o for w, o in zip(weights, offsets)) >> 10)


def sensor(path):
    """The photo in Sony's working numbers: white-balanced camera RGB, 0…16383."""
    tags = read(str(path)).shot
    gains = np.array([tags[0x7313][0], tags[0x7313][1], tags[0x7313][3]]) / 1024
    rgb, _ = rawbins.camera_rgb(path, black=tags[0x7310][0], white=16383)
    sensor = rgb * (16383 - tags[0x7310][0])
    scale = tags.get(0x7311, [256])[0] / 512 * tags.get(0x7809, [256])[0] / 256
    return np.clip(sensor * scale * gains, 0, FULL)


def render(path, code, weights=DAYLIGHT, as_shot=False, fade=None, light=None):
    """The photo in look `code`, linear sRGB 0…1, or None if the camera doesn't have it.

    `as_shot` uses the tables the camera mixed for this photo's light and settings, which it
    stores only for the look the photo was taken in; otherwise every look renders at its
    defaults with its daylight colors. `light` is `sensor(path)`, if it's at hand.
    """
    tags = read(str(path))
    look = tags.looks.get(code)
    if look is None and code == "SE":
        # Most bodies store no tables for Sepia. Where they do, those are the B&W look's
        # apart from color offsets, which a monochrome picture drops.
        look = tags.looks.get("BW")
    if look is None:
        return None
    if as_shot:
        assert code == tags.shot_look, f"{path} was shot in {tags.shot_look}, not {code}"
        table, gamma_x, gamma_y = (tags.shot.get(t, look[t]) for t in (0x780F, 0x7805, 0x7806))
        chroma, fade = tags.shot[0x7841], tags.fade
    else:
        table, gamma_x, gamma_y = look[0x780F], look[0x7805], look[0x7806]
        chroma = _chroma_parameters(look, weights)
        fade = DEFAULT_FADE.get(code, 0) if fade is None else fade

    rgb = sensor(path) if light is None else light
    if as_shot:
        rgb = _optimized(rgb, tags.shot)
    r, g, b = np.moveaxis(rgb, -1, 0)
    luma = (109 * r + 366 * g + 37 * b) / 512
    hue = (np.arctan2(r - luma, b - luma) / (2 * np.pi) * 1024 % 1024).astype(int).clip(0, 1023)
    linear, squared = np.moveaxis(_hue_matrices(bytes(table))[hue], -3, 0)
    extra = np.einsum("...ij,...j", squared, rgb * rgb) / 16384
    mixed = np.clip(np.einsum("...ij,...j", linear, rgb) + np.maximum(extra, 0), 0, FULL)

    r, g, b = np.moveaxis(np.interp(mixed * 128, [0] + list(gamma_x), [0] + list(gamma_y)) / 16, -1, 0)
    luma = (19 * r + 38 * g + 7 * b) / 64
    red, blue = r - g, b - g
    p = np.asarray(chroma, int) & 0xFFFF
    shear = (p >> 2 & 0x1FF).astype(float)
    shear = np.where(shear >= 256, shear - 512, shear) / 256
    gain = (p >> 3 & 0xFF) / 64
    cb = np.where(red < 0, shear[3], shear[1]) * red + blue
    cr = np.where(blue < 0, shear[2], shear[0]) * blue + red
    cb = np.clip(cb * np.where(cb < 0, gain[6], gain[4]) / 2, -8192, 8191)
    cr = np.clip(cr * np.where(cr < 0, gain[7], gain[5]) / 2, -8192, 8191)

    # The knee's position counts steps of two levels, so 4096 is half of full scale.
    knee, slope = look[0x780C][0] * 2, look[0x780D][0] / 16384
    luma = np.where(luma > knee, knee + slope * (luma - knee), luma)
    pivot = tags.shot[0x780B][1] if fade else 0
    luma = np.clip((luma - pivot) * look[0x780E][fade] / 16384 + pivot, 0, FULL)
    out = np.stack([luma + 1.402 * cr, luma - 0.7141 * cr - 0.3441 * cb, luma + 1.772 * cb], -1)
    out = np.clip(out, 0, FULL) / FULL
    return srgb_decode(_monochrome(out, code) if code in ("BW", "SE") else out)


# sRGB ↔ the Adobe RGB primaries Sony mixes its monochrome looks in.
_TO_WIDE = np.array([[0x13B2, 0xCA2, -0x54], [0x2EC, 0x1ABD, 599], [0x73, 0x253, 0x1D39]]) / 8192
_WIDE_GAMMA = 563 / 256


def _monochrome(encoded, code):
    wide = np.clip(srgb_decode(encoded) @ _TO_WIDE.T, 0, 1) ** (1 / _WIDE_GAMMA)
    gray = wide @ np.array([2449, 4809, 934]) / 8192
    if code == "BW":
        return np.repeat(np.clip(gray, 0, 1)[..., None], 3, -1)
    # Sepia: a constant tint that fades out in the deep shadows and near white, as measured
    # on an α7 V's own sepia pictures.
    level = gray * FULL
    strength = np.clip(np.minimum(level / 1344, (16320 - level) / 1408), 0, 1)
    red, blue = 848 * strength, -1088 * strength
    light = wide @ np.array([0.2126, 0.7152, 0.0722]) * FULL
    toned = np.stack([light + red, light - (red * 0x104C + blue * 0x636) / 8192, light + blue], -1) / FULL
    return srgb_encode(np.clip(toned, 0, 1) ** _WIDE_GAMMA @ np.linalg.inv(_TO_WIDE).T)
