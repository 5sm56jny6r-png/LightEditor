import Foundation

/// Where a parameter is applied. RAW-stage parameters change the cached decode;
/// grade-stage parameters run live on top of it.
public enum PipelineStage: Sendable, Hashable {
    case rawDecode
    case grade
    /// Output settings: border, canvas and watermark, drawn around and on the
    /// cropped, graded photo (see `Finishing`) for the preview, exports and shares.
    /// Not part of the look: stored in the edit's `output` block, never in presets,
    /// and left out of the image saved to Photos (`Recipe.look`).
    case finishing
    /// Changes only how the saved image is encoded, not how it looks.
    case output
}

/// The groups offered in the paste sheet.
public enum PasteGroup: String, CaseIterable, Sendable, Codable, Identifiable {
    case whiteBalance, light, color, grade, filmLUT, effects, detail, crop, masks, retouch, finishing, photosCopy

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .whiteBalance: "White balance"
        case .light: "Light"
        case .color: "Color"
        case .grade: "Color grading"
        case .filmLUT: "Film LUT (.cube)"
        case .effects: "Effects"
        case .detail: "Detail and noise"
        case .crop: "Crop"
        case .masks: "Masks"
        case .retouch: "Retouch"
        case .finishing: "Border and watermark"
        case .photosCopy: "Saved image size"
        }
    }

    public var subtitle: String? {
        switch self {
        case .detail: "Re-decodes, slower"
        case .crop: "Per photo"
        case .masks: "AI masks re-detect on each photo"
        case .retouch: "Per photo"
        case .finishing: "For exports and shares"
        case .photosCopy: "Resolution and quality of the image saved to Photos"
        default: nil
        }
    }

    /// Whether presets can carry this group. Border and watermark are output
    /// settings, not part of the look, so they spread by copy and paste only.
    public var belongsInPresets: Bool { self != .finishing }

    /// Whether "Save preset" includes the group. Crop and Detail fit one photo or
    /// one camera, and the saved image's size isn't a look.
    public var isSavedInNewPresets: Bool { belongsInPresets && ![.crop, .detail, .photosCopy].contains(self) }

    /// Whether the group is ticked by default in the paste sheet. Everything but
    /// Crop and Retouch, which are specific to one photo, and the border, watermark
    /// and saved image's size, which aren't part of the look.
    public var isOnByDefault: Bool { ![.crop, .retouch, .finishing, .photosCopy].contains(self) }

    public static var defaultSelection: Set<PasteGroup> {
        Set(allCases.filter(\.isOnByDefault))
    }

    public var keys: [ParamKey] { ParamCatalog.all.filter { $0.group == self }.map(\.key) }
}

/// Static description of one parameter: its range, default, tool and where it
/// applies. Its paste group comes from its tool (see `EditTool`).
public struct ParamSpec: Sendable, Identifiable {
    public enum Kind: Sendable {
        case scalar(range: ClosedRange<Double>, defaultValue: Double?)
        case point
        case curve
        case lut
        case crop
        case mask
        case retouch
        case color
        case aspect
        case watermark
        case quad
    }

    public let key: ParamKey
    public let label: String
    public let kind: Kind
    public let tool: EditTool
    public let stage: PipelineStage

    public init(key: ParamKey, label: String, kind: Kind, tool: EditTool, stage: PipelineStage) {
        self.key = key
        self.label = label
        self.kind = kind
        self.tool = tool
        self.stage = stage
    }

    public var id: ParamKey { key }
    public var group: PasteGroup { tool.group }

    public var range: ClosedRange<Double>? {
        if case .scalar(let range, _) = kind { return range }
        return nil
    }

    /// The fixed default for scalars. `nil` means the default depends on the photo,
    /// like as-shot white balance; see `PhotoDefaults`.
    public var fixedDefault: Double? {
        if case .scalar(_, let value) = kind { return value }
        return nil
    }

    public func clamp(_ value: Double) -> Double {
        guard value.isFinite else {
            if let fixedDefault { return fixedDefault }
            return range.map { min(max(0, $0.lowerBound), $0.upperBound) } ?? 0
        }
        guard let range else { return value }
        return min(max(value, range.lowerBound), range.upperBound)
    }
}

