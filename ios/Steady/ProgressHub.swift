import SwiftUI
import NutritionKit

struct DailyStrip: View {
  @EnvironmentObject private var model: AppModel
  @EnvironmentObject private var food: NutritionBridge
  var body: some View {
    HStack(spacing: 5) {
      let remaining = food.today.map { food.calories - $0.calories }
      metric((remaining ?? 0) < 0 ? "Over" : "Left", remaining.map { String(abs($0)) }, "kcal", .eat)
      metric("Protein", food.today.map { String($0.protein) }, food.owner == nil ? "grams" : "of \(food.protein) g", .eat)
      metric("Week", model.today.map { "\($0.weekDone)/\($0.weekTotal)" }, "sessions", .workout)
      metric("Weight", model.weights?.today.map { Format.qty($0) }, "lb today", .weight)
    }.padding(5).background(Theme.line, in: RoundedRectangle(cornerRadius: 20))
  }

  private func metric(_ title: String, _ value: String?, _ unit: String, _ tab: AppTab) -> some View {
    Button {
      if tab == .weight { model.progressSection = 2 }
      model.tab = tab
    } label: {
      VStack(alignment: .leading, spacing: 4) {
        Text(title.uppercased()).font(.caption2.bold())
        Text(value ?? "—").font(.title3.bold()).foregroundStyle(Theme.text)
        Text(unit).font(.caption)
      }.lineLimit(1).minimumScaleFactor(0.7).foregroundStyle(Theme.muted)
        .padding(.vertical, 12).padding(.horizontal, 7).frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 16))
    }.buttonStyle(.plain)
  }
}

struct WaterCard: View {
  @EnvironmentObject private var model: AppModel
  @AppStorage("water.date") private var date = ""
  @AppStorage("water.oz") private var ounces = 0
  @State private var edit = false
  @State private var entry = ""
  private var total: Int { date == model.civilToday ? ounces : 0 }
  private func save(_ n: Int) { date = model.civilToday; ounces = n }
  var body: some View {
    Card {
      HStack {
        Label("Water", systemImage: "drop").font(.headline)
        Spacer()
        Button("\(total) oz  ·  Edit") { entry = String(total); edit = true }
      }
      HStack {
        ForEach([8,16,24], id: \.self) { n in
          Button("+ \(n) oz") { save(total + n) }
            .frame(maxWidth: .infinity, minHeight: 44).background(Theme.accentSoft, in: Capsule())
        }
      }
    }.alert("Water today (oz)", isPresented: $edit) {
      TextField("Total ounces", text: $entry).keyboardType(.numberPad)
      Button("Save") { if let n = Int(entry), (0...9999).contains(n) { save(n) } }
      Button("Cancel", role: .cancel) {}
    }
  }
}

enum Reports {
  static func workouts(_ history: [HistoryItem], days: Int, now: Date = Date()) -> [HistoryItem] {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = Boise.zone
    let start = Boise.civil(calendar.date(byAdding: .day, value: 1-days, to: now) ?? now)
    let end = Boise.civil(now)
    return history.filter { $0.finished && $0.date >= start && $0.date <= end }
  }

  static func nutrition(_ logs: [FoodSummary], days: Int) -> String {
    guard !logs.isEmpty else { return "No meals logged in the last \(days) days." }
    let kcal = logs.reduce(0) { $0 + $1.calories } / logs.count
    let grams = logs.reduce(0) { $0 + $1.protein } / logs.count
    return "\(logs.count) of \(days) days logged. Average on logged days: \(kcal) kcal and \(grams) g protein. Includes partial days."
  }
}

struct ProgressHub: View {
  @EnvironmentObject private var model: AppModel
  @EnvironmentObject private var food: NutritionBridge
  private var section: Int { model.progressSection }
  @State private var range = 7
  var body: some View {
    VStack(spacing: 10) {
      HStack {
        Text("Progress").font(.system(.largeTitle, design: .serif))
        Spacer()
        if section != 2 {
          Picker("Period", selection: $range) {
            ForEach([7, 30], id: \.self) { Text("\($0) days").tag($0) }
          }
        }
      }.padding(.horizontal).padding(.top)
      Picker("Progress", selection: $model.progressSection) {
        Text("Nutrition").tag(0)
        Text("Training").tag(1)
        Text("Body").tag(2)
      }.pickerStyle(.segmented).padding(.horizontal)
      if section == 2 { WeightView() }
      else {
        ScreenStack {
          if section == 0 {
            if food.days != nil {
              let logs = food.recent(range)
              Card {
                Text("Energy & protein").font(.headline)
                Text(Reports.nutrition(logs, days: range))
                ForEach(logs) { day in
                  VStack {
                    HStack {
                      Text(String(day.id.suffix(5)))
                      Spacer()
                      Text("\(day.calories) kcal · \(day.protein) g protein")
                    }.font(.subheadline)
                    ProgressView(value: min(1,Double(day.protein)/Double(max(food.protein,1))))
                  }
                }
                Text("Bars show protein against your current target.").font(.caption).foregroundStyle(Theme.muted)
              }
            } else {
              Button(food.unavailable ? "Retry nutrition history" : "Open Eat to connect your diary") {
                if food.unavailable { Task { await food.refresh() } } else { model.tab = .eat }
              }
            }
          } else {
            CoverageCard()
            if let history = model.history {
              let rows = Reports.workouts(history, days: range)
              Card {
                Text("\(rows.count) finished · \(rows.reduce(0) { $0 + $1.prCount }) PRs").font(.headline)
                ForEach(rows) { row in
                  Button { model.showFinishedWorkout(row.id) } label: {
                    HStack { Text(row.name); Spacer(); Text(row.dateLabel); Image(systemName: "chevron.right") }
                      .frame(minHeight: 44)
                  }
                }
              }
            } else { BannerText(text: model.banner ?? "Loading workouts…") }
          }
          AskCoach(prompt: "What stands out in my \(section == 0 ? "nutrition" : "training") over the last \(range) days?")
        }
      }
    }.task { await model.loadHistory() }
  }
}
