import Foundation

struct NamedSwap: Codable, Hashable, Identifiable {
  var id: String
  var name: String
}

struct WorkoutSet: Codable, Identifiable, Hashable {
  var id: String
  var setIndex: Int
  var weightLb: Double?
  var reps: Double?
  var durationSec: Double?
  var note: String?
  var isPr: Bool
  var prKind: String?
  var loggedAt: String?
  var label: String
  var migrated: Bool? = nil
  var skipped: Bool? = nil
  var place: String? = nil
}

struct PriorSet: Codable, Hashable {
  var index: Int
  var weight: Double
  var reps: Double
}

struct SessionExercise: Codable, Identifiable, Hashable {
  var id: String
  var exerciseId: String
  var name: String
  var patternLabel: String
  var muscles: String
  var sortOrder: Int
  var isCardio: Bool
  var setsPlanned: Int
  var repsLabel: String
  var repCount: Double
  var measure: String
  var perSide: Bool
  var notes: String?
  var cardioMin: Double?
  var lastTime: String
  var lastWeightLb: Double?
  var prLine: String
  var supersetGroup: String? = nil
  var supersetOrder: Int? = nil
  var skipped: Bool? = nil
  var swaps: [NamedSwap]
  var sets: [WorkoutSet]
  var hint: ExerciseHint? = nil
  var machine: MachineSetup? = nil
  var previous: [PriorSet]? = nil

  var stepSize: Int { max(1, UserDefaults.standard.object(forKey: "step." + exerciseId) as? Int ?? 5) }
  var restSeconds: Int { UserDefaults.standard.integer(forKey: "rest." + exerciseId) }

  func preceding(_ target: WorkoutSet) -> WorkoutSet? {
    sets.filter { $0.setIndex < target.setIndex && $0.loggedAt != nil && $0.skipped != true }
      .max { $0.setIndex < $1.setIndex }
  }
}

struct MachineSetup: Codable, Hashable {
  var exerciseId: String
  var seat: String?
  var pad: String?
  var handle: String?
  var pin: String?
  var note: String?
  var line: String
}

struct CoverageGroup: Codable, Hashable, Identifiable {
  var muscle: String
  var label: String
  var sets: Double
  var minSets: Double
  var maxSets: Double
  var behind: Bool
  var daysSince: Int?
  var sessionSets: Double? = nil
  var id: String { muscle }
}

struct CatchupOffer: Codable, Identifiable, Hashable {
  var id: String
  var dayId: String
  var dayName: String
  var muscle: String
  var label: String
  var exerciseId: String
  var exerciseName: String
  var sets: Int
}

struct Coverage: Codable {
  var weekStart: String
  var groups: [CoverageGroup]
  var catchups: [CatchupOffer]? = nil
}

struct ExerciseHint: Codable, Hashable {
  var kind: String
  var label: String
  var reason: String
  var weightLb: Double?
  var swapExerciseId: String?
  var swapName: String?
}

struct WorkoutSession: Codable, Identifiable, Hashable {
  var id: String
  var dayId: String?
  var name: String
  var startedAt: String
  var completedAt: String?
  var weekStart: String
  var rampNote: String?
  var exercises: [SessionExercise]
  var glucose: WorkoutGlucose?
  var place: String? = nil
  var backHurting: Bool? = nil
  var backFeel: String? = nil
  var quick: Bool? = nil

  var isLocal: Bool { id.hasPrefix("local-") }

  func currentSet() -> (exercise: SessionExercise, set: WorkoutSet)? {
    for exercise in exercises where exercise.skipped != true {
      if let set = exercise.sets.first(where: { $0.loggedAt == nil && $0.skipped != true }) {
        return (exercise, set)
      }
    }
    return nil
  }
}

