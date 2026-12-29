import Foundation
import Testing
@testable import EditorCore

/// Undo steps kept with a draft, so crash recovery can leave the last ones out.
@Suite struct DraftHistoryTests {
    /// Open, then Exposure, Bloom, a mask and an Exposure reset: the recipes the
    /// editor's history holds.
    private func recipes() -> [(label: String, date: Date, recipe: Recipe)] {
        var recipe = Recipe()
        recipe.setScalar(.contrast, 10, at: testClock.now())
        var result: [(label: String, date: Date, recipe: Recipe)] = [("Open", Date(timeIntervalSince1970: 0), recipe)]
        func step(_ label: String, _ change: (inout Recipe) -> Void) {
            change(&recipe)
            result.append((label, Date(timeIntervalSince1970: Double(result.count)), recipe))
        }
        step("Exposure") { $0.setScalar(.exposure, 0.8, at: testClock.now()) }
        step("Bloom") { $0.setScalar(.bloomAmount, 60, at: testClock.now()) }
        step("New mask") { $0.setMask(MaskLayer(name: "Sky", order: 1, components: [MaskComponent(shape: .luminance(low: 0.6, high: 1, feather: 0.1))]), at: testClock.now()) }
        step("Reset exposure") { $0.set(.exposure, nil, at: testClock.now()) }
        return result
    }

    @Test func recordsWhatEachStepChanged() {
        let history = DraftHistory(recipes())
        #expect(history.steps.map(\.label) == ["Exposure", "Bloom", "New mask", "Reset exposure"])
        #expect(history.steps[0].changes == [.exposure: .scalar(0.8)])
        #expect(history.steps[3].resets == [.exposure])
        #expect(history.steps[1].tools == [.bloom])
        #expect(history.steps[2].tools == [.masks])
        #expect(history.base.scalar(.contrast) == 10)
    }

    @Test func allStepsGiveTheDraft() {
        let all = recipes()
        let history = DraftHistory(all)
        #expect(history.recipe(stamp: testClock.now()).params == all.last!.recipe.params)
    }

    @Test func leavingOutTheLastStepsUndoesThem() {
        let history = DraftHistory(recipes())
        let withoutMaskAndReset = history.recipe(excluding: [2, 3], stamp: testClock.now())
        #expect(withoutMaskAndReset.masks.isEmpty)
        #expect(withoutMaskAndReset.scalar(.exposure) == 0.8)
        #expect(withoutMaskAndReset.scalar(.bloomAmount) == 60)
        #expect(withoutMaskAndReset.scalar(.contrast) == 10)
    }

    @Test func leavingOutAnEarlierStepKeepsLaterOnes() {
        let history = DraftHistory(recipes())
        // Without Bloom, but with the mask and the reset after it.
        let withoutBloom = history.recipe(excluding: [1], stamp: testClock.now())
        #expect(withoutBloom.scalar(.bloomAmount) == nil)
        #expect(withoutBloom.masks.count == 1)
        #expect(withoutBloom.scalar(.exposure) == nil)
    }

    @Test func cumulativeIsAnUndoHistory() {
        let history = DraftHistory(recipes())
        let steps = history.cumulative(excluding: [1], stamp: testClock.now())
        #expect(steps.map(\.label) == ["Opened", "Exposure", "New mask", "Reset exposure"])
        #expect(steps[0].recipe.params == history.base.params)
    }

    @Test func keepsOnlyTheRecentSteps() {
        let all = recipes()
        let history = DraftHistory(all, limit: 2)
        #expect(history.steps.map(\.label) == ["New mask", "Reset exposure"])
        #expect(history.base.params == all[2].recipe.params, "older steps fold into the base")
        #expect(history.recipe(stamp: testClock.now()).params == all.last!.recipe.params)
    }

    @Test func stepsThatChangedNothingAreLeftOut() {
        var all = recipes()
        all.insert(("Nothing", Date(), all[1].recipe), at: 2)
        #expect(DraftHistory(all).steps.map(\.label) == ["Exposure", "Bloom", "New mask", "Reset exposure"])
    }

    @Test func removingToolsResetsTheirParameters() {
        let recipe = recipes().last!.recipe
        let without = recipe.removing([.masks, .bloom], stamp: testClock.now())
        #expect(without.masks.isEmpty)
        #expect(without.scalar(.bloomAmount) == nil)
        #expect(without.scalar(.contrast) == 10)
    }

    // MARK: On disk

    @Test func draftsKeepTheirHistory() {
        let drafts = RecipeDrafts(directory: FileManager.default.temporaryDirectory.appending(path: UUID().uuidString))
        let all = recipes()
        let history = DraftHistory(all)
        drafts.save(all.last!.recipe, for: "asset", baseline: .none, history: history)
        let loaded = drafts.loadDraft(for: "asset", matching: .none)
        #expect(loaded?.recipe.params == all.last!.recipe.params)
        #expect(loaded?.history == history)
        #expect(drafts.load(for: "asset", matching: .none)?.params == all.last!.recipe.params)
    }

    @Test func draftsWithoutHistoryStillLoad() {
        let drafts = RecipeDrafts(directory: FileManager.default.temporaryDirectory.appending(path: UUID().uuidString))
        let recipe = recipes().last!.recipe
        drafts.save(recipe, for: "asset", baseline: .none)
        let loaded = drafts.loadDraft(for: "asset", matching: .none)
        #expect(loaded?.recipe.params == recipe.params)
        #expect(loaded?.history == nil)
    }

    /// A history that doesn't read back loses only the steps, never the draft.
    @Test func unreadableHistoryKeepsTheDraft() throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        let drafts = RecipeDrafts(directory: directory)
        let all = recipes()
        drafts.save(all.last!.recipe, for: "asset", baseline: .none, history: DraftHistory(all))
        let file = try #require(try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil).first)
        var object = try #require(try JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any])
        object["history"] = ["steps": "garbage"]
        try JSONSerialization.data(withJSONObject: object).write(to: file)
        let loaded = drafts.loadDraft(for: "asset", matching: .none)
        #expect(loaded?.recipe.params == all.last!.recipe.params)
        #expect(loaded?.history == nil)
    }
}
