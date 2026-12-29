import PhotosUI
import SwiftUI

struct RecipesView: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @EnvironmentObject private var model: AppModel
    @State private var sharing: Recipe?

    var body: some View {
        TrackedScroll(tab: .recipes) {
            HStack(alignment: .bottom) {
                Text("Recipes")
                    .font(.abblTitle.weight(.light))
                Spacer()
                ABChip(title: "+ New", selected: true, small: true) { model.beginNewRecipe() }
            }
            ForEach(model.recipes) { recipe in
                recipeCard(recipe)
            }
            if model.recipes.isEmpty {
                ABCard {
                    Text("No recipes yet")
                        .font(.abblBody.weight(.light))
                    Text("Build one from ingredients, or save a meal after you review it.")
                        .font(.abblSubheadline)
                        .foregroundStyle(Color.abblSecondary)
                    ABButton(title: "New recipe", primary: true) { model.beginNewRecipe() }
                }
            }
            if let sharing {
                SharePanel(recipe: sharing) { self.sharing = nil }
            }
        }
        .task { await model.refreshRecipes() }
    }

    private func servingKcal(_ recipe: Recipe) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(formatInt(recipe.perServing.kcal))
                .font(.abblTitle.weight(.light))
                .monospacedDigit()
                .foregroundStyle(Color.abblText)
                .lineLimit(1)
                .fixedSize()
            Text("kcal")
                .font(.abblFootnote)
                .foregroundStyle(Color.abblSecondary)
        }
        .frame(minWidth: 64, alignment: .leading)
    }

    private func recipeCard(_ recipe: Recipe) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Button { model.beginBuilder(recipe: recipe) } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(recipe.name).font(.abblCallout).foregroundStyle(Color.abblText)
                        Text(recipeCardSubtitle(servings: recipe.servings, totalKcal: recipe.totals.kcal))
                            .font(.abblFootnote)
                            .monospacedDigit()
                            .foregroundStyle(Color.abblSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .buttonStyle(.plain)
                Spacer()
                if model.freshIDs.contains(recipe.id) {
                    Text("New")
                        .font(.abblFootnote)
                        .foregroundStyle(Color.abblDeep)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 2)
                        .background(Color.abblAccentSoft, in: Capsule())
                }
            }
            if dynamicTypeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 8) {
                    servingKcal(recipe)
                    MacroRow(nutrients: recipe.perServing.nutrients)
                }
            } else {
                HStack(alignment: .center, spacing: 12) {
                    servingKcal(recipe)
                    MacroRow(nutrients: recipe.perServing.nutrients)
                }
            }
            FlowLayout(spacing: 6) {
                ABChip(title: "Log by portion", selected: recipe.id == "pan", small: true) { model.beginPortion(recipe: recipe) }
                ABChip(title: "Share with family", small: true) { sharing = recipe }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.abblCard, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

}

/// List-card line under the recipe name. The big kcal and fiber numbers sit below this.
func recipeCardSubtitle(servings: Double, totalKcal: Double) -> String {
    let count = Int(servings.rounded())
    let word = count == 1 ? "serving" : "servings"
    return "\(formatInt(Double(count))) \(word) · \(formatInt(totalKcal)) kcal total"
}

struct BuilderView: View {
    @EnvironmentObject private var model: AppModel
    @State private var share = false
    @State private var addQuery = ""
    @State private var recipePicker: [PhotosPickerItem] = []

    private var ingredientSignature: String {
        model.builder.items.map { "\($0.name)|\($0.grams)" }.joined(separator: ";")
    }

    private var titleBinding: Binding<String> {
        Binding(
            get: { model.builder.name },
            set: { newValue in
                model.builder.name = newValue
                let suggested = suggestedRecipeTitle(namesAndGrams: model.builder.items.map { ($0.name, $0.grams) })
                model.builder.nameEdited = newValue.trimmingCharacters(in: .whitespacesAndNewlines) != suggested
            }
        )
    }

    private var bowlGrams: Double? {
        guard let yield = model.builder.yieldGrams, model.builder.servings > 0 else { return nil }
        return yield / model.builder.servings
    }

