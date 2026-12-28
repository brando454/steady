import Foundation

/// One row in the Log composer. Nutrients are for `basisAmount` of `unit` and scale with the portion.
struct ComposerItem: Identifiable, Hashable {
    var id = UUID()
    var name: String
    var badge: String?
    var amount: Double = 1
    var unit: String = "serving"
    var step: Double = 0.5
    var minimum: Double = 0.5
    var basisAmount: Double = 1
    var basis: Nutrients
    var basisGrams: Double = 0
    var estimating = false
    var error: String?
    var note: String?
    var sourceLine: String?
    var ingredients: [Ingredient] = []
    var retryText: String?
    /// True for /estimate and recipe-helper rows. Label, barcode, USDA, and recipes stay false.
    var fromEstimate = false
    /// Barcode, search, recents, recipes, and labels. An estimate must not change these numbers.
    var exact = false
    /// A food search filled this row after the estimate came back empty.
    var lookedUp = false
    /// Hand-typed macros. They scale with the amount until reset.
    var edited = false
    /// Per 100 g from the food, kept so Reset can undo an edit.
    var foodPer100: Nutrients?
    /// 0 to 1 from /estimate. Below 0.75 the row asks her to check the amount.
    var confidence: Double?
    var servingGrams: Double?
    var servingTitle: String?
    /// `grams` was null. There is no amount to scale.
    var totalsOnly = false
    /// Household measures from the food, such as 1 tbsp.
    var servings: [HouseholdServing] = []
    /// USDA or barcode id sent as `foodRef` when this row is logged.
    var foodRef: String?

    /// The short name shown as the row title. `note` keeps her original wording.

    var nutritionMissing: Bool {
        nutritionIsMissing(grams: grams, nutrients: nutrients, fromEstimate: fromEstimate && !lookedUp)
    }

    var needsAmountCheck: Bool {
        guard let confidence else { return false }
        return confidence < 0.75
    }

    var per100: Nutrients {
        if let foodPer100, !edited { return foodPer100 }
        guard grams > 0 else { return basis }
        return nutrients.scaled(by: 100 / grams)
    }

    mutating func rememberFoodData() {
        guard foodPer100 == nil, grams > 0 else { return }
        foodPer100 = nutrients.scaled(by: 100 / grams)
    }

    mutating func setPortion(quantity: Double, unitLabel: String) {
        rememberFoodData()
        let choices = portionUnits(for: name, servingGrams: servingGrams, servings: servings)
        let each = choices.first { $0.label == unitLabel }?.gramsEach ?? 1
        let nextGrams = max(unitLabel == "g" ? 1 : 0.25 * each, quantity * each)
        let density = edited ? per100 : (foodPer100 ?? per100)
        let next = density.scaled(by: nextGrams / 100)
        basis = next
        basisGrams = nextGrams
        amount = quantity
        basisAmount = quantity
        unit = unitLabel
        step = unitLabel == "g" ? (nextGrams <= 40 ? 5 : 25) : 0.5
        minimum = unitLabel == "g" ? 1 : 0.25
        if !ingredients.isEmpty {
            let factor = ingredients.reduce(0) { $0 + $1.grams }
            ingredients = ingredients.map { item in
                let share = factor > 0 ? item.grams / factor : 1 / Double(ingredients.count)
                return Ingredient(
                    name: item.name,
                    grams: round1(nextGrams * share),
                    nutrients: next.scaled(by: share),
                    source: item.source,
                    quantity: item.quantity,
                    unit: item.unit
                )
            }
        }
    }

    mutating func setEatenMacros(_ eaten: Nutrients) {
        rememberFoodData()
        edited = true
        let kept = max(grams, 1)
        basis = eaten
        basisGrams = kept
        basisAmount = amount
    }

    func swapped(with hit: FoodHit) -> ComposerItem? {
        let gramsNow = max(grams, 1)
        guard let filled = nutritionFromFoodSearch(grams: gramsNow, hits: [hit]) else { return nil }
        var copy = self
        copy.name = hit.displayName
        copy.foodPer100 = hit.per100g
        copy.edited = false
        copy.lookedUp = true
        copy.fromEstimate = false
        copy.badge = "Looked up"
        copy.sourceLine = "\(hit.sourceLabel) · looked up"
        copy.servingGrams = hit.serving.grams
        copy.servingTitle = hit.serving.label
        copy.servings = hit.servings
        copy.foodRef = hit.id
        copy.basis = filled.nutrients
        copy.basisGrams = gramsNow
        copy.basisAmount = amount
        copy.ingredients = [Ingredient(name: hit.displayName, grams: gramsNow, nutrients: filled.nutrients, source: hit.source)]
        return copy
    }

