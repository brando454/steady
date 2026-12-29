import SwiftUI

struct WorkoutView: View {
  @EnvironmentObject private var model: AppModel

  var body: some View {
    NavigationStack(path: $model.workoutPath) {
      ScreenStack {
        HStack {
          Text("Train").font(.system(.largeTitle, design: .serif))
          Spacer()
          Button("Mobility") { model.tab = .move }
        }
          .foregroundStyle(Theme.text)
          .padding(.bottom, 4)
        if let week = model.week {
          Text(weekSubtitle(week))
            .font(.system(size: 15))
            .foregroundStyle(Theme.muted)
          if let note = week.rampNote, !note.isEmpty {
            Text(note).font(.system(size: 15)).foregroundStyle(Theme.warn)
          }
          BannerText(text: model.banner)
          ForEach(week.days) { day in
            NavigationLink(value: WorkoutRoute.day(day.id)) {
              Card {
                HStack(alignment: .center, spacing: 12) {
                  VStack(alignment: .leading, spacing: 8) {
                    Text(day.name).font(.system(size: 17, weight: .semibold)).foregroundStyle(Theme.text)
                    ForEach(Array(day.exercises.prefix(3).enumerated()), id: \.offset) { _, exercise in
                      HStack(alignment: .firstTextBaseline) {
                        Text(exercise.name).font(.system(size: 14)).foregroundStyle(Theme.text)
                        Spacer(minLength: 8)
                        Text(exercise.detail).font(.system(size: 13)).foregroundStyle(Theme.muted).lineLimit(1)
                      }
                    }
                    if day.exercises.count > 3 {
                      Text("+\(day.exercises.count - 3) more")
                        .font(.system(size: 13))
                        .foregroundStyle(Theme.muted)
                    }
                  }
                  Spacer(minLength: 8)
                  statusChip(day)
                  Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Theme.muted)
                }
              }
              .overlay(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                  .stroke(day.suggested ? Theme.accent : Color.clear, lineWidth: 1.5)
              )
            }
            .buttonStyle(.plain)
            .id(day.id)
          }
          NavigationLink(value: WorkoutRoute.history) {
            Text("History")
              .font(.system(size: 14, weight: .semibold))
              .foregroundStyle(Theme.accent)
              .frame(minHeight: 36)
          }
        } else {
          Text("Loading the week…").foregroundStyle(Theme.muted)
        }
      }
      .navigationDestination(for: WorkoutRoute.self) { route in
        switch route {
        case .day(let id): DayDetailView(dayId: id)
        case .session(let id): SessionView(sessionId: id)
        case .history: HistoryListView()
        case .exercise(let id): ExerciseHistoryView(exerciseId: id)
        case .settings: SettingsView()
        }
      }
      .navigationBarTitleDisplayMode(.inline)
      .toolbar(.hidden, for: .navigationBar)
    }
  }

  private func weekSubtitle(_ week: WeekPlan) -> String {
    let range = week.rangeLabel.replacingOccurrences(of: " – ", with: "–")
    return "\(range) · \(week.doneCount) of \(week.total) done"
  }

  private func dayLabel(_ day: DayPlan) -> String {
    if day.status == "done" { return day.doneWeekday.map { "Done \($0)" } ?? "Done" }
    if day.status == "in_progress" { return "In progress" }
    if day.suggested { return "Up next" }
    return "Ready"
  }

  private func statusChip(_ day: DayPlan) -> some View {
    Text(dayLabel(day))
      .font(.system(size: 12, weight: .semibold))
      .foregroundStyle(day.suggested ? Theme.accent : Theme.muted)
      .padding(.horizontal, 10)
      .padding(.vertical, 5)
      .background(day.suggested ? Theme.accentSoft : Theme.fill)
      .clipShape(Capsule())
  }
}

struct DayDetailView: View {
  @EnvironmentObject private var model: AppModel
  var dayId: String
  @State private var place = "gym"

