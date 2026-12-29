import Foundation
import Testing
@testable import EditorCore

/// The edit taxonomy (`PasteGroup` → `EditTool` → `ParamSpec`) that copy, paste,
/// presets and the paste sheet read. These fail when a new parameter or tool isn't
/// filed where the paste sheet can find it.
@Suite struct EditToolTests {
    @Test func everyGroupHasTools() {
        for group in PasteGroup.allCases {
            #expect(!group.tools.isEmpty, "\(group) has no tools, so the paste sheet can't offer it")
        }
    }

    @Test func everyToolHasParameters() {
        for tool in EditTool.allCases where tool != .masks && tool != .retouch {
            #expect(!tool.keys.isEmpty, "\(tool) owns no parameters")
        }
        // Masks and retouch spots are keyed per layer and per spot.
        #expect(EditTool.masks.owns(ParamKey("mask.\(UUID().uuidString)")))
        #expect(EditTool.retouch.owns(ParamKey("retouch.\(UUID().uuidString)")))
    }

    @Test func everyParameterHasOneToolInItsGroup() {
        let keys = ParamCatalog.all.map(\.key)
        #expect(Set(keys).count == keys.count, "a key is in the catalog twice")
        for spec in ParamCatalog.all {
            #expect(spec.tool.group == spec.group)
            #expect(EditTool.allCases.filter { $0.owns(spec.key) } == [spec.tool])
        }
    }

    @Test func namesAreUniqueWithinGroups() {
        for group in PasteGroup.allCases {
            let names = group.tools.map(\.displayName)
            #expect(Set(names).count == names.count, "\(group) has two tools with one name")
        }
    }

    @Test func effectsHasBloomAndHalation() {
        #expect(PasteGroup.effects.tools == [.bloom, .halation, .softness, .vignette, .grain])
        #expect(Set(EditTool.bloom.keys) == [.bloomAmount, .bloomSize, .bloomThreshold])
        #expect(Set(EditTool.halation.keys) == [.halationAmount, .halationSize])
    }

    @Test func toolsOfGroups() {
        #expect(EditTool.tools(in: [.color]) == [.vibrance, .saturation, .colorMixer])
        #expect(EditTool.tools(in: Set(PasteGroup.allCases)) == Set(EditTool.allCases))
    }

    @Test func editSummaryNamesGroupsAndTools() {
        var recipe = Recipe()
        #expect(recipe.editSummary.isEmpty)
        recipe.setScalar(.exposure, 0.5, at: testClock.now())
        recipe.set(.toneCurve(.red), .curve([CurvePoint(x: 0, y: 0.1), CurvePoint(x: 1, y: 1)]), at: testClock.now())
        recipe.setScalar(.bloomAmount, 30, at: testClock.now())
        recipe.setScalar(.temperature, 5000, at: testClock.now())
        recipe.set(.lut, .lut(LUTRef(hash: "abc", name: "Film"), amount: 1), at: testClock.now())
        #expect(recipe.editedTools == [.whiteBalance, .exposure, .toneCurve, .filmLUT, .bloom])
        #expect(recipe.editSummary == "White balance, Light (Exposure, Tone curve), Film LUT (.cube), Effects (Bloom)")
    }

    // MARK: Pasting single tools

    private func clip() -> RecipeClip {
        var recipe = Recipe()
        recipe.setScalar(.bloomAmount, 40, at: testClock.now())
        recipe.setScalar(.halationAmount, 25, at: testClock.now())
        recipe.setScalar(.grainAmount, 30, at: testClock.now())
        recipe.setScalar(.exposure, 0.7, at: testClock.now())
        recipe.setScalar(.borderWidth, 5, at: testClock.now())
        return RecipeClip(recipe: recipe, sourceName: "DSC0001", sourceDefaults: .generic)
    }

    @Test func pastingLeavesOutUntickedTools() {
        var target = Recipe()
        target.setScalar(.grainAmount, 10, at: testClock.now())
        target.setScalar(.contrast, 20, at: testClock.now())
        let tools = EditTool.tools(in: [.effects]).subtracting([.grain])
        let result = target.pasting(clip(), tools: tools, mode: .set, targetDefaults: .generic, stamp: testClock.now())
        #expect(result.scalar(.bloomAmount) == 40)
        #expect(result.scalar(.halationAmount) == 25)
        #expect(result.scalar(.grainAmount) == 10, "Grain wasn't ticked, so the target keeps its own")
        #expect(result.scalar(.exposure) == nil, "Light wasn't ticked")
        #expect(result.scalar(.contrast) == 20)
    }

    @Test func setModeResetsTickedToolsTheSourceLeftAlone() {
        var target = Recipe()
        target.setScalar(.softness, 50, at: testClock.now())
        let result = target.pasting(clip(), tools: [.softness], mode: .set, targetDefaults: .generic, stamp: testClock.now())
        #expect(result.scalar(.softness) == nil)
    }

    @Test func pastingGroupsIsPastingTheirTools() {
        let target = Recipe()
        let stamp = testClock.now()
        let groups: Set<PasteGroup> = [.light, .effects, .finishing]
        let byGroup = target.pasting(clip(), groups: groups, mode: .set, targetDefaults: .generic, stamp: stamp)
        let byTool = target.pasting(clip(), tools: EditTool.tools(in: groups), mode: .set, targetDefaults: .generic, stamp: stamp)
        #expect(byGroup == byTool)
        #expect(byGroup.scalar(.borderWidth) == 5, "Border and watermark paste like any group")
    }

    // MARK: Remote pastes

    @Test func wholeGroupsPasteWithoutTools() {
        let whole = BulkChange.pasting(clip(), tools: EditTool.tools(in: [.light, .effects]), mode: .set)
        guard case .paste(_, let groups, _, let tools) = whole else { Issue.record("not a paste"); return }
        #expect(groups == [.light, .effects])
        #expect(tools == nil, "older phones read whole groups")

        let some = BulkChange.pasting(clip(), tools: [.bloom, .exposure], mode: .adjust)
        guard case .paste(_, let groups, let mode, let tools) = some else { Issue.record("not a paste"); return }
        #expect(groups == [.light, .effects])
        #expect(mode == .adjust)
        #expect(tools == [.bloom, .exposure])
    }

    @Test func pasteChangeRoundTripsAndReadsTheOldShape() throws {
        let some = BulkChange.pasting(clip(), tools: [.bloom], mode: .set)
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        let decoded = try PropertyListDecoder().decode(BulkChange.self, from: encoder.encode(some))
        guard case .paste(_, _, _, let tools) = decoded else { Issue.record("not a paste"); return }
        #expect(tools == [.bloom])

        // As versions before tools were sent it: no `tools` key.
        let old = BulkChange.paste(clip(), groups: [.effects], mode: .set)
        var plist = try #require(PropertyListSerialization.propertyList(from: encoder.encode(old), format: nil) as? [String: Any])
        var payload = try #require(plist["paste"] as? [String: Any])
        payload.removeValue(forKey: "tools")
        plist["paste"] = payload
        let oldData = try PropertyListSerialization.data(fromPropertyList: plist, format: .binary, options: 0)
        let read = try PropertyListDecoder().decode(BulkChange.self, from: oldData)
        guard case .paste(_, let groups, _, let readTools) = read else { Issue.record("not a paste"); return }
        #expect(groups == [.effects])
        #expect(readTools == nil)
    }
}
