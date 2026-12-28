import Foundation

/// One client for `https://steady-re7n.onrender.com/api/abbl/v1`.
/// Shapes follow `docs/abbl-api.md`. Round 5 fields are on Steady PR 34.
/// Keep every request in this type so a contract tweak stays in one place.
@MainActor
protocol ABBLAPI: AnyObject {
    var token: String? { get set }
    func redeem(code: String, name: String?) async throws -> AuthSession
    func logout() async throws
    func me() async throws -> ABUser
    func directory() async throws -> FamilyDirectory
    func createInvite(name: String, email: String?) async throws -> IssuedInvite
    func revokeInvite(id: String) async throws
    func disableUser(id: String) async throws
    func reinvite(userId: String) async throws -> IssuedInvite
    func targets() async throws -> Nutrients?
    func saveTargets(_ nutrients: Nutrients) async throws -> Nutrients
    func suggest(_ profile: TargetProfile) async throws -> Nutrients
    func searchFoods(_ query: String) async throws -> [FoodHit]
    func searchRestaurants(_ query: String) async throws -> [FoodHit]
    func barcode(_ upc: String) async throws -> FoodHit
    func estimate(photos: [Data], note: String?, target: EstimateTarget?, correction: String?) async throws -> [EstimateIngredient]
    func labelScan(photo: Data) async throws -> LabelScan
    func recipeHelper(description: String, messages: [HelperMessage]) async throws -> HelperReply
    func recipes() async throws -> [Recipe]
    func saveRecipe(_ recipe: RecipeWrite, id: String?) async throws -> Recipe
    func deleteRecipe(id: String) async throws
    func shareRecipe(id: String, share: ShareWrite) async throws
    func day(_ date: String) async throws -> DayLog
    func setLoggingStatus(_ status: LoggingStatus, date: String) async throws -> DayLoggingMarker
    func mealHistory(start: String, end: String) async throws -> [Meal]
    func createMeal(_ meal: MealWrite) async throws -> Meal
    func updateMeal(id: String, meal: MealWrite) async throws -> Meal
    func deleteMeal(id: String) async throws
    func connections() async throws -> ConnectionsDirectory
    func createAccessToken(name: String) async throws -> IssuedAccessToken
    func revokeAccessToken(id: String) async throws
    func deletedMeals() async throws -> [DeletedMeal]
    func restoreMeal(id: String) async throws -> Meal
}

extension ABBLAPI {
    // Compatibility for older/test clients. Do not silently claim a status was saved.
    func setLoggingStatus(_ status: LoggingStatus, date: String) async throws -> DayLoggingMarker {
        throw ABBLError(text: "Logging status isn't available on this connection yet.")
    }
    func mealHistory(start: String, end: String) async throws -> [Meal] {
        var date = dateFrom(day: start, time: "12:00")
        var result: [Meal] = []
        for _ in 0..<31 {
            let dayString = localDayString(date)
            if dayString > end { break }
            result.append(contentsOf: try await day(dayString).meals)
            guard let next = Calendar.current.date(byAdding: .day, value: 1, to: date) else { break }
            date = next
        }
        return result
    }
}

enum APIConfig {
    static let baseURL = URL(string: "https://steady-re7n.onrender.com/api/abbl/v1")!
}

struct JSONBox<T: Decodable>: Decodable {
    var value: T
}

extension JSONDecoder {
    static let abbl: JSONDecoder = {
        let decoder = JSONDecoder()
        return decoder
    }()
}

extension JSONEncoder {
    static let abbl: JSONEncoder = {
        let encoder = JSONEncoder()
        return encoder
    }()
}
