import CoreImage
import Foundation
import simd
import Testing
@testable import EditorCore

/// Grain's Roughness and Color, Softness, and the film stock presets.
@Suite struct FilmTextureTests {
    func render(_ base: CIImage, _ values: [ParamKey: Double]) -> CIImage {
        var recipe = Recipe()
        for (key, value) in values { recipe.setScalar(key, value, at: testClock.now()) }
        return GradeGraph.apply(recipe, to: base, inputs: GradeInputs(defaults: .generic))
    }

    /// A gray strip wide enough that the grain cells are a few pixels across, as in an
    /// export: in anything much smaller they average out, as they would in the photo.
    func strip(_ width: CGFloat = 4096, value: Double = 0.18) -> CIImage {
        CIImage(color: CIColor(red: value, green: value, blue: value, alpha: 1, colorSpace: linearSRGB)!)
            .cropped(to: CGRect(x: 0, y: 0, width: width, height: width / 16))
    }

    /// Mean and spread of each channel, and the spread of each pixel's difference from
    /// its own gray: how much of the grain is color.
    func statistics(_ image: CIImage) -> (mean: SIMD3<Float>, spread: SIMD3<Float>, color: Float) {
        let values = pixels(image).map { SIMD3<Float>($0.x, $0.y, $0.z) }
        let mean = values.reduce(.zero, +) / Float(values.count)
        let variance = values.map { ($0 - mean) * ($0 - mean) }.reduce(.zero, +) / Float(values.count)
        let color = values.map { v -> Float in
            let gray = (v.x + v.y + v.z) / 3
            return ((v.x - gray) * (v.x - gray) + (v.z - gray) * (v.z - gray)) / 2
        }.reduce(0, +) / Float(values.count)
        return (mean, SIMD3(variance.x.squareRoot(), variance.y.squareRoot(), variance.z.squareRoot()), color.squareRoot())
    }

    // MARK: Grain

    /// Roughness and Color at 0 are the grain every earlier version rendered, so old
    /// edits look the same (the vignette-grain golden holds the picture itself).
    @Test func roughnessAndColorAtZeroChangeNothing() {
        let base = solid(0.18, 0.18, 0.18, size: 128)
        let plain = pixels(render(base, [.grainAmount: 50]))
        let zeros = pixels(render(base, [.grainAmount: 50, .grainRoughness: 0, .grainColor: 0]))
        #expect(plain == zeros)
    }

    /// Grain is sized to the frame, so a small preview should show what the export does
    /// when it's seen at that size: each preview pixel the average of the export's pixels
    /// it covers. Cells finer than a pixel used to keep their full strength there, so the
    /// preview's grain was up to twice as strong as the export's.
    @Test func previewGrainLooksLikeTheExportSeenAtItsSize() {
        func spread(_ values: [Float]) -> Float {
            let mean = values.reduce(0, +) / Float(values.count)
            return (values.map { ($0 - mean) * ($0 - mean) }.reduce(0, +) / Float(values.count)).squareRoot()
        }
        for size in [0.0, 25, 100] {
            let values: [ParamKey: Double] = [.grainAmount: 60, .grainSize: size]
            // At 4096 pixels the grain cells are 1.2 to 6 pixels across: drawn as they are.
            let export = pixels(render(strip(), values)).map(\.y)
            for shrink in [4, 8, 16] {
                let width = 4096 / shrink, height = 256 / shrink
                var seen = [Float](repeating: 0, count: width * height)
                for y in 0..<height {
                    for x in 0..<width {
                        var sum: Float = 0
                        for dy in 0..<shrink { for dx in 0..<shrink { sum += export[(y * shrink + dy) * 4096 + x * shrink + dx] } }
                        seen[y * width + x] = sum / Float(shrink * shrink)
                    }
                }
                let expected = spread(seen)
                let preview = statistics(render(strip(CGFloat(width)), values)).spread.y
                #expect(abs(preview / expected - 1) < 0.15, "size \(size) at \(width) px: \(preview) against the export's \(expected)")
            }
        }
    }

    @Test func grainIsGrayUntilColorIsSet() {
        let base = strip()
        let gray = statistics(render(base, [.grainAmount: 60]))
        let colored = statistics(render(base, [.grainAmount: 60, .grainColor: 60]))
        #expect(gray.color < 1e-4, "monochrome grain: \(gray.color)")
        #expect(colored.color > 0.004, "each color its own grain: \(colored.color)")
        // As strong either way, and the photo's brightness is kept.
        #expect(abs(colored.spread.y - gray.spread.y) < gray.spread.y * 0.25, "\(colored.spread) against \(gray.spread)")
        #expect(abs(colored.mean.y - gray.mean.y) < 0.01)
    }

    /// Color grain shows most in the shadows, as in a scan of a negative.
    @Test func colorGrainIsStrongestInTheShadows() {
        func share(_ value: Double) -> Float {
            let image = render(strip(value: value), [.grainAmount: 60, .grainColor: 80])
            let stats = statistics(image)
            return stats.color / max(stats.spread.y, 1e-6)
        }
        #expect(share(0.03) > share(0.6) * 1.2)
    }

