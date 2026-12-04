import SwiftUI
import SwiftData
import UIKit
import UserNotifications

enum DuoOrientation {
    static func mask(for window: UIWindow?) -> UIInterfaceOrientationMask {
        let sizeClass = window?.traitCollection.horizontalSizeClass
            ?? window?.windowScene?.traitCollection.horizontalSizeClass
        if sizeClass == .regular {
            return [.portrait, .landscapeLeft, .landscapeRight]
        }
        return .portrait
    }

    static func apply(for window: UIWindow?) {
        guard let scene = window?.windowScene else { return }
        let mask = mask(for: window)
        scene.requestGeometryUpdate(.iOS(interfaceOrientations: mask)) { _ in }
    }

    static func applyCurrent() {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let window = scenes.flatMap(\.windows).first(where: \.isKeyWindow) ?? scenes.first?.windows.first
        apply(for: window)
    }
}

final class GoalstarAppDelegate: NSObject, UIApplicationDelegate {
    func application(
        _ application: UIApplication,
        supportedInterfaceOrientationsFor window: UIWindow?
    ) -> UIInterfaceOrientationMask {
        DuoOrientation.mask(for: window)
    }
}

final class AppNotificationDelegate: NSObject, UNUserNotificationCenterDelegate {
    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        if notification.request.identifier == FocusEndNotifier.notificationID {
            return [.banner, .sound]
        }
        return [.banner, .sound]
    }
}

@main
struct GoalstarApp: App {
    @UIApplicationDelegateAdaptor(GoalstarAppDelegate.self) private var appDelegate
    @StateObject private var store = AppStore()
    @StateObject private var languageStore = AppLanguageStore()
    @State private var showSplash = true
    private let container = Persistence.makeContainer()
    private let notificationDelegate = AppNotificationDelegate()

    init() {
        // Keep the first SwiftUI frame aligned with the static launch screen.
        UIWindow.appearance().backgroundColor = UIColor(named: "LaunchScreenBackground")
        let tabBar = UITabBar.appearance()
        tabBar.tintColor = UIColor(GSColor.brandDeep)
        tabBar.unselectedItemTintColor = UIColor(Color(hex: 0x1A1A1A))
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-skipSplash") {
            _showSplash = State(initialValue: false)
        }
        #endif
    }

    var body: some Scene {
        WindowGroup {
            ZStack {
                RootTabView()
                    .environmentObject(store)
                    .environmentObject(languageStore)
                    .environment(\.locale, languageStore.language.locale)
                    .id(languageStore.language)
                    .modelContainer(container)
                    .preferredColorScheme(.light)
                    .opacity(showSplash ? 0 : 1)

                if showSplash {
                    SplashView()
                        .transition(
                            .asymmetric(
                                insertion: .opacity,
                                removal: .opacity.combined(with: .scale(scale: 0.98))
                            )
                        )
                        .zIndex(1)
                }
            }
            .background(PageBackground())
            .animation(.easeOut(duration: 0.35), value: showSplash)
            .onAppear {
                UNUserNotificationCenter.current().delegate = notificationDelegate
                Persistence.seedIfNeeded(context: container.mainContext)
                applyLaunchArguments(context: container.mainContext)
                store.loadProfile(context: container.mainContext)
                store.startStoreKit()
                store.refreshReminderBodies(context: container.mainContext)
                let finishLaunch: () -> Void = {
                    showSplash = false
                    #if DEBUG
                    if ProcessInfo.processInfo.arguments.contains("-openCreateGoal") {
                        store.openCreateSheet(mode: .goal)
                    }
                    #endif
                }
                if showSplash {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.9, execute: finishLaunch)
                } else {
                    DispatchQueue.main.async(execute: finishLaunch)
                }
            }
        }
    }

    private func applyLaunchArguments(context: ModelContext) {
        let args = ProcessInfo.processInfo.arguments
        if let idx = args.firstIndex(of: "-tab"), args.indices.contains(idx + 1) {
            switch args[idx + 1] {
            case "goals": store.selectedTab = .goals
            case "focus": store.selectedTab = .focus
            case "data": store.selectedTab = .data
            case "profile": store.selectedTab = .profile
            default: store.selectedTab = .today
            }
        }
        #if DEBUG
        if args.contains("-seedDemo") {
            Persistence.seedDemoData(context: context)
        }
        #endif
        #if GOALSTAR_TEMPLATE_DRAFT_ENTRY
        GoalstarTemplateDraftHook.arm(args)
        #endif
    }
}

