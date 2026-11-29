import SwiftUI
import UIKit

struct MoveView: View {
  @EnvironmentObject private var model: AppModel
  @State private var routine: MoveRoutine?
  @State private var showQuick = false

  var body: some View {
    ScreenStack {
      Text("Move")
        .font(.system(size: 22, weight: .semibold))
        .padding(.bottom, 4)
      if let day = model.moveDay {
        Text(day.weekLine)
          .font(.system(size: 15))
          .foregroundStyle(Theme.muted)
        block("Midday", items: day.breaks, optional: day.middayOptional == true, empty: "No break scheduled today.")
        block("Evening", items: day.evening, optional: false, empty: "Nothing scheduled. Log one if you did it.", alternate: day.eveningAlternate)
        Button {
          showQuick = true
        } label: {
          HStack {
            Text("Log a break you already did")
              .font(.system(size: 15))
              .foregroundStyle(Theme.muted)
            Spacer()
            Image(systemName: "chevron.right")
              .font(.system(size: 13, weight: .semibold))
              .foregroundStyle(Theme.muted)
          }
          .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        }
        .buttonStyle(.plain)
      } else {
        Text("Loading…").foregroundStyle(Theme.muted)
      }
    }
    .task { await model.loadMove() }
    .sheet(item: $routine) { item in
      NavigationStack {
        MoveOverviewView(routine: item)
      }
    }
    .sheet(isPresented: $showQuick) {
      NavigationStack {
        QuickBreakSheet { id in
          showQuick = false
          Task { await model.logMove(routine: id, quick: true, moves: []) }
        }
      }
      .presentationDetents([.medium])
    }
  }

  private func block(_ title: String, items: [MoveMenuItem], optional: Bool, empty: String, alternate: EveningChoice? = nil) -> some View {
    Card {
      Text(title.uppercased())
        .font(.system(size: 12, weight: .semibold))
        .tracking(0.8)
        .foregroundStyle(Theme.muted)
      Text(optional ? "Nothing scheduled. A break is here if you want one." : (title == "Midday" ? "2–3 breaks of about 5 min" : "10–15 min at home"))
        .font(.system(size: 14))
        .foregroundStyle(Theme.muted)
      if items.isEmpty && !optional {
        Text(empty).font(.system(size: 15)).foregroundStyle(Theme.muted)
      }
      ForEach(items) { item in
        Button {
          Task { await open(item.routineId) }
        } label: {
          HStack(alignment: .center, spacing: 12) {
            Circle()
              .stroke(item.state == "next" ? Theme.accent : Theme.line, lineWidth: 1.5)
              .background(Circle().fill(item.state == "done" ? Theme.ok : Color.clear))
              .frame(width: 22, height: 22)
              .overlay {
                if item.state == "done" {
                  Image(systemName: "checkmark")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(Theme.card)
                }
              }
            VStack(alignment: .leading, spacing: 4) {
              HStack(spacing: 8) {
                Text(item.title)
                  .font(.system(size: 16, weight: .medium))
                  .foregroundStyle(item.state == "done" ? Theme.muted : Theme.text)
                if item.state == "next" {
                  Text("Suggested")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Theme.accent)
                }
              }
              Text(item.detail)
                .font(.system(size: 13))
                .foregroundStyle(Theme.muted)
            }
            Spacer(minLength: 8)
            Image(systemName: "chevron.right")
              .font(.system(size: 13, weight: .semibold))
              .foregroundStyle(Theme.muted)
          }
          .padding(.vertical, 8)
          .frame(maxWidth: .infinity, alignment: .leading)
          .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
      }
      if let alternate {
        Button("Swap to \(alternate.title)") {
          Task { await model.swapEvening(alternate.routineId) }
        }
        .font(.system(size: 15, weight: .semibold))
        .foregroundStyle(Theme.accent)
        .frame(minHeight: 36)
      }
    }
  }

  private func open(_ id: String) async {
    if let catalog = try? await model.api.moveCatalog(), let found = catalog.routines.first(where: { $0.id == id }) {
      routine = found
    }
  }
}

private struct QuickBreakSheet: View {
  var choose: (String) -> Void
  @Environment(\.dismiss) private var dismiss

  private let rows = [
    ("back_core", "Back & core"),
    ("hips", "Hips"),
    ("swings", "Swings"),
    ("upper_back", "Upper back"),
  ]

