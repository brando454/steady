import Foundation

struct ABUser: Hashable, Codable, Identifiable {
    var id: String
    var name: String
    var email: String?
    var admin: Bool
}

struct Invite: Hashable, Codable, Identifiable {
    var id: String
    var name: String
    var email: String?
    var userId: String?
    var status: String
    var expiresAt: String
    var createdAt: String
}

struct FamilyUser: Hashable, Codable, Identifiable {
    var id: String
    var name: String
    var email: String?
    var admin: Bool
    var disabled: Bool
}

struct FamilyDirectory: Hashable, Codable {
    var invites: [Invite]
    var users: [FamilyUser]
}

/// Returned once from creating an invite. The list endpoints never include `code`.
struct IssuedInvite: Hashable, Codable {
    var invite: Invite
    var code: String
}

struct Ingredient: Hashable, Codable, Identifiable {
    var name: String
    var grams: Double
    var nutrients: Nutrients
    var source: String?
    /// Printed amount, such as 1.5. Nil when the recipe only has grams.
    var quantity: Double?
    /// Printed unit: g, oz, cup, tbsp, tsp, or piece. Nil when the recipe only has grams.
    var unit: String?

    var id: String { "\(name)-\(grams)" }

    /// Fiber for this item. Nil means the source did not list it.
    var fiberG: Double? {
        get { nutrients.fiberG }
        set { nutrients.fiberG = newValue }
    }

    /// True when she typed the macros. The server stores the nutrients as sent.
    var edited: Bool = false
    /// USDA or barcode id after Change food. Nil when the food was not swapped.
    var foodRef: String?
    /// True when the server sent `grams: null`. Macros are the whole item.
    var totalsOnly = false

    init(name: String, grams: Double, nutrients: Nutrients, source: String?, quantity: Double? = nil, unit: String? = nil, edited: Bool = false, foodRef: String? = nil) {
        self.name = name
        self.grams = grams
        self.nutrients = nutrients
        self.source = source
        self.quantity = quantity
        self.unit = unit
        self.edited = edited
        self.foodRef = foodRef
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        name = try container.decode(String.self, forKey: .name)
        if (try? container.decodeNil(forKey: .grams)) == true {
            grams = 0
            totalsOnly = true
        } else {
            grams = try container.decode(Double.self, forKey: .grams)
            totalsOnly = false
        }
        nutrients = try container.decode(Nutrients.self, forKey: .nutrients)
        source = try container.decodeIfPresent(String.self, forKey: .source)
        let measure = Self.wireMeasure(
            quantity: try container.decodeIfPresent(Double.self, forKey: .quantity),
            unit: try container.decodeIfPresent(String.self, forKey: .unit)
        )
        quantity = measure.quantity
        unit = measure.unit
        edited = try container.decodeIfPresent(Bool.self, forKey: .edited) ?? false
        foodRef = try container.decodeIfPresent(String.self, forKey: .foodRef)
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(name, forKey: .name)
        if totalsOnly {
            try container.encodeNil(forKey: .grams)
        } else {
            try container.encode(grams, forKey: .grams)
        }
        try container.encode(nutrients, forKey: .nutrients)
        try container.encodeIfPresent(source, forKey: .source)
        let measure = Self.wireMeasure(quantity: quantity, unit: unit)
        if let quantity = measure.quantity {
            try container.encode(quantity, forKey: .quantity)
        } else {
            try container.encodeNil(forKey: .quantity)
        }
        if let unit = measure.unit {
            try container.encode(unit, forKey: .unit)
        } else {
            try container.encodeNil(forKey: .unit)
        }
        try container.encode(edited, forKey: .edited)
        if let foodRef, !foodRef.isEmpty {
            try container.encode(foodRef, forKey: .foodRef)
        } else {
            try container.encodeNil(forKey: .foodRef)
        }
    }

