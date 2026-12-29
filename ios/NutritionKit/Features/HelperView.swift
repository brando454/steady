import SwiftUI

struct HelperView: View {
    @EnvironmentObject private var model: AppModel

    private var servings: Double { model.helperBowls == 0 ? 4 : Double(model.helperBowls) }
    private var totals: NutrientTotal { NutrientTotal.summing(model.helperItems.map(\.nutrients)) }
    private var perBowl: NutrientTotal { totals.scaled(by: 1 / servings) }
    private var answered: Int {
        (model.helperOil.isEmpty ? 0 : 1) + (model.helperRice.isEmpty ? 0 : 1) + (model.helperBowls == 0 ? 0 : 1)
    }

    var body: some View {
        ScreenColumn {
            ABHeader(
                title: "Recipe helper",
                subtitle: "Describe what you made. A few quick questions, then you confirm the list.",
                onBack: nil
            )
            ABCard {
                ABCaption(text: "What you made")
                TextField("A big pan of chicken, brown rice, black beans and broccoli with a glug of olive oil.", text: $model.helperDescription, axis: .vertical)
                    .font(.abblCallout.weight(.light))
                    .lineLimit(3...6)
                Text("You confirm every ingredient before anything is saved.")
                    .font(.abblFootnote)
                    .foregroundStyle(Color.abblSecondary)
                if !model.demoMode {
                    ABButton(
                        title: model.helperEstimating ? "Estimating…" : "Update estimate",
                        primary: true,
                        busy: model.helperEstimating
                    ) { Task { await model.loadHelper(fromButton: true) } }
                    if let helperError = model.helperError {
                        Text(helperError)
                            .font(.abblFootnote)
                            .foregroundStyle(Color.abblWarning)
                    }
                }
            }
            if !model.helperQuestions.isEmpty {
                ABCaption(text: "\(min(answered, model.helperQuestions.count)) of \(model.helperQuestions.count) questions answered")
                ForEach(model.helperQuestions, id: \.self) { question in
                    questionBlock(question)
                }
            }
            ABCaption(text: "Ingredient list · confirm or edit")
            ForEach($model.helperItems) { $item in
                IngredientEditor(
                    item: $item,
                    preferred: model.preferredUnit,
                    stepOverride: (item.unit ?? .grams) == .grams ? (item.grams <= 40 ? 5 : 25) : nil,
                    onRemove: { model.helperItems.removeAll { $0.id == item.id } }
                )
            }
            .opacity(model.helperEstimating ? 0.4 : 1)
            .overlay {
                if model.helperEstimating { ProgressView() }
            }
            .allowsHitTesting(!model.helperEstimating)
            HStack(spacing: 8) {
                TextField("Add a detail, e.g. spinach", text: $model.helperNote)
                    .font(.abblSubheadline)
                    .padding(10)
                    .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.abblBorder))
                Button("Add") { Task { await model.addHelperNote() } }
                    .font(.abblSubheadline.weight(.medium))
                    .foregroundStyle(Color.abblOnAccent)
                    .padding(.horizontal, 14)
                    .frame(minWidth: 44, minHeight: 44)
                    .background(Color.abblAccent, in: RoundedRectangle(cornerRadius: 10))
            }
            ABCard {
                ABCaption(text: "Per bowl (1 of \(formatInt(servings)))")
                Text("\(formatInt(perBowl.kcal)) kcal")
                    .font(.abblTitle.weight(.light))
                    .monospacedDigit()
                MacroRow(nutrients: perBowl.nutrients)
            }
            ABButton(title: "Confirm and save recipe", primary: true) {
                Task { await model.saveHelperRecipe() }
            }
            .disabled(model.helperItems.isEmpty)
            ABButton(title: "Log one bowl") { Task { await model.logHelperBowl() } }
                .disabled(model.helperItems.isEmpty)
        }
        .task { await model.loadHelper() }
    }

    @ViewBuilder private func questionBlock(_ question: String) -> some View {
        let kind = kind(of: question)
        VStack(alignment: .leading, spacing: 8) {
            Text(question).font(.abblCallout)
            switch kind {
            case .oil:
                FlowLayout(spacing: 6) {
                    ABChip(title: "1 tbsp", selected: model.helperOil == "1 tbsp") { Task { await model.answerHelper(text: "1 tbsp olive oil") } }
                    ABChip(title: "2 tbsp", selected: model.helperOil == "2 tbsp") { Task { await model.answerHelper(text: "2 tbsp olive oil") } }
                    ABChip(title: "Not sure", selected: model.helperOil == "Not sure") { Task { await model.answerHelper(text: "Not sure how much olive oil") } }
                }
            case .rice:
                FlowLayout(spacing: 6) {
                    ABChip(title: "Dry", selected: model.helperRice == "Dry") { Task { await model.answerHelper(text: "The rice was dry") } }
                    ABChip(title: "Cooked", selected: model.helperRice == "Cooked") { Task { await model.answerHelper(text: "The rice was cooked") } }
                }
            case .bowls:
                FlowLayout(spacing: 6) {
                    ForEach([3, 4, 6], id: \.self) { count in
                        ABChip(title: "\(count) bowls", selected: model.helperBowls == count) { model.helperBowls = count }
                    }
                }
            case .text:
                Text("Answer in the box below and tap Add.")
                    .font(.abblFootnote)
                    .foregroundStyle(Color.abblTertiary)
            }
        }
    }

    private func kind(of question: String) -> Kind {
        let q = question.lowercased()
        if q.contains("oil") { return .oil }
        if q.contains("rice") { return .rice }
        if q.contains("bowl") { return .bowls }
        return .text
    }

    private enum Kind { case oil, rice, bowls, text }
}
