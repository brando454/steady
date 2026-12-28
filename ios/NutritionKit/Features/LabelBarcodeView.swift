import AVFoundation
import SwiftUI
import Vision
import VisionKit

struct LabelView: View {
    @EnvironmentObject private var model: AppModel
    @State private var showCamera = false

    var body: some View {
        ScreenColumn {
            ABHeader(title: "Label scan", subtitle: "Read from your photo. Check anything flagged.")
            labelCard
            if let label = model.label {
                ABCard {
                    ABCaption(text: "Per serving (\(label.servingSize))")
                    nutrientLine("Calories", key: "kcal", value: label.perServing.kcal, unit: "kcal") { $0.kcal = $1 }
                    nutrientLine("Protein", key: "protein_g", value: label.perServing.proteinG, unit: "g") { $0.proteinG = $1 }
                    nutrientLine("Carbs", key: "carbs_g", value: label.perServing.carbsG, unit: "g") { $0.carbsG = $1 }
                    nutrientLine("Fat", key: "fat_g", value: label.perServing.fatG, unit: "g") { $0.fatG = $1 }
                    HStack {
                        HStack(spacing: 6) {
                            Text("Fiber").font(.abblCallout)
                            Text(label.perServing.missingFields.contains("fiber_g") ? "Check" : (label.fiber == nil && !label.fiberTouched ? "Not listed" : "Check"))
                                .font(.abblFootnote)
                                .foregroundStyle(Color.abblWarning)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 2)
                                .background(Color.abblWarningSoft, in: Capsule())
                        }
                        Spacer()
                        ABStepper(
                            value: Binding(
                                get: { label.fiber ?? 0 },
                                set: { newValue in
                                    guard var draft = model.label else { return }
                                    draft.fiber = newValue
                                    draft.fiberTouched = true
                                    model.label = draft
                                }
                            ),
                            unit: "g",
                            step: 1
                        )
                    }
                    Text(label.fiberTouched ? "Using the fiber you set." : "The last digit can be blurry. Is the fiber \(fiberText(label.fiber))?")
                        .font(.abblFootnote)
                        .foregroundStyle(Color.abblSecondary)
                }
                ABCard {
                    HStack {
                        Text("Servings eaten").font(.abblCallout)
                        Spacer()
                        ABStepper(
                            value: Binding(
                                get: { label.servingsEaten },
                                set: { newValue in
                                    guard var draft = model.label else { return }
                                    draft.servingsEaten = newValue
                                    model.label = draft
                                }
                            ),
                            step: 0.5,
                            min: 0.5
                        )
                    }
                    Text("\(formatInt(label.logged.kcal)) kcal")
                        .font(.abblTitle.weight(.light))
                        .monospacedDigit()
                    MacroRow(nutrients: label.logged)
                }
                MealChips(slot: model.mealSlotBinding)
                ABButton(title: "Add to meal", primary: true) {
                    model.addLabelToComposer()
                }
                ABButton(title: "Add to a recipe instead") { model.addLabelToRecipe() }
            }
            if model.labelReading {
                HStack(spacing: 8) {
                    ProgressView()
                    Text("Reading the label…")
                        .font(.abblSubheadline)
                        .foregroundStyle(Color.abblSecondary)
                }
            }
            if let labelError = model.labelError {
                Text(labelError)
                    .font(.abblFootnote)
                    .foregroundStyle(Color.abblWarning)
            }
            if UIImagePickerController.isSourceTypeAvailable(.camera) || !model.demoMode {
                ABButton(title: model.label == nil ? "Photograph the label" : "Photograph again", busy: model.labelReading) { showCamera = true }
            }
            if model.demoMode && model.label == nil {
                ABButton(title: "Use the sample granola label", primary: true) {
                    Task { await model.readLabel(image: nil) }
                }
            }
        }
        .task {
            if model.demoMode && model.label == nil { await model.readLabel(image: nil) }
        }
        .sheet(isPresented: $showCamera) {
            CameraPicker { image in
                Task { await model.readLabel(image: image) }
            }
        }
    }

    private var labelCard: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(model.label?.name ?? "Nutrition label").font(.abblFootnote.weight(.semibold))
            row("Serving size", model.label?.servingSize ?? "—")
            row("Calories", model.label.map { $0.perServing.amountText("kcal", value: $0.perServing.kcal, unit: "kcal") } ?? "—")
            row("Total fat · carbs · protein", model.label.map {
                "\($0.perServing.amountText("fat_g", value: $0.perServing.fatG, unit: "g")) · \($0.perServing.amountText("carbs_g", value: $0.perServing.carbsG, unit: "g")) · \($0.perServing.amountText("protein_g", value: $0.perServing.proteinG, unit: "g"))"
            } ?? "—")
            row("Dietary fiber", model.label.map {
                $0.perServing.amountLabels["fiber_g"].map { "\($0) g" } ?? fiberText($0.perServing.fiberG)
            } ?? "—")
        }
        .font(.abblFootnote)
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.abblAccent, lineWidth: 2))
        .padding(14)
        .background(
            LinearGradient(colors: [Color.abblAccent.opacity(0.2), Color.abblAccent.opacity(0.05)], startPoint: .topLeading, endPoint: .bottomTrailing),
            in: RoundedRectangle(cornerRadius: 18, style: .continuous)
        )
    }

    private func row(_ title: String, _ value: String) -> some View {
        HStack {
            Text(title)
            Spacer()
            Text(value).monospacedDigit()
        }
    }

    private func nutrientLine(_ title: String, key: String, value: Double, unit: String, assign: @escaping (inout Nutrients, Double) -> Void) -> some View {
        let missing = model.label?.perServing.missingFields.contains(key) == true
        let text = model.label?.perServing.amountText(key, value: value, unit: unit) ?? "—"
        return Group {
            if missing {
                HStack {
                    Text(title).font(.abblCallout)
                    Text("Check")
                        .font(.abblFootnote)
                        .foregroundStyle(Color.abblWarning)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 2)
                        .background(Color.abblWarningSoft, in: Capsule())
                    Spacer()
                    ABStepper(
                        value: Binding(
                            get: { value },
                            set: { newValue in
                                guard var draft = model.label else { return }
                                assign(&draft.perServing, newValue)
                                draft.perServing.missingFields.remove(key)
                                draft.perServing.amountLabels[key] = nil
                                model.label = draft
                            }
                        ),
                        unit: unit == "kcal" ? "kcal" : "g",
                        step: 0.5,
                        decimal: true
                    )
                }
            } else {
                confirmed(title, text)
            }
        }
    }

    private func confirmed(_ title: String, _ value: String) -> some View {
        HStack {
            Text(title).font(.abblCallout)
            Spacer()
            Text("\(value) ✓").font(.abblCallout).monospacedDigit().foregroundStyle(Color.abblDeep)
        }
    }
}

