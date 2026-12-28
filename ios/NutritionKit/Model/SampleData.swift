import Foundation

enum SampleData {
    static let maintainTargets = suggestSample(goal: "maintain", activity: "mostly seated")

    static let berry = Nutrients(kcal: 64, protein: 1.5, carbs: 15, fat: 0.8, fiber: 8)

    /// Meals installed with the sample day. Demo mode ignores these when building Quick add.
    static let sampleMealIDs: Set<String> = ["b1", "b2", "b3", "berries"]

    /// Frequent foods for the Today screenshot only. The running app never seeds these.
    static func screenshotQuickAdds() -> [QuickAddItem] {
        let recipes = recipes()
        let oats = recipes.first { $0.id == "oats" }!
        let lentil = recipes.first { $0.id == "lentil" }!
        let yogurt = baseMeals[0]
        let banana = foods[0].defaultLog!
        let sandwich = restaurants[2].defaultLog!
        let lentilServing = lentil.ingredients.map { item in
            Ingredient(
                name: item.name,
                grams: round1(item.grams / lentil.servings),
                nutrients: item.nutrients.scaled(by: 1 / lentil.servings),
                source: item.source
            )
        }
        return [
            quickAddShot("recipe:oats", oats.name, oats.ingredients, count: 12, pinned: true),
            quickAddShot("food:banana", "Banana, medium", [Ingredient(name: "Banana, medium", grams: banana.grams, nutrients: banana.nutrients, source: "usda")], count: 9, pinned: false),
            quickAddShot("food:yogurt", yogurt.items[0].name, yogurt.items, count: 8, pinned: false),
            quickAddShot("recipe:lentil", lentil.name, lentilServing, count: 6, pinned: false),
            quickAddShot("food:sandwich", "Turkey and avocado sandwich", [Ingredient(name: "Turkey and avocado sandwich", grams: sandwich.grams, nutrients: sandwich.nutrients, source: "spoonacular")], count: 3, pinned: false),
        ]
    }

    private static func quickAddShot(_ key: String, _ name: String, _ items: [Ingredient], count: Int, pinned: Bool) -> QuickAddItem {
        let totals = NutrientTotal.summing(items.map(\.nutrients))
        return QuickAddItem(
            key: key,
            name: name,
            kcal: totals.kcal,
            fiberG: totals.fiberG,
            count: count,
            pinned: pinned,
            hidden: false,
            items: items
        )
    }

    static func per100(_ kcal: Double, _ protein: Double, _ carbs: Double, _ fat: Double, _ fiber: Double?) -> Nutrients {
        Nutrients(kcal: kcal, protein: protein, carbs: carbs, fat: fat, fiber: fiber)
    }

    /// A recipe page, as on-device text recognition would return it.
    static let recipePage = """
    Banana oat muffins
    Servings: 12

    Ingredients
    1 1/2 cups rolled oats
    1 cup mashed banana
    2 tablespoons olive oil
    1/2 cup plain Greek yogurt
    """

    /// One draft per printed line, with the page's quantity and unit. Used by demo mode and the screenshot.
    static func recipePageDrafts(from text: String = recipePage) -> (title: String, servings: Double, items: [DraftIngredient]) {
        let listed = listedRecipe(from: text)
        let items = listed.lines.map { line -> DraftIngredient in
            let name = capitalizeFood(line.name)
            let unit = line.unit ?? .grams
            let quantity = line.quantity ?? 100
            let measure = foodMeasure(for: name)
            var draft = DraftIngredient.fromPer100(
                name: name,
                grams: quantity * measure.grams(per: unit),
                per100: recipeDensity(name),
                source: "ai",
                confidence: 0.92,
                measure: measure
            )
            draft.unit = line.unit
            return draft
        }
        return (listed.title ?? "Recipe", listed.servings ?? 1, items)
    }

