import Accelerate
import CoreImage
import Foundation
import Testing
@testable import EditorCore

/// The app's half of the look calibration (`scripts/looks/calibrate.py`, see
/// docs/LOOK-CALIBRATION.md): decoding RAWs the way the editor does, fitting a preset to
/// what a camera makes of them, and rendering presets for comparison. It runs the real
/// decoder and `GradeGraph`, so a fitted preset scores here exactly as it does in the app.
///
/// Set LOOK_CALIBRATION to a folder holding a `job.json` written by the script.
@Suite(.serialized) struct LookCalibrationTests {
    struct Job: Decodable {
        struct Raw: Decodable { var name: String; var path: String; var width: Int; var height: Int }
        /// A look to fit: `target` holds CIELAB per cell, three floats each, `weights` how much each counts.
        struct Look: Decodable { var name: String; var target: String; var weights: String; var monochrome: Bool }
        /// Presets to render for every RAW: a name, and a file of parameters.
        struct Variant: Decodable { var name: String; var params: String? }
        var step: String
        var raws: [Raw]?
        var looks: [Look]?
        var variants: [Variant]?
        /// Off when the reference is made from the sensor's own frame, on for a camera JPEG.
        var lensCorrection: Bool?
        /// The cells' decoded colors, four floats each (linear sRGB working space, alpha).
        var base: String?
        /// Per cell: the scene it's from, to hold scenes out.
        var scenes: [Int]?
        var folds: Int?
    }

    static var folder: URL? { ProcessInfo.processInfo.environment["LOOK_CALIBRATION"].map { URL(fileURLWithPath: $0) } }

    @Test(.enabled(if: folder != nil)) func runJob() async throws {
        let folder = try #require(Self.folder)
        let job = try JSONDecoder().decode(Job.self, from: Data(contentsOf: folder.appending(path: "job.json")))
        switch job.step {
        case "decode": try await decode(job, folder)
        case "fit": try await fit(job, folder)
        case "render": try await render(job, folder)
        case "current": try current(job, folder)
        default: Issue.record("unknown step \(job.step)")
        }
    }

    // MARK: Steps

    private static func floats(_ url: URL) throws -> [Float] {
        try Data(contentsOf: url).withUnsafeBytes { Array($0.bindMemory(to: Float.self)) }
    }

    /// Each RAW as the editor decodes it, shrunk, as linear floats.
    private func decode(_ job: Job, _ folder: URL) async throws {
        let decoder = RawDecoder(cache: DecodeCache(directory: nil))
        for raw in job.raws ?? [] {
            let source = PhotoSource(url: URL(fileURLWithPath: raw.path))
            let base = try await decoder.decode(source, rawStage: RawStageParams(lensCorrection: job.lensCorrection == true ? nil : 0), longEdge: 1200).image
            let small = try #require(CameraMatch.smallBase(base, width: raw.width, height: raw.height))
            let pixels = Pixels(width: raw.width, height: raw.height)
            pixels.render(small)
            try pixels.data.write(to: folder.appending(path: raw.name + ".base"))
            print("LOOKS decoded \(raw.name)")
        }
    }

    /// The built-in presets' parameters, to compare new ones with.
    private func current(_ job: Job, _ folder: URL) throws {
        for look in job.looks ?? [] {
            try JSONEncoder().encode(Self.plain(Self.builtIn(look.name))).write(to: folder.appending(path: look.name + ".current.json"))
        }
    }

    private static func builtIn(_ name: String) -> [ParamKey: ParamValue] {
        (SonyLooks.preset(code: name) ?? FilmSimulations.preset(named: name))?.params ?? [:]
    }

    /// Every RAW with every variant, as linear floats.
    private func render(_ job: Job, _ folder: URL) async throws {
        let decoder = RawDecoder(cache: DecodeCache(directory: nil))
        for raw in job.raws ?? [] {
            let source = PhotoSource(url: URL(fileURLWithPath: raw.path))
            let decoded = try await decoder.decode(source, rawStage: RawStageParams(lensCorrection: job.lensCorrection == true ? nil : 0), longEdge: 1200)
            let small = try #require(CameraMatch.smallBase(decoded.image, width: raw.width, height: raw.height))
            for variant in job.variants ?? [] {
                let params = try variant.params.map { try JSONDecoder().decode([String: ParamValue].self, from: Data(contentsOf: folder.appending(path: $0))) } ?? [:]
                let keyed = Dictionary(uniqueKeysWithValues: params.map { (ParamKey($0.key), $0.value) })
                let pixels = Pixels(width: raw.width, height: raw.height)
                pixels.render(GradeGraph.apply(LookFit.recipe(keyed), to: small, inputs: GradeInputs(defaults: PhotoDefaults())))
                try pixels.data.write(to: folder.appending(path: "\(raw.name)~\(variant.name).out"))
            }
        }
    }

