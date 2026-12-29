import Foundation
import SwiftUI

/// Nutrient amounts. `fiberG == nil` means the source did not list fiber. A listed 0 stays 0.
struct Nutrients: Hashable, Codable {
    var kcal: Double
    var proteinG: Double
    var carbsG: Double
    var fatG: Double
    var fiberG: Double?

    /// Present when a label used a phrase such as "<1" instead of a plain number.
    var amountLabels: [String: String] = [:]
    /// Fields that were present but could not be read. The rest of the label still loads.
    var missingFields: Set<String> = []

    init(kcal: Double, protein: Double, carbs: Double, fat: Double, fiber: Double?, amountLabels: [String: String] = [:], missingFields: Set<String> = []) {
        self.kcal = kcal
        self.proteinG = protein
        self.carbsG = carbs
        self.fatG = fat
        self.fiberG = fiber
        self.amountLabels = amountLabels
        self.missingFields = missingFields
    }

    func amountText(_ key: String, value: Double, unit: String) -> String {
        if missingFields.contains(key) { return "Check" }
        if let label = amountLabels[key] { return "\(label) \(unit)" }
        return "\(formatAmount(value)) \(unit)"
    }

    enum CodingKeys: String, CodingKey {
        case kcal
        case proteinG = "protein_g"
        case carbsG = "carbs_g"
        case fatG = "fat_g"
        case fiberG = "fiber_g"
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let kcalReading = LooseAmount.read(container, key: .kcal, nullIsMissing: true)
        let proteinReading = LooseAmount.read(container, key: .proteinG, nullIsMissing: true)
        let carbsReading = LooseAmount.read(container, key: .carbsG, nullIsMissing: true)
        let fatReading = LooseAmount.read(container, key: .fatG, nullIsMissing: true)
        let fiberReading = LooseAmount.read(container, key: .fiberG, nullIsMissing: false)
        kcal = kcalReading.value
        proteinG = proteinReading.value
        carbsG = carbsReading.value
        fatG = fatReading.value
        fiberG = fiberReading.unknown || fiberReading.missing ? nil : fiberReading.value
        var labels: [String: String] = [:]
        var missing: Set<String> = []
        for reading in [kcalReading, proteinReading, carbsReading, fatReading, fiberReading] {
            if let label = reading.label { labels[reading.key] = label }
            if reading.missing { missing.insert(reading.key) }
        }
        amountLabels = labels
        missingFields = missing
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(kcal, forKey: .kcal)
        try container.encode(proteinG, forKey: .proteinG)
        try container.encode(carbsG, forKey: .carbsG)
        try container.encode(fatG, forKey: .fatG)
        if let fiberG {
            try container.encode(fiberG, forKey: .fiberG)
        } else {
            try container.encodeNil(forKey: .fiberG)
        }
    }

    static let zero = Nutrients(kcal: 0, protein: 0, carbs: 0, fat: 0, fiber: 0)

    func scaled(by factor: Double) -> Nutrients {
        Nutrients(
            kcal: round1(kcal * factor),
            protein: round1(proteinG * factor),
            carbs: round1(carbsG * factor),
            fat: round1(fatG * factor),
            fiber: fiberG.map { round1($0 * factor) }
        )
    }
}

struct NutrientTotal: Hashable, Codable {
    var kcal: Double
    var proteinG: Double
    var carbsG: Double
    var fatG: Double
    var fiberG: Double?
    var fiberUnknown: Bool

    enum CodingKeys: String, CodingKey {
        case kcal
        case proteinG = "protein_g"
        case carbsG = "carbs_g"
        case fatG = "fat_g"
        case fiberG = "fiber_g"
        case fiberUnknown = "fiber_unknown"
    }

