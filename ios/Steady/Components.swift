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
    .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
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

/// UIButton keeps the tap when a weight or rep field is focused. A SwiftUI button often spends that tap dismissing the keyboard.
struct LogSetButton: UIViewRepresentable {
  var title: String
  var action: () -> Void

  func makeUIView(context: Context) -> UIButton {
    let button = UIButton(type: .custom)
    button.configuration = context.coordinator.configuration(title)
    button.configurationUpdateHandler = { button in
      button.alpha = button.isHighlighted ? 0.72 : 1
    }
    button.addTarget(context.coordinator, action: #selector(Coordinator.tap), for: .touchUpInside)
    button.setContentHuggingPriority(.defaultLow, for: .horizontal)
    button.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    return button
  }

  func updateUIView(_ button: UIButton, context: Context) {
    context.coordinator.action = action
    button.configuration = context.coordinator.configuration(title)
  }

  func sizeThatFits(_ proposal: ProposedViewSize, uiView: UIButton, context: Context) -> CGSize? {
    CGSize(width: proposal.width ?? uiView.intrinsicContentSize.width, height: 44)
  }

  func makeCoordinator() -> Coordinator { Coordinator(action: action) }

  final class Coordinator: NSObject {
    var action: () -> Void
    init(action: @escaping () -> Void) { self.action = action }

    func configuration(_ title: String) -> UIButton.Configuration {
      var config = UIButton.Configuration.filled()
      config.title = title
      config.baseBackgroundColor = Theme.accentUI
      config.baseForegroundColor = Theme.onAccentUI
      config.background.cornerRadius = 14
      config.cornerStyle = .fixed
      config.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { incoming in
        var outgoing = incoming
        outgoing.font = .systemFont(ofSize: 14, weight: .semibold)
        return outgoing
      }
      config.contentInsets = NSDirectionalEdgeInsets(top: 12, leading: 16, bottom: 12, trailing: 16)
      return config
    }

    @objc func tap() { action() }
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
      VStack(alignment: .leading, spacing: 28) {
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
        let bottom = scroll.bounds.height - covered - 16
        if box.maxY > bottom {
          target = saved + (box.maxY - bottom)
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
  var body: some View {
    HStack(spacing: 0) {
      ForEach(AppTab.allCases) { item in
        Button {
          tab = item
        } label: {
          VStack(spacing: 2) {
            RoundedRectangle(cornerRadius: 2)
              .fill(tab == item ? Theme.accent : Theme.fill)
              .frame(width: 18, height: 3)
            Text(item.title)
              .font(.system(size: 11, weight: tab == item ? .semibold : .regular))
              .foregroundStyle(tab == item ? Theme.text : Theme.muted)
          }
          .frame(maxWidth: .infinity)
          .frame(minHeight: 36)
        }
        .buttonStyle(.plain)
      }
    }
    .padding(.bottom, 0)
    .background(Theme.card)
    .overlay(alignment: .top) { Rectangle().fill(Theme.line).frame(height: 1) }
  }
}
