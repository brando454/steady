import Foundation

/// One line read from a recipe page, such as "1 1/2 cups rolled oats".
struct ListedLine: Hashable {
    var name: String
    var quantity: Double?
    var unit: FoodUnit?
}

/// A recipe page's title, yield, and ingredient lines. Servings stay nil when the page does not list them.
struct ListedRecipe: Hashable {
    var title: String?
    var servings: Double?
    var lines: [ListedLine]
}

/// True when the text is an ingredient list rather than a meal photo or a nutrition label.
/// Two cooking measures are enough. Gram-only lines count only when the page says "ingredients",
/// so a nutrition label's macro rows are not treated as a recipe.
func looksLikeIngredientList(_ text: String) -> Bool {
    let recipe = listedRecipe(from: text)
    let measured = recipe.lines.filter { $0.unit != nil }
    if measured.filter({ $0.unit != .grams }).count >= 2 { return true }
    return text.lowercased().contains("ingredient") && measured.count >= 2
}

func listedRecipe(from text: String) -> ListedRecipe {
    let normalized = text
        .replacingOccurrences(of: "\r\n", with: "\n")
        .replacingOccurrences(of: " • ", with: "\n")
        .replacingOccurrences(of: " · ", with: "\n")
    var title: String?
    var servings: Double?
    var lines: [ListedLine] = []
    for raw in normalized.split(separator: "\n", omittingEmptySubsequences: false) {
        let line = stripListMarker(String(raw))
        if line.isEmpty { continue }
        let lower = line.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: ":."))
        if headingWords.contains(lower) { continue }
        if lower.contains("http://") || lower.contains("https://") { continue }
        if let count = listedServings(in: line) {
            if servings == nil { servings = count }
            continue
        }
        if let parsed = parseIngredientLine(line) ?? parseSoftLine(line) {
            lines.append(parsed)
            continue
        }
        if title == nil, lines.isEmpty, leadingNumber(line) == nil, line.count < 80 {
            title = line
        }
    }
    return ListedRecipe(title: title, servings: servings, lines: lines)
}

func listedPhrase(_ line: ListedLine) -> String {
    guard let quantity = line.quantity, let unit = line.unit else { return line.name }
    let amount = quantity.rounded() == quantity ? String(Int(quantity)) : String(format: "%g", quantity)
    return "\(amount) \(unit.label) \(line.name)"
}

/// Point the draft at the quantity printed on the page. Nutrients stay on the same per-gram basis.
func applyRecipeLine(_ draft: inout DraftIngredient, line: ListedLine, rename: Bool = true) {
    if rename {
        let cleaned = capitalizeFood(line.name)
        if !cleaned.isEmpty { draft.name = cleaned }
    }
    draft.measure = foodMeasure(for: draft.name)
    guard let quantity = line.quantity, let unit = line.unit, quantity > 0 else { return }
    let snapped = snapKitchenQuantity(quantity, unit: unit)
    draft.unit = unit
    draft.grams = snapped * draft.measure.grams(per: unit)
    draft.amountIssue = nil
}

/// Match printed lines onto helper rows, then give a clove, drizzle, or pinch a real weight.
func applyDescribedMeasures(_ items: [DraftIngredient], description: String) -> [DraftIngredient] {
    let lines = listedRecipe(from: description).lines
    var used = Set<Int>()
    return items.map { original in
        var draft = original
        if let index = matchListedLine(name: draft.name, lines: lines, used: used) {
            used.insert(index)
            applyRecipeLine(&draft, line: lines[index], rename: false)
        }
        fillSensibleGrams(&draft)
        alignKitchenAmount(&draft)
        if draft.grams > 0 { draft.amountIssue = nil }
        return draft
    }
}