    init(kcal: Double, proteinG: Double, carbsG: Double, fatG: Double, fiberG: Double?, fiberUnknown: Bool) {
        self.kcal = kcal
        self.proteinG = proteinG
        self.carbsG = carbsG
        self.fatG = fatG
        self.fiberG = fiberG
        self.fiberUnknown = fiberUnknown
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        kcal = try container.decode(Double.self, forKey: .kcal)
        proteinG = try container.decode(Double.self, forKey: .proteinG)
        carbsG = try container.decode(Double.self, forKey: .carbsG)
        fatG = try container.decode(Double.self, forKey: .fatG)
        fiberG = try container.decodeIfPresent(Double.self, forKey: .fiberG)
        fiberUnknown = try container.decodeIfPresent(Bool.self, forKey: .fiberUnknown) ?? false
    }

    var nutrients: Nutrients {
        Nutrients(kcal: kcal, protein: proteinG, carbs: carbsG, fat: fatG, fiber: fiberG)
    }

    func scaled(by factor: Double) -> NutrientTotal {
        let next = nutrients.scaled(by: factor)
        return NutrientTotal(
            kcal: next.kcal,
            proteinG: next.proteinG,
            carbsG: next.carbsG,
            fatG: next.fatG,
            fiberG: next.fiberG,
            fiberUnknown: fiberUnknown
        )
    }

    static let zero = NutrientTotal(kcal: 0, proteinG: 0, carbsG: 0, fatG: 0, fiberG: 0, fiberUnknown: false)

    /// Matches the server: null fiber is unknown, never zero. `fiberG` is null only when every item is unknown.
    static func summing(_ items: [Nutrients]) -> NutrientTotal {
        var kcal = 0.0
        var protein = 0.0
        var carbs = 0.0
        var fat = 0.0
        var fiber = 0.0
        var knownFiber = false
        var fiberUnknown = false
        for item in items {
            kcal += item.kcal
            protein += item.proteinG
            carbs += item.carbsG
            fat += item.fatG
            if let listed = item.fiberG {
                knownFiber = true
                fiber += listed
            } else {
                fiberUnknown = true
            }
        }
        let fiberG: Double? = knownFiber ? round1(fiber) : (fiberUnknown ? nil : 0)
        return NutrientTotal(
            kcal: round1(kcal),
            proteinG: round1(protein),
            carbsG: round1(carbs),
            fatG: round1(fat),
            fiberG: fiberG,
            fiberUnknown: fiberUnknown
        )
    }
}

func round1(_ value: Double) -> Double {
    (value * 10).rounded() / 10
}

func formatInt(_ value: Double) -> String {
    Int(value.rounded()).formatted(.number.grouping(.automatic))
}

/// An estimate or recipe-helper row with grams but every macro at 0. Label, barcode, and USDA zeros are real foods.
func nutritionIsMissing(grams: Double, nutrients: Nutrients, fromEstimate: Bool) -> Bool {
    guard fromEstimate, grams > 0 else { return false }
    return nutrients.kcal == 0 && nutrients.proteinG == 0 && nutrients.carbsG == 0 && nutrients.fatG == 0
}

/// First search hit that has a per-100 g basis, scaled to `grams`. Unknown fiber stays nil.
func nutritionFromFoodSearch(grams: Double, hits: [FoodHit]) -> (nutrients: Nutrients, hit: FoodHit)? {
    guard grams > 0, let hit = hits.first(where: { $0.per100g != nil }), let per100 = hit.per100g else { return nil }
    return (per100.scaled(by: grams / 100), hit)
}

func formatAmount(_ value: Double) -> String {
    let shown = round1(value)
    if shown == shown.rounded() { return formatInt(shown) }
    return String(format: "%.1f", shown)
}

/// A nutrition-label amount. Numbers pass through. Phrases such as "<1g" and "trace" do not fail the label.
struct LooseAmount {
    var key: String
    var value: Double
    var label: String?
    var missing: Bool
    var unknown: Bool