#if GOALSTAR_TEMPLATE_DRAFT_ENTRY
/// Compiled only for the Debug configuration via GOALSTAR_TEMPLATE_DRAFT_ENTRY.
/// Release does not define that condition. Without the launch argument, Debug stays on the product path.
enum GoalstarTemplateDraftHook {
    static let argument = "-goalstar-uitest-template-drafts"
    static let regenSuiteName = "goalstar.uitest.regen"
    static let entryIdentifier = "goalstar.uitest.template-drafts"
    /// Long enough for a UI test to tap Cancel while 「正在生成草稿…」 is up.
    static let cancelWindowNanoseconds: UInt64 = 750_000_000

    private(set) static var isEnabled = false

    static func arm(_ arguments: [String]) {
        isEnabled = arguments.contains(argument)
    }

    static let regenDefaults: UserDefaults = {
        guard let defaults = UserDefaults(suiteName: regenSuiteName) else {
            preconditionFailure("uitest regen suite unavailable")
        }
        return defaults
    }()
}
#endif

struct RootTabView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.modelContext) private var context
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Query(filter: #Predicate<Goal> { !$0.isCompleted }, sort: \Goal.createdAt)
    private var goals: [Goal]
    @Query(sort: \TaskItem.sortOrder) private var tasks: [TaskItem]
    @State private var createSheetDetent: PresentationDetent = .large
    @State private var canvasSize: CGSize = .zero

    /// Inner landscape is `.regular` with width > height. Compact must stay
    /// on the system tab bar so outer-fold chrome and rotate are untouched.
    private var isInnerLandscape: Bool {
        horizontalSizeClass == .regular && canvasSize.width > canvasSize.height
    }

    var body: some View {
        rootTabView
        .ignoresSafeArea(.keyboard)
        .background {
            GeometryReader { geo in
                Color.clear
                    .onAppear { canvasSize = geo.size }
                    .onChange(of: geo.size) { _, newSize in
                        canvasSize = newSize
                    }
            }
        }
        .onChange(of: store.showFinishFocusConfirm) { wasShowing, isShowing in
            if wasShowing, !isShowing {
                store.handleFinishFocusConfirmDismissed(context: context, goals: goals)
            }
        }
        .onChange(of: scenePhase) { _, phase in
            guard phase == .active else { return }
            store.reconcileFocusFromLiveActivityIfNeeded()
            store.consumePendingEndFocusFromLiveActivity(goals: goals)
        }
        .onAppear {
            store.loadProfile(context: context)
            store.reconcileFocusFromLiveActivityIfNeeded()
            store.consumePendingEndFocusFromLiveActivity(goals: goals)
            DuoOrientation.applyCurrent()
        }
        .onChange(of: horizontalSizeClass) { _, _ in
            DuoOrientation.applyCurrent()
        }
        .sheet(isPresented: $store.showCreateSheet, onDismiss: {
            let goalID = store.consumePendingGoalDetail()
            store.clearCreateSheetPreferences()
            DispatchQueue.main.async {
                if let goalID {
                    store.selectedTab = .goals
                    store.selectedGoalID = goalID
                    DispatchQueue.main.async {
                        store.showGoalDetail = true
                    }
                }
                store.presentPendingProPaywallIfNeeded()
                store.presentPendingCreateSheetIfNeeded()
            }
        }) {
            CreateSheet()
                .environmentObject(store)
                .duoCreateSheetPresentation(detent: $createSheetDetent)
                .onAppear { createSheetDetent = .large }
        }
        .sheet(isPresented: $store.showProPaywall) {
            ProPaywallSheet()
                .environmentObject(store)
                .duoSheetPresentation(compactDetents: [.large, .medium])
        }
        .sheet(isPresented: $store.showTomorrowPreview, onDismiss: {
            DispatchQueue.main.async {
                store.presentPendingCreateSheetIfNeeded()
            }
        }) {
            TomorrowPreviewSheet()
                .environmentObject(store)
                .presentationDetents([PresentationDetent.medium])
        }
        .onChange(of: store.pendingCreateAfterDismiss) { _, pending in
            guard pending, !store.showCreateSheet, !store.showTomorrowPreview else { return }
            DispatchQueue.main.async {
                store.presentPendingCreateSheetIfNeeded()
            }
        }
        .alert(L10n.s("数据提示"), isPresented: Binding(
            get: { store.lastSaveError != nil },
            set: { if !$0 { store.lastSaveError = nil } }
        )) {
            Button(L10n.s("知道了"), role: .cancel) {
                store.lastSaveError = nil
            }
        } message: {
            if let error = store.lastSaveError {
                Text(error)
            }
        }
        .confirmationDialog(
            L10n.s("当前有进行中的专注，是否放弃并开始新的专注？"),
            isPresented: $store.showInterruptFocusConfirm,
            titleVisibility: .visible
        ) {
            Button(L10n.s("放弃并开始"), role: .destructive) {
                store.confirmInterruptFocus(andStartPendingTask: true, allTasks: tasks)
            }
            Button(L10n.s("取消"), role: .cancel) {
                store.cancelInterruptFocus()
            }
        }
        .confirmationDialog(L10n.s("确定放弃本次专注？"), isPresented: $store.showAbandonFocusConfirm, titleVisibility: .visible) {
            Button(L10n.s("放弃"), role: .destructive) {
                store.abandonFocus()
            }
            Button(L10n.s("取消"), role: .cancel) {}
        } message: {
            Text(L10n.s("未保存的计时时长将不会写入记录。"))
        }
        .confirmationDialog(
            store.activeFocusTaskTitle == nil ? L10n.s("结束本次专注？") : L10n.s("结束专注并处理任务"),
            isPresented: $store.showFinishFocusConfirm,
            titleVisibility: .visible
        ) {
            if store.activeFocusTaskTitle != nil {
                Button(L10n.s("结束并完成任务")) {
                    store.finishFocus(completeTask: true, context: context, goals: goals, tasks: tasks)
                }
                Button(L10n.s("仅结束专注")) {
                    store.finishFocus(completeTask: false, context: context, goals: goals, tasks: tasks)
                }
            } else {
                Button(L10n.s("结束并保存记录")) {
                    store.finishFocus(completeTask: false, context: context, goals: goals, tasks: tasks)
                }
            }
            Button(L10n.s("放弃本次"), role: .destructive) {
                store.abandonFocus()
            }
            Button(L10n.s("取消"), role: .cancel) {}
        } message: {
            if let title = store.activeFocusTaskTitle {
                Text(L10n.f("当前任务：%@", title))
            } else {
                Text(L10n.s("已计时时长将写入专注记录"))
            }
        }
    }

    private var rootTabView: some View {
        // `.tabItem` UITabBar (not `Tab { }`). Do not mark TabView compact —
        // that leaks into window traits and `DuoOrientation.mask` then locks portrait.
        TabView(selection: $store.selectedTab) {
            tabPage(.today)
                .tabItem { tabLabel(.today) }
                .tag(AppStore.AppTab.today)
            tabPage(.goals)
                .tabItem { tabLabel(.goals) }
                .tag(AppStore.AppTab.goals)
            tabPage(.focus)
                .tabItem { tabLabel(.focus) }
                .tag(AppStore.AppTab.focus)
            tabPage(.data)
                .tabItem { tabLabel(.data) }
                .tag(AppStore.AppTab.data)
            tabPage(.profile)
                .tabItem { tabLabel(.profile) }
                .tag(AppStore.AppTab.profile)
        }
        .toolbar(isInnerLandscape ? .hidden : .automatic, for: .tabBar)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if isInnerLandscape {
                DuoInnerBottomTabBar(selection: $store.selectedTab)
            }
        }
        .modifier(LockSystemTabBarToBottom())
        .modifier(RootTabBarChrome(hideSystemTabBar: isInnerLandscape))
    }

    /// Only the selected page is mounted, matching the previous switch.
    /// TabView would otherwise build every page and fire their `onAppear` early.
    @ViewBuilder
    private func tabPage(_ tab: AppStore.AppTab) -> some View {
        Group {
            if store.selectedTab == tab {
                switch tab {
                case .today: TodayView()
                case .goals: GoalsView()
                case .focus: FocusView()
                case .data: DataView()
                case .profile: ProfileView()
                }
            } else {
                PageBackground()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .toolbar(isInnerLandscape ? .hidden : .automatic, for: .tabBar)
    }

    private func tabLabel(_ tab: AppStore.AppTab) -> some View {
        Label {
            Text(tab.title)
        } icon: {
            GSTabSymbol.image(tab)
        }
    }
}

private struct LockSystemTabBarToBottom: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content.tabBarMinimizeBehavior(.never)
        } else {
            content
        }
    }
}

