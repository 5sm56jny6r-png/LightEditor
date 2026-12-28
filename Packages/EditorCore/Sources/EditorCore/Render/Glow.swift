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
/// The blurs are wide, so they run on a copy of at most a few thousand pixels: the
/// photo itself in the preview, or the presence guide graded the same way for
/// zoomed-in tiles and full-size exports (`GradeGraph`). Every radius is a fraction
/// of the frame, so previews and exports match.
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
        let smallLongEdge = Double(max(smallExtent.width, smallExtent.height))
        let empty = CIImage(color: .black).cropped(to: extent)

        // Thresholds in linear brightness; the kernels expand them like the pixels.
        let bloomThreshold = bloomThresholdLevel((recipe.scalar(.bloomThreshold) ?? 75) / 100)
        let halationThreshold = Self.halationThreshold

        var bloomLight = empty
        if bloom > 0 {
            let pass = compiled.bloomSource.apply(extent: smallExtent, arguments: [small, Float(bloomThreshold)]) ?? small
            let levels = pyramid(pass)
            let sigmas = bloomSigmas(size: (recipe.scalar(.bloomSize) ?? 50) / 100).map { $0 * smallLongEdge }
            let weights = bloomWeights
            bloomLight = compiled.bloomMix.apply(extent: extent, arguments: sigmas.map { blur(levels, sigma: $0, to: extent) } + [
                CIVector(x: weights[0], y: weights[1], z: weights[2], w: weights[3]), Float(weights[4]),
            ]) ?? empty
        }

        var halo = empty
        if halation > 0 {
            let pass = compiled.halationSource.apply(extent: smallExtent, arguments: [small, Float(halationThreshold)]) ?? small
            let levels = pyramid(pass)
            let r0 = halationRadius(size: (recipe.scalar(.halationSize) ?? 50) / 100) * smallLongEdge
            let red = halationRedWeights, green = halationGreenWeights
            halo = compiled.halationMix.apply(extent: extent, arguments: halationLadder.map { blur(levels, sigma: $0 * r0, to: extent) } + [
                CIVector(x: red[0], y: red[1], z: red[2], w: red[3]),
                CIVector(x: green[0], y: green[1], z: green[2], w: green[3]),
            ]) ?? empty
        }

        let params = CIVector(x: bloomStrength(bloom), y: bloomThreshold, z: halationStrength(halation), w: halationThreshold)
        return compiled.combine.apply(extent: extent, arguments: [image, bloomLight, halo, params]) ?? image
    }

    // MARK: Shape
    //
    // Sizes are fractions of the frame's long edge. The sliders run 0...1 here.

    /// Bloom's point spread is a sum of Gaussians whose widths halve from the widest
    /// (`size` sets it, 1.2–9.6% of the frame), weighted to follow a power law, as a
    /// diffusion filter's glow does: a bright core and a long, faint tail.
    static func bloomSigmas(size: Double) -> [Double] {
        let widest = 0.012 * pow(2, 3 * min(max(size, 0), 1))
        return (0..<5).map { widest / pow(2, Double($0)) }
    }

    /// The share of the scattered light in each of `bloomSigmas`, widest first:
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

    /// Four Gaussians, in multiples of the fall-off length, that sum to an exponential
    /// fall-off `exp(−r / r0)` (red) and one half as wide (green), fitted by least
    /// squares on the halo's energy. Red reaches further than green, so the halo is
    /// orange next to the light and red beyond it.
    static let halationLadder: [Double] = [0.3, 0.7, 1.5, 3.2]
    static let halationRedWeights: [Double] = [0.0213, 0.1672, 0.6193, 0.1926]
    static let halationGreenWeights: [Double] = [0.1555, 0.5815, 0.2631, 0]

    /// How much of the light above the threshold scatters, at Amount 0...1.
    static func bloomStrength(_ amount: Double) -> Double { 0.4 * amount }

    /// How strongly the light above the threshold re-exposes the film, at Amount 0...1.
    static func halationStrength(_ amount: Double) -> Double { 0.5 * amount }

    /// Threshold 0 scatters all light, as a diffusion filter does; 1 only the brightest
    /// highlights. The slider is even in perceived brightness.
    static func bloomThresholdLevel(_ threshold: Double) -> Double {
        pow(min(max(threshold, 0), 1) * 0.95, 2.2)
    }

    // MARK: Helpers

    /// `image`, then copies of it halving in size, each pixel the average of four in
    /// the one before (a 0.5 scale with linear sampling lands between them), down to
    /// a few dozen pixels. Wide blurs run on a small copy, as in most real-time bloom.
    /// Each copy is rendered on its own: Core Image would otherwise fold the halvings
    /// into one scale that samples 4 of every 64 pixels, and a small light would glow
    /// or not depending on where it fell.
    static func pyramid(_ image: CIImage) -> [CIImage] {
        var levels = [image]
        while levels.count < 8, let last = levels.last, max(last.extent.width, last.extent.height) > 64 {
            levels.append(last.transformed(by: CGAffineTransform(scaleX: 0.5, y: 0.5)).insertingIntermediate(cache: false))
        }
        return levels
    }

    /// The pyramid's first image blurred by `sigma` (in its pixels), stretched over
    /// `extent`. The blur runs on the smallest copy where it still spans
    /// `minLevelSigma` pixels, which leaves the result smooth when enlarged.
    static func blur(_ levels: [CIImage], sigma: Double, to extent: CGRect) -> CIImage {
        let index = min(max(Int(floor(log2(max(sigma, 1) / minLevelSigma))), 0), levels.count - 1)
        let level = levels[index]
        let scale = pow(2, Double(index))
        // Each halving already averaged the light over a box; take that out of the blur.
        let boxVariance = (scale * scale - 1) / 12
        let levelSigma = (max(sigma * sigma - boxVariance, 0)).squareRoot() / scale
        let e = level.extent
        var blurred = level
        if levelSigma >= 0.35 {
            blurred = level.clampedToExtent().applyingGaussianBlur(sigma: levelSigma).cropped(to: e)
        }
        return fitted(blurred, to: extent)
    }

    static let minLevelSigma = 3.0

    /// `image` stretched over `extent` (it covers the same frame at another size).
    private static func fitted(_ image: CIImage, to extent: CGRect) -> CIImage {
        let e = image.extent
        guard e != extent else { return image }
        return image.clampedToExtent()
            .transformed(by: CGAffineTransform(translationX: -e.minX, y: -e.minY)
                .concatenating(CGAffineTransform(scaleX: extent.width / e.width, y: extent.height / e.height))
                .concatenating(CGAffineTransform(translationX: extent.minX, y: extent.minY)))
            .cropped(to: extent)
    }

    // MARK: Kernels

    struct Compiled: @unchecked Sendable {
        let bloomSource: CIColorKernel
        let halationSource: CIColorKernel
        let bloomMix: CIColorKernel
        let halationMix: CIColorKernel
        let combine: CIColorKernel
    }

    static let compiled: Compiled = {
        func kernel(_ name: String, _ body: String) -> CIColorKernel {
            do {
                let kernels = try CIKernel.kernels(withMetalString: Kernels.helpers + shared + body)
                guard let kernel = kernels.first(where: { $0.name == name }) as? CIColorKernel else {
                    fatalError("Missing kernel \(name)")
                }
                return kernel
            } catch {
                fatalError("Kernel \(name) failed to compile: \(error)")
            }
        }
        // Each from its own source string; see `Kernels.compile`.
        return Compiled(
            bloomSource: kernel("bloomSourceKernel", bloomSourceSource),
            halationSource: kernel("halationSourceKernel", halationSourceSource),
            bloomMix: kernel("bloomMixKernel", bloomMixSource),
            halationMix: kernel("halationMixKernel", halationMixSource),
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

    // The light that halates: the red-weighted part above the threshold.
    float halationLight(float3 E, float e, float threshold) {
        return max(dot(E, kHalationSource), 0.0) * glowPass(e, glowExpand(threshold));
    }
    """#

    static let bloomSourceSource = #"""
    // The light that scatters: everything above the threshold, expanded.
    extern "C" [[stitchable]] float4 bloomSourceKernel(coreimage::sample_t s, float threshold) {
        float e;
        float3 E = glowExpandColor(s.rgb, e);
        return float4(max(E * glowPass(e, glowExpand(threshold)), 0.0), 1.0);
    }
    """#

    static let halationSourceSource = #"""
    extern "C" [[stitchable]] float4 halationSourceKernel(coreimage::sample_t s, float threshold) {
        float e;
        float3 E = glowExpandColor(s.rgb, e);
        return float4(float3(halationLight(E, e, threshold)), 1.0);
    }
    """#

    static let bloomMixSource = #"""
    // The bloom's point spread: five blurs of the scattered light, weighted.
    extern "C" [[stitchable]] float4 bloomMixKernel(coreimage::sample_t b0, coreimage::sample_t b1, coreimage::sample_t b2, coreimage::sample_t b3, coreimage::sample_t b4, float4 w, float w4) {
        return float4(b0.rgb * w.x + b1.rgb * w.y + b2.rgb * w.z + b3.rgb * w.w + b4.rgb * w4, 1.0);
    }
    """#

    static let halationMixSource = #"""
    // The halo's red (r) and green (g) spreads from four blurs of the halating light.
    extern "C" [[stitchable]] float4 halationMixKernel(coreimage::sample_t h0, coreimage::sample_t h1, coreimage::sample_t h2, coreimage::sample_t h3, float4 red, float4 green) {
        float4 v = float4(h0.r, h1.r, h2.r, h3.r);
        return float4(dot(v, red), dot(v, green), 0.0, 1.0);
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
            float3 own = max(E * glowPass(e, glowExpand(params.y)), 0.0);
            light += params.x * (bloom.rgb - own);
        }
        // Halation: only where the halo is brighter than the light making it here, so
        // it lands around bright things, not on them.
        if (params.z > 0.0) {
            float own = halationLight(E, e, params.w);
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
