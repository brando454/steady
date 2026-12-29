import SwiftUI

struct WhenSheet: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    var onDone: () -> Void
    @State private var showDayPicker = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            SheetHeader(title: "When", onDone: finish)
            Picker("Meal", selection: model.mealSlotBinding) {
                ForEach(MealSlot.allCases) { slot in
                    Text(slot.title).tag(slot)
                }
            }
            .pickerStyle(.segmented)
            .accessibilityLabel("Meal")
            Text(timeHint)
                .font(.abblFootnote)
                .foregroundStyle(Color.abblTertiary)
                .fixedSize(horizontal: false, vertical: true)
            VStack(spacing: 0) {
                dayRow(title: "Today · \(dayStamp(localDayString()))", selected: model.viewingToday) {
                    model.viewDay = localDayString()
                    Task { await model.refreshDay() }
                }
                Divider()
                if let yesterday = Calendar.current.date(byAdding: .day, value: -1, to: Date()) {
                    let key = localDayString(yesterday)
                    dayRow(title: "Yesterday · \(dayStamp(key))", selected: model.viewDay == key) {
                        model.viewDay = key
                        Task { await model.refreshDay() }
                    }
                    Divider()
                }
                Button { showDayPicker = true } label: {
                    Text("Another day…")
                        .font(.abblCallout)
                        .foregroundStyle(Color.abblAccent)
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                        .padding(.horizontal, 14)
                }
                .buttonStyle(.plain)
            }
            .background(Color.abblCard, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            if !model.viewingToday {
                Text("Logging to \(dayStamp(model.viewDay)). Apple Health uses this date.")
                    .font(.abblFootnote)
                    .foregroundStyle(Color.abblWarning)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(.bottom, 8)
        .sheet(isPresented: $showDayPicker) {
            DayPickerSheet(day: model.viewDay) { model.viewDay = $0; Task { await model.refreshDay() } }
        }
    }

    private var timeHint: String {
        let clock = Date.now.formatted(date: .omitted, time: .shortened)
        return "Picked from the time. It's \(clock), so \(MealSlot.current().title) unless you change it."
    }

    private func finish() {
        onDone()
        dismiss()
    }

    private func dayRow(title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                Text(title)
                    .font(.abblCallout)
                    .foregroundStyle(Color.abblText)
                Spacer()
                if selected {
                    Image(systemName: "checkmark")
                        .foregroundStyle(Color.abblAccent)
                        .accessibilityHidden(true)
                }
            }
            .padding(.horizontal, 14)
            .frame(minHeight: 44)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? AccessibilityTraits.isSelected : AccessibilityTraits())
    }
}

