import SwiftUI

struct QuickAddPortionView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    private let item: QuickAddItem
    @State private var name: String
    @State private var slot: MealSlot
    @State private var servings = "1"

    init(item: QuickAddItem, slot: MealSlot) {
        self.item = item
        _name = State(initialValue: item.name)
        _slot = State(initialValue: item.isSavedPortion ? item.preferredSlot ?? slot : slot)
    }

    private var multiplier: Double? {
        let input = servings.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: ".")
        guard let value = Double(input), (0.01...10).contains(value) else { return nil }
        return value
    }

    var body: some View {
        let preview = multiplier.flatMap { item.scaledPortion(by: $0) }
        let valid = preview != nil && !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    ABCard {
                        ABCaption(text: "Portion name")
                        TextField("e.g. My morning shake", text: $name)
                            .accessibilityLabel("Portion name")
                            .textFieldStyle(.roundedBorder)
                            .submitLabel(.done)
                        ABCaption(text: "Preferred meal")
                        FlowLayout(spacing: 6) {
                            ForEach(MealSlot.allCases) { meal in
                                ABChip(title: meal.title, selected: slot == meal, small: true) { slot = meal }
                                    .accessibilityAddTraits(slot == meal ? .isSelected : [])
                            }
                        }
                        Text("This portion moves up in Quick add at that meal.")
                            .font(.abblFootnote).foregroundStyle(Color.abblSecondary)
                    }
                    ABCard {
                        ABCaption(text: "Servings")
                        HStack {
                            TextField("1", text: $servings)
                                .keyboardType(.decimalPad)
                                .textFieldStyle(.roundedBorder)
                                .frame(width: 80)
                                .accessibilityLabel("Number of servings")
                            Text("× \(item.name)").font(.abblCallout)
                        }
                        FlowLayout(spacing: 6) {
                            ForEach([0.5, 1, 1.5, 2], id: \.self) { value in
                                ABChip(title: "\(formatAmount(value))×", selected: multiplier == value, small: true) {
                                    servings = formatAmount(value)
                                }
                                .accessibilityLabel("\(formatAmount(value)) times the starting portion")
                                .accessibilityAddTraits(multiplier == value ? .isSelected : [])
                            }
                        }
                        if let preview {
                            Text(preview.detail)
                                .font(.abblCallout.weight(.medium)).foregroundStyle(Color.abblDeep)
                            ForEach(preview.items.indices, id: \.self) { index in
                                Text(ingredientLine(preview.items[index]))
                                    .font(.abblSubheadline).foregroundStyle(Color.abblSecondary)
                            }
                        } else {
                            Text("Enter 0.01 to 10 servings.")
                                .font(.abblCallout).foregroundStyle(Color.abblWarning)
                        }
                    }
                    VStack(spacing: 8) {
                        ABButton(title: item.isSavedPortion ? "Save changes" : "Pin portion", primary: true) {
                            save(preview)
                        }
                        if item.isSavedPortion {
                            ABButton(title: "Save as another portion") { save(preview, asCopy: true) }
                        }
                    }
                    .disabled(!valid)
                    .opacity(valid ? 1 : 0.5)
                    Text("Saving changes Quick add only. Your meal log stays the same.")
                        .font(.abblFootnote).foregroundStyle(Color.abblSecondary)
                }
                .padding(16)
            }
            .dismissKeyboardOnScrollOrTap()
            .background(Color.abblBackground)
            .navigationTitle(item.isSavedPortion ? "Edit portion" : "Save portion")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
        }
        .tint(Color.abblDeep)
    }

    private func ingredientLine(_ ingredient: Ingredient) -> String {
        if let quantity = ingredient.quantity, let unit = ingredient.unit {
            return "\(ingredient.name) · \(quantity.formatted()) \(unit)"
        }
        if ingredient.totalsOnly { return ingredient.name }
        return "\(ingredient.name) · \(ingredient.grams.formatted()) g"
    }

    private func save(_ preview: QuickAddItem?, asCopy: Bool = false) {
        guard let portion = preview?.savedPortion(name: name, slot: slot, asCopy: asCopy) else { return }
        model.saveQuickAddPortion(portion)
        dismiss()
    }
}