    static func read(_ container: KeyedDecodingContainer<Nutrients.CodingKeys>, key: Nutrients.CodingKeys, nullIsMissing: Bool) -> LooseAmount {
        let name = key.rawValue
        guard container.contains(key) else {
            return LooseAmount(key: name, value: 0, label: nil, missing: nullIsMissing, unknown: !nullIsMissing)
        }
        if (try? container.decodeNil(forKey: key)) == true {
            return LooseAmount(key: name, value: 0, label: nil, missing: nullIsMissing, unknown: !nullIsMissing)
        }
        if let number = try? container.decode(Double.self, forKey: key) {
            return LooseAmount(key: name, value: round1(number), label: nil, missing: false, unknown: false)
        }
        if let text = try? container.decode(String.self, forKey: key) {
            return parse(text, key: name, nullIsMissing: nullIsMissing)
        }
        return LooseAmount(key: name, value: 0, label: nil, missing: true, unknown: false)
    }

    static func parse(_ raw: String, key: String, nullIsMissing: Bool) -> LooseAmount {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if text.isEmpty {
            return LooseAmount(key: key, value: 0, label: nil, missing: true, unknown: false)
        }
        if text == "trace" {
            return LooseAmount(key: key, value: 0, label: "trace", missing: false, unknown: false)
        }
        if text.hasSuffix("kcal") { text.removeLast(4) }
        else if text.hasSuffix("grams") { text.removeLast(5) }
        else if text.hasSuffix("gram") { text.removeLast(4) }
        else if text.hasSuffix("g") { text.removeLast(1) }
        text = text.replacingOccurrences(of: " ", with: "")
        if text.hasPrefix("<") {
            let rest = String(text.dropFirst())
            if rest == "1" || rest == "1.0" {
                return LooseAmount(key: key, value: 0.5, label: "<1", missing: false, unknown: false)
            }
            if rest == "0.5" {
                return LooseAmount(key: key, value: 0, label: "<0.5", missing: false, unknown: false)
            }
            if let number = Double(rest), number >= 0, number <= 20_000 {
                return LooseAmount(key: key, value: round1(number), label: "<\(formatAmount(number))", missing: false, unknown: false)
            }
            return LooseAmount(key: key, value: 0, label: nil, missing: true, unknown: false)
        }
        if let number = Double(text), number >= 0, number <= 20_000 {
            return LooseAmount(key: key, value: round1(number), label: nil, missing: false, unknown: false)
        }
        _ = nullIsMissing
        return LooseAmount(key: key, value: 0, label: nil, missing: true, unknown: false)
    }
}

func formatGrams(_ value: Double) -> String {
    String(format: "%.1f", value)
}

func fiberText(_ value: Double?) -> String {
    guard let value else { return "not listed" }
    return formatGrams(value)
}

enum FoodUnit: String, CaseIterable, Identifiable, Codable {
    case grams
    case ounces
    case cups
    case tablespoons
    case teaspoons
    case pieces

    var id: String { rawValue }

    var label: String {
        switch self {
        case .grams: "g"
        case .ounces: "oz"
        case .cups: "cup"
        case .tablespoons: "tbsp"
        case .teaspoons: "tsp"
        case .pieces: "piece"
        }
    }

    var preferenceLabel: String { label }

    static var preferences: [FoodUnit] {
        [.grams, .ounces, .cups, .tablespoons, .teaspoons]
    }

    func step(grams: Double) -> Double {
        switch self {
        case .grams: grams <= 40 ? 5 : 10
        case .ounces: 0.5
        case .cups: 0.25
        case .tablespoons, .teaspoons, .pieces: 1
        }
    }
}

struct FoodMeasure {
    var gramsPerCup: Double?
    var gramsPerPiece: Double?

    func grams(per unit: FoodUnit) -> Double {
        switch unit {
        case .grams: 1
        case .ounces: 28.35
        case .cups: gramsPerCup ?? 240
        case .tablespoons: (gramsPerCup ?? 240) / 16
        case .teaspoons: (gramsPerCup ?? 240) / 48
        case .pieces: gramsPerPiece ?? 100
        }
    }

    var availableUnits: [FoodUnit] {
        FoodUnit.allCases.filter { $0 != .pieces || gramsPerPiece != nil }
    }
}

