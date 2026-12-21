import AppKit
import SwiftUI

struct DiskView: View {
    @EnvironmentObject private var bridge: MoleBridge
    @ObservedObject var model: DiskViewModel
    @State private var hasAutoStarted = false

    var body: some View {
        Form {
            Section("要分析的文件夹") {
                pathFields
            }

            if model.isScanning {
                Section("扫描") {
                    scanningContent
                }
            } else if let error = model.errorMessage {
                Section {
                    ContentUnavailableView {
                        Label("扫描未完成", systemImage: "exclamationmark.triangle")
                    } description: {
                        Text(error)
                    } actions: {
                        Button("重试") { model.scan(bridge: bridge) }
                    }
                }
            } else if let report = model.report {
                reportContent(report)
            } else {
                Section {
                    ContentUnavailableView {
                        Label("尚未选择文件夹", systemImage: "folder")
                    } description: {
                        Text("选择一个文件夹并点按“分析”。")
                    }
                }
            }
        }
        .formStyle(.grouped)
        .navigationTitle("磁盘")
        .navigationSubtitle("浏览文件夹的磁盘空间占用")
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                if model.isScanning {
                    Button("停止扫描", systemImage: "stop.circle") {
                        model.cancelScan()
                    }
                } else {
                    Button("重新扫描", systemImage: "arrow.clockwise") {
                        model.scan(bridge: bridge)
                    }
                    .disabled(model.path.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
        .task {
            guard !hasAutoStarted else { return }
            hasAutoStarted = true
            if model.report == nil, !model.isScanning, model.errorMessage == nil {
                model.scan(bridge: bridge)
            }
        }
    }

    @ViewBuilder
    private var pathFields: some View {
        TextField("文件夹路径", text: $model.path, prompt: Text("例如 ~/Downloads"))
            .textFieldStyle(.roundedBorder)
            .onSubmit { model.scan(bridge: bridge) }

        HStack {
            Button("选取…", systemImage: "folder") {
                model.pickDirectory()
            }
            .disabled(model.isScanning)

            Spacer()

            Button("分析") {
                model.scan(bridge: bridge)
            }
            .buttonStyle(.borderedProminent)
            .disabled(model.isScanning)
        }

        Text("Mole CLI 只在这台 Mac 上扫描该文件夹，不会上传文件名或统计结果。")
            .font(.callout)
            .foregroundStyle(.secondary)
    }

    private var scanningContent: some View {
        HStack(spacing: 12) {
            ProgressView()
                .controlSize(.small)
            VStack(alignment: .leading, spacing: 2) {
                Text(model.path)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Text("Mole CLI 正在扫描，大文件夹可能需要更长时间。")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            Spacer()
        }
    }

    @ViewBuilder
    private func reportContent(_ report: AnalyzeReport) -> some View {
        let entries = report.allEntries
        let largeFiles = report.allLargeFiles

        Section("扫描摘要") {
            Grid(alignment: .leading, horizontalSpacing: 24, verticalSpacing: 6) {
                GridRow {
                    Text("总大小")
                    Text("文件数")
                    Text("耗时")
                    Text("扫描状态")
                }
                .font(.caption)
                .foregroundStyle(.secondary)

                GridRow {
                    Text(MetricFormat.bytes(report.totalSize))
                    Text(MetricFormat.compactCount(report.totalFiles))
                    Text(durationText(report.durationMs))
                    Text(scanStatusLabel(report.scanStatus))
                }
                .font(.title3)
                .fontWeight(.semibold)
                .monospacedDigit()
            }

            if let path = report.path {
                LabeledContent("位置") {
                    Text(path)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .textSelection(.enabled)
                }
            }

            if report.scanStatus != "complete" {
                Label("部分结果：权限不足或项目已变化。", systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.orange)
            }
        }

        Section("空间占用") {
            if entries.isEmpty {
                Text("此文件夹为空。")
                    .foregroundStyle(.secondary)
            } else {
                let maximum = entries.first?.sizeBytes ?? 1
                ForEach(Array(entries.prefix(14).enumerated()), id: \.offset) { _, entry in
                    entryRow(entry, maximum: maximum)
                }
                Text("点按文件夹查看下一级；点按文件在 Finder 中显示。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }

        if !largeFiles.isEmpty {
            Section("大文件") {
                ForEach(Array(largeFiles.prefix(10).enumerated()), id: \.offset) { _, entry in
                    Button {
                        reveal(entry)
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: "doc")
                                .foregroundStyle(.secondary)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(entry.displayName)
                                    .lineLimit(1)
                                if let path = entry.path {
                                    Text((path as NSString).deletingLastPathComponent)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                        .truncationMode(.middle)
                                }
                            }
                            Spacer()
                            Text(MetricFormat.bytes(entry.sizeBytes))
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help("在 Finder 中显示")
                }
            }
        }
    }

    private func entryRow(_ entry: AnalyzeEntry, maximum: Double) -> some View {
        let isDirectory = entry.isDir == true
        return Button {
            if isDirectory {
                model.scan(bridge: bridge, target: entry.path)
            } else {
                reveal(entry)
            }
        } label: {
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 8) {
                    Image(systemName: isDirectory ? "folder" : "doc")
                        .foregroundStyle(.secondary)
                        .frame(width: 16)
                    Text(entry.displayName)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Spacer(minLength: 8)
                    Text(MetricFormat.bytes(entry.sizeBytes))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                    if isDirectory {
                        Image(systemName: "chevron.right")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                ProgressView(value: entry.sizeBytes, total: max(maximum, 1))
                    .progressViewStyle(.linear)
                    .accessibilityHidden(true)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(isDirectory ? "分析这个文件夹" : "在 Finder 中显示")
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
