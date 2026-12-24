import AppKit
import SwiftUI

struct CommandCenterView: View {
    @EnvironmentObject private var bridge: MoleBridge
    @ObservedObject var model: ConsoleViewModel
    @State private var showsRawOutput = false
    @State private var showsOptimizeConfirmation = false
    @State private var showsInstallerConfirmation = false
    @State private var showsSlimConfirmation = false
    @State private var showsCleanConfirmation = false

    var body: some View {
        HSplitView {
            commandList
            consolePane
        }
        .navigationTitle("工具")
        .navigationSubtitle("预览并执行 Mole CLI 的维护命令")
        .alert("开始执行优化？", isPresented: $showsOptimizeConfirmation) {
            Button("取消", role: .cancel) {}
            Button("确认优化") {
                model.applyOptimizePlan(bridge: bridge)
            }
        } message: {
            Text(optimizeConfirmationMessage)
        }
        .alert("清理所选安装包？", isPresented: $showsInstallerConfirmation) {
            Button("取消", role: .cancel) {}
            Button("确认清理", role: .destructive) {
                model.applyInstallerPlan(bridge: bridge)
            }
        } message: {
            Text(installerConfirmationMessage)
        }
        .alert("瘦身所选应用？", isPresented: $showsSlimConfirmation) {
            Button("取消", role: .cancel) {}
            Button("确认瘦身", role: .destructive) {
                model.applySlimPlan(bridge: bridge)
            }
        } message: {
            Text(slimConfirmationMessage)
        }
        .alert(model.selected.id == "purge" ? "清理项目产物？" : "开始清理？", isPresented: $showsCleanConfirmation) {
            Button("取消", role: .cancel) {}
            Button("确认清理", role: .destructive) {
                model.applyCleanOrPurge(bridge: bridge)
            }
        } message: {
            Text(cleanOrPurgeConfirmationMessage)
        }
    }

    private var selection: Binding<String?> {
        Binding(
            get: { model.selectedID },
            set: { id in
                guard let id,
                      !model.isApplyingPlan,
                      let command = model.commands.first(where: { $0.id == id }) else {
                    return
                }
                model.select(command)
            }
        )
    }

    private var commandList: some View {
        List(selection: selection) {
            Section("维护命令") {
                ForEach(model.commands) { command in
                    Label(command.title, systemImage: command.symbol)
                        .tag(command.id)
                        .help(command.summary)
                }
            }
        }
        .listStyle(.sidebar)
        .disabled(model.isApplyingPlan)
        .frame(minWidth: 190, idealWidth: 220, maxWidth: 300)
    }