func foodEmoji(_ name: String) -> String? {
    let n = name.lowercased()
    let table: [(String, String)] = [
        ("salmon", "🐟"), ("rice", "🍚"), ("avocado", "🥑"), ("sauce", "🏷️"),
        ("chicken", "🍗"), ("bean", "🥫"), ("broccoli", "🥦"), ("oil", "🍃"),
        ("lemon", "🍋"), ("spinach", "🥬"), ("feta", "🧀"), ("cheese", "🧀"),
        ("garlic", "🧄"), ("cucumber", "🥒"), ("yogurt", "🥛"), ("granola", "🥣"),
        ("oat", "🥣"), ("raspberry", "🍓"), ("berry", "🍓"), ("banana", "🍌"),
        ("almond", "🌰"), ("toast", "🍞"), ("bread", "🍞"), ("hummus", "🥙"),
        ("soup", "🥣"), ("pizza", "🍕"), ("burrito", "🌯"), ("sandwich", "🥪"),
        ("salad", "🥗"), ("lentil", "🥣"),
    ]
    return table.first { n.contains($0.0) }?.1
}

/// A short title from the heaviest ingredients, such as "Oats, milk and egg".
func suggestedRecipeTitle(namesAndGrams: [(name: String, grams: Double)]) -> String {
    let top = namesAndGrams
        .filter { !$0.name.trimmingCharacters(in: .whitespaces).isEmpty }
        .sorted { $0.grams > $1.grams }
        .prefix(3)
    let words = top.map { ingredientLead(shortFoodName($0.name)) }
    func phrase(_ raw: String, lead: Bool) -> String {
        guard let first = raw.first else { return raw }
        let rest = raw.dropFirst()
        return (lead ? String(first).uppercased() : String(first).lowercased()) + rest
    }
    switch words.count {
    case 0: return ""
    case 1: return phrase(words[0], lead: true)
    case 2: return "\(phrase(words[0], lead: true)) and \(phrase(words[1], lead: false))"
    default: return "\(phrase(words[0], lead: true)), \(phrase(words[1], lead: false)) and \(phrase(words[2], lead: false))"
    }
}

func ingredientLead(_ name: String) -> String {
    let head = name.split(separator: ",").first.map(String.init) ?? name
    return head.trimmingCharacters(in: .whitespaces)
}

/// A dish name from a typed description or an estimate, such as "Turkey chili with cheddar".
/// Quantities and filler words are dropped, and the result stays within about 40 characters.
func shortFoodName(_ raw: String) -> String {
    let clauses = foodClauses(raw)
    var kept: [String] = []
    for clause in clauses {
        let words = clause.split(whereSeparator: \.isWhitespace).map(String.init).filter { token in
            let bare = token.lowercased().trimmingCharacters(in: .punctuationCharacters)
            if bare.isEmpty { return false }
            if foodFillers.contains(bare) || foodQuantities.contains(bare) || foodModifiers.contains(bare) { return false }
            if isFoodQuantity(bare) { return false }
            return true
        }
        let phrase = words.joined(separator: " ")
        if !phrase.isEmpty { kept.append(phrase) }
    }
    let joined: String
    if kept.isEmpty {
        joined = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    } else if kept.count == 1 {
        joined = kept[0]
    } else if kept.count == 2 {
        joined = "\(kept[0]) with \(kept[1])"
    } else {
        let tail = kept.dropFirst().dropLast().joined(separator: ", ")
        let last = kept.last ?? ""
        joined = tail.isEmpty ? "\(kept[0]) with \(last)" : "\(kept[0]) with \(tail) and \(last)"
    }
    return clipFoodName(capitalizeFood(joined))
}

