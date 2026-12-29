import Foundation
import NutritionKit

struct CoachWeek {
  let start: String
  let end: String
  let heading: String
  let training: String
  let nutrition: String
  let experiment: String
  var report: String { [heading, training, nutrition, experiment].joined(separator: "\n") }

  init(now: Date = Date(), history: [HistoryItem]?, days: [FoodSummary]?, target: Int) {
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = Boise.zone
    let offset = (cal.component(.weekday, from: now) + 5) % 7
    func day(_ delta: Int) -> Date { cal.date(byAdding: .day, value: delta - offset, to: now) ?? now }
    let first = Boise.civil(day(-7)), last = Boise.civil(day(-1)), prior = Boise.civil(day(-14))
    start = first
    end = last
    let fmt = DateFormatter()
    fmt.timeZone = Boise.zone
    fmt.dateFormat = "MMM d"
    heading = "Last week · \(fmt.string(from: day(-7))) – \(fmt.string(from: day(-1)))"
    let finished = (history ?? []).filter { $0.finished && $0.date >= first && $0.date <= last }
    let previous = (history ?? []).filter { $0.finished && $0.date >= prior && $0.date < first }
    let records = finished.reduce(0) { $0 + $1.prCount }
    training = history == nil ? "Training history unavailable" :
      "\(finished.count) workouts finished · \(records) PRs\n\(previous.count) workouts the week before"
    let logged = (days ?? []).filter { $0.id >= first && $0.id <= last && $0.meals > 0 }
    let protein = logged.reduce(0) { $0 + $1.protein } / max(1, logged.count)
    let calories = logged.reduce(0) { $0 + $1.calories } / max(1, logged.count)
    nutrition = days == nil ? "Food history unavailable" : logged.isEmpty ? "No meals logged that week" :
      "\(logged.count)/7 days logged · \(calories) kcal · \(protein) g protein per logged day. Some days may be partial."
    if days != nil && logged.count < 7 {
      experiment = "Check your diary after dinner on three nights. Fill any gaps before adjusting your targets."
    } else if history != nil && finished.isEmpty {
      experiment = "Pick one gym day now. Start with the first two lifts on that day’s plan."
    } else if !logged.isEmpty && protein < target {
      experiment = "On three days, check protein before dinner. Compare your logged total with your \(target) g goal."
    } else if !finished.isEmpty {
      experiment = "Repeat one lift from \(finished.sorted { $0.date > $1.date }[0].name). Compare reps at the same weight."
    } else {
      experiment = "Log one workout or meal to give next week’s review a starting point."
    }
  }
}