  var body: some View {
    ScreenStack {
      Button { model.workoutPath.removeLast() } label: {
        HStack(spacing: 4) {
          Image(systemName: "chevron.left")
          Text("This week")
        }
        .font(.system(size: 16, weight: .semibold))
        .foregroundStyle(Theme.accent)
      }
      .buttonStyle(.plain)
      if let day = model.week?.days.first(where: { $0.id == dayId }) {
        HStack(alignment: .firstTextBaseline) {
          Text(day.name)
            .font(.system(size: 22, weight: .semibold))
          Spacer(minLength: 8)
          Text(day.status == "done" ? (day.doneWeekday.map { "Done \($0)" } ?? "Done") : day.status == "in_progress" ? "In progress" : day.suggested ? "Up next" : "Ready")
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(day.suggested ? Theme.accent : Theme.muted)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(day.suggested ? Theme.accentSoft : Theme.fill)
            .clipShape(Capsule())
        }
        .padding(.bottom, 4)
        Text(day.summary).font(.system(size: 15)).foregroundStyle(Theme.muted)
        if let note = model.week?.rampNote, !note.isEmpty { Text(note).font(.system(size: 15)).foregroundStyle(Theme.warn) }
        Picker("Where", selection: $place) {
          Text("Gym").tag("gym")
          Text("Home").tag("home")
        }
        .pickerStyle(.segmented)
        Text(place == "home" ? "KB, 12s, and bands" : "As programmed")
          .font(.system(size: 13))
          .foregroundStyle(Theme.muted)
        Card {
          let exercises = day.exercises
          ForEach(Array(exercises.enumerated()), id: \.offset) { index, exercise in
            VStack(alignment: .leading, spacing: 6) {
              Text(place == "home" ? (exercise.homeName ?? exercise.name) : exercise.name).font(.system(size: 17, weight: .semibold))
              Text(place == "home" ? (exercise.homeDetail ?? exercise.detail) : exercise.detail)
                .font(.system(size: 15))
                .foregroundStyle(Theme.muted)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.vertical, 10)
            if index < exercises.count - 1 {
              Divider()
            }
          }
        }
        PrimaryButton(
          title: day.status == "in_progress" ? "Resume workout" : (day.status == "done" ? "Start again" : "Start workout"),
          enabled: !model.busy
        ) {
          model.remember(key: "/workout", anchor: day.id)
          model.startDay(day.id, place: place)
        }
      } else {
        Text("That day isn't in this week.")
      }
      BannerText(text: model.banner)
    }
    .onAppear {
      if model.week?.days.first(where: { $0.id == dayId })?.place == "home" { place = "home" }
    }
    .toolbar(.hidden, for: .navigationBar)
  }
}

struct HistoryListView: View {
  @EnvironmentObject private var model: AppModel

  var body: some View {
    ScreenStack {
      QuietButton(title: "This week") { model.workoutPath.removeLast() }
      Text("History").font(.system(size: 20, weight: .semibold))
      if let history = model.history {
        if history.isEmpty { Text("No workouts yet.").foregroundStyle(Theme.muted) }
        ForEach(history) { item in
          Card {
            HStack {
              VStack(alignment: .leading, spacing: 2) {
                Text(item.name).font(.system(size: 15, weight: .semibold))
                Text("\(item.weekday) · \(item.dateLabel)").font(.system(size: 13)).foregroundStyle(Theme.muted)
              }
              Spacer()
              VStack(alignment: .trailing, spacing: 2) {
                Text(item.durationLabel).font(.system(size: 13)).foregroundStyle(Theme.muted)
                if item.prCount > 0 {
                  Text("\(item.prCount) PR").font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.ok)
                }
              }
            }
          }
        }
      } else {
        Text("Loading history…").foregroundStyle(Theme.muted)
      }
    }
    .task { await model.loadHistory() }
    .toolbar(.hidden, for: .navigationBar)
  }
}

struct ExerciseHistoryView: View {
  @EnvironmentObject private var model: AppModel
  var exerciseId: String

  var body: some View {
    ScreenStack {
      QuietButton(title: "Back") { model.workoutPath.removeLast() }
      if let page = model.exercisePage, page.id == exerciseId {
        Text(page.name).font(.system(size: 20, weight: .semibold))
        if let best = page.best {
          Text("Best \(best.label)").font(.system(size: 13)).foregroundStyle(Theme.muted)
        }
        Text(page.chartLabel).font(.system(size: 12)).foregroundStyle(Theme.muted)
        TrendChart(
          points: page.series.map { (date: $0.date, dot: Optional($0.value), line: Optional($0.value)) },
          target: nil
        )
        .frame(height: 140)
        if let swaps = page.swaps, !swaps.isEmpty {
          Text("Swaps").font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.muted)
          ForEach(swaps) { swap in
            Text("\(swap.dateLabel) · \(swap.fromName) → \(swap.toName)")
              .font(.system(size: 14))
              .foregroundStyle(Theme.text)
              .frame(maxWidth: .infinity, alignment: .leading)
          }
        }
        ForEach(page.sessions) { past in
          Card {
            Text(past.place == "home" ? "\(past.dateLabel) · Home" : past.dateLabel).font(.system(size: 13)).foregroundStyle(Theme.muted)
            Text(past.workoutName).font(.system(size: 15, weight: .semibold))
            ForEach(Array(past.sets.enumerated()), id: \.offset) { _, set in
              HStack {
                Text(set.label).font(.system(size: 13))
                if set.isPr {
                  Text("PR").font(.system(size: 11, weight: .semibold)).foregroundStyle(Theme.ok)
                }
              }
            }
          }
        }
      } else {
        Text("Loading…").foregroundStyle(Theme.muted)
      }
      BannerText(text: model.banner)
    }
    .task { await model.loadExercise(exerciseId) }
    .toolbar(.hidden, for: .navigationBar)
  }
}