    /// The server accepts quantity only when it is a number above 0, and unit only as g, oz, cup, tbsp, tsp, or piece. Anything else is null.
    static func wireMeasure(quantity: Double?, unit: String?) -> (quantity: Double?, unit: String?) {
        let allowed: Set<String> = ["g", "oz", "cup", "tbsp", "tsp", "piece"]
        guard let quantity, quantity.isFinite, quantity > 0, let unit, allowed.contains(unit) else {
            return (nil, nil)
        }
        return (quantity, unit)
    }

    enum CodingKeys: String, CodingKey {
        case name
        case grams
        case nutrients
        case source
        case quantity
        case unit
        case edited
        case foodRef
    }
}

/// One household measure from `/foods/search`, such as 1 tbsp.
struct HouseholdServing: Hashable, Codable {
    var label: String
    var grams: Double?
    var quantity: Double?
    var unit: String?
}

/// One item to re-estimate. Photos may be omitted when `correction` is set.
struct EstimateTarget: Encodable, Hashable {
    var name: String
    var grams: Double?

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(name, forKey: .name)
        try container.encodeIfPresent(grams, forKey: .grams)
    }

    enum CodingKeys: String, CodingKey { case name, grams }
}

struct EstimateBody: Encodable {
    var photos: [String]
    var note: String?
    var target: EstimateTarget?
    var correction: String?

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(photos, forKey: .photos)
        try container.encodeIfPresent(note, forKey: .note)
        try container.encodeIfPresent(target, forKey: .target)
        try container.encodeIfPresent(correction, forKey: .correction)
    }

    enum CodingKeys: String, CodingKey { case photos, note, target, correction }
}

struct FoodServing: Hashable, Codable {
    var label: String?
    var grams: Double?
}

struct FoodHit: Hashable, Codable, Identifiable {
    var id: String
    var name: String
    var source: String
    var restaurant: String?
    var per100g: Nutrients?
    var serving: FoodServing
    /// Household measures such as 1 tbsp. Missing on older responses.
    var servings: [HouseholdServing]
    var perServing: Nutrients?

    init(id: String, name: String, source: String, restaurant: String? = nil, per100g: Nutrients?, serving: FoodServing, servings: [HouseholdServing] = [], perServing: Nutrients?) {
        self.id = id
        self.name = name
        self.source = source
        self.restaurant = restaurant
        self.per100g = per100g
        self.serving = serving
        self.servings = servings
        self.perServing = perServing
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        name = try container.decode(String.self, forKey: .name)
        source = try container.decode(String.self, forKey: .source)
        restaurant = try container.decodeIfPresent(String.self, forKey: .restaurant)
        per100g = try container.decodeIfPresent(Nutrients.self, forKey: .per100g)
        serving = try container.decodeIfPresent(FoodServing.self, forKey: .serving) ?? FoodServing(label: nil, grams: nil)
        let rows = try container.decodeIfPresent([TolerantDecodable<HouseholdServing>].self, forKey: .servings) ?? []
        servings = rows.compactMap(\.value)
        perServing = try container.decodeIfPresent(Nutrients.self, forKey: .perServing)
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(name, forKey: .name)
        try container.encode(source, forKey: .source)
        try container.encodeIfPresent(restaurant, forKey: .restaurant)
        try container.encodeIfPresent(per100g, forKey: .per100g)
        try container.encode(serving, forKey: .serving)
        try container.encode(servings, forKey: .servings)
        try container.encodeIfPresent(perServing, forKey: .perServing)
    }

    enum CodingKeys: String, CodingKey {
        case id, name, source, restaurant, per100g, serving, servings, perServing
    }

    var displayName: String {
        if let restaurant, !restaurant.isEmpty { return "\(restaurant): \(name)" }
        return name
    }

    var sourceLabel: String {
        switch source {
        case "usda": "USDA"
        case "open_food_facts": "Open Food Facts"
        case "spoonacular": "Restaurant menu"
        default: source
        }
    }

    /// Nutrients for one default log: a labeled serving when we have one, otherwise 100 g.
    var defaultLog: (grams: Double, nutrients: Nutrients)? {
        if let perServing, let grams = serving.grams, grams > 0 {
            return (grams, perServing)
        }
        if let perServing, serving.grams == nil {
            return (100, perServing)
        }
        if let per100g {
            let grams = serving.grams ?? 100
            return (grams, per100g.scaled(by: grams / 100))
        }
        return nil
    }
}

