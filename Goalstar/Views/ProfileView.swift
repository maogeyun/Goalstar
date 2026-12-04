import SwiftUI
import SwiftData
import UserNotifications

struct ProfileView: View {
    @EnvironmentObject private var store: AppStore
    @EnvironmentObject private var languages: AppLanguageStore
    @Environment(\.modelContext) private var context
    @Query private var goals: [Goal]
    @Query private var tasks: [TaskItem]
    @Query private var sessions: [FocusSession]

    @State private var activeSheet: ProfileSheet?
    @State private var showLockSettings = false
    @State private var showLanguageSettings = false

    private enum ProfileSheet: Identifiable {
        case editName, reminders, theme, storage, about, privacy
        var id: Self { self }
    }

    private var totalFocus: Int {
        sessions.reduce(0) { $0 + $1.minutes }
    }

    var body: some View {
        ZStack {
            PageBackground()
            DuoReader { metrics in
                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: GSSpacing.lg) {
                        GreetingBar(title: L10n.s("我的"), subtitle: L10n.s("账户与偏好设置"), reverse: true)
                        if metrics.isInnerLandscape {
                            DuoSplit(leadingFraction: 0.4, leading: {
                                VStack(alignment: .leading, spacing: GSSpacing.lg) {
                                    userCard
                                    achievementCard
                                }
                            }, trailing: {
                                menuList
                            })
                        } else {
                            userCard
                            achievementCard
                            menuList
                        }
                    }
                    .duoPagePadding(metrics)
                    .padding(.top, 8)
                }
            }
        }
        .onAppear {
            store.loadProfile(context: context)
            store.loadProStatus()
        }
        .sheet(item: $activeSheet) { sheet in
            Group {
                switch sheet {
                case .editName:
                    EditProfileSheet()
                        .environmentObject(store)
                case .reminders:
                    ProfileRemindersSheet()
                        .environmentObject(store)
                case .theme:
                    ProfileInfoSheet(
                        title: L10n.s("主题切换"),
                        message: L10n.s("当前为浅色模式，与设计稿一致。深色模式将在后续版本推出。")
                    )
                case .storage:
                    ProfileInfoSheet(
                        title: L10n.s("数据存储"),
                        message: L10n.s("目标、任务与专注记录保存在本机。卸载 App 后数据不会自动恢复。")
                    )
                case .about:
                    ProfileAboutSheet(version: appVersion) {
                        activeSheet = .privacy
                    }
                case .privacy:
                    ProfilePrivacySheet()
                }
            }
            .duoSheetPresentation()
        }
        .sheet(isPresented: $showLockSettings) {
            LockScreenSettingsView()
                .environmentObject(store)
                .duoSheetPresentation()
        }
        .sheet(isPresented: $showLanguageSettings) {
            LanguageSettingsView()
                .environmentObject(store)
                .environmentObject(languages)
                .duoSheetPresentation()
        }
    }

    private var appVersion: String {
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "2.0"
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1"
        return "v\(version) (\(build))"
    }

    private var userCard: some View {
        Button {
            activeSheet = .editName
        } label: {
            HStack(spacing: 16) {
                ZStack(alignment: .bottomTrailing) {
                    Circle()
                        .fill(
                            LinearGradient(
                                colors: [GSColor.brand, GSColor.accent],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .frame(width: 64, height: 64)
                        .overlay(
                            Text(String(store.displayUserName.prefix(1)))
                                .font(GSFont.bold(24))
                                .foregroundStyle(.white)
                        )
                    ZStack {
                        Circle().fill(GSColor.surfaceCard).frame(width: 22, height: 22)
                        GSIcon(name: .info, size: 12, color: GSColor.textSecondary)
                    }
                    .offset(x: 2, y: 2)
                }

                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        Text(store.displayUserName)
                            .font(GSFont.semibold(GSFont.hero))
                            .foregroundStyle(GSColor.textPrimary)
                        CategoryTag(
                            text: store.isPro ? "Pro" : L10n.s("免费版"),
                            color: store.isPro ? GSColor.brand : GSColor.textSecondary,
                            background: store.isPro ? GSColor.brandLight : GSColor.bgTertiary,
                            compact: true
                        )
                        Text(L10n.s("编辑"))
                            .font(GSFont.semibold(GSFont.sm))
                            .foregroundStyle(GSColor.brand)
                    }
                    Text(L10n.s("把每一天画进自己的星图"))
                        .font(GSFont.semibold(GSFont.md))
                        .foregroundStyle(GSColor.textSecondary)
                }
                Spacer()
                GSIcon(name: .chevronRight, size: 16, color: GSColor.textSecondary)
            }
            .gsCard(radius: GSRadius.panel, padding: 16)
        }
        .buttonStyle(.plain)
    }

    private var achievementCard: some View {
        VStack(alignment: .leading, spacing: 16) {
            SectionHeader(title: L10n.s("我的成就"))
            HStack(alignment: .top, spacing: GSSpacing.sm) {
                InsetStatBlock(value: L10n.f("%d 个", goals.filter(\.isCompleted).count), label: L10n.s("已完成目标"))
                InsetStatBlock(value: GSFormat.minutesLabel(totalFocus), label: L10n.s("总专注"))
                InsetStatBlock(value: L10n.f("%d 个", tasks.filter(\.isCompleted).count), label: L10n.s("完成任务"))
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        .gsCard(radius: GSRadius.panel, padding: 16)
    }

    private var menuList: some View {
        VStack(spacing: 0) {
            menuRow(icon: .star, title: L10n.s("Goalstar Pro"), trailing: store.isPro ? L10n.s("已开通") : L10n.s("升级")) {
                store.requestProPaywall()
            }
            menuRow(icon: .lock, title: L10n.s("锁屏待办"), trailing: AppConstants.lockWidgetEnabled ? L10n.f("%d条", AppConstants.lockWidgetCount) : L10n.s("关闭")) {
                showLockSettings = true
            }
            menuRow(icon: .bell, title: L10n.s("提醒设置"), trailing: L10n.s("本地通知")) {
                activeSheet = .reminders
            }
            menuRow(icon: .bookOpen, title: L10n.s("语言"), trailing: languages.language.nativeName) {
                showLanguageSettings = true
            }
            menuRow(icon: .sun, title: L10n.s("主题切换"), trailing: L10n.s("浅色模式")) {
                activeSheet = .theme
            }
            menuRow(icon: .cloud, title: L10n.s("数据存储"), trailing: L10n.s("仅本机")) {
                activeSheet = .storage
            }
            #if DEBUG
            menuRow(icon: .circleX, title: L10n.s("切换 Pro（调试）"), trailing: store.isPro ? L10n.s("开") : L10n.s("关")) {
                store.setProMock(!store.isPro)
            }
            #endif
            menuRow(icon: .info, title: L10n.s("关于 Goalstar"), trailing: appVersion, showDivider: false) {
                activeSheet = .about
            }
        }
        .gsCard(radius: GSRadius.panel, padding: 8)
    }

    private func menuRow(
        icon: GSIconName,
        title: String,
        trailing: String?,
        showDivider: Bool = true,
        action: @escaping () -> Void
    ) -> some View {
        VStack(spacing: 0) {
            Button(action: action) {
                HStack {
                    HStack(spacing: 12) {
                        GSIcon(name: icon, size: 20, color: GSColor.textSecondary, lineWidth: 1.9)
                        Text(title)
                            .font(GSFont.semibold(GSFont.lg))
                            .foregroundStyle(GSColor.textPrimary)
                    }
                    Spacer()
                    HStack(spacing: 6) {
                        if let trailing {
                            Text(trailing)
                                .font(GSFont.semibold(GSFont.md))
                                .foregroundStyle(GSColor.textSecondary)
                                .lineLimit(1)
                        }
                        GSIcon(name: .chevronRight, size: 18, color: GSColor.textSecondary)
                    }
                }
                .padding(.horizontal, 14)
                .frame(maxWidth: .infinity)
                .frame(height: 52)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if showDivider {
                Rectangle()
                    .fill(GSColor.border.opacity(0.6))
                    .frame(height: 1)
                    .padding(.leading, 46)
            }
        }
    }

}

private struct EditProfileSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @EnvironmentObject private var store: AppStore
    @State private var name: String = ""

    var body: some View {
        NavigationStack {
            DuoReader { metrics in
                VStack(alignment: .leading, spacing: 16) {
                    Text(L10n.s("显示名称"))
                        .font(GSFont.semibold(GSFont.md))
                        .foregroundStyle(GSColor.textSecondary)
                    TextField(L10n.s("输入昵称"), text: $name)
                        .textFieldStyle(GSTextFieldStyle())
                    Text(L10n.s("昵称仅保存在本机。"))
                        .font(GSFont.semibold(GSFont.sm))
                        .foregroundStyle(GSColor.textSecondary)
                    Spacer()
                    PrimaryButton(title: L10n.s("保存")) {
                        store.updateUserName(name, context: context)
                        dismiss()
                    }
                    .duoTrailingCommit(metrics)
                }
                .padding(metrics.margin)
                .duoSettingsConstrained()
            }
            .background(PageBackground())
            .navigationTitle(L10n.s("编辑资料"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L10n.s("取消")) { dismiss() }
                }
            }
            .onAppear { name = store.displayUserName }
        }
    }
}