    private static func recipeDensity(_ name: String) -> Nutrients {
        let folded = name.lowercased()
        if folded.contains("oat") { return per100(389, 16.9, 66, 6.9, 10.6) }
        if folded.contains("banana") { return per100(89, 1.1, 23, 0.3, 2.6) }
        if folded.contains("oil") { return per100(884, 0, 0, 100, 0) }
        if folded.contains("yogurt") { return per100(59, 10, 3.6, 0.4, 0) }
        return per100(100, 5, 12, 3, nil)
    }

    /// Breakfast used only by the Edit meal screenshot. Butter carries the fat.
    static func editMealShot() -> Meal {
        let peanut = Ingredient(name: "Peanut butter", grams: 100, nutrients: Nutrients(kcal: 606, protein: 21, carbs: 21, fat: 52, fiber: nil), source: "usda", foodRef: "usda:171413")
        let yogurt = Ingredient(name: "Greek yogurt", grams: 150, nutrients: Nutrients(kcal: 90, protein: 15, carbs: 6, fat: 0.4, fiber: 0), source: "manual")
        let oats = Ingredient(name: "Rolled oats", grams: 40, nutrients: Nutrients(kcal: 152, protein: 5, carbs: 27, fat: 3, fiber: 4), source: "manual")
        let butter = Ingredient(name: "Butter", grams: 14, nutrients: Nutrients(kcal: 100, protein: 0, carbs: 0, fat: 11, fiber: nil), source: "manual")
        let items = [peanut, yogurt, oats, butter]
        return Meal(
            id: "edit-breakfast",
            date: localDayString(),
            time: "08:10",
            items: items,
            totals: NutrientTotal.summing(items.map(\.nutrients))
        )
    }

    static let baseMeals: [Meal] = [
        meal("b1", "08:00", "Greek yogurt, berries and oats", per100(340, 28, 42, 6, 7), grams: 100, source: "manual"),
        meal("b2", "08:15", "Oat-milk latte", per100(120, 4, 14, 5, 1), grams: 100, source: "manual"),
        meal("b3", "12:30", "Lentil soup and toast", per100(520, 26, 74, 14, 13), grams: 100, source: "manual"),
    ]

    static func meal(_ id: String, _ time: String, _ name: String, _ nutrients: Nutrients, grams: Double, source: String) -> Meal {
        let item = Ingredient(name: name, grams: grams, nutrients: nutrients, source: source)
        return Meal(id: id, date: localDayString(), time: time, items: [item], totals: NutrientTotal.summing([nutrients]))
    }

    static let helperQuestions = [
        "How much olive oil went in?",
        "Was the rice measured dry or cooked?",
        "How many bowls does the pan make?",
    ]

    static func photoIngredients() -> [DraftIngredient] {
        let riceAlts = [
            IngredientAlt(name: "White rice, cooked", per100: per100(130, 2.7, 28, 0.3, 0.4)),
            IngredientAlt(name: "Quinoa, cooked", per100: per100(120, 4.4, 21.3, 1.9, 2.8)),
        ]
        return [
            DraftIngredient.fromPer100(name: "Salmon fillet, cooked", grams: 130, per100: per100(206, 22, 0, 12, 0), source: "ai", confidence: 0.94),
            DraftIngredient.fromPer100(name: "Brown rice, cooked", grams: 160, per100: per100(123, 2.7, 25.6, 1, 1.8), source: "ai", confidence: 0.71, alternatives: riceAlts),
            DraftIngredient.fromPer100(name: "Avocado, sliced", grams: 70, per100: per100(160, 2, 8.5, 14.7, 6.7), source: "ai", confidence: 0.90),
            DraftIngredient.fromPer100(name: "Teriyaki sauce", grams: 20, per100: per100(89, 6, 16, 0, 0.1), source: "label", confidence: 0.98),
        ]
    }

