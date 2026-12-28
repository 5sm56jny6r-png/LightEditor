import CoreImage

/// Bloom and halation: the glow around bright light.
///
/// Bloom is light that a lens, a diffusion filter or haze scatters: a soft glow in
/// the light's own color, strongest around the brightest things, with a long faint
/// tail. Halation is light that went all the way through a color film, bounced off
/// the back of its base and exposed the red layer, and a little of the green, a
/// second time: a red-orange halo where bright light meets dark, orange next to the
/// light and red further out. `docs/spikes/halation-bloom.md` has the research.
///
/// Both run in linear light on the graded photo, after the film LUT and before crop,
/// like the optics and film they imitate: a light just outside the crop still glows
/// into it. A photo stores a lamp and a white wall as the same white, although the
/// lamp is far brighter, so near-white pixels are first expanded back into the light
/// they stand for (`glowExpand`), the glow is added, and the sum is compressed with
/// the exact inverse. Pixels the glow doesn't reach come back unchanged, a lamp that
/// gives light to its bloom stays white, and a glow that lands on something bright
/// rolls off instead of clipping.
///
/// Bloom moves light rather than adding it: what scatters out of a pixel is taken
/// from it, so a flat area stays as it was and the photo's overall brightness holds.
/// Halation only adds, and only outside the light that makes it, so a bright sky
/// doesn't turn pink; the halo shows where bright meets dark, as on film.
///
/// The glows are wide, so they're made from a copy of at most a few thousand pixels:
/// the photo itself in the preview, or the presence guide graded the same way for
/// zoomed-in tiles and full-size exports (`GradeGraph`). Every radius is a fraction
/// of the frame, so previews and exports match. Both glows start from one `Light`,
/// the copy's light above their thresholds at half its size, and each is then one
/// `Chain`: a pyramid of small GPU passes, sized so the glow's widths fall on its
/// levels (`docs/spikes/halation-bloom.md`, "Making it cheap").
public enum Glow {
    /// The longest image the glow blurs run on directly. Bigger ones take their
    /// blurs from a graded copy of the presence guide when there is one.
    public static let maxSourceLongEdge: CGFloat = 3200

    /// Brightness (linear, as `glowLevel` measures it) where halation starts.
    static let halationThreshold = 0.6

    public static func isActive(_ recipe: Recipe) -> Bool {
        (recipe.scalar(.bloomAmount) ?? 0) > 0 || (recipe.scalar(.halationAmount) ?? 0) > 0
    }

