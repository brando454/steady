import Foundation

/// Names for the MCP and recovery routes. Change them here if the Steady contract moves.
enum APIContract {
    static let connections = "connections"
    static let tokens = "tokens"
    static let deletedMeals = "meals/deleted"

    static func token(_ id: String) -> String { "tokens/\(id)" }
    static func restoreMeal(_ id: String) -> String { "meals/\(id)/restore" }

    /// `<server origin>/api/abbl/mcp`. Not under `/v1`.
    static var mcpURL: String {
        let origin = APIConfig.baseURL
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        return origin
            .appendingPathComponent("api")
            .appendingPathComponent("abbl")
            .appendingPathComponent("mcp")
            .absoluteString
    }

    enum SourceKind {
        static let app = "app"
        static let ai = "ai"
    }

    enum Key {
        static let kind = "kind"
        static let client = "client"
        static let source = "source"
        static let secret = "secret"
        static let token = "token"
        static let connections = "connections"
        static let tokens = "tokens"
        static let meals = "meals"
        static let meal = "meal"
        static let deletedAt = "deletedAt"
        static let createdAt = "createdAt"
        static let lastUsedAt = "lastUsedAt"
        static let name = "name"
        static let id = "id"
    }
}

enum APIDate {
    static func parse(_ raw: String?) -> Date? {
        guard let raw, !raw.isEmpty else { return nil }
        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = fractional.date(from: raw) { return date }
        let plain = ISO8601DateFormatter()
        plain.formatOptions = [.withInternetDateTime]
        if let date = plain.date(from: raw) { return date }
        let day = DateFormatter()
        day.calendar = Calendar(identifier: .gregorian)
        day.locale = Locale(identifier: "en_US_POSIX")
        day.timeZone = TimeZone(secondsFromGMT: 0)
        day.dateFormat = "yyyy-MM-dd"
        return day.date(from: String(raw.prefix(10)))
    }
}

extension ToolConnection: Decodable {
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = container.flexibleString(.id) ?? UUID().uuidString
        name = container.flexibleString(.name) ?? "Connection"
        createdAt = APIDate.parse(container.flexibleString(.createdAt))
        lastUsedAt = APIDate.parse(container.flexibleString(.lastUsedAt))
    }

    private enum CodingKeys: String, CodingKey {
        case id, name, createdAt, lastUsedAt
    }
}

extension AccessTokenRecord: Decodable {
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = container.flexibleString(.id) ?? UUID().uuidString
        name = container.flexibleString(.name) ?? "Token"
        createdAt = APIDate.parse(container.flexibleString(.createdAt))
        lastUsedAt = APIDate.parse(container.flexibleString(.lastUsedAt))
    }

    private enum CodingKeys: String, CodingKey {
        case id, name, createdAt, lastUsedAt
    }
}

extension IssuedAccessToken: Decodable {
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        if let inner = try? container.decode(IssuedWire.self, forKey: .token) {
            id = inner.id ?? UUID().uuidString
            name = inner.name ?? "abbl"
            createdAt = APIDate.parse(inner.createdAt)
            secret = inner.secret ?? inner.token ?? container.flexibleString(.secret) ?? ""
        } else {
            id = container.flexibleString(.id) ?? UUID().uuidString
            name = container.flexibleString(.name) ?? "abbl"
            createdAt = APIDate.parse(container.flexibleString(.createdAt))
            secret = container.flexibleString(.secret) ?? container.flexibleString(.token) ?? container.flexibleString(.accessToken) ?? ""
        }
        if secret.isEmpty { throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "missing token")) }
    }

    private enum CodingKeys: String, CodingKey {
        case id, name, createdAt, secret, token, accessToken
    }

    private struct IssuedWire: Decodable {
        var id: String?
        var name: String?
        var createdAt: String?
        var secret: String?
        var token: String?
    }
}

extension ConnectionsDirectory: Decodable {
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let connectionRows = (try? container.decode([TolerantDecodable<ToolConnection>].self, forKey: .connections)) ?? []
        let tokenRows = (try? container.decode([TolerantDecodable<AccessTokenRecord>].self, forKey: .tokens)) ?? []
        connections = connectionRows.compactMap(\.value)
        tokens = tokenRows.compactMap(\.value)
    }

    private enum CodingKeys: String, CodingKey {
        case connections, tokens
    }
}

extension DeletedMeal: Decodable {
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        deletedAt = APIDate.parse(container.flexibleString(.deletedAt))
        if let nested = try? container.decode(Meal.self, forKey: .meal) {
            meal = nested
            id = nested.id
            return
        }
        guard let mealID = container.flexibleString(.id),
              let date = container.flexibleString(.date),
              let time = container.flexibleString(.time),
              let items = try? container.decode([Ingredient].self, forKey: .items),
              let totals = try? container.decode(NutrientTotal.self, forKey: .totals) else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "missing meal"))
        }
        let slot = container.flexibleString(.meal)
        let source = (try? container.decodeIfPresent(MealOrigin.self, forKey: .source)) ?? nil
        meal = Meal(id: mealID, date: date, time: time, meal: slot, source: source, items: items, totals: totals)
        id = mealID
    }

    private enum CodingKeys: String, CodingKey {
        case id, date, time, meal, source, items, totals, deletedAt
    }
}

struct RestoredMealBox: Decodable {
    var meal: Meal
}

struct DeletedMealsBox: Decodable {
    var meals: [DeletedMeal]

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let rows = (try? container.decode([TolerantDecodable<DeletedMeal>].self, forKey: .meals)) ?? []
        meals = rows.compactMap(\.value)
    }

    private enum CodingKeys: String, CodingKey { case meals }
}

private extension KeyedDecodingContainer {
    func flexibleString(_ key: Key) -> String? {
        if let text = try? decodeIfPresent(String.self, forKey: key) { return text }
        if let number = try? decodeIfPresent(Double.self, forKey: key) { return String(number) }
        return nil
    }
}
