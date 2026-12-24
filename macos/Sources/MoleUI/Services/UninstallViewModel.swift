import Combine
import Foundation

private struct CachedUninstallPreview {
    let plan: UninstallPlan
    let rawOutput: String
    let exitCode: Int32
    let duration: TimeInterval?
    let personalSelections: [Int: Set<Int>]
}

@MainActor
final class UninstallViewModel: ObservableObject {
    @Published var query = ""
    @Published var sortOrder: UninstallSortOrder = .largest
    @Published private(set) var apps: [UninstallApp] = []
    @Published private(set) var selectedIDs: Set<String> = []
    @Published private(set) var isLoading = false
    @Published private(set) var hasLoaded = false
    @Published private(set) var errorMessage: String?

    @Published private(set) var isPreviewing = false
    @Published private(set) var previewOutput = ""
    @Published private(set) var previewExitCode: Int32?
    @Published private(set) var previewDuration: TimeInterval?
    @Published private(set) var previewErrorMessage: String?
    @Published private(set) var plan: UninstallPlan?
    @Published private(set) var personalSelections: [Int: Set<Int>] = [:]
    @Published var terminalMessage: String?
    @Published var terminalError: String?
    @Published private(set) var autoPreviewGeneration = 0

    @Published private(set) var isApplying = false
    @Published private(set) var applyOutput = ""
    @Published private(set) var applyExitCode: Int32?
    @Published private(set) var applyErrorMessage: String?
    @Published private(set) var applyTargetName: String?
    @Published private(set) var actionMessage: String?

    private var previewSelectionSignature: String?
    private var previewToken = UUID()
    private var previewStartedAt: Date?
    private var previewController: CLIProcessController?
    private var previewTask: Task<Void, Never>?

    private var applyToken = UUID()
    private var applyCancelRequested = false
    private var applyController: CLIProcessController?
    private var applyTask: Task<Void, Never>?
    private var previewCache: [String: CachedUninstallPreview] = [:]

    var visibleApps: [UninstallApp] {
        UninstallCatalog.visible(apps: apps, query: query, sortOrder: sortOrder)
    }

    /// Kept for single-app callers and tests; the browser itself supports sets.
    var selectedID: String? {
        selectedIDs.count == 1 ? selectedIDs.first : nil
    }

    var selectedApps: [UninstallApp] {
        visibleApps.filter { selectedIDs.contains($0.id) }
    }

    var selectedApp: UninstallApp? { selectedApps.first }

    var selectedPersonalDataIndices: Set<Int> {
        guard let plan, plan.applicationList.count == 1,
              let app = plan.applicationList.first else { return [] }
        let index = app.index ?? 0
        return personalSelections[index] ?? []
    }

    private var selectionSignature: String {
        selectedIDs.sorted().joined(separator: "\u{1F}")
    }

    private var previewSignature: String? {
        previewSelectionSignature
    }

    var hasPreviewForSelectedApp: Bool {
        hasPreviewForSelectedSelection
    }

    private var hasPreviewForSelectedSelection: Bool {
        guard !selectedIDs.isEmpty, previewSignature == selectionSignature else { return false }
        return isPreviewing
            || plan != nil
            || previewExitCode != nil
            || previewErrorMessage != nil
    }

    /// A completed, successfully parsed plan for the applications currently
    /// selected in the list. Both actions start from this same snapshot.
    private var hasParsedPlan: Bool {
        guard !selectedIDs.isEmpty,
              !isPreviewing,
              previewSignature == selectionSignature,
              previewExitCode == 0,
              previewErrorMessage == nil,
              let plan,
              plan.dryRun == true,
              plan.command == "uninstall",
              let fingerprint = plan.planFingerprint,
              !fingerprint.isEmpty else { return false }
        return true
    }

    var canUninstallSelected: Bool {
        hasParsedPlan && !isApplying
    }

    var canHandoffToTerminal: Bool {
        hasParsedPlan && !isApplying
    }