    /// Adds bloom and halation to `image`, the graded photo before geometry.
    /// `source` is the same photo graded the same way at a smaller size, for the
    /// blurs; nil blurs `image` itself.
    static func apply(_ recipe: Recipe, to image: CIImage, source: CIImage? = nil) -> CIImage {
        let bloom = min(max((recipe.scalar(.bloomAmount) ?? 0) / 100, 0), 1)
        let halation = min(max((recipe.scalar(.halationAmount) ?? 0) / 100, 0), 1)
        guard bloom > 0 || halation > 0 else { return image }
        let extent = image.extent
        guard extent.width.isFinite, extent.height.isFinite, extent.width >= 1, extent.height >= 1 else { return image }
        let small = source ?? image
        let smallExtent = small.extent
        guard smallExtent.width >= 1, smallExtent.height >= 1 else { return image }
        // The chains work in the small copy's pixels, from the origin.
        let origin = small.transformed(by: CGAffineTransform(translationX: -smallExtent.minX, y: -smallExtent.minY))
        let longEdge = Double(max(smallExtent.width, smallExtent.height))
        let scale = (x: extent.width / smallExtent.width, y: extent.height / smallExtent.height)
        let empty = CIImage(color: .black).cropped(to: extent)

        // Thresholds in linear brightness; the kernels expand them like the pixels.
        let bloomThreshold = bloomThresholdLevel((recipe.scalar(.bloomThreshold) ?? 75) / 100)
        let halationThreshold = Self.halationThreshold

        // Each chain ends smaller than the copy; stretched over the frame.
        func framed(_ glow: (light: CIImage, pixel: Double)) -> CIImage {
            glow.light.clampedToExtent()
                .transformed(by: CGAffineTransform(scaleX: glow.pixel * scale.x, y: glow.pixel * scale.y)
                    .concatenating(CGAffineTransform(translationX: extent.minX, y: extent.minY)))
                .cropped(to: extent)
        }

        // Both glows start from the same light, thresholded once per source pixel.
        let light = Light(of: origin, bloomThreshold: bloomThreshold, halationThreshold: halationThreshold)

        var bloomLight = empty
        if bloom > 0 {
            let chain = Chain(width: bloomWidest(size: (recipe.scalar(.bloomSize) ?? 50) / 100) * longEdge,
                              levelsBelow: bloomWeights.count - 1, levelsAbove: 0, source: smallExtent.size, minStep: light.minStep)
            var weights = chain.noWeights
            for (i, weight) in bloomWeights.enumerated() { chain.add(weight, at: chain.anchor - i, to: &weights, channels: [0, 1, 2]) }
            bloomLight = framed(chain.glow(of: light, halation: false, weights: weights))
        }

        var halo = empty
        if halation > 0 {
            let chain = Chain(width: halationRadius(size: (recipe.scalar(.halationSize) ?? 50) / 100) * longEdge,
                              levelsBelow: -halationLevels.lowerBound, levelsAbove: halationLevels.upperBound,
                              source: smallExtent.size, minStep: light.minStep)
            // Red falls off over the radius, green over half of it: one level finer.
            var weights = chain.noWeights
            for (d, weight) in zip(halationLevels, halationWeights) {
                chain.add(weight, at: chain.anchor + d, to: &weights, channels: [0])
                chain.add(weight, at: chain.anchor + d - 1, to: &weights, channels: [1])
            }
            halo = framed(chain.glow(of: light, halation: true, weights: weights))
        }

        let params = CIVector(x: bloomStrength(bloom), y: bloomThreshold, z: halationStrength(halation), w: halationThreshold)
        return compiled.combine.apply(extent: extent, arguments: [image, bloomLight, halo, params]) ?? image
    }

    // MARK: Shape
    //
    // Sizes are fractions of the frame's long edge. The sliders run 0...1 here.

    /// Bloom's point spread is a sum of five blurs whose widths halve from the widest
    /// (`size` sets it, 1.2–9.6% of the frame), weighted to follow a power law, as a
    /// diffusion filter's glow does: a bright core and a long, faint tail.
    static func bloomWidest(size: Double) -> Double {
        0.012 * pow(2, 3 * min(max(size, 0), 1))
    }

    /// The share of the scattered light in each of the five, widest first:
    /// σ^(2 − α) for a fall-off of r^−α, normalized. α = 2.3.
    static let bloomWeights: [Double] = {
        let alpha = 2.3
        let raw = (0..<5).map { pow(2, -Double($0) * (2 - alpha)) }
        let sum = raw.reduce(0, +)
        return raw.map { $0 / sum }
    }()

    /// The halo's exponential fall-off length, 0.15–2.4% of the frame.
    static func halationRadius(size: Double) -> Double {
        0.0015 * pow(2, 4 * min(max(size, 0), 1))
    }

    /// The halo, on the levels around the one whose width is the fall-off length:
    /// these weights make the red layer's halo fall off as `exp(−r / r0)`, fitted by
    /// least squares on the light at each radius (within 2% of it out to 4 r0).
    /// Green's falls off twice as fast, `exp(−2r / r0)`, which on levels that double
    /// in width is the same weights one level finer. So the halo is orange next to
    /// the light and red beyond it.
    static let halationLevels = -2...1
    static let halationWeights: [Double] = [0.0117, 0.0562, 0.3642, 0.5679]

    /// How much of the light above the threshold scatters, at Amount 0...1.
    static func bloomStrength(_ amount: Double) -> Double { 0.4 * amount }

    /// How strongly the light above the threshold re-exposes the film, at Amount 0...1.
    static func halationStrength(_ amount: Double) -> Double { 0.5 * amount }

