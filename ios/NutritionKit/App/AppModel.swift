import Foundation
import SwiftUI

@MainActor
final class AppModel: ObservableObject {
    enum Phase: Equatable {
        case launching
        case signedOut
        case needsTargets
        case ready
    }

    @Published var phase: Phase = .launching {
        didSet {
            if phase == .signedOut || phase == .needsTargets {
                pendingCatchUp = nil
                catchUpDate = nil
                catchUpLoading = false
                morningGeneration += 1
                morningLog = nil
                lastStatusWrite = nil
                dayGeneration += 1
                quickAddGeneration += 1
                quickAddMeals = []
                quickAddRemoved = []
                quickAdds = []
                quickAddLibrary = []
                quickAddLocked = false
                quickAddFetchedAt = nil
                day = .empty
                viewDay = localDayString()
            }
        }
    }
    @Published var user: ABUser?
    @Published var demoMode: Bool
    @Published var activityMessage: String?
    @Published var toastText: String?
    @Published var toastLoopTitle: String?
    @Published var targets: Nutrients
    @Published var day = DayLog.empty
    @Published var dayFailed = false
    @Published var savingLoggingStatus = false
    private var lastStatusWrite: (id: UUID, owner: String?, marker: DayLoggingMarker)?
    @Published var showDuplicateWarning = false
    private var duplicateRetry: (() -> Void)?
    private var quickAddInFlight = false
    @Published var recipes: [Recipe] = []
    @Published var invites: [Invite] = []
    @Published var familyUsers: [FamilyUser] = []
    @Published var freshCode: IssuedInvite?
    @Published var freshIDs: Set<String> = []
    @Published var freshMorning = false
    @Published var mealSlot: MealSlot = MealSlot.current()
    /// A chip tap, or "+ Add dinner", holds the slot until the Log tab is left.
    var mealSlotPinned = false
    @Published var preferredUnit: FoodUnit = .grams
    @Published var bodyMeasure: BodyMeasure = .us
    @Published var healthEnabled = false
    @Published var loopEnabled = false
    @Published var loopAuto = false
    @Published private(set) var loopSentIDs: Set<String> = []
    @Published var appearance: Appearance = .system
    @Published var profile = TargetProfile()
    @Published var tab: Tab = .today
    @Published var logPath = NavigationPath()
    @Published var recipePath = NavigationPath()
    @Published var mePath = NavigationPath()
    @Published var foodQuery = ""
    @Published var foodScope: FoodScope = .all
    @Published var foodResults: [FoodHit] = []
    @Published var foodError: String?
    @Published var composerItems: [ComposerItem] = []
    /// The estimate row a food-search pick should replace.
    @Published var replacingMissingID: UUID?
    /// The day shown on Today and used when logging. Past days are allowed.
    @Published var viewDay: String = localDayString() {
        didSet {
            // The date picker in Log may deliberately leave an open review.
            if let catchUpDate, catchUpDate != viewDay {
                self.catchUpDate = nil
                catchUpLoading = false
            }
        }
    }
    @Published private(set) var catchUpDate: String?
    @Published private(set) var catchUpLoading = false
    @Published private(set) var morningLog: DayLog?
    private var pendingCatchUp: EveningAction?
    private var returnToToday = false
    private var morningGeneration = 0
    private var dayGeneration = 0
    private var savedTargetRevision = 0
    private var lastLocalDay = localDayString()
    @Published var connections: [ToolConnection] = []
    @Published var accessTokens: [AccessTokenRecord] = []
    @Published var mcpURL: String = APIContract.mcpURL
    @Published var connectionsUnavailable = false
    /// Shown once after Create access token, then forgotten.
    @Published var issuedSecret: String?
    @Published var deletedMeals: [DeletedMeal] = []
    @Published var deletedUnavailable = false
    @Published var composerQuery = ""
    @Published var composerPhase: ComposerPhase = .compose
    /// The note and photo count shown in the sent bubble. The text field clears after send.
    @Published var composerSentNote = ""
    @Published var composerSentPhotoCount = 0
    /// Opens the Add food sheet from a row that's missing nutrition.
    @Published var requestAddFood = false
    /// Drawn in snapshots. Nil in the running app.
    var previewSheet: LogPreviewSheet?
    /// "save" or "both" when a screenshot should open the save sheet.
    var composerSaveMode: String?
    /// Portion, barcode, and label screens add to the composer instead of logging straight away.
    var returnToComposer = false
    @Published var photos: [MealPhoto] = []
    @Published var reviewItems: [DraftIngredient] = []
    @Published var reviewTitle = "Salmon rice bowl"
    @Published var label: LabelDraft?
    @Published var barcodeFood: FoodHit?
    @Published var barcodeStatus: BarcodeStatus = .scanning
    @Published var barcodeGrams: Double = 170
    @Published var barcodeServings: Double = 1
    @Published var barcodeUnit = "serving"
    /// Reconciled label serving for the product on screen. Nil until a lookup.
    @Published var barcodeReading: BarcodeReading?
    @Published var helperDescription = ""
    @Published var helperEstimating = false
    @Published var helperError: String?
    @Published var photoEstimating = false
    @Published var photoError: String?
    @Published var reviewNotice: String?
    @Published var retargetingPhotoID: UUID?
    @Published var labelReading = false
    @Published var labelError: String?
    @Published var barcodeLooking = false
    @Published var barcodeError: String?
    @Published var helperItems: [DraftIngredient] = []
    @Published var helperQuestions: [String] = []
    @Published var helperNote = ""
    @Published var helperBowls = 0
    @Published var helperOil = ""
    @Published var helperRice = ""
    @Published var builder = RecipeDraft()
    /// Servings read from a recipe page. Nil when the page did not list them.
    @Published var recipePageServings: Double?
    @Published var recipeImporting = false
    @Published var recipeImportError: String?
    @Published var editingRecipeID: String?
    @Published var portionRecipeID: String?
    @Published var portionFraction: Double = 0.25
    @Published var editingMeal: Meal?
    @Published var quickAdds: [QuickAddItem] = []
    @Published var quickAddLibrary: [QuickAddItem] = []
    var toastUndo: (() -> Void)?
    var toastLoop: (() -> Void)?
    private var loopSentDays: [String: String] = [:]
    @Published var busyCount = 0
    var suppressDebugTools = false
    var highlightFamily = false

    private var api: any ABBLAPI
    private let tokens: any TokenStoring
    private let health: any HealthWriting
    private let loop: any LoopOpening
    private let defaults: UserDefaults
    let eveningReminder: EveningReminder
    private var didBootstrap = false
    private var toastTask: Task<Void, Never>?
    private var searchGeneration = 0
    private var quickAddMeals: [Meal] = []
    private var quickAddRemoved: Set<String> = []
    private var quickAddGeneration = 0
    private var quickAddFetchedAt: Date?
    /// Screenshot fixtures set this so a refresh does not replace the row.
    private var quickAddLocked = false

    var showsDebugTools: Bool {
        #if DEBUG
        return !suppressDebugTools
        #else
        return false
        #endif
    }

    var greetingName: String {
        let name = user?.name.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return name.isEmpty ? "there" : name
    }
    var visibleMeals: [Meal] { freshMorning && demoMode ? [] : day.meals }
    var visibleTotals: NutrientTotal { freshMorning && demoMode ? .zero : day.totals }
    var portionRecipe: Recipe? { recipes.first { $0.id == portionRecipeID } }

    init(
        api: any ABBLAPI,
        tokens: any TokenStoring,
        health: any HealthWriting,
        loop: any LoopOpening,
        defaults: UserDefaults,
        demoMode: Bool,
        reminder: EveningReminder? = nil
    ) {
        self.api = api
        self.tokens = tokens
        self.health = health
        self.loop = loop
        self.defaults = defaults
        eveningReminder = reminder ?? EveningReminder(defaults: defaults, delivery: LocalEveningDelivery())
        self.demoMode = demoMode
        targets = SampleData.maintainTargets
        if let raw = defaults.string(forKey: Keys.unit), let unit = FoodUnit(rawValue: raw) {
            preferredUnit = unit
        }
        if let raw = defaults.string(forKey: Keys.measure), let measure = BodyMeasure(rawValue: raw) {
            bodyMeasure = measure
        }
        if let raw = defaults.string(forKey: Keys.appearance), let appearance = Appearance(rawValue: raw) {
            self.appearance = appearance
        }
        healthEnabled = defaults.bool(forKey: Keys.health)
        loopEnabled = defaults.bool(forKey: Keys.loop)
        loopAuto = defaults.bool(forKey: Keys.loopAuto)
        loadLoopSent()
    }

    static func live() -> AppModel {
        let defaults = UserDefaults.standard
        return AppModel(api: LiveABBLAPI(), tokens: KeychainStore(), health: HealthStore(), loop: LiveLoopOpener(), defaults: defaults, demoMode: false)
    }

    func recentMeals() async throws -> [Meal] {
        let now = Date()
        let start = Calendar.current.date(byAdding: .day, value: -29, to: now) ?? now
        return try await api.mealHistory(start: localDayString(start), end: localDayString(now))
    }

    func retryBootstrap() async { didBootstrap = false; phase = .launching; await bootstrap() }

    func bootstrap() async {
        guard !didBootstrap else { return }
        didBootstrap = true
        guard let saved = tokens.read() else {
            eveningReminder.end()
            phase = .signedOut
            return
        }
        api.token = saved
        do {
            let me = try await api.me()
            user = me
            if let health = health as? HealthStore { health.setUser(me.id) }
            let savedTargets = try await api.targets()
            if let savedTargets {
                targets = savedTargets
                await prepareEveningReminder()
                phase = .ready
                await reload()
            } else {
                eveningReminder.end()
                phase = .needsTargets
            }
        } catch {
            if (error as? ABBLError)?.signOut == true { tokens.clear() }
            else { toast("Diary unavailable. Retry when connected.") }
            api.token = nil
            eveningReminder.end()
            phase = .signedOut
        }
    }

