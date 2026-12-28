import SwiftUI

/// Lives in Today so the usual duplicate warning, save errors and Undo remain available.
struct DayCatchUpView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        if let date = model.catchUpDate {
            TrackedScroll(tab: .today) {
                let stamp = dayStamp(date)
                let label = shortDayLabel(date)
                ABHeader(title: "Finish logging", subtitle: label == stamp ? stamp : "\(label) · \(stamp)", onBack: {
                    model.closeCatchUp()
                })
                if model.catchUpLoading {
                    ProgressView("Loading meals…")
                } else if date.isEmpty || model.dayFailed || model.day.date != date || model.viewDay != date {
                    ABCard {
                        Text("Couldn’t load this day’s log.")
                        ABButton(title: "Try again") {
                            Task { await model.openCatchUp(date: date) }
                        }
                        .disabled(model.busyCount > 0 || model.savingLoggingStatus)
                    }
                } else {
                    CatchUpLog(day: model.day)
                        .disabled(model.savingLoggingStatus || model.busyCount > 0)
                }
            }
            .id(date)
        }
    }
}

private struct CatchUpLog: View {
    @EnvironmentObject private var model: AppModel
    let day: DayLog
    @State private var slot: MealSlot
    @State private var showPrevious = false
    @State private var previous: [Meal]?
    @State private var loadingPrevious = true

    init(day: DayLog) {
        self.day = day
        _slot = State(initialValue: day.date == localDayString() ? MealSlot.current() : .dinner)
    }

    var body: some View {
        summary
        ABCard {
            ABCaption(text: "Meals")
            ForEach(MealSlot.allCases) { choice in
                mealRow(choice)
            }
            ABButton(title: "Add food to \(slot.title.lowercased())") {
                model.addCatchUpFood(slot)
            }
            previousDay
        }
        quickPicks(for: slot)
        if day.date == localDayString() {
            ProteinGapView(slot: slot, showsSummary: false)
        }
        ABCard {
            Text("Did you log everything?")
                .font(.abblCallout.weight(.medium))
            ABButton(title: "Mark day complete", primary: true) {
                finish(.complete)
            }
            ABButton(title: "Mark as partial") {
                finish(.partial)
            }
        }
    }

    private func finish(_ status: LoggingStatus) {
        Task {
            guard model.catchUpDate == day.date, model.viewDay == day.date else { return }
            await model.finishCatchUp(status)
        }
    }

    private var summary: some View {
        ABCard {
            ABCaption(text: (day.loggingStatus ?? .unmarked).title)
            if let goal = day.targets, goal.kcal > 0, goal.proteinG > 0 {
                let kcal = max(0, goal.kcal - day.totals.kcal)
                let protein = max(0, goal.proteinG - day.totals.proteinG)
                MacroMeter(label: "Calories", value: day.totals.kcal, goal: goal.kcal, unit: "kcal")
                MacroMeter(label: "Protein", value: day.totals.proteinG, goal: goal.proteinG, unit: "g")
                Text("\(formatInt(kcal)) kcal left · \(formatAmount(protein)) g protein left")
                    .font(.abblCallout.weight(.medium))
                    .foregroundStyle(Color.abblDeep)
            } else {
                Text(nutritionSummary(day.totals))
                Text("Targets unavailable for this day.")
                    .font(.abblFootnote)
                    .foregroundStyle(Color.abblSecondary)
            }
        }
    }

