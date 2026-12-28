import Foundation

/// Live client. Request and error logs stay off: no emails, meal names, notes, or photos.
@MainActor
final class LiveABBLAPI: ABBLAPI {
    var token: String?
    private let base: URL
    private let session: URLSession

    init(base: URL = APIConfig.baseURL, notificationAction: Bool = false) {
        self.base = base
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 90
        // Notification actions have limited execution time and can offer an explicit retry.
        configuration.timeoutIntervalForResource = notificationAction ? 9 : 130
        configuration.waitsForConnectivity = !notificationAction
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        session = URLSession(configuration: configuration)
    }

    func redeem(code: String, name: String?) async throws -> AuthSession {
        struct Body: Encodable {
            var code: String
            var name: String?
        }
        let session: AuthSession = try await send("POST", "auth/redeem", encodable: Body(code: code, name: name), timeout: 90, signingIn: true)
        token = session.token
        return session
    }

    func logout() async throws {
        let _: OKBody = try await send("POST", "auth/logout")
        token = nil
    }

    func me() async throws -> ABUser {
        let box: UserBox = try await send("GET", "me")
        return box.user
    }

    func directory() async throws -> FamilyDirectory {
        try await send("GET", "admin/invites")
    }

    func createInvite(name: String, email: String?) async throws -> IssuedInvite {
        struct Body: Encodable {
            var name: String
            var email: String?
        }
        return try await send("POST", "admin/invites", encodable: Body(name: name, email: email))
    }

    func revokeInvite(id: String) async throws {
        let _: OKBody = try await send("DELETE", "admin/invites/\(id)")
    }

    func disableUser(id: String) async throws {
        let _: OKBody = try await send("DELETE", "admin/users/\(id)")
    }

    func reinvite(userId: String) async throws -> IssuedInvite {
        try await send("POST", "admin/users/\(userId)/invite")
    }

    func targets() async throws -> Nutrients? {
        let box: TargetsBox = try await send("GET", "targets")
        return box.targets
    }

    func saveTargets(_ nutrients: Nutrients) async throws -> Nutrients {
        let box: TargetsBox = try await send("PUT", "targets", encodable: nutrients)
        guard let targets = box.targets else { throw ABBLError.decoding() }
        return targets
    }

    func suggest(_ profile: TargetProfile) async throws -> Nutrients {
        let box: TargetsBox = try await send("POST", "targets/suggest", encodable: profile)
        guard let targets = box.targets else { throw ABBLError.decoding() }
        return targets
    }

    func searchFoods(_ query: String) async throws -> [FoodHit] {
        let box: FoodsBox = try await send("GET", "foods/search", query: [URLQueryItem(name: "q", value: query)])
        return box.foods
    }

    func searchRestaurants(_ query: String) async throws -> [FoodHit] {
        let box: ItemsBox = try await send("GET", "restaurants/search", query: [URLQueryItem(name: "q", value: query)])
        return box.items
    }

    func barcode(_ upc: String) async throws -> FoodHit {
        let box: FoodBox = try await send("GET", "foods/barcode/\(upc)")
        return box.food
    }

    func estimate(photos: [Data], note: String?, target: EstimateTarget?, correction: String?) async throws -> [EstimateIngredient] {
        let payload = EstimateBody(
            photos: photos.map { $0.base64EncodedString() },
            note: note,
            target: target,
            correction: correction
        )
        let box: EstimateBox = try await send("POST", "estimate", encodable: payload, timeout: 120)
        return box.ingredients
    }

    func labelScan(photo: Data) async throws -> LabelScan {
        struct Body: Encodable { var photo: String }
        return try await send("POST", "label-scan", encodable: Body(photo: photo.base64EncodedString()), timeout: 120)
    }

    func recipeHelper(description: String, messages: [HelperMessage]) async throws -> HelperReply {
        struct Body: Encodable {
            var description: String
            var messages: [HelperMessage]
        }
        return try await send("POST", "recipe-helper", encodable: Body(description: description, messages: messages), timeout: 120)
    }

