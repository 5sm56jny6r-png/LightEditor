"""What a calibration changed: pictures side by side, and the presets as Swift source."""
import json

import numpy as np
from PIL import Image, ImageDraw, ImageFont

import color
import grade


def write(camera, swift, floats):
    presets = {look: json.loads((camera.work / f"{look}.new.json").read_text()) for look in camera.looks}
    extra = camera.info.get("extra", {})
    (camera.work / "presets.swift").write_text("\n".join(source(i + 1, look, presets[look], extra.get(look)) for i, look in enumerate(camera.looks)) + "\n")

    shown = [s for s in camera.info["samples"] if s.get("show") and (camera.work / f"{s['name']}.base").exists()]
    photos = {s["name"]: np.load(camera.work / f"{s['name']}.photo.npz")["pictures"].astype(float) for s in shown}
    variants = [{"name": f"{look}-{kind}", "params": f"{look}.{kind}.json"} for look in camera.looks for kind in ("old", "new")]
    swift(camera, {"step": "render", "variants": variants,
                   "pictures": [{"name": name, "width": p.shape[2], "height": p.shape[1]} for name, p in photos.items()]})
    font = ImageFont.load_default(12)
    for sample in shown:
        name, images = sample["name"], photos[sample["name"]]
        # A camera's own JPEG shows only the look the photo was taken in.
        rows = [sample["look"]] if camera.model == "jpeg" else camera.looks
        size = images.shape[1:3]
        width, height = size[1] * 2 // 3, size[0] * 2 // 3
        label, gap = 24, 6
        sheet = Image.new("RGB", ((width + gap) * 3, (height + label) * len(rows)), "white")
        draw = ImageDraw.Draw(sheet)
        for row, look in enumerate(rows):
            pictures = [images[camera.looks.index(look)]]
            for kind in ("old", "new"):
                path = camera.work / f"{name}~{look}-{kind}.out"
                pictures.append(floats(path, size))
                path.unlink()
            target = color.lab(color.blocks(pictures[0], 6))
            for column, (picture, title) in enumerate(zip(pictures, ("camera", "built-in", "new"))):
                x, y = column * (width + gap), row * (height + label)
                pixels = (color.srgb_encode(color.shrink(picture, width, height)) * 255).round().astype(np.uint8)
                sheet.paste(Image.fromarray(pixels), (x, y + label))
                if column:
                    error = color.delta_e(target, color.lab(color.blocks(np.clip(picture, 0, 1), 6))).mean()
                    title += f"   {error:.1f}"
                draw.text((x + 4, y + 3), f"{look}: {title}", fill="black", font=font)
        out = camera.work / f"compare-{name}.png"
        sheet.save(out)
        print(f"  {out}")
    print(f"  {camera.work / 'presets.swift'}")


def source(number, look, params, extra):
    """One preset in the form `CameraLook` takes."""
    def value(key, rest=0):
        return f"{round(params.get(key, rest), 2):g}"

    def curve(name, key):
        return f"{name}: [" + ", ".join(f"{round(p[1], 3):g}" for p in params[key]["curve"]) + "]"

    def bands(component):
        return "[" + ", ".join(value(f"color.hsl.{band}.{component}") for band in grade.BANDS) + "]"

    def wheel(name):
        point = params.get(f"grade.{name}", {"x": 0, "y": 0})
        return f"{name}: .init({round(point['x'], 2):g}, {round(point['y'], 2):g}, {value(f'grade.{name}.lum')})"

    light = ", ".join(f"{k}: {value('light.' + k)}" for k in grade.LIGHT)
    keys = [("main", grade.MAIN), ("red", grade.RED), ("green", grade.GREEN), ("blue", grade.BLUE), ("luma", grade.LUMA)]
    curves = (",\n" + " " * 16).join(curve(name, key) for name, key in keys if key in params)
    parts = [f"light: .init({light})", f"curves: .init(\n                {curves}\n            )",
             f"saturation: {value('color.saturation')}, vibrance: {value('color.vibrance')}"]
    if any(key.startswith("color.hsl") for key in params):
        parts += [f"hues: {bands('hue')}", f"saturations: {bands('saturation')}", f"luminances: {bands('luminance')}"]
    wheels = ", ".join(wheel(name) for name in grade.RANGES)
    parts.append(f"wheels: .init({wheels},\n                          blending: {value('grade.blending', 50)}, balance: {value('grade.balance')})")
    if extra:
        parts.append(extra)
    return f'        preset({number}, "{look}", CameraLook(\n            ' + ",\n            ".join(parts) + "\n        )),"
