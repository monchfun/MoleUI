import Foundation

struct UninstallApp: Decodable, Hashable, Identifiable {
    let name: String?
    let bundleID: String?
    let source: String?
    let uninstallName: String?
    let path: String?
    let size: String?

    // JSONDecoder converts `bundle_id` to `bundleId` before matching keys.
    // The explicit key keeps the Swift property's acronym spelling.
    private enum CodingKeys: String, CodingKey {
        case name
        case bundleID = "bundleId"
        case source
        case uninstallName
        case path
        case size
    }

    var id: String {
        if let path = Self.nonempty(path) { return path }
        return [source ?? "", commandName, bundleID ?? ""].joined(separator: "|")
    }

    var displayName: String {
        Self.nonempty(name) ?? Self.nonempty(path).map { ($0 as NSString).lastPathComponent } ?? "未命名应用"
    }

    var commandName: String {
        Self.nonempty(uninstallName) ?? Self.nonempty(name) ?? ""
    }

    var displayPath: String? { Self.nonempty(path) }
    var displayBundleID: String? { Self.nonempty(bundleID) }
    var displaySize: String { Self.nonempty(size) ?? "—" }
    var sizeBytes: Double? { ByteSizeParser.bytes(size) }

    var sourceLabel: String {
        switch Self.nonempty(source)?.lowercased() {
        case "homebrew": return "Homebrew"
        case "app": return "应用"
        default: return Self.nonempty(source) ?? "应用"
        }
    }

    private static func nonempty(_ value: String?) -> String? {
        guard let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines),
              !trimmed.isEmpty else { return nil }
        return trimmed
    }
}

enum UninstallSortOrder: String, CaseIterable, Identifiable {
    case largest
    case name

    var id: String { rawValue }

    var title: String {
        switch self {
        case .largest: return "按大小"
        case .name: return "按名称"
        }
    }
}

enum UninstallCatalog {
    /// Applies the same search and ordering rules to the inventory row list.
    /// Matching bundle IDs and paths lets a user narrow a large inventory
    /// without knowing the localized display name.
    static func visible(
        apps: [UninstallApp],
        query: String,
        sortOrder: UninstallSortOrder
    ) -> [UninstallApp] {
        let terms = folded(query)
            .split(whereSeparator: { $0.isWhitespace })
            .map(String.init)
        let filtered: [UninstallApp]
        if terms.isEmpty {
            filtered = apps
        } else {
            filtered = apps.filter { app in
                let haystack = folded([
                    app.displayName,
                    app.commandName,
                    app.bundleID ?? "",
                    app.path ?? "",
                    app.sourceLabel
                ].joined(separator: "\n"))
                return terms.allSatisfy(haystack.contains)
            }
        }

        switch sortOrder {
        case .largest:
            return filtered.sorted {
                let left = $0.sizeBytes ?? -1
                let right = $1.sizeBytes ?? -1
                if left != right { return left > right }
                return $0.displayName.localizedStandardCompare($1.displayName) == .orderedAscending
            }
        case .name:
            return filtered.sorted {
                $0.displayName.localizedStandardCompare($1.displayName) == .orderedAscending
            }
        }
    }

    private static func folded(_ value: String) -> String {
        value.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
    }
}

struct UninstallPlan: Decodable {
    let schemaVersion: Int?
    let command: String?
    let dryRun: Bool?
    let dataSelection: String?
    let deleteMode: String?
    let planFingerprint: String?
    let canApplyInApp: Bool?
    let applyBlockCode: String?
    let applications: [UninstallPlannedApplication]?
    let unsupported: [UninstallUnsupportedApp]?

    var dataSelectionLabel: String {
        switch dataSelection {
        case "all": return "所有可选的个人数据"
        case "none": return "不选择个人数据"
        default: return "应用自身标识的数据"
        }
    }

    var deleteModeLabel: String {
        deleteMode == "trash" ? "移入废纸篓" : (deleteMode?.isEmpty == false ? deleteMode! : "—")
    }

    var applicationList: [UninstallPlannedApplication] { applications ?? [] }
    var unsupportedList: [UninstallUnsupportedApp] { unsupported ?? [] }

    var totalSizeBytes: Double {
        applicationList.reduce(0) { $0 + max(0, $1.sizeBytes ?? 0) }
    }

    var selectedFileCount: Int {
        applicationList.reduce(0) { partial, app in
            partial + 1 + app.automaticPaths.count + app.selectedPersonalPaths.count
        }
    }

