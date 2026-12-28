import Foundation

extension MealSlot: Codable {}

/// One food or recipe she can log again from Today.
struct QuickAddItem: Identifiable, Hashable, Codable {
    var key: String
    var name: String
    var kcal: Double
    var fiberG: Double?
    var count: Int
    var pinned: Bool
    var hidden: Bool
    var items: [Ingredient]
    /// Chosen for a saved portion, inferred from history for suggestions. Older pins omit it.
    var preferredSlot: MealSlot? = nil

    var id: String { key }
    var isSavedPortion: Bool { key.hasPrefix("portion:") }

    var detail: String {
        let fiber = fiberG.map { "\(formatAmount($0)) g fiber" } ?? "fiber not listed"
        let protein = NutrientTotal.summing(items.map(\.nutrients)).proteinG
        return "\(formatInt(kcal)) kcal · \(formatAmount(protein)) g protein · \(fiber)"
    }

    var libraryDetail: String {
        if isSavedPortion {
            return "\(preferredSlot?.title ?? "Saved portion") · \(detail)"
        }
        let times = count == 1 ? "Logged once" : "Logged \(count) times"
        return "\(times) · \(detail)"
    }

    /// Scale from the original each time so changing the multiplier never compounds rounding.
    func scaledPortion(by multiplier: Double) -> QuickAddItem? {
        guard !items.isEmpty, multiplier.isFinite, multiplier > 0 else { return nil }
        guard multiplier != 1 else { return self }
        var result = self
        result.items = items.map { item in
            var scaled = item
            scaled.grams = item.grams * multiplier
            scaled.quantity = item.quantity.map { $0 * multiplier }
            scaled.nutrients = item.nutrients.scaled(by: multiplier)
            return scaled
        }
        let totals = NutrientTotal.summing(result.items.map(\.nutrients))
        result.kcal = totals.kcal
        result.fiberG = totals.fiberG
        return result
    }

    func savedPortion(name: String, slot: MealSlot, asCopy: Bool = false) -> QuickAddItem? {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !items.isEmpty else { return nil }
        var portion = self
        if !isSavedPortion || asCopy {
            portion.key = "portion:\(UUID().uuidString)"
            portion.count = 0
            portion.hidden = false
        }
        portion.pinned = true
        portion.name = trimmed
        portion.preferredSlot = slot
        return portion
    }
}

struct QuickAddPrefs: Codable {
    var pinned: [QuickAddItem]
    var hidden: [String]

    static let empty = QuickAddPrefs(pinned: [], hidden: [])
}

enum QuickAdd {
    // Conservative match: same day, meal slot, names, portions and macros.
    // Distinct portions or slots are not guessed to be duplicates.
    static func possibleDuplicate(items: [Ingredient], date: String, slot: MealSlot, meals: [Meal]) -> Bool {
        guard !items.isEmpty else { return false }
        let wanted = fingerprint(items)
        return meals.contains { $0.date == date && $0.slot == slot && fingerprint($0.items) == wanted }
    }

    static func fingerprint(_ ingredients: [Ingredient]) -> [String] {
        ingredients.map { item in
            let n = item.nutrients
            let fiber = n.fiberG.map { String(round1($0)) } ?? "unknown"
            return [quickAddNameKey(item.name), String(round1(item.grams)), String(round1(n.kcal)), String(round1(n.proteinG)), String(round1(n.carbsG)), String(round1(n.fatG)), fiber].joined(separator: "|")
        }.sorted()
    }

    /// How many unpinned foods fill the row after the pins.
    static let frequentLimit = 5

    /// Foods and recipes from her own meals, most frequent first.
    /// A meal whose ingredients match a saved recipe counts as that recipe.
    static func catalog(meals: [Meal], recipes: [Recipe]) -> [QuickAddItem] {
        struct Bucket {
            var name: String
            var count: Int
            var stamp: String
            var items: [Ingredient]
            var slots: [MealSlot: (count: Int, latest: String)] = [:]

            var preferredSlot: MealSlot? {
                slots.max { lhs, rhs in
                    if lhs.value.count != rhs.value.count { return lhs.value.count < rhs.value.count }
                    if lhs.value.latest != rhs.value.latest { return lhs.value.latest < rhs.value.latest }
                    return lhs.key.rawValue < rhs.key.rawValue
                }?.key
            }
        }
        var buckets: [String: Bucket] = [:]
        for meal in meals where !meal.items.isEmpty {
            let match = matchingRecipe(for: meal, recipes: recipes)
            let key: String
            let name: String
            if let match {
                key = "recipe:\(match.id)"
                name = match.name
            } else if meal.items.count == 1 {
                key = "food:\(quickAddNameKey(meal.items[0].name))"
                name = meal.items[0].name
            } else {
                let names = meal.items.map { quickAddNameKey($0.name) }.sorted().joined(separator: "|")
                key = "plate:\(names)"
                name = meal.title
            }
            let stamp = meal.date + " " + meal.time
            var bucket = buckets[key] ?? Bucket(name: name, count: 0, stamp: stamp, items: meal.items)
            bucket.count += 1
            let prior = bucket.slots[meal.slot]
            bucket.slots[meal.slot] = ((prior?.count ?? 0) + 1, max(prior?.latest ?? "", stamp))
            if stamp >= bucket.stamp {
                bucket.stamp = stamp
                bucket.items = meal.items
                bucket.name = name
            }
            buckets[key] = bucket
        }
        return buckets.map { key, bucket in
            let totals = NutrientTotal.summing(bucket.items.map(\.nutrients))
            return QuickAddItem(
                key: key,
                name: bucket.name,
                kcal: totals.kcal,
                fiberG: totals.fiberG,
                count: bucket.count,
                pinned: false,
                hidden: false,
                items: bucket.items,
                preferredSlot: bucket.preferredSlot
            )
        }
        .sorted(by: moreFrequent)
    }

