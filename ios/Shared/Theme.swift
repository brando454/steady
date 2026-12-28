import SwiftUI
import UIKit

enum Theme {
  static let bg = adaptive(0xF9F7F2, 0x121B16)
  static let card = adaptive(0xFFFFFF, 0x1F2B24)
  static let text = adaptive(0x242A25, 0xECF2EB)
  static let muted = adaptive(0x626A61, 0xB6C4B9)
  static let line = adaptive(0xE5E4DB, 0x37473D)
  static let accent = adaptive(0x35634E, 0xA4D6B7)
  static let accentSoft = adaptive(0xE7EFE7, 0x253D30)
  static let onAccent = adaptive(0xFFFFFF, 0x121B16)
  static let fill = adaptive(0xF0EEE6, 0x2A382F)
  static let ok = adaptive(0x0D6B40, 0x8EE0B5)
  static let danger = adaptive(0x9D2C22, 0xFFB4AB)
  static let warn = adaptive(0x8A5600, 0xF0C27A)
  static let foot = adaptive(0x8A97A8, 0x7D8B9C)
  static let accentUI = UIColor { traits in UIColor(hex: traits.userInterfaceStyle == .dark ? 0xA4D6B7 : 0x35634E) }
  static let onAccentUI = UIColor { traits in UIColor(hex: traits.userInterfaceStyle == .dark ? 0x121B16 : 0xFFFFFF) }

  private static func adaptive(_ light: UInt, _ dark: UInt) -> Color {
    Color(uiColor: UIColor { traits in
      UIColor(hex: traits.userInterfaceStyle == .dark ? dark : light)
    })
  }
}

extension UIColor {
  convenience init(hex: UInt) {
    self.init(
      red: CGFloat((hex >> 16) & 0xFF) / 255,
      green: CGFloat((hex >> 8) & 0xFF) / 255,
      blue: CGFloat(hex & 0xFF) / 255,
      alpha: 1
    )
  }
}

enum Format {
  static func grouped(_ value: Double) -> String {
    let number = Int(abs(value).rounded())
    let formatter = NumberFormatter()
    formatter.numberStyle = .decimal
    formatter.groupingSeparator = ","
    return formatter.string(from: NSNumber(value: number)) ?? "\(number)"
  }

  static func qty(_ value: Double) -> String {
    let rounded = (value * 10).rounded() / 10
    if abs(rounded - rounded.rounded()) < 0.001 {
      return String(Int(rounded.rounded()))
    }
    return String(format: "%.1f", rounded)
  }

  static func qty(_ value: Double?) -> String {
    guard let value else { return "" }
    return qty(value)
  }

  static func clock(_ seconds: Int) -> String {
    let safe = max(0, seconds)
    return String(format: "%d:%02d", safe / 60, safe % 60)
  }

  static func performance(weight: Double?, reps: Double?, measure: String, perSide: Bool) -> String {
    if measure == "cardio" { return "Cardio" }
    let side = perSide ? " / side" : ""
    if measure == "meters" {
      let load = (weight ?? 0) > 0 ? "\(qty(weight ?? 0)) lb" : "Bodyweight"
      let distance = reps == nil ? "—" : "\(qty(reps ?? 0)) m"
      return "\(load) × \(distance)"
    }
    if (weight ?? 0) <= 0 {
      guard let reps else { return "—" }
      return "\(qty(reps)) reps\(side)"
    }
    let repsText = reps == nil ? "—" : qty(reps ?? 0)
    return "\(qty(weight ?? 0)) lb × \(repsText)\(side)"
  }
}

enum Boise {
  static let zone = TimeZone(identifier: "America/Boise") ?? TimeZone(secondsFromGMT: -6 * 3600)!

  static func civil(_ date: Date = Date()) -> String {
    let formatter = DateFormatter()
    formatter.calendar = Calendar(identifier: .gregorian)
    formatter.timeZone = zone
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.dateFormat = "yyyy-MM-dd"
    return formatter.string(from: date)
  }

  static func weekStart(_ civilDate: String) -> String {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = zone
    let formatter = DateFormatter()
    formatter.calendar = calendar
    formatter.timeZone = zone
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.dateFormat = "yyyy-MM-dd"
    guard let date = formatter.date(from: civilDate) else { return civilDate }
    let weekday = calendar.component(.weekday, from: date)
    let sinceMonday = (weekday + 5) % 7
    let start = calendar.date(byAdding: .day, value: -sinceMonday, to: date) ?? date
    return formatter.string(from: start)
  }

  static func hour(_ date: Date = Date()) -> Int {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = zone
    return calendar.component(.hour, from: date)
  }

  static func nextMidnight(after date: Date = Date()) -> Date {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = zone
    let start = calendar.startOfDay(for: date)
    return calendar.date(byAdding: .day, value: 1, to: start) ?? date.addingTimeInterval(24 * 60 * 60)
  }

  static func timeValue(_ date: Date = Date()) -> String {
    let formatter = DateFormatter()
    formatter.calendar = Calendar(identifier: .gregorian)
    formatter.timeZone = zone
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.dateFormat = "HH:mm"
    return formatter.string(from: date)
  }

  static func updatedLine(_ date: Date) -> String {
    let formatter = DateFormatter()
    formatter.calendar = Calendar(identifier: .gregorian)
    formatter.timeZone = zone
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.dateFormat = "h:mm a"
    return "Updated \(formatter.string(from: date))"
  }
}
