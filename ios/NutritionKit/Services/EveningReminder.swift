import Foundation
import UserNotifications
import Combine

/// A one-time notification in local wall-clock time. A deficit belongs to one date only.
struct EveningNotice: Equatable {
    static let prefix = "abbl.evening."
    // A 28-day window never contains the same day of the month twice, even in February.
    static let identifiers = (1...31).map { prefix + String($0) }
    let id: String
    let when: DateComponents
    let action: EveningAction
    let body: String

    struct Log {
        let date: String
        let status: LoggingStatus?
        let protein: Double?
    }

    static func message(goal: Double, protein: Double?) -> String {
        let finish = "Review today’s log and mark it complete when you’re done."
        guard goal.isFinite, goal > 0 else { return finish }
        guard let protein, protein.isFinite, protein >= 0 else {
            return "If you haven’t logged any meals yet, you have \(formatAmount(goal)) g of protein left to log. Tap to review your day."
        }
        let gap = goal - protein
        if gap <= 0 { return "Protein goal reached. " + finish }
        let amount = gap < 1 ? "Less than 1" : formatAmount(gap)
        return "\(amount) g of protein left to log toward your goal. " + finish
    }

    static func plan(now: Date, calendar: Calendar, minute: Int, goal: Double, log: Log?, scope: String) -> [EveningNotice] {
        var slots = Calendar(identifier: .gregorian)
        slots.timeZone = calendar.timeZone
        let start = calendar.startOfDay(for: now)
        let current = log?.date == localDayString(now, calendar: calendar) ? log : nil
        let elapsed = calendar.component(.hour, from: now) * 60 + calendar.component(.minute, from: now)
        let fallback = message(goal: goal, protein: nil)
        return (0..<28).compactMap { offset in
            if offset == 0 && (elapsed >= minute || current?.status == .complete) { return nil }
            guard let date = calendar.date(byAdding: .day, value: offset, to: start) else { return nil }
            var components = slots.dateComponents([.year, .month, .day], from: date)
            components.hour = minute / 60
            components.minute = minute % 60
            let body = offset == 0 ? message(goal: goal, protein: current?.protein) : fallback
            let id = prefix + String(slots.component(.day, from: date))
            let action = EveningAction(date: localDayString(date, calendar: slots), scope: scope)
            return EveningNotice(id: id, when: components, action: action, body: body)
        }
    }
}

@MainActor
protocol EveningDelivery {
    func allowed(request: Bool) async throws -> Bool
    func cancel(_ identifiers: [String])
    func schedule(_ notice: EveningNotice, onError: @escaping @MainActor () -> Void)
    func scheduleSnooze(_ request: UNNotificationRequest, completion: @escaping @MainActor (Bool) -> Void)
}

@MainActor
struct LocalEveningDelivery: EveningDelivery {
    private let center = UNUserNotificationCenter.current()

    func allowed(request: Bool) async throws -> Bool {
        let settings = await center.notificationSettings()
        if request && settings.authorizationStatus == .notDetermined {
            return try await center.requestAuthorization(options: [.alert, .sound])
        }
        return [.authorized, .provisional, .ephemeral].contains(settings.authorizationStatus)
    }

    func cancel(_ identifiers: [String]) {
        center.removePendingNotificationRequests(withIdentifiers: identifiers)
        center.removeDeliveredNotifications(withIdentifiers: identifiers)
    }

    func scheduleSnooze(_ request: UNNotificationRequest, completion: @escaping @MainActor (Bool) -> Void) {
        center.add(request) { error in
            let success = error == nil
            Task { @MainActor in completion(success) }
        }
    }

    static func request(for notice: EveningNotice) -> UNNotificationRequest {
        let content = UNMutableNotificationContent()
        notice.action.configure(content)
        content.title = "Evening check-in"
        content.subtitle = dayStamp(notice.action.date)
        content.body = notice.body
        content.sound = .default
        content.threadIdentifier = "abbl.evening"
        let trigger = UNCalendarNotificationTrigger(dateMatching: notice.when, repeats: false)
        return UNNotificationRequest(identifier: notice.id, content: content, trigger: trigger)
    }

    func schedule(_ notice: EveningNotice, onError: @escaping @MainActor () -> Void) {
        center.add(Self.request(for: notice)) { error in
            if error != nil { Task { @MainActor in onError() } }
        }
    }
}