    /// Review rows for the sample plate: a label first, then estimated foods, each tied to a photo.
    static func mixedReview(photos: [MealPhoto]) -> [DraftIngredient] {
        let labelFirst = photoIngredients().sorted { ($0.source == "label" ? 0 : 1) < ($1.source == "label" ? 0 : 1) }
        return labelFirst.enumerated().map { index, item in
            var copy = item
            if photos.indices.contains(index) { copy.photoID = photos[index].id }
            if copy.fromLabel {
                copy.servingGrams = copy.grams
                copy.servingsEaten = 1
            }
            return copy
        }
    }

    /// A mixed lunch for the composer screenshots. One row can still be estimating.
    static func composerMeal(estimatingOat: Bool) -> [ComposerItem] {
        let chiliPhrase = "Turkey chili, about 1.5 cups, plus a handful of cheddar"
        let chiliNutrients = Nutrients(kcal: 480, protein: 38, carbs: 42, fat: 18, fiber: 11)
        let chili = ComposerItem(
            name: shortFoodName(chiliPhrase),
            badge: "Estimated",
            amount: 1.5,
            unit: "cup",
            step: 0.5,
            minimum: 0.5,
            basisAmount: 1.5,
            basis: chiliNutrients,
            basisGrams: 360,
            note: chiliPhrase,
            ingredients: [Ingredient(name: "Turkey chili", grams: 360, nutrients: chiliNutrients, source: "ai")]
        )
        let granolaNutrients = Nutrients(kcal: 230, protein: 6, carbs: 38, fat: 7, fiber: 5)
        let granola = ComposerItem(
            name: "Crunchy oat granola",
            badge: "From label",
            amount: 1,
            unit: "serving",
            step: 0.5,
            minimum: 0.5,
            basisAmount: 1,
            basis: granolaNutrients,
            basisGrams: 55,
            ingredients: [Ingredient(name: "Crunchy oat granola", grams: 55, nutrients: granolaNutrients, source: "label")]
        )
        let oatPhrase = "Splash of oat milk"
        let oatNutrients = Nutrients(kcal: 25, protein: 1, carbs: 4, fat: 1, fiber: 0.5)
        let oat = ComposerItem(
            name: shortFoodName(oatPhrase),
            badge: "Estimated",
            amount: 0.25,
            unit: "cup",
            step: 0.25,
            minimum: 0.25,
            basisAmount: 0.25,
            basis: estimatingOat ? .zero : oatNutrients,
            basisGrams: 60,
            estimating: estimatingOat,
            note: oatPhrase,
            ingredients: estimatingOat ? [] : [Ingredient(name: "Oat milk", grams: 60, nutrients: oatNutrients, source: "ai")],
            retryText: oatPhrase
        )
        let yogurtNutrients = Nutrients(kcal: 100, protein: 17, carbs: 6, fat: 0.7, fiber: 0)
        let yogurt = ComposerItem(
            name: "Plain Greek yogurt, 170 g cup",
            badge: "Barcode",
            amount: 1,
            unit: "cup",
            step: 0.5,
            minimum: 0.5,
            basisAmount: 1,
            basis: yogurtNutrients,
            basisGrams: 170,
            sourceLine: "Open Food Facts",
            ingredients: [Ingredient(name: "Plain Greek yogurt, 170 g cup", grams: 170, nutrients: yogurtNutrients, source: "barcode")]
        )
        return [chili, granola, oat, yogurt]
    }