private struct DuoInnerBottomTabBar: View {
    @Binding var selection: AppStore.AppTab

    var body: some View {
        HStack(spacing: 0) {
            ForEach(AppStore.AppTab.allCases) { tab in
                Button {
                    selection = tab
                } label: {
                    VStack(spacing: 4) {
                        GSIcon(
                            name: tab.icon,
                            size: 22,
                            color: selection == tab ? GSColor.brandDeep : Color(hex: 0x1A1A1A),
                            lineWidth: 1.75
                        )
                        Text(tab.title)
                            .font(GSFont.semibold(GSFont.xs))
                            .foregroundStyle(selection == tab ? GSColor.brandDeep : Color(hex: 0x1A1A1A))
                            .lineLimit(1)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.top, 8)
                    .padding(.bottom, 6)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(tab.title)
            }
        }
        .background(GSColor.surfaceCard.opacity(0.94))
        .overlay(alignment: .top) {
            Rectangle()
                .fill(GSColor.border)
                .frame(height: 0.5)
        }
    }
}

/// Opaque system tab bar while Reduce Transparency or Increase Contrast is on.
/// Turning both off clears that appearance so iOS 26 Liquid Glass comes back.
private struct RootTabBarChrome: ViewModifier {
    var hideSystemTabBar = false
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var colorSchemeContrast

