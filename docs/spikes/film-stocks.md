# Film stocks

Research for the "Film stocks" presets (requested 2026-12-28): make photos from a digital camera look like good lab scans of popular negative films, especially for portraits. That means film's color, tone, grain and the way colors blend, not dirt, scratches or light leaks. Building them added three controls to Effects: **Softness**, and **Roughness** and **Color** for Grain.

![The fixture DSC06383 in five film stocks, whole and at 100 %: none, Portra 400, Pro 400H, Ultramax 400, CineStill 800T, Tri-X 400](images/film-stocks.jpg)

*From `FILM_CHECK=<folder> EDITORCORE_RAW_FIXTURES=Fixtures scripts/test-fast.sh --filter FilmCheck`. Top: the whole frame at 300 px. Bottom: a 900 px crop of a 4900 px render, scaled to 300 px.*

## What makes a photo look like film

A side-by-side test settled what to aim for: [Film vs digital: can you spot the difference?](https://discuss.pixls.us/t/film-vs-digital-can-you-spot-the-difference/49039) and its PlayRaw, [Kodak Ultramax 400 vs Sony](https://discuss.pixls.us/t/playraw-film-vs-digital-kodak-ultramax-400-vs-sony/49060). The same scene was shot on Kodak Ultramax 400 (scanned on a Noritsu) and on a Sony α7C II (raw), and both files are CC BY-SA 4.0. They aren't in this repo. The things people pointed to as film were:

- **Halation** on bright edges (Effects › Halation, from 1.0.18).
- **Grain you believe**: uneven, a little colored, strongest in the shadows, never a flat digital noise.
- **No sharpening halos**, and fine detail that's a little soft, with colors that bleed slightly into each other.
- **A highlight roll-off**: highlights fade into white rather than clip.

Measuring the two files corrected a wrong first guess. Most "film" presets fade the blacks, but a lab scan is not faded:

- **Shadows are deeper, not lifted.** At the 25th percentile of brightness the scan has L\* 5 against the raw's 15, and at the median 17 against 31. Highlights are about the same. The scan's black sits near L\* 3, not at a gray.
- **Shadows lean olive-green, highlights a little cool.**
- **Saturated colors are compressed**, but warm colors are richer. Greens are darker and less saturated. Hues barely move.

The two frames couldn't be aligned pixel by pixel (they were shot from slightly different places), so these are statistics over the whole frame, not a fitted transform. "Ultramax 400" follows them. The other presets apply the same lessons (deep toe, soft shoulder, chroma compression, weak tinted shadows) to what each film is known for.

## The new controls

All three are new keys in the Effects paste group (`effects.softness`, `effects.grain.roughness`, `effects.grain.color`) with 0 as the default, so old edits render exactly as before and older app versions ignore them.

- **Softness** (Effects › Softness › Amount). Two Gaussian blurs of the graded photo, sized from the frame's long edge: a fine one (0.06 % of the long edge at 100, about the resolution of a 35 mm lab scan) and a wide one (0.25 %, the bleed of the dye layers). The kernel takes the brightness from the fine blur and the color, its ratio to brightness, from the wide one. So detail softens a little, colors bleed a little further, flat areas don't change, and sharpening halos go away. It runs right after the grade, before Bloom and Halation, on the uncropped frame. Its sizes are relative to the frame, so a preview, a zoomed-in tile and a full-size export match (`FilmTextureTests.previewAndFullSizeMatch`).
- **Grain › Roughness.** At 0 it's the fine, even grain of earlier versions, pixel for pixel. Raising it mixes in a second noise field 2.5 times as large, for the clumps of real grain, and steepens and clips the noise so it reads as crisp specks instead of a blur.
- **Grain › Color.** At 0 the grain is gray, as before. Raising it gives each of red, green and blue some grain of its own, like the three dye layers of color film, most in the shadows (`t = color × (1 − 0.6 v)`).

Lightroom's Grain Roughness (`crs:GrainFrequency`) now imports to Roughness. Lightroom has no Softness or grain color.

### What it costs

GPU time added to a frame, from the Metal command buffer, on an M4 Pro (`GLOW_PROFILE=1 EDITORCORE_RAW_FIXTURES=$PWD/Fixtures scripts/test-fast.sh --filter GlowProfile`):

| Frame | Softness 40 | Grain 30 | Grain 30, Roughness 50, Color 30 | A whole film stock |
| --- | --- | --- | --- | --- |
| Preview, 2560 px | +2.1 ms | +1.0 ms | +1.8 ms | +4.8 ms (8.8 ms in all) |
| 61 MP HEIC export (wall time) | +34 ms at Softness 100 | | | +152 ms (609 ms in all) |

"A whole film stock" is Softness 45, Grain 26 with Roughness 50 and Color 25, and Halation 15. That fits a 60 Hz frame on this Mac with room to spare. The M1 iPad Pro is the floor to check on a device. If Softness turns out too slow there, its wide blur could run at half size.

## The presets

Built in, in their own "Film stocks" section of the Presets tab, after the camera-independent presets. Each sets Light, Color, the color wheels and Effects (Grain, Softness, Halation, Bloom). Each is set by eye, on portraits and on the fixtures, from what its film is known for. Nothing was fitted, apart from Ultramax 400's tone and colors, which were moved toward the measured Ultramax scan.

| Preset | Film | Character |
| --- | --- | --- |
| Portra 160 | Kodak Portra 160 | The softest and most natural, very fine grain |
| Portra 400 | Kodak Portra 400 | Warm, glowing skin and creamy highlights |
| Portra 800 | Kodak Portra 800 | Warmer, richer and grainier, for dim light |
| Pro 400H | Fujifilm Pro 400H, overexposed | Airy and pastel, mint greens, soft pink skin |
| Ultramax 400 | Kodak Ultramax 400 | Deep olive shadows, rich warm colors, darker greens |
| Gold 200 | Kodak Gold 200 | Golden and nostalgic |
| Ektar 100 | Kodak Ektar 100 | Vivid and crisp, deep blues, the finest grain |
| CineStill 800T | CineStill 800T | Teal shadows and red halos round the lights |
| Tri-X 400 | Kodak Tri-X 400 | Punchy, deep blacks, gritty grain |
| HP5 Plus | Ilford HP5 Plus | Softer, with a long tonal range |

They're named after their films (the maintainer's call, 2026-12-28), as the Fujifilm simulations are. Film names are trademarks, so App Store text never uses them, and Settings › Licenses says they belong to their owners.