/// Every parameter the editor knows about, each filed under its tool.
public enum ParamCatalog {
    private static func scalar(
        _ key: ParamKey, _ label: String, _ tool: EditTool,
        range: ClosedRange<Double> = -100...100, defaultValue: Double? = 0, stage: PipelineStage = .grade
    ) -> ParamSpec {
        ParamSpec(key: key, label: label, kind: .scalar(range: range, defaultValue: defaultValue), tool: tool, stage: stage)
    }

    private static func spec(_ key: ParamKey, _ label: String, _ kind: ParamSpec.Kind, _ tool: EditTool, stage: PipelineStage = .grade) -> ParamSpec {
        ParamSpec(key: key, label: label, kind: kind, tool: tool, stage: stage)
    }

    public static let all: [ParamSpec] = {
        var specs: [ParamSpec] = [
            scalar(.temperature, "Temperature", .whiteBalance, range: 2000...50000, defaultValue: nil),
            scalar(.tint, "Tint", .whiteBalance, range: -150...150, defaultValue: nil),

            scalar(.exposure, "Exposure", .exposure, range: -5...5),
            scalar(.contrast, "Contrast", .contrast),
            scalar(.highlights, "Highlights", .highlights),
            scalar(.shadows, "Shadows", .shadows),
            scalar(.whites, "Whites", .whites),
            scalar(.blacks, "Blacks", .blacks),
            spec(.toneCurve, "Tone curve", .curve, .toneCurve),
            spec(.toneCurve(.red), "Red curve", .curve, .toneCurve),
            spec(.toneCurve(.green), "Green curve", .curve, .toneCurve),
            spec(.toneCurve(.blue), "Blue curve", .curve, .toneCurve),
            spec(.toneCurve(.luma), "Luma curve", .curve, .toneCurve),
            scalar(.clarity, "Clarity", .clarity),
            scalar(.texture, "Texture", .texture),
            scalar(.dehaze, "Dehaze", .dehaze),

            scalar(.vibrance, "Vibrance", .vibrance),
            scalar(.saturation, "Saturation", .saturation),
        ]
        for band in HueBand.allCases {
            for component in HSLComponent.allCases {
                specs.append(scalar(.hsl(band, component), "\(band.displayName) \(component.rawValue)", .colorMixer))
            }
        }
        for range in ToneRange.allCases {
            specs.append(spec(.gradeWheel(range), range.displayName, .point, .colorGrading))
            specs.append(scalar(.gradeLuminance(range), "\(range.displayName) luminance", .colorGrading))
        }
        specs += [
            scalar(.gradeBlending, "Blending", .colorGrading, range: 0...100, defaultValue: 50),
            scalar(.gradeBalance, "Balance", .colorGrading),

            spec(.lut, "Film LUT", .lut, .filmLUT),

            scalar(.bloomAmount, "Bloom", .bloom, range: 0...100),
            scalar(.bloomSize, "Bloom size", .bloom, range: 0...100, defaultValue: 50),
            scalar(.bloomThreshold, "Bloom threshold", .bloom, range: 0...100, defaultValue: 75),
            scalar(.halationAmount, "Halation", .halation, range: 0...100),
            scalar(.halationSize, "Halation size", .halation, range: 0...100, defaultValue: 50),
            scalar(.softness, "Softness", .softness, range: 0...100),
            scalar(.vignetteAmount, "Vignette", .vignette),
            scalar(.vignetteMidpoint, "Midpoint", .vignette, range: 0...100, defaultValue: 50),
            scalar(.grainAmount, "Grain", .grain, range: 0...100),
            scalar(.grainSize, "Grain size", .grain, range: 0...100, defaultValue: 25),
            scalar(.grainRoughness, "Grain roughness", .grain, range: 0...100),
            scalar(.grainColor, "Grain color", .grain, range: 0...100),

            // Detail defaults come from the RAW decoder for each camera.
            scalar(.noiseReduction, "Noise reduction", .noiseReduction, range: 0...100, defaultValue: nil, stage: .rawDecode),
            scalar(.colorNoise, "Color noise", .noiseReduction, range: 0...100, defaultValue: nil, stage: .rawDecode),
            scalar(.sharpness, "Sharpness", .sharpening, range: 0...100, defaultValue: nil, stage: .rawDecode),
            scalar(.detail, "Detail", .sharpening, range: 0...100, defaultValue: nil, stage: .rawDecode),
            scalar(.lensCorrection, "Lens corrections", .lensCorrections, range: 0...1, defaultValue: 1, stage: .rawDecode),
            scalar(.moire, "Moiré reduction", .moire, range: 0...100, defaultValue: 0, stage: .rawDecode),
            scalar(.lensDistortion, "Distortion", .lensCorrections),
            scalar(.lensFringeRed, "Red/cyan fringe", .lensCorrections),
            scalar(.lensFringeBlue, "Blue/yellow fringe", .lensCorrections),
            scalar(.lensVignette, "Lens vignetting", .lensCorrections),
            scalar(.lensVignetteMidpoint, "Lens vignetting midpoint", .lensCorrections, range: 0...100, defaultValue: 50),

            spec(.crop, "Crop", .crop, .cropAndStraighten),
            spec(.perspectiveCorners, "Corners", .quad, .perspective),
            scalar(.perspectiveVertical, "Vertical", .perspective),
            scalar(.perspectiveHorizontal, "Horizontal", .perspective),
            scalar(.perspectiveStretchHorizontal, "Horizontal stretch", .perspective),
            scalar(.perspectiveStretchVertical, "Vertical stretch", .perspective),
            scalar(.borderWidth, "Border", .border, range: 0...25, stage: .finishing),
            scalar(.borderBottom, "Extra bottom", .border, range: 0...50, stage: .finishing),
            spec(.borderColor, "Border color", .color, .border, stage: .finishing),
            spec(.borderCanvas, "Canvas", .aspect, .border, stage: .finishing),
            spec(.watermark, "Watermark", .watermark, .watermark, stage: .finishing),
            scalar(.watermarkSize, "Watermark size", .watermark, range: 1...40, defaultValue: 4, stage: .finishing),
            scalar(.watermarkOpacity, "Watermark opacity", .watermark, range: 5...100, defaultValue: 80, stage: .finishing),
            scalar(.watermarkMargin, "Watermark margin", .watermark, range: 0...20, defaultValue: 4, stage: .finishing),

            // Absent means this device's default from Settings (`PhotosCopy.deviceDefault`).
            scalar(.photosMaxMegapixels, "Maximum size", .savedImageSize, range: 0...1000, defaultValue: nil, stage: .output),
            scalar(.photosQuality, "Quality", .savedImageSize, range: PhotosCopy.qualityRange, defaultValue: nil, stage: .output),
        ]
        return specs
    }()

