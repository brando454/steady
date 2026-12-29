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

  @MainActor func testDirectSendAndFollowUp() async {
    let chat = CoachStore()
    var calls = 0
    chat.draft = "Gym tomorrow?"
    XCTAssertFalse(chat.busy)
    XCTAssertEqual(calls, 0)
    let task = chat.send(automatic: true, facts: { topics in
      XCTAssertEqual(topics, [.training])
      return "Local gym plan"
    }) { question, details in
      calls += 1
      XCTAssertEqual(question, "Gym tomorrow?")
      XCTAssertEqual(details, "Local gym plan")
      return "Try a warm-up"
    }
    XCTAssertEqual(chat.pending, "Gym tomorrow?")
    XCTAssertTrue(chat.draft.isEmpty)
    chat.draft = "What do you have in mind?"
    XCTAssertNil(chat.send(automatic:true, facts:{ _ in "" }) { _,_ in XCTFail(); return "" })
    await task?.value
    XCTAssertEqual(calls,1)
    XCTAssertEqual(chat.draft,"What do you have in mind?")
    await chat.send(automatic:true, facts:{ topics in
      XCTAssertEqual(topics,[.training])
      return "Updated gym plan"
    }) { _, details in
      XCTAssertTrue(details.contains("Updated gym plan\nRecent chat\nMe: Gym tomorrow?\nCoach: Try a warm-up"))
      return "An example"
    }?.value
    chat.clear()
    XCTAssertTrue(chat.history.isEmpty && chat.draft.isEmpty && !chat.busy)
  }

  @MainActor func testPrivateSendStaysOutOfFutureContext() async {
    let chat = CoachStore()
    chat.history = [.init(question:"Previous", reply:"Answer")]
    chat.draft = "Private"
    await chat.send(automatic:false, facts:{ _ in XCTFail(); return "Records" }) { _, details in
      XCTAssertEqual(details,"")
      return "Private response"
    }?.value
    XCTAssertEqual(chat.history.count,2)
    XCTAssertEqual(chat.payload("Plans", automatic:true),"Plans")
  }

  @MainActor func testFailedSendAndValidation() async {
    let chat = CoachStore()
    for invalid in ["  ",String(repeating:"x",count:2001)] {
      chat.draft = invalid
      XCTAssertFalse(chat.valid)
      XCTAssertNil(chat.send(automatic:true, facts:{ _ in XCTFail(); return "" }) { _,_ in XCTFail(); return "" })
    }
    chat.draft = "Try again"
    await chat.send(automatic:true,facts:{ _ in "" }) { _,_ in throw APIError.offline }?.value
    XCTAssertEqual(chat.draft,"Try again")
    XCTAssertTrue(chat.history.isEmpty && !chat.busy)
    XCTAssertNotNil(chat.error)
  }

  func testTopicSelection() {
    XCTAssertEqual(CoachFacts.topics("What can I eat?",previous:[.training]),[.food])
    XCTAssertEqual(CoachFacts.topics("How is my weight trending?",previous:[]),[.body])
    XCTAssertEqual(CoachFacts.topics("What weight for bench press?",previous:[]),[.training])
    XCTAssertEqual(CoachFacts.topics("Protein after my workout?",previous:[]),[.training,.food])
    XCTAssertEqual(CoachFacts.topics("Hello",previous:[]),[])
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
    let context = chat.payload(String(repeating:"A",count:9000), automatic:true)
    XCTAssertLessThanOrEqual(context.utf16.count,8000)
    XCTAssertTrue(context.hasSuffix("\nRecent chat\nMe: Plan?\nCoach: Start with a warm-up."))
  }
}

extension UnifiedTests {
  func testClosedWeekExcludesOpenAndCurrentWorkouts() throws {
    let now = try XCTUnwrap(ISO8601DateFormatter().date(from:"2026-12-28T16:00:00Z"))
    func row(_ day: String, _ done: Bool) -> HistoryItem {
      HistoryItem(id: day, name:"Workout",date:day,dateLabel:day,weekday:"",durationLabel:"",prCount:2,finished:done)
    }
    let week = CoachWeek(now: now, history: [row("2026-12-20",true),row("2026-12-21",true),row("2026-12-26",false),row("2026-12-27",true),row("2026-12-28",true)], days:nil,target:100)
    XCTAssertEqual(week.start,"2026-12-21")
    XCTAssertEqual(week.end,"2026-12-27")
    XCTAssertTrue(week.training.contains("2 workouts finished · 4 PRs"))
    XCTAssertTrue(week.nutrition.contains("unavailable"))
  }
}
