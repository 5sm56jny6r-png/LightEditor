import Foundation

/// The undo steps behind a draft, kept with it on disk (`RecipeDrafts`), so after a
/// crash the photo can come back with some recent steps left out: the last thing done
/// may be what made the app quit, and restoring it would only crash again.
///
/// Stored as the recipe before the first step plus what each step changed, so a long
/// history stays small. Only the most recent `limit` steps are kept; older ones are
/// folded into the base.
public struct DraftHistory: Codable, Sendable, Equatable {
    public struct Step: Codable, Sendable, Equatable {
        public var label: String
        public var date: Date
        /// Parameters the step set, to their new values.
        public var changes: [ParamKey: ParamValue]
        /// Parameters the step reset to their defaults.
        public var resets: [ParamKey]

        public init(label: String, date: Date, changes: [ParamKey: ParamValue], resets: [ParamKey]) {
            self.label = label
            self.date = date
            self.changes = changes
            self.resets = resets
        }

        /// The tools the step touched, for the recovery list ("Effects · Bloom").
        public var tools: [EditTool] {
            let touched = Set((Array(changes.keys) + resets).compactMap { ParamCatalog.spec(for: $0)?.tool })
            return EditTool.allCases.filter(touched.contains)
        }
    }

    /// How many recent steps are kept.
    public static let limit = 40

    /// The edit before the first kept step.
    public var base: Recipe
    /// Oldest first.
    public var steps: [Step]

    public init(base: Recipe, steps: [Step]) {
        self.base = base
        self.steps = steps
    }

    /// The history of `recipes` (oldest first, the first being where editing started),
    /// keeping the last `limit` steps. Steps that changed nothing are left out.
    public init(_ recipes: [(label: String, date: Date, recipe: Recipe)], limit: Int = DraftHistory.limit) {
        let first = max(recipes.count - 1 - limit, 0)
        base = recipes.isEmpty ? Recipe() : recipes[first].recipe
        steps = []
        guard recipes.count > first + 1 else { return }
        for index in (first + 1)..<recipes.count {
            let before = recipes[index - 1].recipe.params, after = recipes[index].recipe.params
            var changes: [ParamKey: ParamValue] = [:]
            var resets: [ParamKey] = []
            for key in Set(before.keys).union(after.keys) where before[key] != after[key] {
                if let value = after[key] { changes[key] = value } else { resets.append(key) }
            }
            guard !changes.isEmpty || !resets.isEmpty else { continue }
            steps.append(Step(label: recipes[index].label, date: recipes[index].date, changes: changes, resets: resets.sorted()))
        }
    }

    /// The edit with every step.
    public func recipe(stamp: HLCStamp) -> Recipe { recipe(excluding: [], stamp: stamp) }

    /// The edit with the steps at `excluded` (indexes into `steps`) left out. A later
    /// step that sets the same parameter still sets it: each step applies what it
    /// changed, in order, on top of the base.
    public func recipe(excluding excluded: Set<Int>, stamp: HLCStamp) -> Recipe {
        cumulative(excluding: excluded, stamp: stamp).last?.recipe ?? base
    }

    /// The base, then the recipe after each step that isn't excluded, for an undo history.
    public func cumulative(excluding excluded: Set<Int> = [], stamp: HLCStamp) -> [(label: String, date: Date, recipe: Recipe)] {
        var recipe = base
        var result: [(label: String, date: Date, recipe: Recipe)] = []
        for (index, step) in steps.enumerated() where !excluded.contains(index) {
            for (key, value) in step.changes { recipe.set(key, value, at: stamp) }
            for key in step.resets { recipe.set(key, nil, at: stamp) }
            result.append((step.label, step.date, recipe))
        }
        return [(label: "Opened", date: steps.first?.date ?? Date(), recipe: base)] + result
    }
}

extension Recipe {
    /// This edit with the given tools back at their defaults, for restoring an edit
    /// without the tools that may have made the app quit.
    public func removing(_ tools: Set<EditTool>, stamp: HLCStamp) -> Recipe {
        var result = self
        for key in params.keys where ParamCatalog.spec(for: key).map({ tools.contains($0.tool) }) ?? false {
            result.set(key, nil, at: stamp)
        }
        return result
    }
}
