import SwiftUI
import UIKit

extension Color {
    static let abblBackground = Color.dynamic(light: 0xFBF8F1, dark: 0x161B17)
    static let abblCard = Color.dynamic(light: 0xFFFFFF, dark: 0x222923)
    static let abblText = Color.dynamic(light: 0x2A2B25, dark: 0xEEF0E8)
    // 4.5:1 or better on both the page and the card, in light and dark.
    static let abblSecondary = Color.dynamic(light: 0x5C564E, dark: 0xC9C2B6)
    static let abblTertiary = Color.dynamic(light: 0x6A645C, dark: 0xA39B90)
    static let abblAccent = Color.dynamic(light: 0x36644D, dark: 0x8FBC9B)
    static let abblDeep = Color.dynamic(light: 0x46705A, dark: 0xA9D0B5)
    static let abblTrack = Color.dynamic(light: 0xDDD6C6, dark: 0x33403A)
    static let abblBorder = Color.dynamic(light: 0xD9D2C2, dark: 0x3A453F)
    static let abblOnAccent = Color.dynamic(light: 0xFFFFFF, dark: 0x10201A)
    static let abblWarning = Color.dynamic(light: 0x8A5A12, dark: 0xE2B15A)
    static let abblWarningSoft = Color.dynamic(light: 0xF4E6CF, dark: 0x3A2E1C)

    static let abblAccentSoft = Color(
        uiColor: UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor(hex: 0x8FBC9B, alpha: 0.18)
                : UIColor(hex: 0x36644D, alpha: 0.14)
        }
    )

    static func dynamic(light: UInt32, dark: UInt32) -> Color {
        Color(uiColor: UIColor { traits in
            UIColor(hex: traits.userInterfaceStyle == .dark ? dark : light)
        })
    }

    init(hex: UInt32) {
        self.init(uiColor: UIColor(hex: hex))
    }
}

extension Font {
    /// Dynamic Type styles. Point size follows the phone's text setting.
    static let abblLargeTitle = Font.largeTitle
    static let abblTitle = Font.title
    static let abblTitle2 = Font.title2
    static let abblTitle3 = Font.title3
    static let abblBody = Font.body
    static let abblCallout = Font.callout
    static let abblSubheadline = Font.subheadline
    static let abblFootnote = Font.footnote
}

extension UIColor {
    convenience init(hex: UInt32, alpha: CGFloat = 1) {
        let red = CGFloat((hex >> 16) & 0xFF) / 255
        let green = CGFloat((hex >> 8) & 0xFF) / 255
        let blue = CGFloat(hex & 0xFF) / 255
        self.init(red: red, green: green, blue: blue, alpha: alpha)
    }
}

struct ABCard<Content: View>: View {
    var content: Content
    init(@ViewBuilder content: () -> Content) { self.content = content() }
    var body: some View {
        VStack(alignment: .leading, spacing: 12) { content }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.abblCard, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }
}

struct ABCaption: View {
    var text: String
    var body: some View {
        Text(text.uppercased())
            .font(.abblFootnote.weight(.regular))
            .tracking(0.8)
            .foregroundStyle(Color.abblTertiary)
    }
}

