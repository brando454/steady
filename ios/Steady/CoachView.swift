import SwiftUI
import NutritionKit

@MainActor final class CoachStore: ObservableObject {
  struct Exchange: Identifiable {
    let id = UUID()
    let question: String
    let reply: String
    var serving: CoachServing? = nil
    var shared = true
    var topics: Set<CoachFacts.Topic> = []
  }
  @Published var draft = ""
  @Published private(set) var pending: String?
  @Published var history: [Exchange] = []
  var busy: Bool { pending != nil }
  @Published var error: String?
  @Published var failed: String?
  private var revision = 0

  func clear() {
    revision += 1
    draft = ""
    history = []
    pending = nil
    error = nil
    failed = nil
  }

  func payload(_ summary: String, automatic: Bool) -> String {
    guard automatic else { return "" }
    var context = summary
    var turns: [String] = []
    for item in history.suffix(3).reversed() {
      guard item.shared else { break }
      let pair = "Me: \(item.question.prefix(500))\nCoach: \(item.reply.prefix(1800))"
      guard ([pair] + turns).joined(separator: "\n").utf16.count <= 4200 else { break }
      turns.insert(pair, at: 0)
    }
    let chat = turns.isEmpty ? "" : "\nRecent chat\n" + turns.joined(separator: "\n")
    if context.utf16.count + chat.utf16.count > 8000 {
      context = String(decoding: context.utf16.prefix(7980 - chat.utf16.count), as: UTF16.self) + "…"
    }
    return context + chat
  }

  var valid: Bool {
    !busy && !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && draft.utf16.count <= 2000
  }

