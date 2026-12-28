# Bloom and halation

Research for the Effects tab's Bloom and Halation (requested 2026-12-28): what the two effects are, how other tools make them, and the algorithm in `Packages/EditorCore/Sources/EditorCore/Render/Glow.swift`.

![A synthetic night scene: original, halation 50, bloom 50, and both](images/halation-bloom.jpg)

*From `GLOW_CHECK=<folder> scripts/test-fast.sh --filter GlowCheck` (with `EDITORCORE_RAW_FIXTURES=Fixtures`, it also renders the fixture RAWs). Left to right in each: a lit window with dark glazing bars, a mid-gray wall (not a light), lamps from 2 to 30 px, a sodium lamp, blue and red neon.*

## What they are

**Halation** is a film effect. Light passes through the emulsion (blue-sensitive layer, yellow filter, green layer, red layer), reaches the film base, and some of it reflects off the base's back surface and exposes the emulsion a second time, a short distance away. The red layer sits nearest the base and red light gets furthest through the layers above, so the halo is red, with some orange (green layer) next to the light and none from blue light, which the yellow filter stops. Most stocks have an anti-halation backing; CineStill (motion-picture film with the backing removed) is the well-known exception, and its red halos around street lights and neon are the look people ask for. It shows where bright light meets dark: around lamps and specular highlights, along a bright window's edge, and filling the dark gaps between bright areas (window bars glow red).

**Bloom** is light scattered on its way to the film or sensor: by a diffusion filter (Pro-Mist, Glimmerglass), an old or dirty lens, haze, or scattering inside the emulsion. The scattered light keeps the color of its source, falls off with a long tail (roughly a power of distance), and moves light rather than adding it: shadows next to highlights lift and the highlights give a little up, so contrast drops overall. A "black" diffusion filter scatters mostly from the highlights; a regular one softens everything.

Both are capture effects, so physically they happen before the film's tone curve, on the frame as shot (a light just outside the crop still glows into it).

## How others do it