    /// Threshold 0 scatters all light, as a diffusion filter does; 1 only the brightest
    /// highlights. The slider is even in perceived brightness.
    static func bloomThresholdLevel(_ threshold: Double) -> Double {
        pow(min(max(threshold, 0), 1) * 0.95, 2.2)
    }

    // MARK: Light

    /// The light both glows start from: bloom's in red, green and blue, halation's in
    /// alpha. Each source pixel is thresholded on its own, since averaged first a small
    /// light would fall below the threshold; then, for a photo of preview size or
    /// more, each 2 × 2 is averaged. That costs the glow nothing it can show (its
    /// finest blur is over five times wider than the average) and reads the photo
    /// once, where each chain's first level reading the photo itself took most of the
    /// glow's time.
    struct Light {
        let image: CIImage
        /// Source pixels per light pixel each way: 1 or 2.
        let factor: Double
        /// The smallest first step a chain from this light takes. From a half-size
        /// light, the light's own pixel: a first level up to four times bigger cost a
        /// small glow over twice the time, for the core of its finest blur. A small
        /// photo's levels may be finer than its pixels: a thumbnail's halo is only a
        /// few pixels wide, and every level of it is small.
        var minStep: Double { factor == 2 ? 2 : 0.25 }

        /// The long edge from which the light is half the size.
        static let halfSizeFrom: CGFloat = 1600

        init(of source: CIImage, bloomThreshold: Double, halationThreshold: Double) {
            let extent = source.extent
            let factor: Double = max(extent.width, extent.height) >= Light.halfSizeFrom ? 2 : 1
            self.factor = factor
            image = Glow.compiled.light.apply(
                extent: CGRect(x: 0, y: 0, width: ceil(extent.width / factor), height: ceil(extent.height / factor)),
                roiCallback: { _, r in CGRect(x: r.minX * factor - 1, y: r.minY * factor - 1,
                                              width: r.width * factor + 2, height: r.height * factor + 2) },
                // Not clamped here: Core Image would copy the whole photo to clamp it.
                // The kernel keeps its taps inside instead.
                arguments: [source, Float(factor), CIVector(x: bloomThreshold, y: halationThreshold)]
            ) ?? CIImage.empty()
        }
    }

    // MARK: Chain

    /// One glow's pyramid, after the bloom of Jimenez's "Next Generation Post
    /// Processing in Call of Duty: Advanced Warfare" (2014): the light is averaged
    /// down level by level, each half the size of the one before, then brought back
    /// up, each level adding its own share of the light, blurred by a Gaussian 1.5 of
    /// its pixels wide. A level's light ends up blurred by `levelSigma`, which doubles
    /// from level to level, so the glow is a weighted sum of blurs whose widths
    /// double. The chain's first level is `step` (2–4) times smaller than the source,
    /// chosen so the glow's own widths fall right on levels: between two levels a mix
    /// of both would change the glow's shape as the Size slider moved.
    ///
    /// Every step keeps all of a light's energy, wherever it falls: the first averages
    /// each light pixel by the area of a tent over it, and the halvings weight 1 3 3
    /// 1. The Gaussian makes the glow round and the same wherever a light falls on a
    /// level's pixels; with less, a small light's glow came out square or lumpy.
    struct Chain {
        /// Source pixels per first-level pixel.
        let step: Double
        /// The level whose blur is the width asked for.
        let anchor: Int
        /// Each level's size in pixels, from the first.
        let sizes: [CGSize]

