import Foundation

extension SourceInfo {
    /// The preset matching how the photo was shot: its Sony Creative Look with the
    /// camera's own adjustments on top, or its Fujifilm film simulation.
    public var cameraLook: Preset? {
        if let sonyLook, let preset = SonyLooks.cameraPreset(for: sonyLook) { return preset }
        return filmSimulation.flatMap(FilmSimulations.preset(named:))
    }

    /// The built-in look the camera used, to badge its tile.
    public var cameraLookTile: Preset.ID? {
        if let look = sonyLook?.look { return SonyLooks.preset(code: look)?.id }
        return filmSimulation.flatMap(FilmSimulations.preset(named:))?.id
    }
}

/// Sony Creative Looks: built-in presets with the same names, and the look an ARW was
/// shot with, read from Sony's maker notes, so an edit can start from the camera's look.
///
/// The presets are approximations built from this app's own controls, fitted to what the
/// cameras make of the same RAWs (see `CameraLook`). They are not Sony's rendering.
public enum SonyLooks {
    public static let collection = "Sony"

    private static func id(_ n: Int) -> UUID { UUID(uuidString: String(format: "00000000-0000-0000-0002-%012d", n))! }

    private static func preset(_ n: Int, _ code: String, _ look: CameraLook) -> Preset {
        var preset = Preset(id: id(n), name: code, groups: [.light, .color, .grade, .effects], params: look.params, isBuiltIn: true)
        preset.collection = collection
        return preset
    }