/// Nearest kitchen step: cups and ounces to 1/4, spoons to 1/2, pieces to a whole.
func snapKitchenQuantity(_ quantity: Double, unit: FoodUnit) -> Double {
    guard quantity > 0 else { return 0 }
    switch unit {
    case .cups, .ounces:
        return max(0.25, (quantity * 4).rounded() / 4)
    case .tablespoons, .teaspoons:
        return max(0.5, (quantity * 2).rounded() / 2)
    case .pieces:
        return max(1, quantity.rounded())
    case .grams:
        return max(1, quantity.rounded())
    }
}

/// 0.95 cup of a 240 g cup is 1 cup. Leave a quantity alone when it is already on the grid.
func alignKitchenAmount(_ draft: inout DraftIngredient) {
    guard let unit = draft.unit, draft.grams > 0 else { return }
    let per = draft.measure.grams(per: unit)
    guard per > 0 else { return }
    let raw = draft.grams / per
    let snapped = snapKitchenQuantity(raw, unit: unit)
    let gap = abs(snapped - raw)
    if gap <= 0.08 || (snapped > 0 && gap / snapped <= 0.12) {
        draft.grams = snapped * per
    }
}

/// A zero-gram clove, drizzle, pinch, or "to taste" line gets a small real amount.
func fillSensibleGrams(_ draft: inout DraftIngredient) {
    guard draft.grams <= 0 else { return }
    let name = draft.name.lowercased()
    draft.measure = foodMeasure(for: draft.name)
    if name.contains("garlic") || name.contains("clove") {
        draft.unit = .pieces
        draft.grams = max(draft.measure.grams(per: .pieces), 1)
        return
    }
    if name.contains("drizzle") || name.contains("truffle") || name.contains("oil") {
        draft.unit = .teaspoons
        draft.grams = max(draft.measure.grams(per: .teaspoons), 1)
        return
    }
    if name.contains("pinch") || name.contains("dash") || name.contains("salt") || name.contains("pepper") || name.contains("season") || name.contains("to taste") || name.contains("optional") {
        draft.unit = .grams
        draft.grams = 1
        return
    }
}

func mergeMeasures(server: [Ingredient], local: [Ingredient]) -> [Ingredient] {
    server.map { item in
        guard item.unit == nil,
              let match = local.first(where: { $0.unit != nil && $0.name.caseInsensitiveCompare(item.name) == .orderedSame })
        else { return item }
        return Ingredient(name: item.name, grams: item.grams, nutrients: item.nutrients, source: item.source, quantity: match.quantity, unit: match.unit)
    }
}

func cleanIngredientName(_ name: String) -> String? {
    var cleaned = stripOptional(name).trimmingCharacters(in: .whitespacesAndNewlines)
    if cleaned.lowercased().hasPrefix("of ") { cleaned = String(cleaned.dropFirst(3)) }
    cleaned = cleaned.trimmingCharacters(in: CharacterSet(charactersIn: ",.;"))
    guard cleaned.count >= 2 else { return nil }
    return cleaned
}

func matchListedLine(name: String, lines: [ListedLine], used: Set<Int>) -> Int? {
    let needle = name.lowercased()
    let needleWords = foodWords(needle)
    var loose: Int?
    for (index, line) in lines.enumerated() where !used.contains(index) {
        let hay = line.name.lowercased()
        if needle.contains(hay) || hay.contains(needle) { return index }
        if loose == nil, needleWords.contains(where: { word in foodWords(hay).contains(word) }) {
            loose = index
        }
    }
    return loose
}

func parseIngredientLine(_ line: String) -> ListedLine? {
    let prepared = stripOptional(stripAmountFiller(line))
    guard let (quantity, afterQuantity) = leadingQuantity(prepared) else { return nil }
    guard let (unit, name) = leadingUnit(afterQuantity) else { return nil }
    guard let cleaned = cleanIngredientName(name) else { return nil }
    let snapped = snapKitchenQuantity(quantity, unit: unit)
    return ListedLine(name: cleaned, quantity: snapped, unit: unit)
}

