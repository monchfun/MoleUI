import Foundation

struct OptimizePlan: Decodable {
    let schemaVersion: Int?
    let command: String?
    let dryRun: Bool?
    let planFingerprint: String?
    let canApplyInApp: Bool?
    let applyBlockCode: String?
    let summary: OptimizePlanSummary?
    let tasks: [OptimizeTaskPlan]

    var taskCount: Int { summary?.total ?? tasks.count }

    var allowsInAppApply: Bool {
        guard canApplyInApp == true,
              applyBlockCode == nil,
              let fingerprint = planFingerprint,
              !fingerprint.isEmpty,
              summary?.failed ?? 0 == 0 else { return false }
        return true
    }

    var applyBlockMessage: String? {
        switch applyBlockCode {
        case nil:
            return allowsInAppApply ? nil : "Mole CLI 没有确认这份优化计划可以直接执行。"
        case "preview_failed":
            return "只读预览中有任务失败，请重新预览或使用“在终端中运行”。"
        default:
            return "当前优化计划不能在 App 内直接执行（\(applyBlockCode ?? "未知原因")）。"
        }
    }
}

struct OptimizePlanSummary: Decodable {
    let total: Int?
    let applied: Int?
    let unchanged: Int?
    let skipped: Int?
    let unavailable: Int?
    let attention: Int?
    let failed: Int?

    func count(for outcome: String) -> Int {
        switch outcome {
        case "applied": return applied ?? 0
        case "unchanged": return unchanged ?? 0
        case "skipped": return skipped ?? 0
        case "unavailable": return unavailable ?? 0
        case "attention": return attention ?? 0
        case "failed": return failed ?? 0
        default: return 0
        }
    }
}

struct OptimizeTaskPlan: Decodable, Identifiable {
    let id: String
    let title: String?
    let description: String?
    let whitelistName: String?
    let safeForAutomaticExecution: Bool?
    let outcome: String?

    var displayName: String {
        let value = title?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return value.isEmpty ? id : value
    }

    var normalizedOutcome: String {
        let value = outcome?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() ?? ""
        return value.isEmpty ? "unknown" : value
    }

    var outcomeLabel: String {
        switch normalizedOutcome {
        case "applied": return "将执行"
        case "unchanged": return "无需处理"
        case "skipped": return "已跳过"
        case "unavailable": return "当前不可用"
        case "attention": return "需要留意"
        case "failed": return "预览失败"
        default: return outcome ?? "未知"
        }
    }

    var outcomeSymbol: String {
        switch normalizedOutcome {
        case "applied": return "play.circle.fill"
        case "unchanged": return "checkmark.circle"
        case "skipped": return "minus.circle"
        case "unavailable": return "slash.circle"
        case "attention": return "exclamationmark.triangle"
        case "failed": return "xmark.circle"
        default: return "questionmark.circle"
        }
    }
}