    /// Within each group, surface the selected meal first, retaining pin order or frequency.
    static func row(catalog: [QuickAddItem], pinned: [QuickAddItem], hidden: Set<String>,
                    limit: Int = frequentLimit, slot: MealSlot? = nil) -> [QuickAddItem] {
        row(library: library(catalog: catalog, pinned: pinned, hidden: hidden), limit: limit, slot: slot)
    }

    /// The library already has pins in saved order and recents in frequency order.
    static func row(library: [QuickAddItem], limit: Int = frequentLimit, slot: MealSlot?) -> [QuickAddItem] {
        let visible = library.filter { !$0.hidden }
        func prioritized(_ items: [QuickAddItem]) -> [QuickAddItem] {
            guard let slot else { return items }
            return items.filter { $0.preferredSlot == slot } + items.filter { $0.preferredSlot != slot }
        }
        let pins = prioritized(visible.filter(\.pinned))
        // A saved portion has its own key. Avoid showing its exact log again as a suggestion.
        let saved = Set(pins.filter(\.isSavedPortion).map { fingerprint($0.items) })
        let suggestions = prioritized(visible.filter {
            !$0.pinned && (saved.isEmpty || !saved.contains(fingerprint($0.items)))
        })
        return pins + suggestions.prefix(max(0, limit))
    }

    /// Everything she can pin or hide, including foods she has hidden.
    static func library(catalog: [QuickAddItem], pinned: [QuickAddItem], hidden: Set<String>) -> [QuickAddItem] {
        let pinKeys = Set(pinned.map(\.key))
        let pins = pinned.map { saved in
            // Refresh usage statistics, keeping the amounts and ingredients the user pinned.
            var pin = flagged(saved, pinned: true, hidden: hidden.contains(saved.key))
            if let recent = catalog.first(where: { $0.key == saved.key }) {
                pin.count = recent.count
                pin.preferredSlot = recent.preferredSlot ?? saved.preferredSlot
            }
            return pin
        }
        let rest = catalog
            .filter { !pinKeys.contains($0.key) }
            .sorted(by: moreFrequent)
            .map { flagged($0, pinned: false, hidden: hidden.contains($0.key)) }
        return pins + rest
    }

    static func matchingRecipe(for meal: Meal, recipes: [Recipe]) -> Recipe? {
        let names = meal.items.map { quickAddNameKey($0.name) }.sorted()
        guard !names.isEmpty else { return nil }
        return recipes.first { recipe in
            recipe.ingredients.map { quickAddNameKey($0.name) }.sorted() == names
        }
    }

    private static func flagged(_ item: QuickAddItem, pinned: Bool, hidden: Bool) -> QuickAddItem {
        var copy = item
        copy.pinned = pinned
        copy.hidden = hidden
        return copy
    }

    private static func moreFrequent(_ lhs: QuickAddItem, _ rhs: QuickAddItem) -> Bool {
        if lhs.count != rhs.count { return lhs.count > rhs.count }
        return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
    }
}

func quickAddNameKey(_ name: String) -> String {
    name.lowercased()
        .trimmingCharacters(in: .whitespacesAndNewlines)
        .split(whereSeparator: \.isWhitespace)
        .joined(separator: " ")
}

func recentDayStrings(count: Int, now: Date = Date(), calendar: Calendar = .current) -> [String] {
    guard count > 0 else { return [] }
    let start = calendar.startOfDay(for: now)
    return (0..<count).compactMap { offset in
        calendar.date(byAdding: .day, value: -offset, to: start).map { localDayString($0, calendar: calendar) }
    }
}
