import CoreGraphics
import CoreImage
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers
@testable import EditorCore

/// Pictures of bloom and halation to judge by eye: a synthetic night scene with lamps
/// of several sizes and colors, and the fixture RAWs. Set GLOW_CHECK to a folder for
/// the images (and EDITORCORE_RAW_FIXTURES for the RAWs).
@Suite(.serialized) struct GlowCheckTests {
    static var outputDirectory: URL? {
        ProcessInfo.processInfo.environment["GLOW_CHECK"].map { URL(fileURLWithPath: $0) }
    }

    /// The settings each picture shows, by name.
    static let variants: [(String, [ParamKey: Double])] = [
        ("none", [:]),
        ("halation-50", [.halationAmount: 50]),
        ("halation-100", [.halationAmount: 100]),
        ("halation-50-size-100", [.halationAmount: 50, .halationSize: 100]),
        ("bloom-50", [.bloomAmount: 50]),
        ("bloom-100", [.bloomAmount: 100]),
        ("bloom-50-threshold-0", [.bloomAmount: 50, .bloomThreshold: 0]),
        ("bloom-50-size-100", [.bloomAmount: 50, .bloomSize: 100]),
        ("both-50", [.bloomAmount: 50, .halationAmount: 50]),
    ]

    static func recipe(_ values: [ParamKey: Double], extra: [ParamKey: Double] = [:]) -> Recipe {
        var recipe = Recipe()
        for (key, value) in values.merging(extra, uniquingKeysWith: { $1 }) { recipe.setScalar(key, value, at: testClock.now()) }
        return recipe
    }

    @Test(.enabled(if: outputDirectory != nil)) func nightScene() throws {
        let out = try #require(Self.outputDirectory)
        try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        let scene = Self.nightScene()
        for (name, values) in Self.variants {
            let image = GradeGraph.apply(Self.recipe(values), to: scene, inputs: GradeInputs(defaults: .generic))
            try Self.writeJPEG(image, to: out.appending(path: "scene-\(name).jpg"))
        }
    }

    @Test(.enabled(if: outputDirectory != nil && !DecodeTests.fixtureFiles.isEmpty)) func fixtures() async throws {
        let out = try #require(Self.outputDirectory)
        try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        let decoder = RawDecoder(cache: DecodeCache(directory: nil))
        for url in DecodeTests.fixtureFiles where ["arw", "raf"].contains(url.pathExtension.lowercased()) {
            let source = PhotoSource(url: url)
            let info = try await decoder.info(for: source)
            let base = try await decoder.decode(source, rawStage: RawStageParams(), longEdge: 2048).image
            let stem = url.deletingPathExtension().lastPathComponent
            for (name, values) in Self.variants where ["none", "halation-50", "halation-100", "bloom-50", "bloom-50-threshold-0", "both-50"].contains(name) {
                let image = GradeGraph.apply(Self.recipe(values), to: base, inputs: GradeInputs(defaults: info.defaults))
                try Self.writeJPEG(image, to: out.appending(path: "\(stem)-\(name).jpg"))
            }
        }
    }

    /// A dark street at night: lamps from a few pixels to a lit window, a sodium lamp,
    /// blue and red neon, a pale wall and a sky that brightens to white.
    static func nightScene(width: CGFloat = 1600, height: CGFloat = 1000) -> CIImage {
        let frame = CGRect(x: 0, y: 0, width: width, height: height)
        func rect(_ r: CGRect, _ c: (Double, Double, Double)) -> CIImage {
            CIImage(color: CIColor(red: c.0, green: c.1, blue: c.2, alpha: 1, colorSpace: linearSRGB)!).cropped(to: r)
        }
        func disc(_ x: CGFloat, _ y: CGFloat, _ radius: CGFloat, _ c: (Double, Double, Double)) -> CIImage {
            let color = CIColor(red: c.0, green: c.1, blue: c.2, alpha: 1, colorSpace: linearSRGB)!
            let clear = CIColor(red: c.0, green: c.1, blue: c.2, alpha: 0, colorSpace: linearSRGB)!
            return CIFilter(name: "CIRadialGradient", parameters: [
                "inputCenter": CIVector(x: x, y: y), "inputRadius0": max(radius - 0.75, 0), "inputRadius1": radius + 0.75,
                "inputColor0": color, "inputColor1": clear,
            ])!.outputImage!.cropped(to: CGRect(x: x - radius - 2, y: y - radius - 2, width: 2 * radius + 4, height: 2 * radius + 4))
        }
        var image = rect(frame, (0.012, 0.012, 0.016))
        // A sky that brightens to white at the top.
        let sky = CIFilter(name: "CISmoothLinearGradient", parameters: [
            "inputPoint0": CIVector(x: 0, y: height * 0.78), "inputPoint1": CIVector(x: 0, y: height),
            "inputColor0": CIColor(red: 0.02, green: 0.03, blue: 0.06, alpha: 1, colorSpace: linearSRGB)!,
            "inputColor1": CIColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 1, colorSpace: linearSRGB)!,
        ])!.outputImage!.cropped(to: CGRect(x: 0, y: height * 0.78, width: width, height: height * 0.22))
        image = sky.composited(over: image)
        // A street.
        image = rect(CGRect(x: 0, y: 0, width: width, height: height * 0.25), (0.03, 0.028, 0.026)).composited(over: image)
        // A lit window with dark glazing bars, and a pale wall that isn't a light.
        image = rect(CGRect(x: 120, y: 330, width: 180, height: 240), (1.0, 0.95, 0.85)).composited(over: image)
        image = rect(CGRect(x: 205, y: 330, width: 10, height: 240), (0.01, 0.01, 0.01)).composited(over: image)
        image = rect(CGRect(x: 120, y: 445, width: 180, height: 10), (0.01, 0.01, 0.01)).composited(over: image)
        image = rect(CGRect(x: 380, y: 330, width: 220, height: 160), (0.55, 0.55, 0.55)).composited(over: image)
        // White lamps from a few pixels to large, and one past white.
        for (i, radius) in [2.0, 4.0, 8.0, 16.0, 30.0].enumerated() {
            image = disc(720 + CGFloat(i) * 120, 620, radius, (1, 1, 1)).composited(over: image)
        }
        image = disc(1380, 450, 12, (1.6, 1.6, 1.6)).composited(over: image)
        // A sodium lamp, blue and red neon.
        image = disc(760, 420, 12, (1.0, 0.55, 0.12)).composited(over: image)
        image = rect(CGRect(x: 880, y: 410, width: 220, height: 10), (0.12, 0.3, 1.0)).composited(over: image)
        image = rect(CGRect(x: 880, y: 340, width: 220, height: 10), (1.0, 0.08, 0.1)).composited(over: image)
        // Fine bright detail: thin white lines.
        for i in 0..<6 {
            image = rect(CGRect(x: 1200 + CGFloat(i) * 22, y: 300, width: 2, height: 90), (1, 1, 1)).composited(over: image)
        }
        return image.cropped(to: frame)
    }

    static func writeJPEG(_ image: CIImage, to url: URL) throws {
        try RenderContext.shared.writeJPEGRepresentation(
            of: image, to: url, colorSpace: RenderContext.sRGB,
            options: [kCGImageDestinationLossyCompressionQuality as CIImageRepresentationOption: 0.92]
        )
    }
}
