import Foundation

/// A match is an existing portion that brings the log closer to the protein goal.
/// Never scale a saved portion or infer nutrition from a name.
struct ProteinGap {
    struct Suggestion: Identifiable {
        let item: QuickAddItem
        let totals: NutrientTotal
        var id: String { item.key }

        var portion: String {
            if item.items.contains(where: \.totalsOnly) { return "1 logged portion" }
            let grams = item.items.reduce(0) { $0 + $1.grams }
            return "\(formatAmount(grams)) g"
        }
    }

    let proteinG: Double
    let kcal: Double
    let suggestions: [Suggestion]

    init?(day: DayLog, library: [QuickAddItem], slot: MealSlot) {
        guard !day.date.isEmpty, !day.meals.isEmpty, day.loggingStatus != .complete,
              day.loggingStatus != .partial, let goal = day.targets, Self.hasValues(goal),
              day.totals.kcal > 0, day.totals.proteinG >= 0,
              day.meals.allSatisfy({ meal in
                  meal.date == day.date && meal.items.allSatisfy { Self.hasValues($0.nutrients) }
              }) else { return nil }

        let remaining = round1(goal.proteinG - day.totals.proteinG)
        let budget = round1(goal.kcal - day.totals.kcal)
        guard remaining.isFinite, remaining > 0, budget.isFinite, budget > 0 else { return nil }

        let matches = library.compactMap { item -> Suggestion? in
            guard !item.hidden, !item.items.isEmpty, item.items.allSatisfy({
                ($0.totalsOnly || ($0.grams.isFinite && $0.grams > 0)) && Self.hasValues($0.nutrients)
            }) else { return nil }
            // The ingredients are the actual Quick add payload, even if the cached summary differs.
            let totals = NutrientTotal.summing(item.items.map(\.nutrients))
            guard totals.kcal > 0, totals.kcal <= budget,
                  abs(totals.proteinG - remaining) < remaining else { return nil }
            return Suggestion(item: item, totals: totals)
        }.sorted { lhs, rhs in
            let l = abs(lhs.totals.proteinG - remaining)
            let r = abs(rhs.totals.proteinG - remaining)
            if l != r { return l < r }
            if lhs.item.pinned != rhs.item.pinned { return lhs.item.pinned }
            if (lhs.item.preferredSlot == slot) != (rhs.item.preferredSlot == slot) {
                return lhs.item.preferredSlot == slot
            }
            if lhs.totals.kcal != rhs.totals.kcal { return lhs.totals.kcal < rhs.totals.kcal }
            if lhs.item.count != rhs.item.count { return lhs.item.count > rhs.item.count }
            return lhs.id < rhs.id
        }

        // The same portion may be present as both a saved favorite and a recent food.
        var seen = Set(day.meals.filter { $0.slot == slot }.map { QuickAdd.fingerprint($0.items) })
        var choices: [Suggestion] = []
        for match in matches where seen.insert(QuickAdd.fingerprint(match.item.items)).inserted {
            choices.append(match)
            if choices.count == 3 { break }
        }
        guard !choices.isEmpty else { return nil }
        proteinG = remaining
        kcal = budget
        suggestions = choices
    }

    private static func hasValues(_ nutrients: Nutrients) -> Bool {
        nutrients.kcal.isFinite && nutrients.kcal >= 0 &&
            nutrients.proteinG.isFinite && nutrients.proteinG >= 0 &&
            nutrients.missingFields.isDisjoint(with: ["kcal", "protein_g"])
    }
}