    /// Composer results for the round 5 screenshots: a natural piece, a large spoon food, and a low-confidence amount.
    static func round5Results() -> [ComposerItem] {
        let wafflePer = per100(316, 16, 32, 13, 4)
        var waffle = ComposerItem.estimated(Ingredient(name: "Protein waffles", grams: 76, nutrients: wafflePer.scaled(by: 0.76), source: "ai"))
        waffle.confidence = 0.86
        waffle.foodPer100 = wafflePer
        waffle.servingGrams = 38
        waffle.servings = [HouseholdServing(label: "1 waffle", grams: 38, quantity: 1, unit: "piece")]
        waffle.setPortion(quantity: 2, unitLabel: "piece")

        let peanutPer = per100(606, 21.2, 21.2, 51.5, nil)
        var peanut = ComposerItem.estimated(Ingredient(name: "Peanut butter", grams: 100, nutrients: peanutPer, source: "ai", foodRef: "usda:171413"))
        peanut.confidence = 0.8
        peanut.foodPer100 = peanutPer
        peanut.foodRef = "usda:171413"
        peanut.servingGrams = 32
        peanut.servingTitle = "2 tbsp"
        peanut.servings = [HouseholdServing(label: "1 tbsp", grams: 16, quantity: 1, unit: "tbsp")]

        let syrupPer = per100(333, 0, 87, 0, 0)
        var syrup = ComposerItem.estimated(Ingredient(name: "Original syrup", grams: 40, nutrients: syrupPer.scaled(by: 0.4), source: "ai"))
        syrup.confidence = 0.55
        syrup.foodPer100 = syrupPer
        syrup.servingGrams = 40
        syrup.servings = [HouseholdServing(label: "2 tbsp", grams: 40, quantity: 2, unit: "tbsp")]
        syrup.setPortion(quantity: 2, unitLabel: "tbsp")
        return [peanut, waffle, syrup]
    }

    static func peanutButterSheet() -> ComposerItem {
        let per = per100(606, 21.2, 21.2, 51.5, nil)
        var item = ComposerItem.estimated(Ingredient(name: "Peanut butter", grams: 32, nutrients: per.scaled(by: 0.32), source: "ai"))
        item.foodPer100 = per
        item.servingGrams = 32
        item.servingTitle = "2 tbsp"
        item.servings = [HouseholdServing(label: "1 tbsp", grams: 16, quantity: 1, unit: "tbsp")]
        item.confidence = 0.8
        item.setPortion(quantity: 2, unitLabel: "tbsp")
        return item
    }

    static func cucumber() -> DraftIngredient {
        DraftIngredient.fromPer100(name: "Cucumber, sliced", grams: 60, per100: per100(15, 0.7, 3.6, 0.1, 0.5), source: "manual", confidence: 0.9)
    }

    static func helperIngredients() -> [DraftIngredient] {
        [
            DraftIngredient.fromPer100(name: "Chicken breast, raw", grams: 600, per100: per100(110, 23, 0, 1.2, 0), source: "ai", confidence: 0.90),
            DraftIngredient.fromPer100(name: "Brown rice, dry", grams: 240, per100: per100(365, 7.5, 76, 2.7, 3.5), source: "ai", confidence: 0.70),
            DraftIngredient.fromPer100(name: "Black beans, cooked", grams: 250, per100: per100(132, 8.9, 23.7, 0.5, 8.7), source: "ai", confidence: 0.88),
            DraftIngredient.fromPer100(name: "Broccoli", grams: 300, per100: per100(34, 2.8, 6.6, 0.4, 2.6), source: "ai", confidence: 0.90),
            DraftIngredient.fromPer100(name: "Olive oil", grams: 20, per100: per100(884, 0, 0, 100, 0), source: "ai", confidence: 0.55),
        ]
    }

    static func panIngredients() -> [DraftIngredient] {
        [
            DraftIngredient.fromPer100(name: "Chicken breast, raw", grams: 600, per100: per100(110, 23, 0, 1.2, 0), source: "manual"),
            DraftIngredient.fromPer100(name: "Brown rice, dry", grams: 240, per100: per100(365, 7.5, 76, 2.7, 3.5), source: "manual"),
            DraftIngredient.fromPer100(name: "Black beans, cooked", grams: 250, per100: per100(132, 8.9, 23.7, 0.5, 8.7), source: "manual"),
            DraftIngredient.fromPer100(name: "Broccoli", grams: 300, per100: per100(34, 2.8, 6.6, 0.4, 2.6), source: "manual"),
            DraftIngredient.fromPer100(name: "Olive oil", grams: 30, per100: per100(884, 0, 0, 100, 0), source: "manual"),
            DraftIngredient.fromPer100(name: "Lemon juice", grams: 40, per100: per100(22, 0.4, 6.9, 0.2, 0.3), source: "manual"),
        ]
    }