    private func mealRow(_ choice: MealSlot) -> some View {
        let meals = day.meals.filter { $0.slot == choice }
        let selected = choice == slot
        return Button {
            slot = choice
        } label: {
            HStack(spacing: 12) {
                Image(systemName: selected ? "largecircle.fill.circle" : "circle")
                    .foregroundStyle(selected ? Color.abblDeep : Color.abblTertiary)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text(choice.title).font(.abblCallout.weight(.medium))
                    if !meals.isEmpty {
                        let protein = meals.reduce(0.0) { $0 + $1.totals.proteinG }
                        Text("\(formatAmount(protein)) g protein").font(.abblFootnote).foregroundStyle(Color.abblDeep)
                    }
                    Text(meals.isEmpty ? "Nothing logged" : meals.map(\.title).joined(separator: " · "))
                        .font(.abblFootnote)
                        .foregroundStyle(Color.abblSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityHint("Selects the meal for adding or copying food.")
    }

    @ViewBuilder
    private func quickPicks(for slot: MealSlot) -> some View {
        let picks = model.quickAdds(for: slot)
        if !picks.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                ABCaption(text: "Quick add to \(slot.title.lowercased())")
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) {
                        ForEach(picks) { item in
                            foodButton(item.name, detail: item.detail) {
                                Task {
                                    guard model.catchUpDate == day.date, model.viewDay == day.date else { return }
                                    await model.quickAdd(item, slot: slot)
                                }
                            }
                            .frame(width: 220)
                            .padding(12)
                            .background(Color.abblCard, in: RoundedRectangle(cornerRadius: 14))
                            .accessibilityHint("Adds to \(slot.title.lowercased()).")
                        }
                    }
                }
                .id(slot)
            }
        }
    }

    private var previousDay: some View {
        let source = day.date == localDayString() ? "yesterday" : "the previous day"
        return DisclosureGroup("Copy \(slot.title.lowercased()) from \(source)", isExpanded: $showPrevious) {
            if loadingPrevious {
                ProgressView("Loading meals…")
            } else if let previous {
                let matches = previous.filter { $0.slot == slot && !$0.items.isEmpty }
                if matches.isEmpty {
                    Text("No \(slot.title.lowercased()) logged \(source).")
                        .font(.abblFootnote)
                        .foregroundStyle(Color.abblSecondary)
                }
                ForEach(matches) { meal in
                    foodButton(meal.title, detail: nutritionSummary(meal.totals)) {
                        Task { await model.copyPreviousMeal(meal, to: day.date) }
                    }
                    .accessibilityHint("Copies to \(slot.title.lowercased()).")
                }
            } else {
                Button("Retry loading meals") { Task { await loadPrevious() } }
                    .frame(minHeight: 44)
            }
        }
        .font(.abblSubheadline)
        .tint(Color.abblDeep)
        .task(id: showPrevious) {
            if showPrevious && previous == nil { await loadPrevious() }
        }
    }

    private func loadPrevious() async {
        loadingPrevious = true
        let meals = await model.previousMeals(for: day.date)
        guard !Task.isCancelled else { return }
        previous = meals
        loadingPrevious = false
    }

    private func foodButton(_ title: String, detail: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text(title).font(.abblSubheadline.weight(.medium))
                    Text(detail).font(.abblFootnote).foregroundStyle(Color.abblSecondary)
                }
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                Spacer()
                Image(systemName: "plus.circle").foregroundStyle(Color.abblDeep).accessibilityHidden(true)
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

struct MorningCatchUpCard: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        if let yesterday = model.morningLog {
            ABCard {
                HStack {
                    Text("Yesterday · \(dayStamp(yesterday.date))")
                        .font(.abblCallout.weight(.medium))
                    Spacer()
                    Button { model.dismissMorning() } label: {
                        Image(systemName: "xmark")
                            .foregroundStyle(Color.abblSecondary)
                            .frame(width: 44, height: 44)
                    }
                    .accessibilityLabel("Dismiss yesterday’s reminder")
                }
                Text(yesterday.meals.isEmpty ? "No meals logged" : nutritionSummary(yesterday.totals))
                    .font(.abblSubheadline)
                    .foregroundStyle(Color.abblSecondary)
                Text("Did you log everything yesterday?").font(.abblCallout)
                FlowLayout {
                    ABChip(title: "Complete", small: true) {
                        Task { await model.markYesterday(.complete) }
                    }
                    ABChip(title: "Partial", small: true) {
                        Task { await model.markYesterday(.partial) }
                    }
                    ABChip(title: "Add food", small: true) {
                        Task { await model.openCatchUp(date: yesterday.date) }
                    }
                }
                .disabled(model.savingLoggingStatus || model.busyCount > 0)
            }
        }
    }
}

private func nutritionSummary(_ totals: NutrientTotal) -> String {
    "\(formatInt(totals.kcal)) kcal · \(formatAmount(totals.proteinG)) g protein"
}
