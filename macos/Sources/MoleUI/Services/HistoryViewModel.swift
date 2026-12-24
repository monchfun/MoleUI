import Combine
import Foundation

@MainActor
final class HistoryViewModel: ObservableObject {
    @Published private(set) var payload: HistoryPayload?
    @Published private(set) var isLoading = false
    @Published private(set) var errorMessage: String?
    @Published private(set) var lastUpdated: Date?
    @Published var query = ""
    @Published var limit = 100

    private var hasLoaded = false

    var sessions: [HistorySession] { payload?.allSessions ?? [] }
    var deletions: [HistoryDeletion] { payload?.allDeletions ?? [] }
    var displayedSessions: [HistorySession] { HistoryCatalog.sessions(sessions, query: query) }
    var displayedDeletions: [HistoryDeletion] { HistoryCatalog.deletions(deletions, query: query) }

    var totalItems: Double {
        sessions.reduce(0) { $0 + ($1.items ?? 0) }
    }

    var totalFailed: Double {
        sessions.reduce(0) { $0 + ($1.failedTasks ?? 0) }
    }

    var totalOperations: Double {
        sessions.reduce(0) { $0 + ($1.operationCount ?? 0) }
    }

    func loadIfNeeded(bridge: MoleBridge) async {
        guard !hasLoaded else { return }
        await load(bridge: bridge)
    }

    func load(bridge: MoleBridge) async {
        guard !isLoading else { return }
        isLoading = true
        errorMessage = nil
        do {
            let result = try await bridge.runJSON(
                HistoryPayload.self,
                arguments: ["history", "--json", "--limit", String(limit)]
            )
            payload = result
            lastUpdated = Date()
            hasLoaded = true
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }
}
