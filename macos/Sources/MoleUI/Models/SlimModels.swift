import Foundation

struct SlimPlan: Decodable {
    let schemaVersion: Int?
    let command: String?
    let dryRun: Bool?
    let planFingerprint: String?
    let canApplyInApp: Bool?
    let applyBlockCode: String?
    let totalSizeBytes: Double?
    let candidates: [SlimCandidate]?

    var candidateList: [SlimCandidate] { candidates ?? [] }

    var allowsInAppApply: Bool {
        canApplyInApp == true
            && applyBlockCode == nil
            && !candidateList.isEmpty
            && planFingerprint?.isEmpty == false
    }

    var applyBlockMessage: String? {
        switch applyBlockCode {
        case nil:
            return allowsInAppApply ? nil : "当前没有可以瘦身的应用。"
        case "no_candidates":
            return "没有发现带 Intel 代码的通用应用。"
        default:
            return "当前瘦身计划不能在 App 内直接执行（\(applyBlockCode ?? "未知原因")）。"
        }
    }
}

struct SlimCandidate: Decodable, Identifiable {
    let index: Int
    let path: String
    let name: String?
    let sizeBytes: Double?
    let teamID: String?

    private enum CodingKeys: String, CodingKey {
        case index
        case path
        case name
        case sizeBytes
        case teamID = "teamId"
    }

    var id: Int { index }

    var displayName: String {
        let value = name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !value.isEmpty { return value }
        return ((path as NSString).lastPathComponent as NSString).deletingPathExtension
    }
}
