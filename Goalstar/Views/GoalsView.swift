import SwiftUI
import SwiftData

struct GoalsView: View {
    @Environment(\.modelContext) private var context
    @EnvironmentObject private var store: AppStore
    @Query(sort: \Goal.createdAt)
    private var goals: [Goal]
    @Query(sort: \TaskItem.sortOrder)
    private var allTasks: [TaskItem]
    @Query(sort: \FocusSession.startedAt, order: .reverse)
    private var sessions: [FocusSession]

    @State private var detailGoalID: UUID?
    /// Bool-bound confirm (like GoalDetailView). Do not drive the dialog off an optional Goal —
    /// SwiftUI clears optional-based `isPresented` before the confirm action runs.
    @State private var showArchiveConfirm = false
    @State private var pendingArchiveGoalID: UUID?
    @State private var isRefreshing = false

    private var active: [Goal] { goals.filter { !$0.isCompleted } }
    private var completed: [Goal] { goals.filter(\.isCompleted) }
    private var isFullyEmpty: Bool { active.isEmpty && completed.isEmpty }

    private var detailGoal: Goal? {
        guard let detailGoalID else { return nil }
        return goals.first { $0.id == detailGoalID }
    }

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            PageBackground()
            DuoReader { metrics in
                ZStack(alignment: .bottomTrailing) {
                    if !isRefreshing, isFullyEmpty, metrics.isInner {
                        innerEmptyCanvas(metrics)
                    } else {
                        populatedCanvas(metrics)
                    }

                    FABButton { store.openCreateSheet(mode: .goal) }
                        .duoFABPadding(metrics)
                }
            }
        }
        .onChange(of: store.showGoalDetail) { _, show in
            if show, let id = store.selectedGoalID {
                detailGoalID = id
                store.showGoalDetail = false
            }
        }
        .onAppear {
            if store.showGoalDetail, let id = store.selectedGoalID {
                detailGoalID = id
                store.showGoalDetail = false
            }
        }
        .sheet(isPresented: Binding(
            get: { detailGoalID != nil && detailGoal != nil },
            set: { if !$0 { detailGoalID = nil } }
        )) {
            if let goal = detailGoal {
                GoalDetailView(
                    goal: goal,
                    allGoals: goals,
                    allTasks: allTasks,
                    sessions: sessions
                )
                .environmentObject(store)
                .duoSheetPresentation(compactDetents: [.large])
            }
        }
        .onChange(of: detailGoalID) { _, id in
            if let id, goals.first(where: { $0.id == id }) == nil {
                detailGoalID = nil
            }
        }
        .confirmationDialog(
            L10n.s("归档后目标将移至已归档列表"),
            isPresented: $showArchiveConfirm,
            titleVisibility: .visible
        ) {
            Button(L10n.s("归档目标"), role: .destructive) {
                if let id = pendingArchiveGoalID,
                   let goal = goals.first(where: { $0.id == id }) {
                    store.archiveGoal(goal, context: context)
                }
                pendingArchiveGoalID = nil
            }
            Button(L10n.s("取消"), role: .cancel) {
                pendingArchiveGoalID = nil
            }
        }
    }

    private func populatedCanvas(_ metrics: DuoLayoutMetrics) -> some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: GSSpacing.lg) {
                if isRefreshing {
                    GoalsPageSkeleton()
                } else {
                    goalsGreeting

                    if active.isEmpty {
                        DuoLandscapeEmpty(metrics: metrics) {
                            emptyStateCard
                                .padding(.top, 40)
                        }
                    } else {
                        overviewCard
                        goalGrid(
                            title: L10n.s("进行中的目标"),
                            goals: active,
                            metrics: metrics,
                            archived: false
                        )
                    }

                    if !completed.isEmpty {
                        goalGrid(
                            title: L10n.s("已归档的目标"),
                            goals: completed,
                            metrics: metrics,
                            archived: true
                        )
                    }
                }
            }
            .duoPagePadding(metrics)
            .padding(.top, 8)
        }
        .skeletonRefreshable(isRefreshing: $isRefreshing) {
            await store.refreshGoalsPage(context: context, goals: goals, tasks: allTasks)
        }
    }

    /// Inner empty only. Compact / filled grids stay on `populatedCanvas`.
    private func innerEmptyCanvas(_ metrics: DuoLayoutMetrics) -> some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: GSSpacing.lg) {
                goalsGreeting
                    .fixedSize(horizontal: false, vertical: true)
                    .layoutPriority(1)

                if metrics.isInnerLandscape {
                    VStack(spacing: 0) {
                        Spacer(minLength: metrics.keepOut)
                        emptyStateCard
                            .frame(maxWidth: DuoLayoutMetrics.emptyMaxWidth)
                            .frame(maxWidth: .infinity)
                            .padding(.bottom, 8)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    innerPortraitEmptyCard(metrics)
                }
            }
            .duoPagePadding(metrics)
            .padding(.top, 8)
            .frame(minHeight: metrics.size.height, alignment: .top)
        }
        .safeAreaPadding(metrics.isInnerLandscape ? .top : [])
        .skeletonRefreshable(isRefreshing: $isRefreshing) {
            await store.refreshGoalsPage(context: context, goals: goals, tasks: allTasks)
        }
    }

    private func innerPortraitEmptyCard(_ metrics: DuoLayoutMetrics) -> some View {
        HStack(spacing: 0) {
            Color.clear
                .frame(width: metrics.paneWidth + metrics.keepOut)
            emptyStateCard
                .frame(maxWidth: metrics.paneWidth)
                .frame(width: metrics.paneWidth)
        }
    }

    private var goalsGreeting: some View {
        GreetingBar(
            title: L10n.s("我的目标"),
            subtitle: L10n.f("共 %d 个进行中 · %d 个已归档", active.count, completed.count),
            reverse: true
        )
    }

    private func goalGrid(
        title: String,
        goals: [Goal],
        metrics: DuoLayoutMetrics,
        archived: Bool
    ) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(title: title)
            LazyVGrid(columns: metrics.landscapeGridColumns, spacing: 12) {
                ForEach(goals, id: \.id) { goal in
                    Button {
                        detailGoalID = goal.id
                    } label: {
                        if archived {
                            completedRow(goal)
                        } else {
                            GoalCardView(goal: goal)
                        }
                    }
                    .buttonStyle(.plain)
                    .contextMenu {
                        if !archived {
                            Button {
                                store.setPrimaryGoal(goal, context: context, goals: self.goals)
                            } label: {
                                Label(L10n.s("设为主要目标"), systemImage: "star")
                            }
                            Button(role: .destructive) {
                                pendingArchiveGoalID = goal.id
                                showArchiveConfirm = true
                            } label: {
                                Label(L10n.s("归档"), systemImage: "archivebox")
                            }
                        }
                    }
                }
            }
        }
    }

    private var emptyStateCard: some View {
        EmptyStateCard(
            icon: .target,
            title: L10n.s("还没有进行中的目标"),
            message: L10n.s("创建目标后，今日任务会更有方向"),
            actionTitle: L10n.s("创建目标"),
            pinActionToTrailingPane: false,
            action: {
                store.openCreateSheet(mode: .goal)
            }
        )
    }

    private var overviewCard: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                SectionHeader(title: L10n.s("目标总览"))
                Spacer()
                Text(L10n.f("本周 %d%%", active.first.map { Int($0.weeklyRate * 100) } ?? 0))
                    .font(GSFont.semibold(GSFont.base))
                    .foregroundStyle(GSColor.textSecondary)
            }
            HStack(alignment: .top, spacing: GSSpacing.sm) {
                InsetStatBlock(value: "\(active.count)", label: L10n.s("进行中"))
                InsetStatBlock(value: "\(completed.count)", label: L10n.s("已归档"))
                InsetStatBlock(value: "\(goals.count)", label: L10n.s("全部"))
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        .gsCard(radius: GSRadius.panel, padding: 16)
    }

    private func completedRow(_ goal: Goal) -> some View {
        HStack(spacing: 12) {
            ZStack {
                Circle().fill(GSColor.successLight).frame(width: 24, height: 24)
                GSIcon(name: .check, size: 14, color: GSColor.success, lineWidth: 2)
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(goal.name)
                    .font(GSFont.semibold(GSFont.xl))
                    .foregroundStyle(GSColor.textPrimary)
                HStack(spacing: 6) {
                    Text(L10n.f("进度 %d%%", Int(goal.progress * 100)))
                        .font(GSFont.semibold(GSFont.sm))
                        .foregroundStyle(GSColor.textSecondary)
                    Circle().fill(GSColor.textSecondary).frame(width: 4, height: 4)
                    if let date = goal.completedAt {
                        Text(L10n.f("归档于 %@", GSFormat.shortDate(date)))
                            .font(GSFont.semibold(GSFont.sm))
                            .foregroundStyle(GSColor.textSecondary)
                    }
                }
            }
            Spacer()
            CategoryTag(
                text: "\(goal.emoji) \(goal.category)",
                color: Color(hex: goal.accentHex),
                background: Color(hex: goal.accentHex).opacity(0.12),
                compact: true
            )
        }
        .gsCard(radius: GSRadius.card, padding: 16)
    }
}