struct BarcodeView: View {
    @EnvironmentObject private var model: AppModel
    @State private var typed = ""
    @State private var scanLine = false

    var body: some View {
        ScreenColumn {
            ABHeader(title: "Scan barcode", subtitle: "Point at a package. USDA is checked first, then Open Food Facts.")
            BarcodeFinder(scanLine: $scanLine) { code in Task { await model.lookupBarcode(code) } }
            if model.barcodeStatus == .missing {
                Text("No food for that barcode.")
                    .font(.abblCallout)
                    .foregroundStyle(Color.abblSecondary)
            }
            if model.barcodeStatus == .found, let food = model.barcodeFood, model.barcodeNutrients() != nil {
                BarcodeFoundCard(food: food)
                ABButton(title: "Add to meal", primary: true) {
                    model.addBarcodeToComposer()
                }
            }
            HStack(spacing: 8) {
                TextField("Type the barcode", text: $typed)
                    .keyboardType(.numberPad)
                    .font(.abblCallout)
                    .padding(10)
                    .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.abblBorder))
                Button {
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    Task { await model.lookupBarcode(typed) }
                } label: {
                    Group {
                        if model.barcodeLooking {
                            ProgressView().tint(Color.abblOnAccent)
                        } else {
                            Text("Look up")
                        }
                    }
                    .font(.abblSubheadline.weight(.medium))
                    .foregroundStyle(Color.abblOnAccent)
                    .padding(.horizontal, 12)
                    .frame(minWidth: 76, minHeight: 40)
                    .background(Color.abblAccent, in: RoundedRectangle(cornerRadius: 10))
                }
                .buttonStyle(PressableButtonStyle())
                .disabled(model.barcodeLooking)
            }
            if let barcodeError = model.barcodeError {
                Text(barcodeError)
                    .font(.abblFootnote)
                    .foregroundStyle(Color.abblWarning)
            }
            if model.demoMode {
                ABChip(title: "Use the sample yogurt cup", small: true) { Task { await model.useSampleBarcode() } }
            }
            ABButton(title: "Not found? Scan the label") { model.logPath.append(LogRoute.label) }
        }
        .onAppear { scanLine = true }
    }

}

