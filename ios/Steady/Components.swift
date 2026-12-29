import SwiftUI
import UIKit

struct Card<Content: View>: View {
  var content: Content
  init(@ViewBuilder content: () -> Content) { self.content = content() }
  var body: some View {
    VStack(alignment: .leading, spacing: 16) {
      content
    }
    .padding(20)
    .frame(maxWidth: .infinity, alignment: .leading)
    .background(Theme.card)
    .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
  }
}

struct PrimaryButton: View {
  var title: String
  var enabled = true
  var action: () -> Void

  var body: some View {
    Button(action: action) {
      Text(title)
        .font(.system(size: 14, weight: .semibold))
        .frame(maxWidth: .infinity)
        .frame(minHeight: 44)
        .contentShape(Rectangle())
    }
    .buttonStyle(AccentButtonStyle())
    .disabled(!enabled)
  }
}

/// The whole rounded rectangle is the hit target, including while it is pressed.
private struct AccentButtonStyle: ButtonStyle {
  @Environment(\.isEnabled) private var enabled

  func makeBody(configuration: Configuration) -> some View {
    configuration.label
      .foregroundStyle(Theme.onAccent)
      .frame(maxWidth: .infinity)
      .frame(minHeight: 44)
      .contentShape(Rectangle())
      .background(Theme.accent.opacity(!enabled ? 0.45 : configuration.isPressed ? 0.72 : 1))
      .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
  }
}

struct QuietButton: View {
  var title: String
  var action: () -> Void
  var body: some View {
    Button(title, action: action)
      .font(.system(size: 13, weight: .semibold))
      .foregroundStyle(Theme.accent)
      .frame(minHeight: 36)
  }
}

struct BannerText: View {
  var text: String?
  var body: some View {
    if let text, !text.isEmpty {
      Text(text)
        .font(.system(size: 13, weight: .regular))
        .foregroundStyle(Theme.danger)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
  }
}

struct ScreenStack<Content: View>: View {
  var content: Content
  init(@ViewBuilder content: () -> Content) { self.content = content() }
  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 17) {
        content
      }
      .padding(.horizontal, 16)
      .padding(.top, 18)
      .padding(.bottom, 32)
      .frame(maxWidth: 480)
      .frame(maxWidth: .infinity)
      .background(ScrollKeeper())
    }
    .background(Theme.bg)
    .scrollDismissesKeyboard(.interactively)
  }
}

/// Keeps the set he is editing in place while the keyboard opens and closes.
private struct ScrollKeeper: UIViewRepresentable {
  func makeUIView(context: Context) -> UIView {
    let view = UIView(frame: .zero)
    view.isUserInteractionEnabled = false
    view.backgroundColor = .clear
    context.coordinator.watch(view)
    return view
  }

  func updateUIView(_ uiView: UIView, context: Context) {
    context.coordinator.watch(uiView)
  }

  func makeCoordinator() -> Coordinator { Coordinator() }

  final class Coordinator {
    weak var view: UIView?
    private var tokens: [NSObjectProtocol] = []
    private var savedOffset: CGFloat?
    private var keyboardFrame: CGRect = .zero

    deinit {
      for token in tokens { NotificationCenter.default.removeObserver(token) }
    }