    var body: some View {
        ScreenColumn {
            ABHeader(title: "Recipe builder", subtitle: "Combine ingredients, set the yield, define servings.")
            TextField("Recipe name", text: titleBinding)
                .font(.abblCallout)
                .padding(12)
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.abblBorder))
            if let pageServings = model.recipePageServings {
                Text("\(formatInt(pageServings)) servings, read from the recipe page.")
                    .font(.abblSubheadline)
                    .foregroundStyle(Color.abblSecondary)
            }
            ABCaption(text: "Ingredients")
            HStack(spacing: 16) {
                PhotosPicker(selection: $recipePicker, maxSelectionCount: 1, matching: .images) {
                    Text(model.recipeImporting ? "Reading…" : "Recipe photo")
                        .font(.abblFootnote.weight(.medium))
                        .foregroundStyle(Color.abblAccent)
                }
                .buttonStyle(.plain)
                .disabled(model.recipeImporting)
                Spacer()
            }
            if let recipeImportError = model.recipeImportError {
                Text(recipeImportError)
                    .font(.abblFootnote)
                    .foregroundStyle(Color.abblWarning)
            }
            ForEach($model.builder.items) { $item in
                IngredientEditor(
                    item: $item,
                    preferred: model.preferredUnit,
                    stepOverride: (item.unit ?? .grams) == .grams ? (item.grams <= 60 ? 5 : 25) : nil,
                    onRemove: { model.builder.items.removeAll { $0.id == item.id } }
                )
            }
            if model.demoMode {
                FlowLayout(spacing: 6) {
                    ForEach(SampleData.addOnIngredients().filter { add in
                        !model.builder.items.contains { $0.name == add.name }
                    }, id: \.name) { add in
                        ABChip(title: "+ \(add.name) \(formatInt(add.grams)) g", small: true) {
                            model.builder.items.append(add)
                        }
                    }
                }
            } else {
                HStack(spacing: 8) {
                    TextField("Search an ingredient", text: $addQuery)
                        .font(.abblSubheadline)
                        .padding(10)
                        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.abblBorder))
                    Button("Add") { Task { await addIngredient() } }
                        .font(.abblSubheadline.weight(.medium))
                        .foregroundStyle(Color.abblOnAccent)
                        .padding(.horizontal, 12)
                        .frame(minWidth: 44, minHeight: 44)
                        .background(Color.abblAccent, in: RoundedRectangle(cornerRadius: 10))
                }
            }
            ABCard {
                ABCaption(text: "Yield and servings")
                HStack {
                    Text("Cooked weight").font(.abblCallout)
                    Spacer()
                    if model.builder.yieldGrams == nil {
                        ABChip(title: "Add cooked weight", small: true) { model.builder.yieldGrams = 800 }
                    } else {
                        ABStepper(
                            value: Binding(get: { model.builder.yieldGrams ?? 0 }, set: { model.builder.yieldGrams = $0 }),
                            unit: "g",
                            step: 50,
                            min: 200
                        )
                    }
                }
                HStack {
                    Text("Bowls").font(.abblCallout)
                    Spacer()
                    ABStepper(value: $model.builder.servings, step: 1, min: 1, max: 40)
                }
                Text("Weigh the pan once it is cooked: water changes the weight, not the macros.")
                    .font(.abblFootnote)
                    .foregroundStyle(Color.abblSecondary)
            }
            ABCard {
                ABCaption(text: "Serving definitions")
                if let bowlGrams {
                    definition("1 bowl", "\(formatInt(bowlGrams)) g · 1/\(formatInt(model.builder.servings)) of the pan")
                    if let yield = model.builder.yieldGrams {
                        definition("1/3 pan", "\(formatInt(yield / 3)) g")
                        definition("Per 100 g", "\(formatInt((model.builder.totals.kcal / yield) * 100)) kcal")
                    }
                } else {
                    definition("1 bowl", "1/\(formatInt(model.builder.servings)) of the pan")
                    Text("Add a cooked weight to define grams, ounces, and cups.")
                        .font(.abblFootnote)
                        .foregroundStyle(Color.abblTertiary)
                }
            }
            ABCard {
                ABCaption(text: "Per bowl")
                Text("\(formatInt(model.builder.perServing.kcal)) kcal")
                    .font(.abblLargeTitle.weight(.light))
                    .monospacedDigit()
                MacroRow(nutrients: model.builder.perServing.nutrients)
                Text("Whole pan: \(formatInt(model.builder.totals.kcal)) kcal, \(formatInt(model.builder.totals.proteinG)) g protein, \(model.builder.totals.fiberG.map { "\(formatGrams($0)) g fiber" } ?? "fiber not listed").")
                    .font(.abblFootnote)
                    .foregroundStyle(Color.abblSecondary)
            }
            ABButton(title: "Save recipe", primary: true) { Task { await model.saveBuilder() } }
            ABButton(title: "Log a portion") {
                Task {
                    await model.saveBuilder(openPortion: true)
                }
            }
            if !share {
                ABButton(title: "Share with family") { share = true }
            } else if let id = model.editingRecipeID, let recipe = model.recipes.first(where: { $0.id == id }) ?? savedPlaceholder(id) {
                SharePanel(recipe: recipe) { share = false }
            } else {
                Text("Save the recipe first, then you can send a copy.")
                    .font(.abblFootnote)
                    .foregroundStyle(Color.abblSecondary)
            }
            if model.editingRecipeID != nil {
                ABButton(title: "Delete recipe") { Task { await model.deleteEditingRecipe() } }
            }
        }
        .onChange(of: ingredientSignature) { _, _ in model.syncBuilderTitle() }
        .onChange(of: recipePicker) { _, items in
            Task {
                if let data = try? await items.first?.loadTransferable(type: Data.self), let image = UIImage(data: data) {
                    await model.importRecipePhoto(image)
                }
                recipePicker = []
            }
        }
        .task {
            if model.user?.admin == true || model.demoMode { await model.loadFamily() }
        }
    }

    private func definition(_ title: String, _ value: String) -> some View {
        HStack {
            Text(title).font(.abblCallout)
            Spacer()
            Text(value).font(.abblCallout).monospacedDigit().foregroundStyle(Color.abblSecondary)
        }
    }

    private func savedPlaceholder(_ id: String) -> Recipe? { model.recipes.first { $0.id == id } }

    private func addIngredient() async {
        let query = addQuery.trimmingCharacters(in: .whitespaces)
        guard query.count >= 2 else { return }
        do {
            let hits = try await model.searchFoodsDirect(query)
            if let hit = hits.first, let logged = hit.defaultLog {
                model.builder.items.append(DraftIngredient.from(ingredient: Ingredient(name: hit.displayName, grams: logged.grams, nutrients: logged.nutrients, source: hit.source)))
                addQuery = ""
            }
        } catch {
            model.toast(friendly(error))
        }
    }
}

