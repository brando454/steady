import SwiftUI
import NutritionKit

@MainActor final class CoachStore: ObservableObject {
  struct Exchange: Identifiable {
    let id = UUID()
    let question: String
    let reply: String
  }
  @Published var draft = ""
  @Published var context = ""
  @Published var history: [Exchange] = []
  @Published var busy = false
  @Published var error: String?
  @Published var reviewing = false
  private var revision = 0

  func clear() {
    revision += 1
    draft = ""
    context = ""
    history = []
    busy = false
    error = nil
    reviewing = false
  }

  func review(_ summary: String) {
    let conversation = history.suffix(3).map { "Me: \($0.question)\nCoach: \($0.reply)" }.joined(separator: "\n")
    context = summary + (conversation.isEmpty ? "" : "\nRecent chat\n" + String(conversation.suffix(3000)))
    reviewing = true
  }

  var valid: Bool {
    !busy && !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
      draft.utf16.count <= 2000 && context.utf16.count <= 8000
  }

  func send(_ api: APIClient) {
    guard valid, reviewing else { return }
    let question = draft, approved = context, current = revision
    reviewing = false
    busy = true
    error = nil
    Task {
      defer { if current == revision { busy = false } }
      do {
        let reply = try await api.askCoach(question: question, context: approved)
        guard current == revision else { return }
        history.append(Exchange(question: question, reply: reply))
        if draft == question { draft = "" }
        context = ""
      } catch {
        guard current == revision else { return }
        self.error = APIError.isOffline(error) ? "No connection. Review and resend when online." : error.localizedDescription
      }
    }
  }
}

struct AskCoach: View {
  @EnvironmentObject private var coach: CoachStore
  @EnvironmentObject private var model: AppModel
  var prompt: String
  var body: some View {
    Button {
      coach.draft = prompt
      model.tab = .coach
    } label: {
      Label("Ask Coach", systemImage: "sparkles").font(.headline).frame(minHeight: 44)
    }
  }
}

enum CoachFacts {
  static func logged(_ rows: [WorkoutSet]) -> [WorkoutSet] {
    rows.filter { $0.loggedAt != nil && $0.skipped != true }
  }

  @MainActor static func summary(_ model: AppModel, _ food: NutritionBridge, goal: String) -> String {
    var lines = ["Today \(model.civilToday)"]
    if !goal.isEmpty { lines.append("My goal: \(goal)") }
    if let today = model.today, today.date == model.civilToday {
      lines.append("Training this week: \(today.weekDone) of \(today.weekTotal).")
      if let next = today.suggestion {
        lines.append("Workout: \(next.name), \(next.completedToday ? "completed" : next.status).")
      }
    }
    if let log = food.today {
      lines.append("Today logged: \(log.meals) meals, \(log.calories)/\(food.calories) kcal, \(log.protein)/\(food.protein) g protein, \(log.carbs) g carbs, \(log.fat) g fat.")
    }
    for range in [7,30] {
      if food.days != nil { lines.append(Reports.nutrition(food.recent(range), days: range)) }
      if let history = model.history {
        let rows = Reports.workouts(history, days: range)
        lines.append("Last \(range) days in history: \(rows.count) finished workouts, \(rows.reduce(0) { $0 + $1.prCount }) PRs.")
      }
    }
    if let weight = model.weights?.average { lines.append("Average weight: \(Format.qty(weight)) lb.") }
    if let session = model.session {
      lines.append("Selected workout: \(session.name), started \(session.startedAt). Logged sets only:")
      for exercise in session.exercises where exercise.skipped != true {
        let sets = logged(exercise.sets)
        if !sets.isEmpty { lines.append(exercise.name + " — " + sets.map(\.label).joined(separator: ", ")) }
      }
    }
    return lines.joined(separator: "\n")
  }
}

struct CoachView: View {
  @EnvironmentObject private var model: AppModel
  @EnvironmentObject private var food: NutritionBridge
  @EnvironmentObject private var coach: CoachStore
  @AppStorage("coach.goal") private var goal = ""
  @State private var settings = false
  @State private var details = false
  private var summary: String { CoachFacts.summary(model, food, goal: goal) }
  private var today: Today? { model.today?.date == model.civilToday ? model.today : nil }

  var body: some View {
    ScrollViewReader { proxy in
      ScreenStack {
        HStack {
          Text("Coach").font(.system(.largeTitle, design: .serif))
          Spacer()
          Button { settings = true } label: {
            Image(systemName: "gearshape").frame(width: 44, height: 44)
          }.accessibilityLabel("Settings")
        }
        hero
        BannerText(text: model.banner)
        DailyStrip()
        insights
        Card {
          DisclosureGroup("Weekly check-in & goals", isExpanded: $details) {
            VStack(alignment: .leading, spacing: 14) {
              TextField("What are you working toward?", text: $goal, axis: .vertical)
                .textFieldStyle(.roundedBorder)
              Text(summary).font(.subheadline).textSelection(.enabled)
              ShareLink(item: summary) { Label("Share summary", systemImage: "square.and.arrow.up") }
              Text("You can paste this into your ChatGPT project. Chats here stay separate.").font(.caption)
            }.padding(.top, 12)
          }
        }
        if !coach.history.isEmpty {
          HStack {
            Text("This conversation").font(.headline)
            Spacer()
            Button("Clear") { coach.clear() }.disabled(coach.busy)
          }
          ForEach(coach.history) { item in
            Text(item.question).padding(14).background(Theme.accentSoft, in: RoundedRectangle(cornerRadius: 18))
              .frame(maxWidth: .infinity, alignment: .trailing)
            Card { Text(item.reply).textSelection(.enabled) }.id(item.id)
          }
        }
        if coach.busy { ProgressView("Thinking…").id("busy") }
      }
      .onChange(of: coach.history.last?.id) { _, id in
        if let id { withAnimation { proxy.scrollTo(id, anchor: .top) } }
      }
      .onChange(of: coach.busy) { _, busy in if busy { proxy.scrollTo("busy") } }
    }
    .safeAreaInset(edge: .bottom) { composer }
    .sheet(isPresented: $coach.reviewing) { review }
    .sheet(isPresented: $settings) { SettingsView() }
    .task { await model.loadHistory() }
  }

