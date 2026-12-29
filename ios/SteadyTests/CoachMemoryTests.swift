import XCTest
@testable import Steady

final class CoachMemoryTests: XCTestCase {
  func testFocusRetentionAndEdits() throws {
    var data = Data()
    for week in 1...9 {
      data = CoachFocus.saving(CoachFocus(week: "2026-0\(week)-01", action: "Try"), in: data)
    }
    XCTAssertEqual(CoachFocus.read(data).count, 8)
    var first = try XCTUnwrap(CoachFocus.read(data).first)
    XCTAssertEqual(first.week, "2026-09-01")
    first.outcome = "Partly"
    data = CoachFocus.saving(first, in: data)
    XCTAssertEqual(CoachFocus.read(data).first?.outcome, "Partly")
    first.action = ""
    XCTAssertEqual(CoachFocus.read(CoachFocus.saving(first, in: data)).count, 7)
  }

  func testCompareOnlyEquivalentSets() {
    func log(_ date: String, _ reps: Double, _ weight: Double = 90, _ place: String = "gym") -> LiftLog {
      let set = WorkoutSet(id: date, setIndex: 1, weightLb: weight, reps: reps, isPr: false, loggedAt: date, label: "")
      return LiftLog(date: date, session: date, exercise: "row", name: "Cable row", place: place, sets: [set])
    }
    let last = log("2026-04-10", 10)
    XCTAssertTrue(last.comparison(in: [last, log("2026-04-03", 8)])?.contains("8 → 10") == true)
    XCTAssertNil(last.comparison(in: [log("2026-04-03", 8, 85)]))
    XCTAssertNil(last.comparison(in: [log("2026-04-03", 8, 90, "home")]))
    XCTAssertNil(last.comparison(in: [last]))
    XCTAssertTrue(LiftLog.context([last],question:"Cable row",preferred:[]).contains("90 lb"))
  }
}
