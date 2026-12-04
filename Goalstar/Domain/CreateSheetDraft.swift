import Foundation

enum GoalCreatePhase: Equatable {
    case editing
    case generating
    case confirm
}

/// Scene-level CreateSheet form so fold / rotate does not rebuild `@State` and drop input.
struct CreateSheetDraft: Equatable {
    var mode: CreateFormMode = .task
    var title = ""
    var minutes = 25
    var days = 30
    var category = ""
    var emoji = "📖"
    var selectedGoalID: UUID?
    var selectedMilestoneID: UUID?
    var priority = false
    var taskStartDate = Calendar.current.startOfDay(for: Date())
    var taskEndDate = Calendar.current.startOfDay(for: Date())
    var endDate = Calendar.current.date(byAdding: .day, value: 30, to: Date()) ?? Date()
    var titleError: String?
    var prompt = ""
    var chips: Set<GoalContextChip> = []
    var phase: GoalCreatePhase = .editing
    var draft = GoalDraftDTO.empty
    var draftBaseline = GoalDraftDTO.empty
    var confirmNotice: String?
    var confirmLimitMessage: String?
    var isRegenerating = false
    var sheetOpenedAt = Date()
    var didConfigure = false
    var showRegenWall = false
}
