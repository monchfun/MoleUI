import AppKit
import SwiftUI

struct DiskView: View {
    @EnvironmentObject private var bridge: MoleBridge
    @ObservedObject var model: DiskViewModel
    @State private var hasAutoStarted = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                PageTitle("磁盘空间", "用原生界面浏览 `mo analyze --json` 的结果") {
                    if model.isScanning {
                        Button("停止扫描") { model.cancelScan() }
                            .buttonStyle(SecondaryButtonStyle(tint: .moleRose))
                    } else {
                        Button {
                            model.scan(bridge: bridge)
                        } label: {
                            Label("重新扫描", systemImage: "arrow.clockwise")
                        }
                        .buttonStyle(SecondaryButtonStyle())
                        .disabled(model.path.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }

                pathBar

                if model.isScanning {
                    scanningPanel
                } else if let error = model.errorMessage {
                    errorPanel(error)
                } else if let report = model.report {
                    reportContent(report)
                } else {
                    EmptyStateView(
                        symbol: "internaldrive",
                        title: "选择一个文件夹开始分析",
                        message: "默认位置是“下载”文件夹。扫描由本地 Mole CLI 完成，不会上传任何文件名或统计结果；通常几秒内可完成。",
                        tint: .moleAccent
                    )
                    .frame(maxWidth: .infinity, minHeight: 300)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                }
            }
            .padding(.horizontal, 26)
            .padding(.bottom, 26)
        }
        .scrollIndicators(.hidden)
        .task {
            guard !hasAutoStarted else { return }
            hasAutoStarted = true
            if model.report == nil, !model.isScanning, model.errorMessage == nil {
                model.scan(bridge: bridge)
            }
        }
    }

    private var pathBar: some View {
        HStack(spacing: 8) {
            Image(systemName: "folder.fill")
                .foregroundStyle(Color.moleAccent)
            TextField("输入或粘贴文件夹路径，例如 ~/Downloads", text: $model.path)
                .textFieldStyle(.plain)
                .font(.system(size: 12, design: .monospaced))
                .onSubmit { model.scan(bridge: bridge) }
            Button("选择…") { model.pickDirectory() }
                .buttonStyle(SecondaryButtonStyle())
                .disabled(model.isScanning)
            Button("分析") { model.scan(bridge: bridge) }
                .buttonStyle(PrimaryButtonStyle())
                .disabled(model.isScanning)
        }
        .padding(.horizontal, 13)
        .padding(.vertical, 10)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
            .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1))
    }

    private var scanningPanel: some View {
        Panel("正在分析目录", symbol: "magnifyingglass", tint: .moleAccent) {
            HStack(spacing: 14) {
                ProgressView()
                    .controlSize(.regular)
                    .tint(Color.moleAccent)
                VStack(alignment: .leading, spacing: 4) {
                    Text(model.path)
                        .font(.system(size: 12, weight: .semibold, design: .monospaced))
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Text("Mole CLI 正在扫描；大目录可能需要更长时间。")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }
            .padding(.vertical, 16)
        }
    }

    private func errorPanel(_ message: String) -> some View {
        Panel("分析没有完成", symbol: "exclamationmark.triangle.fill", tint: .moleRose) {
            Text(message)
                .font(.system(size: 11.5))
                .foregroundStyle(.secondary)
                .textSelection(.enabled)
            Button("重试") { model.scan(bridge: bridge) }
                .buttonStyle(SecondaryButtonStyle(tint: .moleRose))
        }
    }

    @ViewBuilder
    private func reportContent(_ report: AnalyzeReport) -> some View {
        HStack(spacing: 12) {
            compactMetric("总大小", MetricFormat.bytes(report.totalSize), "externaldrive.fill", .moleAccent)
            compactMetric("文件数", MetricFormat.compactCount(report.totalFiles), "doc.on.doc.fill", .moleSky)
            compactMetric("耗时", durationText(report.durationMs), "stopwatch.fill", .moleViolet)
            compactMetric("扫描状态", scanStatusLabel(report.scanStatus), "checkmark.shield.fill",
                          report.scanStatus == "complete" ? .moleAccent : .moleAmber)
        }

        if let path = report.path {
            HStack(spacing: 7) {
                Image(systemName: "folder")
                Text(path)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer()
                if report.scanStatus != "complete" {
                    Pill(text: "部分结果：权限不足或项目已变化", color: .moleAmber)
                }
            }
            .font(.system(size: 10.5, design: .monospaced))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 4)
        }

        Panel("空间占用", symbol: "chart.bar.fill", tint: .moleAccent) {
            if report.allEntries.isEmpty {
                EmptyStateView(symbol: "folder", title: "这个文件夹是空的",
                               message: "没有可列出的项目。", tint: .moleAccent)
                    .frame(maxWidth: .infinity)
            } else {
                let maximum = report.allEntries.first?.sizeBytes ?? 1
                VStack(spacing: 0) {
                    ForEach(Array(report.allEntries.prefix(14).enumerated()), id: \.offset) { index, entry in
                        entryRow(entry, maximum: maximum, rank: index)
                        if index < min(report.allEntries.count, 14) - 1 {
                            Divider().opacity(0.5)
                        }
                    }
                }
                HStack(spacing: 5) {
                    Image(systemName: "cursorarrow.click.2")
                    Text("点击文件夹继续下钻；点击文件在 Finder 中显示")
                }
                .font(.system(size: 10))
                .foregroundStyle(.tertiary)
                .padding(.top, 3)
            }
        }

        if !report.allLargeFiles.isEmpty {
            Panel("大文件", symbol: "doc.fill", tint: .moleAmber) {
                VStack(spacing: 0) {
                    ForEach(Array(report.allLargeFiles.prefix(10).enumerated()), id: \.offset) { index, entry in
                        Button {
                            reveal(entry)
                        } label: {
                            HStack(spacing: 10) {
                                Image(systemName: "doc.fill")
                                    .foregroundStyle(Color.moleAmber)
                                    .frame(width: 18)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(entry.displayName)
                                        .font(.system(size: 12, weight: .medium))
                                        .lineLimit(1)
                                    if let path = entry.path {
                                        Text((path as NSString).deletingLastPathComponent)
                                            .font(.system(size: 9.5, design: .monospaced))
                                            .foregroundStyle(.tertiary)
                                            .lineLimit(1)
                                            .truncationMode(.middle)
                                    }
                                }
                                Spacer()
                                Text(MetricFormat.bytes(entry.sizeBytes))
                                    .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                                    .monospacedDigit()
                            }
                            .padding(.vertical, 7)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        if index < min(report.allLargeFiles.count, 10) - 1 {
                            Divider().opacity(0.5)
                        }
                    }
                }
            }
        }
    }

    private func entryRow(_ entry: AnalyzeEntry, maximum: Double, rank: Int) -> some View {
        let ratio = maximum > 0 ? min(1, max(0, entry.sizeBytes / maximum)) : 0
        let tint = Color.moleAccent
        return Button {
            if entry.isDir == true {
                model.scan(bridge: bridge, target: entry.path)
            } else {
                reveal(entry)
            }
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 7) {
                    Image(systemName: entry.isDir == true ? "folder.fill" : "doc.fill")
                        .font(.system(size: 11))
                        .foregroundStyle(entry.isDir == true ? tint : Color.moleSky)
                        .frame(width: 18)
                    Text(entry.displayName)
                        .font(.system(size: 12, weight: rank == 0 ? .semibold : .medium))
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Spacer(minLength: 8)
                    Text(MetricFormat.bytes(entry.sizeBytes))
                        .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
                GeometryReader { geometry in
                    ZStack(alignment: .leading) {
                        RoundedRectangle(cornerRadius: 3).fill(Color.primary.opacity(0.065))
                        RoundedRectangle(cornerRadius: 3)
                            .fill(LinearGradient(colors: [tint.opacity(0.55), tint.opacity(0.92)],
                                                 startPoint: .leading, endPoint: .trailing))
                            .frame(width: max(5, geometry.size.width * ratio))
                    }
                }
                .frame(height: 5)
                .padding(.leading, 25)
            }
            .padding(.vertical, 7)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(entry.isDir == true ? "分析这个文件夹" : "在 Finder 中显示")
    }

    private func compactMetric(_ label: String, _ value: String, _ symbol: String, _ tint: Color) -> some View {
        HStack(spacing: 9) {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: 30, height: 30)
                .background(tint.opacity(0.12), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            VStack(alignment: .leading, spacing: 1) {
                Text(label).font(.system(size: 9.5, weight: .medium)).foregroundStyle(.tertiary)
                Text(value).font(.system(size: 14, weight: .bold, design: .rounded)).monospacedDigit()
            }
            Spacer(minLength: 0)
        }
        .padding(11)
        .frame(maxWidth: .infinity)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
            .strokeBorder(Color.primary.opacity(0.065), lineWidth: 1))
    }

    private func scanStatusLabel(_ status: String?) -> String {
        switch status {
        case "complete": return "完整"
        case "partial": return "部分"
        case "unavailable": return "不可用"
        default: return status ?? "—"
        }
    }

    private func durationText(_ milliseconds: Double?) -> String {
        guard let milliseconds, milliseconds.isFinite else { return "—" }
        if milliseconds < 1000 { return String(format: "%.0f ms", milliseconds) }
        return String(format: "%.1f s", milliseconds / 1000)
    }

    private func reveal(_ entry: AnalyzeEntry) {
        guard let path = entry.path, !path.isEmpty else { return }
        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
    }
}