struct ABHeader: View {
    var title: String
    var subtitle: String?
    var onBack: (() -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let onBack {
                Button(action: onBack) {
                    Image(systemName: "chevron.backward")
                        .font(.abblCallout.weight(.semibold))
                        .foregroundStyle(Color.abblText)
                        .frame(width: 44, height: 44)
                        .background(Color.abblTrack, in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Back")
            }
            Text(title)
                .font(.abblTitle.weight(.light))
                .foregroundStyle(Color.abblText)
            if let subtitle {
                Text(subtitle)
                    .font(.abblSubheadline)
                    .foregroundStyle(Color.abblSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct ABButton: View {
    var title: String
    var primary = false
    var busy = false
    var action: () -> Void

    var body: some View {
        Button {
            guard !busy else { return }
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            action()
        } label: {
            HStack(spacing: 8) {
                if busy {
                    ProgressView()
                        .tint(primary ? Color.abblOnAccent : Color.abblText)
                }
                Text(title)
                    .font(.abblCallout.weight(.medium))
            }
            .frame(maxWidth: .infinity, minHeight: 44)
            .padding(.vertical, 8)
            .padding(.horizontal, 14)
            .background(primary ? Color.abblAccent : Color.abblTrack, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .foregroundStyle(primary ? Color.abblOnAccent : Color.abblText)
        }
        .buttonStyle(PressableButtonStyle())
        .disabled(busy)
    }
}

struct PressableButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.72 : 1)
            .scaleEffect(configuration.isPressed ? 0.985 : 1)
    }
}

struct ABChip: View {
    var title: String
    var selected = false
    var small = false
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font((small ? Font.abblFootnote : Font.abblSubheadline).weight(selected ? .medium : .regular))
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, small ? 12 : 16)
                .frame(minWidth: 44, minHeight: 44)
                .foregroundStyle(selected ? Color.abblDeep : Color.abblText)
                .background(selected ? Color.abblAccentSoft : Color.clear, in: Capsule())
                .overlay(Capsule().stroke(selected ? Color.abblAccent : Color.abblBorder, lineWidth: 1))
        }
        .buttonStyle(.plain)
        .contentShape(Capsule())
    }
}

struct ABSwitch: View {
    @Binding var isOn: Bool

    var body: some View {
        Toggle(isOn: $isOn) { EmptyView() }
            .labelsHidden()
            .tint(Color.abblAccent)
            .frame(minWidth: 44, minHeight: 44)
            .contentShape(Rectangle())
    }
}

struct ABStepper: View {
    @Binding var value: Double
    var unit: String = ""
    var step: Double
    var min: Double = 0
    var max: Double = 100_000
    var decimal: Bool? = nil
    @State private var session = StepperSession()

    private var usesDecimal: Bool {
        if let decimal { return decimal }
        return step.truncatingRemainder(dividingBy: 1) != 0
    }

    var body: some View {
        HStack(spacing: 8) {
            square("−") { nudge(-step) }
            StepperNumber(value: $value, min: min, max: max, decimal: usesDecimal, session: session)
            if !unit.isEmpty {
                Text(unit)
                    .font(.abblCallout)
                    .foregroundStyle(Color.abblText)
                    .lineLimit(1)
                    .fixedSize()
            }
            square("+") { nudge(step) }
        }
        .fixedSize(horizontal: true, vertical: false)
    }

    private func nudge(_ delta: Double) {
        session.commit()
        value = clamp(value + delta)
    }

    private func clamp(_ next: Double) -> Double {
        Swift.min(max, Swift.max(min, (next * 100).rounded() / 100))
    }

    private func square(_ title: String, action: @escaping () -> Void) -> some View {
        Button(title, action: action)
            .font(.abblBody)
            .frame(width: 44, height: 44)
            .background(Color.abblTrack, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .foregroundStyle(Color.abblText)
            .buttonStyle(.plain)
            .contentShape(Rectangle())
    }
}

/// Feet and inches for the US height control. Stored value stays centimeters.
struct USHeightStepper: View {
    @Binding var centimeters: Double
    var minCm: Double = 120
    var maxCm: Double = 220
    @State private var feetSession = StepperSession()
    @State private var inchSession = StepperSession()

    private var totalInches: Int { BodyUnits.inches(fromCentimeters: centimeters) }

    var body: some View {
        let feet = totalInches / 12
        let inches = totalInches % 12
        HStack(spacing: 6) {
            square("−") { nudge(-1) }
            StepperNumber(
                value: Binding(get: { Double(totalInches / 12) }, set: { apply(Int($0.rounded()) * 12 + (totalInches % 12)) }),
                min: 0,
                max: 8,
                decimal: false,
                session: feetSession
            )
            Text("ft").font(.abblCallout).foregroundStyle(Color.abblText).lineLimit(1).fixedSize()
            StepperNumber(
                value: Binding(get: { Double(totalInches % 12) }, set: { apply((totalInches / 12) * 12 + Int($0.rounded())) }),
                min: 0,
                max: 11,
                decimal: false,
                session: inchSession
            )
            Text("in").font(.abblCallout).foregroundStyle(Color.abblText).lineLimit(1).fixedSize()
            square("+") { nudge(1) }
        }
        .fixedSize(horizontal: true, vertical: false)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Height \(feet) feet \(inches) inches")
    }

