import SwiftUI

struct EntryTarget: Identifiable {
  var exercise: SessionExercise
  var row: WorkoutSet
  var field: String
  var warmup = false
  var id: String { row.id }
}

struct WorkoutPad: View {
  @Environment(\.dismiss) private var dismiss
  let target: EntryTarget
  @State var draft: SetDraft
  @State var field: String
  @State private var replace = true
  var save: (SetDraft) -> Void
  var undo: (() -> Void)?
  private var cardio: Bool { target.exercise.isCardio }
  private var valid: Bool {
    if cardio { return (1...300).contains(Int(draft.minutes) ?? 0) }
    return (0...2000).contains(Double(draft.weight) ?? -1) && (1...500).contains(Int(draft.reps) ?? 0)
  }

  private func number(_ kind: String, _ title: String, _ value: String) -> some View {
    Button {
      field = kind
      replace = true
    } label: {
      VStack {
        Text(title).font(.caption)
        Text(value.isEmpty ? "—" : value).font(.title.monospacedDigit().bold())
      }.frame(maxWidth: .infinity).padding(10)
        .background(field == kind ? Theme.accentSoft : Theme.fill, in: RoundedRectangle(cornerRadius: 14))
        .foregroundStyle(field == kind ? Theme.accent : Theme.text)
    }
  }

  private func enter(_ key: String) {
    var value = field == "weight" ? draft.weight : (cardio ? draft.minutes : draft.reps)
    if key == "⌫" { value = String(value.dropLast()) }
    else {
      if replace { value = "" }
      if key == "." && value.isEmpty { value = "0" }
      guard value.count < 6, !(value.contains(".") && key == ".") else { return }
      if let dot = value.firstIndex(of: "."), value.distance(from: dot, to: value.endIndex) > 1 { return }
      value += key
    }
    replace = false
    if cardio { draft.minutes = value }
    else if field == "weight" { draft.weight = value }
    else { draft.reps = value }
  }

  var body: some View {
    ScrollView {
      VStack(spacing: 14) {
        HStack {
          Text(target.exercise.name).font(.headline)
          Spacer()
          Button("Cancel") { dismiss() }
        }
        Text(target.warmup ? "Warm-up · excluded from totals" : "Set \(target.row.setIndex) · " + target.exercise.repsLabel).font(.subheadline)
        HStack {
          if cardio { number("minutes", "Minutes", draft.minutes) }
          else {
            number("weight", "Weight · lb", draft.weight)
            number("reps", target.exercise.measure == "meters" ? "Meters" : "Reps", draft.reps)
          }
        }
        LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 3)) {
          ForEach(["1","2","3","4","5","6","7","8","9",".","0","⌫"], id: \.self) { key in
            Button { enter(key) } label: {
              Text(key).font(.title2).frame(maxWidth: .infinity, minHeight: 50)
                .background(Theme.card, in: RoundedRectangle(cornerRadius: 12))
            }.disabled(key == "." && field != "weight")
          }
        }
        PrimaryButton(title: target.warmup ? "Save warm-up" : (undo == nil ? "Apply" : "Save changes"), enabled: valid) {
          save(draft)
          dismiss()
        }
        if let undo { Button("Unlog this set", role: .destructive) { undo(); dismiss() } }
      }.padding(20)
    }.background(Theme.bg).presentationDetents([.height(565), .large])
  }
}

struct MovementOptions: View {
  let exercise: SessionExercise
  let session: WorkoutSession
  let warmup: () -> Void
  @AppStorage private var step: Int
  @AppStorage private var rest: Int
  @AppStorage private var warmups: String

  init(_ exercise: SessionExercise, _ session: WorkoutSession, warmup: @escaping () -> Void) {
    self.exercise = exercise
    self.session = session
    self.warmup = warmup
    _step = AppStorage(wrappedValue: 5, "step." + exercise.exerciseId)
    _rest = AppStorage(wrappedValue: 0, "rest." + exercise.exerciseId)
    _warmups = AppStorage(wrappedValue: "", "warm." + exercise.id)
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      if session.completedAt == nil {
        HStack {
          Menu {
            Picker("Weight step", selection: $step) {
              ForEach([1,5,10,15,20], id: \.self) { Text("\($0) lb") }
            }
            Picker("Rest", selection: $rest) {
              Text("Auto").tag(0)
              ForEach([30,45,60,75,90,120,150,180], id: \.self) { Text(Format.clock($0)) }
            }
          } label: {
            Label("±\(step) lb · " + (rest == 0 ? "Auto rest" : Format.clock(rest)), systemImage: "slider.horizontal.3")
          }
          Spacer()
          Button("+ Warm-up", action: warmup)
        }
      }
      if !warmups.isEmpty {
        HStack {
          Text("Warm-up · " + warmups).foregroundStyle(Theme.muted)
          if session.completedAt == nil {
            Button("Undo") { warmups = warmups.components(separatedBy: " · ").dropLast().joined(separator: " · ") }
          }
        }
      }
    }.font(.footnote)
  }
}

