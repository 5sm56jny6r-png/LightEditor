import CoreImage
import Foundation
import Testing
@testable import EditorCore

/// The built-in camera looks are fitted numbers (`scripts/looks/calibrate.py`), so these
/// check what a fit can get wrong between and beyond the colors it saw. The film stocks
/// are set by hand, and are held to the same.
@Suite struct BuiltInLookTests {
    static let looks = SonyLooks.presets + FilmSimulations.presets + FilmSimulations.onSony + FilmStocks.presets

    /// One row of pixels through a preset, clipped to 0...1 like the screen and saved files.
    private func render(_ pixels: [SIMD4<Float>], _ preset: Preset, amount: Double = 1) -> [SIMD4<Float>] {
        let recipe = Recipe().applying(preset, amount: amount, defaults: .generic, stamp: testClock.now())
        // Grain, softness and glow work on a picture, not on a row of loose colors.
        var colorsOnly = recipe
        for key in [ParamKey.grainAmount, .softness, .halationAmount, .bloomAmount] { colorsOnly.set(key, nil, at: testClock.now()) }
        let bounds = CGRect(x: 0, y: 0, width: pixels.count, height: 1), rowBytes = pixels.count * 16
        let image = CIImage(bitmapData: pixels.withUnsafeBufferPointer { Data(buffer: $0) }, bytesPerRow: rowBytes,
                            size: bounds.size, format: .RGBAf, colorSpace: nil)
        var out = pixels
        out.withUnsafeMutableBytes {
            RenderContext.shared.render(GradeGraph.apply(colorsOnly, to: image, inputs: GradeInputs(defaults: .generic)),
                                        toBitmap: $0.baseAddress!, rowBytes: rowBytes, bounds: bounds, format: .RGBAf, colorSpace: nil)
        }
        return out.map { $0.clamped(lowerBound: .zero, upperBound: .one) }
    }

    private func lab(_ pixel: SIMD4<Float>) -> (L: Double, a: Double, b: Double) {
        LabGrid.lab(linear: Double(pixel.x), Double(pixel.y), Double(pixel.z))
    }

    /// A gray ramp from black to a stop past white never gets darker again.
    @Test(arguments: looks, [0.5, 1]) func brighterStaysBrighter(look: Preset, amount: Double) {
        let ramp = (0..<256).map { i in
            let v = Float(ColorMath.srgbToLinear(Double(i) / 200))
            return SIMD4<Float>(v, v, v, 1)
        }
        let light = render(ramp, look, amount: amount).map { lab($0).L }
        for (index, pair) in zip(light, light.dropFirst()).enumerated() {
            #expect(pair.1 > pair.0 - 0.15, "\(look.name) darkens at step \(index)")
        }
        #expect(light[0] < 25 && light[200] > 85, "\(look.name): black \(light[0]), white \(light[200])")
    }

    /// Blown highlights come out as clean white, not tinted by a color curve's end.
    @Test(arguments: looks) func blownHighlightsStayWhite(look: Preset) {
        for pixel in render([1, 1.05, 1.25, 2].map { SIMD4<Float>($0, $0, $0, 1) }, look).map(lab) {
            // Sepia keeps some of its tone until the very top.
            #expect(hypot(pixel.a, pixel.b) < (["SE", "Sepia"].contains(look.name) ? 4 : 2), "\(look.name) tints white: \(pixel)")
        }
    }

    /// Around the color circle, neighboring hues stay neighbors: no jumps to band a sky or
    /// skin, and no two hues trading places.
    @Test(arguments: looks.filter { $0.params[.saturation]?.scalarValue != -100 }) func huesStayInOrder(look: Preset) {
        let count = 180
        let circle = (0..<count).map { i -> SIMD4<Float> in
            let hue = Double(i) / Double(count) * 2 * .pi, chroma = 25.0
            // CIELAB L 55 at a constant chroma, to linear sRGB.
            let y = (55.0 + 16) / 116, x = y + chroma * cos(hue) / 500, z = y - chroma * sin(hue) / 200
            let (X, Y, Z) = (x * x * x * 0.95047, y * y * y, z * z * z * 1.08883)
            return SIMD4<Float>(Float(3.2404542 * X - 1.5371385 * Y - 0.4985314 * Z), Float(-0.9692660 * X + 1.8760108 * Y + 0.0415560 * Z),
                                Float(0.0556434 * X - 0.2040259 * Y + 1.0572252 * Z), 1)
        }
        let labs = render(circle, look).map(lab)
        for i in labs.indices {
            let p = labs[i], q = labs[(i + 1) % count]
            var turn = atan2(q.b, q.a) - atan2(p.b, p.a)
            if turn < -.pi { turn += 2 * .pi } else if turn > .pi { turn -= 2 * .pi }
            #expect(turn > 0, "\(look.name) reverses hues near \(i * 2)°")
            #expect(LabGrid.deltaE2000(p, q) < 2.5, "\(look.name) jumps near \(i * 2)°")
        }
    }
}