    static func addOnIngredients() -> [DraftIngredient] {
        [
            DraftIngredient.fromPer100(name: "Spinach", grams: 60, per100: per100(23, 2.9, 3.6, 0.4, 2.2), source: "manual"),
            DraftIngredient.fromPer100(name: "Feta", grams: 30, per100: per100(264, 14, 4, 21, 0), source: "manual"),
            DraftIngredient.fromPer100(name: "Garlic", grams: 10, per100: per100(149, 6.4, 33, 0.5, 2.1), source: "manual"),
        ]
    }

    static func foodHit(
        id: String,
        name: String,
        source: String,
        restaurant: String? = nil,
        per100: Nutrients?,
        servingLabel: String?,
        servingGrams: Double?,
        perServing: Nutrients?,
        servings: [HouseholdServing] = []
    ) -> FoodHit {
        FoodHit(
            id: id,
            name: name,
            source: source,
            restaurant: restaurant,
            per100g: per100,
            serving: FoodServing(label: servingLabel, grams: servingGrams),
            servings: servings,
            perServing: perServing
        )
    }

    static func plate(name: String, restaurant: String, grams: Double, kcal: Double, protein: Double, carbs: Double, fat: Double, fiber: Double?) -> FoodHit {
        let serving = per100(kcal, protein, carbs, fat, fiber)
        let per = grams > 0 ? serving.scaled(by: 100 / grams) : nil
        return foodHit(
            id: "spoonacular:\(name)",
            name: name,
            source: "spoonacular",
            restaurant: restaurant,
            per100: per,
            servingLabel: "1 order",
            servingGrams: grams,
            perServing: serving
        )
    }

    static var foods: [FoodHit] {
        let rows: [(String, String, String, Double, Nutrients)] = [
            ("usda:banana", "Banana, medium", "usda", 118, per100(89, 1.1, 22.8, 0.3, 2.6)),
            ("usda:almonds", "Almonds, 1 oz", "usda", 28, per100(579, 21, 22, 50, 12.5)),
            ("usda:cottage", "Cottage cheese, half cup", "usda", 113, per100(98, 11, 3.4, 4.3, 0)),
            ("usda:toast", "Whole-wheat toast, 1 slice", "usda", 32, per100(247, 13, 41, 3.4, 6.8)),
            ("usda:171413", "Peanut butter", "usda", 32, per100(606, 21.2, 21.2, 51.5, nil)),
            ("off:hummus", "Hummus, 2 tbsp", "open_food_facts", 30, per100(166, 8, 14, 10, 6)),
            ("off:oatmilk", "Oat milk, 1 cup", "open_food_facts", 240, per100(42, 1, 7, 1.5, 0.8)),
        ]
        return rows.map { row in
            foodHit(
                id: row.0,
                name: row.1,
                source: row.2,
                per100: row.4,
                servingLabel: "1 serving",
                servingGrams: row.3,
                perServing: row.4.scaled(by: row.3 / 100),
                servings: row.0 == "usda:171413" ? [HouseholdServing(label: "1 tbsp", grams: 16, quantity: 1, unit: "tbsp")] : []
            )
        }
    }

    static var restaurants: [FoodHit] {
        [
            plate(name: "Grilled chicken salad", restaurant: "Sample Grill", grams: 340, kcal: 420, protein: 38, carbs: 18, fat: 22, fiber: 6),
            plate(name: "Brown rice burrito bowl", restaurant: "Sample Grill", grams: 460, kcal: 640, protein: 34, carbs: 78, fat: 20, fiber: 12),
            plate(name: "Turkey and avocado sandwich", restaurant: "Sample Cafe", grams: 280, kcal: 510, protein: 31, carbs: 48, fat: 22, fiber: nil),
            plate(name: "Lentil soup, cup", restaurant: "Sample Cafe", grams: 300, kcal: 210, protein: 12, carbs: 32, fat: 4, fiber: 10),
            plate(name: "Veggie slice", restaurant: "Sample Pizza Co.", grams: 160, kcal: 290, protein: 12, carbs: 38, fat: 10, fiber: 3),
        ]
    }

