import PhotosUI
import SwiftUI

struct PhotosView: View {
    @EnvironmentObject private var model: AppModel
    @State private var showCamera = false
    @State private var picker: [PhotosPickerItem] = []

    var body: some View {
        ScreenColumn {
            ABHeader(title: "Photo", subtitle: "A meal, ingredients, or a nutrition label. Up to 6.")
            let columns = [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)]
            LazyVGrid(columns: columns, spacing: 10) {
                ForEach(model.photos) { photo in
                    ZStack {
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .fill(Color(hex: photo.tintHex).opacity(0.45))
                        VStack(spacing: 6) {
                            if let data = photo.jpeg, let image = UIImage(data: data) {
                                Image(uiImage: image).resizable().scaledToFill()
                            } else {
                                Text(photo.emoji).font(.abblLargeTitle)
                            }
                            Text(photo.label).font(.abblFootnote).foregroundStyle(Color.abblText)
                        }
                    }
                    .frame(height: 110)
                    .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                    .overlay(alignment: .topTrailing) {
                        Button {
                            model.photos.removeAll { $0.id == photo.id }
                        } label: {
                            Image(systemName: "xmark")
                                .font(.abblFootnote.weight(.bold))
                                .padding(6)
                                .background(.ultraThinMaterial, in: Circle())
                        }
                        .buttonStyle(.plain)
                        .padding(6)
                    }
                }
            }
            if model.demoMode && model.photos.isEmpty {
                ABButton(title: "Use the sample plate") { model.useSamplePhotos() }
            }
            if UIImagePickerController.isSourceTypeAvailable(.camera) {
                Button { showCamera = true } label: {
                    addLabel("Take a photo")
                }
                .buttonStyle(.plain)
            }
            PhotosPicker(selection: $picker, maxSelectionCount: max(1, 6 - model.photos.count), matching: .images) {
                addLabel("Choose from library")
            }
            .buttonStyle(.plain)
            Text("These photos go back to the meal. Analyze meal reads them together with your note.")
                .font(.abblFootnote)
                .foregroundStyle(Color.abblSecondary)
                .fixedSize(horizontal: false, vertical: true)
            ABButton(title: "Use these photos", primary: true) {
                if !model.logPath.isEmpty { model.logPath.removeLast() }
            }
            .disabled(model.photos.isEmpty)
            if let photoError = model.photoError {
                Text(photoError)
                    .font(.abblFootnote)
                    .foregroundStyle(Color.abblWarning)
            }
        }
        .sheet(isPresented: $showCamera) {
            CameraPicker { image in
                model.addPhoto(label: "Photo", emoji: "◉", tint: 0x8FBC9B, image: image)
            }
        }
        .onChange(of: picker) { _, items in
            Task {
                for item in items {
                    if let data = try? await item.loadTransferable(type: Data.self), let image = UIImage(data: data) {
                        model.addPhoto(label: "Photo", emoji: "◉", tint: 0xE8D5A3, image: image)
                    }
                }
                picker = []
            }
        }
    }

    private func addLabel(_ title: String) -> some View {
        Text(title)
            .font(.abblCallout)
            .foregroundStyle(Color.abblSecondary)
            .frame(maxWidth: .infinity)
            .padding(14)
            .overlay(RoundedRectangle(cornerRadius: 18).stroke(Color.abblBorder, style: StrokeStyle(lineWidth: 1, dash: [5])))
    }
}

struct ReviewView: View {
    @EnvironmentObject private var model: AppModel
    @State private var extra = ""

    private var totals: NutrientTotal { NutrientTotal.summing(model.reviewItems.map(\.nutrients)) }