struct ProgramExercise: Codable, Identifiable, Hashable {
  var programExerciseId: Int
  var exerciseId: String
  var name: String
  var patternLabel: String
  var muscles: String
  var sortOrder: Int
  var sets: Int
  var repsLabel: String
  var repCount: Double
  var measure: String
  var perSide: Bool
  var notes: String?
  var isCardio: Bool
  var cardioMin: Double?
  var supersetGroup: String? = nil
  var supersetOrder: Int? = nil
  var swaps: [NamedSwap]
  var lastWeightLb: Double?
  var homeAlternate: HomeAlternate? = nil
  var id: String { exerciseId + "-\(programExerciseId)" }
}

struct HomeAlternate: Codable, Hashable {
  var exerciseId: String
  var name: String
  var sets: Int
  var repsLabel: String
  var repCount: Double
  var perSide: Bool
  var detail: String?
  var measure: String
  var isCardio: Bool
  var cardioMin: Double?
}

struct ProgramDay: Codable, Identifiable, Hashable {
  var id: String
  var name: String
  var summary: String
  var sortOrder: Int
  var exercises: [ProgramExercise]
}

struct Program: Codable {
  var days: [ProgramDay]
}

struct DayPlan: Codable, Identifiable, Hashable {
  var id: String
  var name: String
  var summary: String
  var status: String
  var suggested: Bool
  var doneWeekday: String?
  var sessionId: String?
  var place: String? = nil
  var exercises: [DayExercise]
}

struct DayExercise: Codable, Hashable {
  var name: String
  var detail: String
  var isCardio: Bool
  var homeName: String? = nil
  var homeDetail: String? = nil
}

struct WeekPlan: Codable {
  var weekStart: String
  var weekEnd: String
  var rangeLabel: String
  var doneCount: Int
  var total: Int
  var rampNote: String?
  var days: [DayPlan]
}

struct Macros: Codable, Hashable {
  var calories: Double
  var protein: Double
  var carbs: Double
  var fat: Double
}

struct Meal: Codable, Identifiable, Hashable {
  var id: String
  var name: String
  var calories: Double
  var protein: Double
  var carbs: Double
  var fat: Double
  var note: String?
  var photo: String?
  var loggedAt: String
  var timeLabel: String
  var date: String
  var glucose: MealGlucose?
}

struct Favorite: Codable, Identifiable, Hashable {
  var id: String
  var name: String
  var calories: Double
  var protein: Double
  var carbs: Double
  var fat: Double
  var note: String?
}

struct TodaySuggestion: Codable, Hashable {
  var dayId: String
  var name: String
  var status: String
  var sessionId: String?
  var rampNote: String?
  var summary: String
  var place: String? = nil
  var lines: [String]
  var completedToday: Bool = false
  var prCount: Int = 0
  var setCount: Int = 0
  var resultLine: String = ""
  var glucose: WorkoutGlucose?

  enum CodingKeys: String, CodingKey {
    case dayId, name, status, sessionId, rampNote, summary, place, lines
    case completedToday, prCount, setCount, resultLine, glucose
  }

  init(from decoder: Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    dayId = try container.decode(String.self, forKey: .dayId)
    name = try container.decode(String.self, forKey: .name)
    status = try container.decode(String.self, forKey: .status)
    sessionId = try container.decodeIfPresent(String.self, forKey: .sessionId)
    rampNote = try container.decodeIfPresent(String.self, forKey: .rampNote)
    summary = try container.decode(String.self, forKey: .summary)
    place = try container.decodeIfPresent(String.self, forKey: .place)
    lines = try container.decodeIfPresent([String].self, forKey: .lines) ?? []
    completedToday = try container.decodeIfPresent(Bool.self, forKey: .completedToday) ?? false
    prCount = try container.decodeIfPresent(Int.self, forKey: .prCount) ?? 0
    setCount = try container.decodeIfPresent(Int.self, forKey: .setCount) ?? 0
    resultLine = try container.decodeIfPresent(String.self, forKey: .resultLine) ?? ""
    glucose = try container.decodeIfPresent(WorkoutGlucose.self, forKey: .glucose)
  }

