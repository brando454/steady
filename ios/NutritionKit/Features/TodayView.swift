import SwiftUI

struct TodayView: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @EnvironmentObject private var model: AppModel
    @State private var confirmDelete = false
    @State private var resend: Meal?
    @State private var showDayPicker = false
    @State private var copyDate: String?
    @State private var previous: [Meal]?
    @State private var loadingPrevious = false
    @State private var portionItem: QuickAddItem?
    @State private var removingPortion: QuickAddItem?
    @State private var quickSlot: MealSlot?

    private var meals: [Meal] { model.visibleMeals }
    private var totals: NutrientTotal { model.visibleTotals }
    private var fiberHit: Bool {
        guard let goal = model.targets.fiberG, goal > 0, let eaten = totals.fiberG else { return false }
        return eaten >= goal && !totals.fiberUnknown
    }

    var body: some View {
        TrackedScroll(tab: .today) {
            header
            if model.viewingToday, model.morningLog != nil {
                TimelineView(.periodic(from: .now, by: 60)) { context in
                    if model.morningLog?.date == AppModel.morningDate(at: context.date) {
                        MorningCatchUpCard()
                    }
                }
            }
            ABCard {
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .center, spacing: 16) {
                        CalorieRing(eaten: totals.kcal, goal: model.targets.kcal)
                        VStack(alignment: .leading, spacing: 10) {
                            stat(formatInt(totals.kcal), "eaten")
                            stat(formatInt(model.targets.kcal), "daily target")
                        }
                    }
                    VStack(alignment: .leading, spacing: 12) {
                        CalorieRing(eaten: totals.kcal, goal: model.targets.kcal)
                        stat(formatInt(totals.kcal), "eaten")
                        stat(formatInt(model.targets.kcal), "daily target")
                    }
                }
            }
            ABCard {
                MacroMeter(label: "Protein", value: totals.proteinG, goal: model.targets.proteinG, unit: "g")
                MacroMeter(label: "Carbs", value: totals.carbsG, goal: model.targets.carbsG, unit: "g")
                MacroMeter(label: "Fat", value: totals.fatG, goal: model.targets.fatG, unit: "g")
                MacroMeter(label: "Fiber", value: totals.fiberUnknown && (totals.fiberG == nil || totals.fiberG == 0) ? nil : totals.fiberG, goal: model.targets.fiberG ?? 0, unit: "g", fiber: true, celebrate: fiberHit, unknown: totals.fiberUnknown && (totals.fiberG == nil || totals.fiberG == 0))
                if fiberHit {
                    Text("🌿 Fiber goal reached. Nice work.")
                        .font(.abblFootnote)
                        .foregroundStyle(Color.abblDeep)
                }
                if totals.fiberUnknown {
                    Text("A logged item doesn't list fiber, so this total may be low.")
                        .font(.abblFootnote)
                        .foregroundStyle(Color.abblTertiary)
                }
            }
            loggingStatusRow
            if !model.quickAdds.isEmpty {
                TimelineView(.periodic(from: .now, by: 60)) { context in
                    let automatic = MealSlot.current(date: context.date)
                    let slot = quickSlot ?? automatic
                    VStack(alignment: .leading, spacing: 16) {
                        quickAddRow(slot: slot)
                        if automatic == .snack || automatic == .dinner {
                            ProteinGapView(slot: slot)
                        }
                    }
                }
            }
            copyPreviousRow
            if meals.isEmpty {
                emptyPlate
            } else {
                ForEach(MealSlot.allCases) { slot in
                    let rows = meals.filter { $0.slot == slot }
                    if rows.isEmpty && slot != .dinner { EmptyView() } else {
                        VStack(alignment: .leading, spacing: 8) {
                            ABCaption(text: slot.title)
                            ForEach(rows) { meal in
                                Button { model.editingMeal = meal } label: { mealRow(meal) }
                                    .buttonStyle(.plain)
                                    .contextMenu {
                                        Button("Edit") { model.editingMeal = meal }
                                        if model.loopEnabled && meal.date == localDayString() {
                                            Button("Send carbs to Loop") {
                                                if model.loopResendPrompt(for: meal) != nil {
                                                    resend = meal
                                                } else {
                                                    Task { await model.sendCarbsToLoop(meal) }
                                                }
                                            }
                                        }
                                        Button("Delete", role: .destructive) {
                                            model.editingMeal = meal
                                            confirmDelete = true
                                        }
                                    }
                            }
                            if rows.isEmpty {
                                Button {
                                    model.chooseMealSlot(.dinner)
                                } label: {
                                    Text("+ Add dinner")
                                        .font(.abblSubheadline)
                                        .foregroundStyle(Color.abblTertiary)
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 12)
                                        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.abblBorder, style: StrokeStyle(lineWidth: 1, dash: [4])))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
            }
            if model.dayFailed {
                ABButton(title: "Try today again", primary: true) { Task { await model.refreshDay() } }
            }
        }
        .sheet(item: $model.editingMeal) { meal in
            MealEditor(meal: meal)
        }
        .confirmationDialog(
            model.loopResendPrompt(for: resend ?? Meal(id: "", date: "", time: "", items: [], totals: .zero)) ?? "",
            isPresented: Binding(get: { resend != nil }, set: { if !$0 { resend = nil } }),
            titleVisibility: .visible
        ) {
            Button("Send again") {
                if let meal = resend {
                    Task { await model.sendCarbsToLoop(meal) }
                }
            }
            Button("Cancel", role: .cancel) { resend = nil }
        }
        .task {
            await model.refreshDay()
            await model.refreshQuickAdds()
        }
        .task(id: model.viewDay) { await model.refreshMorning() }
        .onChange(of: model.viewDay) { _, _ in quickSlot = nil }
        .alert(item: $removingPortion) { item in
            Alert(
                title: Text("Remove \(item.name) from Quick add?"),
                message: Text("Meals you’ve already logged will stay the same."),
                primaryButton: .destructive(Text("Remove")) { model.setQuickAddPinned(item, pinned: false) },
                secondaryButton: .cancel()
            )
        }
        .sheet(item: $portionItem) { item in
            QuickAddPortionView(item: item, slot: quickSlot ?? MealSlot.current())
        }
        .sheet(isPresented: $showDayPicker) {
            DayPickerSheet(day: model.viewDay) { picked in
                model.viewDay = picked
                Task { await model.refreshDay() }
            }
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Eat").font(.system(.largeTitle, design: .serif))
                Spacer()
                Button {
                    if model.hasMealDraft { model.noteTab(.log) }
                    else { model.chooseMealSlot(.current()) }
                } label: {
                    Label(model.hasMealDraft ? "Resume meal" : model.viewingToday ? "Log " + MealSlot.current().title.lowercased() : "Log food", systemImage: "plus")
                        .font(.subheadline.bold()).padding(.horizontal, 14).frame(minHeight: 44)
                        .foregroundStyle(Color.abblOnAccent).background(Color.abblAccent, in: Capsule())
                }
            }
            HStack {
                Button { model.shiftViewDay(-1) } label: {
                    Image(systemName: "chevron.left").frame(width: 44, height: 44)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Previous day")
                Spacer()
                Button { if model.hasMealDraft { model.toast("Finish your current meal in Log first.") } else { showDayPicker = true } } label: {
                    VStack(spacing: 0) {
                        Text(model.viewingToday ? "Today" : dayStamp(model.viewDay))
                            .font(.abblTitle3.weight(.light))
                        Text(longWeekday(dateFrom(day: model.viewDay, time: "12:00")))
                            .font(.abblFootnote)
                            .foregroundStyle(Color.abblSecondary)
                    }
                    .frame(minHeight: 44)
                }
                .buttonStyle(.plain)
                Spacer()
                Button { model.shiftViewDay(1) } label: {
                    Image(systemName: "chevron.right").frame(width: 44, height: 44)
                }
                .buttonStyle(.plain)
                .disabled(model.viewingToday)
                .opacity(model.viewingToday ? 0.35 : 1)
                .accessibilityLabel("Next day")
            }
            if !model.viewingToday {
                HStack {
                    Text("Viewing \(dayStamp(model.viewDay))")
                        .font(.abblFootnote)
                        .foregroundStyle(Color.abblWarning)
                    Spacer()
                    Button("Back to today") {
                        guard !model.hasMealDraft else { model.toast("Finish your current meal in Log first."); return }
                        model.viewDay = localDayString()
                        Task { await model.refreshDay() }
                    }
                    .font(.abblFootnote.weight(.medium))
                    .foregroundStyle(Color.abblWarning)
                    .frame(minHeight: 44)
                }
                .padding(.horizontal, 12)
                .background(Color.abblWarningSoft, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
            HStack(spacing: 0) {
                ForEach(week, id: \.self) { date in
                    let key = localDayString(date)
                    let selected = key == model.viewDay
                    Button {
                        let delta = Calendar.current.dateComponents([.day], from: dateFrom(day: model.viewDay, time: "12:00"), to: date).day ?? 0
                        model.shiftViewDay(delta)
                    } label: {
                        VStack(spacing: 3) {
                            Text(date.formatted(.dateTime.weekday(.narrow))).font(.caption)
                            Text(date.formatted(.dateTime.day())).font(.subheadline.bold())
                        }.frame(maxWidth: .infinity, minHeight: 49)
                            .foregroundStyle(selected ? Color.abblOnAccent : Color.abblText)
                            .background(selected ? Color.abblDeep : Color.clear, in: Capsule())
                    }.disabled(key > localDayString())
                        .opacity(key > localDayString() ? 0.35 : 1)
                        .accessibilityLabel(date.formatted(date: .long, time: .omitted))
                        .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
        }
    }

    private var week: [Date] {
        let calendar = Calendar.current
        let day = dateFrom(day: model.viewDay, time: "12:00")
        let offset = (calendar.component(.weekday, from: day) + 5) % 7
        return (0..<7).compactMap { calendar.date(byAdding: .day, value: $0-offset, to: day) }
    }

    private func stat(_ value: String, _ caption: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(value)
                .font(.abblTitle3.weight(.light))
                .monospacedDigit()
                .foregroundStyle(Color.abblText)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
            Text(caption).font(.abblFootnote).foregroundStyle(Color.abblSecondary)
        }
    }

    private func quickAddRow(slot: MealSlot) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                ABCaption(text: "Quick add")
                Spacer()
                Menu {
                    Button("Use time of day") { quickSlot = nil }
                    ForEach(MealSlot.allCases) { choice in
                        Button {
                            quickSlot = choice
                        } label: {
                            if choice == slot { Label(choice.title, systemImage: "checkmark") }
                            else { Text(choice.title) }
                        }
                    }
                } label: {
                    HStack(spacing: 5) {
                        Text(slot.title)
                        Image(systemName: "chevron.down").font(.caption2)
                    }
                    .frame(minHeight: 44)
                    .font(.abblSubheadline)
                    .foregroundStyle(Color.abblDeep)
                }
                .accessibilityLabel("Quick add meal, \(slot.title)")
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(model.quickAdds(for: slot)) { item in
                        quickAddCard(item, slot: slot)
                    }
                }
            }
            .id(slot)
        }
    }

    private func quickAddCard(_ item: QuickAddItem, slot: MealSlot) -> some View {
        HStack(spacing: 0) {
            Button {
                Task { await model.quickAdd(item, slot: slot) }
            } label: {
                VStack(alignment: .leading, spacing: 3) {
                    Text(item.name)
                        .font(.abblSubheadline.weight(.medium))
                        .foregroundStyle(Color.abblText)
                    Text(item.detail)
                        .font(.abblFootnote)
                        .foregroundStyle(Color.abblSecondary)
                }
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                .frame(width: 185, alignment: .leading)
                .frame(minHeight: 44)
                .padding(.vertical, 8)
                .padding(.leading, 12)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(model.dayFailed || model.day.date != model.viewDay || model.savingLoggingStatus)
            .accessibilityLabel("Add \(item.name) to \(slot.title), \(item.detail)")
            .contextMenu { quickAddMenu(item, slot: slot) }
            Menu { quickAddMenu(item, slot: slot) } label: {
                Image(systemName: "ellipsis.circle")
                    .foregroundStyle(Color.abblDeep)
                    .frame(width: 44, height: 44)
            }
            .accessibilityLabel("Options for \(item.name)")
        }
        .background(Color.abblCard, in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color.abblBorder, lineWidth: 1))
    }

    @ViewBuilder
    private func quickAddMenu(_ item: QuickAddItem, slot: MealSlot) -> some View {
        Button(item.isSavedPortion ? "Edit saved portion" : "Save named portion") { portionItem = item }
        Button("Adjust before logging") { model.adjustQuickAdd(item, slot: slot) }
        if item.isSavedPortion {
            Button("Remove saved portion", role: .destructive) { removingPortion = item }
        } else {
            Button(item.pinned ? "Unpin" : "Pin portion") { model.setQuickAddPinned(item, pinned: !item.pinned) }
        }
        Button("Hide from Quick add") { model.setQuickAddHidden(item, hidden: true) }
    }

    private var loggingStatusRow: some View {
        ABCard {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Logging status").font(.abblCallout)
                    Text("Optional · helps your weekly review")
                        .font(.abblFootnote)
                        .foregroundStyle(Color.abblSecondary)
                }
                Spacer()
                Menu {
                    ForEach(LoggingStatus.allCases) { status in
                        Button {
                            Task { await model.setLoggingStatus(status) }
                        } label: {
                            if status == (model.day.loggingStatus ?? .unmarked) {
                                Label(status.title, systemImage: "checkmark")
                            } else { Text(status.title) }
                        }
                    }
                } label: {
                    HStack(spacing: 4) {
                        Text((model.day.loggingStatus ?? .unmarked).title)
                        Image(systemName: "chevron.down").font(.caption2)
                    }
                    .font(.abblSubheadline)
                    .foregroundStyle(Color.abblDeep)
                }
                .disabled(model.day.date != model.viewDay || model.savingLoggingStatus)
            }
            Button {
                let date = model.viewDay
                Task { await model.openCatchUp(date: date) }
            } label: {
                Label("Review meals", systemImage: "checklist")
                    .font(.abblSubheadline.weight(.medium))
                    .foregroundStyle(Color.abblDeep)
                    .frame(minHeight: 44)
            }
            .disabled(model.savingLoggingStatus)
        }
    }

    private var copyPreviousRow: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button {
                if copyDate == model.viewDay {
                    copyDate = nil
                    return
                }
                let date = model.viewDay
                copyDate = date
                previous = nil
                loadingPrevious = true
                Task {
                    let result = await model.previousMeals(for: date)
                    if copyDate == date {
                        previous = result
                        loadingPrevious = false
                    }
                }
            } label: {
                HStack {
                    Image(systemName: "doc.on.doc")
                    Text("Copy from previous day")
                    Spacer()
                    Image(systemName: copyDate == model.viewDay ? "chevron.up" : "chevron.down")
                }
                .font(.abblSubheadline)
                .foregroundStyle(Color.abblDeep)
                .padding(.vertical, 8)
            }
            .buttonStyle(.plain)
            if copyDate == model.viewDay {
                if loadingPrevious { ProgressView() }
                else if let rows = previous {
                    if rows.isEmpty {
                        Text("No meals logged the previous day.").font(.abblFootnote).foregroundStyle(Color.abblSecondary)
                    }
                    ForEach(rows) { meal in
                        Button {
                            let date = model.viewDay
                            copyDate = nil
                            Task { await model.copyPreviousMeal(meal, to: date) }
                        } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(meal.title).font(.abblCallout).foregroundStyle(Color.abblText)
                                    Text("\(meal.slot.title) · \(formatInt(meal.totals.kcal)) kcal · \(formatAmount(meal.totals.proteinG)) g protein")
                                        .font(.abblFootnote).foregroundStyle(Color.abblSecondary)
                                }
                                Spacer()
                                Image(systemName: "plus.circle").foregroundStyle(Color.abblDeep)
                            }
                            .padding(.vertical, 8)
                        }
                        .buttonStyle(.plain)
                    }
                } else {
                    Text("Couldn't load the previous day. Close and try again.").font(.abblFootnote).foregroundStyle(Color.abblSecondary)
                }
            }
        }
        .onChange(of: model.viewDay) { _, _ in
            copyDate = nil
            previous = nil
            loadingPrevious = false
        }
    }

    private var emptyPlate: some View {
        ABCard {
            VStack(spacing: 10) {
                SettlingBowl()
                Text("A blank plate")
                    .font(.abblBody.weight(.light))
                Text("Nothing logged yet. What's cooking today?")
                    .font(.abblSubheadline)
                    .foregroundStyle(Color.abblSecondary)
                    .multilineTextAlignment(.center)
                ABButton(title: "Log something", primary: true) { model.noteTab(.log) }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 6)
        }
    }

    private func mealRow(_ meal: Meal) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            if dynamicTypeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 2) {
                    Text(meal.title)
                        .font(.abblCallout)
                        .foregroundStyle(Color.abblText)
                        .fixedSize(horizontal: false, vertical: true)
                    Text("\(formatInt(meal.totals.kcal)) kcal")
                        .font(.abblCallout)
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.5)
                }
            } else {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text(meal.title)
                        .font(.abblCallout)
                        .foregroundStyle(Color.abblText)
                        .lineLimit(1)
                    Spacer(minLength: 8)
                    Text("\(formatInt(meal.totals.kcal)) kcal")
                        .font(.abblCallout)
                        .monospacedDigit()
                        .lineLimit(1)
                        .fixedSize()
                }
            }
            if model.loopWasSent(meal) {
                Text("Sent to Loop")
                    .font(.abblFootnote)
                    .foregroundStyle(Color.abblTertiary)
            }
            ViaAITag(origin: meal.origin)
            Text("P \(formatInt(meal.totals.proteinG)) · C \(formatInt(meal.totals.carbsG)) · F \(formatInt(meal.totals.fatG)) · Fi \(fiberTotalText(meal.totals))")
                .font(.abblFootnote)
                .monospacedDigit()
                .foregroundStyle(Color.abblTertiary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.abblBorder.opacity(0.8)))
    }
}