struct RowTools: View {
  let exercise: SessionExercise
  let row: WorkoutSet
  let session: WorkoutSession
  let edit: () -> Void
  @EnvironmentObject var model: AppModel
  @AppStorage private var rir: Int

  init(_ exercise: SessionExercise, _ row: WorkoutSet, _ session: WorkoutSession, edit: @escaping () -> Void) {
    self.exercise = exercise
    self.row = row
    self.session = session
    self.edit = edit
    _rir = AppStorage(wrappedValue: -1, "rir." + row.id)
  }
  var body: some View {
    HStack {
      if let last = exercise.previous?.first(where: { $0.index == row.setIndex }) {
        Text("Last \(Format.qty(last.weight)) × \(Format.qty(last.reps))").foregroundStyle(Theme.muted)
      }
      Spacer()
      if session.completedAt == nil {
        if !exercise.isCardio && exercise.measure != "meters" {
          Menu {
            Text("How many more reps could you do?")
            Picker("Reps in reserve", selection: $rir) {
              Text("Unset").tag(-1)
              ForEach(0...4, id: \.self) { Text($0 == 4 ? "4+" : String($0)) }
            }
          } label: { Text(rir < 0 ? "+ RIR" : "\(rir)\(rir == 4 ? "+" : "") RIR") }
        }
        if row.loggedAt != nil {
          Button(action: edit) { Label("Edit", systemImage: "pencil") }
        } else if let last = exercise.preceding(row) {
          Button("Copy prior") {
            var copy = SetDraft(set: last, exercise: exercise)
            copy.note = row.note ?? ""
            model.changeDraft(setId: row.id, copy)
          }
        }
      } else if rir >= 0 { Text("\(rir)\(rir == 4 ? "+" : "") RIR") }
    }.font(.caption.weight(.medium))
  }
}

struct SessionTotals: View {
  var session: WorkoutSession
  var recap: Bool
  var body: some View {
    let rows = session.exercises.flatMap(\.sets).filter { $0.skipped != true }
    let done = rows.filter { $0.loggedAt != nil }
    let remaining = session.exercises.reduce(0) { sum, ex in
      sum + ex.sets.filter { $0.loggedAt == nil && $0.skipped != true }.count *
        (ex.isCardio ? Int(ex.cardioMin ?? 1) * 60 : 40 + (ex.restSeconds > 0 ? ex.restSeconds : RestClock.seconds(forReps: ex.repCount)))
    }
    VStack(alignment: .leading, spacing: 10) {
      HStack {
        Text("\(done.count) of \(rows.count) sets").bold()
        Spacer()
        if !recap && remaining > 0 { Text("~\((remaining + 59) / 60) min left") }
      }
      ProgressView(value: Double(done.count), total: Double(max(1,rows.count)))
      if recap {
        let strength = session.exercises.filter { !$0.isCardio && $0.measure != "meters" }
        let total = strength.flatMap(\.sets).filter { $0.loggedAt != nil }.reduce(0.0) { $0 + ($1.weightLb ?? 0) * ($1.reps ?? 0) }
        Text("\(Format.grouped(total)) lb lifted · \(done.filter(\.isPr).count) PR sets").font(.headline)
        ForEach(session.exercises) { ex in
          let logged = ex.sets.filter { $0.loggedAt != nil }
          VStack(alignment: .leading) {
            Text(ex.name).bold()
            Text(logged.isEmpty ? "No sets logged" : logged.map(\.label).joined(separator: " · "))
            if let prior = ex.previous, !prior.isEmpty, ex.measure != "meters" {
              let delta = logged.reduce(0.0) { $0 + ($1.weightLb ?? 0) * ($1.reps ?? 0) } - prior.reduce(0.0) { $0 + $1.weight * $1.reps }
              Text((delta < 0 ? "−" : "+") + Format.grouped(delta) + " lb vs last time").foregroundStyle(Theme.muted)
            }
          }
        }
      }
    }.font(.subheadline)
  }
}
