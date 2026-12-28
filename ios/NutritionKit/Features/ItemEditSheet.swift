import SwiftUI

struct ItemEditSheet: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var model: AppModel
    @State private var item: ComposerItem
    var onSave: (ComposerItem) -> Void
    /// Set when this sheet edits a saved meal. The composer removes rows on its own.
    var onRemove: (() -> Void)?

    init(item: ComposerItem, onRemove: (() -> Void)? = nil, onSave: @escaping (ComposerItem) -> Void) {
        _item = State(initialValue: item)
        self.onRemove = onRemove
        self.onSave = onSave
    }
    @State private var editingMacros = false
    @State private var showSwap = false
    @State private var showReestimate = false
    @State private var kcalText = ""
    @State private var carbText = ""
    @State private var fatText = ""
    @State private var proteinText = ""
    @State private var fiberText = ""

    private var units: [PortionUnit] { portionUnits(for: item.name, servingGrams: item.servingGrams, servings: item.servings) }

    var body: some View {
        NavigationStack {
            ScreenColumn {
                HStack {
                    TextField("Name", text: $item.name)
                        .font(.abblTitle3.weight(.light))
                    Spacer(minLength: 8)
                    if item.edited {
                        Text("Edited")
                            .font(.abblFootnote.weight(.medium))
                            .foregroundStyle(Color.abblWarning)
                    }
                }
                if let badge = item.badge {
                    Text(badge).font(.abblFootnote).foregroundStyle(Color.abblDeep)
                }
                if !item.totalsOnly {
                ABCaption(text: "Amount")
                HStack(spacing: 8) {
                    ABStepper(value: $item.amount, unit: "", step: item.step, min: item.minimum, decimal: item.step < 1)
                        .onChange(of: item.amount) { _, newValue in
                            item.setPortion(quantity: newValue, unitLabel: item.unit)
                        }
                }
                FlowLayout(spacing: 6) {
                    ForEach(units) { unit in
                        ABChip(title: unit.label, selected: item.unit == unit.label, small: true) {
                            let gramsNow = item.grams
                            let qty = unit.label == "g" ? gramsNow : max(0.25, (gramsNow / unit.gramsEach * 4).rounded() / 4)
                            item.setPortion(quantity: qty, unitLabel: unit.label)
                        }
                    }
                }
                Text("= \(formatInt(item.grams)) g")
                    .font(.abblFootnote)
                    .monospacedDigit()
                    .foregroundStyle(Color.abblSecondary)
                if let hint = unusualAmountHint(name: item.name, grams: item.grams, displayUnit: item.unit) {
                    Text(hint)
                        .font(.abblFootnote)
                        .foregroundStyle(Color.abblTertiary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                quickPicks
                }
                ABCard {
                    HStack {
                        ABCaption(text: item.totalsOnly ? "Macros" : "For this amount")
                        Spacer()
                        if !item.totalsOnly {
                            Button(editingMacros ? "Done editing" : "Edit macros") { editingMacros.toggle() }
                                .font(.abblFootnote.weight(.medium))
                                .frame(minHeight: 44)
                        }
                    }
                    if editingMacros || item.totalsOnly {
                        macroField("kcal", text: $kcalText) { item.setEatenMacros(parsedEaten(kcal: $0)) }
                        macroField("Carbs g", text: $carbText) { updateMacro(\.carbsG, $0) }
                        macroField("Fat g", text: $fatText) { updateMacro(\.fatG, $0) }
                        macroField("Protein g", text: $proteinText) { updateMacro(\.proteinG, $0) }
                        macroField("Fiber g", text: $fiberText) { value in
                            var eaten = item.nutrients
                            eaten.fiberG = value
                            item.setEatenMacros(eaten)
                        }
                        Text(item.totalsOnly ? "These numbers are the whole item. There is no amount to scale." : "Your numbers stay with this item and scale if you change the amount.")
                            .font(.abblFootnote)
                            .foregroundStyle(Color.abblSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                        if item.edited {
                            Button("Reset to food data") {
                                item.resetToFoodData()
                                fillMacroFields()
                            }
                            .font(.abblFootnote.weight(.medium))
                            .foregroundStyle(Color.abblWarning)
                            .frame(minHeight: 44)
                        }
                    } else {
                        Text("\(formatInt(item.nutrients.kcal)) kcal")
                            .font(.abblTitle.weight(.light))
                            .monospacedDigit()
                        MacroRow(nutrients: item.nutrients)
                    }
                    if !item.totalsOnly {
                        Text(referenceLine)
                            .font(.abblFootnote)
                            .monospacedDigit()
                            .foregroundStyle(Color.abblSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                ABCaption(text: "Wrong food or way off?")
                Button { showSwap = true } label: {
                    sheetRow("Change food", "Search foods or scan a barcode. Keeps your amount.")
                }
                .buttonStyle(.plain)
                Button { showReestimate = true } label: {
                    sheetRow("Re-estimate with AI", "Add a note like “it was 2 tbsp”.")
                }
                .buttonStyle(.plain)
                if onRemove != nil {
                    Button {
                        onRemove?()
                        dismiss()
                    } label: {
                        Text("Remove from meal")
                            .font(.abblCallout.weight(.medium))
                            .foregroundStyle(Color.red)
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .padding(.vertical, 8)
                            .padding(.horizontal, 14)
                            .background(Color.abblTrack, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Remove from meal")
                }
            }
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        onSave(item)
                        dismiss()
                    }
                }
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                }
            }
        }
        .onAppear {
            item.rememberFoodData()
            if item.totalsOnly { return }
            if item.unit == "g" {
                let natural = naturalUnitLabel(for: item.name, units: units, servings: item.servings)
                if natural != "g" {
                    let gramsNow = item.grams
                    let each = units.first { $0.label == natural }?.gramsEach ?? 1
                    item.setPortion(quantity: max(0.25, (gramsNow / each * 4).rounded() / 4), unitLabel: natural)
                }
            }
            fillMacroFields()
        }
        .sheet(isPresented: $showSwap) {
            FoodSwapSheet(item: item) { picked in
                item = picked
                fillMacroFields()
            }
        }
        .sheet(isPresented: $showReestimate) {
            ReestimateSheet(item: item) { picked in
                item = picked
                fillMacroFields()
            }
        }
    }

    private var quickPicks: some View {
        let natural = naturalUnitLabel(for: item.name, units: units, servings: item.servings)
        return FlowLayout(spacing: 6) {
            if natural != "g", natural != "serving" {
                ABChip(title: "1 \(natural)", small: true) { item.setPortion(quantity: 1, unitLabel: natural) }
                ABChip(title: "2 \(natural)", small: true) { item.setPortion(quantity: 2, unitLabel: natural) }
            }
            if item.servingGrams != nil {
                ABChip(title: "1 serving", small: true) { item.setPortion(quantity: 1, unitLabel: "serving") }
            }
        }
    }

    private var referenceLine: String {
        let density = item.edited ? item.per100 : (item.foodPer100 ?? item.per100)
        let serving = item.servingGrams ?? 100
        let perServing = density.scaled(by: serving / 100)
        return "\(densityLine("Per serving", perServing))\n\(densityLine("Per 100 g", density))"
    }

    private func densityLine(_ title: String, _ nutrients: Nutrients) -> String {
        let fiber = nutrients.fiberG.map { "Fi \(formatAmount($0))" } ?? "Fi not listed"
        return "\(title): \(formatInt(nutrients.kcal)) kcal · C \(formatAmount(nutrients.carbsG)) · F \(formatAmount(nutrients.fatG)) · P \(formatAmount(nutrients.proteinG)) · \(fiber)"
    }

    private func sheetRow(_ title: String, _ subtitle: String) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.abblCallout).foregroundStyle(Color.abblText)
                Text(subtitle).font(.abblFootnote).foregroundStyle(Color.abblSecondary).fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
            Image(systemName: "chevron.right").font(.abblFootnote).foregroundStyle(Color.abblTertiary)
        }
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        .padding(12)
        .background(Color.abblCard, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private func macroField(_ title: String, text: Binding<String>, apply: @escaping (Double) -> Void) -> some View {
        HStack {
            Text(title).font(.abblCallout).frame(width: 88, alignment: .leading)
            TextField(title, text: text)
                .keyboardType(.decimalPad)
                .font(.abblCallout)
                .monospacedDigit()
                .onChange(of: text.wrappedValue) { _, value in
                    if let number = Double(value.replacingOccurrences(of: ",", with: ".")) { apply(number) }
                }
        }
    }

    private func fillMacroFields() {
        let eaten = item.nutrients
        kcalText = formatInt(eaten.kcal)
        carbText = formatAmount(eaten.carbsG)
        fatText = formatAmount(eaten.fatG)
        proteinText = formatAmount(eaten.proteinG)
        fiberText = eaten.fiberG.map(formatAmount) ?? ""
    }

    private func parsedEaten(kcal: Double) -> Nutrients {
        var copy = item.nutrients
        copy.kcal = kcal
        return copy
    }

    private func updateMacro(_ key: WritableKeyPath<Nutrients, Double>, _ value: Double) {
        var eaten = item.nutrients
        eaten[keyPath: key] = value
        item.setEatenMacros(eaten)
    }
}

struct FoodSwapSheet: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var model: AppModel
    var item: ComposerItem
    var onPick: (ComposerItem) -> Void
    @State private var query = ""
    @State private var hits: [FoodHit] = []
    @State private var code = ""

    var body: some View {
        NavigationStack {
            ScreenColumn {
                Text("Replacing \(item.name). Your amount stays.")
                    .font(.abblSubheadline)
                    .foregroundStyle(Color.abblSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                TextField("Search foods", text: $query)
                    .font(.abblCallout)
                    .padding(12)
                    .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.abblAccent))
                    .onChange(of: query) { _, _ in Task { await search() } }
                ForEach(hits) { hit in
                    Button {
                        if let next = item.swapped(with: hit) {
                            onPick(next)
                            dismiss()
                        }
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(hit.displayName).font(.abblCallout).foregroundStyle(Color.abblText)
                            Text(hit.sourceLabel).font(.abblFootnote).foregroundStyle(Color.abblSecondary)
                            if let serving = hit.servings.first?.label, !serving.isEmpty {
                                Text(serving).font(.abblFootnote).foregroundStyle(Color.abblTertiary)
                            }
                        }
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    }
                    .buttonStyle(.plain)
                }
                TextField("Barcode number", text: $code)
                    .keyboardType(.numberPad)
                    .font(.abblCallout)
                    .padding(12)
                    .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.abblBorder))
                Button("Look up barcode") {
                    Task {
                        guard let hit = await model.foodForBarcode(code), let next = item.swapped(with: hit) else { return }
                        onPick(next)
                        dismiss()
                    }
                }
                .font(.abblCallout.weight(.medium))
                .frame(minHeight: 44)
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } }
            }
        }
        .onAppear {
            query = item.name
            Task { await search() }
        }
    }

    private func search() async {
        hits = await model.foodHits(matching: query)
    }
}

