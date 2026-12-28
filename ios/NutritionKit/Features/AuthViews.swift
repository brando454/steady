import SwiftUI

struct SignInView: View {
    @EnvironmentObject private var model: AppModel
    @State private var code = ""
    @State private var name = ""

    var body: some View {
        ScreenColumn {
            ABHeader(
                title: "Connect Eat",
                subtitle: "Use your existing Abbl admin setup code to see your diary. A new invite creates a separate account."
            )
            SecureField("Abbl code", text: $code)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .font(.abblTitle.weight(.light))
                .monospacedDigit()
                .multilineTextAlignment(.center)
                .tracking(1)
                .padding(12)
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.abblBorder))
            if KeychainStore().read() != nil {
                Button("Retry saved sign-in") { Task { await model.retryBootstrap() } }
            }
            ABButton(title: "Continue", primary: true) {
                Task { await model.redeem(code: code, name: name) }
            }
        }
    }
}

struct OnboardView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    var redo: Bool
    var initialStep: Int
    @State private var step: Int

    init(redo: Bool, initialStep: Int = 1) {
        self.redo = redo
        self.initialStep = initialStep
        _step = State(initialValue: initialStep)
    }

    var body: some View {
        ScreenColumn {
            ABHeader(
                title: step == 1 ? "Welcome to abbl" : "Your daily targets",
                subtitle: step == 1
                    ? "Step 1 of 2 · A few basics for gentle targets. You can change everything later."
                    : "Step 2 of 2 · Starting points. Adjust any number.",
                onBack: step == 2 ? { step = 1 } : nil
            )
            if step == 1 {
                VStack(alignment: .leading, spacing: 8) {
                    ABCaption(text: "Goal")
                    ChipFlow(titles: TargetProfile.goals, selected: model.profile.goal) { model.profile.goal = $0 }
                }
                VStack(alignment: .leading, spacing: 8) {
                    ABCaption(text: "Day to day")
                    ChipFlow(titles: TargetProfile.activities, selected: model.profile.activity) { model.profile.activity = $0 }
                }
                ABCard {
                    ABCaption(text: "About you")
                    ChipFlow(titles: TargetProfile.sexes, selected: model.profile.sex) { model.profile.sex = $0 }
                    HStack {
                        Text("Units").font(.abblCallout)
                        Spacer()
                        ChipFlow(
                            titles: BodyMeasure.allCases.map { ($0.rawValue, $0.title) },
                            selected: model.bodyMeasure.rawValue,
                            small: true
                        ) { raw in
                            if let measure = BodyMeasure(rawValue: raw) { model.setBodyMeasure(measure) }
                        }
                    }
                    HStack {
                        Text("Age").font(.abblCallout)
                        Spacer()
                        ABStepper(value: age, unit: "", step: 1, min: 13, max: 100)
                    }
                    HStack {
                        Text("Height").font(.abblCallout)
                        Spacer()
                        if model.bodyMeasure == .us {
                            USHeightStepper(centimeters: $model.profile.heightCm)
                        } else {
                            ABStepper(value: $model.profile.heightCm, unit: "cm", step: 1, min: 120, max: 220)
                        }
                    }
                    HStack {
                        Text("Weight").font(.abblCallout)
                        Spacer()
                        ABStepper(
                            value: weight,
                            unit: model.bodyMeasure == .us ? "lb" : "kg",
                            step: model.bodyMeasure == .us ? 1 : 0.5,
                            min: model.bodyMeasure == .us ? BodyUnits.pounds(fromKilograms: 35) : 35,
                            max: model.bodyMeasure == .us ? BodyUnits.pounds(fromKilograms: 250) : 250,
                            decimal: true
                        )
                    }
                }
                ABButton(title: "See my targets", primary: true) {
                    Task {
                        await model.suggestTargets()
                        step = 2
                    }
                }
            } else {
                TargetEditor(targets: $model.targets)
                Text("These are estimates, not medical advice. Fiber sits next to protein, carbs and fat everywhere in the app.")
                    .font(.abblFootnote)
                    .foregroundStyle(Color.abblSecondary)
                ABButton(title: "Looks good", primary: true) {
                    Task {
                        await model.commitTargets()
                        if redo { dismiss() }
                    }
                }
            }
        }
    }

    private var age: Binding<Double> {
        Binding(get: { Double(model.profile.age) }, set: { model.profile.age = Int($0.rounded()) })
    }

    private var weight: Binding<Double> {
        if model.bodyMeasure == .metric {
            return $model.profile.weightKg
        }
        return Binding(
            get: { (BodyUnits.pounds(fromKilograms: model.profile.weightKg) * 10).rounded() / 10 },
            set: { model.profile.weightKg = min(250, max(35, BodyUnits.kilograms(fromPounds: $0))) }
        )
    }
}
