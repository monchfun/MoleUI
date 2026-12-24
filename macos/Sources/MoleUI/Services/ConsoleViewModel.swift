import Combine
import Foundation

struct CLICommand: Identifiable {
    let id: String
    let title: String
    let summary: String
    let symbol: String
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
            previewArgs: ["clean", "--dry-run"],
            liveArgs: ["clean"],
            note: "清理会永久删除经确认的文件。请先看预览。"
        ),
        CLICommand(
            id: "optimize",
            title: "优化预览",
            summary: "列出可安全执行的系统维护任务",
            symbol: "gauge.with.dots.needle.67percent",
            previewArgs: ["optimize", "--json-plan"],
            liveArgs: ["optimize"],
            note: "预览用结构化计划列出每项任务的结果；部分维护任务需要管理员授权。"
        ),
        CLICommand(
            id: "purge",
            title: "项目产物预览",
            summary: "查找 node_modules、target 等可重建产物",
            symbol: "hammer",
            previewArgs: ["purge", "--dry-run"],
            liveArgs: ["purge"],
            note: "项目产物默认永久删除，请仔细检查候选列表。"
        ),
        CLICommand(
            id: "installer",
            title: "安装包预览",
            summary: "查找 DMG、PKG、ISO 等安装包文件",
            symbol: "shippingbox",
            previewArgs: ["installer", "--json-plan"],
            liveArgs: ["installer"],
            note: "计划列出可清理的安装包；勾选确认后由 CLI 校验计划并永久删除。"
        ),
        CLICommand(
            id: "slim",
            title: "应用瘦身预览",
            summary: "查看 Apple Silicon 上可移除的 Intel 代码",
            symbol: "scissors",
            previewArgs: ["slim", "--json-plan"],
            liveArgs: ["slim"],
            note: "每个应用会先在副本中瘦身并通过代码签名与 Gatekeeper 检查，原应用移入废纸篓。"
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
    @Published private(set) var optimizePlan: OptimizePlan?
    @Published private(set) var installerPlan: InstallerPlan?
    @Published private(set) var installerSelection: Set<Int> = []
    @Published private(set) var slimPlan: SlimPlan?
    @Published private(set) var slimSelection: Set<Int> = []
    @Published private(set) var isApplyingPlan = false
    @Published private(set) var applyOutput = ""
    @Published private(set) var applyExitCode: Int32?
    @Published private(set) var applyErrorMessage: String?
    @Published private(set) var applyMessage: String?

    private var controller: CLIProcessController?
    private var task: Task<Void, Never>?
    private var runToken = UUID()
    private var stopRequested = false
    private var startedAt: Date?
    private var applyController: CLIProcessController?
    private var applyTask: Task<Void, Never>?
    private var applyToken = UUID()
    private var applyCancelRequested = false

    var selected: CLICommand {
        commands.first(where: { $0.id == selectedID }) ?? commands[0]
    }

    var previewCommandLine: String {
        (["mo"] + selected.previewArgs).joined(separator: " ")
    }

    var liveCommandLine: String {
        (["mo"] + selected.liveArgs).joined(separator: " ")
    }

    var canApplyOptimizePlan: Bool {
        selected.id == "optimize"
            && optimizePlan?.allowsInAppApply == true
            && !isRunning
            && !isApplyingPlan
    }

    var canApplyInstallerPlan: Bool {
        selected.id == "installer"
            && installerPlan?.allowsInAppApply == true
            && !installerSelection.isEmpty
            && !isRunning
            && !isApplyingPlan
    }

    var canApplySlimPlan: Bool {
        selected.id == "slim"
            && slimPlan?.allowsInAppApply == true
            && !slimSelection.isEmpty
            && !isRunning
            && !isApplyingPlan
    }

    var canApplyCleanOrPurge: Bool {
        (selected.id == "clean" || selected.id == "purge")
            && exitCode == 0
            && !output.isEmpty
            && !isRunning
            && !isApplyingPlan
    }

    func select(_ command: CLICommand) {
        guard command.id != selectedID else { return }
        guard !isApplyingPlan else { return }
        if isRunning {
            stop()
            // Ignore the terminated process's completion callback after the
            // command changes; it belongs to the previous preview.
            runToken = UUID()
            controller = nil
            task = nil
            isRunning = false
        }
        selectedID = command.id
        output = ""
        exitCode = nil
        duration = nil
        errorMessage = nil
        runningTitle = nil
        terminalMessage = nil
        optimizePlan = nil
        installerPlan = nil
        installerSelection = []
        slimPlan = nil
        slimSelection = []
        resetApplyFeedback()
    }

    func runPreview(bridge: MoleBridge) {
        guard !isRunning, !isApplyingPlan else { return }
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
        optimizePlan = nil
        installerPlan = nil
        installerSelection = []
        slimPlan = nil
        slimSelection = []
        applyErrorMessage = nil
        runningTitle = command.title
        startedAt = Date()
        isRunning = true

        let processController = CLIProcessController()
        controller = processController

        let outputHandler: (@Sendable (String) -> Void)?
        if command.id == "optimize" || command.id == "installer" || command.id == "slim" {
            outputHandler = nil
        } else {
            outputHandler = { [weak self] chunk in
                let cleaned = ANSIText.clean(chunk)
                Task { @MainActor [weak self] in
                    guard let self, self.runToken == token, self.isRunning else { return }
                    self.appendOutput(cleaned)
                }
            }
        }

        task = Task { [weak self] in
            guard let self else { return }
            do {
                let result = try await ProcessRunner.run(
                    executable: bridge.moleExecutableURL,
                    arguments: command.previewArgs,
                    workingDirectory: bridge.cliRoot,
                    controller: processController,
                    onOutput: outputHandler
                )
                guard self.runToken == token else { return }
                self.isRunning = false
                self.duration = self.startedAt.map { Date().timeIntervalSince($0) }
                if self.stopRequested {
                    self.output = ANSIText.clean(result.combined)
                        .trimmingCharacters(in: .newlines)
                    self.appendOutput("\n\n— 已停止预览 —")
                    self.exitCode = nil
                } else if command.id == "optimize" {
                    // optimize --json-plan writes the human dry-run transcript
                    // to stderr and a JSON plan to stdout.
                    let transcript = result.exitCode == 0 ? result.stderr : result.combined
                    self.output = ANSIText.clean(transcript)
                        .trimmingCharacters(in: .newlines)
                    self.exitCode = result.exitCode
                    if result.exitCode == 0 {
                        do {
                            self.optimizePlan = try JSONDecoder.mole.decode(
                                OptimizePlan.self,
                                from: Data(result.stdout.utf8)
                            )
                        } catch {
                            self.errorMessage = "无法解析优化计划：\(error.localizedDescription)"
                        }
                    } else {
                        self.errorMessage = MoleBridge.diagnostic(from: result)
                    }
                } else if command.id == "installer" {
                    let transcript = result.exitCode == 0 ? result.stderr : result.combined
                    self.output = ANSIText.clean(transcript)
                        .trimmingCharacters(in: .newlines)
                    self.exitCode = result.exitCode
                    if result.exitCode == 0 {
                        do {
                            self.installerPlan = try JSONDecoder.mole.decode(
                                InstallerPlan.self,
                                from: Data(result.stdout.utf8)
                            )
                            self.installerSelection = []
                        } catch {
                            self.errorMessage = "无法解析安装包计划：\(error.localizedDescription)"
                        }
                    } else {
                        self.errorMessage = MoleBridge.diagnostic(from: result)
                    }
                } else if command.id == "slim" {
                    let transcript = result.exitCode == 0 ? result.stderr : result.combined
                    self.output = ANSIText.clean(transcript)
                        .trimmingCharacters(in: .newlines)
                    self.exitCode = result.exitCode
                    if result.exitCode == 0 {
                        do {
                            self.slimPlan = try JSONDecoder.mole.decode(
                                SlimPlan.self,
                                from: Data(result.stdout.utf8)
                            )
                            self.slimSelection = []
                        } catch {
                            self.errorMessage = "无法解析瘦身计划：\(error.localizedDescription)"
                        }
                    } else {
                        self.errorMessage = MoleBridge.diagnostic(from: result)
                    }
                } else {
                    self.output = ANSIText.clean(result.combined)
                        .trimmingCharacters(in: .newlines)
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
        guard !isRunning, !isApplyingPlan else { return }
        output = ""
        exitCode = nil
        duration = nil
        errorMessage = nil
        terminalMessage = nil
        optimizePlan = nil
        installerPlan = nil
        installerSelection = []
        slimPlan = nil
        slimSelection = []
        resetApplyFeedback()
    }

    func openInTerminal(bridge: MoleBridge) {
        guard !isApplyingPlan else { return }
        terminalMessage = nil
        errorMessage = nil
        do {
            try bridge.openInTerminal(arguments: selected.liveArgs)
            terminalMessage = "已在“终端”中打开 \(liveCommandLine)。请在终端里完成确认和授权。"
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func applyOptimizePlan(bridge: MoleBridge) {
        guard !isRunning, !isApplyingPlan, selected.id == "optimize" else { return }
        guard let plan = optimizePlan, plan.allowsInAppApply,
              let fingerprint = plan.planFingerprint else {
            applyErrorMessage = optimizePlan?.applyBlockMessage ?? "当前优化计划不能直接在 App 内执行。"
            return
        }
        guard bridge.isCLIAvailable else {
            applyErrorMessage = MoleBridgeError.cliMissing.localizedDescription
            return
        }

        let token = UUID()
        applyToken = token
        applyCancelRequested = false
        isApplyingPlan = true
        applyOutput = ""
        applyExitCode = nil
        applyErrorMessage = nil
        applyMessage = nil
        terminalMessage = nil

        let controller = CLIProcessController()
        applyController = controller
        let executable = bridge.moleExecutableURL
        let workingDirectory = bridge.cliRoot

        applyTask = Task { [weak self] in
            guard !Task.isCancelled else { return }
            do {
                let result = try await ProcessRunner.run(
                    executable: executable,
                    arguments: ["optimize", "--apply-plan", fingerprint],
                    workingDirectory: workingDirectory,
                    controller: controller,
                    onOutput: { [weak self] chunk in
                        let cleaned = ANSIText.clean(chunk)
                        Task { @MainActor [weak self] in
                            guard let self, self.applyToken == token, self.isApplyingPlan else { return }
                            self.appendApplyOutput(cleaned)
                        }
                    }
                )
                guard let self, self.applyToken == token else { return }
                let wasCancelled = self.applyCancelRequested
                self.applyOutput = ANSIText.clean(result.combined)
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                self.applyExitCode = result.exitCode
                self.finishApplyTask()

                if result.exitCode == 0 {
                    self.applyMessage = "优化已按已校验的计划执行完成，正在刷新计划。"
                    self.runPreview(bridge: bridge)
                } else if wasCancelled {
                    self.applyErrorMessage = "已停止优化。部分任务可能已经完成，请查看下方输出。"
                } else {
                    self.applyErrorMessage = "优化未完成：\(MoleBridge.diagnostic(from: result))"
                }
            } catch {
                guard let self, self.applyToken == token else { return }
                self.applyExitCode = nil
                self.finishApplyTask()
                self.applyErrorMessage = error.localizedDescription
            }
        }
    }

    func stopOptimizeApply() {
        stopApplyPlan()
    }

    func stopApplyPlan() {
        guard isApplyingPlan else { return }
        applyCancelRequested = true
        applyController?.cancel()
    }

    func toggleInstallerSelection(_ index: Int) {
        guard !isRunning, !isApplyingPlan, selected.id == "installer",
              installerPlan?.candidateList.contains(where: { $0.index == index }) == true else { return }
        if installerSelection.contains(index) {
            installerSelection.remove(index)
        } else {
            installerSelection.insert(index)
        }
    }

    func selectAllInstallerCandidates() {
        guard !isRunning, !isApplyingPlan, selected.id == "installer",
              let plan = installerPlan else { return }
        installerSelection = Set(plan.candidateList.map(\.index))
    }

    func clearInstallerSelection() {
        guard !isApplyingPlan else { return }
        installerSelection = []
    }

    func toggleSlimSelection(_ index: Int) {
        guard !isRunning, !isApplyingPlan, selected.id == "slim",
              slimPlan?.candidateList.contains(where: { $0.index == index }) == true else { return }
        if slimSelection.contains(index) {
            slimSelection.remove(index)
        } else {
            slimSelection.insert(index)
        }
    }

    func selectAllSlimCandidates() {
        guard !isRunning, !isApplyingPlan, selected.id == "slim",
              let plan = slimPlan else { return }
        slimSelection = Set(plan.candidateList.map(\.index))
    }

    func clearSlimSelection() {
        guard !isApplyingPlan else { return }
        slimSelection = []
    }

    func applySlimPlan(bridge: MoleBridge) {
        guard !isRunning, !isApplyingPlan, selected.id == "slim" else { return }
        guard let plan = slimPlan, plan.allowsInAppApply,
              let fingerprint = plan.planFingerprint, !slimSelection.isEmpty else {
            applyErrorMessage = slimPlan?.applyBlockMessage ?? "请至少选择一个应用。"
            return
        }
        guard bridge.isCLIAvailable else {
            applyErrorMessage = MoleBridgeError.cliMissing.localizedDescription
            return
        }

        let indices = slimSelection.sorted().map(String.init).joined(separator: ",")
        let token = UUID()
        applyToken = token
        applyCancelRequested = false
        isApplyingPlan = true
        applyOutput = ""
        applyExitCode = nil
        applyErrorMessage = nil
        applyMessage = nil
        terminalMessage = nil

        let controller = CLIProcessController()
        applyController = controller
        let executable = bridge.moleExecutableURL
        let workingDirectory = bridge.cliRoot

        applyTask = Task { [weak self] in
            guard !Task.isCancelled else { return }
            do {
                let result = try await ProcessRunner.run(
                    executable: executable,
                    arguments: ["slim", "--apply-plan", fingerprint, "--select", indices],
                    workingDirectory: workingDirectory,
                    controller: controller,
                    onOutput: { [weak self] chunk in
                        let cleaned = ANSIText.clean(chunk)
                        Task { @MainActor [weak self] in
                            guard let self, self.applyToken == token, self.isApplyingPlan else { return }
                            self.appendApplyOutput(cleaned)
                        }
                    }
                )
                guard let self, self.applyToken == token else { return }
                let wasCancelled = self.applyCancelRequested
                self.applyOutput = ANSIText.clean(result.combined)
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                self.applyExitCode = result.exitCode
                self.finishApplyTask()
                if result.exitCode == 0 {
                    self.applyMessage = "所选应用已按已校验的计划瘦身，正在刷新列表。"
                    self.runPreview(bridge: bridge)
                } else if wasCancelled {
                    self.applyErrorMessage = "已停止瘦身。部分应用可能已处理，请查看下方输出。"
                } else {
                    self.applyErrorMessage = "应用瘦身未完成：\(MoleBridge.diagnostic(from: result))"
                }
            } catch {
                guard let self, self.applyToken == token else { return }
                self.applyExitCode = nil
                self.finishApplyTask()
                self.applyErrorMessage = error.localizedDescription
            }
        }
    }

    func applyCleanOrPurge(bridge: MoleBridge) {
        guard !isRunning, !isApplyingPlan,
              (selected.id == "clean" || selected.id == "purge"),
              canApplyCleanOrPurge else { return }
        guard bridge.isCLIAvailable else {
            applyErrorMessage = MoleBridgeError.cliMissing.localizedDescription
            return
        }
        let command = selected
        let arguments = command.id == "purge" ? ["purge", "--yes"] : ["clean"]
        let token = UUID()
        applyToken = token
        applyCancelRequested = false
        isApplyingPlan = true
        applyOutput = ""
        applyExitCode = nil
        applyErrorMessage = nil
        applyMessage = nil
        terminalMessage = nil

        let controller = CLIProcessController()
        applyController = controller
        let executable = bridge.moleExecutableURL
        let workingDirectory = bridge.cliRoot

        applyTask = Task { [weak self] in
            guard !Task.isCancelled else { return }
            do {
                let result = try await ProcessRunner.run(
                    executable: executable,
                    arguments: arguments,
                    workingDirectory: workingDirectory,
                    controller: controller,
                    onOutput: { [weak self] chunk in
                        let cleaned = ANSIText.clean(chunk)
                        Task { @MainActor [weak self] in
                            guard let self, self.applyToken == token, self.isApplyingPlan else { return }
                            self.appendApplyOutput(cleaned)
                        }
                    }
                )
                guard let self, self.applyToken == token else { return }
                let wasCancelled = self.applyCancelRequested
                self.applyOutput = ANSIText.clean(result.combined)
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                self.applyExitCode = result.exitCode
                self.finishApplyTask()
                if result.exitCode == 0 {
                    self.applyMessage = command.id == "purge"
                        ? "项目产物清理已执行完成，正在刷新预览。"
                        : "清理已执行完成，正在刷新预览。"
                    self.runPreview(bridge: bridge)
                } else if wasCancelled {
                    self.applyErrorMessage = "已停止清理。部分项目可能已经处理，请查看下方输出和“历史记录”。"
                } else {
                    self.applyErrorMessage = "清理未完成：\(MoleBridge.diagnostic(from: result))"
                }
            } catch {
                guard let self, self.applyToken == token else { return }
                self.applyExitCode = nil
                self.finishApplyTask()
                self.applyErrorMessage = error.localizedDescription
            }
        }
    }

    func applyInstallerPlan(bridge: MoleBridge) {
        guard !isRunning, !isApplyingPlan, selected.id == "installer" else { return }
        guard let plan = installerPlan, plan.allowsInAppApply,
              let fingerprint = plan.planFingerprint, !installerSelection.isEmpty else {
            applyErrorMessage = installerPlan?.applyBlockMessage ?? "请至少选择一个安装包。"
            return
        }
        guard bridge.isCLIAvailable else {
            applyErrorMessage = MoleBridgeError.cliMissing.localizedDescription
            return
        }

        let indices = installerSelection.sorted().map(String.init).joined(separator: ",")
        let token = UUID()
        applyToken = token
        applyCancelRequested = false
        isApplyingPlan = true
        applyOutput = ""
        applyExitCode = nil
        applyErrorMessage = nil
        applyMessage = nil
        terminalMessage = nil

        let controller = CLIProcessController()
        applyController = controller
        let executable = bridge.moleExecutableURL
        let workingDirectory = bridge.cliRoot

        applyTask = Task { [weak self] in
            guard !Task.isCancelled else { return }
            do {
                let result = try await ProcessRunner.run(
                    executable: executable,
                    arguments: ["installer", "--apply-plan", fingerprint, "--select", indices],
                    workingDirectory: workingDirectory,
                    controller: controller,
                    onOutput: { [weak self] chunk in
                        let cleaned = ANSIText.clean(chunk)
                        Task { @MainActor [weak self] in
                            guard let self, self.applyToken == token, self.isApplyingPlan else { return }
                            self.appendApplyOutput(cleaned)
                        }
                    }
                )
                guard let self, self.applyToken == token else { return }
                let wasCancelled = self.applyCancelRequested
                self.applyOutput = ANSIText.clean(result.combined)
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                self.applyExitCode = result.exitCode
                self.finishApplyTask()
                if result.exitCode == 0 {
                    self.applyMessage = "所选安装包已按已校验的计划清理，正在刷新列表。"
                    self.runPreview(bridge: bridge)
                } else if wasCancelled {
                    self.applyErrorMessage = "已停止清理。部分文件可能已被删除，请查看下方输出。"
                } else {
                    self.applyErrorMessage = "安装包清理未完成：\(MoleBridge.diagnostic(from: result))"
                }
            } catch {
                guard let self, self.applyToken == token else { return }
                self.applyExitCode = nil
                self.finishApplyTask()
                self.applyErrorMessage = error.localizedDescription
            }
        }
    }

    private func finishApplyTask() {
        isApplyingPlan = false
        applyCancelRequested = false
        applyTask = nil
        applyController = nil
    }

    private func resetApplyFeedback() {
        applyOutput = ""
        applyExitCode = nil
        applyErrorMessage = nil
        applyMessage = nil
    }

    private func appendApplyOutput(_ chunk: String) {
        guard !chunk.isEmpty else { return }
        applyOutput += chunk
        if applyOutput.utf8.count > 500_000 {
            applyOutput = String(applyOutput.suffix(300_000))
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
