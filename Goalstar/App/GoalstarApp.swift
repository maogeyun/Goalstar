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

    var body: some View {
        rootTabView
        .ignoresSafeArea(.keyboard)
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
                .duoSheetAvoidsVerticalTabRail()
                .onAppear { createSheetDetent = .large }
        }
        .sheet(isPresented: $store.showProPaywall) {
            ProPaywallSheet()
                .environmentObject(store)
                .duoSheetPresentation(compactDetents: [.large, .medium])
                .duoSheetAvoidsVerticalTabRail()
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
        // `.tabItem` UITabBar (not `Tab { }`). Do not mark TabView or the
        // window compact — that leaks into `DuoOrientation.mask` and locks portrait.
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
        .modifier(LockSystemTabBarToBottom())
        .modifier(RootTabBarChrome())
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
        // Window size class, not the tab controller's compact override.
        .environment(\.horizontalSizeClass, horizontalSizeClass)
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

/// Opaque system tab bar while Reduce Transparency or Increase Contrast is on.
/// Turning both off clears that appearance so iOS 26 Liquid Glass comes back.
private struct RootTabBarChrome: ViewModifier {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var colorSchemeContrast

    private var forceOpaque: Bool {
        reduceTransparency || colorSchemeContrast == .increased
    }

    func body(content: Content) -> some View {
        content.background {
            TabBarOpaqueBridge(forceOpaque: forceOpaque)
                .frame(width: 0, height: 0)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }
}

private struct TabBarOpaqueBridge: UIViewControllerRepresentable {
    var forceOpaque: Bool

    func makeUIViewController(context: Context) -> TabBarOpaqueBridgeController {
        TabBarOpaqueBridgeController()
    }

    func updateUIViewController(_ controller: TabBarOpaqueBridgeController, context: Context) {
        controller.forceOpaque = forceOpaque
        controller.apply()
    }
}

private final class TabBarOpaqueBridgeController: UIViewController {
    var forceOpaque = false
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
        pinSystemTabBarToBottom()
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
        pinSystemTabBarToBottom()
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

    /// Inner `.regular` uses iPad-style floating chrome. Override compact on
    /// the tab controller only; restore descendants from the window class.
    /// Never write `window` / `windowScene` traitOverrides.
    private func pinSystemTabBarToBottom() {
        guard let tabs = resolveTabBarController() else { return }
        let window = view.window
        let windowClass = window?.traitCollection.horizontalSizeClass
            ?? window?.windowScene?.traitCollection.horizontalSizeClass

        if windowClass == .regular {
            tabs.traitOverrides.horizontalSizeClass = .compact
            applySizeClassOverride(.regular, toDescendantsOf: tabs)

            let windowLeaked = window?.traitCollection.horizontalSizeClass == .compact
            let sceneLeaked = window?.windowScene?.traitCollection.horizontalSizeClass == .compact
            if windowLeaked || sceneLeaked {
                tabs.traitOverrides.horizontalSizeClass = .unspecified
                applySizeClassOverride(.unspecified, toDescendantsOf: tabs)
            }
        } else {
            tabs.traitOverrides.horizontalSizeClass = .unspecified
            applySizeClassOverride(.unspecified, toDescendantsOf: tabs)
        }

        tabs.tabBar.isHidden = false
        tabs.tabBar.alpha = 1
        if #available(iOS 26.0, *) {
            tabs.tabBarMinimizeBehavior = .never
        }
    }

    private func applySizeClassOverride(
        _ sizeClass: UIUserInterfaceSizeClass,
        toDescendantsOf controller: UIViewController
    ) {
        var stack = controller.children
        if let tabs = controller as? UITabBarController {
            stack.append(contentsOf: tabs.viewControllers ?? [])
        }
        var seen = Set<ObjectIdentifier>()
        while let next = stack.popLast() {
            let id = ObjectIdentifier(next)
            if !seen.insert(id).inserted { continue }
            next.traitOverrides.horizontalSizeClass = sizeClass
            stack.append(contentsOf: next.children)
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

/// D5d/D5h: page-sheet dimming covers only the content canvas, not the
/// trailing vertical system tab rail. Compact / bottom tab is a no-op.
extension View {
    func duoSheetAvoidsVerticalTabRail() -> some View {
        modifier(DuoSheetRailClearanceModifier())
    }
}

private struct DuoSheetRailClearanceModifier: ViewModifier {
    func body(content: Content) -> some View {
        content
            .presentationCompactAdaptation(.none)
            .background {
                DuoSheetRailClearanceBridge()
                    .frame(width: 0, height: 0)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
    }
}

private struct DuoSheetRailClearanceBridge: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> DuoSheetRailClearanceController {
        DuoSheetRailClearanceController()
    }

    func updateUIViewController(_ controller: DuoSheetRailClearanceController, context: Context) {
        controller.apply()
    }
}

private final class DuoSheetRailClearanceController: UIViewController {
    private weak var contentScrim: UIView?

    override func viewDidLoad() {
        super.viewDidLoad()
        view.isUserInteractionEnabled = false
        view.backgroundColor = .clear
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        apply()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        apply()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        contentScrim?.removeFromSuperview()
        contentScrim = nil
    }

    deinit {
        contentScrim?.removeFromSuperview()
    }

    func apply() {
        guard let host = sheetHost() else { return }
        let window = view.window ?? host.view.window
        let windowClass = window?.traitCollection.horizontalSizeClass
            ?? window?.windowScene?.traitCollection.horizontalSizeClass

        if windowClass == .regular {
            host.traitOverrides.horizontalSizeClass = .regular
            pinSheetToLargePage(host)
        }

        let rail = verticalTabRailWidth(in: window)
        if rail <= 1 {
            host.sheetPresentationController?.largestUndimmedDetentIdentifier = nil
            hideSystemDimming(from: host, hidden: false)
            contentScrim?.removeFromSuperview()
            contentScrim = nil
            return
        }

        // Match the selected detent — `.large` is ignored while the sheet is at `.medium`.
        if let sheet = host.sheetPresentationController {
            let current = sheet.selectedDetentIdentifier ?? .large
            sheet.largestUndimmedDetentIdentifier = current
        }
        hideSystemDimming(from: host, hidden: true)
        installContentScrim(for: host, railWidth: rail)
    }

    private func pinSheetToLargePage(_ host: UIViewController) {
        guard let sheet = host.sheetPresentationController else { return }
        sheet.detents = [.large()]
        sheet.selectedDetentIdentifier = .large
        sheet.prefersEdgeAttachedInCompactHeight = false
        sheet.prefersScrollingExpandsWhenScrolledToEdge = true
    }

    private func sheetHost() -> UIViewController? {
        var current: UIViewController? = self
        while let controller = current {
            if controller.presentingViewController != nil {
                return controller
            }
            current = controller.parent
        }
        return nil
    }

    private func verticalTabRailWidth(in window: UIWindow?) -> CGFloat {
        guard let window, let root = window.rootViewController else { return 0 }
        guard let tabs = firstTabBarController(in: root) else { return 0 }
        let bar = tabs.tabBar
        guard !bar.isHidden, bar.alpha > 0.01 else { return 0 }
        let frame = bar.convert(bar.bounds, to: window)
        guard frame.height > frame.width + 8 else { return 0 }
        if frame.minX > window.bounds.midX {
            return max(0, window.bounds.maxX - frame.minX)
        }
        if frame.maxX < window.bounds.midX {
            return max(0, frame.maxX - window.bounds.minX)
        }
        return 0
    }

    private func hideSystemDimming(from host: UIViewController, hidden: Bool) {
        guard let container = host.view.superview?.superview ?? host.view.window else { return }
        func walk(_ view: UIView) {
            let name = NSStringFromClass(type(of: view))
            if name.localizedCaseInsensitiveContains("dimming") {
                view.isHidden = hidden
            }
            view.subviews.forEach(walk)
        }
        walk(container)
    }

    private func installContentScrim(for host: UIViewController, railWidth: CGFloat) {
        guard let presenter = host.presentingViewController else { return }
        let canvas: UIView
        if let root = presenter.view.window?.rootViewController,
           let tabs = firstTabBarController(in: root),
           let selected = tabs.selectedViewController {
            canvas = selected.view
        } else {
            canvas = presenter.view
        }
        if contentScrim == nil {
            let scrim = UIView()
            scrim.backgroundColor = UIColor.black.withAlphaComponent(0.32)
            scrim.isUserInteractionEnabled = true
            canvas.addSubview(scrim)
            contentScrim = scrim
        }
        if contentScrim?.superview !== canvas {
            contentScrim?.removeFromSuperview()
            if let scrim = contentScrim {
                canvas.addSubview(scrim)
            }
        }
        var frame = canvas.bounds
        if let window = canvas.window ?? view.window {
            let canvasInWindow = canvas.convert(canvas.bounds, to: window)
            let railMinX = window.bounds.maxX - railWidth
            if canvas.effectiveUserInterfaceLayoutDirection == .rightToLeft {
                let overlap = max(0, (window.bounds.minX + railWidth) - canvasInWindow.minX)
                frame.origin.x += overlap
                frame.size.width -= overlap
            } else if canvasInWindow.maxX > railMinX + 1 {
                frame.size.width -= min(frame.width, canvasInWindow.maxX - railMinX)
            }
        }
        contentScrim?.autoresizingMask = []
        contentScrim?.frame = frame
    }

    private func firstTabBarController(in controller: UIViewController) -> UITabBarController? {
        if let tabs = controller as? UITabBarController { return tabs }
        for child in controller.children {
            if let tabs = firstTabBarController(in: child) { return tabs }
        }
        return nil
    }
}
