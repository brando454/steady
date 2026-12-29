import Foundation

/// One scanned product, reconciled so 1 serving is the package serving.
struct BarcodeReading: Equatable {
    var labelText: String?
    /// Grams (or millilitres, treated as grams) in one label serving. Nil when the text has no weight.
    var servingGrams: Double?
    /// Per 100 g when we can trust or derive one. Nil when the only figure is an unsized serving.
    var per100g: Nutrients?
    /// Nutrients for exactly one label serving.
    var perServing: Nutrients
    /// Shown on the found card when the source disagrees with itself or the weight is missing.
    var warning: String?

    func amount(servings: Double) -> Nutrients {
        perServing.scaled(by: servings)
    }

    func amount(grams: Double) -> Nutrients {
        if let per100g {
            return per100g.scaled(by: grams / 100)
        }
        guard let servingGrams, servingGrams > 0 else { return perServing }
        return perServing.scaled(by: grams / servingGrams)
    }

    /// The user typed the grams printed on the package. One serving becomes that weight.
    func withServingGrams(_ grams: Double) -> BarcodeReading {
        guard grams > 0 else { return self }
        var copy = self
        let tooDenseForThisWeight = perServing.kcal > 9 * grams * 1.05
        if tooDenseForThisWeight {
            let base = correctedEnergy(perServing)
            copy.per100g = base
            copy.perServing = base.scaled(by: grams / 100)
        } else if let per100g, per100g.kcal <= 900 {
            copy.per100g = per100g
            copy.perServing = per100g.scaled(by: grams / 100)
        } else {
            copy.per100g = perServing.scaled(by: 100 / grams)
        }
        copy.servingGrams = grams
        copy.warning = copy.makeWarning()
        return copy
    }

    static func resolve(_ food: FoodHit) -> BarcodeReading {
        let label = food.serving.label?.trimmingCharacters(in: .whitespacesAndNewlines)
        let fromLabel = label.flatMap(parsePackageGrams)
        let fromAPI = food.serving.grams.flatMap { $0 > 0 ? $0 : nil }
        let grams = fromLabel ?? fromAPI

        var per100 = food.per100g.map(correctedEnergy)
        var perServ = food.perServing.map(correctedEnergy)

        if let hundred = per100, hundred.kcal > 900, let serving = perServ, serving.kcal <= 900 {
            per100 = serving
            perServ = nil
        }
        if let serving = perServ, let grams, serving.kcal > 9 * grams * 1.05 {
            per100 = serving
            perServ = nil
        }

        let oneServing: Nutrients
        if let per100, let grams {
            oneServing = per100.scaled(by: grams / 100)
        } else if let perServ {
            oneServing = perServ
            if per100 == nil, let grams, grams > 0 {
                per100 = perServ.scaled(by: 100 / grams)
            }
        } else if let per100 {
            oneServing = per100
        } else {
            oneServing = .zero
        }

        var reading = BarcodeReading(
            labelText: label?.isEmpty == true ? nil : label,
            servingGrams: grams,
            per100g: per100,
            perServing: oneServing,
            warning: nil
        )
        reading.warning = reading.makeWarning()
        return reading
    }

    /// What the old stepper showed: missing grams became 100, and 1 serving was hardcoded as 170 g.
    static func legacyServingCount(apiGrams: Double?) -> Double {
        let stored = apiGrams ?? 100
        let oneServing = apiGrams ?? 170
        return stored / oneServing
    }

    private func makeWarning() -> String? {
        var lines: [String] = []
        if servingGrams == nil {
            lines.append("The label text has no weight, so 1 serving is the number the source gave. Type the grams if the package lists them.")
        }
        if !atwaterAgrees(perServing) && perServing.kcal > 0 {
            let expected = Int(atwaterKcal(perServing).rounded())
            lines.append("Calories don't match the protein, carbs, and fat (those add up to about \(expected) kcal). Check the package.")
        }
        return lines.isEmpty ? nil : lines.joined(separator: " ")
    }
}

/// Calories from protein, carbohydrate, and fat. Fiber is not part of this check.
func atwaterKcal(_ nutrients: Nutrients) -> Double {
    4 * nutrients.proteinG + 4 * nutrients.carbsG + 9 * nutrients.fatG
}

func atwaterAgrees(_ nutrients: Nutrients) -> Bool {
    let expected = atwaterKcal(nutrients)
    if nutrients.kcal <= 5, expected <= 8 { return true }
    guard expected > 1 else { return nutrients.kcal <= 15 }
    let ratio = nutrients.kcal / expected
    return ratio >= 0.8 && ratio <= 1.25
}

/// Open Food Facts sometimes puts kilojoules in the calorie field. 1 kcal = 4.184 kJ.
func correctedEnergy(_ nutrients: Nutrients) -> Nutrients {
    let expected = atwaterKcal(nutrients)
    guard expected > 5, !atwaterAgrees(nutrients) else { return nutrients }
    var asKcal = nutrients
    asKcal.kcal = nutrients.kcal / 4.184
    return atwaterAgrees(asKcal) ? asKcal : nutrients
}

/// Gram or millilitre weight printed on a package. "2 tbsp (32 g)" is 32, not 2.
/// Millilitres and fluid ounces are treated as grams, which is right for drinks.
func parsePackageGrams(_ label: String) -> Double? {
    let text = label.replacingOccurrences(of: "ﬂ", with: "fl")
    if let expression = try? NSRegularExpression(pattern: #"\(([^)]+)\)"#) {
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        let matches = expression.matches(in: text, range: range)
        for match in matches.reversed() {
            guard let inner = Range(match.range(at: 1), in: text) else { continue }
            if let grams = weightGrams(String(text[inner])) { return grams }
        }
    }
    return weightGrams(text)
}

private func weightGrams(_ text: String) -> Double? {
    let lower = text.lowercased()
    guard let amount = firstAmount(lower) else { return nil }
    if lower.contains("fl oz") || lower.contains("floz") || lower.contains("fluid ounce") {
        return round1(amount * 29.5735)
    }
    if lower.contains("ml") || lower.contains("millilit") {
        return round1(amount)
    }
    if lower.range(of: #"\d(?:\s|\.)?g\b"#, options: .regularExpression) != nil
        || lower.contains("gram") {
        return round1(amount)
    }
    if lower.contains("oz") {
        return round1(amount * 28.3495)
    }
    return nil
}

private func firstAmount(_ text: String) -> Double? {
    let pattern = #"(\d+(?:\.\d+)?)"#
    guard let expression = try? NSRegularExpression(pattern: pattern),
          let match = expression.firstMatch(in: text, range: NSRange(text.startIndex..<text.endIndex, in: text)),
          let range = Range(match.range(at: 1), in: text)
    else { return nil }
    return Double(text[range])
}