    func recipes() async throws -> [Recipe] {
        let box: RecipesBox = try await send("GET", "recipes")
        return box.recipes
    }

    func saveRecipe(_ recipe: RecipeWrite, id: String?) async throws -> Recipe {
        if let id {
            let box: RecipeBox = try await send("PUT", "recipes/\(id)", encodable: recipe)
            return box.recipe
        }
        let box: RecipeBox = try await send("POST", "recipes", encodable: recipe)
        return box.recipe
    }

    func deleteRecipe(id: String) async throws {
        let _: OKBody = try await send("DELETE", "recipes/\(id)")
    }

    func shareRecipe(id: String, share: ShareWrite) async throws {
        let _: ShareAck = try await send("POST", "recipes/\(id)/share", encodable: share)
    }

    func day(_ date: String) async throws -> DayLog {
        try await send("GET", "days/\(date)")
    }

    func setLoggingStatus(_ status: LoggingStatus, date: String) async throws -> DayLoggingMarker {
        try await send("PUT", "days/\(date)/status", body: ["status": status.rawValue])
    }

    func mealHistory(start: String, end: String) async throws -> [Meal] {
        struct History: Decodable { var meals: [Meal] }
        do {
            let response: History = try await send("GET", "meal-history", query: [
                URLQueryItem(name: "start", value: start), URLQueryItem(name: "end", value: end)
            ])
            return response.meals
        } catch let error as ABBLError where error.notFound {
            // Older compatible backend: preserve the old day reads.
            var date = dateFrom(day: start, time: "12:00")
            var meals: [Meal] = []
            for _ in 0..<31 {
                let value = localDayString(date)
                if value > end { break }
                meals.append(contentsOf: try await day(value).meals)
                guard let next = Calendar.current.date(byAdding: .day, value: 1, to: date) else { break }
                date = next
            }
            return meals
        }
    }

    func createMeal(_ meal: MealWrite) async throws -> Meal {
        let box: MealBox = try await send("POST", "meals", encodable: meal)
        return box.meal
    }

    func updateMeal(id: String, meal: MealWrite) async throws -> Meal {
        let box: MealBox = try await send("PUT", "meals/\(id)", encodable: meal)
        return box.meal
    }

    func deleteMeal(id: String) async throws {
        let _: OKBody = try await send("DELETE", "meals/\(id)")
    }

    func connections() async throws -> ConnectionsDirectory {
        try await send("GET", APIContract.connections)
    }

    func createAccessToken(name: String) async throws -> IssuedAccessToken {
        struct Body: Encodable { var name: String }
        return try await send("POST", APIContract.tokens, encodable: Body(name: name))
    }

    func revokeAccessToken(id: String) async throws {
        let _: OKBody = try await send("DELETE", APIContract.token(id))
    }

    func deletedMeals() async throws -> [DeletedMeal] {
        let box: DeletedMealsBox = try await send("GET", APIContract.deletedMeals)
        return box.meals
    }

    func restoreMeal(id: String) async throws -> Meal {
        let box: RestoredMealBox = try await send("POST", APIContract.restoreMeal(id))
        return box.meal
    }

    private func send<T: Decodable>(
        _ method: String,
        _ path: String,
        query: [URLQueryItem] = [],
        body: [String: String]? = nil,
        timeout: TimeInterval = 90,
        signingIn: Bool = false
    ) async throws -> T {
        let data = body.flatMap { try? JSONEncoder.abbl.encode($0) }
        return try await send(method, path, query: query, raw: data, timeout: timeout, signingIn: signingIn)
    }

    private func send<T: Decodable, Body: Encodable>(
        _ method: String,
        _ path: String,
        query: [URLQueryItem] = [],
        encodable: Body,
        timeout: TimeInterval = 90,
        signingIn: Bool = false
    ) async throws -> T {
        let data = try JSONEncoder.abbl.encode(encodable)
        return try await send(method, path, query: query, raw: data, timeout: timeout, signingIn: signingIn)
    }