struct EstimateIngredient: Hashable, Codable {
    var photoIndex: Int
    var name: String
    var grams: Double
    /// Nil when the server could not fill calories and macros. A present object is the portion, not per 100 g.
    var nutrients: Nutrients?
    var confidence: Double
    /// Optional portion uncertainty from the model, 0 to 1. Stored and not shown.
    var uncertainty: Double?
    /// True when the server lookup failed and `nutrients` is null.
    var nutritionMissing: Bool

    init(photoIndex: Int, name: String, grams: Double, nutrients: Nutrients?, confidence: Double, uncertainty: Double? = nil, nutritionMissing: Bool = false) {
        self.photoIndex = photoIndex
        self.name = name
        self.grams = grams
        self.nutrients = nutrients
        self.confidence = confidence
        self.uncertainty = uncertainty
        self.nutritionMissing = nutritionMissing
    }

    /// Empty macros when the server could not fill the row. Fiber stays unknown, not a known zero.
    var loggedNutrients: Nutrients {
        if nutritionMissing || nutrients == nil {
            return Nutrients(kcal: 0, protein: 0, carbs: 0, fat: 0, fiber: nil)
        }
        return nutrients ?? Nutrients(kcal: 0, protein: 0, carbs: 0, fat: 0, fiber: nil)
    }

    enum CodingKeys: String, CodingKey {
        case photoIndex, name, grams, nutrients, confidence, uncertainty
        case nutritionMissing = "nutrition_missing"
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        photoIndex = try container.decode(Int.self, forKey: .photoIndex)
        name = try container.decode(String.self, forKey: .name)
        grams = try container.decode(Double.self, forKey: .grams)
        nutrients = try container.decodeIfPresent(Nutrients.self, forKey: .nutrients)
        confidence = try container.decodeIfPresent(Double.self, forKey: .confidence) ?? 0
        uncertainty = try container.decodeIfPresent(Double.self, forKey: .uncertainty)
        nutritionMissing = try container.decodeIfPresent(Bool.self, forKey: .nutritionMissing) ?? false
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(photoIndex, forKey: .photoIndex)
        try container.encode(name, forKey: .name)
        try container.encode(grams, forKey: .grams)
        try container.encodeIfPresent(nutrients, forKey: .nutrients)
        try container.encode(confidence, forKey: .confidence)
        try container.encodeIfPresent(uncertainty, forKey: .uncertainty)
        try container.encode(nutritionMissing, forKey: .nutritionMissing)
    }
}

/// Decodes one array element and skips it when that element is unreadable, so one bad row does not drop the rest.
struct TolerantDecodable<T: Decodable>: Decodable {
    var value: T?
    init(from decoder: Decoder) throws {
        value = try? T(from: decoder)
    }
}

struct LabelScan: Hashable, Codable {
    var servingSize: String?
    var servingsPerContainer: Double?
    var nutrients: Nutrients
}

struct HelperReply: Hashable, Codable {
    var ingredients: [Ingredient]
    var questions: [String]

    init(ingredients: [Ingredient], questions: [String]) {
        self.ingredients = ingredients
        self.questions = questions
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        questions = try container.decodeIfPresent([String].self, forKey: .questions) ?? []
        let rows = try container.decodeIfPresent([TolerantDecodable<HelperIngredientWire>].self, forKey: .ingredients) ?? []
        ingredients = rows.compactMap { row in
            guard let wire = row.value else { return nil }
            let missing = wire.nutritionMissing == true || wire.nutrients == nil
            return Ingredient(
                name: wire.name,
                grams: wire.grams,
                nutrients: missing ? Nutrients(kcal: 0, protein: 0, carbs: 0, fat: 0, fiber: nil) : (wire.nutrients ?? Nutrients(kcal: 0, protein: 0, carbs: 0, fat: 0, fiber: nil)),
                source: wire.source,
                quantity: wire.quantity,
                unit: wire.unit
            )
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(ingredients, forKey: .ingredients)
        try container.encode(questions, forKey: .questions)
    }

    private enum CodingKeys: String, CodingKey {
        case ingredients, questions
    }
}

private struct HelperIngredientWire: Decodable {
    var name: String
    var grams: Double
    var nutrients: Nutrients?
    var source: String?
    var quantity: Double?
    var unit: String?
    var uncertainty: Double?
    var nutritionMissing: Bool?