- **DaVinci Resolve** (Film Look Creator, the Halation and Glow OFX effects) and **Dehancer** (Halation, Bloom): the reference look in grading. Dehancer's halation controls are Source Limiter (threshold), Background Gain, Local and Global Diffusion (size), Amplify (strength), Hue (0 = pure red, 50 = orange near the edge fading to red, 100 = orange) and Blue Comp. Bloom has Highlights (threshold), Details, Diffusion (radius) and Amplify. Their docs say the two usually appear together and that bloom often takes on halation's tint. ([Dehancer: halation](https://blog.dehancer.com/articles/halation), [bloom](https://blog.dehancer.com/articles/bloom-what-it-is-and-how-it-works/))
- **Open DCTLs**: [thatcherfreeman/utility-dctls `Halation.dctl`](https://github.com/thatcherfreeman/utility-dctls/blob/main/Effects/Halation.dctl) works in scene-linear light with no threshold: a red-weighted source (film base color 1, 0.1, 0.1), blurred per channel with a Gaussian or exponential kernel, added back with gains of 2^−3 (red), then 1.4 stops less per layer for green and blue, and an optional inverse "red-shift correction" so a flat field stays unchanged.
- **Write-ups**: [Alex Castronovo](https://articles.alexcastronovo.com/article/2/from-code-to-kodachrome-film-emulation-from-scratch) soft-thresholds highlights (0.6 to 0.7), blurs with an exponential kernel e^(−r/σ) ("more natural than a Gaussian"), tints by (1.0, 0.05, 0.02) and adds; he notes the two failures to avoid: bright areas brightening and turning red, and skies turning pink. [Deep Analog (arXiv 2608.14702)](https://arxiv.org/pdf/2608.14702) blurs red widest (radii 1.4 : 1.0 : 0.7). [Halation Lab](https://xere.my/journal/halation-lab-how-i-created-an-experimental-tool-to-simulate-film-halation/) thresholds, blurs, tints red-orange and screens it back.
- **Bloom in rendering**: [Spencer et al. 1995, *Physically-based glare effects*](http://luthuli.cs.uiuc.edu/~daf/courses/rendering/papers3/spencer95.pdf) models the point spread as a power law. Real-time engines approximate a long-tailed spread with a downsampling pyramid and a sum of blurs, usually with a soft-knee bright pass (`max(soft, b − t) / b`). An energy-conserving variant weights octaves by σ^(2−α) to follow r^−α ([an example](https://github.com/storytold/effectcraft/pull/2154)).

The common recipe is threshold → blur (wider for red) → tint → add, in linear light. Where they differ, and where most of the quality is: what counts as "bright" once highlights have clipped, whether light is added or moved, and how the result avoids red skies and gray lamps.

## Our algorithm

Both run in linear light on the graded photo (`GradeGraph`), after the film LUT and masks, before crop and the post-crop vignette and grain. Running after the grade means the threshold follows what the photo looks like, and the light that glows is the light you see.

1. **Highlight expansion.** A photo stores a lamp and a white wall as the same white. Before anything glows, each pixel's brightness `v` (0.2 × luminance + 0.8 × its brightest channel, so a saturated neon clipped in one channel counts as bright) is expanded: unchanged up to 0.5, then exponential, `0.5 + 0.12 (e^((v − 0.5)/0.12) − 1)`, reaching about 16× the knee at white and growing by its own value past white. The color is scaled by the ratio, so its hue is kept. After the glow is added, the result is compressed by the exact inverse (a log shoulder). A pixel the glow doesn't reach comes back unchanged (`GlowTests.flatAreasAreUnchanged`), a clipped lamp that gives light away stays white, and glow landing on something bright rolls off instead of clipping.
2. **Bloom.** The light above the threshold (a soft knee in expanded units; Threshold 0 lets all light scatter, like a diffusion filter; 100 only near-white) is spread by five Gaussians whose widths halve from the widest (Size: 1.2 to 9.6% of the frame's long edge), weighted σ^(2−α) with α = 2.3, a bright core and a long tail. It's energy-conserving: each pixel loses `k × its own scattering light` and gains `k × the spread`, with k up to 0.4 at Amount 100, so a flat area is unchanged and the photo's total light holds.
3. **Halation.** The light above a fixed threshold (0.6), red-weighted (0.6 R + 0.35 G + 0.05 B: what reaches the base), is spread with an exponential fall-off `e^(−r/r0)` (Size: r0 = 0.15 to 2.4% of the frame) for red, and one half as wide for green at 0.3 of red's strength, so the halo is orange beside the light and red further out. Each fall-off is a weighted sum of four of the chain's blurs, around the one whose width is r0, with weights fitted by non-negative least squares on the halo's light at each radius (within 2% of the exponential out to 4 r0); green uses the same weights one level finer, since the levels double in width. It's added only where the halo is brighter than the halating light at that pixel (`max(halo − own, 0)`), so it lands around bright things, never on them: a bright sky keeps its color, and dark window bars between bright panes fill with red, as on film.
4. **Speed.** Both glows start from one pass that thresholds the photo's light pixel by pixel and averages it to half size. Each glow is then a pyramid of small GPU passes, averaged down and brought back up, sized so the glow's widths land right on its levels. Zoomed-in tiles and full-size exports take the light from the presence guide (the 2560 px decode) graded the same way, so the glow matches the preview and a 61 MP export never blurs at full size. With both on, a 2560 px preview frame takes about 1 ms more GPU time on an M4 Pro. "Making it cheap" below has the details.

## Choices and limits

- **Two or three sliders each**, like Vignette and Grain: Bloom Amount, Size, Threshold (default 75: highlights); Halation Amount, Size. Halation's threshold and hue are fixed. A Hue slider (Dehancer's 0 to 100) is the obvious next control if wanted.
- **Expansion is a guess at what clipped.** A bright, saturated flower at the edge of clipping glows more than its brightness suggests; that's also what film does with a bright red. The constants were set by eye on the synthetic scene and the fixtures, not fitted.
- **Small lights glow less than big ones**, because a point holds little light. Real lamps are many stops brighter than the 16× the expansion gives white, so a far-away street light halates less here than on CineStill.
- **The glow comes from the photo at up to 2560 px.** A light a pixel or two across at full size is averaged into its surroundings there (its light is kept, not its brightness), so it glows less than a larger one.
- **Not in Lightroom XMP**: Lightroom has neither, so imported presets never set them.

## Making it cheap

After the first version the request was to measure what the two effects cost and make them cheap on the GPU. The first version blurred with `CIGaussianBlur` on a halving pyramid; the second (shipped) is a chain of custom Metal kernels.

**Measuring.** `GlowProfileTests` (opt-in: `GLOW_PROFILE=1 EDITORCORE_RAW_FIXTURES=$PWD/Fixtures scripts/test-fast.sh --filter GlowProfile`) grades a real ARW with a typical edit and renders the editor's frames with and without the glow, reading each frame's GPU time from its Metal command buffer. Core Image's `kernelExecutionTime` adds up kernels that overlap: it put one frame at 75 ms of GPU time that the GPU finished in 6 ms. `GLOW_PROFILE_ONLY=both CI_PRINT_TREE=4` prints that variant's passes. Replacing one kernel at a time with a single tap showed what each part costs.

GPU time the glow adds to a frame, M4 Pro, median of 15. Old is the `CIGaussianBlur` pyramid, new the chain:

| Frame | Old | New |
| --- | --- | --- |
| Preview 2560 px, bloom 50 | +1.78 ms (16 passes, 22 MP) | +0.63 ms (12 passes, 6.6 MP) |
| Preview, halation 50 | +1.74 ms | +0.75 ms |
| Preview, both 50 | +3.72 ms (29 passes, 40 MP) | +0.99 ms (20 passes, 8.7 MP) |
| Preview, both at their widest | +0.69 ms | +0.99 ms |
| Preview, both at their smallest | | +0.7 ms |
| Full-size tile 1024 px, both 50 | +1.02 ms | +0.91 ms |
| Full-size tile, both at their widest | +3.18 ms | +3.18 ms |
| 61 MP HEIC export, both 50 (wall time) | +46 ms | +18 ms |

The frame without the glow takes 4.0–4.4 ms. The old pyramid was cheap at its widest only because it blurred those sizes on a few tiny levels, which is also where its shape went wrong.

**What costs what.** On the M4 Pro every pass costs about 30 µs, however small it is, so most of what's left is the 20 passes. Before the light pass (step 1 below), each glow's first level read the photo itself, up to 64 pixels for each of its own and each thresholded on its way in: that was half the glow's time. The Gaussians on the way up and the final mix cost almost nothing.

**The chain** (`Glow.Light`, `Glow.Chain`; the structure follows Jimenez's bloom in [*Next Generation Post Processing in Call of Duty: Advanced Warfare*](https://www.iryoku.com/next-generation-post-processing-in-call-of-duty-advanced-warfare/), SIGGRAPH 2014):

1. **Light**, one pass shared by both glows: each source pixel is expanded and thresholded on its own (averaged first, a small light would fall below the threshold), and each 2 × 2 is averaged. Bloom's light goes in red, green and blue, halation's in alpha. The photo is read once. The 2 × 2 average blurs by about half a pixel (σ 0.58), under a fifth of the finest blur the glows make from it. Photos under 1600 px keep a full-size light.
2. **First level**, per glow: each pixel averages the light under a tent `step` light pixels wide each side, each light pixel weighted by the tent's area over it. The weights a light pixel gives add up to the same wherever it falls, so a light keeps all its energy (`GlowTests.chainKeepsASmallLightsLight`). Two light pixels each way come in one linear sample, placed between them by their weights, so a first-level pixel takes 4 to 9 samples.
3. **Halvings**: each level averages the one below with weights 1 3 3 1 each way, in four linear samples.
4. **Back up**, from the coarsest level: each level stretches the coarser one (linear) and adds its own light blurred by a Gaussian 1.5 of its pixels wide (9 × 9 pixels in 25 linear samples). Without that Gaussian, a small light's glow came out square or changed with where it fell. Each level stores the weighted average of the light so far rather than the sum, so a flat field comes back exactly despite the half-float levels. The chain stops at the finest level with any weight, and the final mix stretches it over the frame.
5. **Aligned sizes**: a level's light ends up blurred by `Chain.levelSigma`, which doubles from level to level (1.6, 3.3, 6.6 … first-level pixels). These come from a numerical model of the chain: each level's point spread, its second moment averaged over where a light falls and over steps of 2 to 4. The first step (2 to 4.5 source pixels) is chosen so the glow's own widths land right on a level: bloom's widest blur, or halation's r0. As Size moves, the levels slide with it and the glow keeps its shape.
6. **Halation's fit**: red is four levels (r0's level, two finer, one coarser), green the same weights one level finer. A fifth, coarser level held 2.6% of the light and cost two passes; without it the fit is 1.9% off the exponential instead of 1.7%, and only the tail past 4 r0 is shorter, where the halo is under 2% of its peak.

**Tried and dropped:**

- A fixed first step, with in-between widths blended from the two nearest levels: 18 to 43% off the asked-for shape between levels, so the glow changed shape as Size moved.
- Plain linear upsampling on the way up (Jimenez's tent, without a blur per level): the glow came out square, 39% brighter along the diagonals.
- A "+"-shaped upsample: round on average, but a one-pixel light's glow changed by 15 to 25% with where it fell.
- A first level finer than the half-size light (step 1): the smallest sizes cost 1.8 ms instead of 0.7 ms.
- `clampedToExtent()` on the photo: Core Image copied the whole graded photo to clamp it. The light kernel clamps its own taps instead.

**Limits:**

- **Passes now dominate.** Bloom and halation could share the light's first level and halvings (about 5 fewer passes with both on), but only if halation's widths stopped landing exactly on levels and took fitted weights between them.
- **Zoomed-in tiles at the widest sizes** spend most of their time grading the presence guide, since a wide glow needs most of it. Every tile grades it again; caching the guide's light for the edit would fix that.
- **Small glows give up their finest level** from a half-size light: at 2560 px, a halo shorter than about 13 px or a bloom narrower than about 52 px merges its finest blur into the first level, so its tightest core is a little softer.
- **Past white, a flat area comes back within 0.5%**, not exactly. The glow carries about nine times white's light through half-float levels, which Core Image rounds toward zero.