  var body: some View {
    ScreenStack {
      Text("Log a break you already did")
        .font(.system(size: 22, weight: .semibold))
        .padding(.bottom, 4)
      Text("This marks the whole break done, without the walkthrough.")
        .font(.system(size: 15))
        .foregroundStyle(Theme.muted)
      ForEach(rows, id: \.0) { row in
        Button {
          choose(row.0)
        } label: {
          HStack {
            Text(row.1).font(.system(size: 17)).foregroundStyle(Theme.text)
            Spacer()
            Image(systemName: "chevron.right")
              .font(.system(size: 13, weight: .semibold))
              .foregroundStyle(Theme.muted)
          }
          .frame(minHeight: 48)
        }
        .buttonStyle(.plain)
      }
    }
    .toolbar {
      ToolbarItem(placement: .cancellationAction) {
        Button("Close") { dismiss() }
      }
    }
  }
}

struct MoveOverviewView: View {
  var routine: MoveRoutine
  @Environment(\.dismiss) private var dismiss
  @State private var started = false

  var body: some View {
    ScreenStack {
      Text(displayTitle(routine))
        .font(.system(size: 22, weight: .semibold))
        .padding(.bottom, 4)
      Text(summaryLine(routine))
        .font(.system(size: 15))
        .foregroundStyle(Theme.muted)
      Card {
        ForEach(Array(routine.moves.enumerated()), id: \.element.id) { index, move in
          VStack(alignment: .leading, spacing: 6) {
            Text("\(move.name), \(doseLine(move))")
              .font(.system(size: 16))
            if let cue = cueLine(move) {
              Text(cue).font(.system(size: 14)).foregroundStyle(Theme.muted)
            }
          }
          .padding(.vertical, 8)
          .frame(maxWidth: .infinity, alignment: .leading)
          if index < routine.moves.count - 1 {
            Divider()
          }
        }
      }
      PrimaryButton(title: "Start") { started = true }
    }
    .navigationDestination(isPresented: $started) {
      MoveSessionView(routine: routine) { dismiss() }
    }
    .navigationBarTitleDisplayMode(.inline)
  }
}

private struct LoggedMove: Identifiable {
  var id = UUID()
  var moveId: String
  var name: String
  var sets: Int?
  var reps: Double?
  var durationSec: Int?
  var weightLb: Double?
  var perSide: Bool
}

struct MoveSessionView: View {
  var routine: MoveRoutine
  var onFinished: () -> Void
  @EnvironmentObject private var model: AppModel
  @State private var index = 0
  @State private var setIndex = 0
  @State private var phase = "first"
  @State private var left = 0
  @State private var budget = 0
  @State private var rest = 0
  @State private var restBudget = 0
  @State private var restPaused = false
  @State private var reps = ""
  @State private var logged: [LoggedMove] = []
  @State private var running = false
  @State private var note = ""
  @State private var addingNote = false
  @State private var savedId: String?
  @State private var editing: UUID?

  private var move: CatalogMove? { routine.moves.indices.contains(index) ? routine.moves[index] : nil }