    enum CodingKeys: String, CodingKey {
        case name, grams, nutrients, source, quantity, unit, uncertainty
        case nutritionMissing = "nutrition_missing"
    }
}

struct HelperMessage: Hashable, Codable {
    var role: String
    var content: String
}

struct Recipe: Hashable, Codable, Identifiable {
    var id: String
    var name: String
    var ingredients: [Ingredient]
    var yieldGrams: Double?
    var servings: Double
    var notes: String?
    var totals: NutrientTotal
    var perServing: NutrientTotal
}

struct Meal: Hashable, Codable, Identifiable {
    var id: String
    var date: String
    var time: String
    /// breakfast, lunch, snack, or dinner when the server stored one.
    var meal: String?
    var name: String?
    var note: String?
    /// Missing or null means `{ kind: "app" }`.
    var source: MealOrigin?
    var items: [Ingredient]
    var totals: NutrientTotal

    /// A missing source is an app meal.
    var origin: MealOrigin { source ?? MealOrigin(kind: APIContract.SourceKind.app, client: nil) }

    /// Fiber for the whole meal. Nil only when every item left fiber unknown.
    var fiberG: Double? { totals.fiberG }

    var slot: MealSlot {
        if let meal, let known = MealSlot(rawValue: meal) { return known }
        return MealSlot.slot(for: time)
    }

    var title: String {
        if let name, !name.isEmpty { return name }
        if items.count == 1 { return items[0].name }
        if items.isEmpty { return "Meal" }
        if items.count == 2 { return "\(items[0].name) and \(items[1].name)" }
        return "\(items[0].name) and \(items.count - 1) more"
    }

    /// Body for PUT /meals/:id. Keeps the stored name, note, and source while applying the chosen day and meal type.
    func editedWrite(day: String, slot: MealSlot, items: [Ingredient]) -> MealWrite {
        .items(date: day, time: slot.time, meal: slot.rawValue, items: items, name: name, note: note, source: origin)
    }
}

/// `app` or `ai`, plus the outside tool's name when one was sent.
struct MealOrigin: Hashable, Codable {
    var kind: String
    var client: String?

    var viaAI: Bool { kind.lowercased() == APIContract.SourceKind.ai }

    init(kind: String, client: String? = nil) {
        self.kind = kind
        self.client = client
    }

    init(from decoder: Decoder) throws {
        if let keyed = try? decoder.container(keyedBy: CodingKeys.self),
           keyed.contains(.kind) || keyed.contains(.client) || keyed.contains(.source) {
            kind = (try? keyed.decodeIfPresent(String.self, forKey: .kind))
                ?? (try? keyed.decodeIfPresent(String.self, forKey: .source))
                ?? APIContract.SourceKind.app
            let name = try? keyed.decodeIfPresent(String.self, forKey: .client)
            client = name?.isEmpty == true ? nil : name
            return
        }
        let single = try decoder.singleValueContainer()
        kind = (try? single.decode(String.self)) ?? APIContract.SourceKind.app
        client = nil
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(kind, forKey: .kind)
        try container.encodeIfPresent(client, forKey: .client)
    }

