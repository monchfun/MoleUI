import AppKit
import SwiftUI

struct UninstallView: View {
    @EnvironmentObject private var bridge: MoleBridge
    @ObservedObject var model: UninstallViewModel
    @State private var showsUninstallConfirmation = false

    var body: some View {
        HSplitView {
            appBrowser
            detailPane
        }
        .navigationTitle("应用卸载")
        .navigationSubtitle("选择应用后自动生成只读卸载计划")
        .searchable(text: $model.query, placement: .toolbar, prompt: "搜索应用、Bundle ID 或路径")
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                Picker("排序", selection: $model.sortOrder) {
                    ForEach(UninstallSortOrder.allCases) { order in
                        Text(order.title).tag(order)
                    }
                }
                .pickerStyle(.menu)
                .disabled(model.isApplying)
                .help("应用列表排序方式")

                Button("刷新", systemImage: "arrow.clockwise") {
                    Task { await model.load(bridge: bridge) }
                }
                .disabled(model.isLoading || model.isApplying)
                .help("重新读取已安装应用")
            }
        }
        .onChange(of: model.query) { _, _ in model.reconcileSelection() }
        .onChange(of: model.sortOrder) { _, _ in
            // Changing the order does not invalidate a preview; keep the
            // same application selected when it remains visible.
            model.reconcileSelection()
        }
        .task { await model.loadIfNeeded(bridge: bridge) }
        .task(id: model.autoPreviewGeneration) {
            let generation = model.autoPreviewGeneration
            do {
                try await Task.sleep(nanoseconds: 350_000_000)
            } catch {
                return
            }
            guard !Task.isCancelled, generation == model.autoPreviewGeneration else { return }
            model.autoPreviewIfNeeded(bridge: bridge)
        }
        .alert(confirmationTitle, isPresented: $showsUninstallConfirmation) {
            Button("取消", role: .cancel) {}
            Button("确认卸载", role: .destructive) {
                model.applyInApp(bridge: bridge)
            }
        } message: {
            Text(confirmationMessage)
        }
    }

    private var selection: Binding<Set<String>> {
        Binding(
            get: { model.selectedIDs },
            set: { model.setSelection($0) }
        )
    }

    private var confirmationTitle: String {
        let apps = model.plan?.applicationList ?? []
        if apps.count == 1, let app = apps.first {
            return "确认卸载“\(app.displayName)”？"
        }
        return "确认卸载所选的 \(apps.count) 个应用？"
    }

    private var confirmationMessage: String {
        guard let plan = model.plan, !plan.applicationList.isEmpty else {
            return "Mole CLI 会重新校验计划后再执行卸载。"
        }
        let automatic = plan.applicationList.reduce(0) { $0 + $1.automaticPaths.count }
        let selectedPersonal = model.personalSelections.values.reduce(0) { $0 + $1.count }
        let subject = plan.applicationList.count == 1
            ? "“\(plan.applicationList[0].displayName)”"
            : "所选的 \(plan.applicationList.count) 个应用"
        var detail = "Mole CLI 会先重新扫描并校验计划指纹，然后把\(subject)"
        if automatic > 0 {
            detail += "、\(automatic) 个自动发现的残留路径"
        }
        if selectedPersonal > 0 {
            detail += "以及 \(selectedPersonal) 个已选的个人数据路径"
        }
        detail += "移入废纸篓。如果应用或移除计划已发生变化，CLI 会拒绝执行并要求重新预览。"
        return detail
    }

    @ViewBuilder
    private var appBrowser: some View {
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                if model.isLoading {
                    ProgressView()
                        .controlSize(.small)
                }
                Text(countText)
                    .foregroundStyle(.secondary)
                Spacer()
                if !model.selectedIDs.isEmpty, !model.isApplying {
                    Button("清除选择") {
                        model.setSelection([])
                    }
                    .controlSize(.small)
                    .buttonStyle(.borderless)
                }
            }
            .font(.caption)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)

            Divider()

            if model.apps.isEmpty {
                emptyState
            } else {
                if let error = model.errorMessage {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Label(error, systemImage: "exclamationmark.triangle")
                            .font(.caption)
                            .foregroundStyle(.orange)
                            .lineLimit(3)
                        Spacer(minLength: 4)
                        Button("重试") {
                            Task { await model.load(bridge: bridge) }
                        }
                        .controlSize(.small)
                        .disabled(model.isLoading || model.isApplying)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    Divider()
                }

                if model.visibleApps.isEmpty {
                    ContentUnavailableView {
                        Label("没有匹配的应用", systemImage: "magnifyingglass")
                    } description: {
                        Text("换一个名称、Bundle ID 或路径关键词。")
                    }
                } else {
                    List(selection: selection) {
                        ForEach(model.visibleApps) { app in
                            appRow(app)
                                .tag(app.id)
                        }
                    }
                    .listStyle(.sidebar)
                    .disabled(model.isApplying)
                }
            }
        }
        .frame(minWidth: 300, idealWidth: 350, maxWidth: 440)
    }

    private var countText: String {
        if model.apps.isEmpty {
            return model.isLoading ? "正在读取应用…" : "应用清单"
        }
        let visible = model.visibleApps.count
        let selected = model.selectedIDs.count
        let selectionSuffix = selected > 0 ? " · 已选 \(selected) 个" : ""
        if model.query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return "\(model.apps.count) 个应用\(selectionSuffix)"
        }
        return "显示 \(visible) / \(model.apps.count) 个应用\(selectionSuffix)"
    }

    @ViewBuilder
    private var emptyState: some View {
        if model.isLoading {
            ProgressView("正在读取已安装应用…")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if let error = model.errorMessage {
            ContentUnavailableView {
                Label("无法读取应用清单", systemImage: "exclamationmark.triangle")
            } description: {
                Text(error)
            } actions: {
                Button("重试") {
                    Task { await model.load(bridge: bridge) }
                }
            }
        } else {
            ContentUnavailableView {
                Label("没有可显示的应用", systemImage: "shippingbox")
            } description: {
                Text("Mole CLI 没有返回可卸载的应用。")
            } actions: {
                Button("重新读取") {
                    Task { await model.load(bridge: bridge) }
                }
            }
        }
    }

    private func appRow(_ app: UninstallApp) -> some View {
        HStack(spacing: 10) {
            AppIcon(path: app.path, size: 30)
            VStack(alignment: .leading, spacing: 2) {
                Text(app.displayName)
                    .lineLimit(1)
                Text(app.displayBundleID ?? app.sourceLabel)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            Spacer(minLength: 8)
            Text(app.displaySize)
                .font(.caption)
                .foregroundStyle(.secondary)
                .monospacedDigit()
        }
        .padding(.vertical, 3)
        .help(app.displayPath ?? app.displayName)
    }

    private var detailPane: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let message = model.actionMessage {
                Label(message, systemImage: "checkmark.circle.fill")
                    .font(.callout)
                    .foregroundStyle(.green)
                    .textSelection(.enabled)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.green.opacity(0.1), in: RoundedRectangle(cornerRadius: 8))
            }

            if !model.selectedApps.isEmpty {
                appDetail(model.selectedApps)
            } else if model.isLoading {
                ProgressView("正在读取已安装应用…")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ContentUnavailableView {
                    Label("选择一个应用", systemImage: "shippingbox")
                } description: {
                    Text("从左侧选择应用，MoleUI 会自动生成只读卸载计划。")
                }
            }

            if shouldShowApplyOutput {
                applyOutputSection
            }
        }
        .padding(20)
        .frame(minWidth: 440, maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func appDetail(_ apps: [UninstallApp]) -> some View {
        let app = apps[0]
        return VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 14) {
                AppIcon(path: app.path, size: 64)
                VStack(alignment: .leading, spacing: 4) {
                    Text(app.displayName)
                        .font(.title2)
                        .fontWeight(.semibold)
                        .textSelection(.enabled)
                    if let bundleID = app.displayBundleID {
                        Text(bundleID)
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .textSelection(.enabled)
                    }
                    if let path = app.displayPath {
                        Text(path)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                            .truncationMode(.middle)
                            .textSelection(.enabled)
                    }
                    if apps.count > 1 {
                        Text("已同时选择另外 \(apps.count - 1) 个应用，将一起生成计划并校验。")
                            .font(.callout)
                            .foregroundStyle(Color.accentColor)
                    }
                }
                Spacer(minLength: 12)
                VStack(alignment: .trailing, spacing: 3) {
                    Text(app.displaySize)
                        .font(.title3)
                        .fontWeight(.semibold)
                        .monospacedDigit()
                    Text(app.sourceLabel)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            if apps.contains(where: { $0.commandName.isEmpty }) {
                Label("Mole CLI 没有为这个应用返回可用的卸载名称。", systemImage: "exclamationmark.triangle")
                    .font(.callout)
                    .foregroundStyle(.orange)
            }

            actionRow(apps)

            Text(actionGuidance)
                .font(.callout)
                .foregroundStyle(.secondary)

            if let message = model.terminalMessage {
                Label(message, systemImage: "checkmark.circle")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
            }

            if let error = model.terminalError {
                Label(error, systemImage: "exclamationmark.triangle")
                    .font(.callout)
                    .foregroundStyle(.red)
                    .textSelection(.enabled)
            }

            if let error = model.previewErrorMessage {
                Label(error, systemImage: "exclamationmark.triangle")
                    .font(.callout)
                    .foregroundStyle(.red)
                    .textSelection(.enabled)
                    .lineLimit(5)
            }

            if let error = model.applyErrorMessage {
                Label(error, systemImage: "exclamationmark.triangle")
                    .font(.callout)
                    .foregroundStyle(.red)
                    .textSelection(.enabled)
                    .lineLimit(4)
            }

            GroupBox(model.plan == nil ? "只读卸载计划" : "卸载计划") {
                previewPane
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            if let duration = model.previewDuration, !model.isPreviewing {
                HStack(spacing: 5) {
                    Image(systemName: model.previewExitCode == 0 ? "checkmark.circle" : "info.circle")
                    Text(model.previewExitCode.map { "预览结束，退出码 \($0)" } ?? "预览已停止")
                    Text("·")
                    Text(String(format: "%.1f 秒", duration))
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func actionRow(_ apps: [UninstallApp]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Button {
                    model.runPreview(bridge: bridge)
                } label: {
                    Label(hasPreviewResult ? "重新预览" : "运行预览", systemImage: "arrow.clockwise")
                }
                .buttonStyle(.bordered)
                .disabled(
                    model.isPreviewing
                        || model.isApplying
                        || apps.contains(where: { $0.commandName.isEmpty })
                        || !bridge.isCLIAvailable
                )

                if model.isPreviewing {
                    Button("停止预览") { model.stopPreview() }
                }

                Button {
                    showsUninstallConfirmation = true
                } label: {
                    Label(apps.count > 1 ? "卸载 \(apps.count) 个应用" : "卸载", systemImage: "trash")
                }
                .buttonStyle(.borderedProminent)
                .tint(.red)
                .disabled(!model.canApplyInApp || model.isApplying)
                .help(model.applyBlockMessage ?? "校验计划后在 App 内移入废纸篓")

                Button {
                    model.openInTerminal(bridge: bridge)
                } label: {
                    Label("在终端中卸载", systemImage: "terminal")
                }
                .buttonStyle(.bordered)
                .disabled(!model.canHandoffToTerminal || model.isApplying)
                .help("在终端中逐项调整个人数据，并由 Mole CLI 提示确认和授权")

                if model.isPreviewing {
                    ProgressView()
                        .controlSize(.small)
                }

                Spacer()
            }

            if model.isApplying {
                HStack(spacing: 8) {
                    ProgressView()
                        .controlSize(.small)
                    Text("正在卸载 \(model.applyTargetName ?? "\(apps.count) 个应用")…")
                        .font(.callout)
                    Spacer()
                    Button("停止卸载") { model.cancelApply() }
                        .controlSize(.small)
                }
            } else if model.canHandoffToTerminal, !model.canApplyInApp, let reason = model.applyBlockMessage {
                Label(reason, systemImage: "info.circle")
                    .font(.callout)
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var actionGuidance: String {
        if model.canApplyInApp {
            return "预览只读。点按“卸载”并在确认框中同意后，Mole CLI 会重新校验整体计划与各应用的移除范围，再移入废纸篓。可在下方逐项切换每个应用的个人数据。"
        }
        return "预览只读，不会修改文件。个人数据按计划中的勾选状态处理；计划不完整或需要额外权限时，请使用“在终端中卸载”。"
    }

    private var hasPreviewResult: Bool {
        model.hasPreviewForSelectedApp && !model.isPreviewing
    }

    private var shouldShowApplyOutput: Bool {
        model.isApplying || !model.applyOutput.isEmpty || model.applyErrorMessage != nil
    }

    private var applyOutputSection: some View {
        GroupBox {
            ScrollView {
                if model.isApplying && model.applyOutput.isEmpty {
                    HStack(spacing: 8) {
                        ProgressView()
                            .controlSize(.small)
                        Text("Mole CLI 正在重新校验计划并执行卸载…")
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(8)
                } else if model.applyOutput.isEmpty {
                    Text("没有可显示的卸载输出。")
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
            .frame(minHeight: 72, maxHeight: 150)
        } label: {
            HStack {
                Label(
                    model.isApplying ? "正在卸载" : "最近一次卸载输出",
                    systemImage: model.isApplying ? "hourglass" : "text.alignleft"
                )
                Spacer()
                if let name = model.applyTargetName {
                    Text(name)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    @ViewBuilder
    private var previewPane: some View {
        if model.isPreviewing {
            VStack(spacing: 10) {
                ProgressView()
                Text("正在生成只读卸载计划…")
                    .foregroundStyle(.secondary)
                Text("不会修改任何应用或数据。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if let plan = model.plan {
            UninstallPlanView(
                plan: plan,
                personalSelections: model.personalSelections,
                onTogglePersonal: { appIndex, dataIndex in
                    model.togglePersonalDataSelection(appIndex: appIndex, index: dataIndex)
                }
            )
        } else if model.previewErrorMessage != nil {
            VStack(alignment: .leading, spacing: 6) {
                Text("预览未生成可显示的计划")
                    .font(.headline)
                Text("请查看上方错误信息，也可以重新预览或改用终端。")
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .padding(10)
        } else {
            VStack(alignment: .leading, spacing: 6) {
                Text("等待只读预览")
                    .font(.headline)
                Text("选中应用后会自动读取卸载计划，不会删除文件。")
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .padding(10)
        }
    }
}

private struct AppIcon: View {
    let path: String?
    let size: CGFloat

    var body: some View {
        if let path, !path.isEmpty {
            Image(nsImage: NSWorkspace.shared.icon(forFile: path))
                .resizable()
                .interpolation(.high)
                .frame(width: size, height: size)
                .accessibilityHidden(true)
        } else {
            Image(systemName: "shippingbox")
                .font(.system(size: size * 0.62))
                .foregroundStyle(.secondary)
                .frame(width: size, height: size)
                .accessibilityHidden(true)
        }
    }
}