  private var hero: some View {
    VStack(alignment: .leading, spacing: 12) {
      Label(today?.dateLabel ?? model.civilToday, systemImage: "sparkles").font(.subheadline.bold())
      Text(today?.greeting ?? "Welcome back").font(.system(.title, design: .serif))
      if let next = today?.suggestion {
        let active = next.status == "in_progress"
        Text(next.name).font(.headline)
        Button {
          if let id = next.sessionId, next.completedToday || active { model.showFinishedWorkout(id) }
          else if next.completedToday { model.tab = .workout }
          else { model.startDay(next.dayId, place: next.place ?? "gym") }
        } label: {
          Text(next.completedToday ? "Review workout" : active ? "Resume workout" : "Start workout")
            .font(.headline).foregroundStyle(Theme.accent).padding(.horizontal, 18)
            .frame(minHeight: 46).background(Theme.card, in: Capsule())
        }.disabled(model.busy)
      } else {
        Button("View training week") { model.tab = .workout }.underline()
      }
    }.frame(maxWidth: .infinity, alignment: .leading).padding(22)
      .foregroundStyle(.white)
      .background(alignment: .bottomTrailing) {
        ZStack(alignment: .bottomTrailing) {
          LinearGradient(colors: [Color(red: 0.11, green: 0.28, blue: 0.23), Color(red: 0.25, green: 0.45, blue: 0.34)], startPoint: .leading, endPoint: .trailing)
          Image(systemName: "mountain.2.fill").font(.system(size: 116)).foregroundStyle(.white.opacity(0.12)).offset(x: 24, y: 18)
        }
      }.clipShape(RoundedRectangle(cornerRadius: 24))
  }

  private var insights: some View {
    Card {
      Text("What I noticed").font(.system(.title2, design: .serif))
      if let log = food.today {
        let gap = food.protein - log.protein
        Text(log.meals == 0 ? "No meals logged yet today." : gap > 0 ? "\(gap) g left to your protein target across today’s remaining meals." : "You’ve logged your protein target for today.")
      } else {
        Text(food.unavailable ? "Nutrition history is unavailable." : "Connect your diary in Eat for nutrition insights.")
      }
      if let group = model.coverage?.groups.first(where: \.behind) {
        Text("\(group.label) · \(Format.qty(group.sets)) of \(Format.qty(group.minSets)) weekly sets logged.")
      } else if let today {
        Text("\(today.weekDone) of \(today.weekTotal) workouts complete this week.")
      }
      ScrollView(.horizontal, showsIndicators: false) {
        HStack {
          suggestion("My week", "Review my last seven days. What one change would help most?")
          suggestion("Next meal", "What meal would fit my remaining targets?")
          suggestion("Training", "How should I approach my next workout?")
          Button("Open Eat") { model.tab = .eat }.padding(12)
        }
      }
    }
  }

  private func suggestion(_ title: String, _ prompt: String) -> some View {
    Button(title) { coach.draft = prompt }.font(.subheadline.bold()).padding(12)
      .background(Theme.accentSoft, in: Capsule())
  }

  private var composer: some View {
    VStack {
      if let error = coach.error { Text(error).font(.caption).foregroundStyle(Theme.danger) }
      HStack {
        TextField("Ask Coach…", text: $coach.draft, axis: .vertical).lineLimit(1...4)
        Button("Review") { coach.review(summary) }.font(.headline)
          .disabled(coach.busy || coach.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
      }.padding(16).background(Theme.card, in: RoundedRectangle(cornerRadius: 24))
        .overlay(RoundedRectangle(cornerRadius: 24).stroke(Theme.line))
    }.padding(.horizontal).padding(.vertical, 5).background(Theme.bg)
  }

  private var review: some View {
    NavigationStack {
      Form {
        Section("Your question · \(coach.draft.utf16.count)/2000") {
          TextField("Question", text: $coach.draft, axis: .vertical)
        }
        Section("Optional context · \(coach.context.utf16.count)/8000") {
          TextEditor(text: $coach.context).frame(minHeight: 240)
          Button("Remove context") { coach.context = "" }
        }
        Section {
          Text("Only the text above goes to Steady’s AI provider. Check for anything you’d like to remove. Replies can be wrong and can’t change your logs.").font(.footnote)
          Button("Send to AI") { coach.send(model.api) }.disabled(!coach.valid)
        }
      }.navigationTitle("Review message").navigationBarTitleDisplayMode(.inline)
        .toolbar { Button("Cancel") { coach.reviewing = false } }
    }
  }
}
