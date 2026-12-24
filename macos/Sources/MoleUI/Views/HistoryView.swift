import SwiftUI

struct HistoryView: View {
    @EnvironmentObject private var bridge: MoleBridge
    @ObservedObject var model: HistoryViewModel

    var body: some View {
        Form {
            if let error = model.errorMessage, model.payload == nil {
                Section {
                    ContentUnavailableView {
                        Label("无法读取历史记录", systemImage: "exclamationmark.triangle")
                    } description: {
                        Text(error)
                    } actions: {
                        Button("重试") { Task { await model.load(bridge: bridge) } }
                    }
                }
            } else if model.payload == nil {
                Section {
                    ProgressView("正在读取 Mole 操作记录…")
                        .frame(maxWidth: .infinity, minHeight: 160)
                }
            } else {
                summarySection
                sessionsSection
                if !model.displayedDeletions.isEmpty {
                    deletionsSection
                }
            }
        }
        .formStyle(.grouped)
        .navigationTitle("历史记录")
        .navigationSubtitle("只读取本地的 Mole 操作日志")
        .searchable(text: $model.query, placement: .toolbar, prompt: "搜索命令、状态或路径")
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                Picker("数量", selection: $model.limit) {
                    Text("最近 50 条").tag(50)
                    Text("最近 100 条").tag(100)
                    Text("最近 200 条").tag(200)
                }
                .pickerStyle(.menu)
                .help("读取的历史记录数量")
                .disabled(model.isLoading)

                Button("刷新", systemImage: "arrow.clockwise") {
                    Task { await model.load(bridge: bridge) }
                }
                .disabled(model.isLoading)
            }
        }
        .onChange(of: model.limit) { _, _ in
            Task { await model.load(bridge: bridge) }
        }
        .task { await model.loadIfNeeded(bridge: bridge) }
    }

    private var summarySection: some View {
        Section("摘要") {
            LabeledContent("最近会话", value: MetricFormat.number(Double(model.sessions.count)))
            LabeledContent("处理项目", value: MetricFormat.compactCount(model.totalItems))
            LabeledContent("操作次数", value: MetricFormat.compactCount(model.totalOperations))
            LabeledContent("失败任务", value: MetricFormat.compactCount(model.totalFailed))
        }
    }

    private var sessionsSection: some View {
        Section("会话") {
            if model.sessions.isEmpty {
                Label("没有历史记录", systemImage: "clock")
                    .foregroundStyle(.secondary)
                Text("运行 Mole 的清理、卸载或优化命令后，活动摘要会显示在这里。")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            } else if model.displayedSessions.isEmpty {
                Label("没有匹配的记录", systemImage: "magnifyingglass")
                    .foregroundStyle(.secondary)
                Text("换一个命令名、日期、状态或路径关键词。")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(Array(model.displayedSessions.enumerated()), id: \.offset) { _, session in
                    sessionRow(session)
                }
            }
        }
    }

    private func sessionRow(_ session: HistorySession) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline) {
                Label(commandDisplayName(session.command), systemImage: symbol(for: session.command))
                    .font(.headline)
                Spacer()
                Text(shortTime(session.startedAt))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }

            HStack(spacing: 16) {
                Text(itemText(session.items))
                Text(session.size ?? "—")
            }
            .font(.callout)
            .foregroundStyle(.secondary)
            .monospacedDigit()

            let actions = actionSummary(session)
            if !actions.isEmpty {
                Text(actions)
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }

            if let ended = session.endedAt, ended.isEmpty {
                Label("尚未结束", systemImage: "clock")
                    .font(.callout)
                    .foregroundStyle(.orange)
            }
        }
        .padding(.vertical, 2)
    }

    private var deletionsSection: some View {
        Section("最近移入废纸篓") {
            ForEach(Array(model.displayedDeletions.prefix(20).enumerated()), id: \.offset) { _, deletion in
                HStack(spacing: 10) {
                    Image(systemName: "trash")
                        .foregroundStyle(.secondary)
                    VStack(alignment: .leading, spacing: 2) {
                        Text((deletion.path as NSString?)?.lastPathComponent ?? "未知路径")
                            .lineLimit(1)
                        Text(parentPath(deletion.path))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                    Spacer()
                    if let kb = deletion.sizeKb {
                        Text(MetricFormat.bytes(kb * 1024))
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }
                    Text(shortTime(deletion.timestamp))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
                .padding(.vertical, 2)
            }
        }
    }

    private func actionSummary(_ session: HistorySession) -> String {
        var parts: [String] = []
        let trashed = session.action("trashed")
        let removed = session.action("removed")
        let rebuilt = session.action("rebuilt")
        let skipped = session.action("skipped")
        let failed = session.action("failed")
        if trashed > 0 { parts.append("移入废纸篓 \(Int(trashed))") }
        if removed > 0 { parts.append("已移除 \(Int(removed))") }
        if rebuilt > 0 { parts.append("已重建 \(Int(rebuilt))") }
        if skipped > 0 { parts.append("跳过 \(Int(skipped))") }
        if failed > 0 { parts.append("失败 \(Int(failed))") }
        return parts.joined(separator: " · ")
    }

    private func shortTime(_ value: String?) -> String {
        guard let value else { return "—" }
        if value.contains("T") {
            return String(value.prefix(16).replacingOccurrences(of: "T", with: " "))
        }
        return String(value.prefix(16))
    }

    private func itemText(_ value: Double?) -> String {
        guard let value else { return "— 项" }
        return "\(Int(value)) 项"
    }

    private func parentPath(_ path: String?) -> String {
        guard let path else { return "" }
        return (path as NSString).deletingLastPathComponent
    }

    private func symbol(for command: String?) -> String {
        switch commandBaseName(command) {
        case "clean": return "sparkles"
        case "uninstall": return "trash.slash"
        case "optimize": return "gauge.with.dots.needle.67percent"
        case "purge": return "hammer"
        case "installer": return "shippingbox"
        case "slim": return "scissors"
        default: return "gearshape.2"
        }
    }
}
