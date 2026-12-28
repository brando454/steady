import SwiftUI

public struct FoodSummary: Identifiable, Equatable {
    public let id: String
    public let calories: Int
    public let protein: Int
    public let carbs: Int
    public let fat: Int
    public let meals: Int

    init(day: String, meals: [Meal]) {
        id = day
        self.meals = meals.count
        func total(_ key: KeyPath<NutrientTotal, Double>) -> Int {
            Int(meals.reduce(0) { $0 + $1.totals[keyPath: key] }.rounded())
        }
        calories = total(\.kcal)
        protein = total(\.proteinG)
        carbs = total(\.carbsG)
        fat = total(\.fatG)
    }
}

@MainActor public final class NutritionBridge: ObservableObject {
    fileprivate let model = AppModel.live()
    @Published public private(set) var owner: String?
    @Published public private(set) var days: [FoodSummary]?
    @Published public private(set) var unavailable = false
    private var revision = 0
    public init() {}
    public var calories: Int { Int(model.targets.kcal.rounded()) }
    public var protein: Int { Int(model.targets.proteinG.rounded()) }
    public var today: FoodSummary? {
        guard let days else { return nil }
        return days.first { $0.id == localDayString() } ?? FoodSummary(day: localDayString(), meals: [])
    }
    public func recent(_ count: Int) -> [FoodSummary] {
        let first = Calendar.current.date(byAdding: .day, value: 1-count, to: Date()) ?? Date()
        return (days ?? []).filter { $0.id >= localDayString(first) && $0.id <= localDayString() }
    }
    public func logMeal() {
        guard model.phase == .ready else { return }
        if model.hasMealDraft { model.noteTab(.log); return }
        if !model.viewingToday {
            model.viewDay = localDayString()
            Task { await model.refreshDay() }
        }
        model.chooseMealSlot(.current())
    }
    public func disconnect() {
        revision += 1
        KeychainStore().clear()
        owner = nil
        days = nil
    }
    public func refresh() async {
        revision += 1
        let current = revision
        let account = model.phase == .ready ? model.user?.id : nil
        if owner != account { days = nil; owner = account }
        unavailable = false
        guard let account else { return }
        do {
            let meals = try await model.recentMeals()
            guard current == revision, model.user?.id == account else { return }
            days = Dictionary(grouping: meals, by: \.date).map { FoodSummary(day: $0.key, meals: $0.value) }.sorted { $0.id > $1.id }
        } catch {
            if current == revision { days = nil; unavailable = true }
        }
    }
}

public struct EatView: View {
    @ObservedObject private var model: AppModel
    @Environment(\.scenePhase) private var phase
    private let bridge: NutritionBridge
    public init(bridge: NutritionBridge) {
        self.bridge = bridge
        model = bridge.model
    }
    public var body: some View {
        RootView().environmentObject(model)
            .task { await model.bootstrap() }
            .onChange(of: model.phase) { _, _ in Task { await bridge.refresh() } }
            .onChange(of: model.day) { _, _ in Task { await bridge.refresh() } }
            .onChange(of: phase) { _, value in
                if value == .active, model.phase == .ready {
                    Task { await model.refreshDay(); await bridge.refresh() }
                }
            }
    }
}
