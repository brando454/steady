import UserNotifications
import SwiftUI

struct RootView: View {
    @Environment(\.colorScheme) private var systemScheme
    @EnvironmentObject private var model: AppModel

    var body: some View {
        Group {
            switch model.phase {
            case .launching:
                waking
            case .signedOut:
                SignInView()
            case .needsTargets:
                OnboardView(redo: false)
            case .ready:
                MainShell()
            }
        }
        .environment(\.colorScheme, model.appearance.scheme ?? systemScheme)
        .tint(Color.abblAccent)
        .overlay(alignment: .bottom) { toast }
        .alert("Possible duplicate", isPresented: $model.showDuplicateWarning) {
            Button("Log another serving") { model.confirmDuplicate() }
            Button("Cancel", role: .cancel) { model.cancelDuplicate() }
        } message: {
            Text("The same food and portion appears in this meal slot already. If you ate another serving, you can still log it.")
        }
    }

    private var waking: some View {
        VStack(spacing: 12) {
            ProgressView()
            Text("Opening Eat")
                .font(.abblBody.weight(.light))
                .foregroundStyle(Color.abblText)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.abblBackground)
    }

    @ViewBuilder private var toast: some View {
        ToastBanner()
            .padding(.bottom, model.phase == .ready ? 112 : 24)
    }
}

struct ToastBanner: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        if let text = model.toastText, model.phase == .ready || model.phase == .signedOut || model.phase == .needsTargets {
            HStack(alignment: .center, spacing: 12) {
                Text(text)
                    .fixedSize(horizontal: false, vertical: true)
                if model.toastLoopTitle != nil || model.toastUndo != nil {
                    VStack(alignment: .trailing, spacing: 4) {
                        if let title = model.toastLoopTitle {
                            Button(title) { model.performToastLoop() }
                                .font(.abblFootnote.weight(.semibold))
                                .frame(minHeight: 44)
                                .buttonStyle(.plain)
                        }
                        if model.toastUndo != nil {
                            Button("Undo") { model.performToastUndo() }
                                .font(.abblFootnote.weight(.semibold))
                                .frame(minWidth: 44, minHeight: 44)
                                .buttonStyle(.plain)
                        }
                    }
                }
            }
            .font(.abblFootnote)
            .foregroundStyle(Color.abblBackground)
            .padding(.horizontal, 14)
            .padding(.vertical, 7)
            .background(Color.abblText, in: Capsule())
            .transition(.opacity)
        }
    }
}

struct MainShell: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.scenePhase) private var scenePhase
    @State private var offsets: [Tab: CGFloat] = [:]
    @State private var showPill = false

    var body: some View {
        VStack(spacing: 0) {
            Picker("Eat", selection: Binding(get: { model.tab }, set: select)) {
                Text("Diary").tag(Tab.today)
                Text("Log").tag(Tab.log)
                Text("Recipes").tag(Tab.recipes)
                Text("Profile").tag(Tab.me)
            }.pickerStyle(.segmented).padding(.horizontal, 16).padding(.vertical, 8)
            if let message = model.activityMessage {
                HStack(spacing: 8) {
                    ProgressView()
                    Text(message)
                        .font(.abblFootnote)
                        .foregroundStyle(Color.abblSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.abblCard)
            }
            ZStack {
                tabRoot(.today) {
                    NavigationStack {
                        Group {
                            if model.catchUpDate != nil { DayCatchUpView() }
                            else { TodayView() }
                        }
                        .toolbar(.hidden, for: .navigationBar)
                    }
                }
                tabRoot(.log) {
                    NavigationStack(path: $model.logPath) {
                        LogView()
                            .navigationDestination(for: LogRoute.self) { route in
                                switch route {
                                case .photos: PhotosView().pushedScreen()
                                case .review: ReviewView().pushedScreen()
                                case .label: LabelView().pushedScreen()
                                case .barcode: BarcodeView().pushedScreen()
                                case .helper: HelperView().pushedScreen()
                                case .portion: PortionView().pushedScreen()
                                }
                            }
                            .toolbar(.hidden, for: .navigationBar)
                    }
                }
                tabRoot(.recipes) {
                    NavigationStack(path: $model.recipePath) {
                        RecipesView()
                            .navigationDestination(for: RecipeRoute.self) { route in
                                switch route {
                                case .builder: BuilderView().pushedScreen()
                                case .portion: PortionView().pushedScreen()
                                }
                            }
                            .toolbar(.hidden, for: .navigationBar)
                    }
                }
                tabRoot(.me) {
                    NavigationStack(path: $model.mePath) {
                        MeView()
                            .navigationDestination(for: MeRoute.self) { route in
                                switch route {
                                case .onboard: OnboardView(redo: true).pushedScreen()
                                case .connectedTools: ConnectedToolsView().pushedScreen()
                                case .deletedMeals: DeletedMealsView().pushedScreen()
                                }
                            }
                            .toolbar(.hidden, for: .navigationBar)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .overlay(alignment: .top) {
                if showPill {
                    Text("Back where you left off")
                        .font(.abblFootnote)
                        .foregroundStyle(Color.abblOnAccent)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 4)
                        .background(Color.abblAccent, in: Capsule())
                        .padding(.top, 8)
                }
            }
        }
        .background(Color.abblBackground.ignoresSafeArea())
        .onPreferenceChange(ScrollOffsetKey.self) { offsets = $0 }
        .onChange(of: model.tab) { _, tab in
            if tab == .today { Task { await model.rollDayIfNeeded() } }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                model.refreshMealSlotIfNeeded()
                Task { await model.refreshCheckIns() }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.significantTimeChangeNotification)) { _ in
            Task { await model.refreshCheckIns() }
        }
    }

    private func tabRoot<Content: View>(_ tab: Tab, @ViewBuilder content: () -> Content) -> some View {
        content()
            .opacity(model.tab == tab ? 1 : 0)
            .allowsHitTesting(model.tab == tab)
            .accessibilityHidden(model.tab != tab)
    }

    private func select(_ tab: Tab) {
        if model.tab == tab {
            switch tab {
            case .today: break
            case .log: model.logPath = NavigationPath()
            case .recipes: model.recipePath = NavigationPath()
            case .me: model.mePath = NavigationPath()
            }
            return
        }
        model.noteTab(tab)
        if (offsets[tab] ?? 0) > 40 {
            showPill = true
            Task {
                try? await Task.sleep(nanoseconds: 1_800_000_000)
                showPill = false
            }
        }
    }
}