    private enum CodingKeys: String, CodingKey {
        case kind, client, source
    }
}

struct ToolConnection: Hashable, Identifiable {
    var id: String
    var name: String
    var createdAt: Date?
    var lastUsedAt: Date?
}

struct AccessTokenRecord: Hashable, Identifiable {
    var id: String
    var name: String
    var createdAt: Date?
    var lastUsedAt: Date?
}

struct IssuedAccessToken: Hashable {
    var id: String
    var name: String
    var createdAt: Date?
    var secret: String
}

struct ConnectionsDirectory: Hashable {
    var connections: [ToolConnection]
    var tokens: [AccessTokenRecord]
}

struct DeletedMeal: Hashable, Identifiable {
    var id: String
    var meal: Meal
    var deletedAt: Date?
}

enum LoggingStatus: String, Codable, CaseIterable, Identifiable {
    case unmarked
    case inProgress = "in_progress"
    case complete
    case partial

    var id: String { rawValue }
    var title: String {
        switch self {
        case .unmarked: return "Not marked"
        case .inProgress: return "Still logging"
        case .complete: return "Everything logged"
        case .partial: return "Missing some food"
        }
    }
}

struct DayLoggingMarker: Codable, Hashable {
    var date: String
    var status: LoggingStatus
    var updatedAt: String?
}

struct DayLog: Hashable, Codable {
    var date: String
    var targets: Nutrients?
    var meals: [Meal]
    var totals: NutrientTotal
    var loggingStatus: LoggingStatus? = nil

    static let empty = DayLog(date: "", targets: nil, meals: [], totals: .zero)
}

struct AuthSession: Hashable, Codable {
    var token: String
    var user: ABUser
}

enum MealWrite: Encodable {
    case items(date: String, time: String, meal: String?, items: [Ingredient], name: String?, note: String?, source: MealOrigin?)
    case servings(date: String, time: String, meal: String?, recipeId: String, servings: Double)
    case grams(date: String, time: String, meal: String?, recipeId: String, grams: Double)

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case let .items(date, time, meal, items, name, note, source):
            try container.encode(date, forKey: .date)
            try container.encode(time, forKey: .time)
            try encodeMeal(meal, into: &container)
            try encodeIdentity(name: name, note: note, source: source, into: &container)
            try container.encode(items, forKey: .items)
        case let .servings(date, time, meal, recipeId, servings):
            try container.encode(date, forKey: .date)
            try container.encode(time, forKey: .time)
            try encodeMeal(meal, into: &container)
            try container.encode(recipeId, forKey: .recipeId)
            try container.encode(servings, forKey: .servings)
        case let .grams(date, time, meal, recipeId, grams):
            try container.encode(date, forKey: .date)
            try container.encode(time, forKey: .time)
            try encodeMeal(meal, into: &container)
            try container.encode(recipeId, forKey: .recipeId)
            try container.encode(grams, forKey: .grams)
        }
    }

    /// Name, note, and source are replaced on update when omitted, so an edit sends the ones already stored.
    private func encodeIdentity(name: String?, note: String?, source: MealOrigin?, into container: inout KeyedEncodingContainer<CodingKeys>) throws {
        if let name, !name.isEmpty {
            try container.encode(name, forKey: .name)
        }
        if let note, !note.isEmpty {
            try container.encode(note, forKey: .note)
        }
        if let source {
            try container.encode(source, forKey: .source)
        }
    }

    private func encodeMeal(_ meal: String?, into container: inout KeyedEncodingContainer<CodingKeys>) throws {
        guard let meal, MealSlot(rawValue: meal) != nil else { return }
        try container.encode(meal, forKey: .meal)
    }

    enum CodingKeys: String, CodingKey {
        case date, time, meal, name, note, source, items, recipeId, servings, grams
    }
}

struct RecipeWrite: Encodable {
    var name: String
    var ingredients: [Ingredient]
    var yieldGrams: Double?
    var servings: Double
    var notes: String?

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(name, forKey: .name)
        try container.encode(ingredients, forKey: .ingredients)
        try container.encode(servings, forKey: .servings)
        if let notes { try container.encode(notes, forKey: .notes) }
        if let yieldGrams {
            try container.encode(yieldGrams, forKey: .yieldGrams)
        } else {
            try container.encodeNil(forKey: .yieldGrams)
        }
    }

    enum CodingKeys: String, CodingKey {
        case name, ingredients, yieldGrams, servings, notes
    }
}