struct ReestimateSheet: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var model: AppModel
    var item: ComposerItem
    var onApply: (ComposerItem) -> Void
    @State private var note = ""
    @State private var proposal: ComposerItem?
    @State private var working = false

    var body: some View {
        NavigationStack {
            ScreenColumn {
                Text(item.name).font(.abblTitle3.weight(.light))
                Text("Only this item is re-run. The rest of the meal stays as it is.")
                    .font(.abblFootnote)
                    .foregroundStyle(Color.abblSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                FlowLayout(spacing: 6) {
                    ABChip(title: "It was 2 tbsp", small: true) { note = "It was 2 tbsp" }
                    ABChip(title: "Smaller portion", small: true) { note = "Smaller portion" }
                    ABChip(title: "Homemade", small: true) { note = "Homemade" }
                }
                TextField("What should it know?", text: $note, axis: .vertical)
                    .lineLimit(2...4)
                    .font(.abblCallout)
                    .padding(12)
                    .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.abblBorder))
                if working {
                    ProgressView("Re-estimating")
                }
                if let proposal {
                    HStack(alignment: .top) {
                        compare("Now", item)
                        compare("New estimate", proposal)
                    }
                    ABButton(title: "Use new estimate", primary: true) {
                        onApply(proposal)
                        dismiss()
                    }
                    ABButton(title: "Keep current") { dismiss() }
                } else {
                    ABButton(title: "Re-estimate this item", primary: true) {
                        Task { await run() }
                    }
                    .disabled(note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || working)
                }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } }
            }
        }
    }

    private func compare(_ title: String, _ row: ComposerItem) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.abblFootnote).foregroundStyle(Color.abblTertiary)
            Text("\(formatAmount(row.amount)) \(row.unit)").font(.abblFootnote).monospacedDigit()
            Text("\(formatInt(row.nutrients.kcal)) kcal").font(.abblTitle3.weight(.light)).monospacedDigit()
            Text("F \(formatAmount(row.nutrients.fatG))").font(.abblFootnote).foregroundStyle(Color.abblSecondary).monospacedDigit()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(Color.abblCard, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private func run() async {
        working = true
        defer { working = false }
        proposal = await model.reestimate(item, correction: note)
    }
}
