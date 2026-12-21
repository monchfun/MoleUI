import Combine
import Foundation
import SwiftUI

struct CLICommand: Identifiable {
    let id: String
    let title: String
    let summary: String
    let symbol: String
    let tint: Color
    let previewArgs: [String]
    let liveArgs: [String]
    let note: String
}

@MainActor
final class ConsoleViewModel: ObservableObject {
    let commands: [CLICommand] = [
        CLICommand(
            id: "clean",
            title: "清理预览",
            summary: "查看缓存、日志与旧文件的可回收空间",
            symbol: "sparkles",
            tint: .moleAccent,
            previewArgs: ["clean", "--dry-run"],
            liveArgs: ["clean"],
            note: "清理会永久删除经确认的文件。请先看预览。"
        ),
        CLICommand(
            id: "optimize",
            title: "优化预览",
            summary: "列出可安全执行的系统维护任务",
            symbol: "gauge.with.dots.needle.67percent",
            tint: .moleSky,
            previewArgs: ["optimize", "--dry-run"],
            liveArgs: ["optimize"],
            note: "部分维护任务需要管理员授权。"
        ),
        CLICommand(
            id: "purge",
            title: "项目产物预览",
            summary: "查找 node_modules、target 等可重建产物",
            symbol: "hammer",
            tint: .moleViolet,
            previewArgs: ["purge", "--dry-run"],
            liveArgs: ["purge"],
            note: "项目产物默认永久删除，请仔细检查候选列表。"
        ),
        CLICommand(
            id: "installer",
            title: "安装包预览",
            summary: "查找 DMG、PKG、ISO 等安装包文件",
            symbol: "shippingbox",
            tint: .moleAmber,
            previewArgs: ["installer", "--dry-run"],
            liveArgs: ["installer"],
            note: "安装包清理默认永久删除。"
        ),
        CLICommand(
            id: "slim",
            title: "应用瘦身预览",
            summary: "查看 Apple Silicon 上可移除的 Intel 代码",
            symbol: "scissors",
            tint: .moleRose,
            previewArgs: ["slim", "--dry-run"],
            liveArgs: ["slim"],
            note: "会修改所选 App 的副本；需要 Developer ID 签名应用。"
        )
    ]

    @Published var selectedID: String = "clean"
    @Published private(set) var output: String = ""
    @Published private(set) var isRunning = false
    @Published private(set) var exitCode: Int32?
    @Published private(set) var duration: TimeInterval?
    @Published private(set) var errorMessage: String?
    @Published private(set) var runningTitle: String?
    @Published var terminalMessage: String?

    private var controller: CLIProcessController?
    private var task: Task<Void, Never>?
    private var runToken = UUID()
    private var stopRequested = false
    private var startedAt: Date?

    var selected: CLICommand {
        commands.first(where: { $0.id == selectedID }) ?? commands[0]
    }

    var previewCommandLine: String {
        (["mo"] + selected.previewArgs).joined(separator: " ")
    }

    var liveCommandLine: String {
        (["mo"] + selected.liveArgs).joined(separator: " ")
    }

    func select(_ command: CLICommand) {
        guard command.id != selectedID else { return }
        if isRunning { stop() }
        selectedID = command.id
        output = ""
        exitCode = nil
        duration = nil
        errorMessage = nil
        runningTitle = nil
        terminalMessage = nil
    }

    func runPreview(bridge: MoleBridge) {
        guard !isRunning else { return }
        guard bridge.isCLIAvailable else {
            errorMessage = MoleBridgeError.cliMissing.localizedDescription
            return
        }

        let command = selected
        let token = UUID()
        runToken = token
        stopRequested = false
        output = ""
        exitCode = nil
        duration = nil
        errorMessage = nil
        terminalMessage = nil
        runningTitle = command.title
        startedAt = Date()
        isRunning = true

        let processController = CLIProcessController()
        controller = processController

        task = Task { [weak self] in
            guard let self else { return }
            do {
                let result = try await ProcessRunner.run(
                    executable: bridge.moleExecutableURL,
                    arguments: command.previewArgs,
                    workingDirectory: bridge.cliRoot,
                    controller: processController,
                    onOutput: { [weak self] chunk in
                        let cleaned = ANSIText.clean(chunk)
                        Task { @MainActor [weak self] in
                            guard let self, self.runToken == token, self.isRunning else { return }
                            self.appendOutput(cleaned)
                        }
                    }
                )
                guard self.runToken == token else { return }
                self.isRunning = false
                self.duration = self.startedAt.map { Date().timeIntervalSince($0) }
                self.output = ANSIText.clean(result.combined)
                    .trimmingCharacters(in: .newlines)
                if self.stopRequested {
                    self.appendOutput("\n\n— 已停止预览 —")
                    self.exitCode = nil
                } else {
                    self.exitCode = result.exitCode
                    if result.exitCode != 0 {
                        self.errorMessage = MoleBridge.diagnostic(from: result)
                    }
                }
            } catch {
                guard self.runToken == token else { return }
                self.isRunning = false
                self.duration = self.startedAt.map { Date().timeIntervalSince($0) }
                self.errorMessage = error.localizedDescription
            }
            self.controller = nil
            self.task = nil
            self.runningTitle = nil
        }
    }

    func stop() {
        guard isRunning else { return }
        stopRequested = true
        controller?.cancel()
    }

    func clear() {
        guard !isRunning else { return }
        output = ""
        exitCode = nil
        duration = nil
        errorMessage = nil
        terminalMessage = nil
    }

    func openInTerminal(bridge: MoleBridge) {
        terminalMessage = nil
        errorMessage = nil
        do {
            try bridge.openInTerminal(arguments: selected.liveArgs)
            terminalMessage = "已在“终端”中打开 \(liveCommandLine)。请在终端里完成确认和授权。"
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func appendOutput(_ chunk: String) {
        guard !chunk.isEmpty else { return }
        output += chunk
        if output.utf8.count > 700_000 {
            output = String(output.suffix(450_000))
        }
    }
}
