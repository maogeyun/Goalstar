import SwiftUI
import SwiftData
#if DEBUG
import UIKit
#endif

private struct DiscardRequest {
    var dismissSheet = false
    var nextMode: CreateFormMode?
}

struct CreateSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @EnvironmentObject private var store: AppStore
    @Query(filter: #Predicate<Goal> { !$0.isCompleted }, sort: \Goal.createdAt)
    private var goals: [Goal]

    @State private var showDiscard = false
    @State private var discardRequest = DiscardRequest()
    @State private var pendingDismiss = false
    @State private var pendingMode: CreateFormMode?
    @State private var generateTask: Task<Void, Never>?
    @State private var activePaywall: ProPaywallContext?
    @FocusState private var oneLinerFocused: Bool
    @FocusState private var titleFocused: Bool

    private var mode: CreateFormMode {
        get { store.createDraft.mode }
        nonmutating set { store.createDraft.mode = newValue }
    }
    private var title: String {
        get { store.createDraft.title }
        nonmutating set { store.createDraft.title = newValue }
    }
    private var minutes: Int {
        get { store.createDraft.minutes }
        nonmutating set { store.createDraft.minutes = newValue }
    }
    private var days: Int {
        get { store.createDraft.days }
        nonmutating set { store.createDraft.days = newValue }
    }
    private var category: String {
        get { store.createDraft.category }
        nonmutating set { store.createDraft.category = newValue }
    }
    private var emoji: String {
        get { store.createDraft.emoji }
        nonmutating set { store.createDraft.emoji = newValue }
    }
    private var selectedGoalID: UUID? {
        get { store.createDraft.selectedGoalID }
        nonmutating set { store.createDraft.selectedGoalID = newValue }
    }
    private var selectedMilestoneID: UUID? {
        get { store.createDraft.selectedMilestoneID }
        nonmutating set { store.createDraft.selectedMilestoneID = newValue }
    }
    private var priority: Bool {
        get { store.createDraft.priority }
        nonmutating set { store.createDraft.priority = newValue }
    }
    private var taskStartDate: Date {
        get { store.createDraft.taskStartDate }
        nonmutating set { store.createDraft.taskStartDate = newValue }
    }
    private var taskEndDate: Date {
        get { store.createDraft.taskEndDate }
        nonmutating set { store.createDraft.taskEndDate = newValue }
    }
    private var endDate: Date {
        get { store.createDraft.endDate }
        nonmutating set { store.createDraft.endDate = newValue }
    }
    private var titleError: String? {
        get { store.createDraft.titleError }
        nonmutating set { store.createDraft.titleError = newValue }
    }
    private var prompt: String {
        get { store.createDraft.prompt }
        nonmutating set { store.createDraft.prompt = newValue }
    }
    private var chips: Set<GoalContextChip> {
        get { store.createDraft.chips }
        nonmutating set { store.createDraft.chips = newValue }
    }
    private var phase: GoalCreatePhase {
        get { store.createDraft.phase }
        nonmutating set { store.createDraft.phase = newValue }
    }
    private var draft: GoalDraftDTO {
        get { store.createDraft.draft }
        nonmutating set { store.createDraft.draft = newValue }
    }
    private var draftBaseline: GoalDraftDTO {
        get { store.createDraft.draftBaseline }
        nonmutating set { store.createDraft.draftBaseline = newValue }
    }
    private var confirmNotice: String? {
        get { store.createDraft.confirmNotice }
        nonmutating set { store.createDraft.confirmNotice = newValue }
    }
    private var confirmLimitMessage: String? {
        get { store.createDraft.confirmLimitMessage }
        nonmutating set { store.createDraft.confirmLimitMessage = newValue }
    }
    private var isRegenerating: Bool {
        get { store.createDraft.isRegenerating }
        nonmutating set { store.createDraft.isRegenerating = newValue }
    }
    private var sheetOpenedAt: Date {
        get { store.createDraft.sheetOpenedAt }
        nonmutating set { store.createDraft.sheetOpenedAt = newValue }
    }
    private var showRegenWall: Bool {
        get { store.createDraft.showRegenWall }
        nonmutating set { store.createDraft.showRegenWall = newValue }
    }

    private var goalPresets: [(String, String, String)] {
        [
            (L10n.s("语言学习"), "📖", L10n.s("系统学习英语")),
            (L10n.s("工作项目"), "💼", L10n.s("推进本周关键交付")),
            (L10n.s("健康运动"), "💪", L10n.s("每周三次力量训练")),
            (L10n.s("生活习惯"), "🌱", L10n.s("早睡早起 30 天"))
        ]
    }

    private var lockToGoalMode: Bool { goals.isEmpty }
    private var showConfirm: Bool { phase == .confirm && mode == .goal }
    private var draftIsDirty: Bool { draft != draftBaseline }

    var body: some View {
        DuoReader { metrics in
            NavigationStack {
                VStack(spacing: 0) {
                    if !showConfirm {
                        GoalTaskSegmentedControl(
                            mode: segmentMode,
                            taskEnabled: !lockToGoalMode,
                            goalTitle: CreateFormMode.goal.segmentTitle,
                            taskTitle: CreateFormMode.task.segmentTitle
                        )
                        .padding(.top, 8)
                        .padding(.bottom, 4)
                        .duoLeadingSelect(metrics)
                    }

                    if showConfirm {
                        ConfirmDraftView(
                            draft: $store.createDraft.draft,
                            isRegenerating: isRegenerating,
                            remainingRegen: remainingRegenCount(),
                            notice: confirmNotice,
                            limitMessage: confirmLimitMessage,
                            onRegen: { startGenerate(regenerating: true) },
                            onSave: saveDraft,
                            onManual: useManualForm,
                            onUpgradeGoalLimit: { activePaywall = .goals }
                        )
                    } else {
                        editingContent(metrics)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                .background(PageBackground())
                .navigationTitle(showConfirm ? L10n.s("确认草稿") : navigationTitle)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button(L10n.s("关闭")) { attemptClose() }
                    }
                }
                .onAppear(perform: configureIfNeeded)
                #if GOALSTAR_TEMPLATE_DRAFT_ENTRY
                .modifier(TemplateDraftEntryMarker())
                #endif
                .overlay {
                    if showRegenWall {
                        regenWallOverlay(metrics)
                    }
                }
                .confirmationDialog(L10n.s("放弃草稿？"), isPresented: $showDiscard, titleVisibility: .visible) {
                    Button(L10n.s("放弃草稿"), role: .destructive) {
                        confirmDiscard()
                    }
                    Button(L10n.s("继续编辑"), role: .cancel) {
                        keepEditingDraft()
                    }
                } message: {
                    Text(L10n.s("您已修改内容。关闭确认卡将不写入目标 / 阶段 / 任务。"))
                }
            }
        }
        .sheet(item: $activePaywall) { context in
            ProPaywallSheet(context: context)
                .environmentObject(store)
                .duoSheetPresentation(compactDetents: [.large])
                .duoSheetAvoidsVerticalTabRail()
        }
    }

    private var navigationTitle: String {
        lockToGoalMode ? CreateFormMode.goal.title : mode.title
    }

    private var segmentMode: Binding<CreateFormMode> {
        Binding(
            get: { mode },
            set: { requestMode($0) }
        )
    }

    private func editingContent(_ metrics: DuoLayoutMetrics) -> some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: GSSpacing.lg) {
                if mode == .task && !lockToGoalMode {
                    taskForm(metrics)
                } else {
                    goalSegment(metrics)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, metrics.margin)
            .padding(.top, 8)
            .padding(.bottom, 16)
            .duoCreateForm(metrics)
        }
        .scrollDismissesKeyboard(.interactively)
        .safeAreaInset(edge: .bottom) {
            if metrics.isInnerLandscape {
                saveBar(metrics)
                    .padding(.horizontal, metrics.margin)
                    .padding(.bottom, 8)
                    .duoCreateForm(metrics)
            }
        }
    }

    private func saveBar(_ metrics: DuoLayoutMetrics) -> some View {
        VStack(spacing: 8) {
            saveError(metrics)
            PrimaryButton(title: L10n.s("保存"), height: 46) {
                save()
            }
            .duoTrailingCommit(metrics)
        }
        .padding(.top, 8)
        .background(PageBackground().ignoresSafeArea(edges: .bottom))
    }

    @ViewBuilder
    private func goalSegment(_ metrics: DuoLayoutMetrics) -> some View {
        if GoalstarFeatureFlags.showsOnDeviceGoalDraftEntry {
            GoalAISection(
                prompt: $store.createDraft.prompt,
                chips: $store.createDraft.chips,
                presentation: phase == .generating ? .generating : .ready,
                focused: $oneLinerFocused,
                onGenerate: { startGenerate(regenerating: false) },
                onCancel: cancelGenerate
            )
            .duoLeadingSelect(metrics)
            manualDivider
            if phase == .generating {
                mutedGoalSummary
            } else {
                goalForm(metrics)
            }
        } else {
            goalForm(metrics)
        }
    }

    private var mutedGoalSummary: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(L10n.s("类型预设 · 名称 · Emoji · 分类 · 天数 · 截止日"))
                .font(GSFont.regular(GSFont.md))
                .foregroundStyle(GSColor.textPrimary)
            Text(L10n.s("生成时可取消，手动表单始终保留"))
                .font(GSFont.regular(GSFont.sm))
                .foregroundStyle(GSColor.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .gsCard(radius: GSRadius.panel, padding: 16)
        .opacity(0.55)
    }

    @ViewBuilder
    private func saveError(_ metrics: DuoLayoutMetrics) -> some View {
        if let titleError {
            Text(titleError)
                .font(GSFont.semibold(GSFont.lg))
                .foregroundStyle(GSColor.danger)
                .frame(maxWidth: .infinity, alignment: .leading)
            if titleError == ProEntitlement.freeGoalLimitMessage {
                OutlineActionButton(title: L10n.s("升级 Pro")) {
                    store.requestProPaywall()
                }
                .duoTrailingCommit(metrics)
            }
        }
    }

    private var manualDivider: some View {
        HStack(spacing: 12) {
            Rectangle()
                .fill(GSColor.border)
                .frame(height: 1)
            Text(L10n.s("或手动填写"))
                .font(GSFont.semibold(GSFont.md))
                .foregroundStyle(GSColor.textSecondary)
                .lineLimit(1)
                .fixedSize()
            Rectangle()
                .fill(GSColor.border)
                .frame(height: 1)
        }
    }

    private var selectedGoal: Goal? {
        goals.first(where: { $0.id == selectedGoalID })
    }

    private var selectedMilestone: GoalMilestone? {
        guard let selectedMilestoneID else { return nil }
        return selectedGoal?.sortedMilestones.first(where: { $0.id == selectedMilestoneID })
    }

    /// Milestone used for date constraints (explicit pick, or auto current when nil).
    private var constrainingMilestone: GoalMilestone? {
        if let selectedMilestone { return selectedMilestone }
        if selectedMilestoneID == nil {
            return selectedGoal?.sortedMilestones.first(where: { !$0.isCompleted })
        }
        return nil
    }

    private var taskDateBounds: ClosedRange<Date>? {
        constrainingMilestone?.dateRange
    }

    private var taskEndDateRange: ClosedRange<Date>? {
        if let bounds = taskDateBounds {
            let lower = max(taskStartDate, bounds.lowerBound)
            return lower...bounds.upperBound
        }
        return taskStartDate...Date.distantFuture
    }

    private func syncMilestoneSelection(for goalID: UUID?) {
        guard let goal = goals.first(where: { $0.id == goalID }) else {
            selectedMilestoneID = nil
            return
        }
        let current = goal.sortedMilestones.first(where: { !$0.isCompleted })
        selectedMilestoneID = current?.id
        clampTaskDatesToSelectedMilestone()
    }

    private func clampTaskDatesToSelectedMilestone() {
        let (start, end) = store.clampTaskDates(
            start: taskStartDate,
            end: taskEndDate,
            to: constrainingMilestone
        )
        taskStartDate = start
        taskEndDate = end
    }

    /// Task duration row is 36pt. The − / value / + cluster is 122×28, not the old tall stepper row.
    private var minutesStepperRow: some View {
        HStack(spacing: 12) {
            Text(L10n.s("时长（分钟）"))
                .font(GSFont.semibold(GSFont.lg))
                .foregroundStyle(GSColor.textPrimary)
                .lineLimit(1)
            Spacer(minLength: 8)
            HStack(spacing: 0) {
                minutesStepButton(title: "−", enabled: minutes > 5) {
                    minutes = max(5, minutes - 5)
                }
                Text(L10n.f("%d min", minutes))
                    .font(GSFont.semibold(GSFont.lg))
                    .foregroundStyle(GSColor.textPrimary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .frame(maxWidth: .infinity)
                minutesStepButton(title: "+", enabled: minutes < 120) {
                    minutes = min(120, minutes + 5)
                }
            }
            .frame(width: 122, height: 28)
            .fixedSize(horizontal: true, vertical: true)
        }
        .padding(.horizontal, 12)
        .frame(maxWidth: .infinity)
        .frame(height: 36)
        .background(GSColor.bgTertiary)
        .clipShape(RoundedRectangle(cornerRadius: GSRadius.card, style: .continuous))
    }

    private func minutesStepButton(title: String, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(GSFont.medium(GSFont.lg))
                .foregroundStyle(enabled ? GSColor.textPrimary : GSColor.textSecondary.opacity(0.4))
                .frame(width: 28, height: 28)
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
    }

    private var taskNameField: some View {
        VStack(alignment: .leading, spacing: 8) {
            DetailFieldLabel(text: L10n.s("任务名称"))
            TextField(L10n.s("例如：完成英语阅读"), text: $store.createDraft.title)
                .textFieldStyle(GSTextFieldStyle())
                .onChange(of: title) { _, _ in titleError = nil }
        }
    }

    @ViewBuilder
    private func taskDateAndAssociation(_ metrics: DuoLayoutMetrics) -> some View {
        DatePickerFormRow(
            title: L10n.s("开始日期"),
            selection: $store.createDraft.taskStartDate,
            range: taskDateBounds
        )
        .onChange(of: taskStartDate) { _, newValue in
            if taskEndDate < newValue { taskEndDate = newValue }
            clampTaskDatesToSelectedMilestone()
            titleError = nil
        }

        DatePickerFormRow(
            title: L10n.s("结束日期"),
            selection: $store.createDraft.taskEndDate,
            range: taskEndDateRange
        )
        .onChange(of: taskEndDate) { _, _ in
            clampTaskDatesToSelectedMilestone()
            titleError = nil
        }

        if let range = taskDateBounds {
            Text(L10n.f("需在阶段范围内：%@", GSFormat.dateRangeLabel(start: range.lowerBound, end: range.upperBound)))
                .font(GSFont.semibold(GSFont.md))
                .foregroundStyle(GSColor.textSecondary)
        }

        MenuPickerFormRow(title: L10n.s("关联目标"), selection: $store.createDraft.selectedGoalID) {
            Text(L10n.s("无")).tag(UUID?.none)
            ForEach(goals, id: \.id) { g in
                Text("\(g.emoji) \(g.name)")
                    .lineLimit(1)
                    .tag(Optional(g.id))
            }
        }
        .onChange(of: selectedGoalID) { _, newValue in
            syncMilestoneSelection(for: newValue)
        }

        if let goal = selectedGoal, !goal.sortedMilestones.isEmpty {
            MenuPickerFormRow(title: L10n.s("关联阶段"), selection: $store.createDraft.selectedMilestoneID) {
                Text(L10n.s("自动（当前阶段）"))
                    .lineLimit(1)
                    .tag(UUID?.none)
                ForEach(goal.sortedMilestones, id: \.id) { milestone in
                    Text(milestone.title)
                        .lineLimit(1)
                        .tag(Optional(milestone.id))
                }
            }
            .onChange(of: selectedMilestoneID) { _, _ in
                clampTaskDatesToSelectedMilestone()
            }
        }

        DetailFormRow(label: L10n.s("设为优先")) {
            Toggle("", isOn: $store.createDraft.priority)
                .labelsHidden()
                .tint(GSColor.brand)
        }
        .duoTrailingCommit(metrics)
    }

    private func taskForm(_ metrics: DuoLayoutMetrics) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            if metrics.isInnerLandscape {
                HStack(alignment: .top, spacing: 16) {
                    VStack(alignment: .leading, spacing: 14) {
                        taskNameField
                        minutesStepperRow
                            .duoTrailingCommit(metrics)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    VStack(alignment: .leading, spacing: 14) {
                        taskDateAndAssociation(metrics)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            } else {
                taskNameField
                minutesStepperRow
                    .duoTrailingCommit(metrics)
                taskDateAndAssociation(metrics)
            }

            if !metrics.isInnerLandscape {
                saveError(metrics)
                PrimaryButton(title: L10n.s("保存"), height: 46) {
                    save()
                }
                .duoTrailingCommit(metrics)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .gsCard(radius: GSRadius.panel, padding: 16)
    }

    private func typePresetChips(_ metrics: DuoLayoutMetrics) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            DetailFieldLabel(text: L10n.s("类型预设"))
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(goalPresets, id: \.0) { preset in
                        SelectableCapsuleChip(
                            title: "\(preset.1) \(preset.0)",
                            selected: category == preset.0
                        ) {
                            category = preset.0
                            emoji = preset.1
                            if title.isEmpty { title = preset.2 }
                        }
                    }
                }
                .padding(.trailing, 12)
            }
        }
        .duoLeadingSelect(metrics)
    }

    private var goalNameField: some View {
        VStack(alignment: .leading, spacing: 8) {
            DetailFieldLabel(text: L10n.s("目标名称"))
            TextField(L10n.s("例如：系统学习英语"), text: $store.createDraft.title)
                .textFieldStyle(GSTextFieldStyle())
                .focused($titleFocused)
                .onChange(of: title) { _, _ in titleError = nil }
        }
    }

    private var goalCategoryField: some View {
        VStack(alignment: .leading, spacing: 8) {
            DetailFieldLabel(text: L10n.s("分类"))
            TextField(L10n.s("语言学习"), text: $store.createDraft.category)
                .textFieldStyle(GSTextFieldStyle())
        }
    }

    private var goalEmojiField: some View {
        VStack(alignment: .leading, spacing: 8) {
            DetailFieldLabel(text: L10n.s("Emoji"))
            TextField("📖", text: $store.createDraft.emoji)
                .textFieldStyle(GSTextFieldStyle())
        }
    }

    private func goalPlanFields(_ metrics: DuoLayoutMetrics) -> some View {
        Group {
            DetailFormRow(label: L10n.s("计划天数")) {
                HStack(spacing: 8) {
                    Text(L10n.f("%d 天", days))
                        .font(GSFont.semibold(GSFont.lg))
                        .foregroundStyle(GSColor.textPrimary)
                        .lineLimit(1)
                    Stepper("", value: Binding(
                        get: { days },
                        set: { newValue in
                            days = newValue
                            endDate = Calendar.current.date(byAdding: .day, value: newValue, to: Date()) ?? endDate
                        }
                    ), in: 7...365, step: 1)
                    .labelsHidden()
                    .fixedSize()
                }
            }
            .duoTrailingCommit(metrics)

            DatePickerFormRow(
                title: L10n.s("截止日期（可选）"),
                selection: Binding(
                    get: { endDate },
                    set: { newValue in
                        endDate = newValue
                        let start = Calendar.current.startOfDay(for: Date())
                        let end = Calendar.current.startOfDay(for: newValue)
                        days = max(7, Calendar.current.dateComponents([.day], from: start, to: end).day ?? days)
                    }
                )
            )

            Text(L10n.s("衡量方式：默认按任务完成推进"))
                .font(GSFont.semibold(GSFont.base, relativeTo: .caption))
                .foregroundStyle(GSColor.textSecondary)
        }
    }

    private func goalForm(_ metrics: DuoLayoutMetrics) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            if metrics.isInnerLandscape {
                HStack(alignment: .top, spacing: 16) {
                    VStack(alignment: .leading, spacing: 14) {
                        typePresetChips(metrics)
                        goalNameField
                        goalCategoryField
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    VStack(alignment: .leading, spacing: 14) {
                        goalEmojiField
                        goalPlanFields(metrics)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            } else {
                typePresetChips(metrics)
                goalNameField
                goalCategoryField
                goalEmojiField
                goalPlanFields(metrics)
            }

            if !metrics.isInnerLandscape {
                saveError(metrics)
                PrimaryButton(title: L10n.s("保存"), height: 46) {
                    save()
                }
                .duoTrailingCommit(metrics)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .gsCard(radius: GSRadius.panel, padding: 16)
    }

    private func configureIfNeeded() {
        guard !store.createDraft.didConfigure else { return }
        store.createDraft.didConfigure = true
        sheetOpenedAt = Date()
        if lockToGoalMode || store.createSheetMode == .goal {
            mode = .goal
        } else {
            mode = store.createSheetMode
        }
        if let preferred = store.createSheetPreferredGoalID {
            selectedGoalID = preferred
        } else {
            selectedGoalID = goals.first(where: \.isPrimary)?.id ?? goals.first?.id
        }
        let day = store.createSheetScheduledDate
        taskStartDate = day
        taskEndDate = day
        syncMilestoneSelection(for: selectedGoalID)
        clampTaskDatesToSelectedMilestone()
        if mode == .goal && store.createSheetEntry == .oneLiner && GoalstarFeatureFlags.showsOnDeviceGoalDraftEntry {
            oneLinerFocused = true
        } else {
            titleFocused = false
            oneLinerFocused = false
        }
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-openCreateGoal") {
            titleFocused = false
            oneLinerFocused = false
            DispatchQueue.main.async {
                titleFocused = false
                oneLinerFocused = false
                UIApplication.shared.sendAction(
                    #selector(UIResponder.resignFirstResponder),
                    to: nil,
                    from: nil,
                    for: nil
                )
            }
        }
        #endif
    }

    private func requestMode(_ newMode: CreateFormMode) {
        guard newMode != mode else { return }
        if newMode == .task && lockToGoalMode { return }
        if showConfirm {
            pendingMode = newMode
            pendingDismiss = false
            if draftIsDirty {
                presentDiscardDialog()
            } else {
                confirmDiscard()
            }
            return
        }
        if phase == .generating {
            cancelGenerate()
        }
        mode = newMode
    }

    private func attemptClose() {
        if showConfirm {
            pendingMode = nil
            if draftIsDirty {
                pendingDismiss = true
                presentDiscardDialog()
            } else {
                GoalstarAnalytics.track("goal_ai_discard", ["edited": "false"])
                store.clearCreateSheetPreferences()
                dismiss()
            }
            return
        }
        if phase == .generating {
            cancelGenerate()
        }
        store.clearCreateSheetPreferences()
        dismiss()
    }

    private func presentDiscardDialog() {
        discardRequest = DiscardRequest(dismissSheet: pendingDismiss, nextMode: pendingMode)
        showDiscard = true
    }

    private func confirmDiscard() {
        let armed = discardRequest.dismissSheet || discardRequest.nextMode != nil
        let request = armed
            ? discardRequest
            : DiscardRequest(dismissSheet: pendingDismiss, nextMode: pendingMode)
        showDiscard = false
        discardRequest = DiscardRequest()
        showRegenWall = false
        GoalstarAnalytics.track("goal_ai_discard", ["edited": draftIsDirty ? "true" : "false"])
        generateTask?.cancel()
        generateTask = nil
        isRegenerating = false
        phase = .editing
        let shouldDismiss = request.dismissSheet
        let nextMode = request.nextMode
        pendingDismiss = false
        pendingMode = nil
        if shouldDismiss {
            store.clearCreateSheetPreferences()
            dismiss()
            return
        }
        if let nextMode {
            mode = nextMode
        }
    }

    private func startGenerate(regenerating: Bool) {
        let sentence = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !sentence.isEmpty else { return }
        if regenerating && !canRegenerateNow() {
            GoalstarAnalytics.track("goal_ai_regen_blocked", [
                "language": AppLanguagePreference.current.analyticsCode
            ])
            showRegenWall = true
            return
        }
        GoalstarAnalytics.track(regenerating ? "goal_ai_regen_tap" : "goal_ai_generate_tap", [
            "language": AppLanguagePreference.current.analyticsCode,
            "chips": String(chips.count)
        ])
        if regenerating {
            isRegenerating = true
        } else {
            phase = .generating
        }
        let selectedChips = chips
        let language = AppLanguagePreference.current
        generateTask?.cancel()
        generateTask = Task {
            #if GOALSTAR_TEMPLATE_DRAFT_ENTRY
            if GoalstarTemplateDraftHook.isEnabled {
                await applyTemplateDraftForUITest(
                    sentence: sentence,
                    chips: selectedChips,
                    language: language,
                    regenerating: regenerating
                )
                return
            }
            #endif
            let outcome = await OnDeviceGoalDraftGenerator.make(
                sentence: sentence,
                chips: selectedChips,
                language: language
            )
            if Task.isCancelled { return }
            apply(outcome, regenerating: regenerating)
        }
    }

    #if GOALSTAR_TEMPLATE_DRAFT_ENTRY
    /// Replaces only the draft source. Quota, cancel, and apply stay on the product path.
    private func applyTemplateDraftForUITest(
        sentence: String,
        chips: Set<GoalContextChip>,
        language: AppLanguage,
        regenerating: Bool
    ) async {
        let started = Date()
        do {
            try await Task.sleep(nanoseconds: GoalstarTemplateDraftHook.cancelWindowNanoseconds)
        } catch {
            return
        }
        if Task.isCancelled { return }
        let template = GoalDraftTemplates.make(sentence: sentence, chips: chips, language: language)
        let milliseconds = max(0, Int(Date().timeIntervalSince(started) * 1000))
        apply(
            .ready(
                template,
                source: .template,
                failureReason: "uitest-template",
                generateMilliseconds: milliseconds
            ),
            regenerating: regenerating
        )
    }
    #endif

    private func canRegenerateNow() -> Bool {
        #if GOALSTAR_TEMPLATE_DRAFT_ENTRY
        if GoalstarTemplateDraftHook.isEnabled {
            return RegenQuotaStore.canRegenerate(
                isPro: store.isPro,
                defaults: GoalstarTemplateDraftHook.regenDefaults
            )
        }
        #endif
        return RegenQuotaStore.canRegenerate(isPro: store.isPro)
    }

    private func remainingRegenCount() -> Int? {
        #if GOALSTAR_TEMPLATE_DRAFT_ENTRY
        if GoalstarTemplateDraftHook.isEnabled {
            return RegenQuotaStore.remaining(
                isPro: store.isPro,
                defaults: GoalstarTemplateDraftHook.regenDefaults
            )
        }
        #endif
        return RegenQuotaStore.remaining(isPro: store.isPro)
    }

    private func recordRegen() {
        #if GOALSTAR_TEMPLATE_DRAFT_ENTRY
        if GoalstarTemplateDraftHook.isEnabled {
            RegenQuotaStore.record(isPro: store.isPro, defaults: GoalstarTemplateDraftHook.regenDefaults)
            return
        }
        #endif
        RegenQuotaStore.record(isPro: store.isPro)
    }

    private func cancelGenerate() {
        generateTask?.cancel()
        generateTask = nil
        isRegenerating = false
        if phase == .generating {
            phase = .editing
        }
    }

    private func apply(_ outcome: GoalDraftOutcome, regenerating: Bool) {
        isRegenerating = false
        switch outcome {
        case .cancelled:
            if !regenerating, phase == .generating {
                phase = .editing
            }
        case .ready(let next, let source, let reason, let milliseconds):
            var properties = [
                "language": AppLanguagePreference.current.analyticsCode,
                "generate_ms": String(milliseconds),
                "source": source.rawValue
            ]
            if source == .template {
                if let reason { properties["fail_reason"] = reason }
                GoalstarAnalytics.track("goal_ai_generate_fail", properties)
                GoalstarAnalytics.track("goal_ai_fallback_template", properties)
            } else {
                GoalstarAnalytics.track("goal_ai_generate_ok", properties)
            }
            if regenerating {
                recordRegen()
            }
            draft = next
            draftBaseline = next
            confirmLimitMessage = nil
            confirmNotice = next.usedTemplateFallback ? L10n.s("已使用模板草稿，可继续修改后保存") : nil
            phase = .confirm
            mode = .goal
        }
    }

    private func useManualForm() {
        let name = draft.name.trimmingCharacters(in: .whitespacesAndNewlines)
        if !name.isEmpty { title = name }
        phase = .editing
        isRegenerating = false
        confirmNotice = nil
        showRegenWall = false
        mode = .goal
    }

    private func keepEditingDraft() {
        showDiscard = false
        discardRequest = DiscardRequest()
        pendingDismiss = false
        pendingMode = nil
    }

    private func saveDraft() {
        let edited = draft != draftBaseline
        switch store.createGoalFromDraft(draft, context: context) {
        case .success(let id):
            let elapsed = Int(Date().timeIntervalSince(sheetOpenedAt) * 1000)
            GoalstarAnalytics.track("goal_ai_edit_before_save", [
                "edited": edited ? "true" : "false"
            ])
            GoalstarAnalytics.track("goal_ai_confirm_save", [
                "create_to_save_ms": String(elapsed),
                "fallback": draft.usedTemplateFallback ? "true" : "false",
                "language": AppLanguagePreference.current.analyticsCode
            ])
            store.scheduleGoalDetail(id)
            store.clearCreateSheetPreferences()
            dismiss()
        case .failure(.emptyName):
            confirmLimitMessage = L10n.s("请输入目标名称")
        case .failure(.goalLimit):
            confirmLimitMessage = ProEntitlement.freeGoalLimitMessage
        case .failure(.persistence):
            confirmLimitMessage = L10n.s("保存失败，请重试")
        }
    }

    private func save() {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            titleError = mode == .goal || lockToGoalMode ? L10n.s("请输入目标名称") : L10n.s("请输入任务名称")
            return
        }
        titleError = nil
        if mode == .task && !lockToGoalMode {
            let goal = goals.first(where: { $0.id == selectedGoalID })
            let milestone = goal?.sortedMilestones.first(where: { $0.id == selectedMilestoneID })
            if let error = store.createTask(
                title: trimmed,
                minutes: minutes,
                goal: goal,
                milestone: milestone,
                priority: priority,
                scheduledDate: taskStartDate,
                endDate: taskEndDate,
                context: context
            ) {
                titleError = error
                return
            }
        } else {
            if let error = store.createGoal(
                name: trimmed,
                emoji: emoji.isEmpty ? "🎯" : emoji,
                category: category.isEmpty ? L10n.s("综合") : category,
                days: days,
                context: context
            ) {
                titleError = error
                return
            }
        }
        store.clearCreateSheetPreferences()
        dismiss()
    }

    private var canSaveDraftNow: Bool {
        !draft.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !isRegenerating
    }

    private func regenWallOverlay(_ metrics: DuoLayoutMetrics) -> some View {
        ZStack {
            Color.black.opacity(0.35)
                .ignoresSafeArea()
            VStack(alignment: .leading, spacing: 12) {
                Text(L10n.s("今日再生成次数已用完"))
                    .font(GSFont.semibold(GSFont.title))
                    .foregroundStyle(GSColor.textPrimary)
                    .frame(maxWidth: .infinity, alignment: .center)
                Text(L10n.s("免费每日 3 次再生成已用尽。升级 Pro 可无限再生成。"))
                    .font(GSFont.semibold(GSFont.md))
                    .foregroundStyle(GSColor.textSecondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
                Button {
                    saveDraft()
                    if confirmLimitMessage != nil {
                        showRegenWall = false
                    }
                } label: {
                    Text(L10n.s("保存"))
                        .font(GSFont.semibold(GSFont.xl))
                        .foregroundStyle(Color.white)
                        .frame(maxWidth: .infinity)
                        .frame(height: 46)
                        .background(canSaveDraftNow ? GSColor.brand : GSColor.brand.opacity(0.45))
                        .clipShape(RoundedRectangle(cornerRadius: GSRadius.panel, style: .continuous))
                }
                .buttonStyle(.plain)
                .disabled(!canSaveDraftNow)
                .duoTrailingCommit(metrics)
                Button {
                    showRegenWall = false
                    activePaywall = .regen
                } label: {
                    Text(L10n.s("升级 Pro"))
                        .font(GSFont.semibold(GSFont.xl))
                        .foregroundStyle(Color.white)
                        .frame(maxWidth: .infinity)
                        .frame(height: 46)
                        .background(GSColor.brand)
                        .clipShape(RoundedRectangle(cornerRadius: GSRadius.panel, style: .continuous))
                }
                .buttonStyle(.plain)
                .duoTrailingCommit(metrics)
                Button {
                    showRegenWall = false
                } label: {
                    Text(L10n.s("保留当前草稿并继续编辑"))
                        .font(GSFont.semibold(GSFont.base))
                        .foregroundStyle(GSColor.brand)
                        .frame(maxWidth: .infinity)
                        .frame(height: 40)
                }
                .buttonStyle(.plain)
                Button(action: useManualForm) {
                    Text(L10n.s("改用手动填写"))
                        .font(GSFont.semibold(GSFont.base))
                        .foregroundStyle(GSColor.brand)
                        .frame(maxWidth: .infinity)
                        .frame(height: 36)
                }
                .buttonStyle(.plain)
                Text(L10n.s("不挡保存 · 不挡手动"))
                    .font(GSFont.regular(GSFont.sm))
                    .foregroundStyle(GSColor.textSecondary)
                    .frame(maxWidth: .infinity, alignment: .center)
            }
            .padding(20)
            .background(GSColor.surfaceCard)
            .clipShape(RoundedRectangle(cornerRadius: GSRadius.panel, style: .continuous))
            .padding(.horizontal, 28)
            .frame(maxWidth: metrics.isInnerLandscape ? DuoLayoutMetrics.lightCardMaxWidth : .infinity)
            .frame(maxWidth: .infinity)
            .frame(maxHeight: .infinity, alignment: metrics.isInnerLandscape ? .bottom : .center)
            .padding(.bottom, metrics.isInnerLandscape ? 24 : 0)
        }
    }
}

#if GOALSTAR_TEMPLATE_DRAFT_ENTRY
private struct TemplateDraftEntryMarker: ViewModifier {
    @ViewBuilder
    func body(content: Content) -> some View {
        if GoalstarTemplateDraftHook.isEnabled {
            content.accessibilityIdentifier(GoalstarTemplateDraftHook.entryIdentifier)
        } else {
            content
        }
    }
}
#endif

struct GSTextFieldStyle: TextFieldStyle {
    func _body(configuration: TextField<_Label>) -> some View {
        configuration
            .padding(12)
            .background(GSColor.bgTertiary)
            .clipShape(RoundedRectangle(cornerRadius: GSRadius.card, style: .continuous))
            .font(GSFont.semibold(GSFont.xl))
            .foregroundStyle(GSColor.textPrimary)
    }
}

struct TomorrowPreviewSheet: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var store: AppStore
    @Query(sort: \TaskItem.sortOrder) private var allTasks: [TaskItem]

    private var tomorrowTasks: [TaskItem] {
        let cal = Calendar.current
        guard let tomorrow = cal.date(byAdding: .day, value: 1, to: cal.startOfDay(for: Date())) else {
            return []
        }
        return allTasks.filter { $0.spans(tomorrow) }
    }

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: GSSpacing.lg) {
                if tomorrowTasks.isEmpty {
                    EmptyStateCard(
                        icon: .star,
                        title: L10n.s("明天还没有安排"),
                        message: L10n.s("今晚可以先规划明天的三件事"),
                        actionTitle: L10n.s("添加任务"),
                        action: {
                            let cal = Calendar.current
                            let tomorrow = cal.date(byAdding: .day, value: 1, to: cal.startOfDay(for: Date())) ?? Date()
                            dismiss()
                            store.openCreateSheetAfterDismiss(scheduledDate: tomorrow)
                        }
                    )
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 12) {
                            SectionHeader(title: L10n.s("明日任务"))
                            ForEach(tomorrowTasks, id: \.id) { task in
                                HStack(spacing: 12) {
                                    Circle()
                                        .stroke(GSColor.border, lineWidth: 1.5)
                                        .frame(width: 22, height: 22)
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(task.title)
                                            .font(GSFont.semibold(GSFont.lg))
                                            .foregroundStyle(GSColor.textPrimary)
                                        Text(L10n.f("%d 分钟", task.durationMinutes))
                                            .font(GSFont.semibold(GSFont.sm))
                                            .foregroundStyle(GSColor.textSecondary)
                                    }
                                    Spacer()
                                }
                                .gsCard(radius: GSRadius.card, padding: 14)
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, GSSpacing.page)
            .padding(.vertical, 16)
            .duoCreateFormConstrained()
            .background(PageBackground())
            .navigationTitle(L10n.s("明日预览"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L10n.s("关闭")) { dismiss() }
                }
            }
        }
    }
}
