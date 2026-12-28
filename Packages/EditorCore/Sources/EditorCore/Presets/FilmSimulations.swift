import Foundation
import ImageIO

/// Fujifilm film simulations: built-in presets with the same names, and detection
/// of the simulation a RAF (or Fuji JPEG) was shot with.
///
/// The presets are approximations built from this app's own controls, fitted to what an
/// X-T5 makes of the same RAWs (see `CameraLook`); Sony RAWs get their own version
/// (`Preset.fitted(to:)`). They are not Fujifilm's rendering, and
/// the names are Fujifilm's trademarks, used only to say which look they aim for.
public enum FilmSimulations {
    public static let collection = "Fujifilm"

    private static func id(_ n: Int) -> UUID { UUID(uuidString: String(format: "00000000-0000-0000-0001-%012d", n))! }

    static func preset(_ n: Int, _ name: String, _ look: CameraLook) -> Preset {
        var preset = Preset(id: id(n), name: name, groups: [.light, .color, .grade, .effects], params: look.params, isBuiltIn: true)
        preset.collection = collection
        return preset
    }

    public static let presets: [Preset] = [
        preset(1, "Provia", CameraLook(
            light: .init(exposure: 0.06, contrast: -26, highlights: 9, shadows: 9, whites: -5, blacks: 24),
            curves: .init(
                main: [0.064, 0.102, 0.208, 0.334, 0.472, 0.616, 0.768, 0.872, 1],
                red: [0, 0.076, 0.144, 0.314, 0.472, 0.626, 0.792, 0.904, 1],
                green: [0.02, 0.106, 0.168, 0.314, 0.456, 0.608, 0.762, 0.872, 0.96],
                blue: [0.09, 0.16, 0.218, 0.368, 0.512, 0.658, 0.808, 0.91, 1],
                luma: [0, 0.07, 0.204, 0.388, 0.546, 0.696, 0.844, 0.924, 0.99]
            ),
            saturation: -3, vibrance: -21,
            hues: [-15, -23, -18, -3, -14, -11, -21, -22],
            saturations: [-1, -10, 0, 10, 10, 1, 1, -10],
            luminances: [-3, -6, -9, -6, 2, 11, 6, 6],
            wheels: .init(shadows: .init(0.19, 0.176, -66), midtones: .init(0.104, 0.238, 10), highlights: .init(-0.148, 0.096, 8),
                          blending: 61, balance: -38)
        )),
        preset(2, "Velvia", CameraLook(
            light: .init(exposure: 0, contrast: -9, highlights: 12, shadows: 16, whites: -6, blacks: 1),
            curves: .init(
                main: [0.01, 0.038, 0.124, 0.28, 0.432, 0.584, 0.752, 0.88, 1],
                red: [0.002, 0.068, 0.156, 0.31, 0.456, 0.602, 0.78, 0.902, 1],
                green: [0, 0.068, 0.156, 0.31, 0.454, 0.596, 0.758, 0.882, 0.988],
                blue: [0, 0.064, 0.158, 0.318, 0.464, 0.618, 0.806, 0.926, 1],
                luma: [0, 0.158, 0.282, 0.438, 0.578, 0.698, 0.838, 0.926, 1]
            ),
            saturation: -2, vibrance: -17,
            hues: [-1, 5, -13, -5, -3, 2, -12, -26],
            saturations: [-5, -5, 9, 7, -2, 3, 10, -12],
            luminances: [-4, -3, -5, -6, 2, 7, 2, 3],
            wheels: .init(shadows: .init(-0.03, -0.008, -43), midtones: .init(0.02, 0.04, 17), highlights: .init(-0.014, 0.194, 16),
                          blending: 40, balance: -25)
        )),
        preset(3, "Astia", CameraLook(
            light: .init(exposure: -0.16, contrast: -6, highlights: 22, shadows: 24, whites: -20, blacks: 8),
            curves: .init(
                main: [0.03, 0.082, 0.158, 0.304, 0.458, 0.612, 0.764, 0.876, 1],
                red: [0.006, 0.066, 0.16, 0.308, 0.446, 0.578, 0.734, 0.85, 1],
                green: [0, 0.07, 0.162, 0.306, 0.446, 0.594, 0.766, 0.9, 0.994],
                blue: [0.052, 0.118, 0.222, 0.39, 0.542, 0.686, 0.85, 0.968, 1],
                luma: [0, 0.124, 0.24, 0.424, 0.578, 0.694, 0.82, 0.916, 1]
            ),
            saturation: -15, vibrance: -14,
            hues: [-18, -31, -22, 3, 9, -17, -27, -22],
            saturations: [1, -11, -7, 2, 14, 12, 1, -10],
            luminances: [-1, -3, -5, -5, -3, 3, 2, 3],
            wheels: .init(shadows: .init(0.162, 0.226, -43), midtones: .init(0.248, 0.336, 14), highlights: .init(0.21, 0.174, 42),
                          blending: 46, balance: -41)
        )),
        preset(4, "Classic Chrome", CameraLook(
            light: .init(exposure: -0.26, contrast: -23, highlights: 10, shadows: 4, whites: -6, blacks: 19),
            curves: .init(
                main: [0.038, 0.092, 0.204, 0.35, 0.506, 0.644, 0.8, 0.896, 1],
                red: [0.004, 0.08, 0.17, 0.354, 0.518, 0.686, 0.838, 0.962, 1],
                green: [0, 0.104, 0.178, 0.322, 0.456, 0.614, 0.754, 0.87, 0.99],
                blue: [0.166, 0.228, 0.29, 0.428, 0.558, 0.696, 0.814, 0.906, 0.972],
                luma: [0, 0.054, 0.192, 0.382, 0.55, 0.7, 0.848, 0.928, 0.998]
            ),
            saturation: -18, vibrance: -16,
            hues: [-16, -35, -36, -7, -8, -22, -26, -17],
            saturations: [0, -7, -3, -4, 10, -4, -9, -13],
            luminances: [-1, -7, -9, -5, 2, 18, 10, 6],
            wheels: .init(shadows: .init(0.282, 0.318, -76), midtones: .init(0.08, 0.42, 6), highlights: .init(-0.314, 0.05, 41),
                          blending: 65, balance: -56)
        )),
        preset(5, "Classic Neg.", CameraLook(
            light: .init(exposure: -0.03, contrast: 15, highlights: -6, shadows: -22, whites: 8, blacks: -10),
            curves: .init(
                main: [0.004, 0.114, 0.206, 0.348, 0.522, 0.672, 0.792, 0.876, 1],
                red: [0.02, 0.1, 0.204, 0.402, 0.566, 0.726, 0.868, 0.94, 1],
                green: [0.056, 0.128, 0.21, 0.354, 0.488, 0.634, 0.782, 0.874, 0.936],
                blue: [0, 0.082, 0.196, 0.368, 0.496, 0.622, 0.766, 0.85, 0.914],
                luma: [0, 0.144, 0.246, 0.374, 0.524, 0.69, 0.852, 0.928, 0.988]
            ),
            saturation: -30, vibrance: -22,
            hues: [27, -14, -13, 42, 36, -2, 4, 54],
            saturations: [32, 25, 1, 2, 13, 10, -11, -26],
            luminances: [-5, -15, -28, -17, 18, 37, 38, 22],
            wheels: .init(shadows: .init(0.126, -0.252, -75), midtones: .init(-0.212, 0.012, 12), highlights: .init(-0.126, -0.014, 26),
                          blending: 49, balance: 8)
        )),
        preset(6, "Nostalgic Neg.", CameraLook(
            light: .init(exposure: 0.01, contrast: -14, highlights: 10, shadows: 0, whites: -1, blacks: 12),
            curves: .init(
                main: [0.024, 0.11, 0.196, 0.344, 0.48, 0.624, 0.78, 0.88, 1],
                red: [0, 0.074, 0.204, 0.36, 0.522, 0.676, 0.814, 0.916, 1],
                green: [0.004, 0.066, 0.194, 0.33, 0.462, 0.602, 0.75, 0.866, 0.968],
                blue: [0.024, 0.084, 0.218, 0.378, 0.534, 0.666, 0.794, 0.896, 1],
                luma: [0.004, 0.134, 0.232, 0.39, 0.532, 0.674, 0.828, 0.922, 0.994]
            ),
            saturation: -20, vibrance: -15,
            hues: [11, -19, -18, 0, 8, -30, -40, -6],
            saturations: [4, 1, 10, 16, 18, 12, -3, -23],
            luminances: [-10, -17, -16, -11, 2, 10, 6, 3],
            wheels: .init(shadows: .init(0.072, 0.094, -43), midtones: .init(0.08, 0.356, 24), highlights: .init(-0.058, 0.042, 10),
                          blending: 59, balance: -95)
        )),
        preset(7, "Pro Neg. Hi", CameraLook(
            light: .init(exposure: -0.05, contrast: 1, highlights: 4, shadows: -10, whites: 7, blacks: -4),
            curves: .init(
                main: [0.008, 0.104, 0.184, 0.326, 0.468, 0.614, 0.77, 0.878, 1],
                red: [0, 0.038, 0.156, 0.318, 0.464, 0.614, 0.782, 0.906, 1],
                green: [0.008, 0.058, 0.166, 0.318, 0.456, 0.604, 0.76, 0.886, 0.986],
                blue: [0.078, 0.122, 0.222, 0.37, 0.508, 0.646, 0.802, 0.918, 0.998],
                luma: [0, 0.16, 0.282, 0.424, 0.562, 0.7, 0.838, 0.928, 1]
            ),
            saturation: -13, vibrance: -19,
            hues: [-21, -12, -25, -14, -22, -8, -22, -38],
            saturations: [-6, -12, 6, 7, 6, -1, 0, -6],
            luminances: [-4, -5, -9, -7, 0, 11, 7, 7],
            wheels: .init(shadows: .init(0.292, 0.31, -79), midtones: .init(0.13, 0.198, 13), highlights: .init(-0.032, 0.124, 11),
                          blending: 56, balance: -5)
        )),
        preset(8, "Pro Neg. Std", CameraLook(
            light: .init(exposure: -0.04, contrast: -20, highlights: 10, shadows: 11, whites: 11, blacks: 18),
            curves: .init(
                main: [0.042, 0.104, 0.206, 0.336, 0.478, 0.622, 0.772, 0.876, 1],
                red: [0, 0.078, 0.154, 0.314, 0.458, 0.608, 0.774, 0.894, 1],
                green: [0.034, 0.118, 0.188, 0.33, 0.462, 0.612, 0.768, 0.884, 0.988],
                blue: [0.164, 0.218, 0.276, 0.41, 0.538, 0.674, 0.814, 0.912, 1],
                luma: [0, 0.058, 0.196, 0.38, 0.544, 0.694, 0.836, 0.924, 0.994]
            ),
            saturation: -13, vibrance: -18,
            hues: [-26, -13, -17, -13, -25, -14, -26, -35],
            saturations: [-9, -21, 2, 8, 5, -3, -1, -6],
            luminances: [-6, -7, -9, -5, 1, 11, 8, 6],
            wheels: .init(shadows: .init(0.286, 0.282, -55), midtones: .init(0.184, 0.246, 13), highlights: .init(-0.06, 0.034, 7),
                          blending: 60, balance: -57)
        )),
        preset(9, "Eterna", CameraLook(
            light: .init(exposure: -0.03, contrast: -34, highlights: 12, shadows: -12, whites: 10, blacks: 18),
            curves: .init(
                main: [0.016, 0.086, 0.194, 0.338, 0.5, 0.636, 0.776, 0.874, 1],
                red: [0, 0.106, 0.192, 0.342, 0.476, 0.628, 0.786, 0.9, 1],
                green: [0.064, 0.156, 0.224, 0.344, 0.456, 0.598, 0.752, 0.864, 0.964],
                blue: [0.162, 0.234, 0.302, 0.426, 0.542, 0.68, 0.822, 0.916, 1],
                luma: [0, 0.066, 0.212, 0.374, 0.51, 0.65, 0.808, 0.908, 0.998]
            ),
            saturation: -21, vibrance: -18,
            hues: [-13, -20, -19, -9, -22, -18, -25, -16],
            saturations: [0, -13, 8, 12, 12, -5, -2, -7],
            luminances: [-6, -10, -11, -4, 5, 13, 8, 5],
            wheels: .init(shadows: .init(0.27, 0.23, -47), midtones: .init(0.112, 0.29, 39), highlights: .init(-0.126, 0.082, 9),
                          blending: 60, balance: -68)
        )),
        preset(10, "Eterna Bleach Bypass", CameraLook(
            light: .init(exposure: -0.04, contrast: -14, highlights: 13, shadows: -19, whites: 3, blacks: 20),
            curves: .init(
                main: [0.114, 0.166, 0.23, 0.346, 0.504, 0.644, 0.802, 0.89, 1],
                red: [0.01, 0.082, 0.188, 0.398, 0.554, 0.708, 0.836, 0.924, 1],
                green: [0, 0.066, 0.18, 0.364, 0.498, 0.648, 0.774, 0.864, 0.932],
                blue: [0.018, 0.162, 0.264, 0.44, 0.57, 0.708, 0.82, 0.892, 0.946],
                luma: [0, 0.05, 0.206, 0.344, 0.466, 0.614, 0.804, 0.92, 1]
            ),
            saturation: -49, vibrance: -22,
            hues: [-13, -18, -29, -5, -2, -20, -5, -12],
            saturations: [19, 4, 17, 5, 0, -13, -18, -5],
            luminances: [-13, -21, -27, -6, 17, 29, 29, 14],
            wheels: .init(shadows: .init(0.112, 0.176, -85), midtones: .init(-0.106, 0.144, 62), highlights: .init(-0.112, 0.022, 20),
                          blending: 40, balance: -75)
        )),
        preset(11, "Reala Ace", CameraLook(
            light: .init(exposure: 0.04, contrast: -2, highlights: 3, shadows: -1, whites: -10, blacks: -9),
            curves: .init(
                main: [0.018, 0.09, 0.2, 0.338, 0.48, 0.63, 0.784, 0.88, 1],
                red: [0, 0.09, 0.182, 0.346, 0.5, 0.642, 0.794, 0.908, 1],
                green: [0.012, 0.096, 0.18, 0.338, 0.482, 0.618, 0.76, 0.872, 0.966],
                blue: [0.026, 0.108, 0.194, 0.352, 0.504, 0.646, 0.798, 0.91, 1],
                luma: [0, 0.14, 0.252, 0.408, 0.566, 0.72, 0.856, 0.928, 0.986]
            ),
            saturation: -12, vibrance: -17,
            hues: [-16, -16, -21, -17, -24, -16, -31, -34],
            saturations: [-1, -2, 10, 13, 2, 1, 3, -12],
            luminances: [-4, -8, -13, -10, -4, 3, 2, 6],
            wheels: .init(shadows: .init(0.092, 0.062, -29), midtones: .init(0.014, 0.072, -28), highlights: .init(-0.126, 0.11, 12),
                          blending: 43, balance: 42)
        )),
        preset(12, "Acros", CameraLook(
            light: .init(exposure: -0.04, contrast: -25, highlights: 0, shadows: 14, whites: -8, blacks: 7),
            curves: .init(
                main: [0, 0.134, 0.264, 0.404, 0.512, 0.618, 0.762, 0.894, 1],
                red: [0.026, 0.098, 0.184, 0.296, 0.426, 0.582, 0.742, 0.888, 1],
                green: [0.044, 0.09, 0.166, 0.268, 0.398, 0.552, 0.754, 0.92, 0.978],
                blue: [0, 0.034, 0.234, 0.472, 0.7, 0.95, 1, 0.936, 1]
            ),
            saturation: -100, vibrance: 0,
            wheels: .init(shadows: .init(0, 0, -87), midtones: .init(0, 0, 100), highlights: .init(0, 0, 17),
                          blending: 28, balance: -82),
            grain: (amount: 22, size: 20)
        )),
        preset(13, "Monochrome", CameraLook(
            light: .init(exposure: -0.06, contrast: -27, highlights: 2, shadows: 14, whites: -11, blacks: 11),
            curves: .init(
                main: [0, 0.15, 0.266, 0.4, 0.508, 0.614, 0.754, 0.886, 1],
                red: [0.024, 0.098, 0.184, 0.302, 0.43, 0.584, 0.748, 0.892, 1],
                green: [0.048, 0.084, 0.164, 0.272, 0.4, 0.554, 0.766, 0.928, 0.91],
                blue: [0, 0.018, 0.226, 0.476, 0.7, 0.95, 1, 0.934, 1]
            ),
            saturation: -100, vibrance: 0,
            wheels: .init(shadows: .init(0, 0, -77), midtones: .init(0, 0, 100), highlights: .init(0, 0, 18),
                          blending: 30, balance: -80)
        )),
        preset(14, "Sepia", CameraLook(
            light: .init(exposure: 0.18, contrast: -15, highlights: -7, shadows: 7, whites: -54, blacks: -13),
            curves: .init(
                main: [0, 0.114, 0.252, 0.416, 0.534, 0.638, 0.77, 0.85, 1],
                red: [0.06, 0.094, 0.152, 0.268, 0.398, 0.556, 0.746, 0.91, 1],
                green: [0.032, 0.072, 0.144, 0.252, 0.378, 0.534, 0.716, 0.928, 1],
                blue: [0, 0.114, 0.278, 0.5, 0.708, 0.95, 1, 0.918, 1]
            ),
            saturation: -100, vibrance: 0,
            wheels: .init(shadows: .init(-0.142, -0.052, 0), midtones: .init(0.534, 0.314, -22), highlights: .init(0.404, 0.238, 100),
                          blending: 46, balance: 91)
        ))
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
