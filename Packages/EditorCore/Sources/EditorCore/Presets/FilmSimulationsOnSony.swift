import Foundation

extension Preset {
    /// The preset with the values meant for the camera a photo is from.
    ///
    /// Two brands' RAWs of one scene decode to slightly different colors and brightness, so
    /// the film simulations come in two versions: fitted to an X-T5's RAWs, which every other
    /// camera gets too, and to an α7R V's. Both have the same ID and name; the user sees one.
    public func fitted(to info: SourceInfo) -> Preset {
        guard isBuiltIn, info.isRAW, info.cameraMake?.caseInsensitiveCompare("Sony") == .orderedSame else { return self }
        return FilmSimulations.onSony.first { $0.id == id } ?? self
    }
}

extension FilmSimulations {
    /// The film simulations for Sony RAWs: what an X-T5 would make of the same scenes. Fitted
    /// by `calibrate-looks.sh fujifilm-on-sony` (see `CameraLook`).
    static let onSony: [Preset] = [
        preset(1, "Provia", CameraLook(
            light: .init(exposure: 0, contrast: -20, highlights: 10, shadows: 15, whites: 0, blacks: 26),
            curves: .init(
                main: [0.068, 0.106, 0.168, 0.3, 0.448, 0.604, 0.762, 0.872, 1],
                red: [0, 0.07, 0.174, 0.322, 0.466, 0.614, 0.782, 0.896, 1],
                green: [0.028, 0.108, 0.202, 0.338, 0.472, 0.616, 0.774, 0.886, 0.998],
                blue: [0.086, 0.146, 0.236, 0.366, 0.496, 0.634, 0.786, 0.892, 0.992],
                luma: [0, 0.07, 0.198, 0.386, 0.556, 0.7, 0.838, 0.922, 1]
            ),
            saturation: 1, vibrance: -22,
            hues: [-6, -5, -19, -4, -2, -13, -18, -27],
            saturations: [-6, -11, 0, 6, 9, 6, -4, -14],
            luminances: [-3, -4, -8, -8, 1, 9, 10, 7],
            wheels: .init(shadows: .init(0.188, 0.136, -61), midtones: .init(0.106, 0.096, -3), highlights: .init(-0.032, 0.004, 4),
                          blending: 57, balance: -17)
        )),
        preset(2, "Velvia", CameraLook(
            light: .init(exposure: -0.2, contrast: -10, highlights: 37, shadows: 31, whites: -30, blacks: 2),
            curves: .init(
                main: [0.01, 0.04, 0.12, 0.272, 0.426, 0.576, 0.744, 0.884, 1],
                red: [0.002, 0.068, 0.15, 0.298, 0.438, 0.58, 0.748, 0.852, 1],
                green: [0, 0.068, 0.156, 0.314, 0.466, 0.624, 0.806, 0.93, 0.992],
                blue: [0.002, 0.072, 0.166, 0.336, 0.496, 0.662, 0.864, 0.976, 0.986],
                luma: [0, 0.138, 0.254, 0.434, 0.564, 0.662, 0.786, 0.918, 1]
            ),
            saturation: -1, vibrance: -18,
            hues: [-5, -1, -9, 7, -2, -4, -9, -29],
            saturations: [-4, -8, 1, 5, 15, 11, -1, -8],
            luminances: [3, 0, -2, -5, -4, 1, 3, 3],
            wheels: .init(shadows: .init(-0.01, 0.018, -46), midtones: .init(0.15, 0.108, 7), highlights: .init(0.294, 0.168, 41),
                          blending: 56, balance: -18)
        )),
        preset(3, "Astia", CameraLook(
            light: .init(exposure: -0.2, contrast: -11, highlights: 22, shadows: 22, whites: -30, blacks: 5),
            curves: .init(
                main: [0.03, 0.08, 0.154, 0.296, 0.45, 0.614, 0.77, 0.878, 1],
                red: [0.008, 0.074, 0.168, 0.312, 0.446, 0.572, 0.73, 0.856, 1],
                green: [0.006, 0.076, 0.168, 0.31, 0.452, 0.592, 0.76, 0.91, 0.99],
                blue: [0.024, 0.096, 0.206, 0.374, 0.524, 0.67, 0.846, 0.974, 0.976],
                luma: [0, 0.116, 0.23, 0.428, 0.572, 0.684, 0.82, 0.914, 1]
            ),
            saturation: -13, vibrance: -15,
            hues: [-14, -20, -22, 3, 15, -17, -26, -27],
            saturations: [1, -8, -4, 1, 15, 18, 3, -8],
            luminances: [1, -1, -3, -5, -4, 1, 1, 3],
            wheels: .init(shadows: .init(0.054, 0.078, -35), midtones: .init(0.2, 0.264, -4), highlights: .init(0.25, 0.222, 55),
                          blending: 65, balance: -2)
        )),
        preset(4, "Classic Chrome", CameraLook(
            light: .init(exposure: 0, contrast: -16, highlights: 8, shadows: 13, whites: 0, blacks: 23),
            curves: .init(
                main: [0.094, 0.128, 0.196, 0.326, 0.468, 0.616, 0.768, 0.872, 1],
                red: [0, 0, 0.128, 0.322, 0.492, 0.646, 0.798, 0.904, 1],
                green: [0, 0.08, 0.184, 0.328, 0.464, 0.604, 0.746, 0.844, 0.938],
                blue: [0.064, 0.196, 0.284, 0.424, 0.562, 0.692, 0.822, 0.904, 0.99],
                luma: [0, 0.042, 0.166, 0.356, 0.528, 0.678, 0.826, 0.916, 0.98]
            ),
            saturation: -19, vibrance: -17,
            hues: [-12, -26, -37, -5, 0, -30, -33, -11],
            saturations: [1, -8, 1, 1, 23, 2, -3, -11],
            luminances: [0, -5, -9, -6, -3, 11, 7, 7],
            wheels: .init(shadows: .init(0.308, 0.258, -61), midtones: .init(0.16, 0.322, 5), highlights: .init(-0.226, 0.086, 21),
                          blending: 67, balance: -56)
        )),
        preset(5, "Classic Neg.", CameraLook(
            light: .init(exposure: -0.07, contrast: 11, highlights: -5, shadows: -22, whites: 13, blacks: -10),
            curves: .init(
                main: [0.01, 0.112, 0.198, 0.338, 0.508, 0.644, 0.786, 0.878, 1],
                red: [0, 0.086, 0.196, 0.386, 0.554, 0.736, 0.864, 0.934, 1],
                green: [0.054, 0.128, 0.216, 0.352, 0.49, 0.654, 0.79, 0.878, 0.958],
                blue: [0.008, 0.09, 0.2, 0.36, 0.488, 0.634, 0.768, 0.852, 0.93],
                luma: [0, 0.138, 0.24, 0.374, 0.526, 0.69, 0.852, 0.93, 0.994]
            ),
            saturation: -24, vibrance: -24,
            hues: [31, -7, -13, 42, 46, -1, 2, 50],
            saturations: [23, 17, -5, -4, 23, 11, -16, -26],
            luminances: [-4, -12, -26, -16, 17, 32, 36, 21],
            wheels: .init(shadows: .init(0.212, -0.232, -70), midtones: .init(-0.152, -0.002, 3), highlights: .init(-0.098, -0.022, 19),
                          blending: 49, balance: 12)
        )),
        preset(6, "Nostalgic Neg.", CameraLook(
            light: .init(exposure: 0.01, contrast: -16, highlights: 6, shadows: -3, whites: 2, blacks: 12),
            curves: .init(
                main: [0.02, 0.108, 0.194, 0.33, 0.464, 0.606, 0.766, 0.87, 1],
                red: [0, 0.072, 0.196, 0.36, 0.52, 0.674, 0.814, 0.912, 0.982],
                green: [0.012, 0.076, 0.2, 0.338, 0.472, 0.612, 0.752, 0.856, 0.948],
                blue: [0.03, 0.088, 0.218, 0.382, 0.536, 0.666, 0.798, 0.896, 1],
                luma: [0, 0.134, 0.232, 0.386, 0.528, 0.672, 0.824, 0.912, 0.992]
            ),
            saturation: -16, vibrance: -17,
            hues: [16, -11, -21, 4, 17, -30, -42, -4],
            saturations: [1, -3, 6, 14, 22, 19, 4, -22],
            luminances: [-9, -15, -15, -10, 0, 7, 5, 3],
            wheels: .init(shadows: .init(0.104, 0.068, -41), midtones: .init(0.116, 0.31, 20), highlights: .init(-0.066, 0.136, 14),
                          blending: 66, balance: -85)
        )),
        preset(7, "Pro Neg. Hi", CameraLook(
            light: .init(exposure: 0, contrast: 3, highlights: -2, shadows: -5, whites: 3, blacks: -13),
            curves: .init(
                main: [0.018, 0.076, 0.16, 0.308, 0.454, 0.598, 0.752, 0.864, 1],
                red: [0, 0.082, 0.176, 0.322, 0.46, 0.612, 0.782, 0.902, 1],
                green: [0.002, 0.088, 0.182, 0.328, 0.462, 0.614, 0.772, 0.896, 1],
                blue: [0.048, 0.128, 0.216, 0.352, 0.484, 0.626, 0.788, 0.904, 0.988],
                luma: [0, 0.142, 0.26, 0.408, 0.556, 0.7, 0.836, 0.924, 1]
            ),
            saturation: -9, vibrance: -21,
            hues: [-15, 1, -23, -15, -14, -8, -17, -39],
            saturations: [-7, -10, 9, 8, 4, 6, 1, -7],
            luminances: [-4, -4, -8, -8, 0, 10, 13, 7],
            wheels: .init(shadows: .init(0.172, 0.212, -71), midtones: .init(0.084, 0.082, 10), highlights: .init(-0.022, 0.012, 7),
                          blending: 56, balance: 2)
        )),
        preset(8, "Pro Neg. Std", CameraLook(
            light: .init(exposure: -0.02, contrast: -12, highlights: 7, shadows: 12, whites: 7, blacks: 13),
            curves: .init(
                main: [0.036, 0.108, 0.206, 0.33, 0.466, 0.608, 0.76, 0.87, 1],
                red: [0, 0.08, 0.156, 0.312, 0.46, 0.612, 0.778, 0.892, 1],
                green: [0.07, 0.136, 0.2, 0.342, 0.482, 0.628, 0.78, 0.886, 1],
                blue: [0.146, 0.194, 0.252, 0.384, 0.514, 0.648, 0.794, 0.892, 0.992],
                luma: [0, 0.052, 0.18, 0.36, 0.526, 0.682, 0.83, 0.92, 1]
            ),
            saturation: -7, vibrance: -22,
            hues: [-18, 2, -15, -15, -13, -16, -19, -39],
            saturations: [-10, -17, 4, 8, 6, 6, -1, -8],
            luminances: [-6, -6, -9, -7, 1, 11, 15, 9],
            wheels: .init(shadows: .init(0.24, 0.178, -45), midtones: .init(0.142, 0.106, 10), highlights: .init(-0.01, -0.002, 2),
                          blending: 64, balance: -31)
        )),
        preset(9, "Eterna", CameraLook(
            light: .init(exposure: 0, contrast: -22, highlights: 10, shadows: -13, whites: 2, blacks: 12),
            curves: .init(
                main: [0.026, 0.122, 0.216, 0.358, 0.482, 0.618, 0.762, 0.868, 1],
                red: [0, 0.088, 0.186, 0.33, 0.5, 0.652, 0.8, 0.9, 1],
                green: [0.096, 0.15, 0.222, 0.336, 0.478, 0.62, 0.754, 0.848, 0.944],
                blue: [0.132, 0.182, 0.258, 0.38, 0.53, 0.672, 0.812, 0.902, 1],
                luma: [0, 0.064, 0.202, 0.354, 0.484, 0.632, 0.802, 0.91, 0.992]
            ),
            saturation: -17, vibrance: -21,
            hues: [-8, -11, -18, -9, -17, -21, -32, -18],
            saturations: [1, -9, 11, 14, 12, 2, 7, -4],
            luminances: [-5, -10, -10, -5, 7, 12, 7, 6],
            wheels: .init(shadows: .init(0.24, 0.1, -44), midtones: .init(0.056, 0.186, 34), highlights: .init(-0.174, 0.142, 8),
                          blending: 63, balance: -38)
        )),
        preset(10, "Eterna Bleach Bypass", CameraLook(
            light: .init(exposure: -0.05, contrast: -8, highlights: 9, shadows: -21, whites: 9, blacks: 11),
            curves: .init(
                main: [0.082, 0.136, 0.21, 0.342, 0.512, 0.668, 0.8, 0.892, 1],
                red: [0.008, 0.118, 0.222, 0.402, 0.542, 0.68, 0.834, 0.922, 1],
                green: [0, 0.126, 0.224, 0.374, 0.494, 0.622, 0.776, 0.864, 0.944],
                blue: [0.058, 0.162, 0.26, 0.414, 0.536, 0.662, 0.804, 0.88, 0.944],
                luma: [0, 0.046, 0.2, 0.334, 0.45, 0.598, 0.792, 0.91, 1]
            ),
            saturation: -45, vibrance: -26,
            hues: [-11, -12, -24, 2, -5, -20, -5, -9],
            saturations: [13, 0, 14, 8, 0, -10, -9, -6],
            luminances: [-12, -19, -23, -4, 16, 28, 29, 14],
            wheels: .init(shadows: .init(0.062, 0.062, -83), midtones: .init(-0.12, 0.064, 62), highlights: .init(-0.096, 0.008, 18),
                          blending: 40, balance: -70)
        )),
        preset(11, "Reala Ace", CameraLook(
            light: .init(exposure: 0.05, contrast: -2, highlights: 1, shadows: -5, whites: -11, blacks: -8),
            curves: .init(
                main: [0.01, 0.102, 0.188, 0.326, 0.468, 0.616, 0.766, 0.872, 1],
                red: [0.008, 0.074, 0.182, 0.34, 0.492, 0.64, 0.798, 0.904, 1],
                green: [0.02, 0.084, 0.182, 0.332, 0.474, 0.612, 0.758, 0.864, 0.96],
                blue: [0.032, 0.094, 0.194, 0.346, 0.494, 0.642, 0.8, 0.906, 1],
                luma: [0, 0.144, 0.256, 0.404, 0.56, 0.72, 0.854, 0.924, 0.992]
            ),
            saturation: -9, vibrance: -15,
            hues: [-15, -7, -18, -14, -16, -12, -29, -35],
            saturations: [-4, -5, 9, 11, 1, 5, 14, -9],
            luminances: [-4, -7, -12, -10, -5, 1, 0, 4],
            wheels: .init(shadows: .init(0.096, 0.054, -24), midtones: .init(0.026, 0.062, -20), highlights: .init(-0.09, 0.16, 12),
                          blending: 49, balance: 24)
        )),
        preset(12, "Acros", CameraLook(
            light: .init(exposure: -0.1, contrast: -16, highlights: -4, shadows: 7, whites: -7, blacks: 3),
            curves: .init(
                main: [0, 0.144, 0.258, 0.394, 0.5, 0.608, 0.752, 0.898, 1],
                red: [0.03, 0.088, 0.18, 0.296, 0.426, 0.584, 0.758, 0.896, 1],
                green: [0.042, 0.09, 0.168, 0.272, 0.396, 0.552, 0.762, 0.92, 0.97],
                blue: [0, 0.044, 0.244, 0.478, 0.7, 0.95, 1, 0.924, 1]
            ),
            saturation: -100, vibrance: 0,
            wheels: .init(shadows: .init(0, 0, -69), midtones: .init(0, 0, 100), highlights: .init(0, 0, 17),
                          blending: 30, balance: -75),
            grain: (amount: 22, size: 20)
        )),
        preset(13, "Monochrome", CameraLook(
            light: .init(exposure: -0.13, contrast: -19, highlights: -2, shadows: 6, whites: -5, blacks: 6),
            curves: .init(
                main: [0, 0.16, 0.268, 0.394, 0.5, 0.608, 0.752, 0.906, 1],
                red: [0.024, 0.098, 0.18, 0.3, 0.428, 0.586, 0.764, 0.894, 1],
                green: [0.038, 0.092, 0.164, 0.272, 0.396, 0.552, 0.774, 0.92, 0.954],
                blue: [0, 0.04, 0.232, 0.476, 0.7, 0.95, 1, 0.922, 1]
            ),
            saturation: -100, vibrance: 0,
            wheels: .init(shadows: .init(0, 0, -57), midtones: .init(0, 0, 100), highlights: .init(0, 0, 17),
                          blending: 33, balance: -72)
        )),
        preset(14, "Sepia", CameraLook(
            light: .init(exposure: 0.14, contrast: -14, highlights: -7, shadows: 4, whites: -53, blacks: -17),
            curves: .init(
                main: [0, 0.122, 0.254, 0.408, 0.522, 0.618, 0.752, 0.848, 1],
                red: [0.048, 0.084, 0.152, 0.27, 0.402, 0.572, 0.758, 0.908, 1],
                green: [0.044, 0.08, 0.15, 0.256, 0.382, 0.546, 0.72, 0.93, 1],
                blue: [0, 0.12, 0.28, 0.492, 0.7, 0.95, 1, 0.916, 1]
            ),
            saturation: -100, vibrance: 0,
            wheels: .init(shadows: .init(-0.144, -0.05, -2), midtones: .init(0.534, 0.316, -23), highlights: .init(0.404, 0.238, 100),
                          blending: 47, balance: 91)
        ))
    ]
}