    func redeem(code: String, name: String) async {
        let submitted = codeForRedeem(code)
        guard !submitted.isEmpty else {
            toast("That code didn't work. Check it and try again.")
            return
        }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            let session = try await track { try await self.api.redeem(code: submitted, name: trimmed.isEmpty ? nil : trimmed) }
            tokens.write(session.token)
            api.token = session.token
            user = session.user
            if let health = health as? HealthStore { health.setUser(session.user.id) }
            let saved = try await api.targets()
            if let saved {
                targets = saved
                await prepareEveningReminder()
                phase = .ready
                await reload()
                toast("Signed in")
            } else {
                targets = demoMode ? suggestSample(goal: profile.goal, activity: profile.activity) : SampleData.maintainTargets
                eveningReminder.end()
                phase = .needsTargets
                toast("Signed in")
            }
        } catch {
            fail(error)
        }
    }

    func signOut() async {
        eveningReminder.end()
        try? await api.logout()
        tokens.clear()
        api.token = nil
        user = nil
        phase = .signedOut
        composerItems = []
        composerQuery = ""
        composerPhase = .compose
        composerSentNote = ""
        composerSentPhotoCount = 0
        photos = []
        recipePageServings = nil
        returnToComposer = false
        logPath = NavigationPath()
        recipePath = NavigationPath()
        mePath = NavigationPath()
        noteTab(.today)
    }

    func suggestTargets() async {
        do {
            targets = try await track { try await self.api.suggest(self.profile) }
        } catch {
            fail(error)
        }
    }

    func commitTargets(announce: Bool = true) async {
        do {
            let account = user?.id
            let saved = try await track { try await self.api.saveTargets(self.targets) }
            guard user?.id == account else { return }
            targets = saved
            savedTargetRevision += 1
            if viewingToday && day.date == viewDay { day.targets = saved }
            eveningReminder.savedGoal(saved.proteinG)
            if phase == .needsTargets {
                await prepareEveningReminder()
                phase = .ready
                await reload()
            }
            if announce { toast("Targets saved") }
        } catch {
            fail(error)
        }
    }

    private func prepareEveningReminder() async {
        guard let account = user?.id, !demoMode else { return }
        eveningReminder.start(account: account, savedGoal: targets.proteinG)
        await eveningReminder.checkPermission(request: false)
    }

    /// A notification may reach the delegate before a window or an authenticated session exists.
    func openEveningReminder(_ target: EveningAction? = nil) async {
        guard !demoMode else { return }
        if let target {
            guard let owner = target.owner(in: defaults) else { return }
            if phase == .launching {
                pendingCatchUp = target
                return
            }
            guard user?.id == owner else { return }
        }
        guard phase == .ready, eveningReminder.enabled else { return }
        await openCatchUp(date: target?.date ?? localDayString(), fromReminder: true)
    }

    var hasMealDraft: Bool {
        !composerItems.isEmpty || !composerQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !photos.isEmpty
    }

    func openCatchUp(date: String, fromReminder: Bool = false) async {
        guard phase == .ready, user != nil, date.count == 10, date <= localDayString(),
              localDayString(dateFrom(day: date, time: "12:00")) == date else { return }
        guard date == viewDay || !hasMealDraft else {
            toast("Finish your current meal in Log before switching days.")
            return
        }
        if date != catchUpDate { returnToToday = fromReminder || viewingToday }
        if day.date != date { day = .empty }
        viewDay = date
        catchUpLoading = true
        catchUpDate = date
        morningLog = nil
        morningGeneration += 1
        noteTab(.today)
        await refreshDay()
        guard catchUpDate == date else { return }
        catchUpLoading = false
        await refreshQuickAdds()
    }

    func addCatchUpFood(_ slot: MealSlot) {
        guard catchUpDate == viewDay, day.date == viewDay, !dayFailed, !catchUpLoading else { return }
        if hasMealDraft {
            chooseMealSlot(mealSlot)
            toast("Finish the meal you started first.")
            return
        }
        logPath = NavigationPath()
        chooseMealSlot(slot)
    }

    func closeCatchUp() {
        guard catchUpDate != nil else { return }
        catchUpDate = nil
        catchUpLoading = false
        if returnToToday && !viewingToday && !hasMealDraft {
            viewDay = localDayString()
            // TodayView reloads the day on appearance. Never show yesterday under today's heading.
            day = .empty
        }
    }

    func finishCatchUp(_ status: LoggingStatus) async {
        guard let date = catchUpDate, date == viewDay, date == day.date, !dayFailed, !catchUpLoading,
              status == .complete || status == .partial else { return }
        if await saveLoggingStatus(status, date: date), catchUpDate == date { closeCatchUp() }
    }

    static func morningDate(at now: Date, calendar: Calendar = .current) -> String? {
        guard calendar.component(.hour, from: now) < 12,
              let yesterday = calendar.date(byAdding: .day, value: -1, to: now) else { return nil }
        return localDayString(yesterday, calendar: calendar)
    }

    func rollDayIfNeeded() async {
        let today = localDayString()
        guard lastLocalDay != today, tab == .today, catchUpDate == nil, editingMeal == nil,
              !hasMealDraft, busyCount == 0, !savingLoggingStatus else { return }
        defer { lastLocalDay = today }
        guard viewDay == lastLocalDay else { return }
        viewDay = today
        day = .empty
        await refreshDay()
    }

    func refreshCheckIns() async {
        await rollDayIfNeeded()
        await refreshMorning()
        await refreshEveningReminder()
    }

    /// A separate read keeps yesterday's totals, targets and status out of today's log.
    func refreshMorning(now: Date = Date()) async {
        morningGeneration += 1
        let generation = morningGeneration
        guard phase == .ready, let owner = user?.id, !demoMode, catchUpDate == nil,
              viewDay == localDayString(now), let date = Self.morningDate(at: now),
              defaults.string(forKey: "abbl.morning.dismissed.\(owner)") != date else {
            morningLog = nil
            return
        }
        do {
            let loaded = try await api.day(date)
            guard generation == morningGeneration, user?.id == owner, !Task.isCancelled,
                  viewDay == localDayString(now), catchUpDate == nil else { return }
            morningLog = loaded.date == date && loaded.loggingStatus != .complete &&
                loaded.loggingStatus != .partial ? loaded : nil
        } catch {
            guard generation == morningGeneration, user?.id == owner else { return }
            morningLog = nil
            if (error as? ABBLError)?.signOut == true { fail(error) }
        }
    }

    func dismissMorning() {
        guard let owner = user?.id, let log = morningLog else { return }
        defaults.set(log.date, forKey: "abbl.morning.dismissed.\(owner)")
        morningGeneration += 1
        morningLog = nil
    }

    func markYesterday(_ status: LoggingStatus, now: Date = Date()) async {
        guard let date = morningLog?.date, date == Self.morningDate(at: now),
              viewDay == localDayString(now), catchUpDate == nil,
              status == .complete || status == .partial else { return }
        _ = await saveLoggingStatus(status, date: date)
    }

    func refreshEveningReminder(requestAccess: Bool = false) async {
        guard phase == .ready, !demoMode else { return }
        await eveningReminder.checkPermission(request: requestAccess)
        await readTodayForReminder()
    }

    private func readTodayForReminder() async {
        let today = localDayString()
        guard eveningReminder.enabled, let version = eveningReminder.beginRead(date: today) else { return }
        do {
            let loaded = try await api.day(today)
            eveningReminder.received(loaded, version: version)
        } catch {
            if (error as? ABBLError)?.signOut == true, eveningReminder.isCurrent(version) { fail(error) }
            else { eveningReminder.readFailed(version) }
        }
    }

    func reload() async {
        if let pendingCatchUp {
            self.pendingCatchUp = nil
            await openEveningReminder(pendingCatchUp)
        }
        if catchUpDate == nil { await refreshDay() }
        await refreshRecipes()
        await refreshQuickAdds(force: true)
    }

    func refreshDay(afterMealChange: Bool = false) async {
        dayGeneration += 1
        let generation = dayGeneration
        let requestedDate = viewDay
        let requestedUser = user?.id
        let version = eveningReminder.beginRead(date: requestedDate)
        let writeAtStart = lastStatusWrite?.id
        let targetRevision = savedTargetRevision
        do {
            var loaded = try await track { try await self.api.day(requestedDate) }
            if targetRevision != savedTargetRevision, loaded.date == localDayString() {
                loaded.targets = day.date == loaded.date ? day.targets : targets
            }
            if let write = lastStatusWrite, write.id != writeAtStart,
               write.owner == requestedUser, write.marker.date == loaded.date {
                loaded.loggingStatus = write.marker.status
            }
            eveningReminder.received(loaded, version: version)
            guard generation == dayGeneration, viewDay == requestedDate, user?.id == requestedUser else { return }
            guard loaded.date == requestedDate else { dayFailed = true; return }
            day = loaded
            if let remote = loaded.targets { targets = remote }
            dayFailed = false
        } catch {
            guard generation == dayGeneration, viewDay == requestedDate, user?.id == requestedUser,
                  !Task.isCancelled else { return }
            if let version { eveningReminder.readFailed(version) }
            dayFailed = true
            fail(error)
        }
        // Moving a meal to a different day or undoing while browsing can change today's total.
        if requestedDate != localDayString(), afterMealChange || eveningReminder.needsToday {
            await readTodayForReminder()
        }
    }

    func setLoggingStatus(_ status: LoggingStatus) async {
        guard day.date == viewDay else { return }
        _ = await saveLoggingStatus(status, date: viewDay)
    }

    private func saveLoggingStatus(_ status: LoggingStatus, date: String) async -> Bool {
        guard !savingLoggingStatus, phase == .ready, let account = user?.id else { return false }
        savingLoggingStatus = true
        defer { savingLoggingStatus = false }
        do {
            let marker = try await track { try await self.api.setLoggingStatus(status, date: date) }
            guard user?.id == account else { return false }
            guard marker.date == date, marker.status == status else {
                toast("Couldn’t confirm logging status. Try again.")
                return false
            }
            applyLoggingStatus(marker, owner: account)
            toast(viewDay == date ? "Logging status saved" : "Saved for \(dayStamp(date))")
            return true
        } catch {
            fail(error)
            return false
        }
    }

    private func applyLoggingStatus(_ marker: DayLoggingMarker, owner: String?) {
        lastStatusWrite = (UUID(), owner, marker)
        eveningReminder.saved(marker)
        if marker.date == morningLog?.date || marker.date == Self.morningDate(at: Date()) {
            morningGeneration += 1
            if marker.status == .complete || marker.status == .partial { morningLog = nil }
        }
        if viewDay == marker.date, day.date == marker.date, user?.id == owner {
            day.loggingStatus = marker.status
        }
    }

    /// Snoozing is device-local. Never start a status write or require a server round trip.
    func snoozeFromReminder(_ action: EveningAction, body: String) async {
        guard !demoMode, let owner = action.owner(in: defaults),
              user == nil || user?.id == owner, tokens.read()?.isEmpty == false else { return }
        await eveningReminder.snooze(action, body: body)
    }

    /// Works without a SwiftUI scene or a completed bootstrap. The action client is
    /// separate so a concurrent sign-in can never retarget its authenticated PUT.
    func completeFromReminder(_ action: EveningAction, using client: any ABBLAPI) async -> EveningAction.Result {
        guard !demoMode, let owner = action.owner(in: defaults),
              user == nil || user?.id == owner else { return .ignored }
        guard !savingLoggingStatus, let token = tokens.read(), !token.isEmpty else { return .unconfirmed }
        func stillCurrent() -> Bool {
            !demoMode && action.owner(in: defaults) == owner && tokens.read() == token
                && (user == nil || user?.id == owner)
        }
        savingLoggingStatus = true
        defer { savingLoggingStatus = false }
        client.token = token
        do {
            let identity = try await client.me()
            guard identity.id == owner, stillCurrent(), !Task.isCancelled else { return .ignored }
            let marker = try await client.setLoggingStatus(.complete, date: action.date)
            guard stillCurrent() else { return .ignored }
            guard marker.date == action.date, marker.status == .complete else { return .unconfirmed }
            applyLoggingStatus(marker, owner: owner)
            return .saved
        } catch {
            return stillCurrent() ? .unconfirmed : .ignored
        }
    }

    /// Load yesterday relative to the selected date, not a hard-coded today.
    func previousMeals(for date: String) async -> [Meal]? {
        guard let previous = Calendar.current.date(byAdding: .day, value: -1, to: dateFrom(day: date, time: "12:00")) else { return nil }
        let account = user?.id
        do {
            let result = try await api.day(localDayString(previous)).meals
            guard date == viewDay, account == user?.id else { return nil }
            return result
        } catch { fail(error); return nil }
    }

    private func warnDuplicate(items: [Ingredient], date: String, slot: MealSlot, retry: @escaping () -> Void) -> Bool {
        guard day.date == date, QuickAdd.possibleDuplicate(items: items, date: date, slot: slot, meals: day.meals) else { return false }
        let account = user?.id
        duplicateRetry = { [weak self] in
            guard let self, self.viewDay == date, self.user?.id == account else { return }
            retry()
        }
        showDuplicateWarning = true
        return true
    }

    func confirmDuplicate() {
        let retry = duplicateRetry
        duplicateRetry = nil
        showDuplicateWarning = false
        retry?()
    }

    func cancelDuplicate() {
        duplicateRetry = nil
        showDuplicateWarning = false
    }

    func refreshRecipes() async {
        let previous = recipes
        do {
            let loaded = try await track { try await self.api.recipes() }
            recipes = loaded.map { recipe in
                guard let old = previous.first(where: { $0.id == recipe.id }) else { return recipe }
                var copy = recipe
                copy.ingredients = mergeMeasures(server: recipe.ingredients, local: old.ingredients)
                return copy
            }
        } catch {
            fail(error)
        }
    }

    func updateSearch() async {
        searchGeneration += 1
        let generation = searchGeneration
        let query = foodQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        if foodScope != .restaurants && query.isEmpty {
            foodResults = []
            foodError = nil
            return
        }
        if !demoMode && query.count < 2 {
            foodResults = []
            foodError = "Type at least 2 letters."
            return
        }
        if !demoMode {
            try? await Task.sleep(nanoseconds: 300_000_000)
            if Task.isCancelled || generation != searchGeneration { return }
        }
        do {
            let hits: [FoodHit]
            switch foodScope {
            case .all:
                let foods = try await api.searchFoods(query)
                let places = try await api.searchRestaurants(query)
                hits = foods + places
            case .foods:
                hits = try await api.searchFoods(query)
            case .restaurants:
                hits = try await api.searchRestaurants(query)
            }
            if generation != searchGeneration { return }
            foodResults = hits
            foodError = nil
        } catch is CancellationError {
            return
        } catch {
            if generation != searchGeneration { return }
            foodResults = []
            foodError = friendly(error)
        }
    }

    func logFood(_ hit: FoodHit) async {
        guard let logged = hit.defaultLog else {
            toast("That item has no nutrition we can log.")
            return
        }
        let item = Ingredient(name: hit.displayName, grams: logged.grams, nutrients: logged.nutrients, source: hit.source)
        await log(items: [item], title: hit.displayName)
    }

    func log(items: [Ingredient], title: String, allowDuplicate: Bool = false) async {
        if !allowDuplicate, warnDuplicate(items: items, date: viewDay, slot: mealSlot, retry: { [weak self] in
            Task { await self?.log(items: items, title: title, allowDuplicate: true) }
        }) { return }
        let write = MealWrite.items(date: viewDay, time: mealSlot.time, meal: mealSlot.rawValue, items: items, name: nil, note: nil, source: nil)
        do {
            let meal = try await track { try await self.api.createMeal(write) }
            await syncHealth(meal)
            noteQuickAdd(meal)
            goToday()
            await refreshDay(afterMealChange: true)
            await presentNewMeal(meal, message: "Added to \(mealSlot.title)", undo: { [weak self] in
                Task { await self?.undoQuickAdd(meal) }
            })
        } catch {
            fail(error)
        }
    }

    func logRecipe(id: String, servings: Double?, grams: Double?, allowDuplicate: Bool = false) async {
        if !allowDuplicate, let recipe = recipes.first(where: { $0.id == id }) {
            let factor = grams.map { value -> Double in
                guard let yieldGrams = recipe.yieldGrams, yieldGrams > 0 else { return 0 }
                return value / yieldGrams
            } ?? ((servings ?? 1) / max(recipe.servings, 0.001))
            if factor > 0 {
                let items = recipe.ingredients.map { ingredient in
                    var copy = ingredient
                    copy.grams = round1(ingredient.grams * factor)
                    copy.nutrients = ingredient.nutrients.scaled(by: factor)
                    return copy
                }
                if warnDuplicate(items: items, date: viewDay, slot: mealSlot, retry: { [weak self] in
                    Task { await self?.logRecipe(id: id, servings: servings, grams: grams, allowDuplicate: true) }
                }) { return }
            }
        }
        let date = viewDay
        let time = mealSlot.time
        let write: MealWrite
        if let grams {
            write = .grams(date: date, time: time, meal: mealSlot.rawValue, recipeId: id, grams: grams)
        } else {
            write = .servings(date: date, time: time, meal: mealSlot.rawValue, recipeId: id, servings: servings ?? 1)
        }
        do {
            let meal = try await track { try await self.api.createMeal(write) }
            await syncHealth(meal)
            noteQuickAdd(meal)
            goToday()
            await refreshDay(afterMealChange: true)
            await presentNewMeal(meal, message: "Logged to \(mealSlot.title)", undo: { [weak self] in
                Task { await self?.undoQuickAdd(meal) }
            })
        } catch {
            fail(error)
        }
    }

    /// Nil when the meal was saved. The text is the server's reason when it was not, so the sheet can show it.
    func saveMealEdits(_ meal: Meal, items: [DraftIngredient], slot: MealSlot, day: String? = nil) async -> String? {
        let chosenDay = day ?? meal.date
        let write = meal.editedWrite(day: chosenDay, slot: slot, items: items.map { $0.ingredient() })
        do {
            let saved = try await track { try await self.api.updateMeal(id: meal.id, meal: write) }
            await syncHealth(saved)
            noteQuickAdd(saved)
            editingMeal = nil
            viewDay = chosenDay
            toast("Meal updated")
            await refreshDay(afterMealChange: true)
            return nil
        } catch {
            fail(error)
            let text = friendly(error)
            return text.isEmpty ? "Could not save this meal." : text
        }
    }

    func loadConnections() async {
        do {
            let directory = try await api.connections()
            connections = directory.connections
            accessTokens = directory.tokens
            mcpURL = APIContract.mcpURL
            connectionsUnavailable = false
        } catch let error as ABBLError where error.notFound {
            connections = []
            accessTokens = []
            connectionsUnavailable = true
        } catch {
            connectionsUnavailable = true
            if (error as? ABBLError)?.signOut == true { fail(error) }
        }
    }

    func createAccessToken() async {
        do {
            let issued = try await api.createAccessToken(name: "abbl")
            issuedSecret = issued.secret
            accessTokens.insert(
                AccessTokenRecord(id: issued.id, name: issued.name, createdAt: issued.createdAt ?? Date(), lastUsedAt: nil),
                at: 0
            )
            connectionsUnavailable = false
        } catch let error as ABBLError where error.notFound {
            connectionsUnavailable = true
        } catch {
            fail(error)
        }
    }

    func revokeAccessToken(_ id: String) async {
        do {
            try await api.revokeAccessToken(id: id)
            accessTokens.removeAll { $0.id == id }
            toast("Token revoked")
        } catch let error as ABBLError where error.notFound {
            connectionsUnavailable = true
        } catch {
            fail(error)
        }
    }

    func loadDeletedMeals() async {
        do {
            let rows = try await api.deletedMeals()
            let cutoff = Calendar.current.date(byAdding: .day, value: -30, to: Date()) ?? .distantPast
            deletedMeals = rows.filter { item in
                guard let deletedAt = item.deletedAt else { return true }
                return deletedAt >= cutoff
            }
            deletedUnavailable = false
        } catch let error as ABBLError where error.notFound {
            deletedMeals = []
            deletedUnavailable = true
        } catch {
            deletedUnavailable = true
            if (error as? ABBLError)?.signOut == true { fail(error) }
        }
    }

    func restoreDeletedMeal(_ id: String) async {
        do {
            let meal = try await api.restoreMeal(id: id)
            noteQuickAdd(meal)
            deletedMeals.removeAll { $0.id == id }
            if meal.date == viewDay {
                day.meals.removeAll { $0.id == meal.id }
                day.meals.append(meal)
                day.meals.sort { $0.time < $1.time }
            }
            toast("Restored")
            await refreshDay(afterMealChange: true)
        } catch let error as ABBLError where error.notFound {
            deletedUnavailable = true
        } catch {
            fail(error)
        }
    }

    func deleteMeal(_ meal: Meal) async {
        do {
            try await track { try await self.api.deleteMeal(id: meal.id) }
            await health.remove(mealID: meal.id)
            forgetQuickAdd(meal.id)
            editingMeal = nil
            toast("Meal deleted")
            await refreshDay(afterMealChange: true)
        } catch {
            fail(error)
        }
    }

    func analyzePhotos() async {
        if demoMode && photos.allSatisfy({ $0.jpeg == nil }) {
            if photos.isEmpty { photos = SampleData.sampleTiles }
            reviewItems = SampleData.mixedReview(photos: photos)
            reviewTitle = "Salmon rice bowl"
            reviewNotice = nil
            logPath.append(LogRoute.review)
            return
        }
        let shots = Array(photos.prefix(6))
        let readable = shots.filter { $0.jpeg != nil }
        guard !readable.isEmpty else {
            toast("Add a photo first.")
            return
        }
        photoEstimating = true
        photoError = nil
        reviewNotice = nil
        let context = composerNote
        defer { photoEstimating = false }
        var labels: [(MealPhoto, Data)] = []
        var meals: [(MealPhoto, Data)] = []
        var lists: [(MealPhoto, String)] = []
        for shot in readable {
            guard let data = shot.jpeg, let image = UIImage(data: data) else { continue }
            let text = await recognizedText(in: image)
            if looksLikeIngredientList(text) {
                lists.append((shot, text))
            } else if looksLikeNutritionLabel(text) {
                labels.append((shot, data))
            } else {
                meals.append((shot, data))
            }
        }
        var items: [DraftIngredient] = []
        var problems: [String] = []
        var pageTitle: String?
        var pageServings: Double?
        do {
            let read = try await track { () async -> (items: [DraftIngredient], problems: [String], title: String?, servings: Double?) in
                var next: [DraftIngredient] = []
                var notes: [String] = []
                var title: String?
                var servings: Double?
                for (shot, data) in labels {
                    do {
                        let scan = try await self.api.labelScan(photo: data)
                        next.append(self.draft(from: scan, photo: shot))
                    } catch {
                        notes.append(friendly(error))
                    }
                }
                for (shot, text) in lists {
                    let listed = listedRecipe(from: text)
                    if title == nil { title = listed.title }
                    if servings == nil { servings = listed.servings }
                    do {
                        let parsed = try await self.drafts(for: listed, text: text)
                        next.append(contentsOf: parsed.map { item in
                            var copy = item
                            copy.photoID = shot.id
                            return copy
                        })
                    } catch {
                        notes.append(friendly(error))
                    }
                }
                if !meals.isEmpty {
                    do {
                        // /estimate may return several ingredients for one photo. Keep every row.
                        let estimated = try await self.api.estimate(photos: meals.map(\.1), note: context, target: nil, correction: nil)
                        for row in estimated {
                            let index = min(max(0, row.photoIndex), meals.count - 1)
                            var draft = DraftIngredient.fromEstimate(row)
                            draft.photoID = meals[index].0.id
                            next.append(draft)
                        }
                    } catch {
                        notes.append(friendly(error))
                    }
                }
                return (next, notes, title, servings)
            }
            items = read.items
            problems = read.problems
            pageTitle = read.title
            pageServings = read.servings
        } catch {
            photoError = friendly(error)
            fail(error)
            return
        }
        guard !items.isEmpty else {
            photoError = problems.first ?? "Those photos could not be read."
            return
        }
        reviewItems = await repairDrafts(items)
        recipePageServings = pageServings
        reviewTitle = pageTitle ?? items.first.map { "\($0.name) plate" } ?? "Meal"
        reviewNotice = problems.first
        if context != nil { composerQuery = "" }
        logPath.append(LogRoute.review)
    }

    private var composerNote: String? {
        let text = composerQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? nil : text
    }

    func estimateComposerText(preset: String? = nil) async {
        if let preset { composerQuery = preset }
        let text = composerQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        let placeholder = ComposerItem.pending(name: text, note: text, retryText: text)
        let id = placeholder.id
        composerItems.append(placeholder)
        composerQuery = ""
        foodQuery = ""
        foodResults = []
        await resolveComposerText(id: id, text: text)
    }

    func retryComposerItem(_ id: UUID) async {
        guard let item = composerItems.first(where: { $0.id == id }), let text = item.retryText else { return }
        guard let index = composerItems.firstIndex(where: { $0.id == id }) else { return }
        composerItems[index].estimating = true
        composerItems[index].error = nil
        await resolveComposerText(id: id, text: text)
    }

    func shiftViewDay(_ delta: Int) {
        guard !hasMealDraft else { toast("Finish your current meal in Log before switching days."); return }
        guard let date = Calendar.current.date(byAdding: .day, value: delta, to: dateFrom(day: viewDay, time: "12:00")) else { return }
        let next = localDayString(date)
        if next > localDayString() { return }
        viewDay = next
        Task { await refreshDay() }
    }

    var viewingToday: Bool { viewDay == localDayString() }

    func foodHits(matching query: String) async -> [FoodHit] {
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.count >= 2 else { return [] }
        let foods = (try? await api.searchFoods(text)) ?? []
        return foods
    }

    func analyzeComposerMeal() async {
        let note = composerQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !note.isEmpty || !photos.isEmpty else { return }
        let kept = composerItems.filter(\.exact)
        let context = ComposerPrompt.context(note: note, exactNames: kept.map(\.name))
        composerSentNote = note
        composerSentPhotoCount = photos.count
        composerPhase = .sent
        composerItems = kept
        let shots = photos.compactMap(\.jpeg)
        if shots.isEmpty {
            composerQuery = context ?? "What's in these photos?"
            await estimateComposerText()
            composerQuery = ""
            dropEstimatesMatchingExact(kept)
            composerPhase = .results
            return
        }
        let placeholder = ComposerItem.pending(name: note.isEmpty ? "Meal" : note, note: note.isEmpty ? nil : note, retryText: context ?? note)
        let id = placeholder.id
        composerItems.append(placeholder)
        composerQuery = ""
        do {
            let estimated = try await track { try await self.api.estimate(photos: shots, note: context, target: nil, correction: nil) }
            let rows = estimated.compactMap { row -> ComposerItem? in
                if kept.contains(where: { $0.name.caseInsensitiveCompare(row.name) == .orderedSame }) { return nil }
                var item = ComposerItem.estimated(Ingredient(name: row.name, grams: row.grams, nutrients: row.loggedNutrients, source: "ai"))
                item.confidence = row.confidence
                item.note = note.isEmpty ? nil : note
                return item
            }
            let repaired = await repairComposerRows(rows)
            if repaired.isEmpty {
                composerItems.removeAll { $0.id == id }
            } else {
                replaceComposer(id: id, with: repaired)
            }
        } catch {
            replaceComposer(id: id, with: [failedComposer(id: id, text: note, message: friendly(error))])
        }
        composerPhase = .results
    }

    /// An estimate must not replace or duplicate an exact item.
    private func dropEstimatesMatchingExact(_ exact: [ComposerItem]) {
        composerItems.removeAll { item in
            !item.exact && exact.contains { $0.name.caseInsensitiveCompare(item.name) == .orderedSame }
        }
    }

    func reestimate(_ item: ComposerItem, correction: String) async -> ComposerItem? {
        let note = composerQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        let sent = composerSentNote.trimmingCharacters(in: .whitespacesAndNewlines)
        let original = !note.isEmpty ? note : (sent.isEmpty ? item.note : sent)
        do {
            let estimated = try await api.estimate(
                photos: photos.compactMap(\.jpeg),
                note: original,
                target: EstimateTarget(name: item.name, grams: max(item.grams, 1)),
                correction: correction
            )
            guard let row = estimated.first else { return nil }
            var next = ComposerItem.estimated(Ingredient(name: row.name, grams: row.grams, nutrients: row.loggedNutrients, source: "ai"))
            next.id = item.id
            next.confidence = row.confidence
            next.note = item.note
            let sameFood = next.name.localizedCaseInsensitiveContains(item.name) || item.name.localizedCaseInsensitiveContains(next.name)
            if sameFood {
                next.foodRef = item.foodRef
                next.servings = item.servings
                next.servingGrams = item.servingGrams
                next.servingTitle = item.servingTitle
            }
            next.rememberFoodData()
            let choices = portionUnits(for: next.name, servingGrams: next.servingGrams, servings: next.servings)
            let natural = naturalUnitLabel(for: next.name, units: choices, servings: next.servings)
            if natural != "g", let each = choices.first(where: { $0.label == natural })?.gramsEach, each > 0 {
                next.setPortion(quantity: max(0.25, (next.grams / each * 4).rounded() / 4), unitLabel: natural)
            }
            return next
        } catch {
            fail(error)
            return nil
        }
    }

    func foodForBarcode(_ code: String) async -> FoodHit? {
        let digits = code.filter(\.isNumber)
        guard digits.count >= 8 else {
            toast("Enter the barcode number.")
            return nil
        }
        do {
            return try await api.barcode(digits)
        } catch {
            fail(error)
            return nil
        }
    }

    func beginMissingSearch(_ id: UUID) {
        guard let item = composerItems.first(where: { $0.id == id }) else { return }
        replacingMissingID = id
        foodQuery = item.name
        requestAddFood = true
        Task { await updateSearch() }
    }

    func addSearchHit(_ hit: FoodHit) {
        if let id = replacingMissingID, let index = composerItems.firstIndex(where: { $0.id == id }) {
            let current = composerItems[index]
            if let filled = nutritionFromFoodSearch(grams: max(current.grams, 1), hits: [hit]) {
                var next = current.applyingLookup(filled.nutrients, hit: filled.hit, grams: max(current.grams, 1))
                next.exact = true
                composerItems[index] = next
            } else if let logged = hit.defaultLog, logged.grams > 0 {
                let grams = max(current.grams, 1)
                let scaled = logged.nutrients.scaled(by: grams / logged.grams)
                var next = current.applyingLookup(scaled, hit: hit, grams: grams)
                next.exact = true
                composerItems[index] = next
            } else {
                toast("That item has no nutrition we can log.")
                return
            }
            replacingMissingID = nil
            foodQuery = ""
            foodResults = []
            return
        }
        guard let logged = hit.defaultLog else {
            toast("That item has no nutrition we can log.")
            return
        }
        if composerItems.contains(where: { $0.exact && $0.name.caseInsensitiveCompare(hit.displayName) == .orderedSame }) {
            toast("Already in the meal")
            return
        }
        let line = demoMode ? "\(hit.sourceLabel) · sample entry" : hit.sourceLabel
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        composerItems.append(
            ComposerItem(
                name: hit.displayName,
                amount: 1,
                unit: "serving",
                step: 0.5,
                minimum: 0.5,
                basisAmount: 1,
                basis: logged.nutrients,
                basisGrams: logged.grams,
                sourceLine: line,
                ingredients: [Ingredient(name: hit.displayName, grams: logged.grams, nutrients: logged.nutrients, source: hit.source, foodRef: hit.id)],
                exact: true,
                servingGrams: hit.serving.grams,
                servingTitle: hit.serving.label,
                servings: hit.servings,
                foodRef: hit.id
            )
        )
    }

    /// One tap from Recents. Uses the last logged portion and does not call AI.
    func addRecent(_ item: QuickAddItem) {
        guard !item.items.isEmpty else { return }
        if composerItems.contains(where: { $0.exact && $0.name.caseInsensitiveCompare(item.name) == .orderedSame }) {
            toast("Already in the meal")
            return
        }
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        let totals = NutrientTotal.summing(item.items.map(\.nutrients))
        let grams = max(item.items.reduce(0) { $0 + $1.grams }, 1)
        let source = item.key.hasPrefix("recipe:") ? "Recipe" : "Recent"
        composerItems.append(
            ComposerItem(
                name: item.name,
                amount: 1,
                unit: "serving",
                step: 0.5,
                minimum: 0.5,
                basisAmount: 1,
                basis: totals.nutrients,
                basisGrams: grams,
                sourceLine: source,
                ingredients: item.items,
                exact: true
            )
        )
    }

    func addReviewToComposer() {
        let rows = reviewItems.map { item -> ComposerItem in
            if item.fromLabel {
                var row = ComposerItem(
                    name: item.name,
                    badge: "From label",
                    amount: item.servingsEaten,
                    unit: "serving",
                    step: 0.5,
                    minimum: 0.5,
                    basisAmount: max(item.servingsEaten, 0.5),
                    basis: item.nutrients,
                    basisGrams: item.grams,
                    sourceLine: "Label",
                    ingredients: [item.ingredient()],
                    exact: true
                ).keepingEstimate(from: item)
                row.exact = true
                return row
            }
            if let unit = item.unit {
                let per = max(item.measure.grams(per: unit), 0.1)
                let shown = item.grams / per
                return ComposerItem(
                    name: item.name,
                    badge: "Estimated",
                    amount: shown,
                    unit: unit.label,
                    step: unit.step(grams: item.grams),
                    minimum: unit == .grams ? 1 : unit.step(grams: item.grams),
                    basisAmount: max(shown, 0.01),
                    basis: item.nutrients,
                    basisGrams: item.grams,
                    ingredients: [item.ingredient()]
                ).keepingEstimate(from: item)
            }
            return ComposerItem(
                name: item.name,
                badge: "Estimated",
                amount: 1,
                unit: "serving",
                step: 0.5,
                minimum: 0.5,
                basisAmount: 1,
                basis: item.nutrients,
                basisGrams: item.grams,
                ingredients: [item.ingredient()]
            ).keepingEstimate(from: item)
        }
        composerItems.append(contentsOf: rows)
        reviewItems = []
        logPath = NavigationPath()
    }

    func addBarcodeToComposer(dismissPath: Bool = true) {
        guard let food = barcodeFood, let nutrients = barcodeNutrients() else { return }
        let reading = barcodeReading ?? BarcodeReading.resolve(food)
        let grams: Double
        let shown: Double
        let unit: String
        let totalsOnly: Bool
        switch barcodeUnit {
        case "g":
            grams = barcodeGrams
            shown = grams
            unit = "g"
            totalsOnly = false
        case "oz":
            grams = barcodeGrams
            shown = grams / 28.35
            unit = "oz"
            totalsOnly = false
        default:
            if let each = reading.servingGrams, each > 0 {
                grams = barcodeServings * each
                shown = barcodeServings
                totalsOnly = false
            } else {
                grams = 0
                shown = barcodeServings
                totalsOnly = true
            }
            unit = barcodeServings == 1 ? "serving" : "servings"
        }
        let amount = max(shown, totalsOnly ? 0.25 : 0.5)
        composerItems.append(
            ComposerItem(
                name: food.displayName,
                badge: "Barcode",
                amount: amount,
                unit: unit,
                step: barcodeUnit == "g" ? 10 : 0.5,
                minimum: 0.5,
                basisAmount: amount,
                basis: nutrients,
                basisGrams: grams,
                sourceLine: food.sourceLabel,
                ingredients: [Ingredient(name: food.displayName, grams: grams, nutrients: nutrients, source: food.source, foodRef: food.id)],
                exact: true,
                totalsOnly: totalsOnly,
                foodRef: food.id
            )
        )
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        if dismissPath { logPath = NavigationPath() }
    }

    func prepareAnotherScan() {
        barcodeFood = nil
        barcodeReading = nil
        barcodeStatus = .scanning
        barcodeError = nil
        barcodeGrams = 0
        barcodeServings = 1
        barcodeUnit = "serving"
    }

    func syncBarcodeUnit(_ unit: String) {
        let reading = barcodeReading ?? barcodeFood.map(BarcodeReading.resolve)
        if barcodeUnit == "serving", let each = reading?.servingGrams, each > 0 {
            barcodeGrams = barcodeServings * each
        }
        if unit == "serving", let each = reading?.servingGrams, each > 0, barcodeGrams > 0 {
            barcodeServings = max(0.25, (barcodeGrams / each * 4).rounded() / 4)
        }
        barcodeUnit = unit
    }

    func setBarcodeServingGrams(_ grams: Double) {
        guard let food = barcodeFood else { return }
        var reading = barcodeReading ?? BarcodeReading.resolve(food)
        reading = reading.withServingGrams(grams)
        barcodeReading = reading
        if barcodeUnit == "serving" {
            barcodeGrams = grams * barcodeServings
        }
    }

    func addLabelToComposer() {
        guard let label else { return }
        let eaten = max(label.servingsEaten, 0.5)
        composerItems.append(
            ComposerItem(
                name: label.name,
                badge: "From label",
                amount: eaten,
                unit: eaten == 1 ? "serving" : "servings",
                step: 0.5,
                minimum: 0.5,
                basisAmount: eaten,
                basis: label.logged,
                basisGrams: label.loggedGrams,
                sourceLine: "Label",
                ingredients: [Ingredient(name: label.name, grams: label.loggedGrams, nutrients: label.logged, source: "label")],
                exact: true
            )
        )
        logPath = NavigationPath()
    }

    func addPortionToComposer(recipe: Recipe, fraction: Double, unit: String) {
        let portion = recipe.totals.scaled(by: fraction)
        let grams = (recipe.yieldGrams ?? 0) * fraction
        let bowls = fraction * recipe.servings
        let displayUnit = (unit == "bowl" || recipe.yieldGrams == nil) ? "bowl" : unit
        let shown: Double
        switch displayUnit {
        case "oz": shown = grams / 28.35
        case "cup": shown = grams / 220
        case "g": shown = grams
        default: shown = bowls
        }
        let amount = max(shown, 0.25)
        let scaled = recipe.ingredients.map { item in
            Ingredient(
                name: item.name,
                grams: round1(item.grams * fraction),
                nutrients: item.nutrients.scaled(by: fraction),
                source: item.source ?? "recipe"
            )
        }
        composerItems.append(
            ComposerItem(
                name: "\(recipe.name), \(formatAmount(amount)) \(displayUnit)",
                badge: "Recipe",
                amount: amount,
                unit: displayUnit,
                step: displayUnit == "g" ? 25 : 0.25,
                minimum: 0.25,
                basisAmount: amount,
                basis: portion.nutrients,
                basisGrams: grams > 0 ? grams : max(bowls, 0.25) * 220,
                sourceLine: "Recipe",
                ingredients: scaled,
                exact: true
            )
        )
        returnToComposer = false
        logPath = NavigationPath()
    }

    func commitComposer(log: Bool, save: Bool, title: String, servings: Double, allowMissing: Bool = false, allowDuplicate: Bool = false) async {
        let ready = composerItems.filter { !$0.estimating && $0.error == nil }
        guard !ready.isEmpty else { return }
        if !allowMissing && ready.contains(where: \.nutritionMissing) { return }
        for index in composerItems.indices where !composerItems[index].estimating && composerItems[index].grams <= 0 {
            composerItems[index].error = "Enter an amount above 0 g, or remove this row."
        }
        guard !composerItems.contains(where: { !$0.estimating && $0.grams <= 0 && $0.error != nil }) else { return }
        let ingredients = ready.flatMap(\.loggedIngredients)
        guard !ingredients.isEmpty, ingredients.allSatisfy({ $0.totalsOnly || $0.grams > 0 }) else {
            toast("Check the portion size before logging.")
            return
        }
        if save && ingredients.contains(where: { $0.totalsOnly }) {
            toast("Recipes need gram weights. Log this meal without saving a recipe.")
            return
        }
        if log, !allowDuplicate, warnDuplicate(items: ingredients, date: viewDay, slot: mealSlot, retry: { [weak self] in
            Task { await self?.commitComposer(log: log, save: save, title: title, servings: servings, allowMissing: allowMissing, allowDuplicate: true) }
        }) { return }
        let generated = suggestedRecipeTitle(namesAndGrams: ready.map { (shortFoodName($0.name), $0.grams) })
        let name = title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? (generated.isEmpty ? "Meal" : generated) : title.trimmingCharacters(in: .whitespacesAndNewlines)
        let slot = mealSlot
        let draft = composerItems
        let query = composerQuery
        let savedPhotos = photos
        let count = max(servings, 1)
        do {
            var meal: Meal?
            if log {
                let write = MealWrite.items(date: viewDay, time: slot.time, meal: slot.rawValue, items: ingredients, name: nil, note: nil, source: nil)
                let saved = try await track { try await self.api.createMeal(write) }
                await syncHealth(saved)
                noteQuickAdd(saved)
                meal = saved
            }
            var recipeID: String?
            if save {
                let recipe = try await track {
                    try await self.api.saveRecipe(
                        RecipeWrite(
                            name: name,
                            ingredients: ingredients,
                            yieldGrams: ingredients.reduce(0) { $0 + $1.grams },
                            servings: count,
                            notes: nil
                        ),
                        id: nil
                    )
                }
                recipeID = recipe.id
                freshIDs.insert(recipe.id)
                await refreshRecipes()
            }
            if log {
                composerItems = []
                composerQuery = ""
                composerPhase = .compose
                composerSentNote = ""
                composerSentPhotoCount = 0
                photos = []
                foodResults = []
                recipePageServings = nil
            }
            let message = log && save ? "Logged to \(slot.title) · Saved as recipe" : (log ? "Logged to \(slot.title)" : "Recipe saved")
            let undo: (() -> Void)? = { [weak self] in
                Task { await self?.undoComposer(meal: meal, recipeID: recipeID, draft: draft, query: query, photos: savedPhotos, restoreDraft: log) }
            }
            if log, let meal {
                await refreshDay(afterMealChange: true)
                goToday()
                await presentNewMeal(meal, message: message, undo: undo)
            } else {
                toast(message, undo: undo)
                showSaveDismiss()
                noteTab(.recipes)
            }
        } catch {
            fail(error)
        }
    }

    private func showSaveDismiss() {
        composerSaveMode = nil
    }

    private func undoComposer(meal: Meal?, recipeID: String?, draft: [ComposerItem], query: String, photos savedPhotos: [MealPhoto], restoreDraft: Bool) async {
        do {
            if let meal {
                try await track { try await self.api.deleteMeal(id: meal.id) }
                await health.remove(mealID: meal.id)
                forgetQuickAdd(meal.id)
            }
            if let recipeID {
                try await track { try await self.api.deleteRecipe(id: recipeID) }
                freshIDs.remove(recipeID)
                await refreshRecipes()
            }
            if restoreDraft {
                composerItems = draft
                composerQuery = query
                photos = savedPhotos
                composerPhase = draft.isEmpty ? .compose : .results
            }
            toast("Removed")
            await refreshDay(afterMealChange: true)
        } catch {
            fail(error)
        }
    }

    private func resolveComposerText(id: UUID, text: String) async {
        if demoMode && text.localizedCaseInsensitiveContains("turkey chili") {
            var chili = SampleData.composerMeal(estimatingOat: false)[0]
            chili.id = id
            chili.estimating = false
            chili.retryText = text
            replaceComposer(id: id, with: [chili])
            return
        }
        let jpegs = photos.compactMap(\.jpeg)
        do {
            if !jpegs.isEmpty {
                let estimated = try await track { try await self.api.estimate(photos: jpegs, note: text, target: nil, correction: nil) }
                let rows = estimated.map { row -> ComposerItem in
                    var item = ComposerItem.estimated(Ingredient(name: row.name, grams: row.grams, nutrients: row.loggedNutrients, source: "ai"))
                    item.confidence = row.confidence
                    return item
                }
                let repaired = await repairComposerRows(rows)
                replaceComposer(id: id, with: repaired.isEmpty ? [failedComposer(id: id, text: text, message: "Nothing came back.")] : repaired)
            } else {
                let reply = try await track { try await self.api.recipeHelper(description: text, messages: []) }
                let rows = reply.ingredients.map { ComposerItem.estimated($0) }
                let repaired = await repairComposerRows(rows)
                replaceComposer(id: id, with: repaired.isEmpty ? [failedComposer(id: id, text: text, message: "Nothing came back.")] : repaired)
            }
        } catch {
            if let error = error as? ABBLError, error.signOut { fail(error) }
            replaceComposer(id: id, with: [failedComposer(id: id, text: text, message: friendly(error))])
        }
    }

    private func failedComposer(id: UUID, text: String, message: String) -> ComposerItem {
        var item = ComposerItem.pending(name: text, note: text, retryText: text)
        item.id = id
        item.estimating = false
        item.error = message
        return item
    }

    private func repairComposerRows(_ rows: [ComposerItem]) async -> [ComposerItem] {
        var next = rows
        for index in next.indices where next[index].nutritionMissing {
            let hits: [FoodHit]
            do {
                hits = try await api.searchFoods(next[index].name)
            } catch {
                continue
            }
            guard let filled = nutritionFromFoodSearch(grams: next[index].grams, hits: hits) else { continue }
            next[index] = next[index].applyingLookup(filled.nutrients, hit: filled.hit, grams: next[index].grams)
        }
        return next
    }

    private func repairDrafts(_ items: [DraftIngredient]) async -> [DraftIngredient] {
        var next = items
        for index in next.indices where next[index].nutritionMissing {
            let hits: [FoodHit]
            do {
                hits = try await api.searchFoods(next[index].name)
            } catch {
                continue
            }
            guard let filled = nutritionFromFoodSearch(grams: next[index].grams, hits: hits) else { continue }
            let grams = next[index].grams
            next[index].basis = filled.nutrients
            next[index].basisGrams = grams
            next[index].lookedUp = true
            next[index].source = filled.hit.source
        }
        return next
    }

    private func replaceComposer(id: UUID, with rows: [ComposerItem]) {
        guard let index = composerItems.firstIndex(where: { $0.id == id }) else {
            composerItems.append(contentsOf: rows)
            return
        }
        composerItems.remove(at: index)
        composerItems.insert(contentsOf: rows, at: index)
    }

    /// Reads one photo again, down the other path, and replaces its rows.
    func retargetReviewItem(_ item: DraftIngredient) async {
        guard let photoID = item.photoID else { return }
        let asLabel = !item.fromLabel
        guard let photo = photos.first(where: { $0.id == photoID }), let data = photo.jpeg else {
            flipSampleRow(item, asLabel: asLabel)
            return
        }
        retargetingPhotoID = photoID
        defer { retargetingPhotoID = nil }
        do {
            let replacements = try await track { () async throws -> [DraftIngredient] in
                if asLabel {
                    let scan = try await self.api.labelScan(photo: data)
                    return [self.draft(from: scan, photo: photo)]
                }
                let estimated = try await self.api.estimate(photos: [data], note: nil, target: nil, correction: nil)
                return estimated.map { row in
                    var draft = DraftIngredient.fromEstimate(row)
                    draft.photoID = photoID
                    return draft
                }
            }
            guard !replacements.isEmpty else { return }
            let repaired = await repairDrafts(replacements)
            reviewItems.removeAll { $0.photoID == photoID }
            reviewItems.append(contentsOf: repaired)
            reviewNotice = nil
        } catch {
            reviewNotice = friendly(error)
            fail(error)
        }
    }

    private func draft(from scan: LabelScan, photo: MealPhoto) -> DraftIngredient {
        let grams = parsedGrams(scan.servingSize) ?? 55
        var item = DraftIngredient.from(
            ingredient: Ingredient(name: "Scanned label", grams: grams, nutrients: scan.nutrients, source: "label"),
            confidence: 1
        )
        item.photoID = photo.id
        item.servingGrams = grams
        item.servingsEaten = 1
        return item
    }

    private func flipSampleRow(_ item: DraftIngredient, asLabel: Bool) {
        reviewItems = reviewItems.map { row in
            guard row.id == item.id else { return row }
            var copy = row
            if asLabel {
                copy.source = "label"
                copy.servingGrams = copy.servingGrams ?? copy.grams
                copy.servingsEaten = 1
                copy.confidence = 1
            } else {
                copy.source = "ai"
                copy.servingGrams = nil
                copy.confidence = copy.confidence ?? 0.8
            }
            return copy
        }
    }

    func addPhoto(label: String, emoji: String, tint: UInt32, image: UIImage?) {
        guard photos.count < 6 else {
            toast("Six photos is the limit.")
            return
        }
        photos.append(MealPhoto(label: label, emoji: emoji, tintHex: tint, jpeg: image?.normalizedJPEG()))
    }

    func useSamplePhotos() {
        photos = SampleData.sampleTiles
    }

    func addSamplePhoto() {
        guard photos.count < 6 else {
            toast("Six photos is the limit.")
            return
        }
        var photo = SampleData.sampleTiles[photos.count % SampleData.sampleTiles.count]
        photo.id = UUID()
        photos.append(photo)
    }

    func readLabel(image: UIImage?) async {
        if demoMode && image == nil {
            label = SampleData.granolaLabel
            return
        }
        guard let data = image?.normalizedJPEG() else {
            if demoMode {
                label = SampleData.granolaLabel
            } else {
                toast("Take a photo of the label.")
            }
            return
        }
        labelReading = true
        labelError = nil
        defer { labelReading = false }
        do {
            let scan = try await track { try await self.api.labelScan(photo: data) }
            let grams = parsedGrams(scan.servingSize) ?? 55
            label = LabelDraft(
                name: "Scanned label",
                servingSize: scan.servingSize ?? "1 serving",
                servingGrams: grams,
                perServing: scan.nutrients,
                servingsEaten: 1,
                fiber: scan.nutrients.fiberG,
                fiberTouched: false
            )
        } catch {
            labelError = friendly(error)
            fail(error)
        }
    }

    func lookupBarcode(_ code: String) async {
        let digits = code.filter(\.isNumber)
        guard digits.count >= 8 else {
            toast("Enter the digits under the bars.")
            return
        }
        barcodeLooking = true
        barcodeError = nil
        defer { barcodeLooking = false }
        do {
            let food = try await track { try await self.api.barcode(digits) }
            let reading = BarcodeReading.resolve(food)
            barcodeFood = food
            barcodeReading = reading
            barcodeStatus = .found
            barcodeServings = 1
            barcodeUnit = "serving"
            barcodeGrams = reading.servingGrams ?? 0
        } catch let error as ABBLError where error.notFound {
            barcodeFood = nil
            barcodeStatus = .missing
            barcodeError = error.text
        } catch {
            barcodeError = friendly(error)
            fail(error)
        }
    }

    func useSampleBarcode() async {
        await lookupBarcode("012345678905")
    }

    func loadHelper(fromButton: Bool = false) async {
        if demoMode && helperItems.isEmpty && helperQuestions.isEmpty {
            helperItems = SampleData.helperIngredients()
            helperQuestions = SampleData.helperQuestions
            return
        }
        guard !demoMode else { return }
        let description = helperDescription.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !description.isEmpty else {
            if fromButton { helperError = "Describe what you made." }
            return
        }
        helperEstimating = true
        helperError = nil
        defer { helperEstimating = false }
        do {
            let reply = try await track {
                try await self.api.recipeHelper(description: description, messages: [])
            }
            let drafts = reply.ingredients.map { ingredient -> DraftIngredient in
                var draft = DraftIngredient.from(ingredient: ingredient, confidence: nil)
                draft.fromEstimate = true
                return draft
            }
            helperItems = applyDescribedMeasures(await repairDrafts(drafts), description: description)
            helperQuestions = reply.questions
        } catch {
            helperError = friendly(error)
        }
    }

    func answerHelper(text: String) async {
        if demoMode {
            applyDemoAnswer(text)
            return
        }
        do {
            let reply = try await track {
                try await self.api.recipeHelper(
                    description: self.helperDescription,
                    messages: [HelperMessage(role: "user", content: text)]
                )
            }
            let combined = self.helperDescription + "\n" + text
            let drafts = reply.ingredients.map { ingredient -> DraftIngredient in
                var draft = DraftIngredient.from(ingredient: ingredient)
                draft.fromEstimate = true
                return draft
            }
            helperItems = applyDescribedMeasures(await repairDrafts(drafts), description: combined)
            if !reply.questions.isEmpty { helperQuestions = reply.questions }
        } catch {
            applyDemoAnswer(text)
            fail(error)
        }
    }

    func addHelperNote() async {
        let note = helperNote.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !note.isEmpty else { return }
        helperNote = ""
        if demoMode {
            let name = note.prefix(1).uppercased() + note.dropFirst()
            helperItems.append(DraftIngredient.fromPer100(name: String(name), grams: 40, per100: SampleData.per100(60, 2, 8, 2, 2), source: "ai", confidence: 0.6))
            return
        }
        await answerHelper(text: note)
    }

    func saveHelperRecipe() async {
        guard !helperItems.contains(where: \.nutritionMissing) else {
            toast("Nutrition is missing on a row. Look it up before saving.")
            return
        }
        helperItems = applyDescribedMeasures(helperItems, description: helperDescription)
        let servings = helperBowls == 0 ? 4.0 : Double(helperBowls)
        let title = suggestedRecipeTitle(namesAndGrams: helperItems.map { ($0.name, $0.grams) })
        builder = RecipeDraft(name: title, nameEdited: false, items: helperItems, yieldGrams: nil, servings: servings)
        editingRecipeID = nil
        await saveBuilder(openPortion: false)
        helperItems = builder.items
    }

    func logHelperBowl() async {
        guard !helperItems.contains(where: \.nutritionMissing) else {
            toast("Nutrition is missing on a row. Look it up before saving.")
            return
        }
        let servings = helperBowls == 0 ? 4.0 : Double(helperBowls)
        let share = 1 / servings
        let items = helperItems.map { item -> Ingredient in
            var copy = item
            copy.grams = item.grams * share
            return copy.ingredient()
        }
        let title = suggestedRecipeTitle(namesAndGrams: helperItems.map { ($0.name, $0.grams) })
        await log(items: items, title: title.isEmpty ? "1 bowl" : "\(title), 1 bowl")
    }

    func syncBuilderTitle() {
        guard !builder.nameEdited else { return }
        builder.name = suggestedRecipeTitle(namesAndGrams: builder.items.map { ($0.name, $0.grams) })
    }

    func beginNewRecipe() {
        editingRecipeID = nil
        recipePageServings = nil
        recipeImportError = nil
        builder = RecipeDraft(name: "", items: [], yieldGrams: nil, servings: 2)
        recipePath.append(RecipeRoute.builder)
    }

    func importRecipePhoto(_ image: UIImage) async {
        let text = await recognizedText(in: image)
        await importRecipeText(text)
    }

    /// Read a recipe page into the builder. Each printed line becomes its own ingredient.
    func importRecipeText(_ text: String) async {
        let listed = listedRecipe(from: text)
        guard looksLikeIngredientList(text) else {
            recipeImportError = "That photo doesn't look like an ingredient list."
            return
        }
        recipeImporting = true
        recipeImportError = nil
        defer { recipeImporting = false }
        do {
            let items = try await track { try await self.drafts(for: listed, text: text) }
            guard !items.isEmpty else {
                recipeImportError = "No ingredients came back from that page."
                return
            }
            let current = builder.name.trimmingCharacters(in: .whitespacesAndNewlines)
            if current.isEmpty || !builder.nameEdited, let title = listed.title, !title.isEmpty {
                builder.name = title
                builder.nameEdited = true
            }
            builder.items.append(contentsOf: items)
            if let servings = listed.servings, servings >= 1 {
                builder.servings = servings
                recipePageServings = servings
            }
            toast("Added \(items.count) ingredients")
        } catch {
            recipeImportError = friendly(error)
            fail(error)
        }
    }

    /// Match helper rows to the printed lines. A one-item reply is split by asking again per line.
    private func drafts(for listed: ListedRecipe, text: String) async throws -> [DraftIngredient] {
        let reply = try await api.recipeHelper(description: text, messages: [])
        var used = Set<Int>()
        var matched: [Int: DraftIngredient] = [:]
        for ingredient in reply.ingredients {
            guard let index = matchListedLine(name: ingredient.name, lines: listed.lines, used: used) else { continue }
            used.insert(index)
            var draft = DraftIngredient.from(ingredient: ingredient, confidence: 0.9)
            applyRecipeLine(&draft, line: listed.lines[index])
            matched[index] = draft
        }
        for (index, line) in listed.lines.enumerated() where matched[index] == nil {
            let phrase = listedPhrase(line)
            let one: HelperReply
            do {
                one = try await api.recipeHelper(description: phrase, messages: [])
            } catch {
                continue
            }
            let picked = one.ingredients.first { matchListedLine(name: $0.name, lines: [line], used: []) != nil } ?? one.ingredients.first
            guard let ingredient = picked else { continue }
            var draft = DraftIngredient.from(ingredient: ingredient, confidence: 0.9)
            applyRecipeLine(&draft, line: line)
            matched[index] = draft
        }
        let rows = listed.lines.indices.compactMap { matched[$0] }.map { item -> DraftIngredient in
            var copy = item
            copy.fromEstimate = true
            return copy
        }
        return await repairDrafts(rows)
    }

    func beginBuilder(recipe: Recipe) {
        editingRecipeID = recipe.id
        recipePageServings = nil
        recipeImportError = nil
        let items = recipe.ingredients.map { DraftIngredient.from(ingredient: $0) }
        let generated = suggestedRecipeTitle(namesAndGrams: items.map { ($0.name, $0.grams) })
        let followIngredients = isGeneratedRecipeTitle(recipe.name) || recipe.name == generated
        builder = RecipeDraft(
            name: followIngredients ? generated : recipe.name,
            nameEdited: !followIngredients,
            items: items,
            yieldGrams: recipe.yieldGrams,
            servings: recipe.servings
        )
        recipePath.append(RecipeRoute.builder)
    }

    func beginPortion(recipe: Recipe) {
        portionRecipeID = recipe.id
        portionFraction = recipe.servings > 0 ? 1 / recipe.servings : 0.25
        recipePath.append(RecipeRoute.portion(recipe.id))
    }

    func saveBuilder(openPortion: Bool = false) async {
        if !builder.nameEdited { syncBuilderTitle() }
        let name = builder.name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { toast("Name the recipe"); return }
        guard !builder.items.isEmpty else { toast("Add an ingredient"); return }
        for index in builder.items.indices {
            fillSensibleGrams(&builder.items[index])
            alignKitchenAmount(&builder.items[index])
            if builder.items[index].grams <= 0 {
                builder.items[index].amountIssue = "Enter an amount above 0 g, or remove this row."
            } else {
                builder.items[index].amountIssue = nil
            }
        }
        guard !builder.items.contains(where: { $0.grams <= 0 }) else { return }
        guard !builder.items.contains(where: \.nutritionMissing) else {
            toast("Nutrition is missing on a row. Look it up before saving.")
            return
        }
        builder.name = name
        let sent = builder.items.map { $0.ingredient() }
        do {
            let saved = try await track { try await self.api.saveRecipe(self.builder.write(), id: self.editingRecipeID) }
            freshIDs.insert(saved.id)
            editingRecipeID = saved.id
            toast("Recipe saved")
            await refreshRecipes()
            if let index = recipes.firstIndex(where: { $0.id == saved.id }) {
                recipes[index].ingredients = mergeMeasures(server: recipes[index].ingredients, local: sent)
            }
            if openPortion {
                portionRecipeID = saved.id
                recipePath.append(RecipeRoute.portion(saved.id))
            } else {
                recipePath = NavigationPath()
                tab = .recipes
            }
        } catch {
            fail(error)
        }
    }

    func deleteEditingRecipe() async {
        guard let id = editingRecipeID else { return }
        do {
            try await track { try await self.api.deleteRecipe(id: id) }
            freshIDs.remove(id)
            editingRecipeID = nil
            recipePath = NavigationPath()
            toast("Recipe deleted")
            await refreshRecipes()
        } catch {
            fail(error)
        }
    }

    func saveReviewAsRecipe() async {
        let totals = NutrientTotal.summing(reviewItems.map(\.nutrients))
        builder = RecipeDraft(
            name: reviewTitle,
            items: reviewItems,
            yieldGrams: reviewItems.reduce(0) { $0 + $1.grams },
            servings: 1
        )
        editingRecipeID = nil
        _ = totals
        await saveBuilder(openPortion: false)
    }

    func addLabelToRecipe() {
        guard let label else { return }
        let grams = label.loggedGrams
        let per100 = grams > 0 ? label.logged.scaled(by: 100 / grams) : label.logged
        let draft = DraftIngredient.fromPer100(name: label.name, grams: grams, per100: per100, source: "label")
        if builder.items.isEmpty && builder.name.isEmpty {
            builder = RecipeDraft(name: "", items: [draft], yieldGrams: nil, servings: 1)
        } else {
            builder.items.removeAll { $0.name == draft.name }
            builder.items.append(draft)
        }
        editingRecipeID = nil
        tab = .recipes
        recipePath.append(RecipeRoute.builder)
    }

    func share(recipeID: String, share: ShareWrite) async {
        do {
            try await track { try await self.api.shareRecipe(id: recipeID, share: share) }
            switch share {
            case .steady:
                toast("Copy sent to Steady. Fiber stays in abbl.")
            case let .user(id):
                let name = familyUsers.first { $0.id == id }?.name ?? "them"
                toast(demoMode ? "Copy sent to \(name) (demo)" : "Copy sent to \(name)")
            }
        } catch {
            fail(error)
        }
    }

    func loadFamily() async {
        guard user?.admin == true || demoMode else { return }
        do {
            let directory = try await track { try await self.api.directory() }
            invites = directory.invites
            familyUsers = directory.users
        } catch {
            fail(error)
        }
    }

    func createInvite(name: String, email: String) async -> Bool {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            toast("Enter a name")
            return false
        }
        let mail = email.trimmingCharacters(in: .whitespacesAndNewlines)
        if !mail.isEmpty && !(mail.contains("@") && mail.contains(".")) {
            toast("That email looks off")
            return false
        }
        do {
            freshCode = try await track { try await self.api.createInvite(name: trimmed, email: mail.isEmpty ? nil : mail) }
            await loadFamily()
            return true
        } catch {
            fail(error)
            return false
        }
    }

    func revoke(_ invite: Invite) async {
        do {
            try await track { try await self.api.revokeInvite(id: invite.id) }
            toast("Invite revoked")
            await loadFamily()
        } catch {
            fail(error)
        }
    }

    func remove(_ person: FamilyUser) async {
        do {
            try await track { try await self.api.disableUser(id: person.id) }
            toast("\(person.name) removed")
            await loadFamily()
        } catch {
            fail(error)
        }
    }

    func newPhoneCode(for person: FamilyUser) async {
        do {
            freshCode = try await track { try await self.api.reinvite(userId: person.id) }
            await loadFamily()
        } catch {
            fail(error)
        }
    }

    func setLoop(_ on: Bool) {
        loopEnabled = on
        defaults.set(on, forKey: Keys.loop)
    }

    func setLoopAuto(_ on: Bool) {
        loopAuto = on
        defaults.set(on, forKey: Keys.loopAuto)
    }

    /// Whole carb grams when this meal may be handed to Loop. Nil when the gates fail.
    func eligibleLoopGrams(_ meal: Meal) -> Int? {
        guard loopEnabled, user?.admin == true, !demoMode, meal.date == localDayString() else { return nil }
        let grams = Int(meal.totals.carbsG.rounded())
        guard grams >= 1, carbEntryURL(grams: meal.totals.carbsG) != nil else { return nil }
        return grams
    }

    /// Button title for the logged toast. Nil in automatic mode, and nil when the gates fail.
    func loopToastTitle(for meal: Meal) -> String? {
        guard !loopAuto, let grams = eligibleLoopGrams(meal) else { return nil }
        return "Send \(grams) g to Loop"
    }

    func loopResendPrompt(for meal: Meal) -> String? {
        guard loopWasSent(meal), let grams = eligibleLoopGrams(meal) else { return nil }
        return "Already sent to Loop. Send \(grams) g again?"
    }

    func loopWasSent(_ meal: Meal) -> Bool {
        loopSentIDs.contains(meal.id)
    }

    /// Shows the logged toast. Adds the Loop button unless automatic open is on. Automatic open happens here, after the toast.
    func presentNewMeal(_ meal: Meal, message: String, undo: (() -> Void)? = nil) async {
        if let title = loopToastTitle(for: meal) {
            toast(message, undo: undo, loopTitle: title, loop: { [weak self] in
                Task { await self?.sendCarbsToLoop(meal) }
            })
        } else {
            toast(message, undo: undo)
        }
        if loopAuto {
            await sendCarbsToLoop(meal)
        }
    }

    /// Opens Loop's carb screen. abbl does not dose and does not record anything in Loop.
    func sendCarbsToLoop(_ meal: Meal) async {
        guard let grams = eligibleLoopGrams(meal), let url = carbEntryURL(grams: Double(grams)) else { return }
        let opened = await loop.open(url)
        if opened {
            markLoopSent(meal)
        } else {
            toast("Loop isn't on this phone.")
        }
    }

    func setHealth(_ enabled: Bool) async {
        if enabled {
            let allowed = await health.requestAccess()
            healthEnabled = allowed
            defaults.set(allowed, forKey: Keys.health)
            toast(allowed ? "Apple Health is on" : "Apple Health access is off in Settings")
        } else {
            healthEnabled = false
            defaults.set(false, forKey: Keys.health)
        }
    }

    func setUnit(_ unit: FoodUnit) {
        preferredUnit = unit
        defaults.set(unit.rawValue, forKey: Keys.unit)
    }

    func setBodyMeasure(_ measure: BodyMeasure) {
        bodyMeasure = measure
        defaults.set(measure.rawValue, forKey: Keys.measure)
    }

    func setAppearance(_ appearance: Appearance) {
        self.appearance = appearance
        defaults.set(appearance.rawValue, forKey: Keys.appearance)
    }

    func goToday() {
        noteTab(.today)
        logPath = NavigationPath()
    }

    /// Sets the tab and, when Log is entered or left, applies the meal-slot rule.
    func noteTab(_ next: Tab) {
        if tab == .log, next != .log { leaveLog() }
        if next == .log, tab != .log { refreshMealSlotIfNeeded() }
        tab = next
    }

    func pinMealSlot(_ slot: MealSlot) {
        mealSlot = slot
        mealSlotPinned = true
    }

    func chooseMealSlot(_ slot: MealSlot) {
        pinMealSlot(slot)
        noteTab(.log)
    }

    func refreshMealSlotIfNeeded() {
        guard !mealSlotPinned, !hasMealDraft else { return }
        mealSlot = MealSlot.current()
    }

    func leaveLog() {
        mealSlotPinned = false
    }

    var mealSlotBinding: Binding<MealSlot> {
        Binding(
            get: { self.mealSlot },
            set: { self.pinMealSlot($0) }
        )
    }

    func openLog(_ route: LogRoute) {
        tab = .log
        logPath.append(route)
    }

    func toast(_ text: String, undo: (() -> Void)? = nil, loopTitle: String? = nil, loop: (() -> Void)? = nil) {
        toastText = text
        toastUndo = undo
        toastLoopTitle = loopTitle
        toastLoop = loop
        toastTask?.cancel()
        let hold: UInt64
        if loopTitle != nil {
            hold = 6_000_000_000
        } else if undo != nil {
            hold = 4_000_000_000
        } else {
            hold = 2_200_000_000
        }
        toastTask = Task {
            try? await Task.sleep(nanoseconds: hold)
            if !Task.isCancelled { clearToast() }
        }
    }

    func performToastUndo() {
        let action = toastUndo
        clearToast()
        action?()
    }

    func performToastLoop() {
        let action = toastLoop
        toastLoop = nil
        toastLoopTitle = nil
        action?()
    }

    private func clearToast() {
        toastTask?.cancel()
        toastText = nil
        toastUndo = nil
        toastLoopTitle = nil
        toastLoop = nil
    }

    private func loadLoopSent() {
        guard let data = defaults.data(forKey: Keys.loopSent),
              let stored = try? JSONDecoder().decode([String: String].self, from: data) else {
            loopSentDays = [:]
            loopSentIDs = []
            return
        }
        loopSentDays = stored
        pruneLoopSent()
    }

    func markLoopSent(_ meal: Meal) {
        loopSentDays[meal.id] = meal.date
        pruneLoopSent()
    }

    private func pruneLoopSent() {
        let calendar = Calendar.current
        let today = dateFrom(day: localDayString(), time: "00:00", calendar: calendar)
        loopSentDays = loopSentDays.filter { _, day in
            let then = dateFrom(day: day, time: "00:00", calendar: calendar)
            let age = calendar.dateComponents([.day], from: then, to: today).day ?? 99
            return (0...7).contains(age)
        }
        loopSentIDs = Set(loopSentDays.keys)
        if let data = try? JSONEncoder().encode(loopSentDays) {
            defaults.set(data, forKey: Keys.loopSent)
        }
    }

    /// Logs the same portion into the meal slot for this time of day.
    func quickAdd(_ item: QuickAddItem, slot chosenSlot: MealSlot? = nil, name: String? = nil, allowDuplicate: Bool = false) async {
        guard !item.items.isEmpty, !quickAddInFlight, !savingLoggingStatus,
              !dayFailed, day.date == viewDay, !catchUpLoading else { return }
        let slot = chosenSlot ?? MealSlot.current()
        if !allowDuplicate, warnDuplicate(items: item.items, date: viewDay, slot: slot, retry: { [weak self] in
            Task { await self?.quickAdd(item, slot: slot, name: name, allowDuplicate: true) }
        }) { return }
        quickAddInFlight = true
        defer { quickAddInFlight = false }
        if !hasMealDraft { mealSlot = slot }
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        let title = name ?? (item.isSavedPortion ? item.name : nil)
        let write = MealWrite.items(date: viewDay, time: slot.time, meal: slot.rawValue, items: item.items, name: title, note: nil, source: nil)
        do {
            let meal = try await track { try await self.api.createMeal(write) }
            await syncHealth(meal)
            noteQuickAdd(meal)
            await refreshDay(afterMealChange: true)
            await presentNewMeal(meal, message: "Added to \(slot.title)", undo: { [weak self] in
                Task { await self?.undoQuickAdd(meal) }
            })
        } catch {
            fail(error)
        }
    }

    func copyPreviousMeal(_ meal: Meal, to date: String) async {
        guard date == viewDay else { return }
        let item = QuickAddItem(key: "copy:\(meal.id)", name: meal.title, kcal: meal.totals.kcal,
                                fiberG: meal.totals.fiberG, count: 1, pinned: false, hidden: false, items: meal.items)
        await quickAdd(item, slot: meal.slot, name: meal.name)
    }

    func quickAdds(for slot: MealSlot) -> [QuickAddItem] {
        guard !quickAddLibrary.isEmpty else { return quickAdds }
        return QuickAdd.row(library: quickAddLibrary, slot: slot)
    }

    func adjustQuickAdd(_ item: QuickAddItem, slot: MealSlot = .current()) {
        chooseMealSlot(slot)
        addRecent(item)
    }

    func saveQuickAddPortion(_ item: QuickAddItem) {
        guard item.isSavedPortion, item.pinned, !item.items.isEmpty, user != nil else { return }
        var prefs = quickAddPrefs()
        if let index = prefs.pinned.firstIndex(where: { $0.key == item.key }) {
            prefs.pinned[index] = item
        } else {
            prefs.pinned.insert(item, at: 0)
        }
        storeQuickAddPrefs(prefs)
        rebuildQuickAdds()
        toast("Portion saved")
    }

    func setQuickAddPinned(_ item: QuickAddItem, pinned: Bool) {
        var prefs = quickAddPrefs()
        prefs.pinned.removeAll { $0.key == item.key }
        if pinned || item.isSavedPortion { prefs.hidden.removeAll { $0 == item.key } }
        if pinned {
            var saved = item
            saved.pinned = true
            saved.hidden = false
            prefs.pinned.insert(saved, at: 0)
        }
        storeQuickAddPrefs(prefs)
        rebuildQuickAdds()
    }

    func setQuickAddHidden(_ item: QuickAddItem, hidden: Bool) {
        var prefs = quickAddPrefs()
        prefs.hidden.removeAll { $0 == item.key }
        if hidden { prefs.hidden.append(item.key) }
        storeQuickAddPrefs(prefs)
        rebuildQuickAdds()
    }

    /// One bounded read rather than thirty individual day requests.
    func refreshQuickAdds(force: Bool = false) async {
        guard !quickAddLocked else { return }
        // A slow or unavailable history endpoint must not hide locally saved portions.
        if quickAddLibrary.isEmpty, user != nil, !quickAddPrefs().pinned.isEmpty { rebuildQuickAdds() }
        if !force, let quickAddFetchedAt, Date().timeIntervalSince(quickAddFetchedAt) < 600 { return }
        quickAddGeneration += 1
        let generation = quickAddGeneration
        let account = user?.id
        let dates = recentDayStrings(count: 30)
        guard let start = dates.last, let end = dates.first else { return }
        var collected: [Meal]
        do {
            collected = try await api.mealHistory(start: start, end: end)
        } catch {
            // A failed refresh must not overwrite the existing quick-add library with empty data.
            return
        }
        guard account == user?.id, !quickAddLocked else { return }
        collected.removeAll { quickAddRemoved.contains($0.id) }
        if demoMode {
            collected.removeAll { SampleData.sampleMealIDs.contains($0.id) }
        }
        if generation == quickAddGeneration {
            quickAddMeals = collected
        } else {
            var byID = Dictionary(uniqueKeysWithValues: quickAddMeals.map { ($0.id, $0) })
            for meal in collected where byID[meal.id] == nil {
                byID[meal.id] = meal
            }
            quickAddMeals = Array(byID.values)
        }
        quickAddFetchedAt = Date()
        rebuildQuickAdds()
    }

    func barcodeNutrients() -> Nutrients? {
        guard let food = barcodeFood else { return nil }
        let reading = barcodeReading ?? BarcodeReading.resolve(food)
        switch barcodeUnit {
        case "g":
            return reading.amount(grams: barcodeGrams)
        case "oz":
            return reading.amount(grams: barcodeGrams)
        default:
            return reading.amount(servings: barcodeServings)
        }
    }

    func searchFoodsDirect(_ query: String) async throws -> [FoodHit] {
        try await api.searchFoods(query)
    }

    private func undoQuickAdd(_ meal: Meal) async {
        do {
            try await track { try await self.api.deleteMeal(id: meal.id) }
            await health.remove(mealID: meal.id)
            forgetQuickAdd(meal.id)
            toast("Removed")
            await refreshDay(afterMealChange: true)
        } catch {
            fail(error)
        }
    }

    private func meals(on date: String) async -> [Meal] {
        do {
            return try await api.day(date).meals
        } catch {
            return []
        }
    }

    private func noteQuickAdd(_ meal: Meal) {
        guard !quickAddLocked else { return }
        if demoMode && SampleData.sampleMealIDs.contains(meal.id) { return }
        quickAddGeneration += 1
        quickAddRemoved.remove(meal.id)
        quickAddMeals.removeAll { $0.id == meal.id }
        quickAddMeals.append(meal)
        rebuildQuickAdds()
    }

    private func forgetQuickAdd(_ id: String) {
        guard !quickAddLocked else { return }
        quickAddGeneration += 1
        quickAddRemoved.insert(id)
        quickAddMeals.removeAll { $0.id == id }
        rebuildQuickAdds()
    }

    private func rebuildQuickAdds() {
        guard !quickAddLocked else { return }
        let window = Set(recentDayStrings(count: 30))
        let meals = quickAddMeals.filter { window.contains($0.date) }
        let catalog = QuickAdd.catalog(meals: meals, recipes: recipes)
        let prefs = quickAddPrefs()
        let hidden = Set(prefs.hidden)
        quickAdds = QuickAdd.row(catalog: catalog, pinned: prefs.pinned, hidden: hidden)
        quickAddLibrary = QuickAdd.library(catalog: catalog, pinned: prefs.pinned, hidden: hidden)
    }

    private func quickAddPrefs() -> QuickAddPrefs {
        guard let data = defaults.data(forKey: quickAddKey),
              let prefs = try? JSONDecoder().decode(QuickAddPrefs.self, from: data) else {
            return .empty
        }
        return prefs
    }

    private func storeQuickAddPrefs(_ prefs: QuickAddPrefs) {
        guard let data = try? JSONEncoder().encode(prefs) else { return }
        defaults.set(data, forKey: quickAddKey)
    }

    private var quickAddKey: String {
        "abbl.quickAdd.\(user?.id ?? "local")"
    }

    private func applyDemoAnswer(_ text: String) {
        let lower = text.lowercased()
        if lower.contains("1 tbsp") {
            helperOil = "1 tbsp"
            resizeOil(grams: 14, confidence: 0.98, unit: .tablespoons)
        } else if lower.contains("2 tbsp") {
            helperOil = "2 tbsp"
            resizeOil(grams: 27, confidence: 0.98, unit: .tablespoons)
        } else if lower.contains("not sure") {
            helperOil = "Not sure"
            resizeOil(grams: 20, confidence: 0.55, unit: nil)
        } else if lower.contains("cooked") {
            helperRice = "Cooked"
            replaceRice(name: "Brown rice, cooked", grams: 650, per100: SampleData.per100(123, 2.7, 25.6, 1, 1.8), cup: 158)
        } else if lower.contains("dry") {
            helperRice = "Dry"
            replaceRice(name: "Brown rice, dry", grams: 240, per100: SampleData.per100(365, 7.5, 76, 2.7, 3.5), cup: 185)
        }
    }

    private func resizeOil(grams: Double, confidence: Double, unit: FoodUnit?) {
        helperItems = helperItems.map { item in
            guard item.name.lowercased().contains("oil") else { return item }
            var copy = item
            copy.grams = grams
            copy.confidence = confidence
            copy.unit = unit
            copy.measure = foodMeasure(for: copy.name)
            if copy.grams > 0 { copy.amountIssue = nil }
            return copy
        }
    }

    private func replaceRice(name: String, grams: Double, per100: Nutrients, cup: Double) {
        helperItems = helperItems.map { item in
            guard item.name.lowercased().contains("rice") else { return item }
            return DraftIngredient.fromPer100(
                name: name,
                grams: grams,
                per100: per100,
                source: "ai",
                confidence: 0.98,
                measure: FoodMeasure(gramsPerCup: cup, gramsPerPiece: nil)
            )
        }
    }

    private func syncHealth(_ meal: Meal) async {
        await health.sync(
            mealID: meal.id,
            title: meal.title,
            when: dateFrom(day: meal.date, time: meal.time),
            nutrients: meal.totals.nutrients,
            enabled: healthEnabled
        )
    }

    private func fail(_ error: Error) {
        if error is CancellationError { return }
        if let error = error as? ABBLError, error.signOut {
            tokens.clear()
            api.token = nil
            user = nil
            eveningReminder.end()
            phase = .signedOut
        }
        let text = friendly(error)
        if !text.isEmpty { toast(text) }
    }

    private func track<T>(_ work: () async throws -> T) async throws -> T {
        busyCount += 1
        let slow = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 8_000_000_000)
            if !Task.isCancelled { self.activityMessage = "Waking the server… The first request can take a minute." }
        }
        defer {
            busyCount = max(0, busyCount - 1)
            slow.cancel()
            if busyCount == 0 { activityMessage = nil }
        }
        return try await work()
    }

    private func parsedGrams(_ text: String?) -> Double? {
        guard let text else { return nil }
        let number = text.split(whereSeparator: { !$0.isNumber && $0 != "." }).first
        return number.flatMap { Double($0) }
    }

    private enum Keys {
        static let demo = "abbl.demoMode"
        static let unit = "abbl.unit"
        static let measure = "abbl.measure"
        static let health = "abbl.health"
        static let loop = "abbl.loop"
        static let loopAuto = "abbl.loop.auto"
        static let loopSent = "abbl.loop.sent"
        static let appearance = "abbl.appearance"
    }
}