private let foodFillers: Set<String> = [
    "a", "an", "the", "about", "around", "approximately", "approx", "plus", "of", "some", "just", "extra",
    "leftover", "roughly", "maybe", "and", "or", "to", "for", "in", "on",
]
private let foodQuantities: Set<String> = [
    "handful", "handfuls", "splash", "splashes", "glug", "glugs", "pinch", "pinches", "dash", "dashes",
    "cup", "cups", "tbsp", "tbsps", "tablespoon", "tablespoons", "tsp", "tsps", "teaspoon", "teaspoons",
    "oz", "ounce", "ounces", "g", "gram", "grams", "kg", "lb", "lbs", "pound", "pounds",
    "piece", "pieces", "serving", "servings", "bowl", "bowls", "slice", "slices", "plate", "plates",
    "jar", "jars", "ml", "l",
]
private let foodModifiers: Set<String> = [
    "cooked", "raw", "sliced", "chopped", "diced", "fresh", "dried", "dry", "roasted", "grilled",
    "baked", "steamed", "boiled", "fried", "shredded", "crumbled", "minced", "ground", "whole",
]

private func foodClauses(_ text: String) -> [String] {
    var marked = text
    for separator in [",", ";", " plus ", " along with ", " with a ", " with some "] {
        marked = replacingFoodSeparator(marked, separator)
    }
    return marked
        .split(separator: "\n")
        .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        .filter { !$0.isEmpty }
}

private func replacingFoodSeparator(_ text: String, _ separator: String) -> String {
    var result = text
    let needle = separator.lowercased()
    var lower = result.lowercased()
    while let range = lower.range(of: needle) {
        let startOffset = lower.distance(from: lower.startIndex, to: range.lowerBound)
        guard let start = result.index(result.startIndex, offsetBy: startOffset, limitedBy: result.endIndex),
              let end = result.index(start, offsetBy: needle.count, limitedBy: result.endIndex) else { break }
        result.replaceSubrange(start..<end, with: "\n")
        lower = result.lowercased()
    }
    return result
}

private func isFoodQuantity(_ token: String) -> Bool {
    let body = token.trimmingCharacters(in: .punctuationCharacters)
    if body.isEmpty { return true }
    let digits = CharacterSet.decimalDigits.union(CharacterSet(charactersIn: "./"))
    if body.unicodeScalars.allSatisfy({ digits.contains($0) }) { return true }
    let stripped = body.unicodeScalars.drop { digits.contains($0) }
    let rest = String(String.UnicodeScalarView(stripped)).lowercased()
    return foodQuantities.contains(rest)
}

func capitalizeFood(_ text: String) -> String {
    let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
    guard let first = trimmed.first else { return "" }
    return String(first).uppercased() + trimmed.dropFirst()
}

private func clipFoodName(_ text: String) -> String {
    let limit = 40
    guard text.count > limit else { return text }
    let end = text.index(text.startIndex, offsetBy: limit)
    let prefix = text[..<end]
    if let space = prefix.lastIndex(of: " "), text.distance(from: text.startIndex, to: space) >= 12 {
        return String(prefix[..<space])
    }
    return String(prefix).trimmingCharacters(in: .whitespaces)
}

func isGeneratedRecipeTitle(_ name: String) -> Bool {
    let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
    return trimmed.isEmpty || trimmed.localizedCaseInsensitiveContains("(from helper)")
}

func foodUnit(from label: String?) -> FoodUnit? {
    guard let label else { return nil }
    switch label.lowercased() {
    case "g", "gram", "grams": return .grams
    case "oz", "ounce", "ounces": return .ounces
    case "cup", "cups": return .cups
    case "tbsp", "tbsps", "tablespoon", "tablespoons": return .tablespoons
    case "tsp", "tsps", "teaspoon", "teaspoons": return .teaspoons
    case "piece", "pieces", "clove", "cloves": return .pieces
    default: return nil
    }
}