enum ShareWrite: Encodable {
    case user(String)
    case steady

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case let .user(id):
            try container.encode(id, forKey: .toUserId)
        case .steady:
            try container.encode(true, forKey: .toSteady)
        }
    }

    enum CodingKeys: String, CodingKey {
        case toUserId
        case toSteady
    }
}

struct IngredientAlt: Hashable, Identifiable {
    var id = UUID()
    var name: String
    var per100: Nutrients
}

struct DraftIngredient: Identifiable {
    var id = UUID()
    var name: String
    var grams: Double
    var basisGrams: Double
    var basis: Nutrients
    var source: String?
    var confidence: Double?
    var measure: FoodMeasure
    var unit: FoodUnit?
    /// Shown on the row when the amount cannot be saved. Cleared once grams are above 0.
    var amountIssue: String?
    var alternatives: [IngredientAlt] = []
    /// The photo this row came from, so it can be read again as a label or a meal.
    var photoID: UUID?
    /// Grams of one label serving. Set only for a label row.
    var servingGrams: Double?
    var servingsEaten: Double = 1
    /// Set for rows that came from /estimate or recipe-helper.
    var fromEstimate = false
    /// A food search replaced empty estimate macros.
    var lookedUp = false
    /// Typed macros. Sent as `edited` on the logged item.
    var edited = false
    /// USDA or barcode id kept with the logged item.
    var foodRef: String?
    /// Household measures from food search, used to pick a natural unit.
    var servings: [HouseholdServing] = []
    /// The logged item had `grams: null`.
    var totalsOnly = false

    var fromLabel: Bool { source == "label" }

    var nutritionMissing: Bool {
        nutritionIsMissing(grams: grams, nutrients: nutrients, fromEstimate: fromEstimate && !lookedUp)
    }

    func asComposerItem() -> ComposerItem {
        var item = ComposerItem.estimated(ingredient())
        item.id = id
        item.fromEstimate = source == "ai" && !lookedUp
        item.edited = edited
        item.foodRef = foodRef
        item.servings = servings
        item.servingGrams = servingGrams
        item.confidence = confidence
        item.totalsOnly = totalsOnly
        item.rememberFoodData()
        if totalsOnly { return item }
        if let unit {
            let each = max(foodMeasure(for: name).grams(per: unit), 0.1)
            item.setPortion(quantity: max(0.25, (grams / each * 4).rounded() / 4), unitLabel: unit.label)
        }
        return item
    }

    mutating func applyComposer(_ item: ComposerItem) {
        name = item.name
        grams = item.grams
        basis = item.per100
        basisGrams = 100
        edited = item.edited
        foodRef = item.foodRef
        servings = item.servings
        servingGrams = item.servingGrams ?? servingGrams
        lookedUp = item.lookedUp
        totalsOnly = item.totalsOnly
        if item.totalsOnly {
            grams = 0
            self.unit = nil
            return
        }
        if let unit = FoodUnit.allCases.first(where: { $0.label == item.unit }) {
            self.unit = unit
        } else {
            self.unit = nil
        }
    }

    mutating func setServingsEaten(_ count: Double) {
        let next = Swift.max(0.25, count)
        servingsEaten = next
        if let servingGrams, servingGrams > 0 {
            grams = servingGrams * next
        }
    }

    var nutrients: Nutrients {
        guard basisGrams > 0 else { return basis }
        return basis.scaled(by: grams / basisGrams)
    }

    var needsCheck: Bool {
        guard let confidence else { return false }
        return confidence < 0.85
    }

    func ingredient() -> Ingredient {
        var quantity: Double?
        var unitLabel: String?
        if let unit, unit != .grams, grams > 0 {
            let per = measure.grams(per: unit)
            if per > 0 {
                quantity = snapKitchenQuantity(grams / per, unit: unit)
                unitLabel = unit.label
            }
        }
        var item = Ingredient(name: name, grams: round1(grams), nutrients: nutrients, source: source, quantity: quantity, unit: unitLabel, edited: edited, foodRef: foodRef)
        if totalsOnly {
            item.totalsOnly = true
            item.grams = 0
            item.quantity = nil
            item.unit = nil
        }
        return item
    }