    mutating func resetToFoodData() {
        guard let food = foodPer100 else { edited = false; return }
        edited = false
        let kept = max(grams, 1)
        basis = food.scaled(by: kept / 100)
        basisGrams = kept
        basisAmount = amount
    }

    func applyingLookup(_ nutrients: Nutrients, hit: FoodHit, grams: Double) -> ComposerItem {
        var copy = self
        copy.basis = nutrients
        copy.basisGrams = grams
        copy.basisAmount = amount
        copy.lookedUp = true
        copy.badge = "Looked up"
        copy.sourceLine = "\(hit.sourceLabel) · looked up"
        copy.foodRef = hit.id
        copy.servings = hit.servings
        copy.servingGrams = hit.serving.grams
        copy.servingTitle = hit.serving.label
        copy.ingredients = [Ingredient(name: name, grams: grams, nutrients: nutrients, source: hit.source, foodRef: hit.id)]
        return copy
    }

    func keepingEstimate(from item: DraftIngredient) -> ComposerItem {
        var copy = self
        copy.lookedUp = item.lookedUp
        copy.fromEstimate = item.fromEstimate && !item.lookedUp
        if item.lookedUp {
            copy.badge = "Looked up"
            if copy.sourceLine == nil { copy.sourceLine = "Looked up" }
        }
        return copy
    }

    var nutrients: Nutrients {
        guard basisAmount > 0 else { return basis }
        return basis.scaled(by: amount / basisAmount)
    }

    var grams: Double {
        guard basisAmount > 0 else { return basisGrams }
        return basisGrams * amount / basisAmount
    }

    var loggedIngredients: [Ingredient] {
        if totalsOnly {
            var item = Ingredient(name: name, grams: 0, nutrients: nutrients, source: ingredientSource, edited: edited, foodRef: foodRef)
            item.totalsOnly = true
            return [item]
        }
        let measure = Ingredient.wireMeasure(quantity: amount, unit: unit)
        if edited || ingredients.isEmpty {
            return [Ingredient(
                name: name,
                grams: round1(max(grams, 1)),
                nutrients: nutrients,
                source: ingredientSource,
                quantity: measure.quantity,
                unit: measure.unit,
                edited: edited,
                foodRef: foodRef
            )]
        }
        let factor = basisAmount > 0 ? amount / basisAmount : 1
        let alone = ingredients.count == 1
        return ingredients.map { item in
            Ingredient(
                name: item.name,
                grams: round1(item.grams * factor),
                nutrients: item.nutrients.scaled(by: factor),
                source: item.source,
                quantity: alone ? measure.quantity : item.quantity,
                unit: alone ? measure.unit : item.unit,
                edited: edited,
                foodRef: alone ? foodRef : item.foodRef
            )
        }
    }

    private var ingredientSource: String {
        switch badge {
        case "From label": "label"
        case "Barcode": "barcode"
        case "Recipe": "recipe"
        default: "ai"
        }
    }

    static func pending(name: String, note: String?, retryText: String?) -> ComposerItem {
        let cleaned = shortFoodName(name)
        return ComposerItem(
            name: cleaned.isEmpty ? "Meal" : cleaned,
            badge: "Estimated",
            basis: .zero,
            estimating: true,
            note: note,
            retryText: retryText
        )
    }

    static func estimated(_ ingredient: Ingredient) -> ComposerItem {
        let grams = max(ingredient.grams, 1)
        let cleaned = shortFoodName(ingredient.name)
        return ComposerItem(
            name: cleaned.isEmpty ? ingredient.name : cleaned,
            badge: "Estimated",
            amount: grams,
            unit: "g",
            step: grams <= 40 ? 5 : 25,
            minimum: 1,
            basisAmount: grams,
            basis: ingredient.nutrients,
            basisGrams: grams,
            ingredients: [ingredient],
            fromEstimate: true
        )
    }
}
