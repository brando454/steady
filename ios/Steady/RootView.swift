import NutritionKit
import SwiftUI

struct RootView: View {
  @EnvironmentObject private var model: AppModel

  var body: some View {
    Group {
      if model.booting {
        Text("Steady")
          .font(.system(size: 20, weight: .semibold))
          .foregroundStyle(Theme.text)
          .frame(maxWidth: .infinity, maxHeight: .infinity)
          .background(Theme.bg)
      } else if model.unlocked {
        UnifiedShell()
      } else {
        LockView()
      }
    }
    .tint(Theme.accent)
  }

}

struct UnifiedShell: View {
  @EnvironmentObject private var model: AppModel
  @StateObject private var nutrition = NutritionBridge()
  @StateObject private var coach = CoachStore()

  var body: some View {
    VStack(spacing: 0) {
      statusLine
      ZStack {
        EatView(bridge: nutrition)
          .opacity(model.tab == .eat ? 1 : 0)
          .allowsHitTesting(model.tab == .eat)
          .accessibilityHidden(model.tab != .eat)
        switch model.tab {
        case .eat: EmptyView()
        case .coach: CoachView()
        case .today: TodayView()
        case .workout: WorkoutView()
        case .move: MoveView()
        case .weight: ProgressHub()
        }
      }
      .frame(maxWidth: .infinity, maxHeight: .infinity)
      SlimTabs(tab: $model.tab)
    }
    .background(Theme.bg)
    .environmentObject(nutrition)
    .environmentObject(coach)
    .onChange(of: nutrition.owner) { old, _ in
      if old != nil { coach.clear() }
    }
    .onDisappear {
      if !model.unlocked { nutrition.disconnect(); coach.clear() }
    }
  }

  @ViewBuilder private var statusLine: some View {
    if !model.online || model.pending > 0 {
      Text(model.online ? "\(model.pending) change\(model.pending == 1 ? "" : "s") waiting to sync" : "Offline. Changes stay on this phone until you're back.")
        .font(.system(size: 12, weight: .regular))
        .foregroundStyle(Theme.muted)
        .frame(maxWidth: .infinity)
        .padding(.vertical, 6)
        .background(Theme.accentSoft)
    }
  }
}

struct LockView: View {
  @EnvironmentObject private var model: AppModel
  @State private var passcode = ""

  var body: some View {
    VStack(alignment: .leading, spacing: 18) {
      Text("Steady")
        .font(.system(size: 20, weight: .semibold))
        .foregroundStyle(Theme.text)
      Text("Enter the passcode")
        .font(.system(size: 15, weight: .regular))
        .foregroundStyle(Theme.muted)
      SecureField("Passcode", text: $passcode)
        .textContentType(.password)
        .font(.system(size: 17, weight: .regular))
        .padding(14)
        .background(Theme.card)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
      BannerText(text: model.banner)
      PrimaryButton(title: model.busy ? "Checking…" : "Continue", enabled: !model.busy && !passcode.isEmpty) {
        Task { await model.login(passcode) }
      }
    }
    .padding(24)
    .frame(maxWidth: 420)
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .background(Theme.bg)
  }
}
