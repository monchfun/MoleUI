import Foundation

struct AnalyzeReport: Decodable {
    let scanStatus: String?
    let path: String?
    let overview: Bool?
    let entries: [AnalyzeEntry]?
    let largeFiles: [AnalyzeEntry]?
    let totalSize: Double?
    let totalFiles: Double?
    let durationMs: Double?

    var allEntries: [AnalyzeEntry] {
        (entries ?? []).sorted { $0.sizeBytes > $1.sizeBytes }
    }

    var allLargeFiles: [AnalyzeEntry] {
        (largeFiles ?? []).sorted { $0.sizeBytes > $1.sizeBytes }
    }
}

struct AnalyzeEntry: Decodable, Hashable {
    let scanStatus: String?
    let name: String?
    let path: String?
    let size: Double?
    let isDir: Bool?
    let lastAccess: String?
    let cleanable: Bool?

    var sizeBytes: Double { size ?? 0 }
    var displayName: String {
        let value = name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return value.isEmpty ? (path ?? "未命名") : value
    }
}
