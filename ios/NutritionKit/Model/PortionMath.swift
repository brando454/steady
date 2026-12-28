import Foundation

struct PortionUnit: Identifiable, Hashable {
    var label: String
    var gramsEach: Double
    var id: String { label }
}

func portionUnits(for name: String, servingGrams: Double?, servings: [HouseholdServing] = []) -> [PortionUnit] {
    let measure = foodMeasure(for: name)
    var units = [
        PortionUnit(label: "g", gramsEach: 1),
        PortionUnit(label: "oz", gramsEach: 28.35),
        PortionUnit(label: "tbsp", gramsEach: measure.grams(per: .tablespoons)),
        PortionUnit(label: "tsp", gramsEach: measure.grams(per: .teaspoons)),
        PortionUnit(label: "cup", gramsEach: measure.grams(per: .cups)),
    ]
    if let piece = measure.gramsPerPiece {
        units.append(PortionUnit(label: "piece", gramsEach: piece))
    }
    for serving in servings {
        guard let unit = serving.unit, let grams = serving.grams, let quantity = serving.quantity, quantity > 0, grams > 0 else { continue }
        let each = grams / quantity
        if let index = units.firstIndex(where: { $0.label == unit }) {
            if unit != "g" { units[index].gramsEach = each }
        } else {
            units.append(PortionUnit(label: unit, gramsEach: each))
        }
    }
    if let servingGrams, servingGrams > 0, !units.contains(where: { abs($0.gramsEach - servingGrams) < 0.5 }) {
        units.append(PortionUnit(label: "serving", gramsEach: servingGrams))
    }
    return units
}

func naturalUnitLabel(for name: String, units: [PortionUnit], servings: [HouseholdServing] = []) -> String {
    if let household = servings.compactMap(\.unit).first(where: { unit in
        unit != "g" && units.contains(where: { $0.label == unit })
    }) {
        return household
    }
    let folded = name.lowercased()
    if (folded.contains("waffle") || folded.contains("slice")), units.contains(where: { $0.label == "piece" }) {
        return "piece"
    }
    let spoonFoods = ["peanut", "butter", "oil", "syrup", "honey", "hummus"]
    if spoonFoods.contains(where: { folded.contains($0) }), units.contains(where: { $0.label == "tbsp" }) {
        return "tbsp"
    }
    return "g"
}

/// A quiet note when a gram amount is a lot of a spoon food, such as 100 g of peanut butter.
func unusualAmountHint(name: String, grams: Double, displayUnit: String) -> String? {
    guard displayUnit == "g", grams >= 40 else { return nil }
    let folded = name.lowercased()
    let spoonFoods = ["peanut", "butter", "oil", "syrup", "honey"]
    guard spoonFoods.contains(where: { folded.contains($0) }) else { return nil }
    let each = portionUnits(for: name, servingGrams: nil).first { $0.label == "tbsp" }?.gramsEach ?? 16
    guard each > 0 else { return nil }
    let spoons = grams / each
    guard spoons >= 4 else { return nil }
    let shown = abs(spoons - spoons.rounded()) < 0.35 ? spoons.rounded() : spoons
    return "\(formatInt(grams)) g is about \(formatAmount(shown)) tbsp"
}