private struct SettlingBowl: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var settled = false

    var body: some View {
        SageBowl()
            .frame(width: 48, height: 40)
            .scaleEffect(reduceMotion || settled ? 1 : 0.97)
            .offset(y: reduceMotion || settled ? 0 : 3)
            .onAppear {
                guard !reduceMotion else {
                    settled = true
                    return
                }
                withAnimation(.easeOut(duration: 0.35)) { settled = true }
            }
            .accessibilityHidden(true)
    }
}

/// A small bowl drawn in the sage accent. A fixed frame keeps the stroke from stretching.
private struct SageBowl: View {
    var body: some View {
        Canvas { context, size in
            let style = StrokeStyle(lineWidth: 1.75, lineCap: .round, lineJoin: .round)
            var rim = Path()
            rim.addEllipse(in: CGRect(x: size.width * 0.08, y: size.height * 0.12, width: size.width * 0.84, height: size.height * 0.32))
            var bowl = Path()
            bowl.move(to: CGPoint(x: size.width * 0.16, y: size.height * 0.30))
            bowl.addQuadCurve(
                to: CGPoint(x: size.width * 0.84, y: size.height * 0.30),
                control: CGPoint(x: size.width * 0.50, y: size.height * 0.98)
            )
            context.stroke(rim, with: .color(Color.abblAccent), style: style)
            context.stroke(bowl, with: .color(Color.abblAccent), style: style)
        }
    }
}