    /// In the order the camera lists them, named by the camera's codes.
    public static let presets: [Preset] = [
        preset(1, "ST", CameraLook(
            light: .init(exposure: -0.1, contrast: 5, highlights: -5, shadows: 0, whites: -7, blacks: -12),
            curve: [0.02, 0.255, 0.495, 0.75, 1],
            saturation: 4, vibrance: -6,
            hues: [-2, -13, -15, -12, -2, -12, 0, -7],
            saturations: [-5, 3, 6, -6, 0, 6, 0, -6],
            luminances: [-3, -7, -10, -6, 13, 13, 4, 4],
            wheels: .init(shadows: (0, -0.02), midtones: (0, -0.02), highlights: (0, 0))
        )),
        preset(2, "PT", CameraLook(
            light: .init(exposure: 0, contrast: 5, highlights: -5, shadows: 0, whites: -5, blacks: -6),
            curve: [0, 0.255, 0.49, 0.73, 1],
            saturation: 3, vibrance: -7,
            hues: [0, -10, -15, -11, 0, -8, 0, -6],
            saturations: [-5, 4, 6, -7, 2, 7, -3, -8],
            luminances: [0, -6, -9, -4, 12, 13, 4, 5],
            wheels: .init(shadows: (0, -0.02), midtones: (0, -0.02), highlights: (0, 0))
        )),
        preset(3, "NT", CameraLook(
            light: .init(exposure: -0.15, contrast: 3, highlights: -3, shadows: -2, whites: 3, blacks: -11),
            curve: [0.02, 0.265, 0.505, 0.755, 1],
            saturation: -12, vibrance: -13,
            hues: [9, -9, -16, -13, -3, -3, 0, -6],
            saturations: [-4, 0, 12, -3, -4, -3, 0, -6],
            luminances: [6, -4, -6, -7, 12, 16, 4, 5]
        )),
        preset(4, "VV", CameraLook(
            light: .init(exposure: 0, contrast: 12, highlights: -7, shadows: 0, whites: 0, blacks: -19),
            curve: [0, 0.225, 0.505, 0.77, 1],
            saturation: 9, vibrance: 0,
            hues: [-10, -14, -10, -12, -2, -9, 0, -8],
            saturations: [-7, 0, 8, 0, 2, 6, -2, -2],
            luminances: [2, -10, -10, -4, 15, 15, 4, 4],
            wheels: .init(shadows: (0, -0.02), midtones: (0, -0.03), highlights: (0, 0))
        )),
        preset(5, "VV2", CameraLook(
            light: .init(exposure: 0, contrast: 12, highlights: -4, shadows: 15, whites: -28, blacks: -5),
            curve: [0, 0.285, 0.615, 0.825, 1],
            saturation: 2, vibrance: -6,
            hues: [7, -2, -14, -6, -3, -6, -2, -9],
            saturations: [-3, 3, 2, 0, 0, 3, -4, -7],
            luminances: [-5, -10, -9, 3, 14, 11, 3, 3],
            wheels: .init(shadows: (0, -0.02), midtones: (0, -0.02), highlights: (0, 0))
        )),
        preset(6, "FL", CameraLook(
            light: .init(exposure: -0.2, contrast: 20, highlights: 5, shadows: -7, whites: -4, blacks: -13),
            curve: [0.005, 0.35, 0.69, 0.885, 1],
            saturation: -16, vibrance: -18,
            hues: [25, -10, -10, 18, -3, -16, -2, 0],
            saturations: [15, 6, -3, 0, 2, -8, -4, -9],
            luminances: [4, -11, -12, -2, 15, 17, 2, 3]
        )),
        preset(7, "IN", CameraLook(
            light: .init(exposure: -0.3, contrast: 25, highlights: -15, shadows: -10, whites: -3, blacks: -8),
            curve: [0.12, 0.45, 0.69, 0.84, 1],
            saturation: -8, vibrance: -31,
            hues: [16, -8, -24, 4, -6, -13, 0, 0],
            saturations: [9, 7, 0, -9, 6, -3, -2, -3],
            luminances: [3, -9, -9, 0, 14, 11, 2, 2],
            wheels: .init(shadows: (0, -0.02), midtones: (0.03, -0.02), highlights: (0, 0))
        )),
        preset(8, "SH", CameraLook(
            light: .init(exposure: -0.2, contrast: -18, highlights: 5, shadows: 28, whites: -60, blacks: 35),
            curve: [0.12, 0.38, 0.66, 0.86, 1],
            saturation: -7, vibrance: -9,
            hues: [18, -17, -23, -9, -24, -16, -2, -2],
            saturations: [-7, -6, 0, 6, 0, 5, 0, -9],
            luminances: [10, -7, -4, 2, 13, 13, 4, 2],
            wheels: .init(shadows: (0, -0.03), midtones: (0, 0), highlights: (0, 0))
        )),
        preset(9, "BW", CameraLook(
            light: .init(exposure: -0.2, contrast: 14, highlights: 17, shadows: -33, whites: 17, blacks: 11),
            curve: [0.03, 0.32, 0.52, 0.735, 1],
            saturation: -100, vibrance: 0
        )),
        preset(10, "SE", CameraLook(
            light: .init(exposure: -0.1, contrast: 3, highlights: 16, shadows: -34, whites: 18, blacks: 8),
            curve: [0, 0.305, 0.52, 0.74, 1],
            saturation: -100, vibrance: 0,
            wheels: .init(shadows: (0.59, 0.27), midtones: (0.43, 0.21), highlights: (0.36, 0.17))
        )),
    ]

    public static func preset(code: String) -> Preset? {
        presets.first { $0.name == code }
    }

    /// The look and adjustments a Sony camera recorded.
    public struct CameraSettings: Sendable, Hashable, Codable {
        /// The Creative Look's code ("FL", "ST"…), or nil for looks without a preset.
        public var look: String?
        /// Creative Look adjustments as the camera shows them: -9...+9, fade 0...9.
        public var contrast = 0
        public var highlights = 0
        public var shadows = 0
        public var fade = 0
        public var saturation = 0
        public var clarity = 0
        /// White balance shift in the camera's steps: positive is amber, and magenta.
        public var amberBlue = 0.0
        public var greenMagenta = 0.0

        public init(look: String?) { self.look = look }

        var adjustments: [(String, Int)] {
            [("Contrast", contrast), ("Highlights", highlights), ("Shadows", shadows),
             ("Fade", fade), ("Saturation", saturation), ("Clarity", clarity)].filter { $0.1 != 0 }
        }