func foodMeasure(for name: String) -> FoodMeasure {
    let n = name.lowercased()
    let cups: [(String, Double, Double?)] = [
        ("salmon", 140, 130),
        ("brown rice, cooked", 158, nil),
        ("white rice", 158, nil),
        ("quinoa", 185, nil),
        ("avocado", 150, 136),
        ("teriyaki", 255, nil),
        ("broth", 240, nil),
        ("stock", 240, nil),
        ("wine", 240, nil),
        ("barley", 200, nil),
        ("chicken", 140, 200),
        ("brown rice, dry", 185, nil),
        ("black bean", 172, nil),
        ("broccoli", 91, nil),
        ("olive oil", 216, nil),
        ("oil", 216, nil),
        ("lemon", 244, 45),
        ("spinach", 30, nil),
        ("feta", 150, nil),
        ("garlic", 136, 3),
        ("cucumber", 104, 200),
        ("granola", 120, nil),
        ("rolled oat", 90, nil),
        ("oats", 90, nil),
        ("banana", 225, nil),
        ("yogurt", 245, nil),
        ("peanut", 256, nil),
        ("almond butter", 256, nil),
        ("syrup", 320, nil),
        ("waffle", 120, 38),
    ]
    if let match = cups.first(where: { n.contains($0.0) }) {
        return FoodMeasure(gramsPerCup: match.1, gramsPerPiece: match.2)
    }
    return FoodMeasure(gramsPerCup: 240, gramsPerPiece: nil)
}

enum MealSlot: String, CaseIterable, Identifiable {
    case breakfast
    case lunch
    case snack
    case dinner

    var id: String { rawValue }
    var title: String {
        switch self {
        case .breakfast: "Breakfast"
        case .lunch: "Lunch"
        case .snack: "Snack"
        case .dinner: "Dinner"
        }
    }

    var time: String {
        switch self {
        case .breakfast: "08:00"
        case .lunch: "12:30"
        case .snack: "15:30"
        case .dinner: "18:30"
        }
    }

    static func current(date: Date = Date(), calendar: Calendar = .current) -> MealSlot {
        let hour = calendar.component(.hour, from: date)
        let minute = calendar.component(.minute, from: date)
        return slot(for: String(format: "%02d:%02d", hour, minute))
    }

    /// Shared by Quick add and the Log tab.
    /// Before 10:30 breakfast, 10:30–15:00 lunch, 15:00–17:00 snack, 17:00 onward dinner.
    static func slot(for time: String) -> MealSlot {
        let parts = time.split(separator: ":")
        let minutes = (Int(parts.first ?? "0") ?? 0) * 60 + (Int(parts.dropFirst().first ?? "0") ?? 0)
        switch minutes {
        case ..<630: return .breakfast
        case ..<900: return .lunch
        case ..<1020: return .snack
        default: return .dinner
        }
    }
}

/// Where the Log composer is in the send flow.
enum ComposerPhase {
    case compose
    case sent
    case results
}

/// Snapshot-only sheet drawn on top of Log. Real sheets use SwiftUI presentation.
enum LogPreviewSheet {
    case when
    case scan
    case search
}

/// Labels for the Log composer button and the note sent with an estimate.
enum ComposerPrompt {
    static func primary(photos: Int, hasNote: Bool, exactCount: Int, meal: String) -> String {
        if photos > 0 || hasNote {
            return "Analyze \(described(photos: photos, hasNote: hasNote, yourNote: false))"
        }
        if exactCount > 0 {
            return "Log \(countPhrase(exactCount, singular: "item", plural: "items")) to \(meal)"
        }
        return "Analyze"
    }

    static func sentCaption(photos: Int, hasNote: Bool, exactCount: Int) -> String {
        var line = "Sent to abbl AI: \(described(photos: photos, hasNote: hasNote, yourNote: true))"
        if exactCount > 0 {
            line += " · \(countPhrase(exactCount, singular: "exact item", plural: "exact items")) kept as is"
        }
        return line
    }

    /// Names of exact items go in the note so the estimate does not count them again.
    static func context(note: String, exactNames: [String]) -> String? {
        var lines: [String] = []
        let trimmed = note.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty { lines.append(trimmed) }
        if !exactNames.isEmpty {
            lines.append("Already logged exactly, do not include again or change amounts: \(exactNames.joined(separator: ", ")).")
        }
        return lines.isEmpty ? nil : lines.joined(separator: "\n")
    }