  func encode(to encoder: Encoder) throws {
    var container = encoder.container(keyedBy: CodingKeys.self)
    try container.encode(dayId, forKey: .dayId)
    try container.encode(name, forKey: .name)
    try container.encode(status, forKey: .status)
    try container.encodeIfPresent(sessionId, forKey: .sessionId)
    try container.encodeIfPresent(rampNote, forKey: .rampNote)
    try container.encode(summary, forKey: .summary)
    try container.encodeIfPresent(place, forKey: .place)
    try container.encode(lines, forKey: .lines)
    try container.encode(completedToday, forKey: .completedToday)
    try container.encode(prCount, forKey: .prCount)
    try container.encode(setCount, forKey: .setCount)
    try container.encode(resultLine, forKey: .resultLine)
    try container.encodeIfPresent(glucose, forKey: .glucose)
  }
}

struct WorkoutGlucosePoint: Codable, Hashable {
  var minute: Double
  var mgdl: Int
}

struct WorkoutGlucose: Codable, Hashable {
  var inProgress: Bool
  var unavailable: Bool
  var startMgdl: Int?
  var endMgdl: Int?
  var averageMgdl: Int?
  var lowDuringMgdl: Int?
  var lowAfterMgdl: Int?
  var workoutMinutes: Double
  var windowMinutes: Double
  var points: [WorkoutGlucosePoint]
}

struct MealGlucosePoint: Codable, Hashable {
  var minute: Double
  var mgdl: Int
}

struct MealGlucose: Codable, Hashable {
  var inProgress: Bool
  var unavailable: Bool
  var atMgdl: Int?
  var peakMgdl: Int?
  var peakMinute: Int?
  var riseMgdl: Int?
  var lowAfterMgdl: Int?
  var points: [MealGlucosePoint]
}

struct DayGlucosePoint: Codable, Hashable {
  var minute: Double
  var mgdl: Int
}

struct DayMarker: Codable, Hashable, Identifiable {
  var id: String
  var kind: String
  var name: String
  var minute: Double
  var mgdl: Int?
  var calories: Double?
  var protein: Double?
  var carbs: Double?
  var fat: Double?
}

struct MoveMenuItem: Codable, Hashable, Identifiable {
  var routineId: String
  var title: String
  var detail: String
  var summary: String?
  var state: String
  var sessionId: String?
  var id: String { routineId }
}

struct MoveDay: Codable, Hashable {
  var date: String
  var breaks: [MoveMenuItem]
  var evening: [MoveMenuItem]
  var middayOptional: Bool?
  var weekLine: String
  var moveLine: String
  var swingSets: Int
  var eveningAlternate: EveningChoice?
}

struct EveningChoice: Codable, Hashable {
  var routineId: String
  var title: String
}

struct CatalogMove: Codable, Hashable, Identifiable {
  var id: String
  var name: String
  var kind: String
  var perSide: Bool
  var sets: Int
  var targetReps: Double?
  var durationSec: Int?
  var weightLb: Double?
  var restSec: Int?
  var note: String?
}

struct MoveRoutine: Codable, Hashable, Identifiable {
  var id: String
  var title: String
  var kind: String
  var detail: String
  var moves: [CatalogMove]
}

struct MoveCatalog: Codable, Hashable {
  var routines: [MoveRoutine]
  var switchSidesSec: Int
}

struct DayGlucose: Codable, Hashable {
  var unavailable: Bool
  var spanMinutes: Double
  var points: [DayGlucosePoint]
  var markers: [DayMarker]
}

struct MoveSummary: Codable, Hashable {
  var line: String
  var weekLine: String
}

struct Today: Codable {
  var date: String
  var dateLabel: String
  var greeting: String
  var targets: Targets?
  var totals: Macros?
  var left: Macros?
  var meals: [Meal]?
  var glucoseDay: DayGlucose?
  var move: MoveSummary?
  var suggestion: TodaySuggestion?
  var weekDone: Int
  var weekTotal: Int
  var dayNote: String?
  var weekGoal: WeekGoal?
  var deload: DeloadStatus?

  struct Targets: Codable, Hashable {
    var calories: Double
    var protein: Double
    var carbs: Double
    var fat: Double
    var weightLb: Double
  }
}

