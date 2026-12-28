import CoreGraphics
import CoreImage
import Foundation
import Testing
@testable import EditorCore

/// Pictures of the film stock presets to judge by eye: every fixture RAW in each, whole
/// and as a 100% crop of a 16 MP picture. Set FILM_CHECK to a folder for the images
/// (and EDITORCORE_RAW_FIXTURES for the RAWs); FILM_CHECK_ONLY to one RAW's name.
@Suite(.serialized) struct FilmCheckTests {
    static var outputDirectory: URL? {
        ProcessInfo.processInfo.environment["FILM_CHECK"].map { URL(fileURLWithPath: $0) }
    }

    /// Where each RAW's crop sits, as fractions of the picture from its top left.
    static let crops: [String: CGPoint] = [
        "DSC06383": CGPoint(x: 0.37, y: 0.27),
        "DSC04319": CGPoint(x: 0.5, y: 0.33),
        "DSC04921": CGPoint(x: 0.5, y: 0.5),
        "DSCF2030": CGPoint(x: 0.5, y: 0.6),
        "mairi": CGPoint(x: 0.5, y: 0.35),
        "sony": CGPoint(x: 0.34, y: 0.48),
    ]

    /// Exposure a photo needs before any look, as a person editing it would set.
    static let exposure: [String: Double] = ["mairi": 1.0]

    @Test(.enabled(if: outputDirectory != nil && !DecodeTests.fixtureFiles.isEmpty)) func fixtures() async throws {
        let out = try #require(Self.outputDirectory)
        try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        let decoder = RawDecoder(cache: DecodeCache(directory: nil))
        let only = ProcessInfo.processInfo.environment["FILM_CHECK_ONLY"]
        var looks: [(String, Recipe)] = [("none", Recipe())]
        if let sweep = ProcessInfo.processInfo.environment["FILM_CHECK_SWEEP"] {
            // name=key:value,key:value;name=... on top of nothing, to compare settings.
            looks = []
            for item in sweep.split(separator: ";") {
                let parts = item.split(separator: "=", maxSplits: 1)
                var recipe = Recipe()
                if parts.count == 2 {
                    for pair in parts[1].split(separator: ",") {
                        let kv = pair.split(separator: ":")
                        if let value = Double(kv[1]) { recipe.setScalar(ParamKey(String(kv[0])), value, at: testClock.now()) }
                    }
                }
                looks.append((String(parts[0]), recipe))
            }
        }
        for preset in ProcessInfo.processInfo.environment["FILM_CHECK_SWEEP"] != nil ? [] : FilmStocks.presets + FilmSimulations.presets.filter({ ["Pro Neg. Std"].contains($0.name) }) {
            var recipe = Recipe()
            for (key, value) in preset.params { recipe.set(key, value, at: testClock.now()) }
            looks.append((preset.name, recipe))
        }
        let folder = URL(fileURLWithPath: ProcessInfo.processInfo.environment["EDITORCORE_RAW_FIXTURES"] ?? "")
        let raws = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
            .filter { ["arw", "raf", "orf", "dng", "nef", "cr3"].contains($0.pathExtension.lowercased()) }
        for url in raws {
            let stem = url.deletingPathExtension().lastPathComponent
            if let only, only != stem { continue }
            let source = PhotoSource(url: url)
            let info = try await decoder.info(for: source)
            let small = try await decoder.decode(source, rawStage: RawStageParams(), longEdge: 1600).image
            let large = try await decoder.decode(source, rawStage: RawStageParams(), longEdge: 4900).image
            let at = Self.crops[stem] ?? CGPoint(x: 0.5, y: 0.5)
            let side: CGFloat = 900
            let crop = CGRect(x: (large.extent.width * at.x - side / 2).rounded(), y: (large.extent.height * (1 - at.y) - side / 2).rounded(),
                              width: side, height: side)
            for (name, look) in looks {
                var recipe = look
                if let extra = Self.exposure[stem] {
                    recipe.setScalar(.exposure, (recipe.scalar(.exposure) ?? 0) + extra, at: testClock.now())
                }
                let file = name.replacingOccurrences(of: " ", with: "-").replacingOccurrences(of: "&", with: "and")
                let inputs = GradeInputs(defaults: info.defaults)
                try GlowCheckTests.writeJPEG(GradeGraph.apply(recipe, to: small, inputs: inputs), to: out.appending(path: "\(stem)-\(file).jpg"))
                let zoomed = GradeGraph.apply(recipe, to: large, inputs: inputs).cropped(to: crop)
                    .transformed(by: CGAffineTransform(translationX: -crop.minX, y: -crop.minY))
                try GlowCheckTests.writeJPEG(zoomed, to: out.appending(path: "\(stem)-\(file)-crop.jpg"))
            }
        }
    }
}