  var body: some View {
    ScreenStack {
      if rest > 0 {
        Text("Rest")
          .font(.system(size: 28, weight: .semibold))
          .padding(.bottom, 4)
        CountRing(seconds: rest, total: max(rest, restBudget), caption: "of \(clock(restBudget))")
        HStack(spacing: 12) {
          Button("−15s") { nudgeRest(-15) }
          Button(restPaused ? "Resume" : "Pause") { restPaused.toggle() }
          Button("+15s") { nudgeRest(15) }
        }
        .font(.system(size: 16, weight: .semibold))
        .foregroundStyle(Theme.accent)
        QuietButton(title: "Skip rest") { rest = 0 }
      } else if let move {
        HStack {
          Button("Back") { goBack() }
            .font(.system(size: 15, weight: .semibold))
            .foregroundStyle(index == 0 ? Theme.muted : Theme.accent)
            .disabled(index == 0)
          Spacer()
          Text("Move \(index + 1) of \(routine.moves.count)")
            .font(.system(size: 14))
            .foregroundStyle(Theme.muted)
          Spacer()
          Button("Skip") { skip() }
            .font(.system(size: 15, weight: .semibold))
            .foregroundStyle(Theme.accent)
        }
        Text(move.name)
          .font(.system(size: 28, weight: .semibold))
          .padding(.bottom, 2)
        Text(doseLine(move))
          .font(.system(size: 17))
          .foregroundStyle(Theme.text)
        if move.kind == "timed", move.perSide {
          Text(phase == "second" ? "Right side" : phase == "switch" ? "Switch sides" : "Left side")
            .font(.system(size: 17))
            .foregroundStyle(Theme.muted)
        }
        if let cue = cueLine(move), phase != "switch" {
          Text(cue)
            .font(.system(size: 15))
            .foregroundStyle(Theme.muted)
        }
        if move.kind == "timed", phase == "switch" {
          CountRing(seconds: left, total: 3, caption: "Switch sides")
          Button("Skip switch") {
            beginSecondSide(move)
          }
          .font(.system(size: 16, weight: .semibold))
          .foregroundStyle(Theme.accent)
        } else if move.kind == "timed" {
          let total = max(budget, left, move.durationSec ?? 0)
          CountRing(
            seconds: running || left > 0 ? left : (move.durationSec ?? 0),
            total: max(total, 1),
            caption: move.perSide ? (phase == "second" ? "Right side" : "Left side") : doseLine(move)
          )
          if running {
            HStack(spacing: 12) {
              Button("−15s") { nudge(-15) }
              Button("Pause") { running = false }
              Button("+15s") { nudge(15) }
            }
            .font(.system(size: 16, weight: .semibold))
            .foregroundStyle(Theme.accent)
            PrimaryButton(title: move.perSide && phase == "first" ? "Side done" : "Done") {
              finishTimed(move)
            }
          } else if phase == "first", (move.durationSec ?? 0) > 0, left == 0 {
            PrimaryButton(title: "Start timer") { startTimer(move) }
          } else {
            if left > 0 {
              HStack(spacing: 12) {
                Button("−15s") { nudge(-15) }
                Button("Resume") { running = true }
                Button("+15s") { nudge(15) }
              }
              .font(.system(size: 16, weight: .semibold))
              .foregroundStyle(Theme.accent)
            }
            PrimaryButton(title: "Done") { finishTimed(move) }
          }
        } else {
          if move.sets > 1 {
            Text("Set \(setIndex + 1) of \(move.sets)")
              .font(.system(size: 15))
              .foregroundStyle(Theme.muted)
          }
          TextField(move.perSide ? "Reps per side" : "Reps", text: $reps)
            .keyboardType(.numberPad)
            .font(.system(size: 28, weight: .semibold))
            .padding(.vertical, 8)
          PrimaryButton(title: "Done") { logReps(move) }
        }
      } else {
        Text("\(displayTitle(routine)) done")
          .font(.system(size: 28, weight: .semibold))
          .padding(.bottom, 4)
        Text(summaryLine(routine))
          .font(.system(size: 15))
          .foregroundStyle(Theme.muted)
        if let reading = model.glucose, reading.shows, let mgdl = reading.mgdl {
          Text("\(Int(mgdl.rounded())) mg/dL \(reading.arrow ?? "") \(reading.label ?? "")")
            .font(.system(size: 15))
            .foregroundStyle(Theme.muted)
        }
        Card {
          ForEach(logged) { entry in
            VStack(alignment: .leading, spacing: 8) {
              HStack(alignment: .firstTextBaseline) {
                Text(entry.name).font(.system(size: 16))
                Spacer(minLength: 8)
                Text(resultLine(entry))
                  .font(.system(size: 14))
                  .foregroundStyle(Theme.muted)
                Button(editing == entry.id ? "Done" : "Edit") {
                  if editing == entry.id {
                    editing = nil
                    Task { await persistEdits() }
                  } else {
                    editing = entry.id
                  }
                }
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Theme.accent)
              }
              if editing == entry.id {
                if entry.durationSec != nil {
                  TextField("Seconds", text: durationBinding(entry.id))
                    .keyboardType(.numberPad)
                    .font(.system(size: 17))
                } else {
                  TextField(entry.perSide ? "Reps per side" : "Reps", text: repsBinding(entry.id))
                    .keyboardType(.numberPad)
                    .font(.system(size: 17))
                }
              }
            }
            .padding(.vertical, 6)
          }
        }
        if addingNote {
          TextField("Note", text: $note, axis: .vertical)
            .font(.system(size: 16))
        } else {
          Button("Add a note") { addingNote = true }
            .font(.system(size: 16, weight: .semibold))
            .foregroundStyle(Theme.accent)
        }
        PrimaryButton(title: savedId == nil ? "Save" : "Save changes", enabled: !logged.isEmpty) {
          Task { await finish() }
        }
        if savedId != nil {
          Button("Done") { onFinished() }
            .font(.system(size: 16, weight: .semibold))
            .foregroundStyle(Theme.accent)
        }
      }
    }
    .onAppear { arm(routine.moves.first) }
    .onReceive(Timer.publish(every: 1, on: .main, in: .common).autoconnect()) { _ in
      tick()
    }
    .navigationBarTitleDisplayMode(.inline)
  }

  private func startTimer(_ move: CatalogMove) {
    let duration = move.durationSec ?? 0
    left = duration
    budget = duration
    running = duration > 0
  }

  private func beginSecondSide(_ move: CatalogMove) {
    phase = "second"
    let duration = move.durationSec ?? 0
    left = duration
    budget = duration
    running = duration > 0
  }

  private func nudge(_ delta: Int) {
    left = max(0, left + delta)
    budget = max(left, budget + delta)
  }

  private func nudgeRest(_ delta: Int) {
    rest = max(0, rest + delta)
    restBudget = max(rest, restBudget + delta)
  }

  private func finishTimed(_ move: CatalogMove) {
    running = false
    if move.perSide && phase == "first" {
      phase = "switch"
      left = 3
      budget = 3
      running = true
      UIImpactFeedbackGenerator(style: .light).impactOccurred()
      return
    }
    advance(LoggedMove(moveId: move.id, name: move.name, sets: move.sets, reps: nil, durationSec: move.durationSec, weightLb: move.weightLb, perSide: move.perSide))
  }

  private func logReps(_ move: CatalogMove) {
    let count = Double(reps)
    if setIndex + 1 < move.sets {
      setIndex += 1
      rest = move.restSec ?? 0
      restBudget = rest
      restPaused = false
      return
    }
    advance(LoggedMove(moveId: move.id, name: move.name, sets: move.sets, reps: count ?? move.targetReps, durationSec: nil, weightLb: move.weightLb, perSide: move.perSide))
  }

  private func arm(_ move: CatalogMove?) {
    phase = "first"
    setIndex = 0
    running = false
    left = 0
    budget = 0
    reps = move?.targetReps.map { String(Int($0)) } ?? ""
  }

  private func tick() {
    if rest > 0 {
      if !restPaused { rest -= 1 }
      return
    }
    guard running, let move, move.kind == "timed", left > 0 else { return }
    left -= 1
    if left > 0 { return }
    if phase == "first", move.perSide {
      phase = "switch"
      left = 3
      budget = 3
      UIImpactFeedbackGenerator(style: .light).impactOccurred()
    } else if phase == "switch" {
      beginSecondSide(move)
    } else {
      running = false
    }
  }

  private func goBack() {
    guard index > 0 else { return }
    if logged.count >= index { logged.removeLast() }
    index -= 1
    arm(routine.moves[index])
  }

  private func skip() {
    let next = index + 1
    if routine.moves.indices.contains(next) {
      index = next
      arm(routine.moves[next])
    } else {
      index = routine.moves.count
    }
  }

  private func advance(_ entry: LoggedMove) {
    logged.append(entry)
    let next = index + 1
    if routine.moves.indices.contains(next) {
      index = next
      arm(routine.moves[next])
    } else {
      index = routine.moves.count
    }
  }

  private func finish() async {
    guard !logged.isEmpty else { return }
    if let savedId {
      _ = await model.editMove(id: savedId, moves: movePayload(), note: note)
      return
    }
    if let id = await model.logMove(routine: routine.id, quick: false, moves: movePayload(), note: note) {
      savedId = id
    }
  }

  private func persistEdits() async {
    guard let savedId else { return }
    _ = await model.editMove(id: savedId, moves: movePayload(), note: note)
  }

  private func movePayload() -> [[String: AnyEncodable]] {
    logged.map { move in
      [
        "moveId": AnyEncodable(move.moveId),
        "name": AnyEncodable(move.name),
        "completed": AnyEncodable(true),
        "sets": AnyEncodable(move.sets),
        "reps": AnyEncodable(move.reps),
        "durationSec": AnyEncodable(move.durationSec),
        "weightLb": AnyEncodable(move.weightLb),
        "perSide": AnyEncodable(move.perSide),
      ]
    }
  }

  private func repsBinding(_ id: UUID) -> Binding<String> {
    Binding(
      get: {
        guard let entry = logged.first(where: { $0.id == id }), let reps = entry.reps else { return "" }
        return reps.rounded() == reps ? String(Int(reps)) : String(reps)
      },
      set: { newValue in
        guard let index = logged.firstIndex(where: { $0.id == id }) else { return }
        logged[index].reps = Double(newValue)
      }
    )
  }

  private func durationBinding(_ id: UUID) -> Binding<String> {
    Binding(
      get: {
        guard let entry = logged.first(where: { $0.id == id }), let seconds = entry.durationSec else { return "" }
        return String(seconds)
      },
      set: { newValue in
        guard let index = logged.firstIndex(where: { $0.id == id }) else { return }
        logged[index].durationSec = Int(newValue)
      }
    )
  }
}

