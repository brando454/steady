import Foundation

struct WidgetSnapshot: Codable, Equatable {
  var date: String
  var updatedAt: Date
  var line: String
  var breaks: Int
  var evenings: Int

  /// Yesterday's snapshot must not keep showing as today.
  func forCivilDay(_ day: String, at date: Date) -> WidgetSnapshot {
    guard self.date != day else { return self }
    return WidgetSnapshot(date: day, updatedAt: date, line: "Move today", breaks: 0, evenings: 0)
  }
}

enum AppGroup {
  static let id = "group.com.brando454.steady"
  private static let snapshotKey = "widget.snapshot"
  private static let tokenKey = "session.token"

  static var defaults: UserDefaults {
    UserDefaults(suiteName: id) ?? .standard
  }

  static func saveSnapshot(_ snapshot: WidgetSnapshot) {
    guard let data = try? JSONEncoder().encode(snapshot) else { return }
    defaults.set(data, forKey: snapshotKey)
  }

  static func loadSnapshot() -> WidgetSnapshot? {
    guard let data = defaults.data(forKey: snapshotKey) else { return nil }
    return try? JSONDecoder().decode(WidgetSnapshot.self, from: data)
  }

  static func saveToken(_ token: String) {
    defaults.set(token, forKey: tokenKey)
  }

  static func token() -> String? {
    let value = defaults.string(forKey: tokenKey)?.trimmingCharacters(in: .whitespacesAndNewlines)
    return value?.isEmpty == false ? value : nil
  }

  static func clearToken() {
    defaults.removeObject(forKey: tokenKey)
  }
}