private struct ProfileRemindersSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @EnvironmentObject private var store: AppStore

    @State private var authStatus: UNAuthorizationStatus = .notDetermined
    @State private var tasksEnabled = AppConstants.sharedDefaults.object(forKey: AppConstants.notifyTasksEnabledKey) as? Bool ?? true
    @State private var taskTime = defaultDate(hourKey: AppConstants.notifyTasksHourKey, minuteKey: AppConstants.notifyTasksMinuteKey, hour: 8, minute: 0)

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    authCard

                    Toggle(isOn: $tasksEnabled) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(L10n.s("今日任务提醒"))
                                .font(GSFont.semibold(GSFont.xl))
                            Text(L10n.s("每天提醒未完成的今日三件事"))
                                .font(GSFont.semibold(GSFont.md))
                                .foregroundStyle(GSColor.textSecondary)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .tint(GSColor.brand)
                    .gsCard(radius: GSRadius.panel, padding: 16)

                    if tasksEnabled {
                        DatePickerFormRow(
                            title: L10n.s("提醒时间"),
                            selection: $taskTime,
                            components: .hourAndMinute
                        )
                        .gsCard(radius: GSRadius.panel, padding: 16)
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        Text(L10n.s("本地通知"))
                            .font(GSFont.semibold(GSFont.xl))
                            .foregroundStyle(GSColor.textPrimary)
                        Text(L10n.s("任务提醒在此设置。锁屏小组件请到「我的 → 锁屏待办」。"))
                            .font(GSFont.semibold(GSFont.md))
                            .foregroundStyle(GSColor.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .gsCard(radius: GSRadius.panel, padding: 16)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(16)
                .duoSettingsConstrained()
            }
            .background(PageBackground())
            .navigationTitle(L10n.s("提醒设置"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(L10n.s("完成")) {
                        saveAndReschedule()
                        dismiss()
                    }
                }
            }
            .task {
                authStatus = await NotificationScheduler.authorizationStatus()
            }
        }
    }

    private var authCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(authTitle)
                .font(GSFont.semibold(GSFont.xl))
                .foregroundStyle(GSColor.textPrimary)
            Text(authSubtitle)
                .font(GSFont.semibold(GSFont.md))
                .foregroundStyle(GSColor.textSecondary)
            if authStatus == .notDetermined {
                PrimaryButton(title: L10n.s("开启通知权限")) {
                    Task {
                        let ok = await NotificationScheduler.requestAuthorization()
                        authStatus = await NotificationScheduler.authorizationStatus()
                        if ok { saveAndReschedule() }
                    }
                }
            } else if authStatus == .denied {
                Button {
                    if let url = URL(string: UIApplication.openSettingsURLString) {
                        UIApplication.shared.open(url)
                    }
                } label: {
                    Text(L10n.s("前往系统设置"))
                        .font(GSFont.semibold(GSFont.base))
                        .foregroundStyle(GSColor.brand)
                }
                .buttonStyle(.plain)
            }
        }
        .gsCard(radius: GSRadius.panel, padding: 16)
    }

    private var authTitle: String {
        switch authStatus {
        case .authorized, .provisional, .ephemeral: return L10n.s("通知权限已开启")
        case .denied: return L10n.s("通知权限已关闭")
        default: return L10n.s("需要通知权限")
        }
    }

    private var authSubtitle: String {
        switch authStatus {
        case .authorized, .provisional, .ephemeral: return L10n.s("将按你设定的时间发送本地提醒")
        case .denied: return L10n.s("请在系统设置中允许 Goalstar 发送通知")
        default: return L10n.s("开启后可接收任务的每日提醒")
        }
    }

    private func saveAndReschedule() {
        let cal = Calendar.current
        let defaults = AppConstants.sharedDefaults
        defaults.set(tasksEnabled, forKey: AppConstants.notifyTasksEnabledKey)
        defaults.set(cal.component(.hour, from: taskTime), forKey: AppConstants.notifyTasksHourKey)
        defaults.set(cal.component(.minute, from: taskTime), forKey: AppConstants.notifyTasksMinuteKey)
        store.refreshReminderBodies(context: context)
    }

    private static func defaultDate(hourKey: String, minuteKey: String, hour: Int, minute: Int) -> Date {
        let defaults = AppConstants.sharedDefaults
        var comps = Calendar.current.dateComponents([.year, .month, .day], from: Date())
        comps.hour = defaults.object(forKey: hourKey) as? Int ?? hour
        comps.minute = defaults.object(forKey: minuteKey) as? Int ?? minute
        return Calendar.current.date(from: comps) ?? Date()
    }
}