  @discardableResult
  func send(automatic: Bool, serving: CoachServing? = nil, facts: (Set<CoachFacts.Topic>) -> String,
            request: @escaping @MainActor (String, String) async throws -> String) -> Task<Void, Never>? {
    guard valid else { return nil }
    let question = draft.trimmingCharacters(in: .whitespacesAndNewlines)
    let prior = history.last.flatMap { $0.shared ? $0.topics : nil } ?? []
    let topics = automatic ? CoachFacts.topics(question, previous: prior) : []
    let details = payload(automatic ? facts(topics) : "", automatic: automatic)
    let current = revision
    pending = question
    draft = ""
    error = nil
    failed = nil
    return Task {
      guard current == revision else { return }
      defer { if current == revision { pending = nil } }
      do {
        let reply = try await request(question, details)
        guard current == revision else { return }
        history.append(Exchange(question: question, reply: reply, serving: automatic ? serving : nil, shared: automatic, topics: topics))
      } catch {
        guard current == revision else { return }
        if draft.isEmpty { draft = question } else { failed = question }
        self.error = APIError.isOffline(error) ? "Couldn’t reach Coach. Send again when online." : error.localizedDescription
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
  enum Topic: CaseIterable { case training, food, body }

  static func topics(_ question: String, previous: Set<Topic>) -> Set<Topic> {
    let words = Set(question.lowercased().split { !$0.isLetter }.map(String.init))
    func mentions(_ terms: String...) -> Bool { !words.isDisjoint(with: terms) }
    var result: Set<Topic> = []
    if mentions("progression","progressive","plateau","workout","workouts","lift","lifting","gym","train","training","exercise","exercises","sets","set","reps","pr","strength","warm","warmup","press","squat","squats","leg","legs","chest","arms","cardio","recovery","mobility","routine","session","split","deadlift","bench","run","rest","shoulders","pull","push","lifts","rep","pullups","rows","curls","pushups","plank","lunges","glutes","triceps","biceps","back","core","abs","muscle","muscles","dumbbell","barbell","machines","running") {
      result.insert(.training)
    }
    if question.lowercased().hasPrefix("log ") || mentions("food","eat","ate","eating","meal","meals","dinner","lunch","breakfast","snack","protein","carbs","fat","calories","calorie","kcal","fiber","macros","nutrition","diet","fuel","hungry","targets","intake") {
      result.insert(.food)
    }
    if mentions("scale","weigh","weighing","bodyweight","weight","pounds","lbs","recomp","cut","bulk") &&
        (!result.contains(.training) || mentions("body","scale","gain","lose","recomp")) {
      result.insert(.body)
    }
    if result.isEmpty {
      if mentions("week","progress","overview","check","doing","goals","summary","review","days") {
        return [.training, .food]
      }
      if !previous.isEmpty { return previous }
      if mentions("tomorrow","monday","tuesday","wednesday","thursday","friday","saturday","sunday") { return [.training] }
      if mentions("today","focus","day","plan","recommend","next","yesterday","better","change") { return [.training, .food] }
      return []
    }
    return result
  }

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

  @MainActor static func summary(_ model: AppModel, _ food: NutritionBridge, goal: String, topics: Set<Topic> = Set(Topic.allCases)) -> String {
    let now = Date()
    let today = model.today.flatMap { $0.date == Boise.civil(now) ? $0 : nil }
    let next = today?.suggestion
    var lines = topics.contains(.training)
      ? itinerary(model.program, now: now, queued: next?.status == "todo" ? next?.name : nil)
      : ["Today \(Boise.civil(now))"]
    if !topics.isEmpty && !goal.isEmpty { lines.append("My goal: \(goal.prefix(500))") }
    if topics.contains(.training), let today {
      lines.append("Training this week: \(today.weekDone) of \(today.weekTotal).")
      if let next, next.completedToday || next.status == "in_progress" {
        lines.append("\(next.completedToday ? "Completed today" : "In progress"): \(next.name)")
      }
    }
    if topics.contains(.training), let recent = model.history {
      for row in Reports.workouts(recent, days: 14).prefix(4) {
        lines.append("Finished \(row.date) · \(row.name) · \(row.prCount) PRs")
      }
    }
    if topics.contains(.food), let log = food.today {
      lines.append("Today logged: \(log.meals) meals, \(log.calories)/\(food.calories) kcal, \(log.protein)/\(food.protein) g protein, \(log.carbs) g carbs, \(log.fat) g fat.")
    }
    for range in [7,30] {
      if topics.contains(.food), food.days != nil { lines.append(Reports.nutrition(food.recent(range), days: range)) }
      if topics.contains(.training), let history = model.history {
        let rows = Reports.workouts(history, days: range)
        lines.append("Last \(range) days in history: \(rows.count) finished workouts, \(rows.reduce(0) { $0 + $1.prCount }) PRs.")
      }
    }
    if topics.contains(.body), let weights = model.weights {
      if let average = weights.average { lines.append("Average weight: \(Format.qty(average)) lb.") }
      if let change = weights.change { lines.append("Weight change this week: \(Format.qty(change)) lb.") }
      for point in weights.points.filter({ $0.weightLb != nil }).sorted(by: { $0.date > $1.date }).prefix(7) {
        if let value = point.weightLb { lines.append("Weigh-in \(point.date): \(Format.qty(value)) lb.") }
      }
    }
    if topics.contains(.training), let session = model.session {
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
  @AppStorage("coach.preferences") private var preferences = ""
  @AppStorage("coach.focus") private var focuses = Data()
  @State private var memory = false
  @State private var logs: [LiftLog] = []
  @State private var settings = false
  @State private var details = false
  @AppStorage("coach.autoContext") private var automatic = true
  @FocusState private var composing: Bool
  private var week: CoachWeek {
    CoachWeek(history: model.history, days: food.days, target: food.protein)
  }
  @State private var opened: UUID?
  @State private var draftConflict = false
  private var today: Today? { model.today?.date == model.civilToday ? model.today : nil }

  var body: some View {
    ScrollViewReader { proxy in
      ScreenStack {
        HStack {
          Text("Coach").font(.system(.largeTitle, design: .serif))
          Spacer()
          Button { memory = true } label: {
            Image(systemName: "person.crop.circle").frame(width: 44, height: 44)
          }.accessibilityLabel("Coach memory")
          Button { settings = true } label: {
            Image(systemName: "gearshape").frame(width: 44, height: 44)
          }.accessibilityLabel("Settings")
        }
        hero
        BannerText(text: model.banner)
        DailyStrip()
        insights
        Card {
          let review = week
          VStack(alignment: .leading, spacing: 10) {
            Text(review.heading).font(.headline)
            Text(review.training).font(.subheadline)
            Text(review.nutrition).font(.subheadline)
            Divider()
            FocusPanel(week: Boise.weekStart(model.civilToday), suggestion: review.experiment)
              .id(Boise.weekStart(model.civilToday))
            DisclosureGroup("Personalize your check-in", isExpanded: $details) {
              VStack(alignment: .leading, spacing: 12) {
                TextField("Goal, schedule or preferences", text: $goal, axis: .vertical)
                  .textFieldStyle(.roundedBorder)
                if automatic {
                  Button("Plan my week with Coach") {
                    coach.draft = "Review last week against my goal. What should I keep and what one change should I try this week? Give me a way to measure it."
                    composing = true
                  }.disabled(coach.busy)
                }
                ShareLink(item: review.report) { Label("Share check-in", systemImage: "square.and.arrow.up") }
              }.padding(.top, 12)
            }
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
            Card {
              VStack(alignment: .leading, spacing: 12) {
                Text(item.reply).textSelection(.enabled)
                if automatic, item.id == coach.history.last?.id, let serving = item.serving {
                  Divider()
                  Text(serving.title).bold()
                  Text(serving.detail).font(.subheadline)
                  if opened != item.id {
                    Button("Review in Eat") {
                      if food.prepare(serving) { opened = item.id; model.tab = .eat }
                      else { draftConflict = true }
                    }.buttonStyle(.borderedProminent)
                    if draftConflict {
                      Text("Check Eat for an existing draft or ask again for today. Nothing was added.").font(.caption)
                      Button("Open Eat") { model.tab = .eat }
                    }
                  } else { Text("Opened in Eat. Check the diary for saved meals.").font(.caption) }
                }
              }
            }.id(item.id)
          }
        }
        if let pending = coach.pending {
          Text(pending).padding(14).background(Theme.accentSoft, in: RoundedRectangle(cornerRadius: 18))
            .frame(maxWidth: .infinity, alignment: .trailing)
          ProgressView("Thinking…").id("busy")
        }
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
    .sheet(isPresented: $settings) { SettingsView() }
    .sheet(isPresented: $memory) { CoachPreferences() }
    .task(id: model.civilToday) {
      logs = []
      await model.loadHistory()
      let recent = (model.history ?? []).filter { $0.finished }.sorted { $0.date > $1.date }.prefix(8)
      for row in recent {
        guard !Task.isCancelled else { return }
        guard let workout = try? await model.api.session(row.id), workout.id == row.id else { continue }
        guard !Task.isCancelled else { return }
        logs += LiftLog.extract(workout, date: row.date)
      }
    }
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
      if let trend = logs.lazy.compactMap({ $0.comparison(in: logs) }).first {
        Text(trend).font(.subheadline)
        suggestion("Plan my next sets", "Based on these logged sets, what should I aim for next time? " + trend)
      }
      if let plan = tomorrow.template {
        VStack(alignment: .leading, spacing: 5) {
          Text("Tomorrow’s usual session").font(.caption.bold()).foregroundStyle(Theme.muted)
          Text(plan.name).font(.headline)
          Text(plan.exercises.prefix(3).map(\.name).joined(separator: " · ")).font(.subheadline)
          Button("Plan my warm-up") {
            coach.draft = "Give me a five-minute warm-up for tomorrow’s \(plan.name), including ramp sets for the first lift."
            composing = true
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
          suggestion("My week", "Review last week and my saved focus. What one change would help most?")
          suggestion("Next meal", "What meal would fit my remaining targets?")
          suggestion("Training", "How should I approach my next workout?")
          Button("Open Eat") { model.tab = .eat }.padding(12)
        }
      }
    }
  }

  private func suggestion(_ title: String, _ prompt: String) -> some View {
    Button(title) { coach.draft = prompt; composing = true }.disabled(coach.busy).font(.subheadline.bold()).padding(12)
      .background(Theme.accentSoft, in: Capsule())
  }

  private func submit() {
    guard coach.valid else { return }
    composing = false
    let api = model.api
    draftConflict = false
    let serving = automatic ? food.serving(for: coach.draft) : nil
    coach.send(automatic: automatic, serving: serving, facts: { topics in
      var lines: [String] = []
      if let serving {
        lines.append("Matched serving for today: \(serving.title), \(serving.detail). Review in Eat button available. Unsaved.")
      }
      if topics.contains(.food) && topics.contains(.training) && coach.draft.lowercased().contains("week") {
        lines.append(week.report)
      }
      if !preferences.isEmpty { lines.append("Preferences: " + preferences.prefix(500)) }
      let question = coach.draft.lowercased()
      if question.contains("week") || question.contains("focus") || question.contains("check-in") {
        lines += CoachFocus.read(focuses).prefix(2).map { "Saved focus and self-report: " + $0.record }
      }
      let summary = CoachFacts.summary(model, food, goal: goal, topics: topics)
      lines.append(summary)
      if topics.contains(.training) {
        let offset = question.contains("tomorrow") ? 1 : 0
        let plan = CoachFacts.schedule(model.program, on: Date(), offset: offset)
        let preferred = Set(plan.template?.exercises.map(\.exerciseId) ?? [])
        lines.insert(LiftLog.context(logs, question: question, preferred: preferred), at: min(1,lines.count))
      }
      return lines.joined(separator: "\n")
    }, request: { question, context in
      try await api.askCoach(question: question, context: context)
    })
  }

  private var composer: some View {
    VStack(spacing: 4) {
      if let error = coach.error { Text(error).font(.caption).foregroundStyle(Theme.danger) }
      if let failed = coach.failed {
        Button("Restore unsent message") {
          coach.draft = failed + "\n" + coach.draft
          coach.failed = nil
          coach.error = nil
        }
      }
      if coach.draft.utf16.count > 2000 {
        Text("Shorten your message to 2,000 characters.").font(.caption).foregroundStyle(Theme.danger)
      }
      HStack {
        Menu {
          Picker("Share with Coach", selection: $automatic) {
            Text("Auto context").tag(true)
            Text("Question only").tag(false)
          }
          Text("Auto includes goals, preferences, relevant weekly reflections, logged sets, training, food or weight summaries, matching servings, and up to three recent exchanges.")
        } label: {
          Label(automatic ? "Auto context" : "Question only", systemImage: automatic ? "sparkles" : "lock")
            .font(.caption.bold()).frame(minHeight: 32)
        }
        Spacer()
        Text(automatic ? "Steady data + recent chat" : "No records or chat history")
          .font(.caption).foregroundStyle(Theme.muted)
      }.padding(.horizontal, 6)
      HStack {
        TextField("Ask Coach…", text: $coach.draft, axis: .vertical)
          .lineLimit(1...4).focused($composing).submitLabel(.send).onSubmit(submit)
        Button(action: submit) {
          Image(systemName: "arrow.up.circle.fill").font(.title).frame(width: 44, height: 44)
        }.accessibilityLabel("Send to Coach").disabled(!coach.valid)
      }.padding(.leading, 16).padding(.trailing, 6).padding(.vertical, 4).background(Theme.card, in: RoundedRectangle(cornerRadius: 24))
        .overlay(RoundedRectangle(cornerRadius: 24).stroke(Theme.line))
    }.padding(.horizontal).padding(.vertical, 5).background(Theme.bg)
  }
}