    private var consolePane: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text(model.selected.title)
                    .font(.title2)
                    .fontWeight(.semibold)
                Text(model.selected.summary)
                    .foregroundStyle(.secondary)
                Text(model.selected.note)
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }

            HStack(spacing: 8) {
                if model.selected.id == "optimize" {
                    Button {
                        model.runPreview(bridge: bridge)
                    } label: {
                        Label(model.optimizePlan == nil ? "运行预览" : "重新预览", systemImage: "arrow.clockwise")
                    }
                    .buttonStyle(.bordered)
                    .disabled(model.isRunning || model.isApplyingPlan || !bridge.isCLIAvailable)

                    Button {
                        showsOptimizeConfirmation = true
                    } label: {
                        Label("应用优化", systemImage: "bolt.fill")
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(!model.canApplyOptimizePlan || !bridge.isCLIAvailable)
                    .help(model.optimizePlan?.applyBlockMessage ?? "重新校验优化计划后执行所有“将执行”任务")

                    if model.isRunning {
                        Button("停止预览") { model.stop() }
                            .keyboardShortcut(.cancelAction)
                    }
                    if model.isApplyingPlan {
                        Button("停止优化") { model.stopOptimizeApply() }
                            .keyboardShortcut(.cancelAction)
                    }
                } else if model.selected.id == "installer" {
                    Button {
                        model.runPreview(bridge: bridge)
                    } label: {
                        Label(model.installerPlan == nil ? "运行预览" : "重新预览", systemImage: "arrow.clockwise")
                    }
                    .buttonStyle(.bordered)
                    .disabled(model.isRunning || model.isApplyingPlan || !bridge.isCLIAvailable)

                    Button {
                        showsInstallerConfirmation = true
                    } label: {
                        Label("清理所选（\(model.installerSelection.count)）", systemImage: "trash")
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.red)
                    .disabled(!model.canApplyInstallerPlan || !bridge.isCLIAvailable)
                    .help("重新校验候选列表后永久删除所选的安装包")

                    if model.isRunning {
                        Button("停止预览") { model.stop() }
                            .keyboardShortcut(.cancelAction)
                    }
                    if model.isApplyingPlan {
                        Button("停止清理") { model.stopApplyPlan() }
                            .keyboardShortcut(.cancelAction)
                    }
                } else if model.selected.id == "slim" {
                    Button {
                        model.runPreview(bridge: bridge)
                    } label: {
                        Label(model.slimPlan == nil ? "运行预览" : "重新预览", systemImage: "arrow.clockwise")
                    }
                    .buttonStyle(.bordered)
                    .disabled(model.isRunning || model.isApplyingPlan || !bridge.isCLIAvailable)

                    Button {
                        showsSlimConfirmation = true
                    } label: {
                        Label("瘦身所选（\(model.slimSelection.count)）", systemImage: "scissors")
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.red)
                    .disabled(!model.canApplySlimPlan || !bridge.isCLIAvailable)
                    .help("重新校验候选应用后移除所选应用的 Intel 代码")

                    if model.isRunning {
                        Button("停止预览") { model.stop() }
                            .keyboardShortcut(.cancelAction)
                    }
                    if model.isApplyingPlan {
                        Button("停止瘦身") { model.stopApplyPlan() }
                            .keyboardShortcut(.cancelAction)
                    }
                } else if model.selected.id == "clean" || model.selected.id == "purge" {
                    Button {
                        model.runPreview(bridge: bridge)
                    } label: {
                        Label("重新预览", systemImage: "arrow.clockwise")
                    }
                    .buttonStyle(.bordered)
                    .disabled(model.isRunning || model.isApplyingPlan || !bridge.isCLIAvailable)

                    Button {
                        showsCleanConfirmation = true
                    } label: {
                        Label("在 App 内清理", systemImage: "trash")
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.red)
                    .disabled(!model.canApplyCleanOrPurge || !bridge.isCLIAvailable)
                    .help("由 Mole CLI 重新扫描并执行，保留内置保护规则")

                    if model.isRunning {
                        Button("停止预览") { model.stop() }
                            .keyboardShortcut(.cancelAction)
                    }
                    if model.isApplyingPlan {
                        Button("停止清理") { model.stopApplyPlan() }
                            .keyboardShortcut(.cancelAction)
                    }
                } else {
                    Button {
                        model.runPreview(bridge: bridge)
                    } label: {
                        Label("运行预览", systemImage: "play.fill")
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(model.isRunning || !bridge.isCLIAvailable)

                    if model.isRunning {
                        Button("停止预览") { model.stop() }
                            .keyboardShortcut(.cancelAction)
                    }
                }

                Button {
                    model.openInTerminal(bridge: bridge)
                } label: {
                    Label("在终端中运行", systemImage: "terminal")
                }
                .buttonStyle(.bordered)
                .disabled(model.isRunning || model.isApplyingPlan || !bridge.isCLIAvailable)
                .help("在终端中运行 \(model.liveCommandLine)，由 Mole CLI 完成确认和授权")

                if model.isRunning || model.isApplyingPlan {
                    ProgressView()
                        .controlSize(.small)
                }

                Spacer()
            }

            HStack(spacing: 6) {
                Text("预览命令")
                    .foregroundStyle(.secondary)
                Text("$ \(model.previewCommandLine)")
                    .font(.body.monospaced())
                    .textSelection(.enabled)
                Spacer()
            }
            .font(.callout)

            if let plan = model.optimizePlan {
                OptimizePlanView(plan: plan)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                DisclosureGroup("原始预览日志", isExpanded: $showsRawOutput) {
                    GroupBox {
                        outputView
                    }
                    .frame(height: 150)
                }
            } else if let plan = model.installerPlan {
                InstallerPlanView(
                    plan: plan,
                    selection: model.installerSelection,
                    onToggle: { model.toggleInstallerSelection($0) },
                    onSelectAll: { model.selectAllInstallerCandidates() },
                    onClear: { model.clearInstallerSelection() }
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let plan = model.slimPlan {
                SlimPlanView(
                    plan: plan,
                    selection: model.slimSelection,
                    onToggle: { model.toggleSlimSelection($0) },
                    onSelectAll: { model.selectAllSlimCandidates() },
                    onClear: { model.clearSlimSelection() }
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                GroupBox("预览输出") {
                    outputView
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }

            if model.isApplyingPlan || !model.applyOutput.isEmpty || model.applyErrorMessage != nil {
                GroupBox(applyOutputTitle) {
                    applyOutputView
                }
                .frame(minHeight: 70, maxHeight: 140)
            }

            if let message = model.applyMessage {
                Label(message, systemImage: "checkmark.circle.fill")
                    .font(.callout)
                    .foregroundStyle(.green)
                    .textSelection(.enabled)
            }

            if let error = model.applyErrorMessage {
                Label(error, systemImage: "exclamationmark.triangle")
                    .font(.callout)
                    .foregroundStyle(.red)
                    .textSelection(.enabled)
                    .lineLimit(4)
            }

            if let message = model.terminalMessage {
                Label(message, systemImage: "checkmark.circle")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
            }

            if let error = model.errorMessage {
                Label(error, systemImage: "exclamationmark.triangle")
                    .font(.callout)
                    .foregroundStyle(.red)
                    .textSelection(.enabled)
                    .lineLimit(4)
            }

            if let duration = model.duration, !model.isRunning {
                HStack(spacing: 5) {
                    Image(systemName: model.exitCode == 0 ? "checkmark.circle" : "info.circle")
                    Text(model.exitCode.map { "预览结束，退出码 \($0)" } ?? "预览已结束")
                    Text("·")
                    Text(String(format: "%.1f 秒", duration))
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private var outputView: some View {
        ScrollViewReader { proxy in
            ScrollView {
                if model.output.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        if model.isRunning {
                            ProgressView("正在生成只读预览…")
                        } else {
                            Text("尚未运行预览")
                                .font(.headline)
                            Text("点按“运行预览”执行只读命令，输出会显示在这里。")
                                .foregroundStyle(.secondary)
                            Text("优化可在 App 内确认执行；其余写入仍会打开终端由你确认。")
                                .foregroundStyle(.secondary)
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .padding(8)
                } else {
                    VStack(alignment: .leading, spacing: 0) {
                        Text(model.output)
                            .font(.body.monospaced())
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Color.clear.frame(height: 1).id("console-bottom")
                    }
                    .padding(8)
                }
            }
            .background(Color(nsColor: .textBackgroundColor))
            .onChange(of: model.output) { _, _ in
                proxy.scrollTo("console-bottom", anchor: .bottom)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var optimizeConfirmationMessage: String {
        guard let summary = model.optimizePlan?.summary else {
            return "Mole CLI 会重新扫描并校验计划后再执行优化。"
        }
        let applied = summary.applied ?? 0
        let skipped = (summary.skipped ?? 0) + (summary.unavailable ?? 0) + (summary.unchanged ?? 0)
        return "Mole CLI 会重新扫描并校验计划指纹，然后执行 \(applied) 项标记为“将执行”的任务，跳过或保持其余 \(skipped) 项。部分任务可能需要 macOS 管理员授权。如果计划发生变化，CLI 会拒绝执行并要求重新预览。"
    }

    private var installerConfirmationMessage: String {
        guard let plan = model.installerPlan else {
            return "Mole CLI 会重新扫描并校验计划后再清理。"
        }
        let chosen = plan.candidateList.filter { model.installerSelection.contains($0.index) }
        let bytes = chosen.reduce(0) { $0 + max(0, $1.sizeBytes ?? 0) }
        return "Mole CLI 会重新扫描并校验候选列表，然后永久删除所选的 \(chosen.count) 个安装包（\(MetricFormat.bytes(bytes))）。不会移到废纸篓；如果文件列表或大小发生变化，CLI 会拒绝执行并要求重新预览。"
    }

    private var slimConfirmationMessage: String {
        guard let plan = model.slimPlan else {
            return "Mole CLI 会重新扫描并校验计划后再瘦身。"
        }
        let chosen = plan.candidateList.filter { model.slimSelection.contains($0.index) }
        let bytes = chosen.reduce(0) { $0 + max(0, $1.sizeBytes ?? 0) }
        return "Mole CLI 会重新扫描并校验所选 \(chosen.count) 个应用（可移除约 \(MetricFormat.bytes(bytes)) 的 Intel 代码）。每个应用先在副本上瘦身，只有通过代码签名与 Gatekeeper 校验后才替换原应用，原应用移入废纸篓。如果候选发生变化，CLI 会拒绝执行并要求重新预览。"
    }

    private var cleanOrPurgeConfirmationMessage: String {
        if model.selected.id == "purge" {
            return "Mole CLI 会使用 --yes 重新扫描并清理当前符合条件的项目产物；最近 7 天内有改动、无法验证或位于受保护目录的产物会跳过。项目产物会永久删除，不进入废纸篓。"
        }
        return "Mole CLI 会重新扫描并清理当前可安全清理的缓存、日志等；清理会永久删除经确认的文件，并可能包含废纸篓。部分系统缓存可能需要 macOS 管理员授权。"
    }

    private var applyOutputTitle: String {
        switch model.selected.id {
        case "installer": return "安装包清理输出"
        case "slim": return "应用瘦身输出"
        case "clean", "purge": return "清理执行输出"
        default: return "优化执行输出"
        }
    }

    private var applyOutputView: some View {
        ScrollView {
            if model.isApplyingPlan && model.applyOutput.isEmpty {
                HStack(spacing: 8) {
                    ProgressView()
                        .controlSize(.small)
                    Text(model.selected.id == "installer"
                        ? "Mole CLI 正在重新校验候选列表并清理所选安装包…"
                        : (model.selected.id == "slim"
                            ? "Mole CLI 正在重新校验候选应用并瘦身…"
                            : ((model.selected.id == "clean" || model.selected.id == "purge")
                                ? "Mole CLI 正在重新扫描并执行清理…"
                                : "Mole CLI 正在重新校验计划并执行优化…")))
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(8)
            } else if model.applyOutput.isEmpty {
                Text("没有可显示的优化执行输出。")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(8)
            } else {
                Text(model.applyOutput)
                    .font(.system(.caption, design: .monospaced))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(8)
            }
        }
        .background(Color(nsColor: .textBackgroundColor))
    }
}
