# Calibrating the camera looks

The built-in Sony Creative Looks and Fujifilm film simulations are ordinary slider values. `just calibrate-looks` works them out: it renders many RAWs in every look the way the camera would, and fits the sliders until the app's own render comes as close as it can. No Sony or Fujifilm data ends up in the app, only slider values.

```sh
just calibrate-looks sony          # download, validate, fit and report (about 2 minutes after the download)
just calibrate-looks fujifilm fit  # one step: fetch, validate, fit or report
```

Results land in `build/looks/<camera>/`: `compare-*.png` (camera, built-in preset and new preset side by side) and `presets.swift`, to paste into `SonyLooks.swift` or `FilmSimulations.swift`.

## How it works

1. **Fetch.** `scripts/looks/cameras/<camera>.json` lists the sample RAWs with their addresses and hashes. Most are CC0 files from [raw.pixls.us](https://raw.pixls.us); some are this repo's `Fixtures/`.
2. **Reference.** A model of the camera turns each RAW into a picture in *every* look, so one RAW stands in for ten or fourteen photos.
   - **Sony** (`sony.py`): an ARW stores the parameters of all the camera's looks. The module reads them from the file and applies them.
   - **Fujifilm** (`fuji.py`): openly licensed measurements of an X-T5 by the LightCraft project, for the eleven color simulations. Acros, Monochrome and Sepia were measured for this script from X100VI photos.
3. **Validate.** Each RAW rendered in the look it was shot in is compared with the camera's own JPEG inside it. That is the proof the references can be trusted.
4. **Fit.** Flat patches of color from all the photos, and from a color chart, are fitted together, with real renders through `GradeGraph` (`LookCalibrationTests`, Levenberg-Marquardt on CIEDE2000). Every slider has a small cost, so one that hardly helps stays at 0.
5. **Hold out.** The fit is repeated five times, each time without a fifth of the scenes, and scored on those. "Held out" in the table is what a new photo can expect.

**The chart.** Photos rarely hold purple, magenta or strong aqua. `chart.py` writes 442 known colors into the sensor data of a real uncompressed RAW, so the app's decoder and the camera model see the same patches.

**Light and white balance.** Presets leave white balance as shot, and that already evens out the color of the light. Sony cameras also change a look's colors a little in warm light (below about 4100 K). That moves a look by 0.6 to 1.6 ΔE2000 on average (VV2: 2.5, BW and SE: 0), so the presets use the daylight version.

**Exposure.** Presets aim for the plain look. What the camera does to one photo (Dynamic Range Optimizer, D-Range Priority, DR200/400) isn't part of it; "Match camera JPEG" covers that.

## Results, December 2026

Mean ΔE2000 to the camera over the photos; about 1 is a just-visible difference side by side. "Held out" are photos the fit didn't see.

| Look | No preset | Old preset | New preset | Held out |
| --- | ---: | ---: | ---: | ---: |
| ST | 2.8 | 2.7 | 1.2 | 1.5 |
| PT | 2.1 | 2.1 | 1.3 | 1.4 |
| NT | 3.4 | 2.3 | 1.1 | 1.3 |
| VV | 3.4 | 3.6 | 1.5 | 1.6 |
| VV2 | 6.4 | 6.7 | 1.5 | 1.7 |
| FL | 7.0 | 2.9 | 2.0 | 2.3 |
| IN | 9.2 | 7.9 | 2.0 | 2.3 |
| SH | 13.3 | 11.4 | 1.6 | 1.8 |
| BW | 11.5 | 2.3 | 1.4 | 1.5 |
| SE | 18.3 | 8.3 | 1.7 | 1.9 |
| Provia | 3.2 | 3.2 | 1.5 | 1.8 |
| Velvia | 3.7 | 3.5 | 1.7 | 2.1 |
| Astia | 2.9 | 3.1 | 1.6 | 1.9 |
| Classic Chrome | 5.0 | 4.6 | 2.0 | 2.3 |
| Classic Neg. | 6.8 | 4.9 | 2.1 | 2.5 |
| Nostalgic Neg. | 3.9 | 4.1 | 1.8 | 2.2 |
| Pro Neg. Hi | 3.8 | 3.4 | 1.5 | 1.8 |
| Pro Neg. Std | 3.9 | 3.7 | 1.6 | 1.9 |
| Eterna | 4.7 | 4.8 | 1.8 | 1.9 |
| Eterna Bleach Bypass | 7.6 | 3.6 | 1.7 | 2.1 |
| Reala Ace | 2.8 | 2.8 | 1.7 | 1.9 |
| Acros | 10.9 | 2.3 | 1.8 | 2.0 |
| Monochrome | 10.9 | 2.2 | 1.8 | 1.9 |
| Sepia | 17.0 | 5.4 | 2.4 | 2.5 |

How close the references are to the cameras' JPEGs (mean ΔE2000): 1.2 to 2.2 for most Sony files, with Dynamic Range Optimizer explaining the rest (up to 7); 0.7 to 1.0 for the X100VI series in twelve simulations.

Not checked against a real JPEG, for lack of one: PT, VV2, IN, SH, BW and SE (the same arithmetic as the others with their own tables; Sepia's tint was measured on an α7 V), and Acros and Monochrome without a color filter.

## Adding a camera

For a camera without a model, its own JPEGs are the reference:

1. Put the camera on a tripod in steady daylight, with a scene of many colors: a color chart if you have one, skin, foliage, sky, fabrics.
2. Set a fixed white balance and manual exposure, f/5.6 to f/8 (no dark corners), and turn off Dynamic Range Optimizer, D-Range Priority, Active D-Lighting or the like.
3. Shoot RAW+JPEG or RAW once in every look. Repeat with a few scenes: with one, there's nothing to hold out and the fit leans on that scene's colors.
4. Add `scripts/looks/cameras/<camera>.json` with `"model": "jpeg"`, the `looks`, which of them are `monochrome`, and one sample per RAW: `name`, `file` (in the cache folder), `look` and `scene`.
5. Run `just calibrate-looks <camera>`.

The same series from an α7R V would settle the six Sony looks above. Add those RAWs to `sony.json` with their `look`, and `validate` compares them.
