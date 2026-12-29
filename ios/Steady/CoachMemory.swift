import Foundation

struct CoachFocus: Codable, Equatable {
  var week: String
  var action: String
  var outcome = ""
  var reflection = ""

  var record: String {
    ["Week of " + week, action, outcome, reflection].filter { !$0.isEmpty }.joined(separator: " · ")
  }

  static func read(_ data: Data) -> [CoachFocus] {
    (try? JSONDecoder().decode([CoachFocus].self, from: data)) ?? []
  }

  static func saving(_ focus: CoachFocus, in data: Data) -> Data {
    let others = read(data).filter { $0.week != focus.week }
    let updated = focus.action.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? others : [focus] + others
    return (try? JSONEncoder().encode(Array(updated.sorted { $0.week > $1.week }.prefix(8)))) ?? data
  }
}

struct LiftLog: Equatable {
  let date: String
  let session: String
  let exercise: String
  let name: String
  let place: String
  let sets: [WorkoutSet]

  var line: String {
    let values = sets.prefix(8).map { Format.performance(weight: $0.weightLb, reps: $0.reps, measure: "reps", perSide: false) }
    return date + " · " + name + " · " + place + " · " + values.joined(separator: ", ")
  }

  static func extract(_ workout: WorkoutSession, date: String) -> [LiftLog] {
    guard workout.completedAt != nil else { return [] }
    return workout.exercises.compactMap { lift in
      guard lift.skipped != true, !lift.isCardio, lift.measure == "reps", !lift.perSide else { return nil }
      let sets = CoachFacts.logged(lift.sets).filter { ($0.reps ?? 0) > 0 && ($0.weightLb ?? 0) > 0 }
      guard !sets.isEmpty else { return nil }
      let places = Set(sets.map { $0.place ?? workout.place ?? "unknown" })
      guard places.count == 1, let place = places.first else { return nil }
      return LiftLog(date: date, session: workout.id, exercise: lift.exerciseId, name: lift.name, place: place, sets: sets)
    }
  }

  func comparison(in logs: [LiftLog]) -> String? {
    guard place != "unknown", let load = sets.first?.weightLb,
          sets.allSatisfy({ $0.weightLb == load }),
          let prior = logs.first(where: { $0.exercise == exercise && $0.place == place && $0.date < date && $0.session != session }),
          prior.sets.count == sets.count, prior.sets.allSatisfy({ $0.weightLb == load }) else { return nil }
    let before = prior.sets.compactMap(\.reps).reduce(0,+)
    let after = sets.compactMap(\.reps).reduce(0,+)
    return "\(name) · \(Format.qty(load)) lb\n\(Format.qty(before)) → \(Format.qty(after)) reps across \(sets.count) logged sets\n\(prior.date) → \(date)"
  }

  static func context(_ logs: [LiftLog], question: String, preferred: Set<String>) -> String {
    let words = Set(question.lowercased().split { !$0.isLetter }.filter { $0.count >= 3 })
    func rank(_ lift: LiftLog) -> Int {
      let matches = lift.name.lowercased().split { !$0.isLetter }.filter { words.contains($0) }.count
      return 5 * matches + (preferred.contains(lift.exercise) ? 1 : 0)
    }
    var seen = Set<String>()
    let unique = logs.filter { seen.insert($0.exercise).inserted }.sorted { rank($0) > rank($1) }
    var lines: [String] = []
    for lift in unique.prefix(5) {
      lines.append(lift.line)
      if let prior = logs.first(where: { $0.exercise == lift.exercise && $0.place == lift.place && $0.date < lift.date }) {
        lines.append(prior.line)
      }
    }
    return lines.isEmpty ? "" : "Recent logged weighted sets (sample only):\n" + lines.joined(separator: "\n")
  }
}