/// "a drizzle of truffle oil" or "salt, to taste" has no number, but it still has a real amount.
func parseSoftLine(_ line: String) -> ListedLine? {
    let prepared = stripOptional(stripAmountFiller(line))
    let lower = prepared.lowercased()
    if lower == "to taste" { return nil }
    if lower.hasSuffix(" to taste") {
        let name = String(prepared.dropLast(" to taste".count))
        guard let cleaned = cleanIngredientName(name) else { return nil }
        return ListedLine(name: cleaned, quantity: 1, unit: .grams)
    }
    let patterns: [(String, Double, FoodUnit)] = [
        ("a drizzle of ", 1, .teaspoons),
        ("drizzle of ", 1, .teaspoons),
        ("a splash of ", 1, .tablespoons),
        ("splash of ", 1, .tablespoons),
        ("a glug of ", 1, .tablespoons),
        ("glug of ", 1, .tablespoons),
        ("a pinch of ", 1, .grams),
        ("pinch of ", 1, .grams),
        ("a dash of ", 1, .grams),
        ("dash of ", 1, .grams),
        ("a handful of ", 0.5, .cups),
        ("handful of ", 0.5, .cups),
    ]
    for (prefix, quantity, unit) in patterns where lower.hasPrefix(prefix) {
        let name = String(prepared.dropFirst(prefix.count))
        guard let cleaned = cleanIngredientName(name) else { continue }
        return ListedLine(name: cleaned, quantity: snapKitchenQuantity(quantity, unit: unit), unit: unit)
    }
    return nil
}

private let headingWords: Set<String> = [
    "ingredients", "ingredient", "directions", "direction", "instructions", "instruction",
    "method", "steps", "preparation", "notes", "nutrition", "nutrition facts",
]

private func stripListMarker(_ raw: String) -> String {
    var line = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    while let first = line.first, "•·*-–—".contains(first) {
        line = String(line.dropFirst()).trimmingCharacters(in: .whitespaces)
    }
    return line
}

private func listedServings(in line: String) -> Double? {
    if parseIngredientLine(line) != nil { return nil }
    let lower = line.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
    for word in ["servings:", "serves:", "yield:", "servings", "serves", "yield", "makes"] {
        guard lower.hasPrefix(word) else { continue }
        let rest = String(lower.dropFirst(word.count)).trimmingCharacters(in: .whitespaces)
        if let (value, _) = leadingNumber(rest), value >= 1, value <= 100 { return value }
    }
    if let (value, rest) = leadingNumber(lower) {
        let tail = rest.trimmingCharacters(in: .whitespaces)
        if tail.hasPrefix("serving"), value >= 1, value <= 100 { return value }
    }
    return nil
}

private func leadingQuantity(_ text: String) -> (Double, String)? {
    let trimmed = text.trimmingCharacters(in: .whitespaces)
    if let (value, leftover) = unicodeFractionPrefix(trimmed) {
        return (value, leftover.trimmingCharacters(in: .whitespaces))
    }
    guard let (first, leftover) = leadingNumber(trimmed) else { return nil }
    if let ranged = rangedQuantity(first: first, tail: leftover) {
        return ranged
    }
    var total = first
    var tail = leftover.trimmingCharacters(in: .whitespaces)
    if tail.hasPrefix("/") {
        if let (denom, after) = leadingNumber(String(tail.dropFirst())), denom != 0 {
            total = first / denom
            tail = after
        }
    } else if let (numer, afterNumer) = leadingNumber(tail) {
        let afterSpace = afterNumer.trimmingCharacters(in: .whitespaces)
        if afterSpace.hasPrefix("/"), let (denom, after) = leadingNumber(String(afterSpace.dropFirst())), denom != 0 {
            total += numer / denom
            tail = after
        }
    }
    return (total, tail.trimmingCharacters(in: .whitespaces))
}

private func unicodeFractionPrefix(_ text: String) -> (Double, String)? {
    let fractions: [(String, Double)] = [
        ("½", 0.5), ("¼", 0.25), ("¾", 0.75), ("⅓", 1.0 / 3.0), ("⅔", 2.0 / 3.0), ("⅛", 0.125),
    ]
    guard let hit = fractions.first(where: { text.hasPrefix($0.0) }) else { return nil }
    return (hit.1, String(text.dropFirst(hit.0.count)))
}