    mutating func apply(alt: IngredientAlt) {
        let gramsNow = grams
        name = alt.name
        basisGrams = 100
        basis = alt.per100
        grams = gramsNow
        confidence = 0.99
        alternatives = []
        measure = foodMeasure(for: alt.name)
    }

    static func from(ingredient: Ingredient, confidence: Double? = nil, alternatives: [IngredientAlt] = []) -> DraftIngredient {
        let measure = foodMeasure(for: ingredient.name)
        var draft = DraftIngredient(
            name: ingredient.name,
            grams: ingredient.grams,
            basisGrams: ingredient.grams,
            basis: ingredient.nutrients,
            source: ingredient.source,
            confidence: confidence,
            measure: measure,
            alternatives: alternatives
        )
        if let unit = foodUnit(from: ingredient.unit), unit != .grams {
            draft.unit = unit
        }
        draft.edited = ingredient.edited
        draft.foodRef = ingredient.foodRef
        draft.totalsOnly = ingredient.totalsOnly
        return draft
    }

    static func fromPer100(name: String, grams: Double, per100: Nutrients, source: String?, confidence: Double? = nil, measure: FoodMeasure? = nil, alternatives: [IngredientAlt] = []) -> DraftIngredient {
        DraftIngredient(
            name: name,
            grams: grams,
            basisGrams: 100,
            basis: per100,
            source: source,
            confidence: confidence,
            measure: measure ?? foodMeasure(for: name),
            alternatives: alternatives
        )
    }

    static func fromEstimate(_ item: EstimateIngredient) -> DraftIngredient {
        var draft = from(ingredient: Ingredient(name: item.name, grams: item.grams, nutrients: item.loggedNutrients, source: "ai"), confidence: item.confidence)
        draft.fromEstimate = true
        return draft
    }
}

struct MealPhoto: Identifiable {
    var id = UUID()
    var label: String
    var emoji: String
    var tintHex: UInt32
    var jpeg: Data?
}

struct LabelDraft {
    var name: String
    var servingSize: String
    var servingGrams: Double
    var perServing: Nutrients
    var servingsEaten: Double
    var fiber: Double?
    var fiberTouched: Bool

    var logged: Nutrients {
        var base = perServing
        if fiberTouched {
            base.fiberG = fiber
        }
        return base.scaled(by: servingsEaten)
    }

    var loggedGrams: Double { servingGrams * servingsEaten }
}

struct RecipeDraft {
    var name: String = ""
    /// False while the title still follows the ingredients.
    var nameEdited = false
    var items: [DraftIngredient] = []
    var yieldGrams: Double?
    var servings: Double = 1

    var totals: NutrientTotal { NutrientTotal.summing(items.map(\.nutrients)) }
    var perServing: NutrientTotal {
        guard servings > 0 else { return totals }
        return totals.scaled(by: 1 / servings)
    }

    func write() -> RecipeWrite {
        RecipeWrite(
            name: name,
            ingredients: items.map { $0.ingredient() },
            yieldGrams: yieldGrams,
            servings: servings,
            notes: nil
        )
    }
}

enum BarcodeStatus: Equatable {
    case scanning
    case found
    case missing
}

struct ABBLError: Error, Equatable {
    var text: String
    var signOut = false
    var notFound = false

    static func timeout() -> ABBLError {
        ABBLError(text: "The server is still waking up. Wait a moment and try again.")
    }

    static func offline() -> ABBLError {
        ABBLError(text: "No connection. Check the network and try again.")
    }

    static func decoding() -> ABBLError {
        ABBLError(text: "The server sent something unexpected.")
    }

    static func unauthorized() -> ABBLError {
        ABBLError(text: "Sign in again.", signOut: true)
    }
}

func friendly(_ error: Error) -> String {
    if let error = error as? ABBLError { return error.text }
    if error is CancellationError { return "" }
    return "Something went wrong. Try again."
}
