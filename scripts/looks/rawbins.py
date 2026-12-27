"""White-balanced camera RGB from a RAW, averaged over small sensor cells.

The camera models start from the sensor's own numbers, before any color matrix. A
calibration only looks at small images, so there's no demosaicing: each output pixel is
the mean of the red, green and blue photosites in one cell of the filter pattern (2×2 for
Bayer, 6×6 for X-Trans, or a multiple).
"""
import io

import numpy as np
import rawpy
from PIL import Image

from color import srgb_decode


def _upright(image, flip):
    """Turns an image as the RAW's orientation says."""
    return {3: lambda i: i[::-1, ::-1], 5: lambda i: np.rot90(i, 1), 6: lambda i: np.rot90(i, -1)}.get(flip, lambda i: i)(image)


def camera_jpeg(path):
    """The camera's own JPEG, embedded in the RAW: upright, linear sRGB 0…1."""
    with rawpy.imread(str(path)) as raw:
        image = Image.open(io.BytesIO(raw.extract_thumb().data))
        # A quarter of the pixels each way is plenty for comparing blocks.
        image.draft("RGB", (image.width // 4, image.height // 4))
        return _upright(srgb_decode(np.asarray(image.convert("RGB")) / 255), raw.sizes.flip)


def camera_rgb(path, black=None, white=None, cell=None):
    """(height, width, 3) linear camera RGB before white balance, 0…1 of the sensor's range,
    cropped to the picture the camera shows."""
    with rawpy.imread(str(path)) as raw:
        image, colors, size = raw.raw_image_visible, raw.raw_colors_visible, raw.sizes
        pattern = 6 if raw.raw_pattern is not None and raw.raw_pattern.shape[0] == 6 else 2
        cell = cell or 6
        assert cell % pattern == 0, f"cells must be a multiple of {pattern}"
        crop_width, crop_height = size.crop_width, size.crop_height
        if 0 < crop_width <= image.shape[1] and 0 < crop_height <= image.shape[0] and crop_width < 65535:
            left = max(size.crop_left_margin - size.left_margin, 0)
            top = max(size.crop_top_margin - size.top_margin, 0)
        else:
            left, top, crop_width, crop_height = 0, 0, image.shape[1], image.shape[0]
        rows, columns = crop_height // cell, crop_width // cell
        window = np.s_[top:top + rows * cell, left:left + columns * cell]
        image, colors = image[window].astype(np.float32), colors[window]
        # Photosites without a color (past the crop some bodies mark) stay out of every mean.
        known = np.minimum(colors, 3)
        blacks = np.array(raw.black_level_per_channel, np.float32) if black is None else np.full(4, black, np.float32)
        white = white or raw.white_level
        out = np.empty((rows, columns, 3), np.float32)
        for channel, members in enumerate([(0,), (1, 3), (2,)]):
            mask = np.isin(colors, members)
            values = np.where(mask, (image - blacks[known]) / (white - blacks[members[0]]), 0)
            count = mask.reshape(rows, cell, columns, cell).sum((1, 3))
            out[..., channel] = values.reshape(rows, cell, columns, cell).sum((1, 3)) / np.maximum(count, 1)
        flip = size.flip
        balance = np.array(raw.camera_whitebalance[:3], float)
    return _upright(out, flip), balance / balance[1]
