import XCTest
import SwiftUI
@testable import Steady

final class UnifiedTests: XCTestCase {
  @MainActor func testNavigationAndLaunch() {
    let app = AppModel()
    XCTAssertEqual(app.tab, .coach)
    XCTAssertEqual(SlimTabs.items.map(\.title), ["Today","Eat","Coach","Train","Progress"])
    for tab in SlimTabs.items {
      app.tab = tab
      let host = UIHostingController(rootView: UnifiedShell().environmentObject(app))
      host.loadViewIfNeeded()
      host.view.frame = CGRect(x: 0, y: 0, width: 375, height: 812)
      host.view.layoutIfNeeded()
      XCTAssertGreaterThan(host.view.bounds.height, 0)
    }
    for (host, expected) in [("food",AppTab.eat),("weight",.weight),("workout",.workout),("move",.move),("coach",.coach)] {
      app.open(url: URL(string: "steady://" + host)!)
      XCTAssertEqual(app.tab, expected)
    }
  }

  @MainActor func testReviewAndClear() {
    let chat = CoachStore()
    chat.draft = "How was my week?"
    chat.send(APIClient())
    XCTAssertFalse(chat.busy)
    chat.history = [.init(question: "Previous", reply: "Answer")]
    chat.review("Two sessions")
    XCTAssertTrue(chat.reviewing && chat.context.contains("Answer"))
    chat.context = ""
    XCTAssertTrue(chat.valid)
    chat.draft = String(repeating: "x", count: 2001)
    XCTAssertFalse(chat.valid)
    chat.clear()
    XCTAssertTrue(chat.history.isEmpty && chat.draft.isEmpty && chat.context.isEmpty && !chat.reviewing)
  }

  func testExcludePlannedAndSkipped() {
    var set = WorkoutSet(id: "a", setIndex: 1, isPr: false, label: "100 lb")
    let planned = set
    set.loggedAt = "2026-12-25"
    var skipped = set
    skipped.skipped = true
    XCTAssertEqual(CoachFacts.logged([planned, skipped, set]), [set])
  }

  func testWeekBoundary() {
    let date = ISO8601DateFormatter().date(from: "2026-12-28T01:00:00Z")!
    func item(_ day: String, _ finished: Bool = true) -> HistoryItem {
      HistoryItem(id: day, name:"Workout",date:day,dateLabel:day,weekday:"",durationLabel:"",prCount:0,finished:finished)
    }
    let rows = [item("2026-12-20"),item("2026-12-21"),item("2026-12-27",false),item("2026-12-28")]
    XCTAssertEqual(Reports.workouts(rows, days: 7, now: date), [rows[1]])
  }
}
