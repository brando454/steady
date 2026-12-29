import NutritionKit
import SwiftUI
import UIKit

struct TodayView: View {
  @EnvironmentObject private var model: AppModel
  @EnvironmentObject private var food: NutritionBridge
  @State private var showSettings = false
      @State private var showNote = false
      @State private var noteDraft = ""
      @State private var showQuick = false
      @State private var showWeeks = false

  var body: some View {
    ScreenStack {
      HStack {
        Text(model.today?.dateLabel ?? "")
          .font(.system(size: 15, weight: .regular))
          .foregroundStyle(Theme.muted)
        Spacer()
        QuietButton(title: "Settings") { showSettings = true }
      }
      Text(model.today?.greeting ?? "Today")
        .font(.system(.largeTitle, design: .serif))
        .foregroundStyle(Theme.text)
        .padding(.bottom, 4)
      if let goal = model.today?.weekGoal {
        WeekGoalRow(goal: goal) { showWeeks = true }
      }
      BannerText(text: model.banner)
      if let deload = model.today?.deload {
        DeloadNote(deload: deload)
      }
      if let today = model.today {
        DailyStrip()
        if let suggestion = today.suggestion {
          if suggestion.completedToday {
            CompletedTodayCard(suggestion: suggestion) {
              if let id = suggestion.sessionId { model.showFinishedWorkout(id) }
            }
          } else {
            Card {
              Text("NEXT WORKOUT")
                .font(.system(size: 12, weight: .semibold))
                .tracking(0.8)
                .foregroundStyle(Theme.muted)
              Text(suggestion.name).font(.system(size: 17, weight: .semibold)).foregroundStyle(Theme.text)
              if let note = suggestion.rampNote, !note.isEmpty {
                Text(note).font(.system(size: 14)).foregroundStyle(Theme.muted)
              }
              PreviewLines(lines: suggestion.lines, extra: suggestion.summary)
              PrimaryButton(title: startLabel(suggestion), enabled: !model.busy) {
                model.startDay(suggestion.dayId, place: suggestion.place ?? "gym")
              }
              ForEach((model.coverage?.catchups ?? []).filter { $0.dayId == suggestion.dayId }) { offer in
                VStack(alignment: .leading, spacing: 8) {
                  Text("Add \(offer.sets) \(offer.sets == 1 ? "set" : "sets") of \(offer.exerciseName) for \(offer.label.lowercased()).")
                    .font(.system(size: 15))
                    .foregroundStyle(Theme.text)
                  HStack(spacing: 20) {
                    Button("Add") { model.acceptCatchup(offer.id) }
                      .font(.system(size: 15, weight: .semibold))
                    Button("Not now") { model.dismissCatchup(offer.id) }
                      .font(.system(size: 15, weight: .semibold))
                      .foregroundStyle(Theme.muted)
                  }
                }
                .padding(.top, 12)
              }
            }
          }
        } else {
          Card {
            Text("This week's workouts are done.").font(.system(size: 15, weight: .semibold))
            QuietButton(title: "This week") { model.tab = .workout }
          }
        }
        Card {
          HStack {
            Label("Nutrition", systemImage: "fork.knife").font(.headline)
            Spacer()
            Button(food.owner == nil ? "Connect Eat" : "Log food") {
              food.logMeal()
              model.tab = .eat
            }.frame(minHeight: 44)
          }
          if let day = food.today {
            ProgressView("Protein · \(day.protein) of \(food.protein) g",
                         value: min(1, Double(day.protein) / Double(max(1, food.protein))))
          }
          AskCoach(prompt: "How does my nutrition fit today's training?")
        }
        WaterCard()
        Card {
          HStack(alignment: .firstTextBaseline) {
            Text("GLUCOSE TODAY")
              .font(.system(size: 12, weight: .semibold))
              .tracking(0.8)
              .foregroundStyle(Theme.muted)
            Spacer()
            if let reading = model.glucose, reading.shows, let mgdl = reading.mgdl {
              Text("\(Int(mgdl.rounded())) mg/dL")
                .font(.system(size: 15, weight: .semibold))
            }
          }
          if let glucose = today.glucoseDay, !glucose.points.isEmpty {
            DayGlucoseChart(day: glucose, framed: false)
          } else {
            Text("Glucose unavailable")
              .font(.system(size: 15))
              .foregroundStyle(Theme.muted)
          }
        }
        if let behind = model.coverage?.groups.filter(\.behind).prefix(3), !behind.isEmpty {
          Button { model.progressSection = 1; model.tab = .weight } label: {
            Card {
              Text("COVERAGE")
                .font(.system(size: 12, weight: .semibold))
                .tracking(0.8)
                .foregroundStyle(Theme.muted)
              ForEach(Array(behind)) { group in
                Text("\(group.label): \(Format.qty(group.sets)) of \(Format.qty(group.minSets)) sets")
                  .font(.system(size: 15))
                  .foregroundStyle(Theme.text)
              }
              Text("Details on Progress")
                .font(.system(size: 13))
                .foregroundStyle(Theme.muted)
            }
          }
          .buttonStyle(.plain)
        }
        Button { showQuick = true } label: {
          Text("Quick workout")
            .font(.system(size: 15, weight: .semibold))
            .foregroundStyle(Theme.accent)
            .frame(maxWidth: .infinity, minHeight: 44)
        }
        .buttonStyle(.plain)
        Button {
          model.tab = .move
        } label: {
          Card {
            HStack(alignment: .center, spacing: 12) {
              VStack(alignment: .leading, spacing: 6) {
                Text("MOVE TODAY")
                  .font(.system(size: 12, weight: .semibold))
                  .tracking(0.8)
                  .foregroundStyle(Theme.muted)
                Text(today.move?.line ?? "Open Move").font(.system(size: 16))
                if let week = today.move?.weekLine {
                  Text(week).font(.system(size: 14)).foregroundStyle(Theme.muted)
                }
              }
              Spacer(minLength: 8)
              Image(systemName: "chevron.right")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Theme.muted)
            }
          }
        }
        .buttonStyle(.plain)
        Button {
          noteDraft = today.dayNote ?? ""
          showNote = true
        } label: {
          Text(today.dayNote?.isEmpty == false ? today.dayNote! : "Add a note")
            .font(.system(size: 15))
            .foregroundStyle(Theme.muted)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 4)
        }
        .buttonStyle(.plain)
      } else {
        Text("Loading today…").font(.system(size: 15)).foregroundStyle(Theme.muted)
      }
    }
    .sheet(isPresented: $showSettings) { SettingsView() }
    .sheet(isPresented: $showNote) {
      NavigationStack {
        ScreenStack {
          Text("Today")
            .font(.system(size: 22, weight: .semibold))
            .padding(.bottom, 4)
          TextField("How did today feel?", text: $noteDraft, axis: .vertical)
            .font(.system(size: 17))
          PrimaryButton(title: "Save") {
            model.saveDayNote(noteDraft)
            showNote = false
          }
        }
        .toolbar {
          ToolbarItem(placement: .cancellationAction) {
            Button("Close") { showNote = false }
          }
        }
      }
      .presentationDetents([.medium])
    }
    .sheet(isPresented: $showWeeks) {
      EarlierWeeksSheet(weeks: model.today?.weekGoal?.weeks ?? [])
    }
    .sheet(isPresented: $showQuick) {
      QuickStartSheet { place, hurting in
        showQuick = false
        model.startQuick(place: place, backHurting: hurting)
      }
    }
  }

  private func startLabel(_ suggestion: TodaySuggestion) -> String {
    if suggestion.status == "in_progress" { return "Resume workout" }
    return "Start workout"
  }
}