    var canApplyInApp: Bool {
        guard hasParsedPlan, !isApplying, let plan else { return false }
        let apps = selectedApps
        guard !apps.isEmpty, plan.applicationList.count == apps.count else { return false }
        let selectedPaths = Set(apps.compactMap(\.displayPath))
        guard selectedPaths.count == apps.count else { return false }
        let plannedPaths = Set(plan.applicationList.compactMap(\.path))
        guard selectedPaths == plannedPaths else { return false }
        guard plan.canApplyInApp == true, plan.applyBlockCode == nil else { return false }
        return plan.applicationList.allSatisfy { app in
            app.isRunning != true && app.needsAdmin != true && app.isHomebrewCask != true
        }
    }

    var applyBlockMessage: String? {
        guard let plan else { return "请先完成只读卸载预览。" }
        return plan.applyBlockMessage
    }

    func loadIfNeeded(bridge: MoleBridge) async {
        guard !hasLoaded else { return }
        await load(bridge: bridge)
    }

    func load(bridge: MoleBridge, preserveApplyFeedback: Bool = false) async {
        guard !isLoading, !isApplying else { return }
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }

        do {
            let result = try await bridge.runJSON(
                [UninstallApp].self,
                arguments: ["uninstall", "--list"]
            )
            apps = result
            hasLoaded = true
            previewCache.removeAll()
            clearPreview()
            terminalMessage = nil
            terminalError = nil
            if !preserveApplyFeedback {
                resetApplyFeedback()
                actionMessage = nil
            }
            reconcileSelection(notify: false, resetFeedback: false)
            requestAutoPreview()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    /// Single-selection compatibility helper used by tests and simple callers.
    func select(_ id: String?) {
        setSelection(id.map { [$0] } ?? [])
    }

    func setSelection(_ ids: Set<String>) {
        guard !isApplying else { return }
        let visibleIDs = Set(visibleApps.map(\.id))
        let next = ids.intersection(visibleIDs)
        guard next != selectedIDs else { return }
        clearPreview()
        resetApplyFeedback()
        actionMessage = nil
        terminalMessage = nil
        terminalError = nil
        selectedIDs = next
        if !next.isEmpty {
            requestAutoPreview()
        }
    }

    func reconcileSelection(notify: Bool = true, resetFeedback: Bool = true) {
        reconcileSelection(notify: notify, resetFeedback: resetFeedback, selectFirstWhenEmpty: true)
    }

    private func reconcileSelection(
        notify: Bool,
        resetFeedback: Bool,
        selectFirstWhenEmpty: Bool
    ) {
        guard !isApplying else { return }
        let visibleApps = visibleApps
        let visibleIDs = Set(visibleApps.map(\.id))
        var next = selectedIDs.intersection(visibleIDs)
        if next.isEmpty, selectFirstWhenEmpty, let first = visibleApps.first {
            next = [first.id]
        }
        guard next != selectedIDs else { return }
        clearPreview()
        if resetFeedback {
            resetApplyFeedback()
            actionMessage = nil
        }
        terminalMessage = nil
        terminalError = nil
        selectedIDs = next
        if notify, !next.isEmpty {
            requestAutoPreview()
        }
    }

    func autoPreviewIfNeeded(bridge: MoleBridge) {
        guard !isApplying, !selectedIDs.isEmpty, !hasPreviewForSelectedSelection else { return }
        let signature = selectionSignature
        if let cached = previewCache[signature] {
            clearPreview()
            previewSelectionSignature = signature
            previewOutput = cached.rawOutput
            previewExitCode = cached.exitCode
            previewDuration = cached.duration
            plan = cached.plan
            personalSelections = cached.personalSelections
            return
        }
        runPreview(bridge: bridge)
    }

    func togglePersonalDataSelection(appIndex: Int, index: Int) {
        guard !isPreviewing, !isApplying,
              let plan, let app = plan.applicationList.first(where: { ($0.index ?? 0) == appIndex }),
              Set(app.personalPaths.enumerated().map { offset, item in item.index ?? offset }).contains(index) else { return }
        var selection = personalSelections[appIndex] ?? []
        if selection.contains(index) {
            selection.remove(index)
        } else {
            selection.insert(index)
        }
        personalSelections[appIndex] = selection
    }

    func runPreview(bridge: MoleBridge) {
        guard !isPreviewing, !isApplying, !selectedApps.isEmpty else { return }
        let apps = selectedApps
        guard apps.allSatisfy({ !$0.commandName.isEmpty }) else {
            previewErrorMessage = "Mole CLI 没有为所选应用返回可用的卸载名称。"
            return
        }
        let targets = apps.compactMap { $0.displayPath ?? $0.commandName }
        guard targets.count == apps.count else {
            previewErrorMessage = "所选应用缺少可用于生成计划的路径或名称。"
            return
        }
        guard bridge.isCLIAvailable else {
            previewErrorMessage = MoleBridgeError.cliMissing.localizedDescription
            return
        }

        clearPreview()
        applyErrorMessage = nil
        let token = UUID()
        previewToken = token
        previewSelectionSignature = selectionSignature
        previewStartedAt = Date()
        isPreviewing = true
        previewCache.removeValue(forKey: selectionSignature)

        let controller = CLIProcessController()
        previewController = controller
        let executable = bridge.moleExecutableURL
        let workingDirectory = bridge.cliRoot

        previewTask = Task { [weak self] in
            guard !Task.isCancelled else { return }
            do {
                let result = try await ProcessRunner.run(
                    executable: executable,
                    arguments: ["uninstall", "--json-plan", "--"] + targets,
                    workingDirectory: workingDirectory,
                    controller: controller
                )
                guard let self, self.previewToken == token else { return }
                self.finishPreview(result)
            } catch {
                guard let self, self.previewToken == token else { return }
                self.failPreview(error)
            }
        }
    }

    func stopPreview() {
        clearPreview()
    }

    func applyInApp(bridge: MoleBridge) {
        guard !isApplying else { return }
        guard canApplyInApp, let plan, let fingerprint = plan.planFingerprint else {
            applyErrorMessage = applyBlockMessage ?? "当前计划不能直接在 App 内执行。"
            return
        }
        let apps = selectedApps
        // Keep the same application order the reviewed plan was scanned in,
        // even if the list sort order changed after caching the preview.
        let targets = plan.applicationList.compactMap(\.path)
        guard !targets.isEmpty, targets.count == apps.count, targets.count == plan.applicationList.count else {
            applyErrorMessage = "所选应用缺少可用于执行计划的路径或名称。"
            return
        }
        guard bridge.isCLIAvailable else {
            applyErrorMessage = MoleBridgeError.cliMissing.localizedDescription
            return
        }

        let dataSelection = plan.applicationList.enumerated().flatMap { offset, app -> [String] in
            let appIndex = app.index ?? offset
            let selected = personalSelections[appIndex] ?? []
            if selected.isEmpty {
                return ["\(appIndex):"]
            }
            return selected.sorted().map { "\(appIndex):\($0)" }
        }.joined(separator: ",")

        let token = UUID()
        applyToken = token
        applyCancelRequested = false
        isApplying = true
        applyOutput = ""
        applyExitCode = nil
        applyErrorMessage = nil
        applyTargetName = apps.count == 1 ? apps[0].displayName : "\(apps.count) 个应用"
        actionMessage = nil
        terminalMessage = nil
        terminalError = nil

        let controller = CLIProcessController()
        applyController = controller
        let executable = bridge.moleExecutableURL
        let workingDirectory = bridge.cliRoot

        applyTask = Task { [weak self] in
            guard !Task.isCancelled else { return }
            do {
                let result = try await ProcessRunner.run(
                    executable: executable,
                    arguments: [
                        "uninstall", "--apply-plan", fingerprint,
                        "--select-data", dataSelection,
                        "--"
                    ] + targets,
                    workingDirectory: workingDirectory,
                    controller: controller,
                    onOutput: { [weak self] chunk in
                        let cleaned = ANSIText.clean(chunk)
                        Task { @MainActor [weak self] in
                            guard let self, self.applyToken == token, self.isApplying else { return }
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
                    let label = apps.count == 1 ? apps[0].displayName : "\(apps.count) 个应用"
                    self.actionMessage = "已卸载 \(label)。应用和已选残留已按已核验的计划移入废纸篓。"
                    await self.load(bridge: bridge, preserveApplyFeedback: true)
                } else if wasCancelled {
                    self.applyErrorMessage = "已停止卸载。部分步骤可能已经完成，请查看下方输出和“历史记录”。"
                } else {
                    self.applyErrorMessage = "卸载未完成：\(MoleBridge.diagnostic(from: result))"
                }
            } catch {
                guard let self, self.applyToken == token else { return }
                self.applyOutput = ANSIText.clean(self.applyOutput)
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                self.applyExitCode = nil
                self.finishApplyTask()
                self.applyErrorMessage = error.localizedDescription
            }
        }
    }

    func cancelApply() {
        guard isApplying else { return }
        applyCancelRequested = true
        applyController?.cancel()
    }

    func openInTerminal(bridge: MoleBridge) {
        guard !selectedApps.isEmpty, !isApplying else { return }
        guard canHandoffToTerminal else {
            terminalError = "请先完成所选应用的只读卸载预览，再在终端中运行。"
            return
        }
        let targets = selectedApps.compactMap { $0.displayPath ?? $0.commandName }
        guard !targets.isEmpty else { return }
        do {
            try bridge.openInTerminal(arguments: ["uninstall", "--"] + targets)
            terminalError = nil
            let suffix = targets.count == 1 ? targets[0] : "\(targets.count) 个应用"
            terminalMessage = "已在“终端”中打开 mo uninstall -- \(suffix)。请核对 Mole CLI 列出的文件，并在终端里完成确认。"
        } catch {
            terminalMessage = nil
            terminalError = error.localizedDescription
        }
    }

    private func finishPreview(_ result: CLIResult) {
        previewDuration = previewStartedAt.map { Date().timeIntervalSince($0) }
        previewOutput = ANSIText.clean(result.stderr)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        previewExitCode = result.exitCode
        if result.exitCode != 0 {
            previewErrorMessage = MoleBridge.diagnostic(from: result)
        } else {
            do {
                let decoded = try JSONDecoder.mole.decode(UninstallPlan.self, from: Data(result.stdout.utf8))
                guard decoded.command == "uninstall", decoded.dryRun == true else {
                    previewErrorMessage = "无法解析卸载计划：Mole CLI 返回了不匹配的计划类型。"
                    finishPreviewTask()
                    return
                }
                plan = decoded
                initializePersonalSelections(from: decoded)
                if previewSignature == selectionSignature {
                    previewCache[selectionSignature] = CachedUninstallPreview(
                        plan: decoded,
                        rawOutput: previewOutput,
                        exitCode: result.exitCode,
                        duration: previewDuration,
                        personalSelections: personalSelections
                    )
                }
            } catch {
                previewErrorMessage = "无法解析卸载计划：\(error.localizedDescription)"
            }
        }
        finishPreviewTask()
    }

    private func failPreview(_ error: Error) {
        previewDuration = previewStartedAt.map { Date().timeIntervalSince($0) }
        previewExitCode = nil
        previewErrorMessage = error.localizedDescription
        finishPreviewTask()
    }

    private func finishPreviewTask() {
        isPreviewing = false
        previewTask = nil
        previewController = nil
        previewStartedAt = nil
    }

    private func finishApplyTask() {
        isApplying = false
        applyCancelRequested = false
        applyTask = nil
        applyController = nil
    }

    private func appendApplyOutput(_ chunk: String) {
        guard !chunk.isEmpty else { return }
        applyOutput += chunk
        if applyOutput.utf8.count > 500_000 {
            applyOutput = String(applyOutput.suffix(300_000))
        }
    }

    private func resetApplyFeedback() {
        applyOutput = ""
        applyExitCode = nil
        applyErrorMessage = nil
        applyTargetName = nil
    }

    private func requestAutoPreview() {
        autoPreviewGeneration &+= 1
    }

    private func clearPreview() {
        previewToken = UUID()
        previewController?.cancel()
        previewTask?.cancel()
        previewController = nil
        previewTask = nil
        previewStartedAt = nil
        previewSelectionSignature = nil
        isPreviewing = false
        previewOutput = ""
        previewExitCode = nil
        previewDuration = nil
        previewErrorMessage = nil
        plan = nil
        personalSelections = [:]
    }

    private func initializePersonalSelections(from plan: UninstallPlan) {
        var selections: [Int: Set<Int>] = [:]
        for (offset, app) in plan.applicationList.enumerated() {
            let appIndex = app.index ?? offset
            selections[appIndex] = Set(app.personalPaths.enumerated().compactMap { personalOffset, item in
                item.selected == true ? (item.index ?? personalOffset) : nil
            })
        }
        personalSelections = selections
    }
}