struct WeekGoalWeek: Codable, Hashable, Identifiable {
  var weekStart: String
  var done: Int
  var target: Int
  var hit: Bool
  var id: String { weekStart }
}

struct WeekGoal: Codable, Hashable {
  var done: Int
  var target: Int
  var hit: Bool
  var weeks: [WeekGoalWeek]?
}

struct DeloadSuggestion: Codable, Hashable {
  var replaceWeek: String
}

struct DeloadStatus: Codable, Hashable {
  var weekStart: String
  var active: Bool
  var every: Int
  var banner: String?
  var suggestion: DeloadSuggestion?
}

struct BackExercise: Codable, Hashable {
  var exerciseId: String
  var name: String
  var loggedSets: Int
}

struct BackPrevious: Codable, Hashable {
  var id: String
  var date: String
  var name: String
  var feel: String
  var exercises: [BackExercise]
}

struct BackSession: Codable, Hashable, Identifiable {
  var id: String
  var date: String
  var name: String
  var feel: String
  var exercises: [BackExercise]
  var previous: BackPrevious?
}

struct BackWeek: Codable, Hashable, Identifiable {
  var weekStart: String
  var sessions: [BackSession]
  var id: String { weekStart }
}

struct BackTrend: Codable {
  var weeks: [BackWeek]
  var text: String
}

struct FoodDay: Codable {
  var date: String
  var today: String
  var nowTime: String
  var meals: [Meal]
  var favorites: [Favorite]
  var aiConfigured: Bool
  var totals: Macros?
  var targets: Macros?
  var left: Macros?
  var glucoseDay: DayGlucose?
}

struct MealEstimate: Codable {
  var name: String
  var calories: Double
  var protein: Double
  var carbs: Double
  var fat: Double
}

struct RampWeek: Codable, Hashable {
  var offset: Int
  var percent: Int
}

struct Ramp: Codable, Hashable {
  var startDate: String
  var weeks: [RampWeek]
}

struct Settings: Codable {
  var displayName: String
  var calories: Double
  var protein: Double
  var carbs: Double
  var fat: Double
  var weightLb: Double
  var ramp: Ramp
  var rampNote: String?
  var aiConfigured: Bool
  var samples: Bool
}

struct WeightPoint: Codable, Hashable, Identifiable {
  var date: String
  var weightLb: Double?
  var average: Double?
  var id: String { date }
}

struct WeightHint: Codable, Hashable {
  var tone: String
  var text: String
}

struct WeightChart: Codable {
  var target: Double
  var average: Double?
  var count: Int
  var change: Double?
  var hint: WeightHint
  var today: Double?
  var points: [WeightPoint]
}

struct HistoryItem: Codable, Identifiable, Hashable {
  var id: String
  var name: String
  var date: String
  var dateLabel: String
  var weekday: String
  var durationLabel: String
  var prCount: Int
  var finished: Bool
}

struct ExerciseHistory: Codable, Identifiable {
  var id: String
  var name: String
  var measure: String
  var best: Best?
  var chartLabel: String
  var series: [Point]
  var sessions: [Past]
  var swaps: [SwapNote]? = nil

  struct SwapNote: Codable, Hashable, Identifiable {
    var date: String
    var dateLabel: String
    var fromName: String
    var toName: String
    var id: String { date + fromName + toName }
  }

  struct Best: Codable {
    var label: String
    var e1rm: Double?
    var dateLabel: String
  }

  struct Point: Codable, Identifiable {
    var date: String
    var value: Double
    var label: String
    var id: String { date + label }
  }

  struct Past: Codable, Identifiable {
    var sessionId: String
    var dateLabel: String
    var workoutName: String
    var sets: [PastSet]
    var place: String? = nil
    var id: String { sessionId + dateLabel }
  }

  struct PastSet: Codable, Hashable {
    var label: String
    var isPr: Bool
  }
}

struct Glucose: Codable {
  var available: Bool
  var reason: String?
  var detail: String?
  var mgdl: Double?
  var arrow: String?
  var label: String?
  var at: String?
  var minutesAgo: Int?