    private func nudge(_ delta: Int) {
        feetSession.commit()
        inchSession.commit()
        apply(BodyUnits.inches(fromCentimeters: centimeters) + delta)
    }

    private func apply(_ inches: Int) {
        let cm = BodyUnits.centimeters(fromInches: inches)
        centimeters = min(maxCm, max(minCm, cm))
    }

    private func square(_ title: String, action: @escaping () -> Void) -> some View {
        Button(title, action: action)
            .font(.abblBody)
            .frame(width: 44, height: 44)
            .background(Color.abblTrack, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .foregroundStyle(Color.abblText)
            .buttonStyle(.plain)
            .contentShape(Rectangle())
    }
}

final class StepperSession {
    var commit: () -> Void = {}
}

private struct StepperNumber: View {
    @Binding var value: Double
    var min: Double
    var max: Double
    var decimal: Bool
    var session: StepperSession
    @State private var editing = false
    @State private var draft = ""

    var body: some View {
        Group {
            if editing {
                PadField(text: $draft, decimal: decimal, onDone: commit)
                    .frame(width: Swift.max(44, CGFloat(Swift.max(draft.count, 2)) * 12), height: 44)
            } else {
                Button(Self.format(value)) { begin() }
                    .buttonStyle(.plain)
                    .font(.abblCallout)
                    .monospacedDigit()
                    .foregroundStyle(Color.abblText)
                    .lineLimit(1)
                    .fixedSize()
                    .frame(minWidth: 44, minHeight: 44)
            }
        }
        .onAppear { session.commit = { if editing { commit() } } }
        .onDisappear { session.commit = {} }
    }

    private func begin() {
        draft = Self.editText(value)
        editing = true
    }

    private func commit() {
        if let parsed = Self.parse(draft) {
            value = Swift.min(self.max, Swift.max(self.min, (parsed * 100).rounded() / 100))
        }
        editing = false
    }

    static func format(_ value: Double) -> String {
        let shown = (value * 100).rounded() / 100
        if shown == shown.rounded() { return formatInt(shown) }
        return String(format: "%g", shown)
    }

    /// Digits for the keypad. Grouping separators stay on the closed value only.
    static func editText(_ value: Double) -> String {
        let shown = (value * 100).rounded() / 100
        return shown == shown.rounded() ? String(Int(shown)) : String(format: "%g", shown)
    }

    static func parse(_ text: String) -> Double? {
        let cleaned = text.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: ".")
        guard !cleaned.isEmpty else { return nil }
        return Double(cleaned)
    }
}

private struct PadField: UIViewRepresentable {
    @Binding var text: String
    var decimal: Bool
    var onDone: () -> Void