struct BarcodeFinder: View {
    @Binding var scanLine: Bool
    var caption = "Point at a barcode"
    var onCode: (String) -> Void

    var body: some View {
        ZStack {
            if DataScannerViewController.isSupported && DataScannerViewController.isAvailable {
                DataScanner(onCode: onCode)
            } else if UIImagePickerController.isSourceTypeAvailable(.camera) {
                BarcodeCamera(onCode: onCode)
            } else {
                HStack(alignment: .center, spacing: 2) {
                    ForEach(Array([2, 1, 3, 1, 2, 1, 1, 3, 2, 1, 2, 3, 1, 1, 2, 1, 3, 2, 1, 2].enumerated()), id: \.offset) { _, width in
                        Rectangle().fill(Color.abblText.opacity(0.75)).frame(width: CGFloat(width) * 2, height: 70)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color.black.opacity(0.88))
            }
            Rectangle()
                .fill(Color.abblAccent)
                .frame(height: 2)
                .padding(.horizontal, 12)
                .offset(y: scanLine ? 54 : -54)
                .animation(.easeInOut(duration: 1.1).repeatForever(autoreverses: true), value: scanLine)
        }
        .frame(height: 190)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(alignment: .bottom) {
            Text(caption)
                .font(.abblFootnote)
                .foregroundStyle(Color.white.opacity(0.9))
                .padding(.bottom, 8)
        }
    }
}

struct BarcodeScanSheet: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    var onDone: () -> Void
    @State private var scanLine = false
    @State private var scannerID = 0
    @State private var typed = ""

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                SheetHeader(title: "Scan barcode", onDone: finish)
                BarcodeFinder(scanLine: $scanLine, caption: model.barcodeStatus == .found ? "Found it" : "Point at a barcode") { code in
                    Task { await model.lookupBarcode(code) }
                }
                    .id(scannerID)
                if model.barcodeStatus == .found, let food = model.barcodeFood, model.barcodeNutrients() != nil {
                    BarcodeFoundCard(food: food)
                    ABButton(title: "Add to meal", primary: true) { add(again: false) }
                    ABButton(title: "Add and scan another") { add(again: true) }
                } else {
                    Text(model.barcodeStatus == .missing ? "No food for that barcode. Scanned foods are added exactly, with no AI." : "Scanned foods are added exactly, with no AI.")
                        .font(.abblFootnote)
                        .foregroundStyle(Color.abblSecondary)
                        .frame(maxWidth: .infinity)
                        .multilineTextAlignment(.center)
                }
                if model.barcodeLooking { ProgressView().frame(maxWidth: .infinity) }
                HStack(spacing: 8) {
                    TextField("Type the barcode", text: $typed)
                        .keyboardType(.numberPad)
                        .font(.abblCallout)
                        .padding(10)
                        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.abblBorder))
                    Button {
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        Task { await model.lookupBarcode(typed) }
                    } label: {
                        Text("Look up")
                            .font(.abblSubheadline.weight(.medium))
                            .foregroundStyle(Color.abblOnAccent)
                            .padding(.horizontal, 12)
                            .frame(minWidth: 76, minHeight: 44)
                            .background(Color.abblAccent, in: RoundedRectangle(cornerRadius: 10))
                    }
                    .buttonStyle(PressableButtonStyle())
                    .disabled(model.barcodeLooking)
                }
                if let barcodeError = model.barcodeError {
                    Text(barcodeError)
                        .font(.abblFootnote)
                        .foregroundStyle(Color.abblWarning)
                }
                if model.demoMode {
                    Button("Use the sample yogurt cup") { Task { await model.useSampleBarcode() } }
                        .font(.abblFootnote.weight(.medium))
                        .foregroundStyle(Color.abblAccent)
                        .frame(minHeight: 44)
                }
                Button("Can't scan it? Scan the label") { model.logPath.append(LogRoute.label); finish() }
                    .font(.abblFootnote)
                    .foregroundStyle(Color.abblAccent)
                    .frame(minHeight: 44)
                ThisMealStrip()
            }
            .padding(.bottom, 12)
        }
        .onAppear { scanLine = true }
    }

    private func add(again: Bool) {
        model.addBarcodeToComposer(dismissPath: false)
        if again {
            model.prepareAnotherScan()
            scannerID += 1
            scanLine = false
            scanLine = true
        } else {
            finish()
        }
    }

    private func finish() {
        onDone()
        dismiss()
    }

}

