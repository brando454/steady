import Foundation


protocol HealthWriting: AnyObject {
    func requestAccess() async -> Bool
    func sync(mealID: String, title: String, when: Date, nutrients: Nutrients, enabled: Bool) async
    func remove(mealID: String) async
}

// Standalone Abbl remains responsible for its Health entries.
final class HealthStore: HealthWriting {
    func setUser(_ id: String) {}
    func requestAccess() async -> Bool { false }
    func sync(mealID: String, title: String, when: Date, nutrients: Nutrients, enabled: Bool) async {}
    func remove(mealID: String) async {}
}
