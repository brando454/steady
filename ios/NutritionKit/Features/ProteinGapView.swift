import SwiftUI

struct ProteinGapView: View {
    @EnvironmentObject private var model: AppModel
    @State private var addingID: String?
    let slot: MealSlot
    var showsSummary = true

    private var gap: ProteinGap? {
        guard model.viewingToday, model.day.date == model.viewDay,
              !model.dayFailed, !model.visibleMeals.isEmpty else { return nil }
        return ProteinGap(day: model.day, library: model.quickAddLibrary, slot: slot)
    }

    var body: some View {
        if let gap {
            ABCard {
                VStack(alignment: .leading, spacing: 4) {
                    ABCaption(text: "Protein ideas for \(slot.title)")
                    if showsSummary {
                        Text("\(formatAmount(gap.proteinG)) g protein · \(formatAmount(gap.kcal)) kcal left")
                            .font(.abblCallout.weight(.medium))
                            .foregroundStyle(Color.abblText)
                    }
                    Text("From your foods. Tap to log what you ate.")
                        .font(.abblFootnote)
                        .foregroundStyle(Color.abblSecondary)
                }
                ForEach(gap.suggestions) { suggestion in
                    Divider()
                    row(suggestion)
                }
            }
            .disabled(addingID != nil || model.savingLoggingStatus)
        }
    }

    private func row(_ choice: ProteinGap.Suggestion) -> some View {
        let detail = "\(choice.portion) · \(formatAmount(choice.totals.proteinG)) g protein · \(formatAmount(choice.totals.kcal)) kcal"
        return Button {
            guard addingID == nil else { return }
            addingID = choice.id
            Task {
                defer { addingID = nil }
                guard !model.savingLoggingStatus,
                      gap?.suggestions.contains(where: { $0.item == choice.item }) == true else { return }
                await model.quickAdd(choice.item, slot: slot)
            }
        } label: {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(choice.item.name)
                        .font(.abblCallout.weight(.medium))
                        .foregroundStyle(Color.abblText)
                    Text(detail)
                        .font(.abblFootnote)
                        .foregroundStyle(Color.abblSecondary)
                }
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                if addingID == choice.id {
                    ProgressView()
                } else {
                    Image(systemName: "plus.circle.fill")
                        .font(.abblTitle2)
                        .foregroundStyle(Color.abblDeep)
                }
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Add \(choice.item.name) to \(slot.title)")
        .accessibilityValue(detail)
    }
}