struct PortionView: View {
    @EnvironmentObject private var model: AppModel
    @State private var unit = "g"

    private var recipe: Recipe? { model.portionRecipe }
    private var canWeigh: Bool { PortionWeight.allowsWeight(yieldGrams: recipe?.yieldGrams) }

    var body: some View {
        ScreenColumn {
            if let recipe {
                content(recipe)
            } else {
                ABHeader(title: "Log a portion", subtitle: "That recipe is gone.")
            }
        }
        .onAppear {
            if model.preferredUnit == .ounces { unit = "oz" }
            else if model.preferredUnit == .cups { unit = "cup" }
            else { unit = "g" }
            if !canWeigh { unit = "bowl" }
        }
    }

    @ViewBuilder private func content(_ recipe: Recipe) -> some View {
        let fraction = model.portionFraction
        let portion = recipe.totals.scaled(by: fraction)
        let grams = (recipe.yieldGrams ?? 0) * fraction
        let bowls = fraction * recipe.servings
        let after = model.visibleTotals.kcal + portion.kcal
        let left = model.targets.kcal - after
        let fiberNow = (model.visibleTotals.fiberG ?? 0) + (portion.fiberG ?? 0)
        let fiberLeft = (model.targets.fiberG ?? 0) - fiberNow
        ABHeader(title: "Log a portion", subtitle: recipe.name)
        FlowLayout(spacing: 6) {
            chip("1 bowl", 1 / max(recipe.servings, 1))
            chip("1/3 pan", 1.0 / 3.0)
            chip("1/2 pan", 0.5)
            chip("Whole pan", 1)
        }
        ABCard {
            HStack {
                Text("\(formatBowl(bowls)) bowls").font(.abblSubheadline).monospacedDigit().foregroundStyle(Color.abblSecondary)
                Spacer()
                Text("\(Int((fraction * 100).rounded()))% of the pan").font(.abblSubheadline).monospacedDigit().foregroundStyle(Color.abblSecondary)
            }
            Slider(value: Binding(get: { fraction }, set: { model.portionFraction = min(1, max(0.05, $0)) }), in: 0.05...1)
            HStack {
                Text("Or enter an amount").font(.abblCallout)
                Spacer()
                if canWeigh || unit == "bowl" {
                    ABStepper(
                        value: Binding(
                            get: { amount(yield: recipe.yieldGrams, servings: recipe.servings) },
                            set: { setAmount($0, yield: recipe.yieldGrams, servings: recipe.servings) }
                        ),
                        unit: unit == "bowl" ? "bowls" : unit,
                        step: unit == "g" ? 25 : unit == "oz" ? 1 : 0.25,
                        min: 0.05
                    )
                }
            }
            FlowLayout(spacing: 6) {
                weightChip("g", "grams", enabled: canWeigh)
                weightChip("oz", "ounces", enabled: canWeigh)
                weightChip("cup", "cups", enabled: canWeigh)
                weightChip("bowl", "bowls", enabled: true)
            }
            Text(canWeigh
                 ? "For this recipe, 1 cup is about 220 g."
                 : "Grams, ounces, and cups need a cooked weight. Bowls still work.")
                .font(.abblFootnote)
                .foregroundStyle(Color.abblTertiary)
        }
        ABCard {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(formatInt(portion.kcal)).font(.abblLargeTitle.weight(.light)).monospacedDigit()
                Text("kcal").font(.abblCallout).foregroundStyle(Color.abblSecondary)
            }
            MacroRow(nutrients: portion.nutrients)
        }
        Text(afterLine(left: left, fiberLeft: fiberLeft, unknown: portion.fiberUnknown || model.visibleTotals.fiberUnknown))
            .font(.abblFootnote)
            .foregroundStyle(Color.abblSecondary)
        MealChips(slot: model.mealSlotBinding)
        ABButton(title: model.returnToComposer ? "Add to meal" : "Log to \(model.mealSlot.title)", primary: true) {
            if model.returnToComposer {
                model.addPortionToComposer(recipe: recipe, fraction: fraction, unit: unit)
            } else {
                Task {
                    if unit == "bowl" || !canWeigh {
                        await model.logRecipe(id: recipe.id, servings: fraction * recipe.servings, grams: nil)
                    } else if let yield = recipe.yieldGrams {
                        await model.logRecipe(id: recipe.id, servings: nil, grams: fraction * yield)
                    }
                }
            }
        }
    }

    private func chip(_ title: String, _ fraction: Double) -> some View {
        ABChip(title: title, selected: abs(model.portionFraction - fraction) < 0.004) {
            model.portionFraction = fraction
        }
    }

    private func weightChip(_ id: String, _ title: String, enabled: Bool) -> some View {
        ABChip(title: title, selected: unit == id, small: true) {
            guard enabled else { return }
            unit = id
        }
        .opacity(enabled ? 1 : 0.4)
        .accessibilityHint(enabled ? "" : "Needs a cooked weight")
    }

    private func amount(yield: Double?, servings: Double) -> Double {
        let fraction = model.portionFraction
        switch unit {
        case "oz": return ((yield ?? 0) * fraction) / 28.35
        case "cup": return ((yield ?? 0) * fraction) / 220
        case "bowl": return fraction * servings
        default: return (yield ?? 0) * fraction
        }
    }

    private func setAmount(_ value: Double, yield: Double?, servings: Double) {
        guard let yield, yield > 0 else {
            if servings > 0 { model.portionFraction = min(1, max(0.02, value / servings)) }
            return
        }
        let grams: Double
        switch unit {
        case "oz": grams = value * 28.35
        case "cup": grams = value * 220
        case "bowl": grams = servings > 0 ? (value / servings) * yield : 0
        default: grams = value
        }
        model.portionFraction = min(1, max(0.02, grams / yield))
    }

    private func formatBowl(_ value: Double) -> String {
        String(format: "%g", (value * 100).rounded() / 100)
    }

    private func afterLine(left: Double, fiberLeft: Double, unknown: Bool) -> String {
        let kcal = "After this: \(formatInt(abs(left))) kcal \(left >= 0 ? "left" : "over")"
        let fiber = fiberLeft > 0 ? "\(formatGrams(fiberLeft)) g of fiber to go" : "fiber goal reached"
        return unknown ? "\(kcal), \(fiber). Fiber may be low." : "\(kcal), \(fiber)."
    }
}