/// "3-4" and "3 to 4" are one amount: the midpoint. "1-1/2" stays a mixed fraction.
private func rangedQuantity(first: Double, tail: String) -> (Double, String)? {
    let trimmed = tail.trimmingCharacters(in: .whitespaces)
    let lower = trimmed.lowercased()
    let rest: String
    if lower.hasPrefix("to ") {
        rest = String(trimmed.dropFirst(3))
    } else if trimmed.hasPrefix("-") || trimmed.hasPrefix("–") || trimmed.hasPrefix("—") {
        rest = String(trimmed.dropFirst())
    } else {
        return nil
    }
    guard let (second, after) = leadingNumber(rest.trimmingCharacters(in: .whitespaces)), second > first else { return nil }
    if after.trimmingCharacters(in: .whitespaces).hasPrefix("/") { return nil }
    return ((first + second) / 2, after)
}

private func stripAmountFiller(_ text: String) -> String {
    var result = text.trimmingCharacters(in: .whitespacesAndNewlines)
    let fillers = ["about ", "around ", "roughly ", "approximately ", "approx. ", "approx ", "scant ", "heaping ", "generous "]
    var lower = result.lowercased()
    var changed = true
    while changed {
        changed = false
        for word in fillers where lower.hasPrefix(word) {
            result = String(result.dropFirst(word.count)).trimmingCharacters(in: .whitespaces)
            lower = result.lowercased()
            changed = true
        }
    }
    return result
}

private func stripOptional(_ text: String) -> String {
    var result = text.trimmingCharacters(in: .whitespacesAndNewlines)
    let suffixes = [", optional", " (optional)", " optional"]
    let lower = result.lowercased()
    for suffix in suffixes where lower.hasSuffix(suffix) {
        result = String(result.dropLast(suffix.count)).trimmingCharacters(in: .whitespacesAndNewlines)
        break
    }
    return result
}

private func leadingNumber(_ text: String) -> (Double, String)? {
    var index = text.startIndex
    var sawDigit = false
    var sawDot = false
    while index < text.endIndex {
        let character = text[index]
        if character.isNumber {
            sawDigit = true
        } else if character == ".", !sawDot {
            sawDot = true
        } else {
            break
        }
        index = text.index(after: index)
    }
    guard sawDigit else { return nil }
    let token = String(text[..<index])
    guard let value = Double(token) else { return nil }
    return (value, String(text[index...]))
}

private func leadingUnit(_ text: String) -> (FoodUnit, String)? {
    let trimmed = text.trimmingCharacters(in: .whitespaces)
    let lower = trimmed.lowercased()
    let table: [(String, FoodUnit)] = [
        ("tablespoons", .tablespoons), ("tablespoon", .tablespoons),
        ("teaspoons", .teaspoons), ("teaspoon", .teaspoons),
        ("tbsps", .tablespoons), ("tbsp", .tablespoons),
        ("tsps", .teaspoons), ("tsp", .teaspoons),
        ("ounces", .ounces), ("ounce", .ounces),
        ("cups", .cups), ("cup", .cups),
        ("grams", .grams), ("gram", .grams),
        ("pieces", .pieces), ("piece", .pieces),
        ("cloves", .pieces), ("clove", .pieces),
        ("oz", .ounces), ("g", .grams),
    ]
    for (word, unit) in table {
        guard lower.hasPrefix(word) else { continue }
        let split = trimmed.index(trimmed.startIndex, offsetBy: word.count)
        if split < trimmed.endIndex, trimmed[split].isLetter { continue }
        let name = String(trimmed[split...]).trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else { continue }
        return (unit, name)
    }
    return nil
}

private func foodWords(_ text: String) -> Set<String> {
    Set(text.split(whereSeparator: { !$0.isLetter }).map(String.init).filter { $0.count > 3 })
}
