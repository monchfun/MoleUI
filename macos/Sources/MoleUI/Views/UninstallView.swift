import AppKit
import SwiftUI

struct UninstallView: View {
    @EnvironmentObject private var bridge: MoleBridge
    @ObservedObject var model: UninstallViewModel
    @State private var showsUninstallConfirmation = false
    @State private var expandedIDs: Set<String> = []

    var body: some View {
        appBrowser
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if !model.selectedIDs.isEmpty || shouldShowApplyOutput || model.actionMessage != nil {
                selectionBar
            }
        }
        .moleSearch($model.query, prompt: "搜索应用、Bundle ID 或路径")
        .moleToolbar {
            Picker("排序", selection: $model.sortOrder) {
                ForEach(UninstallSortOrder.allCases) { order in
                    Text(order.title).tag(order)
                }
            }
            .disabled(model.isApplying)

            Button("刷新", systemImage: "arrow.clockwise") {
                Task { await model.load(bridge: bridge) }
            }
            .disabled(model.isLoading || model.isApplying)
        }
        .onChange(of: model.query) { _, _ in model.reconcileSelection() }
        .onChange(of: model.selectedIDs) { _, selected in
            expandedIDs.formIntersection(selected)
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
                    ScrollView {
                        LazyVStack(spacing: 4) {
                            ForEach(model.visibleApps) { app in
                                appRow(app)
                            }
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 8)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var countText: String {
        if model.apps.isEmpty {
            return model.isLoading ? "正在读取应用…" : "应用清单"
        }
        let visible = model.visibleApps.count
        if model.query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return "\(model.apps.count) 个应用"
        }
        return "显示 \(visible) / \(model.apps.count) 个应用"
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
        let selected = model.selectedIDs.contains(app.id)
        let expanded = selected && expandedIDs.contains(app.id)
        let planned = model.plan?.applicationList.enumerated().first { _, candidate in
            guard let path = app.displayPath else { return false }
            return candidate.path == path
        }
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 12) {
                Button {
                    if !selected {
                        setSelected(true, app: app)
                    } else if expanded {
                        expandedIDs.remove(app.id)
                    } else {
                        expandedIDs.insert(app.id)
                    }
                } label: {
                    HStack(spacing: 12) {
                        AppIcon(path: app.path, size: 36)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(app.displayName)
                                .font(.body.weight(.medium))
                            Text([app.displaySize, app.sourceLabel, app.displayBundleID].compactMap { $0 }.joined(separator: " · "))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        .lineLimit(1)
                        Spacer(minLength: 8)
                        if selected {
                            Image(systemName: expanded ? "chevron.down" : "chevron.right")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)
                                .accessibilityHidden(true)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(app.displayName)
                .accessibilityValue(expanded ? "已展开" : "已收起")

                Toggle("选择\(app.displayName)", isOn: Binding(
                    get: { selected },
                    set: { setSelected($0, app: app) }
                ))
                .labelsHidden()
                .toggleStyle(.checkbox)
                .tint(MoleTheme.neutral)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)

            if expanded {
                Divider().padding(.horizontal, 14)
                VStack(alignment: .leading, spacing: 8) {
                    if let path = app.displayPath, planned == nil {
                        Text(path)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .textSelection(.enabled)
                    }
                    if let (offset, item) = planned {
                        let appIndex = item.index ?? offset
                        PlannedApplicationView(
                            app: item,
                            appIndex: appIndex,
                            selectedPersonalIndices: model.personalSelections[appIndex] ?? [],
                            onTogglePersonal: { appIndex, dataIndex in
                                model.togglePersonalDataSelection(appIndex: appIndex, index: dataIndex)
                            }
                        )
                    } else if model.isPreviewing {
                        ProgressView("正在生成只读卸载计划…")
                            .controlSize(.small)
                    } else {
                        Text(model.plan == nil ? "等待只读预览" : "计划中没有此路径的应用，请查看底部说明。")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
            }
        }
        .background(selected ? MoleTheme.selection : .clear, in: RoundedRectangle(cornerRadius: 12))
        .disabled(model.isApplying)
    }

    private func setSelected(_ selected: Bool, app: UninstallApp) {
        var ids = model.selectedIDs
        if selected {
            ids.insert(app.id)
            model.setSelection(ids)
        } else {
            ids.remove(app.id)
            model.setSelection(ids)
        }
    }

    private var selectionBar: some View {
        let apps = model.selectedApps
        return VStack(alignment: .leading, spacing: 8) {
            if let message = model.actionMessage {
                Label(message, systemImage: "checkmark.circle.fill")
                    .foregroundStyle(MoleTheme.positive)
            }
            if let message = model.terminalMessage {
                Label(message, systemImage: "terminal")
                    .textSelection(.enabled)
            }
            if let error = model.applyErrorMessage ?? model.previewErrorMessage ?? model.terminalError {
                Label(error, systemImage: "exclamationmark.triangle")
                    .foregroundStyle(MoleTheme.danger)
                    .textSelection(.enabled)
                    .lineLimit(3)
            }
            if let plan = model.plan {
                if let reason = plan.applyBlockMessage {
                    Text(reason)
                        .foregroundStyle(.secondary)
                }
                if !plan.unsupportedList.isEmpty {
                    DisclosureGroup("需要其他方式处理（\(plan.unsupportedList.count) 项）") {
                        ForEach(plan.unsupportedList) { item in
                            Text("\(item.displayName) · \(item.reasonText)")
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
            if shouldShowApplyOutput {
                applyOutputSection
            }
            if !apps.isEmpty {
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("已选 \(apps.count) 个应用").font(.headline)
                        Text(apps.map(\.displayName).joined(separator: "、"))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                        if let plan = model.plan, !plan.applicationList.isEmpty {
                            Text("计划移除 \(plan.selectedFileCount(using: model.personalSelections)) 项 · \(plan.deleteModeLabel)")
                                .foregroundStyle(.secondary)
                        }
                    }
                    Button("取消选择") { model.setSelection([]) }
                        .buttonStyle(.borderless)
                        .disabled(model.isApplying)
                    Spacer(minLength: 8)
                    if model.isApplying {
                        Button("停止卸载") { model.cancelApply() }
                            .moleAction()
                    } else {
                        uninstallActions(apps)
                    }
                }
            }
        }
        .font(.caption)
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.bar)
        .overlay(alignment: .top) { Divider() }
    }

    private func uninstallActions(_ apps: [UninstallApp]) -> some View {
        HStack(spacing: 8) {
            if model.isPreviewing {
                ProgressView().controlSize(.small)
                Button("停止预览") { model.stopPreview() }.moleAction()
            } else {
                Button(model.hasPreviewForSelectedApp ? "重新预览" : "运行预览") {
                    model.runPreview(bridge: bridge)
                }
                .moleAction()
                .disabled(!bridge.isCLIAvailable || apps.contains { $0.commandName.isEmpty })
            }
            Button("在终端中卸载", systemImage: "terminal") {
                model.openInTerminal(bridge: bridge)
            }
            .moleAction()
            .disabled(!model.canHandoffToTerminal)

            Button("卸载 \(apps.count) 项", systemImage: "trash") {
                showsUninstallConfirmation = true
            }
            .moleAction(prominent: true)
            .tint(MoleTheme.danger)
            .disabled(!model.canApplyInApp)
        }
        .fixedSize(horizontal: true, vertical: false)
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
