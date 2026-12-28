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
    // Keep the newest complete exchanges together within the reviewed payload.
    var turns: [String] = []
    for item in history.suffix(3).reversed() {
      let pair = "Me: \(item.question.prefix(500))\nCoach: \(item.reply.prefix(1800))"
      guard ([pair] + turns).joined(separator: "\n").utf16.count <= 4200 else { break }
      turns.insert(pair, at: 0)
    }
    let chat = turns.isEmpty ? "" : "\nRecent chat\n" + turns.joined(separator: "\n")
    context = summary
    if context.utf16.count + chat.utf16.count > 8000 {
      context = String(decoding: context.utf16.prefix(7980 - chat.utf16.count), as: UTF16.self) + "…"
    }
    context += chat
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

  struct Schedule {
    let weekday: String
    let date: String
    let template: ProgramDay?
    var label: String { "\(weekday) \(date)" }
  }

  static func schedule(_ program: Program?, on date: Date, offset: Int) -> Schedule {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = Boise.zone
    let day = calendar.date(byAdding: .day, value: offset, to: date) ?? date
    let name = DateFormatter()
    name.locale = Locale(identifier: "en_US_POSIX")
    name.timeZone = Boise.zone
    name.dateFormat = "EEEE"
    let weekday = name.string(from: day)
    let matches = program?.days.filter {
      $0.name.split(whereSeparator: { !$0.isLetter }).first?.lowercased() == weekday.lowercased()
    } ?? []
    return Schedule(weekday: weekday, date: Boise.civil(day), template: matches.count == 1 ? matches.first : nil)
  }

  static func itinerary(_ program: Program?, now: Date, queued: String?) -> [String] {
    var lines: [String] = []
    for offset in 0...1 {
      let day = schedule(program, on: now, offset: offset)
      let when = offset == 0 ? "Today" : "Tomorrow"
      lines.append("\(when) · \(day.label) · usual plan: \(day.template?.name ?? "unconfirmed").")
      if let plan = day.template {
        for lift in plan.exercises.prefix(10) {
          let last = lift.lastWeightLb.map { " (last logged \(Format.qty($0)) lb)" } ?? ""
          lines.append("• \(lift.name) · \(lift.sets) × \(lift.repsLabel)\(last)")
        }
      }
    }
    if let queued { lines.append("Workout queue only, unscheduled: \(queued).") }
    return lines
  }

  @MainActor static func summary(_ model: AppModel, _ food: NutritionBridge, goal: String) -> String {
    let now = Date()
    let today = model.today.flatMap { $0.date == Boise.civil(now) ? $0 : nil }
    let next = today?.suggestion
    var lines = itinerary(model.program, now: now, queued: next?.status == "todo" ? next?.name : nil)
    if !goal.isEmpty { lines.append("My goal: \(goal.prefix(500))") }
    if let today {
      lines.append("Training this week: \(today.weekDone) of \(today.weekTotal).")
      if let next, next.completedToday || next.status == "in_progress" {
        lines.append("\(next.completedToday ? "Completed today" : "In progress"): \(next.name)")
      }
    }
    if let recent = model.history {
      for row in Reports.workouts(recent, days: 14).prefix(4) {
        lines.append("Finished \(row.date) · \(row.name) · \(row.prCount) PRs")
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
  @State private var showContext = false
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
      .onAppear {
        if let id = coach.history.last?.id { proxy.scrollTo(id, anchor: .top) }
      }
      .onChange(of: coach.history.last?.id) { _, id in
        if let id { withAnimation { proxy.scrollTo(id, anchor: .top) } }
      }
      .onChange(of: coach.busy) { _, busy in if busy { proxy.scrollTo("busy") } }
    }
    .safeAreaInset(edge: .bottom) { composer }
    .sheet(isPresented: $coach.reviewing, onDismiss: { showContext = false }) { review }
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
        if !active && !next.completedToday {
          Text("Next unfinished workout").font(.subheadline)
        }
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
      let tomorrow = CoachFacts.schedule(model.program, on: Date(), offset: 1)
      if let plan = tomorrow.template {
        VStack(alignment: .leading, spacing: 5) {
          Text("Tomorrow’s usual session").font(.caption.bold()).foregroundStyle(Theme.muted)
          Text(plan.name).font(.headline)
          Text(plan.exercises.prefix(3).map(\.name).joined(separator: " · ")).font(.subheadline)
          Button("Plan my warm-up") {
            coach.draft = "Give me a five-minute warm-up for tomorrow’s \(plan.name), including ramp sets for the first lift."
            coach.review(summary)
          }.frame(minHeight: 44)
        }
      }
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
    Button(title) { coach.draft = prompt; coach.review(summary) }.disabled(coach.busy).font(.subheadline.bold()).padding(12)
      .background(Theme.accentSoft, in: Capsule())
  }

  private var composer: some View {
    VStack {
      if let error = coach.error { Text(error).font(.caption).foregroundStyle(Theme.danger) }
      HStack {
        TextField("Ask Coach…", text: $coach.draft, axis: .vertical).lineLimit(1...4)
        Button { coach.review(summary) } label: {
          Image(systemName: "arrow.up.circle.fill").font(.title).frame(width: 44, height: 44)
        }.accessibilityLabel("Review before sending")
          .disabled(coach.busy || coach.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
      }.padding(.leading, 16).padding(.trailing, 6).padding(.vertical, 4).background(Theme.card, in: RoundedRectangle(cornerRadius: 24))
        .overlay(RoundedRectangle(cornerRadius: 24).stroke(Theme.line))
    }.padding(.horizontal).padding(.vertical, 5).background(Theme.bg)
  }

  private var review: some View {
    NavigationStack {
      ScrollView {
        VStack(alignment: .leading, spacing: 16) {
          TextField("Ask Coach", text: $coach.draft, axis: .vertical)
            .font(.title3).padding().background(Theme.card, in: RoundedRectangle(cornerRadius: 16))
          if coach.draft.utf16.count > 2000 { Text("Shorten your question to 2,000 characters.").foregroundStyle(Theme.danger) }
          if !coach.context.isEmpty || showContext {
            DisclosureGroup("Review or edit what’s shared", isExpanded: $showContext) {
              TextField("Optional details", text: $coach.context, axis: .vertical)
                .font(.subheadline).padding(.vertical, 10)
            }
            Text("Includes available training, nutrition, weight, goals and recent chat.").font(.footnote).foregroundStyle(Theme.muted)
            Button("Remove all details") { coach.context = ""; showContext = false }
          } else {
            Text("Only your question will be shared.").font(.footnote)
            Button("Restore details") { coach.review(summary) }
          }
          if coach.context.utf16.count > 8000 { Text("Shorten details to 8,000 characters.").foregroundStyle(Theme.danger) }
        }.padding(20)
      }
      .safeAreaInset(edge: .bottom) {
        PrimaryButton(title: coach.context.isEmpty ? "Send question to AI" : "Send with details to AI", enabled: coach.valid) {
          coach.send(model.api)
        }.padding().background(Theme.bg)
      }
      .background(Theme.bg)
      .navigationTitle("Ask Coach").navigationBarTitleDisplayMode(.inline)
      .toolbar { Button("Cancel") { coach.reviewing = false } }
    }.presentationDetents(showContext ? [.large] : [.medium, .large])
  }
}