    static func described(photos: Int, hasNote: Bool, yourNote: Bool) -> String {
        var parts: [String] = []
        if photos > 0 { parts.append(countPhrase(photos, singular: "photo", plural: "photos")) }
        if hasNote { parts.append(yourNote ? "your note" : "note") }
        return parts.isEmpty ? "note" : parts.joined(separator: " + ")
    }

    private static func countPhrase(_ count: Int, singular: String, plural: String) -> String {
        "\(count) \(count == 1 ? singular : plural)"
    }
}

enum Tab: String, CaseIterable, Identifiable {
    case today
    case log
    case recipes
    case me

    var id: String { rawValue }
    var title: String {
        switch self {
        case .today: "Today"
        case .log: "Log"
        case .recipes: "Recipes"
        case .me: "Me"
        }
    }

    var symbol: String {
        switch self {
        case .today: "sun.max"
        case .log: "plus"
        case .recipes: "book"
        case .me: "person"
        }
    }
}

enum LogRoute: Hashable {
    case photos
    case review
    case label
    case barcode
    case helper
    case portion
}

enum RecipeRoute: Hashable {
    case builder
    case portion(String)
}

enum MeRoute: Hashable {
    case onboard
    case connectedTools
    case deletedMeals
}

enum Appearance: String, CaseIterable, Identifiable {
    case system
    case light
    case dark

    var id: String { rawValue }
    var title: String {
        switch self {
        case .system: "System"
        case .light: "Light"
        case .dark: "Dark"
        }
    }

    var scheme: ColorScheme? {
        switch self {
        case .system: nil
        case .light: .light
        case .dark: .dark
        }
    }
}

enum FoodScope: String, CaseIterable, Identifiable {
    case all
    case foods
    case restaurants

    var id: String { rawValue }
    var title: String {
        switch self {
        case .all: "All"
        case .foods: "Foods"
        case .restaurants: "Restaurants"
        }
    }
}

enum BodyMeasure: String, CaseIterable, Identifiable {
    case us
    case metric

    var id: String { rawValue }
    var title: String { self == .us ? "US" : "Metric" }
}

enum BodyUnits {
    static func pounds(fromKilograms kg: Double) -> Double { kg * 2.2046226218 }
    static func kilograms(fromPounds lb: Double) -> Double { lb / 2.2046226218 }

    static func inches(fromCentimeters cm: Double) -> Int {
        Int((cm / 2.54).rounded())
    }

    static func centimeters(fromInches inches: Int) -> Double {
        (Double(inches) * 2.54 * 10).rounded() / 10
    }

    static func feetAndInches(fromCentimeters cm: Double) -> (feet: Int, inches: Int) {
        let total = inches(fromCentimeters: cm)
        return (total / 12, total % 12)
    }
}

struct TargetProfile: Equatable, Codable {
    var sex: String = "female"
    var age: Int = 34
    var heightCm: Double = 168
    var weightKg: Double = 64
    var activity: String = "mostly seated"
    var goal: String = "maintain"

    static let activities: [(String, String)] = [
        ("mostly seated", "Mostly seated"),
        ("on my feet", "On my feet"),
        ("active", "Active"),
        ("very active", "Very active"),
    ]

    static let goals: [(String, String)] = [
        ("maintain", "Maintain"),
        ("lose gently", "Lose gently"),
        ("build muscle", "Build muscle"),
    ]

    static let sexes: [(String, String)] = [
        ("female", "Female"),
        ("male", "Male"),
    ]
}

/// The mockup's sample formula. Live suggestions come from the server.
func suggestSample(goal: String, activity: String) -> Nutrients {
    let base = goal == "lose gently" ? 1650.0 : goal == "build muscle" ? 2150.0 : 1900.0
    let adj = activity == "very active" ? 250.0 : activity == "on my feet" ? 100.0 : activity == "active" ? 150.0 : 0
    let kcal = Double(Int(((base + adj) / 50).rounded()) * 50)
    let protein = Double(Int(((kcal * 0.22) / 4 / 5).rounded()) * 5)
    let fat = Double(Int(((kcal * 0.3) / 9 / 5).rounded()) * 5)
    let carbs = Double(Int(((kcal - protein * 4 - fat * 9) / 4 / 5).rounded()) * 5)
    let fiber = Double(Int(((kcal / 1000) * 14).rounded()))
    return Nutrients(kcal: kcal, protein: protein, carbs: carbs, fat: fat, fiber: fiber)
}

