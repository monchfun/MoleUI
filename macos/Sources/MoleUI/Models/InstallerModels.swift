import Foundation

struct InstallerPlan: Decodable {
    let schemaVersion: Int?
    let command: String?
    let dryRun: Bool?
    let planFingerprint: String?
    let canApplyInApp: Bool?
    let applyBlockCode: String?
    let totalSizeBytes: Double?
    let candidates: [InstallerCandidate]?

    var candidateList: [InstallerCandidate] { candidates ?? [] }

    var allowsInAppApply: Bool {
        canApplyInApp == true
            && applyBlockCode == nil
            && !candidateList.isEmpty
            && planFingerprint?.isEmpty == false
    }

    var applyBlockMessage: String? {
        switch applyBlockCode {
        case nil:
            return allowsInAppApply ? nil : "当前没有可以清理的安装包。"
        case "no_candidates":
            return "没有发现可清理的安装包。"
        default:
            return "当前安装包计划不能在 App 内直接执行（\(applyBlockCode ?? "未知原因")）。"
        }
    }
}

struct InstallerCandidate: Decodable, Identifiable {
    let index: Int
    let path: String
    let sizeBytes: Double?
    let source: String?

    var id: Int { index }

    var displayName: String {
        let leaf = (path as NSString).lastPathComponent
        if source?.lowercased() == "homebrew",
           let separator = leaf.range(of: "--") {
            return String(leaf[separator.upperBound...])
        }
        return leaf
    }

    var sourceLabel: String {
        let value = source?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return value.isEmpty ? "安装包" : value
    }
}
