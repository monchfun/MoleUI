import Foundation

struct HistoryPayload: Decodable {
    let logs: HistoryLogPaths?
    let limit: Double?
    let sessions: [HistorySession]?
    let deletions: [HistoryDeletion]?

    var allSessions: [HistorySession] { sessions ?? [] }
    var allDeletions: [HistoryDeletion] { deletions ?? [] }
}

struct HistoryLogPaths: Decodable {
    let operations: String?
    let deletions: String?
}

struct HistorySession: Decodable {
    let command: String?
    let runId: String?
    let attribution: String?
    let startedAt: String?
    let endedAt: String?
    let items: Double?
    let size: String?
    let operationCount: Double?
    let failedTasks: Double?
    let actions: [String: Double]?

    func action(_ name: String) -> Double { actions?[name] ?? 0 }
}

struct HistoryDeletion: Decodable {
    let timestamp: String?
    let mode: String?
    let status: String?
    let sizeKb: Double?
    let path: String?
}