    func makeUIView(context: Context) -> UITextField {
        let field = UITextField()
        field.keyboardType = decimal ? .decimalPad : .numberPad
        field.textAlignment = .center
        field.font = UIFont.preferredFont(forTextStyle: .callout)
        field.adjustsFontForContentSizeCategory = true
        field.delegate = context.coordinator
        field.addTarget(context.coordinator, action: #selector(Coordinator.changed), for: .editingChanged)
        let bar = UIToolbar()
        let done = UIBarButtonItem(title: "Done", style: .done, target: context.coordinator, action: #selector(Coordinator.done))
        bar.items = [UIBarButtonItem(barButtonSystemItem: .flexibleSpace, target: nil, action: nil), done]
        bar.sizeToFit()
        field.inputAccessoryView = bar
        return field
    }

    func updateUIView(_ field: UITextField, context: Context) {
        context.coordinator.parent = self
        if field.text != text { field.text = text }
        if !context.coordinator.didFocus {
            context.coordinator.didFocus = true
            DispatchQueue.main.async { field.becomeFirstResponder() }
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    final class Coordinator: NSObject, UITextFieldDelegate {
        var parent: PadField
        var didFocus = false
        init(_ parent: PadField) { self.parent = parent }

        @objc func changed(_ field: UITextField) { parent.text = field.text ?? "" }

        @objc func done() {
            parent.onDone()
            UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
        }

        func textField(_ textField: UITextField, shouldChangeCharactersIn range: NSRange, replacementString string: String) -> Bool {
            let allowed = parent.decimal
                ? CharacterSet(charactersIn: "0123456789.,")
                : CharacterSet(charactersIn: "0123456789")
            return string.unicodeScalars.allSatisfy { allowed.contains($0) }
        }
    }
}

struct ChipFlow: View {
    var titles: [(String, String)]
    var selected: String
    var small = false
    var onSelect: (String) -> Void

    var body: some View {
        FlowLayout(spacing: 6) {
            ForEach(titles, id: \.0) { item in
                ABChip(title: item.1, selected: selected == item.0, small: small) { onSelect(item.0) }
            }
        }
    }
}

struct FlowLayout: Layout {
    var spacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? 320
        var x: CGFloat = 0
        var y: CGFloat = 0
        var rowHeight: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x + size.width > width, x > 0 {
                x = 0
                y += rowHeight + spacing
                rowHeight = 0
            }
            rowHeight = max(rowHeight, size.height)
            x += size.width + spacing
        }
        return CGSize(width: width, height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX
        var y = bounds.minY
        var rowHeight: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x + size.width > bounds.maxX, x > bounds.minX {
                x = bounds.minX
                y += rowHeight + spacing
                rowHeight = 0
            }
            view.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            rowHeight = max(rowHeight, size.height)
            x += size.width + spacing
        }
    }
}

struct MacroRow: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    var nutrients: Nutrients

    var body: some View {
        if dynamicTypeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: 8) { cells }
        } else {
            HStack(spacing: 6) { cells }
        }
    }

    @ViewBuilder private var cells: some View {
        cell("Protein", "\(formatInt(nutrients.proteinG)) g", fiber: false)
        cell("Carbs", "\(formatInt(nutrients.carbsG)) g", fiber: false)
        cell("Fat", "\(formatInt(nutrients.fatG)) g", fiber: false)
        cell("Fiber", nutrients.fiberG == nil ? "not listed" : "\(formatGrams(nutrients.fiberG ?? 0)) g", fiber: true)
    }

