"""What a calibration changed: pictures side by side, and the presets as Swift source."""
import json

import numpy as np
from PIL import Image, ImageDraw, ImageFont

import color
import rawbins

BANDS = ["red", "orange", "yellow", "green", "aqua", "blue", "purple", "magenta"]


def write(camera, swift, load, grid_size):
    looks = list(camera.looks)
    fitted = {look: json.loads((camera.work / f"{look}.fit.json").read_text()) for look in looks}
    for look in looks:
        (camera.work / f"{look}.new.json").write_text(json.dumps(fitted[look]["params"]))
        (camera.work / f"{look}.old.json").write_text(json.dumps(fitted[look]["startParams"]))
    (camera.work / "presets.swift").write_text("\n".join(source(i + 1, look, fitted[look]["params"], camera.info.get("extra", {}).get(look)) for i, look in enumerate(looks)) + "\n")

    shown = [s for s in camera.samples("fit") if s.get("show")]
    raws = []
    for sample in shown:
        width, height = grid_size(rawbins.camera_jpeg(camera.path(sample)).shape)
        raws.append({"name": sample["name"], "path": str(camera.path(sample)), "width": width, "height": height})
    variants = [{"name": f"{look}-{kind}", "params": f"{look}.{kind}.json"} for look in looks for kind in ("old", "new")]
    swift(camera, {"step": "render", "raws": raws, "lensCorrection": camera.model == "jpeg", "variants": variants})
    font = ImageFont.load_default(12)
    for sample, raw in zip(shown, raws):
        _, images, _ = load(camera, raw)
        # A camera's own JPEG shows only the look the photo was taken in.
        rows = [sample["look"]] if camera.model == "jpeg" else looks
        width, height = raw["width"] * 2 // 3, raw["height"] * 2 // 3
        label, gap = 24, 6
        sheet = Image.new("RGB", ((width + gap) * 3, (height + label) * len(rows)), "white")
        draw = ImageDraw.Draw(sheet)
        for row, look in enumerate(rows):
            pictures = [images[row]] + [np.fromfile(camera.work / f"{raw['name']}~{look}-{kind}.out", np.float32).reshape(raw["height"], raw["width"], 4)[..., :3] for kind in ("old", "new")]
            target = color.lab(color.blocks(pictures[0], 6))
            for column, (picture, title) in enumerate(zip(pictures, ("camera", "built-in", "new"))):
                x, y = column * (width + gap), row * (height + label)
                pixels = (color.srgb_encode(color.shrink(picture, width, height)) * 255).round().astype(np.uint8)
                sheet.paste(Image.fromarray(pixels), (x, y + label))
                if column:
                    error = color.delta_e(target, color.lab(color.blocks(np.clip(picture, 0, 1), 6))).mean()
                    title += f"   {error:.1f}"
                draw.text((x + 4, y + 3), f"{look}: {title}", fill="black", font=font)
        out = camera.work / f"compare-{raw['name']}.png"
        sheet.save(out)
        print(f"  {out}")
    print(f"  {camera.work / 'presets.swift'}")


def source(number, look, params, extra):
    """One preset in the form `CameraLook` takes."""
    def value(key):
        return f"{round(params.get(key, 0), 2):g}"

    def bands(component):
        return "[" + ", ".join(value(f"color.hsl.{band}.{component}") for band in BANDS) + "]"

    def wheel(name):
        point = params.get(f"grade.{name}", {"x": 0, "y": 0})
        return f"({round(point['x'], 2):g}, {round(point['y'], 2):g})"

    light = ", ".join(f"{k}: {value('light.' + k)}" for k in ("exposure", "contrast", "highlights", "shadows", "whites", "blacks"))
    parts = [f"light: .init({light})", "curve: [" + ", ".join(f"{round(p[1], 3):g}" for p in params["light.toneCurve"]["curve"]) + "]",
             f"saturation: {value('color.saturation')}, vibrance: {value('color.vibrance')}"]
    if any(key.startswith("color.hsl") for key in params):
        parts += [f"hues: {bands('hue')}", f"saturations: {bands('saturation')}", f"luminances: {bands('luminance')}"]
    if any(key.startswith("grade") for key in params):
        parts.append(f"wheels: .init(shadows: {wheel('shadows')}, midtones: {wheel('midtones')}, highlights: {wheel('highlights')})")
    if extra:
        parts.append(extra)
    return f'        preset({number}, "{look}", CameraLook(\n            ' + ",\n            ".join(parts) + "\n        )),"