        /// A chain whose `anchor` level blurs by `width` source pixels, with at least
        /// `levelsBelow` levels up to it and `levelsAbove` past it where it can, for a
        /// source of `source` pixels whose light comes `minStep` source pixels to a
        /// light pixel. Bloom needs four below its widest blur, halation two below and
        /// one above its fall-off length.
        init(width: Double, levelsBelow: Int, levelsAbove: Int, source: CGSize, minStep: Double = 1) {
            let width = max(width, 0.1)
            // The level that needs a step nearest the middle of 2...4, unless that
            // leaves the finer blurs no levels of their own: a glow that's small for
            // the photo then starts from a finer first level.
            let nearest = (1...Chain.maxLevels - levelsAbove).min {
                abs(log2(width / Chain.levelSigma($0) / 2.83)) < abs(log2(width / Chain.levelSigma($1) / 2.83))
            } ?? 1
            var anchor = max(nearest, levelsBelow + 1)
            // But never finer than the light: the finest blurs then share the first
            // level, which costs a small glow some of its sharpest core rather than
            // making the chain several times bigger than the photo.
            while anchor > 1 && width / Chain.levelSigma(anchor) < minStep { anchor -= 1 }
            self.anchor = anchor
            step = min(max(width / Chain.levelSigma(anchor), minStep), 4.5)
            var size = CGSize(width: ceil(source.width / step), height: ceil(source.height / step))
            var sizes = [size]
            for _ in 1..<(anchor + levelsAbove) {
                size = CGSize(width: ceil(size.width / 2), height: ceil(size.height / 2))
                sizes.append(size)
            }
            self.sizes = sizes
        }

        static let maxLevels = 12

        /// The blur a level's light ends up with, in first-level pixels: the halvings
        /// below it, its Gaussian, and the stretches back up. From a model of the
        /// chain (`docs/spikes/halation-bloom.md`); they double from level to level.
        static func levelSigma(_ level: Int) -> Double {
            let measured = [1.596, 3.261, 6.557, 13.131, 26.271, 52.547, 105.096, 210.192]
            return level <= measured.count ? measured[max(level, 1) - 1] : measured[measured.count - 1] * pow(2, Double(level - measured.count))
        }

        /// Per-level weights, all zero: (red, green, blue, unused) for each level.
        var noWeights: [SIMD4<Double>] { Array(repeating: .zero, count: sizes.count) }

        /// Adds `weight` to `level`'s `channels`; a level past either end of the chain
        /// goes to that end.
        func add(_ weight: Double, at level: Int, to weights: inout [SIMD4<Double>], channels: [Int]) {
            let index = min(max(level, 1), sizes.count) - 1
            for channel in channels { weights[index][channel] += weight }
        }

        /// The glow of `light` (bloom's, or halation's in red and green), and the size
        /// of its pixels in the source's: it ends at the finest level with any weight.
        func glow(of light: Light, halation: Bool, weights: [SIMD4<Double>]) -> (light: CIImage, pixel: Double) {
            let kernels = Glow.compiled
            let step = self.step / light.factor   // in light pixels
            func rect(_ level: Int) -> CGRect { CGRect(origin: .zero, size: sizes[level]) }
            var levels = [kernels.prefilter.apply(
                extent: rect(0),
                roiCallback: { _, r in CGRect(x: r.minX * step - step - 1, y: r.minY * step - step - 1,
                                              width: r.width * step + 2 * step + 2, height: r.height * step + 2 * step + 2) },
                arguments: [light.image.clampedToExtent(), Float(step), Float(halation ? 1 : 0)]
            ) ?? CIImage.empty()]
            for level in 1..<sizes.count {
                levels.append(kernels.down.apply(
                    extent: rect(level),
                    roiCallback: { _, r in CGRect(x: r.minX * 2 - 1, y: r.minY * 2 - 1, width: r.width * 2 + 2, height: r.height * 2 + 2) },
                    arguments: [levels[level - 1].clampedToExtent()]
                ) ?? CIImage.empty())
            }
            func vector(_ w: SIMD4<Double>) -> CIVector { CIVector(x: w.x, y: w.y, z: w.z, w: w.w) }
            func share(_ part: SIMD4<Double>, of whole: SIMD4<Double>) -> SIMD4<Double> {
                SIMD4((0..<4).map { whole[$0] > 0 ? part[$0] / whole[$0] : 0 })
            }
            // Back up from the coarsest level, each bringing up the coarser one and
            // adding its own light. Each holds the weighted average of the light so far
            // rather than the sum, so a flat field comes back exactly despite the
            // half-float levels; the weights add up to one, so the last average is the glow.
            let finest = weights.firstIndex { $0 != .zero } ?? 0
            var glow = CIImage.empty()        // the top level has nothing coarser
            var coarser = SIMD4<Double>.zero   // the weight of everything above
            for level in stride(from: sizes.count - 1, through: finest, by: -1) {
                let total = coarser + weights[level]
                glow = kernels.up.apply(
                    extent: rect(level),
                    roiCallback: { index, r in
                        index == 0 ? CGRect(x: r.minX / 2 - 1, y: r.minY / 2 - 1, width: r.width / 2 + 2, height: r.height / 2 + 2) : r.insetBy(dx: -4, dy: -4)
                    },
                    arguments: [glow.clampedToExtent(), levels[level].clampedToExtent(),
                                vector(share(coarser, of: total)), vector(share(weights[level], of: total))]
                ) ?? CIImage.empty()
                coarser = total
            }
            return (glow, self.step * pow(2, Double(finest)))
        }
    }