    private func cell(_ title: String, _ value: String, fiber: Bool) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(value)
                .font(.abblBody.weight(.light))
                .monospacedDigit()
                .foregroundStyle(fiber ? Color.abblDeep : Color.abblText)
                .lineLimit(1)
                .fixedSize()
            Text(title)
                .font(.abblFootnote)
                .foregroundStyle(Color.abblTertiary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct CalorieRing: View {
    var eaten: Double
    var goal: Double

    private var progress: Double { goal > 0 ? min(1, eaten / goal) : 0 }
    private var left: Double { goal - eaten }

    var body: some View {
        ZStack {
            Circle().stroke(Color.abblTrack, lineWidth: 7)
            Circle()
                .trim(from: 0, to: progress)
                .stroke(Color.abblAccent, style: StrokeStyle(lineWidth: 7, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(.easeInOut(duration: 0.7), value: progress)
            VStack(spacing: 0) {
                Text(formatInt(abs(left)))
                    .font(.abblTitle.weight(.light))
                    .monospacedDigit()
                    .foregroundStyle(Color.abblText)
                    .lineLimit(1)
                    .minimumScaleFactor(0.4)
                Text(left >= 0 ? "kcal left" : "kcal over")
                    .font(.abblFootnote)
                    .foregroundStyle(Color.abblSecondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.4)
            }
            .padding(.horizontal, 18)
        }
        .padding(12)
        .frame(width: 132, height: 132)
    }
}

struct MacroMeter: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    var label: String
    var value: Double?
    var goal: Double
    var unit: String
    var fiber = false
    var celebrate = false
    var unknown = false

    private var shown: Double { value ?? 0 }
    private var hit: Bool { fiber && celebrate && goal > 0 && shown >= goal }
    private var fraction: Double { goal > 0 ? min(1, shown / goal) : 0 }

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            if dynamicTypeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 2) {
                    meterName
                    meterValue
                        .lineLimit(1)
                        .minimumScaleFactor(0.5)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            } else {
                HStack {
                    meterName
                    Spacer()
                    meterValue
                }
            }
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.abblTrack)
                    Capsule()
                        .fill(Color.abblAccent)
                        .frame(width: max(0, geo.size.width * fraction))
                }
            }
            .frame(height: 5)
            .overlay(alignment: .topTrailing) {
                if hit { LeafBurst() }
            }
        }
    }

    private var meterName: some View {
        HStack(spacing: 6) {
            Text(label).font(.abblSubheadline).foregroundStyle(Color.abblText)
            if hit {
                Text("Goal hit")
                    .font(.abblFootnote)
                    .foregroundStyle(Color.abblDeep)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 2)
                    .background(Color.abblAccentSoft, in: Capsule())
            }
        }
    }

    private var meterValue: some View {
        Text(valueText)
            .font(.abblSubheadline)
            .monospacedDigit()
            .foregroundStyle(Color.abblSecondary)
    }

    private var valueText: String {
        if unknown || value == nil { return unknown ? "—" : "not listed" }
        let amount = fiber ? formatGrams(shown) : formatInt(shown)
        return "\(amount) / \(formatInt(goal)) \(unit)"
    }
}

struct LeafBurst: View {
    @State private var rise = false

    var body: some View {
        ZStack {
            leaf("🌿", x: 0)
            leaf("🌱", x: -18)
            leaf("🍃", x: -34)
        }
        .frame(width: 50, height: 20)
        .allowsHitTesting(false)
        .onAppear { rise = true }
    }

    private func leaf(_ symbol: String, x: CGFloat) -> some View {
        Text(symbol)
            .font(.abblSubheadline)
            .offset(x: x, y: rise ? -28 : -6)
            .opacity(rise ? 0 : 1)
            .animation(.easeOut(duration: 1.6), value: rise)
    }
}

struct MealChips: View {
    @Binding var slot: MealSlot

    var body: some View {
        FlowLayout(spacing: 6) {
            ForEach(MealSlot.allCases) { item in
                ABChip(title: item.title, selected: slot == item, small: true) { slot = item }
            }
        }
    }
}