private func resultLine(_ move: LoggedMove) -> String {
  if let seconds = move.durationSec {
    return "\(holdLabel(seconds))\(move.perSide ? " per side" : "")"
  }
  guard let reps = move.reps else { return move.perSide ? "Per side" : "Done" }
  let shown = reps.rounded() == reps ? String(Int(reps)) : String(reps)
  let sets = (move.sets ?? 1) > 1 ? "\(move.sets ?? 1) × " : ""
  let weight = move.weightLb.map { " · \(Int($0)) lb" } ?? ""
  return "\(sets)\(shown)\(move.perSide ? " per side" : "")\(weight)"
}

private struct CountRing: View {
  var seconds: Int
  var total: Int
  var caption: String

  var body: some View {
    VStack(spacing: 8) {
      ZStack {
        Circle().stroke(Theme.fill, lineWidth: 10)
        Circle()
          .trim(from: 0, to: total == 0 ? 0 : min(1, CGFloat(seconds) / CGFloat(total)))
          .stroke(Theme.accent, style: StrokeStyle(lineWidth: 10, lineCap: .round))
          .rotationEffect(.degrees(-90))
        Text(clock(seconds))
          .font(.system(size: 34, weight: .semibold))
          .monospacedDigit()
      }
      .frame(width: 180, height: 180)
      .frame(maxWidth: .infinity)
      Text(caption)
        .font(.system(size: 13))
        .foregroundStyle(Theme.muted)
    }
  }
}