    @Test func roughGrainKeepsItsStrengthAndBrightness() {
        let base = strip()
        let smooth = statistics(render(base, [.grainAmount: 50]))
        for roughness in [50.0, 100] {
            let rough = statistics(render(base, [.grainAmount: 50, .grainRoughness: roughness]))
            #expect(abs(rough.spread.y - smooth.spread.y) < smooth.spread.y * 0.4, "roughness \(roughness): \(rough.spread.y) against \(smooth.spread.y)")
            #expect(abs(rough.mean.y - smooth.mean.y) < 0.01)
            #expect(pixels(render(base, [.grainAmount: 50, .grainRoughness: roughness])) != pixels(render(base, [.grainAmount: 50])))
        }
    }

    // MARK: Softness

    @Test(arguments: [0.02, 0.3, 0.9, 1.3])
    func softnessLeavesFlatAreasAlone(value: Double) {
        let base = solid(value, value * 0.8, value * 0.5, size: 64)
        let out = pixel(render(base, [.softness: 100]), x: 32, y: 32)
        #expect(abs(out.x - Float(value)) < 2e-3 * Float(max(value, 1)))
        #expect(abs(out.y - Float(value * 0.8)) < 2e-3 * Float(max(value, 1)))
        #expect(abs(out.z - Float(value * 0.5)) < 2e-3 * Float(max(value, 1)))
        // Out to the very edge of the frame: the blurs average the photo alone.
        let corner = pixel(render(base, [.softness: 100]), x: 0, y: 0)
        #expect(abs(corner.x - Float(value)) < 2e-3 * Float(max(value, 1)))
    }

    /// A frame of `width` with red on the left and green of the same brightness on the right.
    func redAndGreen(width: CGFloat, height: CGFloat = 40) -> CIImage {
        let redGreen = 0.12
        let luma = 0.2126 * 0.5 + 0.7152 * redGreen + 0.0722 * 0.05
        let red = solid(0.5, redGreen, 0.05, size: width), green = solid(0.05, (luma - 0.2126 * 0.05 - 0.0722 * 0.05) / 0.7152, 0.05, size: width)
        return red.cropped(to: CGRect(x: 0, y: 0, width: width / 2, height: height)).composited(over: green)
            .cropped(to: CGRect(x: 0, y: 0, width: width, height: height))
    }

    /// Colors bleed across an edge while its brightness stays.
    @Test func colorsBleedButBrightnessStays() {
        let base = redAndGreen(width: 3000)
        let soft = render(base, [.softness: 100])   // a 7.5 px color blur at this size
        let near = pixel(soft, x: 1502, y: 20), plain = pixel(base, x: 1502, y: 20)
        #expect(near.x > plain.x + 0.05, "red bleeds into the green: \(near) from \(plain)")
        let luma = { (p: SIMD4<Float>) in 0.2126 * p.x + 0.7152 * p.y + 0.0722 * p.z }
        #expect(abs(luma(near) - luma(plain)) < 0.01, "the brightness stays: \(luma(near)) from \(luma(plain))")
        let far = pixel(soft, x: 2900, y: 20)
        #expect(abs(far.x - plain.x) < 0.005, "far from the edge, nothing changes")
    }

    @Test func softnessSoftensFineDetail() {
        let base = edgeImage(width: 3000, height: 40, dark: 0.05, bright: 0.6)
        let soft = render(base, [.softness: 100])   // a 1.8 px blur of brightness at this size
        let step = (0..<3000).first { pixel(base, x: CGFloat($0), y: 20).y > 0.3 }!
        #expect(pixel(soft, x: CGFloat(step - 1), y: 20).y > pixel(base, x: CGFloat(step - 1), y: 20).y + 0.02)
        #expect(pixel(soft, x: CGFloat(step), y: 20).y < pixel(base, x: CGFloat(step), y: 20).y - 0.02)
    }

    /// Softness is relative to the frame: a preview and a full-size picture match.
    @Test func previewAndFullSizeMatch() {
        let small = render(redAndGreen(width: 1000, height: 100), [.softness: 100])
        let large = render(redAndGreen(width: 4000, height: 400), [.softness: 100])
        for x in [490.0, 497, 499, 501, 503, 510] {
            let a = pixel(small, x: x, y: 50), b = pixel(large, x: x * 4 + 1.5, y: 200)
            #expect(simd_distance(SIMD3(a.x, a.y, a.z), SIMD3(b.x, b.y, b.z)) < 0.02, "at \(x): \(a) against \(b)")
        }
    }

    // MARK: Presets

    @Test func filmStocksAreBuiltInWithTheirOwnIDs() {
        let presets = FilmStocks.presets
        #expect(Set(presets.map(\.id)).count == presets.count)
        for preset in presets {
            #expect(preset.isBuiltIn && preset.collection == FilmStocks.collection)
            #expect(preset.id.uuidString.hasPrefix("00000000-0000-0000-0005-"), "\(preset.name)")
            for (key, value) in preset.params {
                guard let spec = ParamCatalog.spec(for: key), let number = value.scalarValue else { continue }
                #expect(spec.clamp(number) == number, "\(preset.name): \(key.rawValue) \(number) is out of range")
            }
            // A black-and-white film has gray grain.
            if preset.params[.saturation]?.scalarValue == -100 { #expect(preset.params[.grainColor] == nil, "\(preset.name)") }
        }
    }
}