/// Grams, calories, then carbs, fat, protein, and fiber. Unknown values say "not listed", never 0.
struct MacroDetailLine: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    var grams: Double? = nil
    var nutrients: Nutrients
    var missing: Set<String> = []
    var fiberUnknown = false

    private struct Piece: Identifiable {
        var id: String
        var text: String
        var spoken: String
    }

    var body: some View {
        let parts = pieces
        Group {
            if dynamicTypeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(parts) { part in
                        label(part.text)
                            .lineLimit(1)
                            .minimumScaleFactor(0.5)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            } else {
                FlowLayout(spacing: 4) {
                    ForEach(Array(parts.enumerated()), id: \.element.id) { index, part in
                        label(index == parts.count - 1 ? part.text : "\(part.text) ·")
                            .lineLimit(1)
                            .fixedSize()
                    }
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(parts.map(\.spoken).joined(separator: ", "))
    }

    private func label(_ text: String) -> some View {
        Text(text)
            .font(.abblFootnote)
            .monospacedDigit()
            .foregroundStyle(Color.abblTertiary)
    }

    private var pieces: [Piece] {
        var rows: [Piece] = []
        if let grams {
            let shown = formatInt(grams)
            rows.append(Piece(id: "grams", text: "\(shown) g", spoken: "\(shown) grams"))
        }
        rows.append(amount("kcal", title: "kcal", name: "kilocalories", value: nutrients.kcal, unit: ""))
        rows.append(amount("carbs_g", title: "C", name: "carbs", value: nutrients.carbsG, unit: "grams"))
        rows.append(amount("fat_g", title: "F", name: "fat", value: nutrients.fatG, unit: "grams"))
        rows.append(amount("protein_g", title: "P", name: "protein", value: nutrients.proteinG, unit: "grams"))
        if fiberUnknown && (nutrients.fiberG == nil || nutrients.fiberG == 0) {
            rows.append(Piece(id: "fiber_g", text: "Fi —", spoken: "fiber not known"))
        } else if nutrients.fiberG == nil || missing.contains("fiber_g") {
            rows.append(Piece(id: "fiber_g", text: "Fi not listed", spoken: "fiber not listed"))
        } else {
            let shown = formatGrams(nutrients.fiberG ?? 0)
            rows.append(Piece(id: "fiber_g", text: "Fi \(shown)", spoken: "fiber \(shown) grams"))
        }
        return rows
    }

    private func amount(_ key: String, title: String, name: String, value: Double, unit: String) -> Piece {
        if missing.contains(key) {
            let text = title == "kcal" ? "kcal not listed" : "\(title) not listed"
            return Piece(id: key, text: text, spoken: "\(name) not listed")
        }
        let shown = title == "kcal" ? formatInt(value) : formatAmount(value)
        let text = title == "kcal" ? "\(shown) kcal" : "\(title) \(shown)"
        let spoken = unit.isEmpty ? "\(shown) \(name)" : "\(name) \(shown) \(unit)"
        return Piece(id: key, text: text, spoken: spoken)
    }
}

struct IngredientEditor: View {
    @Binding var item: DraftIngredient
    var preferred: FoodUnit
    var stepOverride: Double?
    var onRemove: (() -> Void)?
    var onSwap: ((IngredientAlt) -> Void)?

    private var unit: FoodUnit {
        let chosen = item.unit ?? preferred
        return item.measure.availableUnits.contains(chosen) ? chosen : .grams
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                FoodMark(name: item.name)
                Text(item.name)
                    .font(.abblCallout)
                    .foregroundStyle(Color.abblText)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if let confidence = item.confidence {
                    Text(item.needsCheck ? "Check" : "\(Int((confidence * 100).rounded()))%")
                        .font(.abblFootnote)
                        .monospacedDigit()
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(item.needsCheck ? Color.abblWarningSoft : Color.abblTrack, in: Capsule())
                        .foregroundStyle(item.needsCheck ? Color.abblWarning : Color.abblSecondary)
                }
                if let onRemove {
                    Button(action: onRemove) {
                        Text("×")
                            .font(.abblTitle3)
                            .foregroundStyle(Color.abblTertiary)
                            .frame(minWidth: 44, minHeight: 44)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Remove")
                }
            }
            HStack(spacing: 8) {
                ABStepper(
                    value: Binding(
                        get: { item.grams / item.measure.grams(per: unit) },
                        set: {
                        item.grams = max(0, $0 * item.measure.grams(per: unit))
                        if item.grams > 0 { item.amountIssue = nil }
                    }
                    ),
                    step: stepOverride ?? unit.step(grams: item.grams)
                )
                Menu {
                    ForEach(item.measure.availableUnits) { option in
                        Button(option.label) { item.unit = option }
                    }
                } label: {
                    Text(unit.label)
                        .font(.abblFootnote)
                        .padding(.horizontal, 10)
                        .frame(minWidth: 44, minHeight: 44)
                        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.abblBorder))
                        .foregroundStyle(Color.abblText)
                }
            }
            if item.nutritionMissing {
                Text("Nutrition missing")
                    .font(.abblCallout)
                    .foregroundStyle(Color.abblWarning)
                Text("No calories or macros came back for this estimate.")
                    .font(.abblFootnote)
                    .foregroundStyle(Color.abblSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                MacroDetailLine(
                    grams: item.grams,
                    nutrients: item.nutrients,
                    missing: item.basis.missingFields
                )
            }
            if let amountIssue = item.amountIssue {
                Text(amountIssue)
                    .font(.abblFootnote)
                    .foregroundStyle(Color.abblWarning)
            }
            if item.needsCheck, !item.alternatives.isEmpty {
                HStack(spacing: 6) {
                    Text("Swap for").font(.abblFootnote).foregroundStyle(Color.abblTertiary)
                    ForEach(item.alternatives) { alt in
                        ABChip(title: alt.name, small: true) { onSwap?(alt) }
                    }
                }
            }
        }
        .padding(10)
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .stroke(item.needsCheck || item.amountIssue != nil ? Color.abblWarning : Color.abblBorder.opacity(0.7), lineWidth: 1)
        )
    }
}