    private func fit(_ job: Job, _ folder: URL) async throws {
        let base = try Self.floats(folder.appending(path: #require(job.base)))
        let scenes = try #require(job.scenes), folds = job.folds ?? 0
        // Looks don't depend on each other; a few at a time keeps the GPU busy.
        try await withThrowingTaskGroup(of: Void.self) { group in
            for (index, look) in (job.looks ?? []).enumerated() {
                if index >= 5 { try await group.next() }
                group.addTask {
                    let target = try Self.floats(folder.appending(path: look.target)).map(Double.init)
                    let weights = try Self.floats(folder.appending(path: look.weights)).map(Double.init)
                    let fitter = LookFit(base: base, target: target, weights: weights, monochrome: look.monochrome)
                    let start = Self.builtIn(look.name)
                    let result = fitter.fit()
                    var report = Report(name: look.name, plain: fitter.errors([:]), start: fitter.errors(start), fitted: fitter.errors(result),
                                        startParams: Self.plain(start), params: Self.plain(result), heldOut: nil)
                    if folds > 1 {
                        // Fit without some scenes, then score only those: what a new photo gets.
                        var held = [Double](repeating: 0, count: weights.count)
                        for fold in 0..<folds {
                            var part = fitter
                            part.weights = zip(weights, scenes).map { $1 % folds == fold ? 0 : $0 }
                            let errors = fitter.errors(part.fit())
                            for cell in scenes.indices where scenes[cell] % folds == fold { held[cell] = errors[cell] }
                        }
                        report.heldOut = held
                    }
                    try JSONEncoder().encode(report).write(to: folder.appending(path: look.name + ".fit.json"))
                    print("LOOKS fitted \(look.name)")
                }
            }
            try await group.waitForAll()
        }
    }

    private struct Report: Encodable {
        var name: String
        /// ΔE2000 per cell without a preset, with the current one, and with the fitted one.
        var plain: [Double], start: [Double], fitted: [Double]
        var startParams: [String: ParamValue], params: [String: ParamValue]
        var heldOut: [Double]?
    }

    private static func plain(_ params: [ParamKey: ParamValue]) -> [String: ParamValue] {
        Dictionary(uniqueKeysWithValues: params.map { ($0.key.rawValue, $0.value) })
    }
}

/// A float bitmap to read renders back from, in the linear working space.
private final class Pixels {
    let width: Int, height: Int
    var data: Data

    init(width: Int, height: Int) {
        (self.width, self.height) = (width, height)
        data = Data(count: width * height * 16)
    }

    func render(_ image: CIImage) {
        data.withUnsafeMutableBytes { pointer in
            RenderContext.shared.render(image, toBitmap: pointer.baseAddress!, rowBytes: width * 16,
                                        bounds: CGRect(x: 0, y: 0, width: width, height: height), format: .RGBAf, colorSpace: nil)
        }
    }
}

/// Fits one preset to many photos' colors at once: Levenberg-Marquardt over the
/// editor's own sliders, on CIEDE2000's lightness, chroma and hue differences.
struct LookFit: Sendable {
    /// Decoded colors, RGBA floats.
    var base: [Float]
    /// The camera's CIELAB for each.
    var target: [Double]
    var weights: [Double]
    var monochrome: Bool
    private let width = 256

    init(base: [Float], target: [Double], weights: [Double], monochrome: Bool) {
        (self.base, self.target, self.weights, self.monochrome) = (base, target, weights, monochrome)
    }

    /// A slider the fit moves: `unit` is a small move, and `cost` how much a full-range
    /// move must improve the match, so that sliders which hardly help stay at zero.
    struct Slider: Sendable {
        var knob: Int
        var range: ClosedRange<Double>
        var unit: Double
        var rounding: Double
        var neutral: Double
        var cost: Double
    }

    /// The controls, by reading and writing values through `CameraMatch.Knob`, with
    /// ranges as wide as a look needs rather than what one photo can support.
    private func sliders(_ knobs: [CameraMatch.Knob]) -> [Slider] {
        knobs.indices.compactMap { index -> Slider? in
            let knob = knobs[index]
            switch knob.key {
            case .exposure: return Slider(knob: index, range: -1.5...1.5, unit: 0.05, rounding: 0.05, neutral: 0, cost: 0.1)
            case .toneCurve:
                let neutral = knob.get([:])
                return Slider(knob: index, range: max(neutral - 0.2, 0)...min(neutral + 0.2, 1), unit: 0.01, rounding: 0.005, neutral: neutral, cost: 0.1)
            case .saturation where monochrome: return nil
            case .vibrance where monochrome: return nil
            case .gradeWheel(.shadows), .gradeWheel(.midtones), .gradeWheel(.highlights):
                return Slider(knob: index, range: -0.6...0.6, unit: 0.02, rounding: 0.01, neutral: 0, cost: 0.1)
            default:
                if knob.key.rawValue.contains("hsl") {
                    return monochrome ? nil : Slider(knob: index, range: -45...45, unit: 3, rounding: 1, neutral: 0, cost: 0.3)
                }
                return Slider(knob: index, range: -80...80, unit: 3, rounding: 1, neutral: 0, cost: 0.15)
            }
        }
    }

    static func recipe(_ params: [ParamKey: ParamValue]) -> Recipe {
        let preset = Preset(name: "", groups: [.light, .color, .grade, .effects], params: params)
        return Recipe().applying(preset, amount: 1, defaults: PhotoDefaults(), stamp: HLCStamp(millis: 0, node: "fit"))
    }

    /// CIELAB of the cells with `params` applied, clipped to sRGB like a saved photo.
    private func render(_ params: [ParamKey: ParamValue]) -> [Double] {
        let count = base.count / 4, height = (count + width - 1) / width
        var padded = base
        padded.append(contentsOf: [Float](repeating: 0, count: width * height * 4 - base.count))
        let image = CIImage(bitmapData: padded.withUnsafeBufferPointer { Data(buffer: $0) }, bytesPerRow: width * 16,
                            size: CGSize(width: width, height: height), format: .RGBAf, colorSpace: nil)
        let pixels = Pixels(width: width, height: height)
        // Grain and clarity work on a picture, not on loose colors.
        var params = params
        params[.grainAmount] = nil
        params[.clarity] = nil
        pixels.render(GradeGraph.apply(Self.recipe(params), to: image, inputs: GradeInputs(defaults: PhotoDefaults())))
        return pixels.data.withUnsafeBytes { raw in
            let out = raw.bindMemory(to: Float.self)
            var labs = [Double](repeating: 0, count: count * 3)
            for i in 0..<count {
                func channel(_ c: Int) -> Double { min(max(Double(out[i * 4 + c]), 0), 1) }
                let lab = LabGrid.lab(linear: channel(0), channel(1), channel(2))
                labs[i * 3] = lab.L; labs[i * 3 + 1] = lab.a; labs[i * 3 + 2] = lab.b
            }
            return labs
        }
    }

    /// ΔE2000 per cell.
    func errors(_ params: [ParamKey: ParamValue]) -> [Double] {
        let labs = render(params)
        return (0..<weights.count).map { i in
            LabGrid.deltaE2000((target[i * 3], target[i * 3 + 1], target[i * 3 + 2]), (labs[i * 3], labs[i * 3 + 1], labs[i * 3 + 2]))
        }
    }

    /// Lightness, chroma and hue differences to the target, scaled as CIEDE2000 does.
    private func residuals(_ labs: [Double]) -> [Double] {
        var out = [Double](repeating: 0, count: labs.count)
        for i in stride(from: 0, to: labs.count, by: 3) {
            let (L, a, b) = (target[i], target[i + 1], target[i + 2])
            let chroma = (a * a + b * b).squareRoot()
            let sl = 1 + 0.015 * (L - 50) * (L - 50) / (20 + (L - 50) * (L - 50)).squareRoot()
            let sc = 1 + 0.045 * chroma, sh = 1 + 0.015 * chroma
            let (da, db) = (labs[i + 1] - a, labs[i + 2] - b)
            let (ux, uy) = chroma > 1 ? (a / chroma, b / chroma) : (1, 0)
            out[i] = (labs[i] - L) / sl
            out[i + 1] = (da * ux + db * uy) / sc
            out[i + 2] = (db * ux - da * uy) / sh
        }
        return out
    }

    func fit(iterations: Int = 30) -> [ParamKey: ParamValue] {
        let knobs = CameraMatch.Knob.all(defaults: PhotoDefaults())
        let sliders = sliders(knobs)
        let fixed: [ParamKey: ParamValue] = monochrome ? [.saturation: .scalar(-100)] : [:]
        func params(_ values: [Double], rounded: Bool = false) -> [ParamKey: ParamValue] {
            var out = fixed
            for (slider, value) in zip(sliders, values) {
                let value = rounded ? (value / slider.rounding).rounded() * slider.rounding : value
                // A slider moved by one step isn't worth having in the preset.
                guard !rounded || abs(value - slider.neutral) > slider.rounding * 1.5 || knobs[slider.knob].key == .toneCurve else { continue }
                knobs[slider.knob].set(&out, value)
            }
            return out
        }
        let total = weights.reduce(0, +)
        /// Mean difference (a smooth absolute value, so odd colors don't rule the fit)
        /// plus what the sliders cost.
        func objective(_ r: [Double], _ values: [Double]) -> Double {
            var sum = 0.0
            for i in weights.indices {
                sum += weights[i] * ((r[i * 3] * r[i * 3] + r[i * 3 + 1] * r[i * 3 + 1] + r[i * 3 + 2] * r[i * 3 + 2] + 0.25).squareRoot() - 0.5)
            }
            let cost = zip(sliders, values).reduce(0) { $0 + $1.0.cost * pow(($1.1 - $1.0.neutral) / ($1.0.range.upperBound - $1.0.neutral + 1e-9), 2) }
            return sum / total + cost * 0.5
        }
        var values = sliders.map(\.neutral)
        var r = residuals(render(params(values))), best = objective(r, values), damping = 1e-2
        let n = sliders.count
        for _ in 0..<iterations {
            // The slope of every difference along every slider, from real renders.
            var slopes = [[Double]](); slopes.reserveCapacity(n)
            for (index, slider) in sliders.enumerated() {
                var moved = values
                let step = values[index] + slider.unit > slider.range.upperBound ? -slider.unit : slider.unit
                moved[index] += step
                let other = residuals(render(params(moved)))
                slopes.append(vDSP.divide(vDSP.subtract(other, r), step))
            }
            let pull = weights.indices.flatMap { i in
                let cell = weights[i] / total / (r[i * 3] * r[i * 3] + r[i * 3 + 1] * r[i * 3 + 1] + r[i * 3 + 2] * r[i * 3 + 2] + 0.25).squareRoot()
                return [cell, cell, cell]
            }
            var normal = [[Double]](repeating: [Double](repeating: 0, count: n), count: n), gradient = [Double](repeating: 0, count: n)
            for i in 0..<n {
                let weighted = vDSP.multiply(slopes[i], pull)
                for j in i..<n {
                    normal[i][j] = vDSP.dot(weighted, slopes[j])
                    normal[j][i] = normal[i][j]
                }
                gradient[i] = vDSP.dot(weighted, r)
                let slider = sliders[i], stiffness = slider.cost / pow(slider.range.upperBound - slider.neutral + 1e-9, 2)
                normal[i][i] += stiffness
                gradient[i] += stiffness * (values[i] - slider.neutral)
            }
            let before = best
            for _ in 0..<8 {
                // Sliders pushed against their end stay there and leave the solve.
                let free = (0..<n).filter { i in
                    !(values[i] <= sliders[i].range.lowerBound && gradient[i] > 0) && !(values[i] >= sliders[i].range.upperBound && gradient[i] < 0)
                }
                var system = free.map { i in free.map { normal[i][$0] } }
                for i in free.indices { system[i][i] *= 1 + damping; system[i][i] += 1e-12 }
                let step = Self.solve(system, free.map { -gradient[$0] })
                var trial = values
                for (i, s) in zip(free, step) { trial[i] = min(max(values[i] + s, sliders[i].range.lowerBound), sliders[i].range.upperBound) }
                let trialR = residuals(render(params(trial))), score = objective(trialR, trial)
                if score < best {
                    (values, r, best) = (trial, trialR, score)
                    damping = max(damping / 4, 1e-6)
                    break
                }
                damping *= 5
            }
            if before - best < 2e-4 { break }
        }
        return params(values, rounded: true)
    }

    /// Gaussian elimination with partial pivoting.
    private static func solve(_ matrix: [[Double]], _ vector: [Double]) -> [Double] {
        var a = matrix, b = vector
        let n = b.count
        for i in 0..<n {
            let pivot = (i..<n).max { abs(a[$0][i]) < abs(a[$1][i]) }!
            a.swapAt(i, pivot); b.swapAt(i, pivot)
            guard abs(a[i][i]) > 1e-14 else { continue }
            for k in (i + 1)..<max(n, i + 1) {
                let f = a[k][i] / a[i][i]
                if f == 0 { continue }
                for j in i..<n { a[k][j] -= f * a[i][j] }
                b[k] -= f * b[i]
            }
        }
        for i in (0..<n).reversed() {
            var sum = b[i]
            for j in (i + 1)..<max(n, i + 1) { sum -= a[i][j] * b[j] }
            b[i] = abs(a[i][i]) > 1e-14 ? sum / a[i][i] : 0
        }
        return b
    }
}
