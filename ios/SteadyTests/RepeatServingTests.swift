import XCTest
@testable import NutritionKit

final class RepeatServingTests: XCTestCase {
    func testUnweighedServingAndMixedMeal() throws {
        let facts = Nutrients(kcal: 300, protein: 20, carbs: 28, fat: 12, fiber: nil)
        var drink = Ingredient(name: "Drink", grams: 0, nutrients: facts, source: nil)
        drink.totalsOnly = true
        var row = ComposerItem(name: "Drink", basis: facts, basisGrams: 1, ingredients: [drink], exact: true)
        let first = try XCTUnwrap(row.loggedIngredients.first)
        XCTAssertTrue(first.totalsOnly)
        XCTAssertEqual(first.nutrients.kcal, 300)
        let json = try JSONSerialization.jsonObject(with: JSONEncoder().encode(first)) as? [String: Any]
        XCTAssertTrue(json?["grams"] is NSNull)
        row.ingredients.append(Ingredient(name: "Side", grams: 80, nutrients: facts, source: nil))
        row.amount = 0.5
        let mixed = row.loggedIngredients
        XCTAssertEqual(mixed.map(\.totalsOnly), [true, false])
        XCTAssertEqual(mixed.map(\.grams), [0,40])
        XCTAssertEqual(mixed.map(\.nutrients.proteinG), [10,10])
    }
}

extension RepeatServingTests {
    func testMatchRequiresUniqueServingAndSlot() {
        let facts = Nutrients(kcal: 300, protein: 20, carbs: 28, fat: 12, fiber: nil)
        let item = Ingredient(name: "Berry bowl", grams: 200, nutrients: facts, source: nil)
        let bowl = QuickAddItem(key: "test", name: "Berry bowl", kcal: 300, fiberG: nil, count: 1, pinned: true, hidden: false, items: [item])
        let ask = "Log a berry bowl for a snack today. and suggest dinner"
        XCTAssertEqual(CoachServing.match(ask, library: [bowl], owner: "test")?.title, "Berry bowl · Snack")
        XCTAssertNil(CoachServing.match(ask, library: [bowl,bowl], owner: "test"))
        for text in ["Log two berry bowls for lunch", "Log my berry bowl for lunch yesterday", "Don't log a berry bowl for lunch", "Log my berry bowl"] {
            XCTAssertNil(CoachServing.match(text, library: [bowl], owner: "test"))
        }
    }
}
