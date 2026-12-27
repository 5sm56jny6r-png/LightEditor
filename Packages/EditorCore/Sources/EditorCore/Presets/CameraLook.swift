import Foundation

/// A built-in camera look's slider values, laid out as a table.
///
/// The numbers come from `scripts/looks/calibrate.py`, which fits these controls to the
/// camera's own rendering of many photos and a color chart; see docs/LOOK-CALIBRATION.md.
/// Rerun it rather than editing them by hand.
struct CameraLook {
    struct Light {
        var exposure, contrast, highlights, shadows, whites, blacks: Double
    }

    struct Wheel {
        var x, y, luminance: Double

        init(_ x: Double, _ y: Double, _ luminance: Double) { (self.x, self.y, self.luminance) = (x, y, luminance) }
    }

    /// The tone curves' heights at `curveSteps`; empty for a straight line.
    struct Curves {
        var main: [Double]
        /// In a black-and-white look, these set how light each color becomes.
        var red, green, blue: [Double]
        var luma: [Double] = []
    }

    struct Wheels {
        var shadows, midtones, highlights: Wheel
        var blending, balance: Double
    }

    static let curveSteps = [0, 0.1, 0.2, 0.35, 0.5, 0.65, 0.8, 0.9, 1]

    var light: Light
    var curves: Curves
    var saturation: Double
    var vibrance: Double
    /// Per `HueBand`, red to magenta.
    var hues: [Double] = []
    var saturations: [Double] = []
    var luminances: [Double] = []
    var wheels: Wheels
    /// Film grain, which the calibration doesn't measure.
    var grain: (amount: Double, size: Double)?

    /// The look as a preset stores it, without the controls it leaves alone.
    var params: [ParamKey: ParamValue] {
        var params: [ParamKey: ParamValue] = [:]
        func set(_ key: ParamKey, _ value: Double, neutral: Double = 0) {
            if value != neutral { params[key] = .scalar(value) }
        }
        set(.exposure, light.exposure)
        set(.contrast, light.contrast)
        set(.highlights, light.highlights)
        set(.shadows, light.shadows)
        set(.whites, light.whites)
        set(.blacks, light.blacks)
        set(.saturation, saturation)
        set(.vibrance, vibrance)
        for (component, values) in [(HSLComponent.hue, hues), (.saturation, saturations), (.luminance, luminances)] {
            for (band, value) in zip(HueBand.allCases, values) { set(.hsl(band, component), value) }
        }
        for (channel, heights) in [(ToneCurveChannel.rgb, curves.main), (.red, curves.red), (.green, curves.green), (.blue, curves.blue), (.luma, curves.luma)]
        where !heights.isEmpty {
            params[.toneCurve(channel)] = .curve(zip(Self.curveSteps, heights).map { CurvePoint(x: $0, y: $1) })
        }
        for (range, wheel) in [(ToneRange.shadows, wheels.shadows), (.midtones, wheels.midtones), (.highlights, wheels.highlights)] {
            if (wheel.x, wheel.y) != (0, 0) { params[.gradeWheel(range)] = .point(x: wheel.x, y: wheel.y) }
            set(.gradeLuminance(range), wheel.luminance)
        }
        set(.gradeBlending, wheels.blending, neutral: 50)
        set(.gradeBalance, wheels.balance)
        if let grain {
            set(.grainAmount, grain.amount)
            set(.grainSize, grain.size)
        }
        return params
    }
}
