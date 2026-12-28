import Foundation
import Testing
@testable import EditorCore

/// Film simulations have a version for Sony RAWs, picked by the photo's camera.
@Suite struct FittedPresetTests {
    private func info(make: String?, isRAW: Bool = true) -> SourceInfo {
        SourceInfo(isRAW: isRAW, cameraMake: make, nativeSize: .zero, decoderVersion: "9", supportedDecoderVersions: ["9"], defaults: .generic)
    }

    @Test func everyFilmSimulationHasASonyVersion() {
        #expect(FilmSimulations.onSony.map(\.id) == FilmSimulations.presets.map(\.id))
        #expect(FilmSimulations.onSony.map(\.name) == FilmSimulations.presets.map(\.name))
        for preset in FilmSimulations.presets {
            let fitted = preset.fitted(to: info(make: "SONY"))
            #expect(fitted.id == preset.id && fitted.collection == preset.collection && fitted.groups == preset.groups)
            #expect(fitted.params != preset.params, "\(preset.name) has its own values on Sony photos")
            #expect(fitted.fitted(to: info(make: "SONY")) == fitted)
        }
    }

    @Test func otherPhotosAndPresetsKeepTheirValues() {
        for photo in [info(make: "FUJIFILM"), info(make: "Apple"), info(make: nil), info(make: "SONY", isRAW: false)] {
            for preset in FilmSimulations.presets { #expect(preset.fitted(to: photo) == preset) }
        }
        let own = Preset(name: "Provia", groups: [.light], params: [.contrast: .scalar(10)])
        for preset in SonyLooks.presets + BuiltInPresets.all + AdaptivePresets.all + [own] {
            #expect(preset.fitted(to: info(make: "SONY")) == preset)
        }
    }

    /// One bulk edit over photos by both cameras gives each its own version.
    @Test func bulkEditsFitEachPhoto() throws {
        let preset = try #require(FilmSimulations.preset(named: "Nostalgic Neg."))
        let sony = try #require(FilmSimulations.onSony.first { $0.name == "Nostalgic Neg." })
        let change = BulkChange.preset(preset, amount: 1)
        for (make, version) in [("SONY", sony), ("FUJIFILM", preset)] {
            let stamp = testClock.now()
            let expected = Recipe().applying(version, amount: 1, defaults: .generic, stamp: stamp)
            #expect(change.apply(to: Recipe(), info: info(make: make), stamp: stamp) == expected, "\(make)")
        }
    }

    /// Info from another device whose app doesn't send the make yet.
    @Test func infoWithoutAMakeDecodes() throws {
        var json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(info(make: "SONY"))) as? [String: Any])
        #expect(json.removeValue(forKey: "cameraMake") as? String == "SONY")
        let decoded = try JSONDecoder().decode(SourceInfo.self, from: JSONSerialization.data(withJSONObject: json))
        #expect(decoded.cameraMake == nil)
    }

    @Test(.enabled(if: !DecodeTests.fixtureFiles.isEmpty)) func readsTheMakeFromRealFiles() async throws {
        for url in DecodeTests.fixtureFiles where ["arw", "raf"].contains(url.pathExtension.lowercased()) {
            let info = try await RawDecoder(cache: DecodeCache(directory: nil)).info(for: PhotoSource(url: url))
            #expect(info.cameraMake?.uppercased() == (url.pathExtension.lowercased() == "arw" ? "SONY" : "FUJIFILM"))
        }
    }
}