    // MARK: Kernels

    struct Compiled: @unchecked Sendable {
        let light: CIKernel
        let prefilter: CIKernel
        let down: CIKernel
        let up: CIKernel
        let combine: CIColorKernel
    }

    static let compiled: Compiled = {
        func kernel<Kind: CIKernel>(_ name: String, _ body: String) -> Kind {
            do {
                let kernels = try CIKernel.kernels(withMetalString: Kernels.helpers + shared + body)
                guard let kernel = kernels.first(where: { $0.name == name }) as? Kind else {
                    fatalError("Missing kernel \(name)")
                }
                return kernel
            } catch {
                fatalError("Kernel \(name) failed to compile: \(error)")
            }
        }
        // Each from its own source string; see `Kernels.compile`.
        return Compiled(
            light: kernel("glowLightKernel", lightSource),
            prefilter: kernel("glowPrefilterKernel", prefilterSource),
            down: kernel("glowDownKernel", downSource),
            up: kernel("glowUpKernel", upSource),
            combine: kernel("glowKernel", combineSource)
        )
    }()

    static let shared = #"""
    // ---- Glow: highlight expansion ---------------------------------------------
    // Up to the knee, brightness is taken as it is. Above it, it grows exponentially
    // until white, so a pixel at white carries about 16 times the light of one at the
    // knee, then by its own value beyond white. glowCompress is the exact inverse.

    constant float kGlowKnee = 0.5;
    constant float kGlowShoulder = 0.12;
    constant float kGlowTop = 1.0;

    // Which light the film's red layer sees again: mostly red, some green, no blue.
    constant float3 kHalationSource = float3(0.6, 0.35, 0.05);
    // The green layer's share of the halo, next to red's.
    constant float kHalationGreen = 0.3;

    // Brightness for the expansion and thresholds: mostly the brightest channel, so
    // a saturated neon or a sodium lamp, clipped in one channel, counts as bright.
    float glowLevel(float3 c) {
        return max(0.2 * dot(c, kLuma) + 0.8 * max3(c.r, c.g, c.b), 0.0);
    }

    float glowExpand(float v) {
        if (v <= kGlowKnee) { return v; }
        float t = min(v, kGlowTop);
        return kGlowKnee + kGlowShoulder * (exp((t - kGlowKnee) / kGlowShoulder) - 1.0) + max(v - kGlowTop, 0.0);
    }

    float glowCompress(float e) {
        if (e <= kGlowKnee) { return e; }
        float top = glowExpand(kGlowTop);
        if (e >= top) { return kGlowTop + (e - top); }
        return kGlowKnee + kGlowShoulder * log(1.0 + (e - kGlowKnee) / kGlowShoulder);
    }

    // The share of a pixel's expanded light above a threshold (both expanded), with a
    // soft knee so there's no visible edge where it starts. Threshold 0 passes all.
    float glowPass(float e, float threshold) {
        if (threshold <= 0.0) { return 1.0; }
        float knee = threshold * 0.5;
        float soft = clamp(e - threshold + knee, 0.0, 2.0 * knee);
        soft = soft * soft / (4.0 * knee);
        return max(soft, e - threshold) / max(e, 1e-5);
    }