struct SharePanel: View {
    @EnvironmentObject private var model: AppModel
    var recipe: Recipe
    var onDone: () -> Void
    @State private var recipient = ""
    @State private var kind = "recipe"

    private var people: [FamilyUser] {
        model.familyUsers.filter { !$0.disabled && $0.id != model.user?.id }
    }

    var body: some View {
        ABCard {
            ABCaption(text: "Send a copy to")
            FlowLayout(spacing: 6) {
                ForEach(people) { person in
                    ABChip(
                        title: person.admin ? "\(person.name) (admin)" : person.name,
                        selected: recipient == person.id,
                        small: true
                    ) {
                        recipient = person.id
                        kind = "recipe"
                    }
                }
                if model.user?.admin == true {
                    ABChip(title: "Steady", selected: recipient == "steady", small: true) {
                        recipient = "steady"
                        kind = "meal"
                    }
                }
            }
            if people.isEmpty && model.user?.admin != true {
                Text("The family list is on the admin account. Ask an admin to send the copy, or share once a family directory is available to everyone.")
                    .font(.abblFootnote)
                    .foregroundStyle(Color.abblSecondary)
            }
            ABCaption(text: "As")
            FlowLayout(spacing: 6) {
                ABChip(title: "Recipe (with ingredients)", selected: kind == "recipe", small: true) {
                    if recipient != "steady" { kind = "recipe" }
                }
                .opacity(recipient == "steady" ? 0.4 : 1)
                ABChip(title: "Saved meal (per serving)", selected: kind == "meal", small: true) {
                    if model.user?.admin == true {
                        recipient = "steady"
                        kind = "meal"
                    }
                }
                .opacity(model.user?.admin == true ? 1 : 0.4)
            }
            Text(recipient == "steady"
                 ? "Steady gets one serving as a saved meal. Steady has no fiber column, so fiber stays in abbl. It's a copy."
                 : "It's a copy. Accounts stay separate: the recipient gets their own version and can change it without touching yours.")
                .font(.abblFootnote)
                .foregroundStyle(Color.abblSecondary)
            ABButton(title: model.demoMode ? "Send copy (demo)" : "Send copy", primary: true) { Task { await send() } }
            ABButton(title: "Cancel", action: onDone)
        }
        .task {
            if model.familyUsers.isEmpty { await model.loadFamily() }
            if recipient.isEmpty { recipient = people.first?.id ?? (model.user?.admin == true ? "steady" : "") }
        }
    }

    private func send() async {
        guard !recipient.isEmpty else {
            model.toast("Pick someone")
            return
        }
        if recipient == "steady" {
            guard model.user?.admin == true else {
                model.toast("Only the admin can share to Steady")
                return
            }
            await model.share(recipeID: recipe.id, share: .steady)
        } else {
            await model.share(recipeID: recipe.id, share: .user(recipient))
        }
        onDone()
    }
}