struct TargetEditor: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Binding var targets: Nutrients
    /// Me shows values until Edit. Onboarding always passes the steppers.
    var editing = true

    var body: some View {
        ABCard {
            if editing {
                row("Calories", unit: "kcal", step: 50, key: \.kcal)
                row("Protein", unit: "g", step: 5, key: \.proteinG)
                row("Carbs", unit: "g", step: 5, key: \.carbsG)
                row("Fat", unit: "g", step: 5, key: \.fatG)
                fiberRow
            } else {
                readOnly("Calories", value: targets.kcal, unit: "kcal")
                readOnly("Protein", value: targets.proteinG, unit: "g")
                readOnly("Carbs", value: targets.carbsG, unit: "g")
                readOnly("Fat", value: targets.fatG, unit: "g")
                readOnly("Fiber", value: targets.fiberG ?? 0, unit: "g")
            }
            Text("Fiber is suggested at 14 g per 1,000 kcal.")
                .font(.abblFootnote)
                .foregroundStyle(Color.abblTertiary)
        }
    }

    private func readOnly(_ title: String, value: Double, unit: String) -> some View {
        let label = Text(title)
            .font(.abblCallout)
            .foregroundStyle(Color.abblText)
        let amount = Text("\(formatInt(value)) \(unit)")
            .font(.abblCallout)
            .monospacedDigit()
            .foregroundStyle(Color.abblText)
        return Group {
            if dynamicTypeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 2) {
                    label.fixedSize(horizontal: false, vertical: true)
                    amount
                        .lineLimit(1)
                        .minimumScaleFactor(0.5)
                }
            } else {
                HStack {
                    label
                    Spacer(minLength: 8)
                    amount.lineLimit(1)
                }
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(title), \(Int(value.rounded())) \(unit == "kcal" ? "kilocalories" : "grams")")
    }

    private func row(_ title: String, unit: String, step: Double, key: WritableKeyPath<Nutrients, Double>) -> some View {
        targetRow(title) {
            ABStepper(value: Binding(get: { targets[keyPath: key] }, set: { targets[keyPath: key] = $0 }), unit: unit, step: step)
        }
    }

    private var fiberRow: some View {
        targetRow("Fiber") {
            ABStepper(
                value: Binding(get: { targets.fiberG ?? 0 }, set: { targets.fiberG = $0 }),
                unit: "g",
                step: 1
            )
        }
    }

    private func targetRow<Control: View>(_ title: String, @ViewBuilder control: () -> Control) -> some View {
        let label = Text(title).font(.abblCallout).fixedSize(horizontal: false, vertical: true)
        let stepper = control()
        return ViewThatFits(in: .horizontal) {
            HStack {
                label
                Spacer(minLength: 8)
                stepper
            }
            VStack(alignment: .leading, spacing: 8) {
                label
                stepper
            }
        }
    }
}

struct ABTabBar: View {
    var selected: Tab
    var onSelect: (Tab) -> Void = { _ in }