    // The pixel's light, expanded, and its expanded brightness.
    float3 glowExpandColor(float3 c, thread float &e) {
        float v = glowLevel(c);
        e = glowExpand(v);
        return v > kGlowKnee ? c * (e / v) : c;
    }

    // The light that scatters: everything above the (expanded) threshold.
    float3 bloomLight(float3 E, float e, float threshold) {
        return max(E * glowPass(e, threshold), 0.0);
    }

    // The light that halates: the red-weighted part above the (expanded) threshold.
    float halationLight(float3 E, float e, float threshold) {
        return max(dot(E, kHalationSource), 0.0) * glowPass(e, threshold);
    }

    // ---- Glow: the chain --------------------------------------------------------

    // The area of a tent of half-width 1, from its left end to u; the whole is 1.
    float glowTentArea(float u) {
        u = clamp(u, -1.0, 1.0);
        return u < 0.0 ? 0.5 * (u + 1.0) * (u + 1.0) : 1.0 - 0.5 * (1.0 - u) * (1.0 - u);
    }

    """#

    static let lightSource = #"""
    // The light the glows start from: rgb bloom's, a halation's, each source pixel
    // thresholded on its own, then averaged over `factor` × `factor` of them.
    // thresholds = (bloom, halation), as linear brightness.
    extern "C" [[stitchable]] float4 glowLightKernel(coreimage::sampler s, float factor, float2 thresholds, coreimage::destination dest) {
        float bloomThreshold = glowExpand(thresholds.x), halationThreshold = glowExpand(thresholds.y);
        // Taps past the edge take the edge pixel, as clamping the image would.
        float4 extent = s.extent();
        float2 low = extent.xy + 0.5, high = extent.xy + extent.zw - 0.5;
        float2 first = dest.coord() * factor - 0.5 * factor + 0.5;
        int n = int(factor);
        float4 sum = float4(0.0);
        for (int j = 0; j < n; j++) {
            for (int i = 0; i < n; i++) {
                float4 p = s.sample(s.transform(clamp(first + float2(i, j), low, high)));
                float e;
                float3 E = glowExpandColor(p.rgb, e);
                sum += float4(bloomLight(E, e, bloomThreshold), halationLight(E, e, halationThreshold));
            }
        }
        return sum / float(n * n);
    }
    """#

    static let prefilterSource = #"""
    // The chain's first level: each pixel averages the light under a tent `step`
    // light pixels wide each side, each light pixel weighted by the tent's area over
    // it. Across all first-level pixels a light pixel's weights add up to the same,
    // so a light keeps its energy wherever it falls. Two light pixels each way come
    // in one linear sample, placed between them by their weights. Halation's light
    // goes to red and green, which spread differently on the way up.
    float glowTentWeight(float x, float centre, float step) {
        return glowTentArea((x + 1.0 - centre) / step) - glowTentArea((x - centre) / step);
    }