    private var forceOpaque: Bool {
        reduceTransparency || colorSchemeContrast == .increased
    }

    func body(content: Content) -> some View {
        content.background {
            TabBarOpaqueBridge(forceOpaque: forceOpaque, hideSystemTabBar: hideSystemTabBar)
                .frame(width: 0, height: 0)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }
}

private struct TabBarOpaqueBridge: UIViewControllerRepresentable {
    var forceOpaque: Bool
    var hideSystemTabBar: Bool

    func makeUIViewController(context: Context) -> TabBarOpaqueBridgeController {
        TabBarOpaqueBridgeController()
    }

    func updateUIViewController(_ controller: TabBarOpaqueBridgeController, context: Context) {
        controller.forceOpaque = forceOpaque
        controller.hideSystemTabBar = hideSystemTabBar
        controller.apply()
    }
}

private final class TabBarOpaqueBridgeController: UIViewController {
    var forceOpaque = false
    var hideSystemTabBar = false
    private var tokens: [NSObjectProtocol] = []
    private var contrastRegistration: (any UITraitChangeRegistration)?
    private var appliedOpaque: Bool?
    private weak var styledBar: UITabBar?

    override func viewDidLoad() {
        super.viewDidLoad()
        view.isUserInteractionEnabled = false
        view.backgroundColor = .clear
        let names = [
            UIAccessibility.reduceTransparencyStatusDidChangeNotification,
            UIAccessibility.darkerSystemColorsStatusDidChangeNotification
        ]
        tokens = names.map { name in
            NotificationCenter.default.addObserver(
                forName: name,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                self?.syncFromAccessibility()
            }
        }
        contrastRegistration = registerForTraitChanges([UITraitAccessibilityContrast.self]) { (controller: Self, _: UITraitCollection) in
            controller.syncFromAccessibility()
        }
    }