    private func send<T: Decodable>(
        _ method: String,
        _ path: String,
        query: [URLQueryItem] = [],
        raw: Data?,
        timeout: TimeInterval,
        signingIn: Bool
    ) async throws -> T {
        try Task.checkCancellation()
        guard let url = makeURL(path, query: query) else { throw ABBLError(text: "That request could not be built.") }
        var request = URLRequest(url: url, timeoutInterval: timeout)
        request.httpMethod = method
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if let raw {
            request.httpBody = raw
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        if let token {
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch let error as URLError {
            if error.code == .cancelled { throw CancellationError() }
            if error.code == .timedOut { throw ABBLError.timeout() }
            throw ABBLError.offline()
        }
        guard let http = response as? HTTPURLResponse else { throw ABBLError.decoding() }
        if (200..<300).contains(http.statusCode) {
            if T.self == OKBody.self, data.isEmpty {
                return OKBody(ok: true) as! T
            }
            do {
                return try JSONDecoder.abbl.decode(T.self, from: data)
            } catch {
                throw ABBLError.decoding()
            }
        }
        let message = (try? JSONDecoder.abbl.decode(ErrorBody.self, from: data))?.error
        switch http.statusCode {
        case 401:
            if signingIn { throw ABBLError(text: "That code didn't work. Check it and try again.") }
            throw ABBLError.unauthorized()
        case 403:
            if signingIn { throw ABBLError(text: "This account has been turned off.") }
            throw ABBLError(text: message ?? "This account has been turned off.")
        case 404:
            throw ABBLError(text: message ?? "Nothing matched that.", notFound: true)
        case 429:
            throw ABBLError(text: message ?? "Too many tries. Wait a few minutes.")
        case 503:
            throw ABBLError(text: message ?? "That part of the server isn't ready yet.")
        case 400:
            throw ABBLError(text: message ?? "That didn't look right.")
        default:
            throw ABBLError(text: message ?? "The server had a problem. Try again.")
        }
    }

    private func makeURL(_ path: String, query: [URLQueryItem]) -> URL? {
        guard var components = URLComponents(url: base, resolvingAgainstBaseURL: false) else { return nil }
        var allowed = CharacterSet.urlPathAllowed
        allowed.remove(charactersIn: "@/:?#[]")
        let encoded = path.split(separator: "/", omittingEmptySubsequences: false).map { segment in
            String(segment).addingPercentEncoding(withAllowedCharacters: allowed) ?? String(segment)
        }.joined(separator: "/")
        let prefix = components.percentEncodedPath
        components.percentEncodedPath = prefix.hasSuffix("/") ? prefix + encoded : prefix + "/" + encoded
        if !query.isEmpty { components.queryItems = query }
        return components.url
    }
}

private struct OKBody: Decodable {
    var ok: Bool?
}

private struct ErrorBody: Decodable {
    var error: String
}

private struct UserBox: Decodable { var user: ABUser }
private struct TargetsBox: Decodable { var targets: Nutrients? }
private struct FoodsBox: Decodable { var foods: [FoodHit] }
private struct ItemsBox: Decodable { var items: [FoodHit] }
private struct FoodBox: Decodable { var food: FoodHit }
private struct EstimateBox: Decodable {
    var ingredients: [EstimateIngredient]

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let rows = try container.decodeIfPresent([TolerantDecodable<EstimateIngredient>].self, forKey: .ingredients) ?? []
        ingredients = rows.compactMap(\.value)
    }

    private enum CodingKeys: String, CodingKey { case ingredients }
}
private struct RecipesBox: Decodable { var recipes: [Recipe] }
private struct RecipeBox: Decodable { var recipe: Recipe }
private struct MealBox: Decodable { var meal: Meal }
private struct ShareAck: Decodable {
    var recipe: Recipe?
    var favorite: FavoriteAck?
}

private struct FavoriteAck: Decodable {
    var id: String
    var name: String
}
