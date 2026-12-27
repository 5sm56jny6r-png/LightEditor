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
            light: .init(exposure: 0, contrast: -14, highlights: 3, shadows: 9, whites: -2, blacks: 2),
            curves: .init(
                main: [0.032, 0.092, 0.176, 0.312, 0.458, 0.612, 0.774, 0.884, 1],
                red: [0.002, 0.086, 0.182, 0.328, 0.474, 0.624, 0.778, 0.872, 0.958],
                green: [0.008, 0.094, 0.188, 0.336, 0.486, 0.634, 0.782, 0.874, 0.96],
                blue: [0.016, 0.106, 0.202, 0.352, 0.502, 0.656, 0.814, 0.91, 1],
                luma: [0, 0.108, 0.206, 0.342, 0.48, 0.634, 0.798, 0.9, 1]
            ),
            saturation: -4, vibrance: -6,
            hues: [-4, -19, -11, -1, -8, -21, -9, -30],
            saturations: [-9, 2, 14, 0, 1, 7, -3, -11],
            luminances: [-8, -7, -7, -10, 11, 6, 9, 9],
            wheels: .init(shadows: .init(0.058, 0.05, -34), midtones: .init(0.088, 0.054, 57), highlights: .init(0.09, 0.118, 14),
                          blending: 51, balance: -19)
        )),
        preset(2, "PT", CameraLook(
            light: .init(exposure: 0.02, contrast: -14, highlights: -4, shadows: 17, whites: -13, blacks: -1),
            curves: .init(
                main: [0.024, 0.084, 0.166, 0.312, 0.464, 0.62, 0.774, 0.89, 1],
                red: [0.002, 0.092, 0.192, 0.336, 0.476, 0.62, 0.784, 0.884, 0.962],
                green: [0.002, 0.09, 0.192, 0.34, 0.482, 0.624, 0.786, 0.886, 0.964],
                blue: [0.002, 0.092, 0.194, 0.344, 0.488, 0.638, 0.814, 0.92, 1],
                luma: [0.012, 0.116, 0.202, 0.338, 0.486, 0.652, 0.81, 0.906, 0.998]
            ),
            saturation: -4, vibrance: -5,
            hues: [-3, -15, -7, -5, -5, -19, -10, -23],
            saturations: [-13, 3, 16, -4, 2, 6, -17, -18],
            luminances: [-5, -5, -4, -4, 9, 6, 8, 8],
            wheels: .init(shadows: .init(0.002, -0.002, -32), midtones: .init(0.058, 0.022, 48), highlights: .init(0.084, 0.114, 16),
                          blending: 55, balance: -21)
        )),
        preset(3, "NT", CameraLook(
            light: .init(exposure: 0, contrast: -6, highlights: -4, shadows: 6, whites: -7, blacks: -5),
            curves: .init(
                main: [0.034, 0.098, 0.2, 0.34, 0.482, 0.632, 0.784, 0.886, 1],
                red: [0, 0.106, 0.196, 0.35, 0.502, 0.652, 0.81, 0.912, 1],
                green: [0.008, 0.114, 0.202, 0.35, 0.5, 0.64, 0.782, 0.874, 0.958],
                blue: [0.006, 0.11, 0.198, 0.346, 0.492, 0.638, 0.792, 0.888, 0.976],
                luma: [0, 0.1, 0.196, 0.336, 0.484, 0.642, 0.8, 0.896, 1]
            ),
            saturation: -18, vibrance: -11,
            hues: [11, -3, -16, -7, -5, -8, 5, -26],
            saturations: [-13, 2, 23, 2, -5, -4, -3, -12],
            luminances: [-1, -3, -5, -9, 12, 15, 14, 10],
            wheels: .init(shadows: .init(0.032, -0.026, -39), midtones: .init(0.012, -0.026, 28), highlights: .init(-0.126, 0.028, 16),
                          blending: 55, balance: -36)
        )),
        preset(4, "VV", CameraLook(
            light: .init(exposure: -0.12, contrast: -6, highlights: -1, shadows: -4, whites: 10, blacks: 1),
            curves: .init(
                main: [0.02, 0.098, 0.17, 0.3, 0.474, 0.64, 0.798, 0.918, 1],
                red: [0.002, 0.064, 0.18, 0.352, 0.494, 0.656, 0.812, 0.894, 0.982],
                green: [0.002, 0.062, 0.174, 0.344, 0.484, 0.642, 0.794, 0.876, 0.964],
                blue: [0, 0.056, 0.176, 0.358, 0.506, 0.668, 0.826, 0.908, 1],
                luma: [0.004, 0.142, 0.24, 0.356, 0.468, 0.612, 0.792, 0.904, 1]
            ),
            saturation: -6, vibrance: 3,
            hues: [-10, -24, -1, -8, -6, -14, -22, -35],
            saturations: [-3, 4, 18, 7, 7, 7, -6, 2],
            luminances: [-9, -12, -12, -6, 17, 10, 6, 10],
            wheels: .init(shadows: .init(-0.01, -0.042, -44), midtones: .init(0.042, 0.082, 64), highlights: .init(0.032, 0.142, 9),
                          blending: 39, balance: -22)
        )),
        preset(5, "VV2", CameraLook(
            light: .init(exposure: -0.17, contrast: -18, highlights: 5, shadows: -11, whites: 2, blacks: 5),
            curves: .init(
                main: [0.026, 0.114, 0.21, 0.344, 0.518, 0.668, 0.792, 0.878, 1],
                red: [0.02, 0.084, 0.178, 0.384, 0.524, 0.646, 0.772, 0.84, 0.918],
                green: [0.014, 0.078, 0.182, 0.416, 0.564, 0.69, 0.82, 0.89, 0.966],
                blue: [0, 0.06, 0.174, 0.414, 0.566, 0.706, 0.85, 0.924, 1],
                luma: [0, 0.16, 0.27, 0.384, 0.488, 0.628, 0.816, 0.926, 0.976]
            ),
            saturation: 0, vibrance: -6,
            hues: [6, -10, -11, -1, 24, -24, -40, -43],
            saturations: [-10, 6, 16, 11, 3, 10, -15, -6],
            luminances: [-9, -10, -7, 1, 10, 10, 10, 8],
            wheels: .init(shadows: .init(-0.116, -0.094, -50), midtones: .init(0.166, -0.062, 87), highlights: .init(0.21, 0.118, 17),
                          blending: 45, balance: -26)
        )),
        preset(6, "FL", CameraLook(
            light: .init(exposure: -0.39, contrast: 6, highlights: 15, shadows: -18, whites: 25, blacks: 3),
            curves: .init(
                main: [0.002, 0.138, 0.26, 0.438, 0.596, 0.738, 0.83, 0.894, 0.99],
                red: [0, 0.048, 0.148, 0.328, 0.51, 0.684, 0.834, 0.896, 0.99],
                green: [0.034, 0.088, 0.172, 0.336, 0.508, 0.668, 0.8, 0.858, 0.938],
                blue: [0.066, 0.12, 0.212, 0.388, 0.57, 0.73, 0.864, 0.922, 1],
                luma: [0, 0.158, 0.282, 0.406, 0.52, 0.654, 0.81, 0.928, 1]
            ),
            saturation: -20, vibrance: -11,
            hues: [27, -13, -21, 50, 11, -76, -81, -6],
            saturations: [4, 6, -9, 13, 44, 2, -25, -30],
            luminances: [-4, -7, -9, -2, 15, 18, 10, 7],
            wheels: .init(shadows: .init(0.254, 0.152, -66), midtones: .init(0.126, 0.16, 56), highlights: .init(-0.022, 0.23, 22),
                          blending: 58, balance: -43)
        )),
        preset(7, "IN", CameraLook(
            light: .init(exposure: -0.24, contrast: -7, highlights: 1, shadows: -11, whites: -16, blacks: 6),
            curves: .init(
                main: [0, 0.146, 0.274, 0.44, 0.556, 0.652, 0.774, 0.844, 1],
                red: [0, 0.076, 0.178, 0.362, 0.55, 0.722, 0.836, 0.936, 1],
                green: [0.124, 0.168, 0.238, 0.378, 0.524, 0.654, 0.738, 0.824, 1],
                blue: [0.194, 0.238, 0.304, 0.442, 0.59, 0.728, 0.816, 0.9, 1],
                luma: [0, 0.098, 0.208, 0.37, 0.512, 0.666, 0.844, 0.906, 1]
            ),
            saturation: -18, vibrance: -14,
            hues: [39, -8, -17, 14, 17, -41, -45, -8],
            saturations: [8, 24, 3, 0, 19, 2, -12, -11],
            luminances: [-6, -9, -4, -2, 11, 15, 9, 0],
            wheels: .init(shadows: .init(0.496, 0.262, -25), midtones: .init(0.158, 0.158, 32), highlights: .init(-0.44, 0.162, 44),
                          blending: 70, balance: -4)
        )),
        preset(8, "SH", CameraLook(
            light: .init(exposure: -0.06, contrast: -3, highlights: 16, shadows: 5, whites: -1, blacks: 6),
            curves: .init(
                main: [0.052, 0.136, 0.24, 0.394, 0.532, 0.662, 0.788, 0.878, 0.944],
                red: [0.008, 0.09, 0.186, 0.346, 0.508, 0.662, 0.818, 0.896, 1],
                green: [0.046, 0.118, 0.214, 0.372, 0.53, 0.682, 0.826, 0.898, 0.99],
                blue: [0.064, 0.136, 0.23, 0.386, 0.54, 0.686, 0.822, 0.886, 0.972],
                luma: [0.062, 0.23, 0.34, 0.476, 0.6, 0.706, 0.81, 0.888, 0.968]
            ),
            saturation: -20, vibrance: -10,
            hues: [40, -23, -21, -7, -85, -37, -16, 1],
            saturations: [-6, -6, 3, 24, 36, 10, 9, -32],
            luminances: [2, -6, -4, 0, 14, 11, 13, 7],
            wheels: .init(shadows: .init(0.224, 0.112, -7), midtones: .init(0.126, 0.034, 7), highlights: .init(-0.054, -0.03, -4),
                          blending: 52, balance: -61)
        )),
        preset(9, "BW", CameraLook(
            light: .init(exposure: -0.5, contrast: -7, highlights: 9, shadows: 11, whites: 8, blacks: 5),
            curves: .init(
                main: [0.062, 0.144, 0.286, 0.44, 0.544, 0.664, 0.77, 0.886, 1],
                red: [0.01, 0.144, 0.208, 0.31, 0.438, 0.574, 0.758, 0.882, 1],
                green: [0.028, 0.128, 0.174, 0.26, 0.376, 0.522, 0.816, 0.924, 0.988],
                blue: [0, 0.008, 0.228, 0.476, 0.702, 0.95, 1, 0.908, 1]
            ),
            saturation: -100, vibrance: 0,
            wheels: .init(shadows: .init(0, 0, -100), midtones: .init(0, 0, 100), highlights: .init(0, 0, 43),
                          blending: 31, balance: -78)
        )),
        preset(10, "SE", CameraLook(
            light: .init(exposure: -0.39, contrast: -7, highlights: 7, shadows: 4, whites: 16, blacks: 9),
            curves: .init(
                main: [0.028, 0.148, 0.286, 0.438, 0.546, 0.672, 0.772, 0.872, 1],
                red: [0.016, 0.124, 0.186, 0.298, 0.426, 0.554, 0.736, 0.874, 1],
                green: [0, 0.106, 0.15, 0.246, 0.362, 0.502, 0.782, 0.938, 1],
                blue: [0, 0.044, 0.244, 0.484, 0.712, 0.95, 1, 0.92, 1]
            ),
            saturation: -100, vibrance: 0,
            wheels: .init(shadows: .init(0.562, 0.264, -100), midtones: .init(0.388, 0.19, 100), highlights: .init(0.244, 0.056, 54),
                          blending: 35, balance: -62)
        ))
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