struct DayPickerSheet: View {
    @Environment(\.dismiss) private var dismiss
    var day: String
    var onPick: (String) -> Void
    @State private var date = Date()

    var body: some View {
        NavigationStack {
            ScreenColumn {
                FlowLayout(spacing: 6) {
                    ABChip(title: "Today", selected: localDayString(date) == localDayString(), small: true) { date = Date() }
                    if let yesterday = Calendar.current.date(byAdding: .day, value: -1, to: Date()) {
                        ABChip(title: "Yesterday", selected: localDayString(date) == localDayString(yesterday), small: true) { date = yesterday }
                    }
                }
                DatePicker("Day", selection: $date, in: earliest...Date(), displayedComponents: .date)
                    .datePickerStyle(.graphical)
                    .labelsHidden()
                Text("Any past day is fine. Apple Health uses this date.")
                    .font(.abblFootnote)
                    .foregroundStyle(Color.abblSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        onPick(localDayString(date))
                        dismiss()
                    }
                }
                ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } }
            }
        }
        .onAppear { date = dateFrom(day: day, time: "12:00") }
    }

    private var earliest: Date { dateFrom(day: "2000-01-01", time: "12:00") }
}

/// Removing the last food is not an empty save. It asks to delete the meal.
enum MealDraftRemoval: Equatable {
    case dropFromDraft
    case confirmDeleteMeal