private func displayTitle(_ routine: MoveRoutine) -> String {
  routine.id == "back_core" ? "Back & core" : routine.title
}

private func summaryLine(_ routine: MoveRoutine) -> String {
  var seconds = 0
  for move in routine.moves {
    if move.kind == "timed" {
      let hold = move.durationSec ?? 30
      seconds += hold * (move.perSide ? 2 : 1)
      if move.perSide { seconds += 3 }
    } else {
      let sets = max(1, move.sets)
      seconds += sets * 45
      if let rest = move.restSec { seconds += max(0, sets - 1) * rest }
    }
  }
  let minutes = max(1, Int((Double(seconds) / 60).rounded()))
  let count = routine.moves.count
  return "~\(minutes) min · \(count) \(count == 1 ? "move" : "moves")"
}

private func doseLine(_ move: CatalogMove) -> String {
  if let note = move.note, note.range(of: "spots|breaths|steps|direction", options: .regularExpression) != nil {
    return note.replacingOccurrences(of: ".", with: "")
  }
  let side = move.perSide ? " per side" : ""
  let weight = move.weightLb.map { " · \(Int($0)) lb" } ?? ""
  if move.kind == "timed" {
    guard let duration = move.durationSec else { return "Hold\(side)" }
    return "\(holdLabel(duration))\(side)"
  }
  guard let reps = move.targetReps else { return move.perSide ? "Per side\(weight)" : "Reps\(weight)" }
  let shown = reps.rounded() == reps ? String(Int(reps)) : String(reps)
  if move.sets > 1 { return "\(move.sets) × \(shown)\(side)\(weight)" }
  return "\(shown)\(side)\(weight)"
}

private func cueLine(_ move: CatalogMove) -> String? {
  guard let note = move.note else { return nil }
  let sentence = note.components(separatedBy: ". ").first?.replacingOccurrences(of: ".", with: "") ?? note
  if sentence.range(of: "hinge|counter|pried", options: .regularExpression) != nil { return sentence }
  return nil
}

private func holdLabel(_ seconds: Int) -> String {
  if seconds >= 60, seconds % 60 == 0 {
    let minutes = seconds / 60
    return minutes == 1 ? "1 min" : "\(minutes) min"
  }
  return "\(seconds) sec"
}

private func clock(_ seconds: Int) -> String {
  let minutes = seconds / 60
  let remain = seconds % 60
  return String(format: "%d:%02d", minutes, remain)
}
