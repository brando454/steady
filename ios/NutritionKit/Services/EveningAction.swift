import Foundation
import UserNotifications

/// Route by the scheduled civil date. The rolling notification identifiers alone
/// cannot identify a date, and the selected day in the UI might be different.
struct EveningAction: Equatable {
    static let categoryID = "abbl.evening.check-in"
    static let completeID = "abbl.evening.complete"
    static let snoozeID = "abbl.evening.snooze"
    static let retryCategoryID = "abbl.evening.retry"
    static let retryPrefix = "abbl.evening.retry."
    static let retryIDs = (1...31).map { retryPrefix + String($0) }
    private static let bindingKey = "abbl.evening.actionBinding"
    let date: String
    let scope: String

    private static var complete: UNNotificationAction {
        UNNotificationAction(identifier: completeID, title: "Mark day complete", options: [.authenticationRequired])
    }

    static var category: UNNotificationCategory {
        let snooze = UNNotificationAction(identifier: snoozeID, title: "Remind me in an hour",
                                          options: [.authenticationRequired])
        return UNNotificationCategory(identifier: categoryID, actions: [complete, snooze], intentIdentifiers: [], options: [])
    }

    static var retryCategory: UNNotificationCategory {
        UNNotificationCategory(identifier: retryCategoryID, actions: [complete], intentIdentifiers: [], options: [])
    }

    var snoozeRequestID: String { Self.snoozeID + "." + scope + "." + date }

    func snoozeRequest(body: String, delay: TimeInterval) -> UNNotificationRequest {
        let content = UNMutableNotificationContent()
        configure(content)
        content.title = "Evening check-in"
        content.subtitle = dayStamp(date)
        // A late snooze can arrive after midnight. Its actions still refer to the original log.
        content.body = body.replacingOccurrences(of: "today’s", with: "your")
        content.threadIdentifier = "abbl.evening"
        content.sound = .default
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: delay, repeats: false)
        return UNNotificationRequest(identifier: snoozeRequestID, content: content, trigger: trigger)
    }

    // Only this random reference and the date go in notification metadata.
    // Disabling reminders or signing out invalidates even an already-delivered action.
    static func scope(for account: String, defaults: UserDefaults) -> String {
        let binding = defaults.dictionary(forKey: bindingKey)
        if binding?["owner"] as? String == account, let scope = binding?["scope"] as? String { return scope }
        let scope = UUID().uuidString
        defaults.set(["owner": account, "scope": scope], forKey: bindingKey)
        return scope
    }

    static func invalidate(in defaults: UserDefaults) {
        defaults.removeObject(forKey: bindingKey)
    }

    func owner(in defaults: UserDefaults) -> String? {
        guard let binding = defaults.dictionary(forKey: Self.bindingKey),
              binding["scope"] as? String == scope, let owner = binding["owner"] as? String,
              defaults.bool(forKey: "abbl.evening.\(owner).enabled") else { return nil }
        return owner
    }

    private var slot: String { String(Int(date.suffix(2)) ?? 0) }
    static func retryID(for date: String) -> String { retryPrefix + String(Int(date.suffix(2)) ?? 0) }
    var retryID: String { Self.retryID(for: date) }

    func configure(_ content: UNMutableNotificationContent) {
        content.categoryIdentifier = Self.categoryID
        content.userInfo = ["date": date, "scope": scope]
    }

    static func parse(actionID: String, request: UNNotificationRequest, now: Date = Date()) -> Self? {
        guard actionID == completeID || actionID == snoozeID else { return nil }
        return decode(request, allowRetry: actionID == completeID, now: now)
    }

    /// Opening a reminder never performs either background action.
    static func openTarget(_ request: UNNotificationRequest, now: Date = Date()) -> Self? {
        decode(request, allowRetry: true, now: now)
    }

    private static func decode(_ request: UNNotificationRequest, allowRetry: Bool, now: Date) -> Self? {
        let category = request.content.categoryIdentifier
        guard category == categoryID || category == retryCategoryID,
              let scope = request.content.userInfo["scope"] as? String, UUID(uuidString: scope) != nil,
              let date = request.content.userInfo["date"] as? String, date.utf8.count == 10 else { return nil }
        let calendar = Calendar(identifier: .gregorian)
        let day = dateFrom(day: date, time: "12:00", calendar: calendar)
        guard localDayString(day, calendar: calendar) == date, date <= localDayString(now, calendar: calendar) else { return nil }
        let action = Self(date: date, scope: scope)
        // Older builds also used the check-in category for failed completion attempts.
        if request.identifier == action.retryID, request.trigger == nil {
            return allowRetry ? action : nil
        }
        guard category == categoryID else { return nil }
        if request.identifier == action.snoozeRequestID,
           let trigger = request.trigger as? UNTimeIntervalNotificationTrigger,
           !trigger.repeats, trigger.timeInterval > 0, trigger.timeInterval <= 3600 {
            return action
        }
        guard request.identifier == EveningNotice.prefix + action.slot,
              let trigger = request.trigger as? UNCalendarNotificationTrigger, !trigger.repeats else { return nil }
        let scheduled = trigger.dateComponents
        let expected = calendar.dateComponents([.year, .month, .day], from: day)
        guard scheduled.year == expected.year, scheduled.month == expected.month, scheduled.day == expected.day else { return nil }
        return action
    }

    var retryRequest: UNNotificationRequest {
        let content = UNMutableNotificationContent()
        content.title = "Couldn’t confirm completion for \(date)"
        content.body = "Check your connection. Touch and hold to retry, or open abbl to check your log."
        configure(content)
        content.categoryIdentifier = Self.retryCategoryID
        return UNNotificationRequest(identifier: retryID, content: content, trigger: nil)
    }

    enum Result: Equatable { case saved, unconfirmed, ignored }
}