    var body: some View {
        VStack(spacing: 0) {
            Rectangle().fill(Color.abblBorder.opacity(0.7)).frame(height: 1)
            HStack(spacing: 0) {
                ForEach(Tab.allCases) { tab in
                    let on = tab == selected
                    Button { onSelect(tab) } label: {
                        VStack(spacing: 4) {
                            Image(systemName: tab.symbol)
                                .font(.abblTitle2.weight(.light))
                            Text(tab.title)
                                .font(.abblFootnote.weight(on ? .medium : .regular))
                                .lineLimit(1)
                        }
                        .dynamicTypeSize(...DynamicTypeSize.xLarge)
                        .foregroundStyle(on ? Color.abblAccent : Color.abblTertiary)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .padding(.top, 8)
                        .padding(.bottom, 12)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(tab.title)
                    .accessibilityAddTraits(on ? .isSelected : [])
                    .accessibilityShowsLargeContentViewer {
                        Image(systemName: tab.symbol)
                        Text(tab.title)
                    }
                }
            }
            .background(Color.abblBackground)
        }
    }
}

struct TrackedScroll<Content: View>: View {
    var tab: Tab
    var scrollTo: String? = nil
    @ViewBuilder var content: () -> Content

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    GeometryReader { geo in
                        Color.clear.preference(
                            key: ScrollOffsetKey.self,
                            value: [tab: max(0, -geo.frame(in: .named(tab.rawValue)).minY)]
                        )
                    }
                    .frame(height: 0)
                    content()
                }
                .padding(.horizontal, 18)
                .padding(.top, 8)
                .padding(.bottom, 28)
                .frame(maxWidth: .infinity, alignment: .leading)
                .simultaneousGesture(TapGesture().onEnded { resignKeyboard() })
            }
            .coordinateSpace(name: tab.rawValue)
        .background(Color.abblBackground)
        .statusBarCover()
        .dismissKeyboardOnScrollOrTap()
        .onAppear {
                guard let scrollTo else { return }
                DispatchQueue.main.async {
                    proxy.scrollTo(scrollTo, anchor: .top)
                }
            }
        }
    }
}

struct ScrollOffsetKey: PreferenceKey {
    static var defaultValue: [Tab: CGFloat] = [:]
    static func reduce(value: inout [Tab: CGFloat], nextValue: () -> [Tab: CGFloat]) {
        value.merge(nextValue(), uniquingKeysWith: { $1 })
    }
}

struct ScreenColumn<Content: View>: View {
    @ViewBuilder var content: () -> Content
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                content()
            }
            .padding(.horizontal, 18)
            .padding(.top, 8)
            .padding(.bottom, 28)
            .frame(maxWidth: .infinity, alignment: .leading)
            .simultaneousGesture(TapGesture().onEnded { resignKeyboard() })
        }
        .background(Color.abblBackground)
        .statusBarCover()
        .dismissKeyboardOnScrollOrTap()
    }
}

struct FoodMark: View {
    var name: String

    var body: some View {
        Group {
            if let emoji = foodEmoji(name) {
                Text(emoji)
            } else {
                Image(systemName: "fork.knife")
                    .font(.abblCallout.weight(.light))
                    .foregroundStyle(Color.abblAccent)
            }
        }
        .frame(width: 34, height: 34)
        .background(Color.abblTrack, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
}

extension View {
    /// Inline bar so the title sits under the round back arrow, with no extra title space.
    func pushedScreen() -> some View {
        self
            .navigationTitle("")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar(.visible, for: .navigationBar)
            .toolbarBackground(Color.abblBackground, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
    }
}

extension View {
    /// Opaque cover in the status-bar inset so scrolled text never sits under the clock.
    /// Height matches the inset, so an unscrolled screen looks the same.
    func statusBarCover() -> some View {
        overlay {
            GeometryReader { proxy in
                Color.abblBackground
                    .frame(height: proxy.safeAreaInsets.top)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            }
            .ignoresSafeArea(edges: .top)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }
}

func resignKeyboard() {
    UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
}

extension View {
    /// Done on the keyboard, and drag to dismiss. Empty-space taps are on the scroll content.
    func dismissKeyboardOnScrollOrTap() -> some View {
        self
            .scrollDismissesKeyboard(.interactively)
            .toolbar {
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Done") { resignKeyboard() }
                }
            }
    }
}