Rules they follow, checked by `BuiltInLookTests` and `PresetSafetyTests` with the other built-ins:

- **Whites stay white.** Every tone curve, the RGB one and each color one, ends at 1, and no preset sets a highlight color wheel, since the wheels tint even pure white. Highlight tints go in the color curves' 0.8 and 0.9 points instead.
- **Shadow tints are weak** (wheel strength 0.04 to 0.14). Stronger ones turned dark backgrounds green or teal.
- **Gray ramps stay in order** and hues don't jump, as for the camera looks. The test strips the presets' grain, softness and glow first, since those are meant to change pixels.

## What wasn't used, and why

- **[spektrafilm](https://github.com/andreavolpato/spektrafilm)** (formerly agx-emulsion; also a darktable module) simulates film physically from the manufacturers' spectral data: exposure, development, then printing or scanning. It's the most faithful open model. But the code is GPL-3.0, its profiles and LUTs, "and any other format that encodes the same content", are CC BY-SA 4.0, and the author asks that work "directly inspired by its methods" be GPL too. LightEditor is MIT and ships on the App Store, so none of its code, data or derived LUTs are used. A spectral pipeline would also replace the grade instead of being presets of it.
- **Per-grain rendering** (Newson et al., ["Realistic film grain rendering"](https://www.ipol.im/pub/art/2017/192/), IPOL 2017) draws every silver grain as a Boolean model of discs. It looks the most real, but costs far more than a 16 ms frame allows at 61 MP. Two noise fields with a steepened mix get most of the look.
- **Dirt, scratches, light leaks, frame borders and gate weave**: the request ruled them out.
- **Real stock data**: a fit like `just calibrate-looks` needs pairs of the same scene on a camera and on film. The Ultramax pair is the only free one found, and it can't be aligned. A maintainer's own raw and film scan pairs would make a fitted version possible.

## Limits

- **Softness is not a lens model.** It doesn't vary across the frame and doesn't change with aperture. Halation and Bloom handle the glow.
- **The grain doesn't follow the film's own curve.** Real grain depends on density; here Amount sets it, a little stronger in the shadows when Color is up.
- **One look per film, on every camera.** Unlike the Fujifilm simulations, these don't have a version per camera maker.