@MainActor
final class EveningReminder: ObservableObject {
    @Published private(set) var enabled = false
    @Published private(set) var minute = 20 * 60
    @Published private(set) var asking = false
    @Published private(set) var blocked = false
    @Published private(set) var problem: String?
    private let defaults: UserDefaults
    private let delivery: any EveningDelivery
    private let now: () -> Date
    private var account: String?
    private var key: String { "abbl.evening." + (account ?? "") }
    private var goal: Double = 0
    private var log: EveningNotice.Log?
    private var scheduled: [String: EveningNotice] = [:]
    // Persist only deadlines. iOS owns the notification content. Key by scope and full
    // date so the one-off can survive a cold launch without reusing a daily slot.
    private static let snoozeKey = "abbl.evening.snoozes"
    private var snoozeWrites: [String: UUID] = [:]
    private var deadlines: [String: Date] {
        get { defaults.dictionary(forKey: Self.snoozeKey) as? [String: Date] ?? [:] }
        set { defaults.set(newValue, forKey: Self.snoozeKey) }
    }
    private var permissionVersion = 0
    private var readVersion = 0
    private var lastGoalSave = -1
    private var lastStatusSave = -1

    init(defaults: UserDefaults, delivery: any EveningDelivery, now: @escaping () -> Date = Date.init) {
        self.defaults = defaults
        self.delivery = delivery
        self.now = now
    }

    func start(account: String, savedGoal: Double) {
        if self.account != nil && self.account != account { end() }
        self.account = account
        goal = savedGoal
        let saved = defaults.object(forKey: key + ".minute") as? Int
        minute = saved.flatMap { (0..<1440).contains($0) ? $0 : nil } ?? 20 * 60
        enabled = defaults.bool(forKey: key + ".enabled")
    }

    func end() {
        permissionVersion += 1
        readVersion += 1
        account = nil
        enabled = false
        asking = false
        blocked = false
        problem = nil
        goal = 0
        log = nil
        clear()
    }

    func disable() {
        permissionVersion += 1
        asking = false
        enabled = false
        problem = nil
        defaults.set(false, forKey: key + ".enabled")
        clear()
    }

    private func clear() {
        scheduled.removeAll()
        EveningAction.invalidate(in: defaults)
        delivery.cancel(EveningNotice.identifiers + EveningAction.retryIDs + Array(deadlines.keys))
        defaults.removeObject(forKey: Self.snoozeKey)
    }

    func checkPermission(request: Bool) async {
        guard account != nil, !asking, request || enabled || blocked else { return }
        permissionVersion += 1
        let version = permissionVersion
        asking = request
        defer { if version == permissionVersion { asking = false } }
        do {
            let granted = try await delivery.allowed(request: request)
            guard version == permissionVersion else { return }
            blocked = !granted
            guard granted else { disable(); return }
            if request {
                enabled = true
                defaults.set(true, forKey: key + ".enabled")
            }
            reconcile()
        } catch {
            guard version == permissionVersion else { return }
            problem = "Couldn’t check notification access. Try again."
        }
    }

    func setTime(_ date: Date) {
        guard enabled else { return }
        let calendar = Calendar.current
        minute = calendar.component(.hour, from: date) * 60 + calendar.component(.minute, from: date)
        defaults.set(minute, forKey: key + ".minute")
        reconcile()
    }

    // Keep the reminder independent of the day the user happens to be viewing.
    // A late GET must not undo a newer completion, target save, or sign-out.
    var needsToday: Bool { enabled && log?.date != localDayString(now()) }

    func isCurrent(_ version: Int) -> Bool { account != nil && version == readVersion }

    func readFailed(_ version: Int) {
        guard enabled, isCurrent(version) else { return }
        problem = "Couldn’t sync today’s log. Reminders use your last sync. Open abbl when you’re back online."
    }

    func beginRead(date: String) -> Int? {
        guard account != nil, date == localDayString(now()) else { return nil }
        readVersion += 1
        return readVersion
    }

    func received(_ day: DayLog, version: Int?) {
        guard let version, isCurrent(version), day.date == localDayString(now()) else { return }
        // Keep the protein from a concurrent meal refresh without undoing a later write.
        if version > lastGoalSave, let saved = day.targets { goal = saved.proteinG }
        let status = version > lastStatusSave ? day.loggingStatus : log?.status
        log = EveningNotice.Log(date: day.date, status: status, protein: day.totals.proteinG)
        reconcile()
    }

    func saved(_ marker: DayLoggingMarker) {
        // A completion action can run before the foreground account is initialized.
        if marker.status == .complete { cancelSnooze(for: marker.date) }
        guard account != nil else { return }
        if enabled && marker.status == .complete {
            delivery.cancel([EveningAction.retryID(for: marker.date)])
        }
        guard marker.date == localDayString(now()) else { return }
        lastStatusSave = readVersion
        let protein = log?.date == marker.date ? log?.protein : nil
        log = EveningNotice.Log(date: marker.date, status: marker.status, protein: protein)
        reconcile()
    }

