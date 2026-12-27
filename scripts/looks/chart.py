"""A color chart written into a real RAW, in place of its picture.

Photos leave gaps: few of them hold purple, magenta or a saturated aqua. So the
calibration also uses a chart of evenly spaced colors at six lightnesses. Its colors go
into the sensor data of an uncompressed RAW, so the app's decoder and the camera's look
both see them exactly as they would see a photo from that camera.
"""
import numpy as np
import rawpy

from color import SRGB_TO_XYZ, WHITE, linear_from_lab

COLUMNS, ROWS, PATCH = 26, 17, 3   # patches of 3 × 3 cells on calibrate.py's grid of 80 × 53
# How much of the sensor's range a white patch fills: about how a metered photo is exposed.
EXPOSURE = 0.5


def colors():
    """The patches' CIELAB: grays, then 24 hues at three chromas and six lightnesses."""
    grays = [(L, 0, 0) for L in np.linspace(4, 98, COLUMNS * ROWS - 24 * 3 * 6)]
    around = np.radians(np.arange(0, 360, 15))
    hues = [(L, c * np.cos(h), c * np.sin(h)) for L in (18, 32, 46, 60, 74, 88) for c in (15, 32, 52) for h in around]
    return np.array(grays + hues, float)


def cells(columns=80):
    """Which of the grid's cells are the middle of a patch."""
    return np.array([(PATCH * row + 1) * columns + PATCH * column + 1 for row in range(ROWS) for column in range(COLUMNS)])


def write(template, out):
    """Writes the chart into a copy of `template`, an uncompressed RAW with 16-bit samples."""
    data = bytearray(open(template, "rb").read())
    with rawpy.imread(str(template)) as raw:
        mosaic, filters, size = raw.raw_image, raw.raw_colors, raw.sizes
        row = mosaic.shape[0] // 2
        at = data.find(mosaic[row].astype("<u2").tobytes()[400:1200]) - 400 - row * mosaic.shape[1] * 2
        assert at > 0, f"{template} isn't stored as plain 16-bit samples"
        black, white = raw.black_level_per_channel[0], raw.white_level
        balance = np.array(raw.camera_whitebalance[:3]) / raw.camera_whitebalance[1]
        to_camera = raw.rgb_xyz_matrix[:3]
        filters = np.where(filters == 3, 1, filters).copy()
        # Only the picture itself changes: decoders measure black in the sensor's border.
        values = mosaic.copy()
    xyz = np.clip(linear_from_lab(colors()), 0, None) @ SRGB_TO_XYZ.T
    camera = np.clip(xyz @ to_camera.T / (to_camera @ WHITE), 0, None) * EXPOSURE / balance
    # A fixed shuffle, so neighbors differ and nothing in the decoder takes them for one object.
    camera = camera[order()].reshape(ROWS, COLUMNS, 3)
    pitch_x, pitch_y = size.crop_width * PATCH / 80, size.crop_height * PATCH / (80 * size.crop_height / size.crop_width)
    left, top = size.crop_left_margin, size.crop_top_margin
    column = np.minimum(np.arange(size.crop_width) // pitch_x, COLUMNS - 1).astype(int)
    for y in range(size.crop_height):
        line = min(int(y // pitch_y), ROWS - 1)
        across = np.s_[top + y, left:left + size.crop_width]
        values[across] = black + (white - black) * camera[line, column, filters[across]]
    data[at:at + values.size * 2] = values.astype("<u2").tobytes()
    open(out, "wb").write(data)


def order():
    return np.random.default_rng(1).permutation(COLUMNS * ROWS)