func localDayString(_ date: Date = Date(), calendar: Calendar = .current) -> String {
    let formatter = DateFormatter()
    formatter.calendar = calendar
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.timeZone = calendar.timeZone
    formatter.dateFormat = "yyyy-MM-dd"
    return formatter.string(from: date)
}

func dayStamp(_ day: String, calendar: Calendar = .current) -> String {
    let formatter = DateFormatter()
    formatter.calendar = calendar
    formatter.locale = Locale(identifier: "en_US")
    formatter.timeZone = calendar.timeZone
    formatter.dateFormat = "EEE, MMM d"
    return formatter.string(from: dateFrom(day: day, time: "12:00", calendar: calendar))
}

func shortDayLabel(_ day: String, calendar: Calendar = .current) -> String {
    if day == localDayString(calendar: calendar) { return "Today" }
    if let yesterday = calendar.date(byAdding: .day, value: -1, to: Date()), day == localDayString(yesterday, calendar: calendar) {
        return "Yesterday"
    }
    let formatter = DateFormatter()
    formatter.calendar = calendar
    formatter.locale = Locale(identifier: "en_US")
    formatter.timeZone = calendar.timeZone
    formatter.dateFormat = "EEE, MMM d"
    return formatter.string(from: dateFrom(day: day, time: "12:00", calendar: calendar))
}

func longWeekday(_ date: Date = Date(), calendar: Calendar = .current) -> String {
    let formatter = DateFormatter()
    formatter.calendar = calendar
    formatter.locale = Locale(identifier: "en_US")
    formatter.timeZone = calendar.timeZone
    formatter.dateFormat = "EEEE, MMM d"
    return formatter.string(from: date)
}

func dateFrom(day: String, time: String, calendar: Calendar = .current) -> Date {
    let formatter = DateFormatter()
    formatter.calendar = calendar
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.timeZone = calendar.timeZone
    formatter.dateFormat = "yyyy-MM-dd HH:mm"
    return formatter.date(from: "\(day) \(time)") ?? Date()
}

/// Display form for a generated invite. The setup code is not run through this.
func normalizeInviteCode(_ raw: String) -> String {
    String(raw.uppercased().filter { $0.isLetter || $0.isNumber }.prefix(12))
}

/// Value sent to redeem. The server trims the setup code and compares it exactly,
/// so this keeps case, hyphens, and length.
func codeForRedeem(_ raw: String) -> String {
    raw.trimmingCharacters(in: .whitespacesAndNewlines)
}

func formatInviteCode(_ raw: String) -> String {
    let compact = normalizeInviteCode(raw)
    var groups: [String] = []
    var rest = compact[...]
    while !rest.isEmpty {
        groups.append(String(rest.prefix(4)))
        rest = rest.dropFirst(4)
    }
    return groups.joined(separator: "-")
}

func givenName(from email: String) -> String {
    let local = email.split(separator: "@").first.map(String.init) ?? "there"
    let word = local.split(separator: ".").first.map(String.init) ?? local
    let cleaned = word.filter { $0.isLetter || $0.isNumber }
    guard let first = cleaned.first else { return "there" }
    return String(first).uppercased() + cleaned.dropFirst().lowercased()
}

func familyDisplayName(email: String, admin: Bool) -> String {
    let local = email.split(separator: "@").first.map(String.init)?.lowercased() ?? email
    if local.hasPrefix("member"), let digit = local.last, digit.isNumber {
        return "Family member \(digit)"
    }
    let name = givenName(from: email)
    return admin ? "\(name) (admin)" : name
}

enum PortionWeight {
    static func allowsWeight(yieldGrams: Double?) -> Bool {
        if let yieldGrams, yieldGrams > 0 { return true }
        return false
    }
}