    private static let byKey: [ParamKey: ParamSpec] = Dictionary(uniqueKeysWithValues: all.map { ($0.key, $0) })

    /// The spec for a key. Mask layers (`mask.<id>`) and retouch spots (`retouch.<id>`)
    /// share one dynamic spec each.
    public static func spec(for key: ParamKey) -> ParamSpec? {
        if let spec = byKey[key] { return spec }
        if key.isMask { return ParamSpec(key: key, label: "Mask", kind: .mask, tool: .masks, stage: .grade) }
        if key.isRetouch { return ParamSpec(key: key, label: "Retouch", kind: .retouch, tool: .retouch, stage: .grade) }
        return nil
    }

    public static let rawStageKeys: [ParamKey] = all.filter { $0.stage == .rawDecode }.map(\.key)
}

/// Defaults that depend on the photo: as-shot white balance and the decoder's
/// per-camera detail settings. Values are in recipe units.
public struct PhotoDefaults: Codable, Sendable, Hashable {
    public var values: [ParamKey: Double]

    public init(values: [ParamKey: Double] = [:]) { self.values = values }

    /// Defaults for a photo we know nothing about, e.g. a JPEG.
    public static let generic = PhotoDefaults(values: [
        .temperature: 6500, .tint: 0,
        .noiseReduction: 0, .colorNoise: 0, .sharpness: 0, .detail: 0,
    ])

    /// The default for a scalar key, fixed or photo-dependent.
    public func value(for key: ParamKey) -> Double {
        if let fixed = ParamCatalog.spec(for: key)?.fixedDefault { return fixed }
        return values[key] ?? PhotoDefaults.genericValue(key)
    }

    private static func genericValue(_ key: ParamKey) -> Double {
        generic.values[key] ?? 0
    }
}
