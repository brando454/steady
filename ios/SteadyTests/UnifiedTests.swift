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

  func testSundayQueueIsNotMondaysPlan() throws {
    let sunday = try XCTUnwrap(ISO8601DateFormatter().date(from:"2026-12-28T04:46:00Z"))
    let plan = ProgramDay(id:"mon",name:"Monday · Session A",summary:"",sortOrder:0,exercises:[])
    let program = Program(days:[plan])
    let lines = CoachFacts.itinerary(program, now:sunday, queued:"Thursday · Session B")
    XCTAssertTrue(lines.contains("Tomorrow · Monday 2026-12-28 · usual plan: Monday · Session A."))
    XCTAssertTrue(lines.contains("Workout queue only, unscheduled: Thursday · Session B."))
    XCTAssertNil(CoachFacts.schedule(nil, on:sunday, offset:1).template)
    XCTAssertNil(CoachFacts.schedule(Program(days:[plan,plan]), on:sunday, offset:1).template)
  }

  @MainActor func testFollowUpPreservesLatestTurnAndLimits() {
    let chat = CoachStore()
    chat.history = [.init(question:"Plan?",reply:"Start with a warm-up.")]
    chat.review(String(repeating:"A",count:9000))
    XCTAssertLessThanOrEqual(chat.context.utf16.count,8000)
    XCTAssertTrue(chat.context.hasSuffix("\nRecent chat\nMe: Plan?\nCoach: Start with a warm-up."))
  }
}
