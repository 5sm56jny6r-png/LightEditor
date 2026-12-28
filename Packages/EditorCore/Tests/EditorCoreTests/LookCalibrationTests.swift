import CoreImage
import Foundation
import Testing
@testable import EditorCore

/// The app's half of the look calibration (`scripts/looks/calibrate.py`, see
/// docs/LOOK-CALIBRATION.md): decoding RAWs the way the editor does, and rendering presets.
/// It runs the real decoder and `GradeGraph`, so a preset scores there exactly as it does
/// in the app.
///
/// Set LOOK_CALIBRATION to a folder holding a `job.json` written by the script.
@Suite(.serialized) struct LookCalibrationTests {
    struct Job: Decodable {
        struct Raw: Decodable { var name: String; var path: String; var width: Int; var height: Int }
        /// Decoded colors in `<name>.base`, four floats each (linear sRGB working space, alpha).
        struct Picture: Decodable { var name: String; var width: Int; var height: Int }
        /// A preset to render: a name, and a file of parameters.
        struct Variant: Decodable { var name: String; var params: String }
        var step: String
        var raws: [Raw]?
        var pictures: [Picture]?
        var variants: [Variant]?
        var looks: [String]?
        /// The make of the camera the looks are for, if not their own.
        var make: String?
        /// Off when the reference is made from the sensor's own frame, on for a camera JPEG.
        var lensCorrection: Bool?
    }

    static var folder: URL? { ProcessInfo.processInfo.environment["LOOK_CALIBRATION"].map { URL(fileURLWithPath: $0) } }

    @Test(.enabled(if: folder != nil)) func runJob() async throws {
        let folder = try #require(Self.folder)
        let job = try JSONDecoder().decode(Job.self, from: Data(contentsOf: folder.appending(path: "job.json")))
        switch job.step {
        case "decode": try await decode(job, folder)
        case "render": try render(job, folder)
        case "current": try current(job, folder)
        default: Issue.record("unknown step \(job.step)")
        }
    }

    /// Each RAW as the editor decodes it, shrunk, to `<name>.base`.
    private func decode(_ job: Job, _ folder: URL) async throws {
        let decoder = RawDecoder(cache: DecodeCache(directory: nil))
        for raw in job.raws ?? [] {
            let source = PhotoSource(url: URL(fileURLWithPath: raw.path))
            let base = try await decoder.decode(source, rawStage: RawStageParams(lensCorrection: job.lensCorrection == true ? nil : 0), longEdge: 1200).image
            let small = try #require(CameraMatch.smallBase(base, width: raw.width, height: raw.height))
            try floats(small, width: raw.width, height: raw.height).write(to: folder.appending(path: raw.name + ".base"))
        }
    }

    /// Every picture with every preset, to `<picture>~<preset>.out`.
    private func render(_ job: Job, _ folder: URL) throws {
        for picture in job.pictures ?? [] {
            let base = CIImage(bitmapData: try Data(contentsOf: folder.appending(path: picture.name + ".base")), bytesPerRow: picture.width * 16,
                               size: CGSize(width: picture.width, height: picture.height), format: .RGBAf, colorSpace: nil)
            for variant in job.variants ?? [] {
                let params = try JSONDecoder().decode([String: ParamValue].self, from: Data(contentsOf: folder.appending(path: variant.params)))
                let preset = Preset(name: "", groups: [.light, .color, .grade, .effects], params: Dictionary(uniqueKeysWithValues: params.map { (ParamKey($0.key), $0.value) }))
                let recipe = Recipe().applying(preset, amount: 1, defaults: PhotoDefaults(), stamp: HLCStamp(millis: 0, node: "calibration"))
                let graded = GradeGraph.apply(recipe, to: base, inputs: GradeInputs(defaults: PhotoDefaults()))
                try floats(graded, width: picture.width, height: picture.height).write(to: folder.appending(path: "\(picture.name)~\(variant.name).out"))
            }
        }
    }

    /// The built-in presets' parameters, to compare new ones with.
    private func current(_ job: Job, _ folder: URL) throws {
        let info = SourceInfo(isRAW: true, cameraMake: job.make, nativeSize: .zero, decoderVersion: "9", supportedDecoderVersions: ["9"], defaults: .generic)
        for look in job.looks ?? [] {
            let preset = SonyLooks.preset(code: look) ?? FilmSimulations.preset(named: look)
            let params = preset?.fitted(to: info).params ?? [:]
            try JSONEncoder().encode(Dictionary(uniqueKeysWithValues: params.map { ($0.key.rawValue, $0.value) })).write(to: folder.appending(path: look + ".current.json"))
        }
    }

    private func floats(_ image: CIImage, width: Int, height: Int) -> Data {
        var data = Data(count: width * height * 16)
        data.withUnsafeMutableBytes { pointer in
            RenderContext.shared.render(image, toBitmap: pointer.baseAddress!, rowBytes: width * 16,
                                        bounds: CGRect(x: 0, y: 0, width: width, height: height), format: .RGBAf, colorSpace: nil)
        }
        return data
    }
}