struct BarcodeFoundCard: View {
    @EnvironmentObject private var model: AppModel
    var food: FoodHit
    @State private var gramText = ""

    private var reading: BarcodeReading {
        model.barcodeReading ?? BarcodeReading.resolve(food)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(food.displayName)
                    .font(.abblCallout)
                    .foregroundStyle(Color.abblText)
                    .frame(maxWidth: .infinity, alignment: .leading)
                CertaintyTag(exact: true)
            }
            Text("Found · \(food.sourceLabel)")
                .font(.abblFootnote)
                .foregroundStyle(Color.abblSecondary)
            if let label = reading.labelText, !label.isEmpty {
                Text("Label: \(label)")
                    .font(.abblFootnote)
                    .foregroundStyle(Color.abblText)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let each = reading.servingGrams {
                Text("1 serving = \(formatAmount(each)) g")
                    .font(.abblFootnote)
                    .foregroundStyle(Color.abblSecondary)
            }
            if let warning = reading.warning {
                Text(warning)
                    .font(.abblFootnote)
                    .foregroundStyle(Color.abblWarning)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                amountStepper
                Spacer(minLength: 8)
                if let nutrients = model.barcodeNutrients() {
                    Text("\(formatInt(nutrients.kcal)) kcal")
                        .font(.abblTitle2.weight(.light))
                        .monospacedDigit()
                        .foregroundStyle(Color.abblText)
                }
            }
            ChipFlow(titles: [("serving", "serving"), ("g", "g"), ("oz", "oz")], selected: model.barcodeUnit) {
                model.syncBarcodeUnit($0)
            }
            servingEditor
            if let nutrients = model.barcodeNutrients() {
                Text(macroLine(nutrients))
                    .font(.abblFootnote)
                    .monospacedDigit()
                    .foregroundStyle(Color.abblSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.abblCard, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .onAppear {
            if gramText.isEmpty, let grams = reading.servingGrams {
                gramText = formatAmount(grams)
            }
        }
    }

    @ViewBuilder private var amountStepper: some View {
        if model.barcodeUnit == "oz" {
            ABStepper(
                value: Binding(
                    get: { model.barcodeGrams / 28.35 },
                    set: { model.barcodeGrams = $0 * 28.35 }
                ),
                unit: "oz",
                step: 0.5,
                min: 0.25,
                decimal: true
            )
        } else if model.barcodeUnit == "g" {
            ABStepper(value: $model.barcodeGrams, unit: "g", step: 1, min: 1, decimal: false)
        } else {
            ABStepper(value: $model.barcodeServings, unit: "serving", step: 0.5, min: 0.5, decimal: true)
        }
    }

    private var servingEditor: some View {
        HStack(spacing: 8) {
            Text("Serving weight")
                .font(.abblFootnote)
                .foregroundStyle(Color.abblSecondary)
            TextField("grams", text: $gramText)
                .keyboardType(.decimalPad)
                .font(.abblCallout)
                .monospacedDigit()
                .multilineTextAlignment(.trailing)
                .padding(.horizontal, 10)
                .frame(minWidth: 72, minHeight: 44)
                .background(Color.abblBackground, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .onSubmit(commitGrams)
            Text("g")
                .font(.abblFootnote)
                .foregroundStyle(Color.abblSecondary)
        }
        .onChange(of: gramText) { _, _ in commitGrams() }
    }

    private func commitGrams() {
        let cleaned = gramText.replacingOccurrences(of: ",", with: "")
        guard let grams = Double(cleaned), grams > 0 else { return }
        model.setBarcodeServingGrams(grams)
    }

    private func macroLine(_ nutrients: Nutrients) -> String {
        let fiber = nutrients.fiberG.map { "\(formatAmount($0)) g" } ?? "not listed"
        return "P \(formatAmount(nutrients.proteinG)) · C \(formatAmount(nutrients.carbsG)) · F \(formatAmount(nutrients.fatG)) · Fiber \(fiber)"
    }
}

struct DataScanner: UIViewControllerRepresentable {
    var onCode: (String) -> Void

    func makeUIViewController(context: Context) -> DataScannerViewController {
        let controller = DataScannerViewController(
            recognizedDataTypes: [.barcode(symbologies: [.ean13, .ean8, .upce, .code128, .code39])],
            qualityLevel: .balanced,
            recognizesMultipleItems: false,
            isHighFrameRateTrackingEnabled: false,
            isPinchToZoomEnabled: true,
            isGuidanceEnabled: true,
            isHighlightingEnabled: true
        )
        controller.delegate = context.coordinator
        try? controller.startScanning()
        return controller
    }

    func updateUIViewController(_ uiViewController: DataScannerViewController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(onCode: onCode) }

    final class Coordinator: NSObject, DataScannerViewControllerDelegate {
        var onCode: (String) -> Void
        private var sent = false
        init(onCode: @escaping (String) -> Void) { self.onCode = onCode }
        func dataScanner(_ dataScanner: DataScannerViewController, didAdd addedItems: [RecognizedItem], allItems: [RecognizedItem]) {
            guard !sent else { return }
            for item in addedItems {
                if case let .barcode(barcode) = item, let value = barcode.payloadStringValue {
                    sent = true
                    dataScanner.stopScanning()
                    onCode(value)
                    return
                }
            }
        }
    }
}

struct BarcodeCamera: UIViewControllerRepresentable {
    var onCode: (String) -> Void

    func makeUIViewController(context: Context) -> ScannerController {
        let controller = ScannerController()
        controller.onCode = onCode
        return controller
    }

    func updateUIViewController(_ uiViewController: ScannerController, context: Context) {}

    final class ScannerController: UIViewController, AVCaptureMetadataOutputObjectsDelegate {
        var onCode: ((String) -> Void)?
        private let session = AVCaptureSession()
        private var sent = false

        override func viewDidLoad() {
            super.viewDidLoad()
            guard let device = AVCaptureDevice.default(for: .video),
                  let input = try? AVCaptureDeviceInput(device: device),
                  session.canAddInput(input) else { return }
            session.addInput(input)
            let output = AVCaptureMetadataOutput()
            guard session.canAddOutput(output) else { return }
            session.addOutput(output)
            output.setMetadataObjectsDelegate(self, queue: DispatchQueue.main)
            output.metadataObjectTypes = [.ean13, .ean8, .upce, .code128, .code39]
            let preview = AVCaptureVideoPreviewLayer(session: session)
            preview.videoGravity = .resizeAspectFill
            preview.frame = view.bounds
            view.layer.addSublayer(preview)
            DispatchQueue.global(qos: .userInitiated).async { [session] in session.startRunning() }
        }

        override func viewDidLayoutSubviews() {
            super.viewDidLayoutSubviews()
            (view.layer.sublayers?.first as? AVCaptureVideoPreviewLayer)?.frame = view.bounds
        }

        override func viewWillDisappear(_ animated: Bool) {
            super.viewWillDisappear(animated)
            if session.isRunning { session.stopRunning() }
        }

        func metadataOutput(_ output: AVCaptureMetadataOutput, didOutput metadataObjects: [AVMetadataObject], from connection: AVCaptureConnection) {
            guard !sent, let code = metadataObjects.compactMap({ $0 as? AVMetadataMachineReadableCodeObject }).first?.stringValue else { return }
            sent = true
            session.stopRunning()
            onCode?(code)
        }
    }
}