private struct QuickStartSheet: View {
  var start: (String, Bool) -> Void
  @Environment(\.dismiss) private var dismiss
  @State private var hurting = false
  @State private var place = "gym"

  var body: some View {
    NavigationStack {
      ScreenStack {
        Text("Quick workout")
          .font(.system(size: 22, weight: .semibold))
        Text(hurting ? "About 15 min. Gentlest options." : "About 18 min from the groups furthest behind.")
          .font(.system(size: 15))
          .foregroundStyle(Theme.muted)
        Picker("Where", selection: $place) {
          Text("Gym").tag("gym")
          Text("Home").tag("home")
        }
        .pickerStyle(.segmented)
        Toggle("Back hurting today", isOn: $hurting)
          .font(.system(size: 15))
        PrimaryButton(title: "Start") { start(place, hurting) }
      }
      .toolbar {
        ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } }
      }
    }
    .presentationDetents([.medium])
  }
}

private struct PreviewLines: View {
  var lines: [String]
  var extra: String

  var body: some View {
    let shown = Array(lines.prefix(3))
    VStack(alignment: .leading, spacing: 0) {
      ForEach(Array(shown.enumerated()), id: \.offset) { _, line in
        let parts = line.split(separator: "·", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
        HStack(alignment: .firstTextBaseline) {
          Text(parts.first ?? line).font(.system(size: 15))
          Spacer(minLength: 8)
          if parts.count > 1 {
            Text(parts[1]).font(.system(size: 14)).foregroundStyle(Theme.muted)
          }
        }
        .padding(.vertical, 8)
      }
      if lines.count > shown.count {
        Text("+\(lines.count - shown.count) more. \(extra)")
          .font(.system(size: 14))
          .foregroundStyle(Theme.muted)
      }
    }
  }
}

private struct CompletedTodayCard: View {
  var suggestion: TodaySuggestion
  var open: () -> Void
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @State private var celebrate = false
  @State private var burst = false

