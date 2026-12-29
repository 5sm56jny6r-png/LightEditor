import Foundation

/// One tool in the editor: the parameters that are shown, copied and pasted
/// together, such as Bloom (amount, size and threshold).
///
/// The edit taxonomy is a tree with three levels, and this is the middle one:
///
/// - `PasteGroup`: a section of the editor (Light, Effects, Crop…). The paste sheet's
///   rows, presets' contents and the panels' Reset buttons work on groups.
/// - `EditTool`: a tool within a group. The paste sheet lists a group's tools, so a
///   paste can leave one out ("everything but Grain").
/// - `ParamSpec`: one stored parameter. Each names its tool, and its group comes
///   from that.
///
/// A new parameter goes into `ParamCatalog` with its tool; a new tool is a case here
/// with its group. Copy, paste, presets, resets and the paste sheet all read the
/// tree, so nothing else needs listing it (`EditToolTests` checks that every
/// parameter, tool and group is reachable).
///
/// Raw values are stable identifiers (they travel to the phone in a remote paste):
/// never rename one.
public enum EditTool: String, CaseIterable, Sendable, Codable, Identifiable {
    case whiteBalance
    case exposure, contrast, highlights, shadows, whites, blacks, toneCurve, clarity, texture, dehaze
    case vibrance, saturation, colorMixer
    case colorGrading
    case filmLUT
    case bloom, halation, softness, vignette, grain
    case noiseReduction, sharpening, moire, lensCorrections
    case cropAndStraighten, perspective
    case masks
    case retouch
    case border, watermark
    case savedImageSize

    public var id: String { rawValue }

    /// The group the tool belongs to.
    public var group: PasteGroup {
        switch self {
        case .whiteBalance: .whiteBalance
        case .exposure, .contrast, .highlights, .shadows, .whites, .blacks, .toneCurve, .clarity, .texture, .dehaze: .light
        case .vibrance, .saturation, .colorMixer: .color
        case .colorGrading: .grade
        case .filmLUT: .filmLUT
        case .bloom, .halation, .softness, .vignette, .grain: .effects
        case .noiseReduction, .sharpening, .moire, .lensCorrections: .detail
        case .cropAndStraighten, .perspective: .crop
        case .masks: .masks
        case .retouch: .retouch
        case .border, .watermark: .finishing
        case .savedImageSize: .photosCopy
        }
    }

    public var displayName: String {
        switch self {
        case .whiteBalance: "White balance"
        case .exposure: "Exposure"
        case .contrast: "Contrast"
        case .highlights: "Highlights"
        case .shadows: "Shadows"
        case .whites: "Whites"
        case .blacks: "Blacks"
        case .toneCurve: "Tone curve"
        case .clarity: "Clarity"
        case .texture: "Texture"
        case .dehaze: "Dehaze"
        case .vibrance: "Vibrance"
        case .saturation: "Saturation"
        case .colorMixer: "HSL mixer"
        case .colorGrading: "Color grading"
        case .filmLUT: "Film LUT"
        case .bloom: "Bloom"
        case .halation: "Halation"
        case .softness: "Softness"
        case .vignette: "Vignette"
        case .grain: "Grain"
        case .noiseReduction: "Noise reduction"
        case .sharpening: "Sharpening"
        case .moire: "Moiré reduction"
        case .lensCorrections: "Lens corrections"
        case .cropAndStraighten: "Crop and straighten"
        case .perspective: "Perspective"
        case .masks: "Masks"
        case .retouch: "Retouch"
        case .border: "Border"
        case .watermark: "Watermark"
        case .savedImageSize: "Saved image size"
        }
    }

    /// The stored parameters this tool owns. Masks and retouch spots are stored one
    /// key per layer or spot (`mask.<id>`, `retouch.<id>`), so theirs are found in a
    /// recipe with `owns(_:)` instead.
    public var keys: [ParamKey] { ParamCatalog.all.filter { $0.tool == self }.map(\.key) }

    /// Whether `key` belongs to this tool, including mask layers and retouch spots.
    public func owns(_ key: ParamKey) -> Bool { ParamCatalog.spec(for: key)?.tool == self }

    /// The tools of `groups`, in catalog order.
    public static func tools(in groups: Set<PasteGroup>) -> Set<EditTool> {
        Set(allCases.filter { groups.contains($0.group) })
    }
}

extension PasteGroup {
    /// The group's tools, in the order the editor shows them.
    public var tools: [EditTool] { EditTool.allCases.filter { $0.group == self } }
}

extension Recipe {
    /// The tools this edit changes from their defaults, in catalog order.
    public var editedTools: [EditTool] {
        let tools = Set(params.keys.compactMap { ParamCatalog.spec(for: $0)?.tool })
        return EditTool.allCases.filter(tools.contains)
    }

    /// Whether any of the tool's parameters differ from the default.
    public func edits(_ tool: EditTool) -> Bool {
        params.keys.contains { ParamCatalog.spec(for: $0)?.tool == tool }
    }

    /// A short list of what this edit changes, by group then tool, for the Copy
    /// button's explanation: "Light (Exposure, Tone curve), Effects (Bloom)".
    public var editSummary: String {
        let edited = editedTools
        guard !edited.isEmpty else { return "" }
        return PasteGroup.allCases.compactMap { group -> String? in
            let tools = edited.filter { $0.group == group }
            guard !tools.isEmpty else { return nil }
            // A group with one tool of the same name says it once.
            if group.tools.count == 1 { return group.displayName }
            return "\(group.displayName) (\(tools.map(\.displayName).joined(separator: ", ")))"
        }
        .joined(separator: ", ")
    }
}