struct AddFoodSheet: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    var onDone: () -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass")
                        .foregroundStyle(Color.abblSecondary)
                    TextField("Search foods and recipes", text: $model.foodQuery)
                        .font(.abblBody)
                        .submitLabel(.search)
                }
                .padding(.horizontal, 12)
                .frame(minHeight: 44)
                .background(Color.abblTrack, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .onChange(of: model.foodQuery) { _, _ in Task { await model.updateSearch() } }
                if model.foodQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    ABCaption(text: "Recent")
                    recentBlock
                    ABCaption(text: "Recipes")
                    if model.recipes.isEmpty {
                        Text("No recipes yet.")
                            .font(.abblSubheadline)
                            .foregroundStyle(Color.abblSecondary)
                    }
                    ForEach(model.recipes) { recipe in
                        recipeRow(recipe)
                    }
                } else if model.foodResults.isEmpty {
                    Text(model.foodError ?? "No match yet.")
                        .font(.abblFootnote)
                        .foregroundStyle(Color.abblSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    ABCaption(text: "Results")
                    ForEach(model.foodResults) { hit in
                        searchRow(hit)
                    }
                }
            }
            .frame(maxWidth: 600, alignment: .leading)
            .padding(.horizontal, 18)
            .padding(.vertical, 12)
        }
        .scrollDismissesKeyboard(.interactively)
        .safeAreaInset(edge: .top, spacing: 0) {
            SheetHeader(title: "Add food", onDone: finish)
                .frame(maxWidth: 600)
                .padding(.horizontal, 18)
                .padding(.top, 12)
                .background(Color.abblBackground)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            ThisMealStrip()
                .frame(maxWidth: 600)
                .padding(.horizontal, 18)
                .padding(.vertical, 8)
                .background(Color.abblBackground)
        }
        .background(Color.abblBackground)
    }

    private var recentBlock: some View {
        VStack(spacing: 0) {
            if model.quickAdds.isEmpty {
                Text("Nothing recent yet.")
                    .font(.abblFootnote)
                    .foregroundStyle(Color.abblSecondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(14)
            }
            ForEach(model.quickAdds(for: model.mealSlot)) { item in
                addRow(
                    title: item.name,
                    detail: "\(formatInt(item.kcal)) kcal\(item.key.hasPrefix("recipe:") ? " · recipe" : "")",
                    added: model.composerItems.contains { $0.exact && $0.name.caseInsensitiveCompare(item.name) == .orderedSame }
                ) {
                    model.addRecent(item)
                }
                Divider()
            }
        }
        .background(Color.abblCard, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private func recipeRow(_ recipe: Recipe) -> some View {
        let added = model.composerItems.contains { $0.exact && $0.name.localizedCaseInsensitiveContains(recipe.name) }
        return addRow(
            title: recipe.name,
            detail: "1 serving · \(formatInt(recipe.perServing.kcal)) kcal",
            added: added
        ) {
            guard !added else { return }
            model.addPortionToComposer(recipe: recipe, fraction: 1 / max(recipe.servings, 1), unit: "serving")
        }
    }

    private func searchRow(_ hit: FoodHit) -> some View {
        let added = model.composerItems.contains { $0.exact && $0.name.caseInsensitiveCompare(hit.displayName) == .orderedSame }
        let kcal = hit.defaultLog.map { formatInt($0.nutrients.kcal) + " kcal" } ?? "No nutrition"
        return VStack(alignment: .leading, spacing: 2) {
            addRow(title: hit.displayName, detail: "\(hit.sourceLabel) · \(kcal)", added: added) {
                guard !added else { return }
                model.addSearchHit(hit)
            }
            if hit.defaultLog?.nutrients.fiberG == nil {
                Text("Fiber: not listed")
                    .font(.abblFootnote)
                    .foregroundStyle(Color.abblWarning)
                    .padding(.horizontal, 6)
                    .padding(.bottom, 6)
            }
            Divider()
        }
    }

    private func addRow(title: String, detail: String, added: Bool, action: @escaping () -> Void) -> some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.abblCallout)
                    .foregroundStyle(Color.abblText)
                    .fixedSize(horizontal: false, vertical: true)
                Text(detail)
                    .font(.abblFootnote)
                    .monospacedDigit()
                    .foregroundStyle(Color.abblSecondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Button(action: action) {
                Image(systemName: added ? "checkmark" : "plus")
                    .font(.body.weight(.medium))
                    .frame(width: 44, height: 44)
                    .background(added ? Color.abblAccentSoft : Color.abblTrack, in: Circle())
                    .foregroundStyle(added ? Color.abblDeep : Color.abblText)
            }
            .buttonStyle(.plain)
            .layoutPriority(1)
            .disabled(added)
            .accessibilityLabel(added ? "\(title) added" : "Add \(title)")
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 4)
    }

    private func finish() {
        onDone()
        dismiss()
    }
}

struct SheetHeader: View {
    var title: String
    var onDone: () -> Void

    var body: some View {
        ZStack {
            Text(title)
                .font(.abblBody.weight(.medium))
                .foregroundStyle(Color.abblText)
            HStack {
                Spacer()
                Button("Done", action: onDone)
                    .font(.abblCallout.weight(.medium))
                    .foregroundStyle(Color.abblAccent)
                    .frame(minWidth: 44, minHeight: 44)
            }
        }
        .frame(minHeight: 44)
    }
}

struct ThisMealStrip: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        let parts = summary
        HStack(spacing: 8) {
            Text("This meal")
                .foregroundStyle(Color.abblSecondary)
            Text(parts.isEmpty ? "Nothing yet" : parts.joined(separator: " · "))
                .foregroundStyle(Color.abblText)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .font(.abblFootnote)
        .padding(.horizontal, 12)
        .frame(minHeight: 44)
        .background(Color.abblTrack, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .fixedSize(horizontal: false, vertical: true)
    }

    private var summary: [String] {
        var parts: [String] = []
        if !model.photos.isEmpty {
            parts.append(model.photos.count == 1 ? "1 photo" : "\(model.photos.count) photos")
        }
        if !model.composerQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            parts.append("note")
        }
        let exact = model.composerItems.filter(\.exact).count
        if exact > 0 {
            parts.append(exact == 1 ? "1 exact item" : "\(exact) exact items")
        }
        return parts
    }
}