    func selectedFileCount(using personalIndices: Set<Int>) -> Int {
        applicationList.reduce(0) { partial, app in
            let selectedPersonal = app.personalPaths.enumerated().filter { offset, item in
                personalIndices.contains(item.index ?? offset)
            }.count
            return partial + 1 + app.automaticPaths.count + selectedPersonal
        }
    }

    func selectedFileCount(using selections: [Int: Set<Int>]) -> Int {
        applicationList.enumerated().reduce(0) { partial, pair in
            let (offset, app) = pair
            let appIndex = app.index ?? offset
            let selected = selections[appIndex] ?? []
            let selectedPersonal = app.personalPaths.enumerated().filter { personalOffset, item in
                selected.contains(item.index ?? personalOffset)
            }.count
            return partial + 1 + app.automaticPaths.count + selectedPersonal
        }
    }

    var applyBlockMessage: String? {
        switch applyBlockCode {
        case .none:
            return canApplyInApp == true ? nil : "Mole CLI 没有确认这份计划可以在 App 内直接执行。"
        case "requires_admin":
            return "卸载这个应用需要管理员权限。请使用“在终端中卸载”，由 Mole CLI 完成授权。"
        case "homebrew_cask":
            return "这是 Homebrew 管理的应用，需要通过 Homebrew 卸载。请使用“在终端中卸载”。"
        case "running":
            return "应用正在运行。请先退出应用，再重新预览；或使用“在终端中卸载”。"
        case "multiple_apps":
            return "App 内一次只能卸载一个应用；多个应用请在终端中处理。"
        case "unsupported":
            return "Mole CLI 无法从当前位置安全地直接卸载这个应用，请查看计划说明。"
        case "permanent_mode":
            return "App 内只执行默认的废纸篓卸载；永久删除请在终端中确认。"
        case "custom_data_selection":
            return "App 内使用默认的个人数据选择；自定义选择请在终端中完成。"
        default:
            return "当前计划不能在 App 内直接执行（\(applyBlockCode ?? "未知原因")）。"
        }
    }
}

struct UninstallPlannedApplication: Decodable, Identifiable {
    let index: Int?
    let name: String?
    let path: String?
    let bundleID: String?
    let sizeBytes: Double?
    let isRunning: Bool?
    let hasSensitiveData: Bool?
    let needsAdmin: Bool?
    let isHomebrewCask: Bool?
    let homebrewCask: String?
    let automaticFiles: [String]?
    let personalData: [UninstallPlannedPersonalData]?
    let systemReviewOnlyFiles: [String]?
    let loginItemHelpers: [String]?
    let leftoverNotes: [String]?

    var id: String { path ?? name ?? bundleID ?? "application" }

    var displayName: String {
        let value = name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !value.isEmpty { return value }
        if let path, !path.isEmpty { return (path as NSString).lastPathComponent }
        return bundleID ?? "应用"
    }

    var automaticPaths: [String] { automaticFiles ?? [] }
    var personalPaths: [UninstallPlannedPersonalData] { personalData ?? [] }
    var reviewOnlyPaths: [String] { systemReviewOnlyFiles ?? [] }
    var helperBundleIDs: [String] { loginItemHelpers ?? [] }
    var notes: [String] { leftoverNotes ?? [] }

    var selectedPersonalPaths: [String] {
        personalPaths.filter { $0.selected == true }.map(\.path)
    }

    var keptPersonalPaths: [String] {
        personalPaths.filter { $0.selected != true }.map(\.path)
    }
}

struct UninstallPlannedPersonalData: Decodable, Identifiable {
    let index: Int?
    let path: String
    let selected: Bool?

    var id: String { path }
}

struct UninstallUnsupportedApp: Decodable, Identifiable {
    let name: String?
    let reason: String?
    let detail: String?

    var id: String { [name ?? "", reason ?? "", detail ?? ""].joined(separator: "|") }

    var displayName: String {
        let value = name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return value.isEmpty ? "未命名应用" : value
    }

    var reasonText: String {
        switch reason {
        case "official_uninstaller":
            let vendor = detail?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            return vendor.isEmpty ? "需要应用官方卸载器" : "需要 \(vendor) 官方卸载器"
        case "manual_removal":
            return "Mole 无法从当前位置安全移除，请在 Finder 中移到废纸篓"
        default:
            return detail?.isEmpty == false ? detail! : "此应用不能在 App 内直接卸载"
        }
    }
}
