import Foundation

/// Central product flags. 1.1 Release keeps on-device draft entry off without deleting generate / confirm / regen / Debug template code.
enum GoalstarFeatureFlags {
    /// App Group key so a later remote or config write can enable the entry without a new binary.
    static let onDeviceGoalDraftKey = "goalstar.feature.onDeviceGoalDraft"
    /// QA launch argument. Process-lifetime only; does not persist.
    static let onDeviceGoalDraftArgument = "-goalstar-on-device-goal-draft"

    /// 1.1 Release default: off. `UserDefaults.bool` is false when the key is unset.
    static var onDeviceGoalDraftEnabled: Bool {
        if ProcessInfo.processInfo.arguments.contains(onDeviceGoalDraftArgument) {
            return true
        }
        return AppConstants.sharedDefaults.bool(forKey: onDeviceGoalDraftKey)
    }

    /// Show the one-liner only when the flag is on and the on-device model is ready.
    /// Otherwise hide it completely — no “unavailable” placeholder.
    /// Debug template hook still bypasses this so confirm / regen tests can run on simulators.
    static var showsOnDeviceGoalDraftEntry: Bool {
        #if GOALSTAR_TEMPLATE_DRAFT_ENTRY
        if GoalstarTemplateDraftHook.isEnabled {
            return true
        }
        #endif
        return onDeviceGoalDraftEnabled && OnDeviceModelAvailability.isReady
    }
}
