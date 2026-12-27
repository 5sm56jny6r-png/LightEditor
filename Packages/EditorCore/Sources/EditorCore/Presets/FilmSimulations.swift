import Foundation
import ImageIO

/// Fujifilm film simulations: built-in presets with the same names, and detection
/// of the simulation a RAF (or Fuji JPEG) was shot with.
///
/// The presets are approximations built from this app's own controls, fitted to what an
/// X-T5 makes of the same RAWs (see `CameraLook`). They are not Fujifilm's rendering, and
/// the names are Fujifilm's trademarks, used only to say which look they aim for.
public enum FilmSimulations {
    public static let collection = "Fujifilm"

    private static func id(_ n: Int) -> UUID { UUID(uuidString: String(format: "00000000-0000-0000-0001-%012d", n))! }

    private static func preset(_ n: Int, _ name: String, _ look: CameraLook) -> Preset {
        var preset = Preset(id: id(n), name: name, groups: [.light, .color, .grade, .effects], params: look.params, isBuiltIn: true)
        preset.collection = collection
        return preset
    }

    public static let presets: [Preset] = [
        preset(1, "Provia", CameraLook(
            light: .init(exposure: 0.15, contrast: 17, highlights: -8, shadows: 8, whites: -31, blacks: -15),
            curve: [0.02, 0.215, 0.455, 0.71, 1],
            saturation: -3, vibrance: -23,
            hues: [-8, -17, -18, -6, -11, -21, -3, -5],
            saturations: [2, -6, 0, 6, 2, 7, -2, -5],
            luminances: [7, 0, -11, -4, 13, 18, 10, 15],
            wheels: .init(shadows: (0, 0), midtones: (-0.02, 0), highlights: (-0.02, 0))
        )),
        preset(2, "Velvia", CameraLook(
            light: .init(exposure: 0.35, contrast: 7, highlights: 0, shadows: 25, whites: -53, blacks: -26),
            curve: [0, 0.135, 0.415, 0.66, 1],
            saturation: -4, vibrance: 2,
            hues: [0, 0, -7, -4, -9, -2, -2, -7],
            saturations: [-6, -2, 0, -2, -2, 5, 0, -8],
            luminances: [8, 0, -7, -5, 10, 16, 9, 14],
            wheels: .init(shadows: (0, 0), midtones: (-0.02, 0), highlights: (0, -0.03))
        )),
        preset(3, "Astia", CameraLook(
            light: .init(exposure: 0.15, contrast: 11, highlights: -6, shadows: 8, whites: -36, blacks: -18),
            curve: [0.005, 0.205, 0.465, 0.71, 1],
            saturation: 2, vibrance: -19,
            hues: [3, -11, -20, -15, 3, -12, -5, -7],
            saturations: [-2, -9, 0, -2, 0, 16, 0, -9],
            luminances: [7, 0, -7, -2, 11, 14, 7, 13],
            wheels: .init(shadows: (0, 0), midtones: (0, 0), highlights: (-0.03, 0))
        )),
        preset(4, "Classic Chrome", CameraLook(
            light: .init(exposure: 0, contrast: 14, highlights: -8, shadows: -6, whites: 2, blacks: -26),
            curve: [0.015, 0.245, 0.5, 0.75, 1],
            saturation: -17, vibrance: -27,
            hues: [-5, -21, -26, -7, -9, -40, -4, 0],
            saturations: [7, -3, -4, 0, 4, 0, -6, -6],
            luminances: [12, 0, -12, -7, 12, 19, 9, 16],
            wheels: .init(shadows: (0, 0), midtones: (0, 0.02), highlights: (-0.03, 0))
        )),
        preset(5, "Classic Neg.", CameraLook(
            light: .init(exposure: 0.1, contrast: 3, highlights: 2, shadows: -14, whites: 8, blacks: -15),
            curve: [0.035, 0.225, 0.5, 0.78, 1],
            saturation: -20, vibrance: -47,
            hues: [22, -10, -12, 12, 10, -16, 0, 6],
            saturations: [13, 7, -6, -4, 2, 2, -4, -5],
            luminances: [6, -4, -17, -8, 12, 28, 8, 11],
            wheels: .init(shadows: (-0.06, 0), midtones: (-0.04, 0), highlights: (0.12, 0))
        )),
        preset(6, "Nostalgic Neg.", CameraLook(
            light: .init(exposure: -0.2, contrast: -8, highlights: 10, shadows: -9, whites: 32, blacks: 6),
            curve: [0.005, 0.285, 0.525, 0.75, 1],
            saturation: -4, vibrance: -20,
            hues: [19, -10, -25, -5, 8, -27, -5, 4],
            saturations: [0, 0, -6, 0, 0, 13, -5, -10],
            luminances: [4, -5, -17, -9, 13, 16, 9, 14],
            wheels: .init(shadows: (0.04, 0), midtones: (0.06, 0.04), highlights: (0.08, 0.07))
        )),
        preset(7, "Pro Neg. Hi", CameraLook(
            light: .init(exposure: 0.2, contrast: 21, highlights: -13, shadows: -3, whites: -26, blacks: -32),
            curve: [0.005, 0.22, 0.465, 0.695, 1],
            saturation: -7, vibrance: -23,
            hues: [-14, -12, -19, -14, -14, -13, -3, -7],
            saturations: [0, -9, 2, 7, 0, 7, 0, -4],
            luminances: [6, -2, -11, -3, 13, 18, 10, 15],
            wheels: .init(shadows: (0, 0), midtones: (0, 0.02), highlights: (-0.02, 0))
        )),
        preset(8, "Pro Neg. Std", CameraLook(
            light: .init(exposure: 0.1, contrast: 16, highlights: -8, shadows: 2, whites: -14, blacks: -21),
            curve: [0.045, 0.25, 0.475, 0.715, 1],
            saturation: -15, vibrance: -19,
            hues: [-19, -14, -17, -12, -15, -26, -3, -7],
            saturations: [0, -7, 0, 7, 2, 4, -2, -3],
            luminances: [4, -4, -11, -4, 14, 21, 10, 15],
            wheels: .init(shadows: (0, 0), midtones: (0, 0.02), highlights: (-0.02, 0))
        )),
        preset(9, "Eterna", CameraLook(
            light: .init(exposure: 0, contrast: -5, highlights: 0, shadows: -9, whites: 0, blacks: -9),
            curve: [0.065, 0.275, 0.5, 0.735, 1],
            saturation: -21, vibrance: -22,
            hues: [-6, -10, -18, -8, -11, -30, -3, -3],
            saturations: [0, -2, 0, 3, 3, 0, -4, -4],
            luminances: [4, -4, -12, -4, 15, 20, 10, 15],
            wheels: .init(shadows: (0, 0), midtones: (0, 0), highlights: (-0.02, 0))
        )),
        preset(10, "Eterna Bleach Bypass", CameraLook(
            light: .init(exposure: -0.1, contrast: 10, highlights: 14, shadows: -11, whites: 12, blacks: -4),
            curve: [0.04, 0.225, 0.51, 0.785, 1],
            saturation: -48, vibrance: -41,
            hues: [-5, -5, -7, -3, -4, -18, 0, 0],
            saturations: [5, -2, 0, 0, -2, -12, -2, 0],
            luminances: [-4, -5, -18, -5, 12, 31, 7, 12]
        )),
        preset(11, "Reala Ace", CameraLook(
            light: .init(exposure: 0, contrast: 0, highlights: 17, shadows: 5, whites: 4, blacks: -11),
            curve: [0.02, 0.24, 0.485, 0.74, 1],
            saturation: -4, vibrance: -18,
            hues: [-11, -13, -19, -14, -13, -16, -4, -7],
            saturations: [0, -7, 2, 6, -2, 4, 0, -5],
            luminances: [6, 0, -12, -6, 8, 9, 7, 14],
            wheels: .init(shadows: (0, 0), midtones: (0, 0.02), highlights: (-0.02, 0))
        )),
        preset(12, "Acros", CameraLook(
            light: .init(exposure: 0.15, contrast: 4, highlights: 26, shadows: -4, whites: -17, blacks: 11),
            curve: [0.01, 0.235, 0.45, 0.67, 1],
            saturation: -100, vibrance: 0,
            grain: (amount: 22, size: 20)
        )),
        preset(13, "Monochrome", CameraLook(
            light: .init(exposure: 0.15, contrast: 2, highlights: 26, shadows: 0, whites: -20, blacks: 15),
            curve: [0.015, 0.24, 0.45, 0.665, 1],
            saturation: -100, vibrance: 0
        )),
        preset(14, "Sepia", CameraLook(
            light: .init(exposure: 0.2, contrast: 13, highlights: 18, shadows: 6, whites: -22, blacks: -11),
            curve: [0, 0.24, 0.45, 0.67, 1],
            saturation: -100, vibrance: 0,
            wheels: .init(shadows: (0.38, 0.25), midtones: (0.53, 0.31), highlights: (0.34, 0.2))
        )),
    ]

