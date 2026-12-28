import SwiftUI
import XCTest
@testable import NutritionKit
@testable import Steady

final class DiaryTests: XCTestCase {
  func testAverageOmitsUnloggedDays() {
    var meal = SampleData.baseMeals[0]
    meal.totals.kcal = 500
    meal.totals.proteinG = 30
    let logs = [FoodSummary(day: "2026-12-21", meals: [meal,meal]), FoodSummary(day: "2026-12-25", meals: [meal])]
    XCTAssertEqual(logs.first?.meals,2)
    let report = Reports.nutrition(logs,days:7)
    XCTAssertTrue(report.contains("2 of 7") && report.contains("750 kcal") && report.contains("45 g"))
    XCTAssertTrue(Reports.nutrition([],days:7).contains("No meals"))
  }
  @MainActor func testCompactFoodSearchAndCoachBarFit() throws {
    let model = NutritionKit.AppModel.live()
    model.foodQuery = "sausage"
    var result = try XCTUnwrap(SampleData.foods.first)
    result.name = "Turkey or chicken sausage, reduced sodium, family size"
    model.foodResults = [result]
    for width: CGFloat in [320, 375, 430] {
      let size = CGSize(width: width, height: 680)
      let food = UIHostingController(rootView: AddFoodSheet(onDone: {}).environmentObject(model).dynamicTypeSize(.xxxLarge))
      let tabs = UIHostingController(rootView: SlimTabs(tab: .constant(.coach)).environment(\.colorScheme, .dark))
      XCTAssertLessThanOrEqual(food.sizeThatFits(in: size).width, width + 1)
      XCTAssertLessThanOrEqual(tabs.sizeThatFits(in: size).width, width + 1)
    }
  }
}
