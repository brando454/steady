import PhotosUI
import SwiftUI

struct LogView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var showSave = false
    @State private var saveBoth = false
    @State private var title = ""
    @State private var servings: Double = 1
    @State private var editingItem: ComposerItem?
    @State private var showWhen = false
    @State private var showScan = false
    @State private var showSearch = false
    @State private var showDayPicker = false
    @State private var showCamera = false
    @State private var whenDetent: PresentationDetent = .medium
    @State private var libraryItems: [PhotosPickerItem] = []
    @State private var confirmMissing = false
    @State private var pendingSave: (log: Bool, save: Bool, title: String, servings: Double)?

    private var readyItems: [ComposerItem] {
        model.composerItems.filter { !$0.estimating && $0.error == nil }
    }

    private var waiting: Bool { model.composerItems.contains(where: \.estimating) || model.composerPhase == .sent }

    private var canAct: Bool { !readyItems.isEmpty && !waiting }

    private var noteText: String { model.composerQuery.trimmingCharacters(in: .whitespacesAndNewlines) }

    private var hasAIInput: Bool { !noteText.isEmpty || !model.photos.isEmpty }

    private var canSend: Bool { !waiting && (hasAIInput || canAct) }

    private var mealNutrients: Nutrients {
        NutrientTotal.summing(readyItems.map(\.nutrients)).nutrients
    }

    private var nutritionIncomplete: Bool { readyItems.contains(where: \.nutritionMissing) }

    private var generatedTitle: String {
        let pairs = readyItems.map { (shortFoodName($0.name), $0.grams) }
        let title = suggestedRecipeTitle(namesAndGrams: pairs)
        return title.isEmpty ? "Meal" : title
    }

    private var primaryTitle: String {
        ComposerPrompt.primary(
            photos: model.photos.count,
            hasNote: !noteText.isEmpty,
            exactCount: hasAIInput ? model.composerItems.filter(\.exact).count : readyItems.count,
            meal: model.mealSlot.title
        )
    }

    private var accessiblyLarge: Bool { typeSize.isAccessibilitySize }

    var body: some View {
        TrackedScroll(tab: .log) {
            if model.composerPhase == .compose {
                composeBody
            } else {
                resultsBody
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if model.composerPhase == .compose {
                composerBar
            }
        }
        .overlay(alignment: .bottom) {
            if showSave { saveSheet.padding(.horizontal, 18).padding(.bottom, 12) }
        }
        .overlay {
            if let sheet = model.previewSheet {
                previewSheet(sheet)
            }
        }
        .confirmationDialog("Nutrition is missing", isPresented: $confirmMissing, titleVisibility: .visible) {
            Button("Save anyway") {
                guard let pending = pendingSave else { return }
                pendingSave = nil
                Task {
                    await model.commitComposer(log: pending.log, save: pending.save, title: pending.title, servings: pending.servings, allowMissing: true)
                }
            }
            Button("Cancel", role: .cancel) { pendingSave = nil }
        } message: {
            Text("A row has no calories or macros. It will be saved as 0.")
        }
        .sheet(item: $editingItem) { item in
            ItemEditSheet(item: item) { updated in
                if let index = model.composerItems.firstIndex(where: { $0.id == updated.id }) {
                    model.composerItems[index] = updated
                }
            }
            .environmentObject(model)
        }
        .sheet(isPresented: $showWhen) {
            WhenSheet { showWhen = false }
                .presentationDetents([.medium, .large], selection: $whenDetent)
                .presentationDragIndicator(.visible)
        }
        .sheet(isPresented: $showScan) {
            BarcodeScanSheet { showScan = false }
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
        }
        .sheet(isPresented: $showSearch) {
            AddFoodSheet { showSearch = false }
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
        }
        .sheet(isPresented: $showDayPicker) {
            DayPickerSheet(day: model.viewDay) { model.viewDay = $0; Task { await model.refreshDay() } }
        }
        .sheet(isPresented: $showCamera) {
            CameraPicker { image in
                model.addPhoto(label: "Photo", emoji: "◉", tint: 0x8FBC9B, image: image)
            }
        }
        .onChange(of: libraryItems) { _, items in
            Task { await loadLibrary(items) }
        }
        .onChange(of: model.requestAddFood) { _, open in
            if open {
                showSearch = true
                model.requestAddFood = false
            }
        }
        .onAppear {
            if model.composerSaveMode != nil {
                showSave = true
                saveBoth = model.composerSaveMode == "both"
                title = generatedTitle
                applyPageServings()
            }
        }
        .task {
            guard !model.suppressDebugTools else { return }
            await model.refreshQuickAdds()
        }
    }

    private var composeBody: some View {
        Group {
            ABHeader(title: "Log a meal", subtitle: nil, onBack: nil)
            whenChips
            if !model.viewingToday { pastDayBar }
            Button { showSearch = true } label: {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass")
                    Text("Search foods and recipes")
                    Spacer(minLength: 0)
                }
                .font(.abblBody)
                .foregroundStyle(Color.abblTertiary)
                .padding(.horizontal, 12)
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .background(Color.abblTrack, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Search foods and recipes")
            ABCaption(text: "Recent")
            recents
        }
    }

    private var resultsBody: some View {
        let estimated = model.composerItems.filter { !$0.exact && !$0.estimating }
        let exact = model.composerItems.filter(\.exact)
        return Group {
            HStack(spacing: 8) {
                Button { model.composerPhase = .compose } label: {
                    Image(systemName: "chevron.backward")
                        .font(.abblCallout.weight(.semibold))
                        .foregroundStyle(Color.abblText)
                        .frame(width: 44, height: 44)
                        .background(Color.abblTrack, in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Back")
                Text("\(model.mealSlot.title) · \(model.viewingToday ? "Today" : shortDayLabel(model.viewDay))")
                    .font(.abblBody.weight(.medium))
                    .foregroundStyle(Color.abblText)
                    .frame(maxWidth: .infinity)
                Color.clear.frame(width: 44, height: 44)
            }
            if !model.viewingToday { pastDayBar }
            sentPreview
            if model.composerPhase == .sent {
                HStack(spacing: 8) {
                    Image(systemName: "sparkles")
                        .foregroundStyle(Color.abblAccent)
                    Text("Finding the foods…")
                        .font(.abblCallout)
                        .foregroundStyle(Color.abblSecondary)
                }
                .accessibilityLabel("Finding the foods")
            } else {
                VStack(alignment: .leading, spacing: 0) {
                    HStack {
                        Text("This meal").font(.abblCallout.weight(.medium))
                        Spacer()
                        Text(resultCount(estimated: estimated.count, exact: exact.count))
                            .font(.abblFootnote)
                            .foregroundStyle(Color.abblSecondary)
                    }
                    .padding(.horizontal, 12)
                    .padding(.top, 10)
                    ForEach(estimated + exact) { item in
                        composerRow(item)
                    }
                }
                .background(Color.abblCard, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                Text(macroLine(mealNutrients))
                    .font(.abblFootnote)
                    .monospacedDigit()
                    .foregroundStyle(Color.abblSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                if nutritionIncomplete {
                    Text("This total is incomplete. A row still has no nutrition.")
                        .font(.abblFootnote)
                        .foregroundStyle(Color.abblWarning)
                        .fixedSize(horizontal: false, vertical: true)
                }
                ABButton(title: logTitle, primary: true) {
                    guard canAct else { return }
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    requestCommit(log: true, save: false, title: generatedTitle, servings: 1)
                }
                .disabled(!canAct)
                HStack(spacing: 8) {
                    ABButton(title: "Save as recipe") { openSheet(both: false) }
                        .disabled(!canAct)
                    ABButton(title: "Log and save") { openSheet(both: true) }
                        .disabled(!canAct)
                }
                Button { model.composerPhase = .compose } label: {
                    Text("Add more to this meal")
                        .font(.abblCallout.weight(.medium))
                        .foregroundStyle(Color.abblAccent)
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var logTitle: String {
        var title = "Log to \(model.mealSlot.title)"
        if !model.viewingToday { title += " · \(shortDayLabel(model.viewDay))" }
        title += " · \(formatInt(mealNutrients.kcal)) kcal"
        guard model.loopEnabled, model.viewingToday else { return title }
        let grams = Int(mealNutrients.carbsG.rounded())
        guard grams >= 1 else { return title }
        return "\(title) · \(grams) g carbs"
    }

    private var whenChips: some View {
        FlowLayout(spacing: 6) {
            whenChip(model.viewingToday ? "Today" : shortDayLabel(model.viewDay), warning: !model.viewingToday)
            whenChip(model.mealSlot.title, warning: false)
        }
    }

    private func whenChip(_ title: String, warning: Bool) -> some View {
        Button { showWhen = true } label: {
            HStack(spacing: 4) {
                Text(title)
                Image(systemName: "chevron.down")
                    .font(.caption2.weight(.semibold))
                    .accessibilityHidden(true)
            }
            .font(.abblFootnote.weight(.medium))
            .foregroundStyle(warning ? Color.abblWarning : Color.abblText)
            .padding(.horizontal, 14)
            .frame(minHeight: 44)
            .overlay(Capsule().stroke(warning ? Color.abblWarning : Color.abblBorder))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityHint("Choose the day and meal")
    }

    private var pastDayBar: some View {
        HStack {
            Text("Logging to \(dayStamp(model.viewDay))")
                .font(.abblFootnote)
                .foregroundStyle(Color.abblWarning)
                .fixedSize(horizontal: false, vertical: true)
            Spacer()
            Button("Back to today") {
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

    private var recents: some View {
        VStack(spacing: 0) {
            if model.quickAdds.isEmpty {
                Text("Foods you log show up here. One tap adds the last serving.")
                    .font(.abblFootnote)
                    .foregroundStyle(Color.abblSecondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(14)
            }
            ForEach(Array(model.quickAdds(for: model.mealSlot).enumerated()), id: \.element.id) { index, item in
                if index > 0 { Divider() }
                recentRow(item)
            }
        }
        .background(Color.abblCard, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private func recentRow(_ item: QuickAddItem) -> some View {
        let added = model.composerItems.contains { $0.exact && $0.name.caseInsensitiveCompare(item.name) == .orderedSame }
        let serving = item.items.count == 1 ? amountPhrase(item.items[0]) : "1 serving"
        return HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(item.name)
                    .font(.abblCallout)
                    .foregroundStyle(Color.abblText)
                    .fixedSize(horizontal: false, vertical: true)
                Text("\(serving) · \(formatInt(item.kcal)) kcal\(item.key.hasPrefix("recipe:") ? " · recipe" : "")")
                    .font(.abblFootnote)
                    .monospacedDigit()
                    .foregroundStyle(Color.abblSecondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Button {
                guard !added else { return }
                model.addRecent(item)
            } label: {
                Image(systemName: added ? "checkmark" : "plus")
                    .font(.body.weight(.medium))
                    .frame(width: 44, height: 44)
                    .background(added ? Color.abblAccentSoft : Color.abblTrack, in: Circle())
                    .foregroundStyle(added ? Color.abblDeep : Color.abblText)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(added ? "\(item.name) added" : "Add \(item.name)")
        }
        .padding(.leading, 14)
        .padding(.trailing, 6)
        .padding(.vertical, 4)
    }

    private var sentPreview: some View {
        VStack(alignment: .trailing, spacing: 6) {
            VStack(alignment: .leading, spacing: 8) {
                if !model.photos.isEmpty {
                    photoThumbs(removable: false)
                }
                if !model.composerSentNote.isEmpty {
                    Text(model.composerSentNote)
                        .font(.abblCallout)
                        .foregroundStyle(Color.abblText)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(12)
            .background(Color.abblAccentSoft, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            Text(
                ComposerPrompt.sentCaption(
                    photos: model.composerSentPhotoCount,
                    hasNote: !model.composerSentNote.isEmpty,
                    exactCount: model.composerItems.filter(\.exact).count
                )
            )
            .font(.abblFootnote)
            .foregroundStyle(Color.abblSecondary)
            .multilineTextAlignment(.trailing)
            .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .trailing)
    }

    private var composerBar: some View {
        VStack(alignment: .leading, spacing: 8) {
            VStack(alignment: .leading, spacing: 8) {
                if !model.photos.isEmpty { photoThumbs(removable: true) }
                if !model.composerItems.isEmpty {
                    ForEach(model.composerItems) { item in
                        bubbleRow(item)
                    }
                }
                TextField("Describe a meal", text: $model.composerQuery, axis: .vertical)
                    .lineLimit(1...4)
                    .font(.abblBody)
                    .accessibilityLabel("Meal note")
                if accessiblyLarge {
                    toolRow(stacked: true)
                } else {
                    ViewThatFits(in: .horizontal) {
                        toolRow(stacked: false)
                        toolRow(stacked: true)
                    }
                }
            }
            .padding(12)
            .background(Color.abblCard, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .stroke(canSend ? Color.abblAccent : Color.abblBorder, lineWidth: 1.5)
            )
            if hasAIInput && model.composerItems.contains(where: \.exact) {
                Text("Exact items stay as they are. AI reads only the photos and note.")
                    .font(.abblFootnote)
                    .foregroundStyle(Color.abblSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.horizontal, 12)
        .padding(.top, 8)
        .padding(.bottom, 8)
        .background(.regularMaterial)
    }

    private func toolRow(stacked: Bool) -> some View {
        let tools = HStack(spacing: 6) {
            Button { takePhoto() } label: { ComposerIcon(symbol: "camera") }
                .buttonStyle(.plain)
                .accessibilityLabel("Take photo")
            PhotosPicker(selection: $libraryItems, maxSelectionCount: max(1, 6 - model.photos.count), matching: .images) {
                ComposerIcon(symbol: "photo.on.rectangle")
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Choose from library")
            Button { showScan = true } label: { ComposerIcon(symbol: "barcode.viewfinder") }
                .buttonStyle(.plain)
                .accessibilityLabel("Scan barcode")
            Button { showSearch = true } label: { ComposerIcon(symbol: "magnifyingglass") }
                .buttonStyle(.plain)
                .accessibilityLabel("Search foods and recipes")
            if !stacked { Spacer(minLength: 8) }
            if !stacked { sendButton(fills: false) }
        }
        return Group {
            if stacked {
                VStack(alignment: .leading, spacing: 8) {
                    tools
                    sendButton(fills: true)
                }
            } else {
                tools
            }
        }
    }

    private func sendButton(fills: Bool) -> some View {
        Button {
            guard canSend else { return }
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            if hasAIInput {
                Task { await model.analyzeComposerMeal() }
            } else {
                requestCommit(log: true, save: false, title: generatedTitle, servings: 1)
            }
        } label: {
            HStack(spacing: 6) {
                if hasAIInput {
                    Image(systemName: "sparkles")
                        .accessibilityHidden(true)
                }
                Text(primaryTitle)
                    .multilineTextAlignment(.center)
            }
            .font(.abblFootnote.weight(.medium))
            .foregroundStyle(Color.abblOnAccent)
            .padding(.horizontal, 14)
            .frame(minHeight: 44)
            .frame(maxWidth: fills ? .infinity : nil)
            .background(Color.abblAccent, in: Capsule())
            .opacity(canSend ? 1 : 0.45)
        }
        .buttonStyle(.plain)
        .disabled(!canSend)
        .accessibilityLabel(primaryTitle.replacingOccurrences(of: " + ", with: " and "))
    }

    private func photoThumbs(removable: Bool) -> some View {
        FlowLayout(spacing: 8) {
            ForEach(model.photos) { photo in
                ZStack(alignment: .topTrailing) {
                    Group {
                        if let data = photo.jpeg, let image = UIImage(data: data) {
                            Image(uiImage: image).resizable().scaledToFill()
                        } else {
                            Text(photo.emoji).font(.abblTitle3)
                        }
                    }
                    .frame(width: 56, height: 56)
                    .background(Color.abblTrack, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    if removable {
                        Button {
                            model.photos.removeAll { $0.id == photo.id }
                        } label: {
                            Image(systemName: "xmark")
                                .font(.caption2.weight(.bold))
                                .foregroundStyle(Color.abblBackground)
                                .frame(width: 22, height: 22)
                                .background(Color.abblText, in: Circle())
                                .frame(width: 44, height: 44)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .offset(x: 12, y: -12)
                        .accessibilityLabel("Remove \(photo.label) photo")
                    }
                }
                .frame(width: 64, height: 64)
                .accessibilityLabel("\(photo.label) photo")
            }
        }
    }

    private func bubbleRow(_ item: ComposerItem) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Button { editingItem = item } label: {
                    Text(item.name)
                        .font(.abblFootnote)
                        .foregroundStyle(Color.abblText)
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Edit \(item.name)")
                Button {
                    model.composerItems.removeAll { $0.id == item.id }
                } label: {
                    Image(systemName: "xmark")
                        .font(.abblFootnote)
                        .foregroundStyle(Color.abblTertiary)
                        .frame(width: 44, height: 44)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Remove \(item.name)")
            }
            if item.estimating {
                ProgressView()
            } else if let error = item.error {
                Text(error).font(.abblFootnote).foregroundStyle(Color.abblWarning)
            } else {
                HStack(spacing: 8) {
                    CertaintyTag(exact: item.exact)
                    Text("\(formatAmount(item.amount)) \(item.unit)")
                        .font(.abblFootnote)
                        .monospacedDigit()
                        .foregroundStyle(Color.abblSecondary)
                    Spacer(minLength: 4)
                    Text("\(formatInt(item.nutrients.kcal)) kcal")
                        .font(.abblFootnote)
                        .monospacedDigit()
                        .foregroundStyle(Color.abblSecondary)
                }
            }
        }
        .padding(8)
        .background(Color.abblBackground, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color.abblBorder.opacity(0.8)))
    }

    private func composerRow(_ item: ComposerItem) -> some View {
        Button { editingItem = item } label: {
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline) {
                    Text(item.name)
                        .font(.abblCallout)
                        .foregroundStyle(Color.abblText)
                        .multilineTextAlignment(.leading)
                    Spacer(minLength: 8)
                    Text("\(formatInt(item.nutrients.kcal)) kcal")
                        .font(.abblCallout)
                        .monospacedDigit()
                        .foregroundStyle(Color.abblText)
                }
                HStack(spacing: 6) {
                    CertaintyTag(exact: item.exact)
                    if item.edited { Text("Edited").font(.abblFootnote.weight(.medium)).foregroundStyle(Color.abblWarning) }
                    if item.needsAmountCheck { Text("Check amount").font(.abblFootnote.weight(.medium)).foregroundStyle(Color.abblWarning) }
                    Text("\(formatAmount(item.amount)) \(item.unit)")
                        .font(.abblFootnote)
                        .foregroundStyle(Color.abblSecondary)
                }
                if let error = item.error {
                    Text(error).font(.abblFootnote).foregroundStyle(Color.abblWarning)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(item.name), \(item.exact ? "Exact" : "Estimated")")
        .overlay(alignment: .top) { Divider() }
    }

    private var saveSheet: some View {
        ABCard {
            ABCaption(text: saveBoth ? "Log and save" : "Save as recipe")
            Text("Title is filled in from the ingredients. You can edit it.")
                .font(.abblSubheadline)
                .foregroundStyle(Color.abblSecondary)
            TextField("Recipe name", text: $title)
                .font(.abblCallout)
                .padding(12)
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.abblBorder))
            HStack {
                Text("Servings").font(.abblCallout)
                Spacer()
                ABStepper(value: $servings, step: 1, min: 1, max: 40)
            }
            Text("\(formatInt(mealNutrients.kcal / max(servings, 1))) kcal")
                .font(.abblTitle.weight(.light))
                .monospacedDigit()
            Text("Per serving · \(formatInt(mealNutrients.kcal)) kcal total")
                .font(.abblFootnote)
                .foregroundStyle(Color.abblSecondary)
            MacroRow(nutrients: mealNutrients.scaled(by: 1 / max(servings, 1)))
            ABButton(title: saveBoth ? "Log and save" : "Save recipe", primary: true) {
                let chosen = title.trimmingCharacters(in: .whitespacesAndNewlines)
                let use = chosen.isEmpty ? generatedTitle : chosen
                showSave = false
                requestCommit(log: saveBoth, save: true, title: use, servings: servings)
            }
            ABButton(title: "Cancel") { showSave = false }
        }
    }

    private func previewSheet(_ sheet: LogPreviewSheet) -> some View {
        ZStack(alignment: .bottom) {
            Color.black.opacity(0.45).ignoresSafeArea()
            VStack(spacing: 12) {
                Capsule().fill(Color.abblBorder).frame(width: 36, height: 5).padding(.top, 8)
                switch sheet {
                case .when: WhenSheet(onDone: {})
                case .scan: BarcodeScanSheet(onDone: {})
                case .search: AddFoodSheet(onDone: {})
                }
            }
            .padding(.horizontal, 16)
            .frame(maxWidth: .infinity)
            .frame(height: sheet == .when ? 460 : 740, alignment: .top)
            .background(Color.abblBackground)
            .clipShape(UnevenRoundedRectangle(topLeadingRadius: 22, bottomLeadingRadius: 0, bottomTrailingRadius: 0, topTrailingRadius: 22))
        }
    }

    private func requestCommit(log: Bool, save: Bool, title: String, servings: Double) {
        if nutritionIncomplete {
            pendingSave = (log, save, title, servings)
            confirmMissing = true
            return
        }
        Task { await model.commitComposer(log: log, save: save, title: title, servings: servings) }
    }

    private func openSheet(both: Bool) {
        guard canAct else { return }
        saveBoth = both
        if title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { title = generatedTitle }
        applyPageServings()
        showSave = true
    }

    private func applyPageServings() {
        if let page = model.recipePageServings, page >= 1 { servings = page }
    }

    private func takePhoto() {
        if UIImagePickerController.isSourceTypeAvailable(.camera) {
            showCamera = true
        } else if model.demoMode {
            model.addSamplePhoto()
        }
    }

    private func loadLibrary(_ items: [PhotosPickerItem]) async {
        for item in items {
            if let data = try? await item.loadTransferable(type: Data.self), let image = UIImage(data: data) {
                model.addPhoto(label: "Photo", emoji: "◉", tint: 0xE8D5A3, image: image)
            }
        }
        libraryItems = []
    }

    private func resultCount(estimated: Int, exact: Int) -> String {
        var parts: [String] = []
        if estimated > 0 { parts.append("\(estimated) from AI") }
        if exact > 0 { parts.append("\(exact) exact") }
        return parts.joined(separator: " · ")
    }

    private func macroLine(_ nutrients: Nutrients) -> String {
        let fiber = nutrients.fiberG.map { "\(formatInt($0)) g" } ?? "not listed"
        return "P \(formatInt(nutrients.proteinG)) · C \(formatInt(nutrients.carbsG)) · F \(formatInt(nutrients.fatG)) · Fiber \(fiber)"
    }

    private func amountPhrase(_ item: Ingredient) -> String {
        if let quantity = item.quantity, let unit = item.unit, !unit.isEmpty {
            return "\(formatAmount(quantity)) \(unit)"
        }
        if item.grams > 0 { return "\(formatInt(item.grams)) g" }
        return "1 serving"
    }
}

struct ComposerIcon: View {
    var symbol: String
    var body: some View {
        Image(systemName: symbol)
            .font(.body)
            .frame(width: 44, height: 44)
            .background(Color.abblTrack, in: Circle())
            .foregroundStyle(Color.abblText)
    }
}

struct CertaintyTag: View {
    var exact: Bool
    var body: some View {
        HStack(spacing: 3) {
            Image(systemName: exact ? "checkmark" : "sparkles")
                .font(.caption2.weight(.semibold))
                .accessibilityHidden(true)
            Text(exact ? "Exact" : "Estimated")
                .font(.abblFootnote)
        }
        .foregroundStyle(exact ? Color.abblDeep : Color.abblSecondary)
        .padding(.horizontal, 8)
        .padding(.vertical, 3)
        .background {
            if exact {
                Capsule().fill(Color.abblAccentSoft)
            } else {
                Capsule().strokeBorder(Color.abblBorder, style: StrokeStyle(lineWidth: 1, dash: [3, 2]))
            }
        }
        .accessibilityLabel(exact ? "Exact" : "Estimated")
    }
}
