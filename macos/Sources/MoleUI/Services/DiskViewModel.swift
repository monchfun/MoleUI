import AppKit
import Combine
import Foundation

@MainActor
final class DiskViewModel: ObservableObject {
    @Published var path: String
    @Published private(set) var report: AnalyzeReport?
    @Published private(set) var isScanning = false
    @Published private(set) var errorMessage: String?
    @Published private(set) var lastUpdated: Date?

    private var controller: CLIProcessController?
    private var scanTask: Task<Void, Never>?
    private var scanToken = UUID()
    private var cancelRequested = false

    init() {
        let home = FileManager.default.homeDirectoryForCurrentUser
        let downloads = home.appendingPathComponent("Downloads", isDirectory: true)
        path = FileManager.default.fileExists(atPath: downloads.path) ? downloads.path : home.path
    }

    var entries: [AnalyzeEntry] { report?.allEntries ?? [] }
    var largeFiles: [AnalyzeEntry] { report?.allLargeFiles ?? [] }

    func pickDirectory() {
        let panel = NSOpenPanel()
        panel.title = "选择要分析的文件夹"
        panel.message = "Mole CLI 只会扫描这个文件夹并输出统计结果。"
        panel.prompt = "选择"
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.canCreateDirectories = false
        panel.directoryURL = URL(fileURLWithPath: expandedPath, isDirectory: true)
        if panel.runModal() == .OK, let url = panel.url {
            path = url.path
        }
    }

    func scan(bridge: MoleBridge, target: String? = nil) {
        if isScanning { cancelScan() }

        let requested = (target ?? path).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !requested.isEmpty else {
            errorMessage = "请输入要分析的文件夹路径。"
            return
        }
        let expanded = (requested as NSString).expandingTildeInPath
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: expanded, isDirectory: &isDirectory),
              isDirectory.boolValue else {
            errorMessage = "找不到文件夹：\(expanded)"
            return
        }

        path = expanded
        let token = UUID()
        scanToken = token
        cancelRequested = false
        errorMessage = nil
        report = nil
        lastUpdated = nil
        isScanning = true

        let processController = CLIProcessController()
        controller = processController

        scanTask = Task { [weak self] in
            guard let self else { return }
            do {
                let result = try await ProcessRunner.run(
                    executable: bridge.moleExecutableURL,
                    arguments: ["analyze", "--json", "--", expanded],
                    workingDirectory: bridge.cliRoot,
                    controller: processController
                )
                guard self.scanToken == token else { return }
                if self.cancelRequested || Task.isCancelled {
                    self.finishCancelledScan()
                    return
                }
                guard result.exitCode == 0 else {
                    throw MoleBridgeError.commandFailed(MoleBridge.diagnostic(from: result))
                }
                let decoded = try JSONDecoder.mole.decode(AnalyzeReport.self, from: Data(result.stdout.utf8))
                guard self.scanToken == token else { return }
                self.report = decoded
                self.lastUpdated = Date()
                if let actual = decoded.path { self.path = actual }
            } catch {
                guard self.scanToken == token else { return }
                if self.cancelRequested || Task.isCancelled {
                    self.finishCancelledScan()
                } else {
                    self.errorMessage = error.localizedDescription
                }
            }
            if self.scanToken == token {
                self.isScanning = false
                self.controller = nil
                self.scanTask = nil
            }
        }
    }

    func cancelScan() {
        guard isScanning else { return }
        cancelRequested = true
        scanToken = UUID()
        controller?.cancel()
        controller = nil
        scanTask?.cancel()
        scanTask = nil
        isScanning = false
    }

    private func finishCancelledScan() {
        isScanning = false
        errorMessage = nil
        controller = nil
        scanTask = nil
    }

    private var expandedPath: String {
        (path as NSString).expandingTildeInPath
    }
}
