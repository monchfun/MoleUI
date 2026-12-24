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

enum HistoryCatalog {
    static func sessions(_ sessions: [HistorySession], query: String) -> [HistorySession] {
        let terms = terms(from: query)
        guard !terms.isEmpty else { return sessions }
        return sessions.filter { session in
            let haystack = folded([
                session.command ?? "",
                commandDisplayName(session.command),
                session.runId ?? "",
                session.startedAt ?? "",
                session.endedAt ?? "",
                session.size ?? "",
                session.items.map { String(format: "%.0f", $0) } ?? ""
            ].joined(separator: "\n"))
            return terms.allSatisfy(haystack.contains)
        }
    }

    static func deletions(_ deletions: [HistoryDeletion], query: String) -> [HistoryDeletion] {
        let terms = terms(from: query)
        guard !terms.isEmpty else { return deletions }
        return deletions.filter { deletion in
            let haystack = folded([
                deletion.path ?? "",
                deletion.timestamp ?? "",
                deletion.mode ?? "",
                deletion.status ?? ""
            ].joined(separator: "\n"))
            return terms.allSatisfy(haystack.contains)
        }
    }

    private static func terms(from query: String) -> [String] {
        folded(query)
            .split(whereSeparator: { $0.isWhitespace })
            .map(String.init)
    }

    private static func folded(_ value: String) -> String {
        value.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
    }
}
