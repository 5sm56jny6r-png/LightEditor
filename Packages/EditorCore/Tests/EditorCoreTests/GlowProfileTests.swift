import CoreImage
import Foundation
import Metal
import Testing
@testable import EditorCore

/// Where the glow's time goes, for tuning: for a frame with and without bloom and
/// halation, the GPU's own time for the frame, and the passes and pixels Core Image
/// reports. Core Image's per-kernel times overlap, so their sum (printed too) says
/// little. Opt-in, and it only prints (`GLOW_PROFILE=1 scripts/test-fast.sh --filter
/// GlowProfile`; `GLOW_PROFILE_ONLY=both` with `CI_PRINT_TREE=4` shows one variant's
/// passes); the budget that guards it is `PerformanceBudgetTests.glowFrame`. With
/// EDITORCORE_RAW_FIXTURES set it grades a real photo instead of the chart. Numbers
/// are in `docs/spikes/halation-bloom.md`.
@Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["GLOW_PROFILE"] == "1"))
struct GlowProfileTests {
    static let variants: [(name: String, params: [(ParamKey, Double)])] = [
        ("no glow", []),
        ("bloom", [(.bloomAmount, 50)]),
        ("bloom, widest", [(.bloomAmount, 50), (.bloomSize, 100), (.bloomThreshold, 40)]),
        ("bloom, smallest", [(.bloomAmount, 50), (.bloomSize, 0)]),
        ("halation", [(.halationAmount, 50)]),
        ("halation, smallest", [(.halationAmount, 50), (.halationSize, 0)]),
        ("halation, widest", [(.halationAmount, 50), (.halationSize, 100)]),
        ("both", [(.bloomAmount, 50), (.halationAmount, 50)]),
        ("both, widest", [(.bloomAmount, 50), (.bloomSize, 100), (.bloomThreshold, 40), (.halationAmount, 50), (.halationSize, 100)]),
        ("softness", [(.softness, 40)]),
        ("softness, most", [(.softness, 100)]),
        ("grain", [(.grainAmount, 30)]),
        ("grain, rough and color", [(.grainAmount, 30), (.grainRoughness, 50), (.grainColor, 30)]),
        ("film stock", [(.softness, 45), (.grainAmount, 26), (.grainRoughness, 50), (.grainColor, 25), (.halationAmount, 15)]),
    ]

    /// A typical edit, so the glow is measured on top of a real grade.
    static func recipe(_ params: [(ParamKey, Double)]) -> Recipe {
        var recipe = RenderBenchmark.typicalRecipe()
        for (key, value) in params { recipe.setScalar(key, value, at: testClock.now()) }
        return recipe
    }

    struct Sample {
        var wall: Double, gpu: Double, passes: Int, megapixels: Double, frameGPU: Double = 0
    }

