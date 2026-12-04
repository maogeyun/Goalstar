import SwiftUI
import SwiftData

struct TaskDetailSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @EnvironmentObject private var store: AppStore

    let task: TaskItem
    var goals: [Goal]
    var allTasks: [TaskItem]

    @State private var notes: String = ""
    @State private var reminderMinutes: Int = 0
    @State private var selectedGoalID: UUID?
    @State private var selectedMilestoneID: UUID?
    @State private var taskStartDate = Calendar.current.startOfDay(for: Date())
    @State private var taskEndDate = Calendar.current.startOfDay(for: Date())
    @State private var dateError: String?
    @State private var didSave = false
    @State private var showDeleteConfirm = false
    @State private var showSkipConfirm = false

    private var isDoneLike: Bool { task.status.isDoneLike }
    private var isSkipped: Bool { task.status == .skipped }
    private var isDone: Bool { task.status == .done }

    var body: some View {
        NavigationStack {
            DuoReader { metrics in
                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: GSSpacing.lg) {
                        headerCard
                        scheduleCard
                        associationCard
                        notesCard
                        reminderCard
                        actionsCard
                            .duoTrailingCommit(metrics)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, metrics.margin)
                    .padding(.top, 8)
                    .padding(.bottom, 32)
                    .duoCreateFormConstrained()
                }
            }
            .background(PageBackground())
            .navigationTitle(L10n.s("任务详情"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L10n.s("关闭")) {
                        saveAndDismiss()
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(L10n.s("保存")) {
                        saveAndDismiss()
                    }
                    .fontWeight(.semibold)
                }
            }
            .onAppear {
                notes = task.notes
                reminderMinutes = task.reminderMinutes ?? 0
                selectedGoalID = task.goal?.id
                selectedMilestoneID = task.milestoneID
                taskStartDate = Calendar.current.startOfDay(for: task.scheduledDate)
                taskEndDate = Calendar.current.startOfDay(for: task.endDate)
                didSave = false
            }
            .onDisappear {
                if !didSave {
                    _ = saveMeta()
                }
            }
            .confirmationDialog(L10n.s("确定跳过此任务？"), isPresented: $showSkipConfirm, titleVisibility: .visible) {
                Button(L10n.s("跳过"), role: .destructive) {
                    didSave = true
                    store.skipTask(task, context: context, goals: goals, allTasks: allTasks)
                    dismiss()
                }
                Button(L10n.s("取消"), role: .cancel) {}
            } message: {
                Text(L10n.s("跳过后任务会从今日列表隐藏，可在「已跳过」分区恢复。"))
            }
            .confirmationDialog(L10n.s("确定删除此任务？"), isPresented: $showDeleteConfirm, titleVisibility: .visible) {
                Button(L10n.s("删除任务"), role: .destructive) {
                    didSave = true
                    store.deleteTask(task, context: context)
                    dismiss()
                }
                Button(L10n.s("取消"), role: .cancel) {}
            } message: {
                Text(L10n.s("删除后不可恢复。"))
            }
        }
    }

    private var selectedGoal: Goal? {
        goals.first(where: { $0.id == selectedGoalID })
    }

    private var previewMilestone: GoalMilestone? {
        if let selectedMilestoneID,
           let milestone = selectedGoal?.sortedMilestones.first(where: { $0.id == selectedMilestoneID }) {
            return milestone
        }
        return selectedGoal?.sortedMilestones.first(where: { !$0.isCompleted })
    }

    private var constrainingMilestone: GoalMilestone? {
        if let selectedMilestoneID,
           let milestone = selectedGoal?.sortedMilestones.first(where: { $0.id == selectedMilestoneID }) {
            return milestone
        }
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

    private var headerCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(task.title)
                .font(GSFont.semibold(GSFont.hero))
                .foregroundStyle(GSColor.textPrimary)
                .fixedSize(horizontal: false, vertical: true)

            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    CategoryTag(
                        text: L10n.f("%d 分钟", task.durationMinutes),
                        color: GSColor.textSecondary,
                        background: GSColor.bgTertiary,
                        compact: true
                    )
                    CategoryTag(
                        text: GSFormat.dateRangeLabel(start: taskStartDate, end: taskEndDate),
                        color: GSColor.textSecondary,
                        background: GSColor.bgTertiary,
                        compact: true
                    )
                }
                CategoryTag(
                    text: statusText,
                    color: statusTagColor,
                    background: statusTagBackground,
                    compact: true
                )
            }

            if selectedGoal != nil || previewMilestone != nil {
                HStack(spacing: 6) {
                    if let goal = selectedGoal {
                        CategoryTag(
                            text: "\(goal.emoji) \(goal.name)",
                            color: Color(hex: goal.accentHex),
                            background: Color(hex: goal.accentHex).opacity(0.12)
                        )
                    }
                    if let milestone = previewMilestone {
                        CategoryTag(
                            text: milestone.title,
                            color: GSColor.textSecondary,
                            background: GSColor.bgTertiary
                        )
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .gsCard(radius: GSRadius.panel, padding: 16)
    }

    private var scheduleCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            SectionHeader(title: L10n.s("时间安排"))
            DatePickerFormRow(
                title: L10n.s("开始日期"),
                selection: $taskStartDate,
                range: taskDateBounds
            )
            .onChange(of: taskStartDate) { _, newValue in
                if taskEndDate < newValue { taskEndDate = newValue }
                clampDates()
                dateError = nil
            }
            DatePickerFormRow(
                title: L10n.s("结束日期"),
                selection: $taskEndDate,
                range: taskEndDateRange
            )
            .onChange(of: taskEndDate) { _, _ in
                clampDates()
                dateError = nil
            }
            if let range = taskDateBounds {
                Text(L10n.f("需在阶段范围内：%@", GSFormat.dateRangeLabel(start: range.lowerBound, end: range.upperBound)))
                    .font(GSFont.semibold(GSFont.md))
                    .foregroundStyle(GSColor.textSecondary)
            }
            if let dateError {
                Text(dateError)
                    .font(GSFont.semibold(GSFont.md))
                    .foregroundStyle(GSColor.danger)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .gsCard(radius: GSRadius.panel, padding: 16)
    }

    private var associationCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            SectionHeader(title: L10n.s("关联信息"))

            MenuPickerFormRow(title: L10n.s("关联目标"), selection: $selectedGoalID) {
                Text(L10n.s("无")).tag(UUID?.none)
                ForEach(goals, id: \.id) { goal in
                    Text("\(goal.emoji) \(goal.name)")
                        .lineLimit(1)
                        .tag(Optional(goal.id))
                }
            }
            .onChange(of: selectedGoalID) { _, newValue in
                syncMilestoneSelection(for: newValue)
            }

            if let goal = selectedGoal, !goal.sortedMilestones.isEmpty {
                MenuPickerFormRow(title: L10n.s("关联阶段"), selection: $selectedMilestoneID) {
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
                    clampDates()
                }
            } else if selectedGoal != nil {
                DetailFormRow(label: L10n.s("关联阶段")) {
                    Text(L10n.s("暂无阶段"))
                        .font(GSFont.semibold(GSFont.md))
                        .foregroundStyle(GSColor.textSecondary)
                        .lineLimit(1)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .gsCard(radius: GSRadius.panel, padding: 16)
    }

    private var notesCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(title: L10n.s("备注"))
            TextField(L10n.s("补充说明（可选）"), text: $notes, axis: .vertical)
                .lineLimit(3...6)
                .textFieldStyle(GSTextFieldStyle())
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .gsCard(radius: GSRadius.panel, padding: 16)
    }

    private var reminderCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(title: L10n.s("提醒"))
            DetailFormRow(label: L10n.s("提醒")) {
                HStack(spacing: 8) {
                    Text(reminderMinutes == 0 ? L10n.s("不提醒") : L10n.f("%d 分钟后", reminderMinutes))
                        .font(GSFont.semibold(GSFont.lg))
                        .foregroundStyle(GSColor.textPrimary)
                        .lineLimit(1)
                    Stepper("", value: $reminderMinutes, in: 0...180, step: 5)
                        .labelsHidden()
                        .fixedSize()
                }
            }
            Text(L10n.s("仅作备注，不会发送系统通知"))
                .font(GSFont.semibold(GSFont.sm))
                .foregroundStyle(GSColor.textSecondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .gsCard(radius: GSRadius.panel, padding: 16)
    }

    private var actionsCard: some View {
        VStack(spacing: 10) {
            if isSkipped {
                PrimaryButton(title: L10n.s("取消跳过"), icon: .check) {
                    didSave = true
                    store.unskipTask(task, context: context, goals: goals, allTasks: allTasks)
                    dismiss()
                }
            } else {
                PrimaryButton(title: isDone ? L10n.s("标为未完成") : L10n.s("完成任务"), icon: .check) {
                    _ = saveMeta()
                    didSave = true
                    store.toggleTask(task, context: context, goals: goals, allTasks: allTasks)
                    dismiss()
                }
            }

            if !isDoneLike {
                PrimaryButton(title: L10n.s("开始专注"), icon: .play, filled: false) {
                    _ = saveMeta()
                    didSave = true
                    dismiss()
                    store.startFocusForTask(task)
                }
            }

            if !isDoneLike {
                HStack(spacing: 10) {
                    OutlineActionButton(title: L10n.s("延后到明天")) {
                        didSave = true
                        store.deferTask(task, context: context)
                        dismiss()
                    }
                    OutlineActionButton(title: task.isPinned ? L10n.s("取消置顶") : L10n.s("置顶")) {
                        store.pinTask(task, context: context)
                    }
                }
                HStack(spacing: 10) {
                    OutlineActionButton(title: task.isLockCandidate ? L10n.s("取消锁屏候选") : L10n.s("设为锁屏候选")) {
                        store.setLockCandidate(task, context: context)
                    }
                    if !isSkipped {
                        OutlineActionButton(title: L10n.s("跳过")) {
                            showSkipConfirm = true
                        }
                    }
                }
            }

            DestructiveActionButton(title: L10n.s("删除任务")) {
                showDeleteConfirm = true
            }
        }
        .frame(maxWidth: .infinity)
        .gsCard(radius: GSRadius.panel, padding: 16)
    }

    private var statusText: String {
        switch task.status {
        case .todo: return L10n.s("待办")
        case .inProgress: return L10n.s("进行中")
        case .done: return L10n.s("已完成")
        case .skipped: return L10n.s("已跳过")
        }
    }

    private var statusTagColor: Color {
        switch task.status {
        case .todo, .inProgress: return GSColor.brand
        case .done: return GSColor.successDark
        case .skipped: return GSColor.textSecondary
        }
    }

    private var statusTagBackground: Color {
        switch task.status {
        case .todo, .inProgress: return GSColor.brandLight
        case .done: return GSColor.successLight
        case .skipped: return GSColor.bgTertiary
        }
    }

    private func syncMilestoneSelection(for goalID: UUID?) {
        guard let goal = goals.first(where: { $0.id == goalID }) else {
            selectedMilestoneID = nil
            return
        }
        selectedMilestoneID = goal.sortedMilestones.first(where: { !$0.isCompleted })?.id
        clampDates()
    }

    private func clampDates() {
        let (start, end) = store.clampTaskDates(
            start: taskStartDate,
            end: taskEndDate,
            to: constrainingMilestone
        )
        taskStartDate = start
        taskEndDate = end
    }

    private func saveAndDismiss() {
        guard saveMeta() else { return }
        didSave = true
        dismiss()
    }

    @discardableResult
    private func saveMeta() -> Bool {
        let goal = goals.first(where: { $0.id == selectedGoalID })
        let milestone = goal?.sortedMilestones.first(where: { $0.id == selectedMilestoneID })
        if let error = store.updateTaskDates(
            task,
            start: taskStartDate,
            end: taskEndDate,
            milestone: milestone ?? constrainingMilestone,
            context: context
        ) {
            dateError = error
            return false
        }
        store.updateTaskNotes(task, notes: notes, context: context)
        store.updateTaskReminder(task, minutes: reminderMinutes == 0 ? nil : reminderMinutes, context: context)
        store.updateTaskAssociation(task, goal: goal, milestone: milestone, context: context)
        dateError = nil
        return true
    }
}
