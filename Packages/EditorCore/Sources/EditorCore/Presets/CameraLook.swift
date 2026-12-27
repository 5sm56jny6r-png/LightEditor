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

    struct Wheels {
        var shadows, midtones, highlights: (x: Double, y: Double)
    }

    var light: Light
    /// The tone curve's height at 0, ¼, ½, ¾ and 1.
    var curve: [Double]
    var saturation: Double
    var vibrance: Double
    /// Per `HueBand`, red to magenta.
    var hues: [Double] = []
    var saturations: [Double] = []
    var luminances: [Double] = []
    var wheels: Wheels?
    /// Film grain, which the calibration doesn't measure.
    var grain: (amount: Double, size: Double)?

    /// The look as a preset stores it, without the controls it leaves alone.
    var params: [ParamKey: ParamValue] {
        var params: [ParamKey: ParamValue] = [:]
        func set(_ key: ParamKey, _ value: Double) {
            if value != 0 { params[key] = .scalar(value) }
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
        params[.toneCurve] = .curve(curve.enumerated().map { CurvePoint(x: Double($0.offset) / Double(curve.count - 1), y: $0.element) })
        if let wheels {
            for (range, point) in [(ToneRange.shadows, wheels.shadows), (.midtones, wheels.midtones), (.highlights, wheels.highlights)]
            where point != (0, 0) {
                params[.gradeWheel(range)] = .point(x: point.x, y: point.y)
            }
        }
        if let grain {
            set(.grainAmount, grain.amount)
            set(.grainSize, grain.size)
        }
        return params
    }
}