    static func outcome(itemCount: Int) -> MealDraftRemoval {
        itemCount <= 1 ? .confirmDeleteMeal : .dropFromDraft
    }
}

struct MealEditor: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    let meal: Meal
    /// Snapshot only. Reveals the trailing Remove control on the first row.
    var revealSwipe = false
    @State private var items: [DraftIngredient] = []
    @State private var slot: MealSlot = .dinner
    @State private var day: String = ""
    @State private var confirming = false
    @State private var showDayPicker = false
    @State private var editing: ComposerItem?
    @State private var saveError: String?

    var body: some View {
        NavigationStack {
            ScreenColumn {
                ABHeader(title: "Edit meal", subtitle: "Changes update Apple Health when that switch is on.")
                ViaAITag(origin: meal.origin)
                if let note = meal.note, !note.isEmpty {
                    Text(note)
                        .font(.abblFootnote)
                        .foregroundStyle(Color.abblSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Button { if model.hasMealDraft { model.toast("Finish your current meal in Log first.") } else { showDayPicker = true } } label: {
                    HStack {
                        Text("Date").font(.abblCallout)
                        Spacer()
                        Text(day == localDayString() ? "Today" : dayStamp(day))
                            .font(.abblCallout)
                            .foregroundStyle(day == localDayString() ? Color.abblSecondary : Color.abblWarning)
                    }
                    .frame(minHeight: 44)
                }
                .buttonStyle(.plain)
                MealChips(slot: $slot)
                ABCard {
                    ABCaption(text: "This meal")
                    let total = NutrientTotal.summing(items.map(\.nutrients))
                    MacroDetailLine(nutrients: total.nutrients, fiberUnknown: total.fiberUnknown)
                }
                List {
                    ForEach(items) { item in
                        foodRow(item)
                    }
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
                .scrollDisabled(true)
                .padding(.horizontal, -18)
                .frame(height: CGFloat(max(items.count, 1)) * 96)
                .environment(\.defaultMinListRowHeight, 44)
                if let saveError, !saveError.isEmpty {
                    Text(saveError)
                        .font(.abblFootnote)
                        .foregroundStyle(Color.abblWarning)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityLabel(saveError)
                }
                ABButton(title: "Save changes", primary: true) {
                    if items.isEmpty {
                        confirming = true
                        return
                    }
                    Task { saveError = await model.saveMealEdits(meal, items: items, slot: slot, day: day) }
                }
                ABButton(title: "Delete meal") { confirming = true }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                }
            }
        }
        .onAppear {
            items = meal.items.map { DraftIngredient.from(ingredient: $0) }
            slot = meal.slot
            day = meal.date
        }
        .sheet(isPresented: $showDayPicker) {
            DayPickerSheet(day: day) { day = $0 }
        }
        .sheet(item: $editing) { current in
            ItemEditSheet(item: current, onRemove: {
                if let draft = items.first(where: { $0.id == current.id }) {
                    removeFromDraft(draft)
                }
            }) { updated in
                if let index = items.firstIndex(where: { $0.id == current.id }) {
                    items[index].applyComposer(updated)
                }
            }
            .environmentObject(model)
        }
        .confirmationDialog("Delete this meal?", isPresented: $confirming, titleVisibility: .visible) {
            Button("Delete", role: .destructive) { Task { await model.deleteMeal(meal) } }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("The log is removed. If it was written to Apple Health, that entry is removed too.")
        }
    }

    private func foodRow(_ item: DraftIngredient) -> some View {
        let revealed = revealSwipe && item.id == items.first?.id
        return Button { editing = item.asComposerItem() } label: {
            ZStack(alignment: .trailing) {
                if revealed {
                    Text("Remove")
                        .font(.abblCallout.weight(.medium))
                        .foregroundStyle(.white)
                        .frame(width: 88)
                        .frame(maxHeight: .infinity)
                        .background(Color.red)
                }
                mealItemRow(item)
                    .padding(.horizontal, 18)
                    .offset(x: revealed ? -88 : 0)
            }
            .clipped()
        }
        .buttonStyle(.plain)
        .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))
        .listRowSeparator(.hidden)
        .listRowBackground(Color.clear)
        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
            Button("Remove", role: .destructive) { removeFromDraft(item) }
        }
        .contextMenu {
            Button("Remove", role: .destructive) { removeFromDraft(item) }
        }
        .accessibilityAction(named: "Remove") { removeFromDraft(item) }
    }

    private func removeFromDraft(_ item: DraftIngredient) {
        switch MealDraftRemoval.outcome(itemCount: items.count) {
        case .confirmDeleteMeal:
            confirming = true
        case .dropFromDraft:
            items.removeAll { $0.id == item.id }
        }
    }

    private func mealItemRow(_ item: DraftIngredient) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline) {
                Text(item.name)
                    .font(.abblCallout)
                    .foregroundStyle(Color.abblText)
                    .fixedSize(horizontal: false, vertical: true)
                if item.edited {
                    Text("Edited")
                        .font(.abblFootnote.weight(.medium))
                        .foregroundStyle(Color.abblWarning)
                }
                Spacer(minLength: 8)
                Text(item.totalsOnly ? "Totals" : (item.unit.map { "\(formatAmount(item.grams / max(item.measure.grams(per: $0), 0.1))) \($0.label)" } ?? "\(formatInt(item.grams)) g"))
                    .font(.abblFootnote)
                    .monospacedDigit()
                    .foregroundStyle(Color.abblSecondary)
                Image(systemName: "chevron.right")
                    .font(.abblFootnote)
                    .foregroundStyle(Color.abblTertiary)
            }
            Text("\(formatInt(item.nutrients.kcal)) kcal")
                .font(.abblTitle3.weight(.light))
                .monospacedDigit()
                .foregroundStyle(Color.abblText)
            if let hint = unusualAmountHint(name: item.name, grams: item.grams, displayUnit: item.unit?.label ?? "g") {
                Text(hint)
                    .font(.abblFootnote)
                    .foregroundStyle(Color.abblTertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        .padding(12)
        .background(Color.abblCard, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}