    func savedGoal(_ value: Double) {
        guard account != nil else { return }
        lastGoalSave = readVersion
        goal = value
        reconcile()
    }

    private func reconcile() {
        guard enabled, let account else { return }
        let current = now()
        // On a fresh launch wait for today's server response before replacing its reminder.
        guard log?.date == localDayString(current) else { return }
        let scope = EveningAction.scope(for: account, defaults: defaults)
        problem = nil
        let snoozed = refreshSnooze(scope: scope, at: current)
        let notices = EveningNotice.plan(now: current, calendar: .current, minute: minute, goal: goal, log: log, scope: scope)
            .filter { $0.action.date != snoozed }
        let next = Dictionary(uniqueKeysWithValues: notices.map { ($0.id, $0) })
        let removed = EveningNotice.identifiers.filter { next[$0] == nil }
        delivery.cancel(removed)
        let changes = notices.filter { scheduled[$0.id] != $0 }
        scheduled = next
        for notice in changes {
            delivery.schedule(notice) { [weak self] in
                guard let self, self.scheduled[notice.id] == notice else { return }
                self.scheduled[notice.id] = nil
                self.problem = "Couldn’t schedule a reminder. Reopen abbl to try again."
            }
        }
    }
}

extension EveningReminder {
    /// Wait for iOS to accept the request before returning the notification action.
    func snooze(_ action: EveningAction, body: String) async {
        guard let owner = action.owner(in: defaults), account == nil || account == owner else { return }
        let currentLog = log?.date == action.date ? log : nil
        guard currentLog?.status != .complete else { return }
        let current = now()
        let deadline = current.addingTimeInterval(3600)
        let message = currentLog.map { EveningNotice.message(goal: goal, protein: $0.protein) } ?? body
        deadlines[action.snoozeRequestID] = deadline
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            scheduleSnooze(action, body: message, deadline: deadline, at: current, initial: true) {
                continuation.resume()
            }
        }
    }

    private func cancelSnooze(for date: String) {
        let ids = deadlines.keys.filter { $0.hasSuffix("." + date) }
        guard !ids.isEmpty else { return }
        delivery.cancel(ids)
        for id in ids { deadlines[id] = nil }
    }

    // A meal edit changes the message, never the time the user picked.
    private func refreshSnooze(scope: String, at current: Date) -> String? {
        // Keep recent delivered IDs around for completion and sign-out cleanup.
        let expired = deadlines.filter { current.timeIntervalSince($0.value) > 86400 }.map(\.key)
        if !expired.isEmpty {
            delivery.cancel(expired)
            for id in expired { deadlines[id] = nil }
        }
        guard let log else { return nil }
        if log.status == .complete {
            cancelSnooze(for: log.date)
            return nil
        }
        let action = EveningAction(date: log.date, scope: scope)
        guard let deadline = deadlines[action.snoozeRequestID], deadline > current else { return nil }
        if deadline.timeIntervalSince(current) > 1 {
            let message = EveningNotice.message(goal: goal, protein: log.protein)
            scheduleSnooze(action, body: message, deadline: deadline, at: current)
        }
        return log.date
    }

    private func scheduleSnooze(_ action: EveningAction, body: String, deadline: Date, at current: Date,
                                initial: Bool = false, finished: @escaping @MainActor () -> Void = {}) {
        let request = action.snoozeRequest(body: body, delay: min(3600, deadline.timeIntervalSince(current)))
        let generation = UUID()
        snoozeWrites[request.identifier] = generation
        delivery.scheduleSnooze(request) { [weak self] success in
            defer { finished() }
            guard let self, self.snoozeWrites[request.identifier] == generation else { return }
            self.snoozeWrites[request.identifier] = nil
            // Completion, disabling reminders, or sign-out can race the iOS callback.
            guard let pending = self.deadlines[request.identifier] else {
                self.delivery.cancel([request.identifier])
                return
            }
            if !success && pending == deadline {
                // A failed replacement may leave the previous alert in iOS. Keep its
                // deadline so a later sync, completion or sign-out can still reach it.
                if initial {
                    self.deadlines[request.identifier] = nil
                    self.delivery.cancel([request.identifier])
                }
                self.problem = "Couldn’t schedule the one-hour reminder. Check notification settings."
            }
        }
    }
}