    deinit {
        tokens.forEach { NotificationCenter.default.removeObserver($0) }
        contrastRegistration = nil
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        apply()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        lockBottomSystemTabBar()
        if styledBar == nil || appliedOpaque != Optional(forceOpaque) {
            apply()
        }
    }

    private func syncFromAccessibility() {
        forceOpaque = UIAccessibility.isReduceTransparencyEnabled
            || UIAccessibility.isDarkerSystemColorsEnabled
            || traitCollection.accessibilityContrast == .high
        apply()
    }

    func apply() {
        lockBottomSystemTabBar()
        guard let tabBar = resolveTabBar() else { return }
        if styledBar !== tabBar {
            styledBar = tabBar
            appliedOpaque = nil
        }
        if appliedOpaque == forceOpaque { return }

        if forceOpaque {
            let appearance = UITabBarAppearance()
            appearance.configureWithOpaqueBackground()
            applyItemColors(to: appearance)
            tabBar.standardAppearance = appearance
            tabBar.scrollEdgeAppearance = appearance
            appliedOpaque = true
        } else if appliedOpaque == true {
            // Bare appearance: do not call configureWithOpaqueBackground /
            // configureWithDefaultBackground, or iOS 26 keeps the opaque plate
            // instead of returning to Liquid Glass.
            let appearance = UITabBarAppearance()
            tabBar.standardAppearance = appearance
            tabBar.scrollEdgeAppearance = nil
            tabBar.tintColor = UIColor(GSColor.brandDeep)
            tabBar.unselectedItemTintColor = UIColor(Color(hex: 0x1A1A1A))
            appliedOpaque = false
        } else {
            appliedOpaque = false
        }
    }

    /// Inner regular cannot host a bottom system tab; hide it and keep window
    /// traits `.regular` so rotate still works. Compact restores the system bar.
    private func lockBottomSystemTabBar() {
        guard let tabs = resolveTabBarController() else { return }
        if #available(iOS 18.0, *) {
            tabs.mode = .tabBar
            tabs.sidebar.isHidden = true
            tabs.isTabBarHidden = hideSystemTabBar
        }
        tabs.tabBar.isHidden = hideSystemTabBar
        tabs.tabBar.alpha = hideSystemTabBar ? 0 : 1
        if #available(iOS 26.0, *) {
            tabs.tabBarMinimizeBehavior = .never
        }
    }

    private func applyItemColors(to appearance: UITabBarAppearance) {
        let selected = UIColor(GSColor.brandDeep)
        let normal = UIColor(Color(hex: 0x1A1A1A))
        for layout in [
            appearance.stackedLayoutAppearance,
            appearance.inlineLayoutAppearance,
            appearance.compactInlineLayoutAppearance
        ] {
            layout.normal.iconColor = normal
            layout.normal.titleTextAttributes = [.foregroundColor: normal]
            layout.selected.iconColor = selected
            layout.selected.titleTextAttributes = [.foregroundColor: selected]
        }
    }

    private func resolveTabBarController() -> UITabBarController? {
        if let tabs = tabBarController { return tabs }
        var ancestor = parent
        while let current = ancestor {
            if let tabs = current as? UITabBarController { return tabs }
            ancestor = current.parent
        }
        guard let root = view.window?.rootViewController else { return nil }
        return firstTabBarController(in: root)
    }

    private func resolveTabBar() -> UITabBar? {
        resolveTabBarController()?.tabBar
    }

    private func firstTabBarController(in controller: UIViewController) -> UITabBarController? {
        if let tabs = controller as? UITabBarController { return tabs }
        for child in controller.children {
            if let tabs = firstTabBarController(in: child) { return tabs }
        }
        return nil
    }
}