  var shows: Bool { mgdl != nil && (available || reason == "stale") }

  var statusText: String {
    if available, let mgdl {
      let when = (minutesAgo ?? 0) == 0 ? "just now" : "\(minutesAgo ?? 0) min ago"
      return "\(Int(mgdl.rounded())) mg/dL · \(when)"
    }
    if reason == "stale", let mgdl {
      let when = (minutesAgo ?? 0) == 0 ? "just now" : "\(minutesAgo ?? 0) min ago"
      return "\(Int(mgdl.rounded())) mg/dL · \(when). Older than 15 minutes."
    }
    if reason == "not_configured" {
      let missing = detail ?? "NIGHTSCOUT_URL or NIGHTSCOUT_TOKEN"
      return missing.contains(" and ") ? "\(missing) aren't set on the server" : "\(missing) isn't set on the server"
    }
    if let reason, reason.hasPrefix("http_") { return "Nightscout returned HTTP \(reason.dropFirst("http_".count))" }
    if reason == "timeout" { return "Nightscout timed out" }
    if reason == "network" {
      return detail == nil ? "Couldn't reach Nightscout" : "Couldn't reach Nightscout (\(detail ?? ""))"
    }
    if reason == "bad_payload" { return "Nightscout's reply wasn't a reading" }
    return "Nightscout isn't available"
  }
}

struct SetDraft: Equatable {
  var weight: String
  var reps: String
  var minutes: String
  var note: String

  init(set: WorkoutSet, exercise: SessionExercise) {
    weight = Format.qty(set.weightLb)
    reps = Format.qty(set.reps)
    if exercise.isCardio {
      if let seconds = set.durationSec {
        minutes = Format.qty(seconds / 60)
      } else if let cardio = exercise.cardioMin {
        minutes = Format.qty(cardio)
      } else {
        minutes = ""
      }
    } else {
      minutes = ""
    }
    note = set.note ?? ""
  }
}

struct MealDraft: Codable, Equatable {
  var name: String
  var calories: String
  var protein: String
  var carbs: String
  var fat: String
  var note: String
  var photo: String?
  var date: String
  var time: String

  static let empty = MealDraft(name: "", calories: "", protein: "", carbs: "", fat: "", note: "", photo: nil, date: "", time: "")

  var payload: [String: AnyEncodable] {
    [
      "name": AnyEncodable(name),
      "calories": AnyEncodable(Double(calories) ?? 0),
      "protein": AnyEncodable(Double(protein) ?? 0),
      "carbs": AnyEncodable(Double(carbs) ?? 0),
      "fat": AnyEncodable(Double(fat) ?? 0),
      "note": AnyEncodable(note),
      "photo": AnyEncodable(photo),
      "date": AnyEncodable(date),
      "time": AnyEncodable(time),
    ]
  }
}

struct RoundSetBody: Encodable {
  var id: String
  var weightLb: Double
  var reps: Double
}

struct AnyEncodable: Encodable {
  private let encodeFunc: (Encoder) throws -> Void
  init<T: Encodable>(_ value: T) { encodeFunc = value.encode }
  func encode(to encoder: Encoder) throws { try encodeFunc(encoder) }
}

struct LoginResponse: Codable {
  var ok: Bool
  var token: String
}

struct DayNoteResponse: Codable {
  var date: String
  var note: String?
}

struct LoggedMoveSession: Codable { var id: String }

struct OkResponse: Codable {
  var ok: Bool
}

struct SteadyCredential: Codable, Identifiable, Hashable {
  var id: String
  var name: String
  var createdAt: String
  var lastUsedAt: String?
}

struct SteadyConnections: Codable {
  var tokens: [SteadyCredential]
  var connections: [SteadyCredential]
}

struct CreatedSteadyToken: Codable {
  var id: String
  var name: String
  var token: String
  var createdAt: String
}

struct CreatedTokenResponse: Codable {
  var token: CreatedSteadyToken
}

struct APIErrorBody: Codable {
  var error: String?
}