    var body: some View {
        ScreenColumn {
            ABHeader(
                title: "Review meal",
                subtitle: "From a label is exact. Anything else is a guess."
            )
            if let notice = model.reviewNotice {
                Text(notice)
                    .font(.abblFootnote)
                    .foregroundStyle(Color.abblWarning)
            }
            ForEach($model.reviewItems) { $item in
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 8) {
                        if item.source == "label" || item.source == "ai" {
                            Text(item.fromLabel ? "From label" : "Estimated")
                                .font(.abblFootnote)
                                .foregroundStyle(item.fromLabel ? Color.abblDeep : Color.abblSecondary)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(item.fromLabel ? Color.abblAccentSoft : Color.abblTrack, in: Capsule())
                        }
                        Spacer(minLength: 8)
                        if item.photoID != nil {
                            if model.retargetingPhotoID == item.photoID {
                                ProgressView()
                            } else {
                                Button(item.fromLabel ? "Treat as meal" : "Treat as label") {
                                    Task { await model.retargetReviewItem(item) }
                                }
                                .font(.abblFootnote)
                                .foregroundStyle(Color.abblTertiary)
                                .frame(minHeight: 44)
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    if item.fromLabel {
                        HStack {
                            Text("Servings eaten")
                                .font(.abblSubheadline)
                                .foregroundStyle(Color.abblText)
                            Spacer()
                            ABStepper(
                                value: Binding(
                                    get: { item.servingsEaten },
                                    set: { newValue in
                                        var copy = item
                                        copy.setServingsEaten(newValue)
                                        item = copy
                                    }
                                ),
                                step: 0.5,
                                min: 0.5,
                                max: 20,
                                decimal: true
                            )
                        }
                    }
                    IngredientEditor(item: $item, preferred: model.preferredUnit, stepOverride: (item.unit ?? .grams) == .grams ? (item.grams <= 30 ? 5 : 10) : nil, onRemove: {
                        model.reviewItems.removeAll { $0.id == item.id }
                    }, onSwap: { alt in
                        item.apply(alt: alt)
                    })
                }
            }
            if model.demoMode && !model.reviewItems.contains(where: { $0.name.lowercased().contains("cucumber") }) {
                ABChip(title: "+ Add ingredient: cucumber, 60 g", small: true) {
                    model.reviewItems.append(SampleData.cucumber())
                }
            }
            if !model.demoMode {
                HStack(spacing: 8) {
                    TextField("Add a food to search", text: $extra)
                        .font(.abblSubheadline)
                        .padding(10)
                        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.abblBorder))
                    Button("Add") { Task { await addSearched() } }
                        .font(.abblSubheadline.weight(.medium))
                        .foregroundStyle(Color.abblOnAccent)
                        .padding(.horizontal, 14)
                        .frame(minWidth: 44, minHeight: 44)
                        .background(Color.abblAccent, in: RoundedRectangle(cornerRadius: 10))
                }
            }
            ABCard {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text(formatInt(totals.kcal))
                        .font(.abblLargeTitle.weight(.light))
                        .monospacedDigit()
                    Text("kcal")
                        .font(.abblCallout)
                        .foregroundStyle(Color.abblSecondary)
                }
                MacroRow(nutrients: totals.nutrients)
            }
            MealChips(slot: model.mealSlotBinding)
            ABButton(title: "Add to meal", primary: true) {
                model.addReviewToComposer()
            }
            .disabled(model.reviewItems.isEmpty)
            ABButton(title: "Save as recipe") { Task { await model.saveReviewAsRecipe() } }
        }
    }

    private func addSearched() async {
        let query = extra.trimmingCharacters(in: .whitespaces)
        guard query.count >= 2 else { return }
        await model.updateSearch()
        model.foodQuery = query
        await model.updateSearch()
        if let hit = model.foodResults.first, let logged = hit.defaultLog {
            model.reviewItems.append(DraftIngredient.from(ingredient: Ingredient(name: hit.displayName, grams: logged.grams, nutrients: logged.nutrients, source: hit.source)))
            extra = ""
        }
    }
}

struct CameraPicker: UIViewControllerRepresentable {
    var onImage: (UIImage) -> Void
    @Environment(\.dismiss) private var dismiss

    func makeCoordinator() -> Coordinator { Coordinator(onImage: onImage, dismiss: dismiss) }

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ uiViewController: UIImagePickerController, context: Context) {}

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        var onImage: (UIImage) -> Void
        var dismiss: DismissAction
        init(onImage: @escaping (UIImage) -> Void, dismiss: DismissAction) {
            self.onImage = onImage
            self.dismiss = dismiss
        }
        func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            if let image = info[.originalImage] as? UIImage { onImage(image) }
            dismiss()
        }
        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { dismiss() }
    }
}