  var body: some View {
    Card {
      HStack(alignment: .center, spacing: 12) {
        ZStack {
          Circle().fill(Theme.accentSoft).frame(width: 36, height: 36)
          Image(systemName: "checkmark")
            .font(.system(size: 14, weight: .semibold))
            .foregroundStyle(Theme.ok)
          if celebrate {
            ForEach(DaySpark.all) { spark in
              Circle()
                .fill(spark.color)
                .frame(width: 5, height: 5)
                .offset(burst ? spark.away : .zero)
                .opacity(burst ? 0 : 1)
            }
          }
        }
        .scaleEffect(celebrate && !burst ? 0.86 : 1)
        VStack(alignment: .leading, spacing: 2) {
          Text("Day done")
            .font(.system(size: 12))
            .foregroundStyle(Theme.muted)
          Text(suggestion.name)
            .font(.system(size: 15, weight: .semibold))
            .foregroundStyle(Theme.text)
        }
        Spacer(minLength: 0)
      }
      if !suggestion.resultLine.isEmpty {
        Text(suggestion.resultLine)
          .font(.system(size: 13))
          .foregroundStyle(Theme.muted)
      }
      if let glucose = suggestion.glucose {
        WorkoutGlucoseSummary(summary: glucose)
      }
      if !suggestion.summary.isEmpty {
        Text(suggestion.summary)
          .font(.system(size: 13))
          .foregroundStyle(Theme.muted)
      }
      if suggestion.sessionId != nil {
        Button("View workout", action: open)
          .font(.system(size: 14, weight: .semibold))
          .foregroundStyle(Theme.accent)
      }
    }
    .onAppear(perform: playOnce)
  }

  private func playOnce() {
    guard suggestion.completedToday, let id = suggestion.sessionId else { return }
    let key = "steady-day-done-\(id)"
    let seen = UserDefaults.standard.bool(forKey: key)
    if !seen { UserDefaults.standard.set(true, forKey: key) }
    guard !seen, !reduceMotion else { return }
    UIImpactFeedbackGenerator(style: .light).impactOccurred()
    celebrate = true
    DispatchQueue.main.async {
      withAnimation(.easeOut(duration: 0.7)) { burst = true }
    }
  }
}

private struct DaySpark: Identifiable {
  var id: Int
  var away: CGSize
  var color: Color
  static let all: [DaySpark] = [
    DaySpark(id: 0, away: CGSize(width: -16, height: -14), color: Theme.accent),
    DaySpark(id: 1, away: CGSize(width: 14, height: -16), color: Theme.ok),
    DaySpark(id: 2, away: CGSize(width: 18, height: 4), color: Theme.accent),
    DaySpark(id: 3, away: CGSize(width: -18, height: 6), color: Theme.warn),
    DaySpark(id: 4, away: CGSize(width: 6, height: 16), color: Theme.ok),
    DaySpark(id: 5, away: CGSize(width: -6, height: -18), color: Theme.accent),
  ]
}