    /// The preset name for the `FilmSimulation` code Fujifilm writes in EXIF
    /// (exiftool's FilmMode), or nil for codes we don't know.
    public static func name(forCode code: Int) -> String? {
        switch code {
        case 0x000: "Provia"
        case 0x100, 0x110, 0x120, 0x130, 0x300: "Astia"
        case 0x200, 0x400: "Velvia"
        case 0x500: "Pro Neg. Std"
        case 0x501: "Pro Neg. Hi"
        case 0x600: "Classic Chrome"
        case 0x700: "Eterna"
        case 0x800: "Classic Neg."
        case 0x900: "Eterna Bleach Bypass"
        case 0xA00: "Nostalgic Neg."
        case 0xB00: "Reala Ace"
        default: nil
        }
    }

    /// Reads the film simulation from image metadata, if the camera recorded one.
    public static func detect(in properties: [CFString: Any]) -> String? {
        // Look up by string: CFString-keyed Swift dictionaries don't reliably match
        // keys that came from ImageIO.
        let byName = Dictionary(properties.map { ($0.key as String, $0.value) }, uniquingKeysWith: { first, _ in first })
        guard let style = byName["{PictureStyle}"] as? [String: Any] else { return nil }
        // Each entry is (label, value, default); the label is a string.
        func code(_ key: String) -> Int? {
            guard let entry = style[key] as? [Any] else { return nil }
            if entry.count > 1, let value = entry[1] as? Int { return value }
            return (entry.first as? String).flatMap { Int($0) } ?? entry.first as? Int
        }
        if let monochrome = code("Monochrome"), monochrome != 0 { return "Monochrome" }
        guard let code = code("FilmSimulation") else { return nil }
        return name(forCode: code)
    }

    public static func preset(named name: String) -> Preset? {
        presets.first { $0.name == name }
    }
}