private struct ProfileInfoSheet: View {
    @Environment(\.dismiss) private var dismiss
    let title: String
    let message: String

    var body: some View {
        NavigationStack {
            ScrollView {
                Text(message)
                    .font(GSFont.semibold(GSFont.lg))
                    .foregroundStyle(GSColor.textSecondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(16)
                    .duoSettingsConstrained()
            }
            .background(PageBackground())
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L10n.s("关闭")) { dismiss() }
                }
            }
        }
    }
}

private struct ProfileAboutSheet: View {
    @Environment(\.dismiss) private var dismiss
    let version: String
    var onPrivacy: () -> Void

    var body: some View {
        NavigationStack {
            VStack(spacing: 20) {
                ZStack {
                    Circle()
                        .fill(GSColor.brandLight)
                        .frame(width: 72, height: 72)
                    GSIcon(name: .star, size: 36, color: GSColor.brand)
                }
                VStack(spacing: 6) {
                    Text("Goalstar")
                        .font(GSFont.semibold(22))
                        .foregroundStyle(GSColor.textPrimary)
                    Text(version)
                        .font(GSFont.semibold(GSFont.md))
                        .foregroundStyle(GSColor.textSecondary)
                }
                Text(L10n.s("把每一天画进自己的星图。Goalstar 帮助你管理目标、今日三件事与专注时刻。"))
                    .font(GSFont.semibold(GSFont.lg))
                    .foregroundStyle(GSColor.textSecondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 8)

                Button(action: onPrivacy) {
                    Text(L10n.s("查看隐私政策"))
                        .font(GSFont.semibold(GSFont.lg))
                        .foregroundStyle(GSColor.brand)
                        .frame(maxWidth: .infinity)
                        .frame(height: 44)
                        .background(GSColor.brandLight.opacity(0.35))
                        .overlay(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .stroke(GSColor.brand, lineWidth: 1.5)
                        )
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .buttonStyle(.plain)

                Spacer()
            }
            .padding(20)
            .duoSettingsConstrained()
            .background(PageBackground())
            .navigationTitle(L10n.s("关于"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L10n.s("关闭")) { dismiss() }
                }
            }
        }
    }
}