    extern "C" [[stitchable]] float4 glowPrefilterKernel(coreimage::sampler light, float step, float halation, coreimage::destination dest) {
        float2 centre = dest.coord() * step;
        int2 first = int2(floor(centre - step));
        int2 count = min(int2(ceil(centre + step)) - first, int2(12));
        // Each pair of light pixels: its weight and where between them to sample.
        float wx[6], sx[6], wy[6], sy[6];
        for (int i = 0; i < 6; i++) {
            float x = float(first.x + 2 * i);
            float a = 2 * i < count.x ? glowTentWeight(x, centre.x, step) : 0.0;
            float b = 2 * i + 1 < count.x ? glowTentWeight(x + 1.0, centre.x, step) : 0.0;
            wx[i] = a + b;
            sx[i] = x + 0.5 + (wx[i] > 0.0 ? b / wx[i] : 0.0);
            float y = float(first.y + 2 * i);
            float c = 2 * i < count.y ? glowTentWeight(y, centre.y, step) : 0.0;
            float d = 2 * i + 1 < count.y ? glowTentWeight(y + 1.0, centre.y, step) : 0.0;
            wy[i] = c + d;
            sy[i] = y + 0.5 + (wy[i] > 0.0 ? d / wy[i] : 0.0);
        }
        int2 pairs = (count + 1) / 2;
        float4 sum = float4(0.0);
        for (int j = 0; j < pairs.y; j++) {
            for (int i = 0; i < pairs.x; i++) {
                sum += (wx[i] * wy[j]) * light.sample(light.transform(float2(sx[i], sy[j])));
            }
        }
        return halation > 0.0 ? float4(sum.a, sum.a, 0.0, 0.0) : float4(sum.rgb, 0.0);
    }
    """#

    static let downSource = #"""
    // Half the size: each pixel weights the 4 × 4 below it 1 3 3 1 each way, with four
    // linear samples.
    extern "C" [[stitchable]] float4 glowDownKernel(coreimage::sampler s, coreimage::destination dest) {
        float2 c = dest.coord() * 2.0;
        return 0.25 * (s.sample(s.transform(c + float2(-0.75, -0.75))) + s.sample(s.transform(c + float2(0.75, -0.75)))
                     + s.sample(s.transform(c + float2(-0.75, 0.75))) + s.sample(s.transform(c + float2(0.75, 0.75))));
    }
    """#

    static let upSource = #"""
    // One level back up: the coarser level, stretched, mixed with this level's own
    // light blurred by a Gaussian 1.5 of its pixels wide (nine pixels each way, in five
    // linear samples). The blur makes the glow round and the same wherever a light
    // falls on the level's pixels.
    constant float kGlowBlurOffset[5] = {-3.17404, -1.33925, 0.0, 1.33925, 3.17404};
    constant float kGlowBlurWeight[5] = {0.04367, 0.32304, 0.26658, 0.32304, 0.04367};

    extern "C" [[stitchable]] float4 glowUpKernel(coreimage::sampler coarse, coreimage::sampler fine, float4 coarseWeight, float4 fineWeight, coreimage::destination dest) {
        float2 p = dest.coord();
        float4 light = any(coarseWeight != 0.0) ? coarseWeight * coarse.sample(coarse.transform(p * 0.5)) : float4(0.0);
        if (any(fineWeight != 0.0)) {
            float4 own = float4(0.0);
            for (int j = 0; j < 5; j++) {
                for (int i = 0; i < 5; i++) {
                    float2 at = p + float2(kGlowBlurOffset[i], kGlowBlurOffset[j]);
                    own += (kGlowBlurWeight[i] * kGlowBlurWeight[j]) * fine.sample(fine.transform(at));
                }
            }
            light += fineWeight * own;
        }
        return light;
    }
    """#

    static let combineSource = #"""
    // params = (bloom strength, bloom threshold, halation strength, halation threshold),
    // thresholds as linear brightness.
    extern "C" [[stitchable]] float4 glowKernel(coreimage::sample_t s, coreimage::sample_t bloom, coreimage::sample_t halo, float4 params) {
        // Clear stays clear: Core Image can run this outside the photo (see PreviewRenderer.frame).
        if (s.a <= 0.0) { return s; }
        float e;
        float3 E = glowExpandColor(s.rgb, e);
        float3 light = E;
        // Bloom: the light that scatters out of this pixel leaves it, and what
        // scatters in from around it arrives.
        if (params.x > 0.0) {
            light += params.x * (bloom.rgb - bloomLight(E, e, glowExpand(params.y)));
        }
        // Halation: only where the halo is brighter than the light making it here, so
        // it lands around bright things, not on them.
        if (params.z > 0.0) {
            float own = halationLight(E, e, glowExpand(params.w));
            float red = max(halo.r - own, 0.0);
            float green = max(halo.g - own, 0.0);
            light += params.z * float3(red, kHalationGreen * green, 0.0);
        }
        float v = glowLevel(light);
        if (v > kGlowKnee) { light *= glowCompress(v) / v; }
        return float4(light, s.a);
    }
    """#
}
