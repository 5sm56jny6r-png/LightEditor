"""Color math for the look calibration: sRGB, CIELAB (D65), CIEDE2000 and block averages.

The same definitions as EditorCore's `LabGrid`, so numbers from here and from the Swift
fitter compare directly.
"""
import numpy as np

SRGB_TO_XYZ = np.array([[0.4124564, 0.3575761, 0.1804375], [0.2126729, 0.7151522, 0.0721750], [0.0193339, 0.1191920, 0.9503041]])
WHITE = np.array([0.95047, 1.0, 1.08883])
ADOBE_TO_XYZ = np.array([[0.5767309, 0.1855540, 0.1881852], [0.2973769, 0.6273491, 0.0752741], [0.0270343, 0.0706872, 0.9911085]])
ADOBE_TO_SRGB = np.linalg.inv(SRGB_TO_XYZ) @ ADOBE_TO_XYZ

_BRADFORD = np.array([[0.8951, 0.2664, -0.1614], [-0.7502, 1.7135, 0.0367], [0.0389, -0.0685, 1.0296]])
D50_TO_D65 = np.linalg.inv(_BRADFORD) @ np.diag((_BRADFORD @ WHITE) / (_BRADFORD @ np.array([0.9642, 1, 0.8249]))) @ _BRADFORD


def srgb_decode(v):
    v = np.asarray(v, float)
    return np.where(v <= 0.04045, v / 12.92, ((np.maximum(v, 0.04045) + 0.055) / 1.055) ** 2.4)


def srgb_encode(v):
    v = np.clip(np.asarray(v, float), 0, 1)
    return np.where(v <= 0.0031308, v * 12.92, 1.055 * np.maximum(v, 0.0031308) ** (1 / 2.4) - 0.055)


def lab(linear):
    """Linear sRGB (…, 3) to CIELAB."""
    t = np.asarray(linear) @ SRGB_TO_XYZ.T / WHITE
    f = np.where(t > 216 / 24389, np.cbrt(np.maximum(t, 1e-9)), (24389 / 27 * t + 16) / 116)
    return np.stack([116 * f[..., 1] - 16, 500 * (f[..., 0] - f[..., 1]), 200 * (f[..., 1] - f[..., 2])], -1)


def linear_from_lab(values):
    """CIELAB to linear sRGB, unclipped."""
    L, a, b = np.moveaxis(np.asarray(values, float), -1, 0)
    f = (L + 16) / 116
    f = np.stack([f + a / 500, f, f - b / 200], -1)
    t = np.where(f > 6 / 29, f ** 3, (116 * f - 16) * 27 / 24389)
    return t * WHITE @ np.linalg.inv(SRGB_TO_XYZ).T


def shrink(linear, width, height):
    """Area average of a linear image to width × height (exact, with fractional edges)."""
    def axis(a, n):
        a = np.moveaxis(a, 0, -1)
        total = np.concatenate([np.zeros(a.shape[:-1] + (1,)), np.cumsum(a, -1)], -1)
        edges = np.linspace(0, a.shape[-1], n + 1)
        low = np.minimum(edges.astype(int), a.shape[-1] - 1)
        at = total[..., low] + (edges - low) * (total[..., low + 1] - total[..., low])
        return np.moveaxis(np.diff(at, axis=-1) / (a.shape[-1] / n), -1, 0)
    return np.swapaxes(axis(np.swapaxes(axis(linear, height), 0, 1), width), 0, 1)


def blocks(linear, size=8):
    h, w = linear.shape[0] // size, linear.shape[1] // size
    return linear[:h * size, :w * size].reshape(h, size, w, size, -1).mean((1, 3))


def delta_e(p, q):
    """CIEDE2000 (Sharma, Wu and Dalal), elementwise over (…, 3) CIELAB arrays."""
    L1, a1, b1 = np.moveaxis(np.asarray(p, float), -1, 0)
    L2, a2, b2 = np.moveaxis(np.asarray(q, float), -1, 0)
    c = (np.hypot(a1, b1) + np.hypot(a2, b2)) / 2
    g = 0.5 * (1 - np.sqrt(c ** 7 / (c ** 7 + 25.0 ** 7)))
    a1, a2 = (1 + g) * a1, (1 + g) * a2
    c1, c2 = np.hypot(a1, b1), np.hypot(a2, b2)
    h1, h2 = np.degrees(np.arctan2(b1, a1)) % 360, np.degrees(np.arctan2(b2, a2)) % 360
    gray = c1 * c2 == 0
    dh = np.where(gray, 0, (h2 - h1 + 180) % 360 - 180)
    dH = 2 * np.sqrt(c1 * c2) * np.sin(np.radians(dh / 2))
    L, C = (L1 + L2) / 2, (c1 + c2) / 2
    far = np.abs(h1 - h2) > 180
    H = np.where(gray, h1 + h2, (h1 + h2 + np.where(far, np.where(h1 + h2 < 360, 360, -360), 0)) / 2)
    r = np.radians
    t = 1 - 0.17 * np.cos(r(H - 30)) + 0.24 * np.cos(r(2 * H)) + 0.32 * np.cos(r(3 * H + 6)) - 0.20 * np.cos(r(4 * H - 63))
    rc = 2 * np.sqrt(C ** 7 / (C ** 7 + 25.0 ** 7))
    rt = -np.sin(r(60 * np.exp(-((H - 275) / 25) ** 2))) * rc
    l = (L2 - L1) / (1 + 0.015 * (L - 50) ** 2 / np.sqrt(20 + (L - 50) ** 2))
    k, h = (c2 - c1) / (1 + 0.045 * C), dH / (1 + 0.015 * C * t)
    return np.sqrt(np.maximum(l * l + k * k + h * h + rt * k * h, 0))