    static var yogurt: FoodHit {
        let perServing = per100(100, 17, 6, 0.7, 0)
        return foodHit(
            id: "off:yogurt",
            name: "Plain Greek yogurt, 170 g cup",
            source: "open_food_facts",
            per100: perServing.scaled(by: 100 / 170),
            servingLabel: "1 cup",
            servingGrams: 170,
            perServing: perServing
        )
    }

    static var granolaLabel: LabelDraft {
        LabelDraft(
            name: "Crunchy oat granola",
            servingSize: "55 g",
            servingGrams: 55,
            perServing: per100(230, 6, 38, 7, 5),
            servingsEaten: 1,
            fiber: 5,
            fiberTouched: false
        )
    }

    static func recipes() -> [Recipe] {
        [
            recipe(id: "pan", name: "Chicken, rice and beans pan", items: panIngredients(), yield: 1300, servings: 4),
            recipe(id: "lentil", name: "Lentil soup", items: [
                DraftIngredient.fromPer100(name: "Lentils, cooked", grams: 900, per100: per100(116, 9, 20, 0.4, 7.9), source: "manual"),
                DraftIngredient.fromPer100(name: "Carrots", grams: 300, per100: per100(41, 0.9, 10, 0.2, 2.8), source: "manual"),
                DraftIngredient.fromPer100(name: "Olive oil", grams: 20, per100: per100(884, 0, 0, 100, 0), source: "manual"),
            ], yield: 1800, servings: 6),
            recipe(id: "oats", name: "Overnight oats", items: [
                DraftIngredient.fromPer100(name: "Rolled oats, dry", grams: 60, per100: per100(389, 17, 66, 7, 10.6), source: "manual"),
                DraftIngredient.fromPer100(name: "Oat milk", grams: 180, per100: per100(42, 1, 7, 1.5, 0.8), source: "manual"),
                DraftIngredient.fromPer100(name: "Blueberries", grams: 80, per100: per100(57, 0.7, 14, 0.3, 2.4), source: "manual"),
            ], yield: 320, servings: 1),
            recipe(id: "sheet", name: "Sheet-pan salmon and veg", items: [
                DraftIngredient.fromPer100(name: "Salmon fillet, cooked", grams: 520, per100: per100(206, 22, 0, 12, 0), source: "manual"),
                DraftIngredient.fromPer100(name: "Broccoli", grams: 400, per100: per100(34, 2.8, 6.6, 0.4, 2.6), source: "manual"),
                DraftIngredient.fromPer100(name: "Olive oil", grams: 24, per100: per100(884, 0, 0, 100, 0), source: "manual"),
            ], yield: 1100, servings: 4),
        ]
    }

    static func recipe(id: String, name: String, items: [DraftIngredient], yield: Double?, servings: Double) -> Recipe {
        let ingredients = items.map { $0.ingredient() }
        let totals = NutrientTotal.summing(ingredients.map(\.nutrients))
        let per = servings > 0 ? totals.scaled(by: 1 / servings) : totals
        return Recipe(id: id, name: name, ingredients: ingredients, yieldGrams: yield, servings: servings, notes: nil, totals: totals, perServing: per)
    }

    static let sampleTiles: [MealPhoto] = [
        MealPhoto(label: "Salmon", emoji: "🐟", tintHex: 0xE9A98F, jpeg: nil),
        MealPhoto(label: "Rice", emoji: "🍚", tintHex: 0xE8D5A3, jpeg: nil),
        MealPhoto(label: "Avocado", emoji: "🥑", tintHex: 0x9CC48B, jpeg: nil),
        MealPhoto(label: "Sauce label", emoji: "🏷️", tintHex: 0x8FB4D6, jpeg: nil),
    ]

}
