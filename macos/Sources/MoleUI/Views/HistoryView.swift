import SwiftUI

struct HistoryView: View {
    @EnvironmentObject private var bridge: MoleBridge
    @ObservedObject var model: HistoryViewModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                PageTitle("活动记录", "来自本地 `mo history --json`，只读取操作日志") {
                    Button {
                        Task { await model.load(bridge: bridge) }
                    } label: {
                        if model.isLoading {
                            ProgressView().controlSize(.small)
                        } else {
                            Label("刷新", systemImage: "arrow.clockwise")
                        }
                    }
                    .buttonStyle(SecondaryButtonStyle())
                    .disabled(model.isLoading)
                }

                if let error = model.errorMessage, model.payload == nil {
                    Panel("无法读取活动记录", symbol: "exclamationmark.triangle.fill", tint: .moleRose) {
                        Text(error)
                            .font(.system(size: 11.5))
                            .foregroundStyle(.secondary)
                            .textSelection(.enabled)
                        Button("重试") { Task { await model.load(bridge: bridge) } }
                            .buttonStyle(SecondaryButtonStyle(tint: .moleRose))
                    }
                } else if model.payload == nil {
                    ProgressView("正在读取 Mole 操作记录…")
                        .frame(maxWidth: .infinity, minHeight: 320)
                } else {
                    summaryRow
                    sessionsPanel
                    if !model.deletions.isEmpty { deletionsPanel }
                }
            }
            .padding(.horizontal, 26)
            .padding(.bottom, 26)
        }
        .scrollIndicators(.hidden)
        .task { await model.loadIfNeeded(bridge: bridge) }
    }

    private var summaryRow: some View {
        HStack(spacing: 12) {
            summaryTile("最近会话", MetricFormat.number(Double(model.sessions.count)), "clock.fill", .moleSky)
            summaryTile("处理项目", MetricFormat.compactCount(model.totalItems), "shippingbox.fill", .moleAccent)
            summaryTile("操作次数", MetricFormat.compactCount(model.totalOperations), "gearshape.2.fill", .moleViolet)
            summaryTile("失败任务", MetricFormat.compactCount(model.totalFailed), "exclamationmark.triangle.fill",
                        model.totalFailed > 0 ? .moleAmber : .moleAccent)
        }
    }

    private func summaryTile(_ label: String, _ value: String, _ symbol: String, _ tint: Color) -> some View {
        HStack(spacing: 9) {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: 32, height: 32)
                .background(tint.opacity(0.12), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            VStack(alignment: .leading, spacing: 1) {
                Text(label).font(.system(size: 9.5, weight: .medium)).foregroundStyle(.tertiary)
                Text(value).font(.system(size: 16, weight: .bold, design: .rounded)).monospacedDigit()
            }
            Spacer(minLength: 0)
        }
        .padding(12)
        .frame(maxWidth: .infinity)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
            .strokeBorder(Color.primary.opacity(0.065), lineWidth: 1))
    }

    private var sessionsPanel: some View {
        Panel("会话时间线", symbol: "clock.arrow.circlepath", tint: .moleSky) {
            if model.sessions.isEmpty {
                EmptyStateView(symbol: "clock", title: "还没有清理记录",
                               message: "第一次运行 Mole 的清理、卸载或优化后，这里会出现活动摘要。",
                               tint: .moleSky)
                    .frame(maxWidth: .infinity)
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(model.sessions.prefix(50).enumerated()), id: \.offset) { index, session in
                        sessionRow(session)
                        if index < min(model.sessions.count, 50) - 1 {
                            Divider().opacity(0.5)
                        }
                    }
                }
            }
        }
    }

    private func sessionRow(_ session: HistorySession) -> some View {
        let tint = color(for: session.command)
        return HStack(alignment: .center, spacing: 11) {
            Image(systemName: symbol(for: session.command))
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: 29, height: 29)
                .background(tint.opacity(0.12), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text(commandDisplayName(session.command))
                    .font(.system(size: 12, weight: .semibold))
                Text(shortTime(session.startedAt))
                    .font(.system(size: 9.5, design: .monospaced))
                    .foregroundStyle(.tertiary)
            }
            .frame(width: 115, alignment: .leading)

            Text(itemText(session.items))
                .font(.system(size: 11, weight: .medium))
                .frame(width: 62, alignment: .leading)
            Text(session.size ?? "—")
                .font(.system(size: 11, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .frame(width: 70, alignment: .leading)

            HStack(spacing: 4) {
                if session.action("trashed") > 0 { Pill(text: "移入废纸篓 \(Int(session.action("trashed")))", color: .moleSky) }
                if session.action("removed") > 0 { Pill(text: "已移除 \(Int(session.action("removed")))", color: .moleAccent) }
                if session.action("rebuilt") > 0 { Pill(text: "已重建 \(Int(session.action("rebuilt")))", color: .moleViolet) }
                if session.action("skipped") > 0 { Pill(text: "跳过 \(Int(session.action("skipped")))", color: .moleAmber) }
                if session.action("failed") > 0 { Pill(text: "失败 \(Int(session.action("failed")))", color: .moleRose) }
            }
            Spacer(minLength: 0)
            if let ended = session.endedAt, ended.isEmpty {
                Pill(text: "未结束", color: .moleAmber)
            }
        }
        .padding(.vertical, 8)
    }

    private var deletionsPanel: some View {
        Panel("最近移入废纸篓", symbol: "trash.fill", tint: .moleViolet) {
            VStack(spacing: 0) {
                ForEach(Array(model.deletions.prefix(10).enumerated()), id: \.offset) { index, deletion in
                    HStack(spacing: 10) {
                        Image(systemName: "arrow.uturn.backward.circle")
                            .font(.system(size: 12))
                            .foregroundStyle(Color.moleViolet)
                        VStack(alignment: .leading, spacing: 2) {
                            Text((deletion.path as NSString?)?.lastPathComponent ?? "未知路径")
                                .font(.system(size: 11.5, weight: .medium))
                                .lineLimit(1)
                            Text(parentPath(deletion.path))
                                .font(.system(size: 9.5, design: .monospaced))
                                .foregroundStyle(.tertiary)
                                .lineLimit(1)
                                .truncationMode(.middle)
                        }
                        Spacer()
                        if let kb = deletion.sizeKb {
                            Text(MetricFormat.bytes(kb * 1024))
                                .font(.system(size: 10.5, weight: .medium, design: .rounded))
                                .foregroundStyle(.secondary)
                                .monospacedDigit()
                        }
                        Text(shortTime(deletion.timestamp))
                            .font(.system(size: 9.5, design: .monospaced))
                            .foregroundStyle(.tertiary)
                            .frame(width: 98, alignment: .trailing)
                    }
                    .padding(.vertical, 7)
                    if index < min(model.deletions.count, 10) - 1 { Divider().opacity(0.5) }
                }
            }
        }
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

    private func color(for command: String?) -> Color {
        switch command?.lowercased() {
        case "clean": return .moleAccent
        case "uninstall": return .moleRose
        case "optimize": return .moleSky
        case "purge": return .moleViolet
        case "installer": return .moleAmber
        default: return .moleSky
        }
    }

    private func symbol(for command: String?) -> String {
        switch command?.lowercased() {
        case "clean": return "sparkles"
        case "uninstall": return "trash.slash.fill"
        case "optimize": return "gauge.with.dots.needle.67percent"
        case "purge": return "hammer.fill"
        case "installer": return "shippingbox.fill"
        case "slim": return "scissors"
        default: return "gearshape.2.fill"
        }
    }
}