        /// "A+1.5 G0.5": how the camera writes a white balance shift; empty with none.
        public var whiteBalanceShift: String {
            func step(_ value: Double, _ positive: String, _ negative: String) -> String? {
                guard abs(value) >= 0.05 else { return nil }
                let amount = String(format: "%g", (abs(value) * 10).rounded() / 10)
                return value > 0 ? "\(positive)+\(amount)" : "\(negative)\(amount)"
            }
            return [step(amberBlue, "A", "B"), step(greenMagenta, "M", "G")].compactMap { $0 }.joined(separator: " ")
        }

        /// "FL · Contrast +2 · WB A+1.5", for the editor's "Shot as" line.
        public var summary: String {
            var parts = [look ?? "Camera look"]
            // Fade only goes up from 0, so it has no sign.
            parts += adjustments.map { "\($0.0) \($0.1 > 0 && $0.0 != "Fade" ? "+" : "")\($0.1)" }
            if !whiteBalanceShift.isEmpty { parts.append("WB \(whiteBalanceShift)") }
            return parts.joined(separator: " · ")
        }
    }

    /// Reads the look from an ARW's maker notes; nil for other files and unknown looks.
    public static func read(fileAt url: URL) -> CameraSettings? {
        guard ["arw", "srf", "sr2"].contains(url.pathExtension.lowercased()),
              let notes = SonyMakerNote(fileAt: url) else { return nil }
        return settings(from: notes)
    }

    static func settings(from notes: SonyMakerNote) -> CameraSettings? {
        guard let style = notes.strings[0xb020], let look = code(forCreativeStyle: style) else { return nil }
        var settings = CameraSettings(look: look)
        settings.contrast = notes.integer(0x2004) ?? 0
        settings.saturation = notes.integer(0x2005) ?? 0
        settings.shadows = notes.integer(0x2032) ?? 0
        settings.highlights = notes.integer(0x2033) ?? 0
        settings.fade = notes.integer(0x2034) ?? 0
        settings.clarity = notes.integer(0x2036) ?? 0
        if let shift = notes.integers[0x2026], shift.count == 2 {
            settings.amberBlue = Double(shift[0]) / 1000
            settings.greenMagenta = Double(shift[1]) / 1000
        }
        return settings
    }

    /// The Creative Look code for Sony's CreativeStyle string (exiftool's names), or nil
    /// for older Creative Styles we have no preset for.
    static func code(forCreativeStyle style: String) -> String? {
        switch style {
        case "Standard": "ST"
        case "Portrait": "PT"
        case "Neutral": "NT"
        case "Vivid": "VV"
        case "BW": "BW"
        case "Sepia": "SE"
        case "VV2", "FL", "IN", "SH": style
        default: nil
        }
    }

    /// The Fade the camera starts a look at. The presets include it, so only a change from
    /// it counts as an adjustment.
    private static let startingFade = ["IN": 3, "SH": 6]

    /// The look's preset with the camera's adjustments added on top.
    ///
    /// The white balance shift is left out: Sony bakes it into the RAW's as-shot white
    /// balance, which the editor already starts from.
    public static func cameraPreset(for settings: CameraSettings) -> Preset? {
        guard let look = settings.look, let index = presets.firstIndex(where: { $0.name == look }) else { return nil }
        var preset = presets[index]
        func add(_ key: ParamKey, _ amount: Double) {
            guard amount != 0 else { return }
            let current = preset.params[key].flatMap { if case .scalar(let value) = $0 { value } else { nil } } ?? 0
            preset.params[key] = .scalar(min(max(current + amount, -100), 100))
        }
        let fade = settings.fade - startingFade[look, default: 0]
        // Each camera step is worth a few points on this app's -100...100 sliders.
        add(.contrast, Double(settings.contrast) * 5 - Double(fade) * 2)
        add(.highlights, Double(settings.highlights) * 6)
        add(.shadows, Double(settings.shadows) * 6)
        add(.blacks, Double(fade) * 3)
        add(.saturation, Double(settings.saturation) * 6)
        add(.clarity, Double(settings.clarity) * 5)
        // Stable per look, so the editor can tell it's the one already applied.
        preset.id = UUID(uuidString: String(format: "00000000-0000-0000-0003-%012d", index + 1))!
        preset.name = settings.summary
        preset.collection = nil
        return preset
    }
}