struct ProfilePrivacySheet: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    privacySection(L10n.s("数据存储"), L10n.s("目标、任务、专注记录与昵称仅保存在本机（SwiftData）。我们不通过 iCloud / CloudKit 同步内容，也不运营自有服务器存储你的数据。卸载后本机数据可能丢失。"))
                    privacySection(L10n.s("本机草稿"), L10n.s("一句话生成草稿在设备上完成（Apple 端侧模型或本地模板），不会上传到云端，也不会为此建立账号。"))
                    privacySection(L10n.s("网络与追踪"), L10n.s("本 App 不收集个人身份信息用于广告，不使用第三方追踪 SDK。"))
                    privacySection(L10n.s("App 内购买"), L10n.s("Goalstar Pro 为一次买断，当前权益为无限进行中目标。付款由 Apple 处理，本 App 不收集银行卡或 Apple ID 支付信息。购买记录由 Apple 账户保存，可在本机恢复。"))
                    privacySection(L10n.s("通知"), L10n.s("本地通知仅在设备上调度，用于任务提醒，不会上传到我们的服务器。"))
                    privacySection("UserDefaults / App Group", L10n.s("用于保存提醒开关、锁屏引导偏好等本地设置，并与本机 Widget 共享（可用时）。"))
                    privacySection(L10n.s("联系方式"), L10n.s("如有隐私相关问题，请通过 App Store 产品页开发者联系方式与我们沟通。"))
                    Text(L10n.s("最后更新：2026 年 9 月 2 日"))
                        .font(GSFont.semibold(GSFont.sm))
                        .foregroundStyle(GSColor.textSecondary)
                        .padding(.top, 8)
                }
                .padding(16)
                .duoSettingsConstrained()
            }
            .background(PageBackground())
            .navigationTitle(L10n.s("隐私政策"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L10n.s("关闭")) { dismiss() }
                }
            }
        }
    }

    private func privacySection(_ title: String, _ body: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(GSFont.semibold(GSFont.xl))
                .foregroundStyle(GSColor.textPrimary)
            Text(body)
                .font(GSFont.semibold(GSFont.lg))
                .foregroundStyle(GSColor.textSecondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .gsCard(radius: GSRadius.card, padding: 14)
    }
}