    func watch(_ view: UIView) {
      self.view = view
      guard tokens.isEmpty else { return }
      let names: [Notification.Name] = [
        UIResponder.keyboardWillChangeFrameNotification,
        UIResponder.keyboardWillHideNotification,
        UIResponder.keyboardDidHideNotification,
        UIResponder.keyboardDidShowNotification,
      ]
      for name in names {
        tokens.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
          self?.handle(note)
        })
      }
    }

    func handle(_ note: Notification) {
      guard let scroll = scroller() else { return }
      if let frame = note.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect {
        keyboardFrame = frame
      }
      let screenMax = scroll.window?.bounds.maxY ?? UIScreen.main.bounds.maxY
      let hiding = note.name == UIResponder.keyboardWillHideNotification || note.name == UIResponder.keyboardDidHideNotification || keyboardFrame.height < 1 || keyboardFrame.minY >= screenMax - 1
      if !hiding, savedOffset == nil {
        savedOffset = scroll.contentOffset.y
      }
      let showing = !hiding
      let settle: () -> Void = { [weak self] in
        self?.settle(showing: showing)
      }
      settle()
      for delay in [0.05, 0.16, 0.35, 0.6] {
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: settle)
      }
      if note.name == UIResponder.keyboardDidHideNotification {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) { [weak self] in
          self?.savedOffset = nil
        }
      }
    }

    func settle(showing: Bool) {
      guard let scroll = scroller(), let saved = savedOffset else { return }
      let maxOffset = max(0, scroll.contentSize.height - scroll.bounds.height + scroll.adjustedContentInset.bottom)
      var target = saved
      scroll.setContentOffset(CGPoint(x: scroll.contentOffset.x, y: min(max(0, saved), maxOffset)), animated: false)
      if showing, let field = firstResponder(in: scroll) {
        let box = field.convert(field.bounds, to: scroll)
        let covered = keyboardOverlap(scroll)
        let bottom = scroll.bounds.maxY - covered - 16
        if box.maxY > bottom {
          target = scroll.bounds.minY + (box.maxY - bottom)
        }
      }
      target = min(max(0, target), maxOffset)
      if abs(scroll.contentOffset.y - target) > 0.5 {
        scroll.setContentOffset(CGPoint(x: scroll.contentOffset.x, y: target), animated: false)
      }
    }

    func keyboardOverlap(_ scroll: UIScrollView) -> CGFloat {
      guard keyboardFrame.height > 1, let window = scroll.window else { return 0 }
      let frame = window.convert(keyboardFrame, to: scroll)
      return max(0, scroll.bounds.maxY - frame.minY)
    }

    func firstResponder(in root: UIView) -> UIView? {
      if root.isFirstResponder { return root }
      for child in root.subviews {
        if let found = firstResponder(in: child) { return found }
      }
      return nil
    }

    func scroller() -> UIScrollView? {
      var current = view?.superview
      while let next = current {
        if let scroll = next as? UIScrollView { return scroll }
        current = next.superview
      }
      return nil
    }
  }
}

struct SlimTabs: View {
  @Binding var tab: AppTab
  static let items: [AppTab] = [.today, .eat, .coach, .workout, .weight]
  private let icons: [AppTab: String] = [.today: "sun.max", .eat: "fork.knife", .coach: "sparkles",
                                        .workout: "dumbbell", .weight: "chart.line.uptrend.xyaxis"]
  var body: some View {
    HStack(spacing: 0) {
      ForEach(Self.items) { item in
        let selected = tab == item || (item == .workout && tab == .move)
        Button {
          tab = item
        } label: {
          VStack(spacing: 3) {
            if item == .coach {
              Circle().fill(selected ? Theme.accent : Theme.accentSoft).frame(width: 50, height: 50)
                .overlay(Image(systemName: "sparkles").font(.title2).foregroundStyle(selected ? Theme.onAccent : Theme.accent))
                .overlay(Circle().stroke(Theme.bg, lineWidth: 4))
                .shadow(color: Theme.accent.opacity(0.22), radius: 5, y: 3)
                .offset(y: -12)
                .frame(height: 30)
            } else {
              Image(systemName: icons[item] ?? "circle").font(.system(size: 20, weight: selected ? .semibold : .regular)).frame(height: 30)
            }
            Text(item.title).font(.caption2.weight(selected ? .bold : .medium)).lineLimit(1).minimumScaleFactor(0.7)
          }
          .foregroundStyle(selected ? Theme.accent : Theme.muted)
          .frame(maxWidth: .infinity, minHeight: 54)
          .background(selected && item != .coach ? Theme.accentSoft : Color.clear, in: Capsule())
          .padding(.top, 19)
          .contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityAddTraits(selected ? .isSelected : [])
      }
    }.padding(5).background {
      Capsule().fill(.regularMaterial).overlay(Capsule().strokeBorder(Theme.line)).padding(.top, 19)
    }.padding(.horizontal, 10).padding(.bottom, 4)
  }
}