    /// Medians over `runs` renders of `rect` (after a warm-up), each graph built fresh
    /// as a slider move would.
    static func measure(runs: Int = 15, rect: CGRect, _ image: () -> CIImage) throws -> Sample {
        let buffer = try #require(PixelBuffers.make(width: Int(rect.width), height: Int(rect.height)))
        let destination = CIRenderDestination(pixelBuffer: buffer)
        var samples = [Sample]()
        for run in 0...runs {
            let start = ContinuousClock.now
            let info = try RenderContext.shared.startTask(toRender: image(), from: rect, to: destination, at: .zero).waitUntilCompleted()
            let wall = ContinuousClock.now - start
            if run == 0 { continue }
            samples.append(Sample(wall: Double(wall.components.attoseconds) / 1e15 + Double(wall.components.seconds) * 1000,
                                  gpu: info.kernelExecutionTime * 1000, passes: info.passCount,
                                  megapixels: Double(info.pixelsProcessed) / 1e6))
        }
        func median(_ values: [Double]) -> Double { values.sorted()[values.count / 2] }
        // GPU time: the frame encoded into one command buffer, as the editor's view
        // draws it, timed by the GPU itself. Core Image's own kernel times overlap
        // and add up to more than the frame takes.
        let device = try #require(RenderContext.device)
        let queue = try #require(device.makeCommandQueue())
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba16Float, width: Int(rect.width), height: Int(rect.height), mipmapped: false)
        descriptor.usage = [.shaderWrite, .shaderRead, .renderTarget]
        let texture = try #require(device.makeTexture(descriptor: descriptor))
        var gpuTimes = [Double]()
        for run in 0...runs {
            let commandBuffer = try #require(queue.makeCommandBuffer())
            let target = CIRenderDestination(mtlTexture: texture, commandBuffer: commandBuffer)
            _ = try RenderContext.shared.startTask(toRender: image(), from: rect, to: target, at: .zero)
            commandBuffer.commit()
            commandBuffer.waitUntilCompleted()
            if run > 0 { gpuTimes.append((commandBuffer.gpuEndTime - commandBuffer.gpuStartTime) * 1000) }
        }
        let frameGPU = median(gpuTimes)
        return Sample(wall: median(samples.map(\.wall)), gpu: median(samples.map(\.gpu)),
                      passes: samples.map(\.passes).max() ?? 0, megapixels: median(samples.map(\.megapixels)), frameGPU: frameGPU)
    }

    static func report(_ label: String, rect: CGRect, _ image: ([(ParamKey, Double)]) -> CIImage) throws {
        Kernels.warmUp()
        _ = Glow.compiled
        var none: Sample?
        // GLOW_PROFILE_ONLY="both" measures just that variant (and no glow), once:
        // for CI_PRINT_TREE.
        let only = ProcessInfo.processInfo.environment["GLOW_PROFILE_ONLY"]
        for variant in variants where only == nil || variant.name == only || variant.params.isEmpty {
            let sample = try measure(runs: only == nil ? 15 : 1, rect: rect) { image(variant.params) }
            if none == nil { none = sample }
            let extra = none.map { String(format: " (+%.2f ms GPU, +%d passes, +%.1f MP)", sample.frameGPU - $0.frameGPU, sample.passes - $0.passes, sample.megapixels - $0.megapixels) } ?? ""
            print(String(format: "GLOWPROFILE %@, %@: wall %.2f ms, GPU %.2f ms (kernel sum %.1f), %d passes, %.1f MP", label, variant.name,
                         sample.wall, sample.frameGPU, sample.gpu, sample.passes, sample.megapixels) + (variant.params.isEmpty ? "" : extra))
        }
    }

    /// The photo at preview size: a real RAW when the fixtures are there.
    static func previewBase() async throws -> CIImage {
        if let url = DecodeTests.fixtureFiles.first(where: { $0.lastPathComponent == "DSC04921.ARW" }) {
            let decoder = RawDecoder(cache: DecodeCache(directory: nil))
            let decoded = try await decoder.decode(PhotoSource(url: url), rawStage: RawStageParams(), longEdge: 2560)
            // Rendered once, as the editor's decode cache holds it.
            let extent = decoded.image.extent
            let buffer = try #require(PixelBuffers.make(width: Int(extent.width), height: Int(extent.height)))
            RenderContext.shared.render(decoded.image, to: buffer, bounds: extent, colorSpace: RenderContext.linearP3)
            return CIImage(cvPixelBuffer: buffer, options: [.colorSpace: RenderContext.linearP3])
        }
        return PerformanceBudgetTests.previewBase
    }

    /// The editor's whole-photo view: the 2560 px preview graded, at its own size and
    /// fitted to an iPhone's screen (Core Image then grades only the pixels shown).
    @Test func preview() async throws {
        let base = try await Self.previewBase()
        let inputs = GradeInputs(defaults: .generic)
        try Self.report("preview 2560", rect: base.extent) { GradeGraph.apply(Self.recipe($0), to: base, inputs: inputs) }
        let screen = CGRect(x: 0, y: 0, width: 1206, height: 804)
        let scale = min(screen.width / base.extent.width, screen.height / base.extent.height)
        try Self.report("preview fitted to 1206×804", rect: screen) {
            GradeGraph.apply(Self.recipe($0), to: base, inputs: inputs).transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        }
    }

    /// Full size, as an export or a zoomed-in tile renders it: a 61 MP frame (an A7R V)
    /// whose glow comes from the 2560 px presence guide.
    @Test func fullSize() async throws {
        let guide = try await Self.previewBase()
        let full = CGSize(width: 9504, height: 6336)
        let base = guide.transformed(by: CGAffineTransform(scaleX: full.width / guide.extent.width, y: full.height / guide.extent.height))
        var inputs = GradeInputs(defaults: .generic)
        inputs.presenceGuide = guide
        let tile = CGRect(x: 4096, y: 2560, width: 1024, height: 1024)
        try Self.report("full-size tile 1024", rect: tile) { GradeGraph.apply(Self.recipe($0), to: base, inputs: inputs) }
        // The whole frame as the exporter writes it: one HEIC render, which Core Image
        // splits into tiles of its own. Wall time only; the HEIC encode is the same in each.
        var none: Double?
        for variant in Self.variants where ["no glow", "both", "both, widest", "softness, most", "film stock"].contains(variant.name) {
            var times = [Double]()
            for _ in 0..<3 {
                let image = GradeGraph.apply(Self.recipe(variant.params), to: base, inputs: inputs)
                let start = ContinuousClock.now
                _ = RenderContext.fullSize.heifRepresentation(of: image, format: .RGBA8, colorSpace: RenderContext.displayP3, options: [:])
                let wall = ContinuousClock.now - start
                times.append(Double(wall.components.attoseconds) / 1e15 + Double(wall.components.seconds) * 1000)
            }
            let median = times.sorted()[1]
            if none == nil { none = median }
            print(String(format: "GLOWPROFILE full-size HEIC export 61 MP, %@: wall %.0f ms (+%.0f ms)", variant.name, median, median - (none ?? median)))
        }
    }
}
