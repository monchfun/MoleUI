import SwiftUI

struct OverviewView: View {
    @EnvironmentObject private var bridge: MoleBridge
    let goTo: (AppSection) -> Void

    var body: some View {
        Group {
            if let snapshot = bridge.snapshot {
                snapshotForm(snapshot)
            } else {
                waitingState
            }
        }
        .navigationTitle("概览")
        .navigationSubtitle("实时系统状态")
    }

    private var waitingState: some View {
        VStack(spacing: 16) {
            switch bridge.streamState {
            case .failed(let message):
                ContentUnavailableView {
                    Label("无法读取系统状态", systemImage: "antenna.radiowaves.left.and.right.slash")
                } description: {
                    Text("\(message)\n请确认内置的 Mole CLI 已正确打包。")
                } actions: {
                    Button("重新连接") { bridge.reconnectStatusStream() }
                }
            case .starting:
                ProgressView("正在读取系统状态…")
            default:
                ContentUnavailableView {
                    Label("没有系统状态数据", systemImage: "waveform.path.ecg")
                } description: {
                    Text("启动状态流后，系统概览会显示在这里。")
                } actions: {
                    Button("启动状态流") { bridge.startStatusStream() }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding()
    }

    private func snapshotForm(_ snapshot: StatusSnapshot) -> some View {
        Form {
            Section("此 Mac") {
                LabeledContent("机型", value: snapshot.title)
                if let os = snapshot.hardware?.osVersion, !os.isEmpty {
                    LabeledContent("操作系统", value: os)
                }
                if let uptime = snapshot.uptime, !uptime.isEmpty {
                    LabeledContent("运行时间", value: uptime)
                }
                LabeledContent("状态流") {
                    Label(statusLabel, systemImage: statusSymbol)
                        .foregroundStyle(.secondary)
                }
                if !bridge.streamState.isLive {
                    Button("重新连接") { bridge.reconnectStatusStream() }
                }
            }

            Section("健康状况") {
                healthContent(snapshot)
            }

            Section("处理器") {
                cpuContent(snapshot.cpu)
            }

            Section("内存") {
                memoryContent(snapshot.memory)
            }

            Section("磁盘") {
                diskContent(snapshot.mainDisk)
            }

            Section("网络") {
                networkContent(snapshot)
            }

            Section("电池") {
                batteryContent(snapshot)
            }

            Section("占用最高的进程") {
                processContent(snapshot, notice: bridge.statusNotice)
            }
        }
        .formStyle(.grouped)
    }

    @ViewBuilder
    private func healthContent(_ snapshot: StatusSnapshot) -> some View {
        if let score = snapshot.healthScore {
            HStack(alignment: .firstTextBaseline) {
                Text("\(score)")
                    .font(.title2)
                    .fontWeight(.semibold)
                    .monospacedDigit()
                Text("/ 100")
                    .foregroundStyle(.secondary)
                Spacer()
                Text(scoreWord(score))
                    .foregroundStyle(.secondary)
            }
            ProgressView(value: Double(min(100, max(0, score))), total: 100)
                .tint(scoreColor(score))
                .accessibilityLabel("健康评分")
            if let message = snapshot.healthScoreMsg, !message.isEmpty {
                Text(message)
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
        } else {
            Text("正在获取健康评分…")
                .foregroundStyle(.secondary)
        }
    }

    @ViewBuilder
    private func cpuContent(_ status: CPUStatus?) -> some View {
        let usage = clampedPercent(status?.usage)
        HStack(alignment: .firstTextBaseline) {
            Text(MetricFormat.percent(status?.usage))
                .font(.title2)
                .fontWeight(.semibold)
                .monospacedDigit()
            Spacer()
            Text("\(MetricFormat.number(status?.logicalCpu ?? status?.coreCount)) 核")
                .foregroundStyle(.secondary)
        }
        ProgressView(value: usage, total: 100)
            .accessibilityLabel("处理器使用率")

        if let cores = status?.perCore, !cores.isEmpty {
            DisclosureGroup("各核心使用率") {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 44), spacing: 8)],
                          alignment: .leading, spacing: 8) {
                    ForEach(Array(cores.prefix(20).enumerated()), id: \.offset) { index, value in
                        VStack(alignment: .leading, spacing: 2) {
                            ProgressView(value: clampedPercent(value), total: 100)
                                .accessibilityLabel("核心 \(index + 1) 使用率")
                            Text("\(index + 1)")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .monospacedDigit()
                        }
                    }
                }
                .padding(.vertical, 4)
            }
        }

        LabeledContent("负载均值（1 / 5 / 15 分钟）", value: loadAverages(status))
    }

    @ViewBuilder
    private func memoryContent(_ status: MemoryStatus?) -> some View {
        let percent = clampedPercent(status?.usedPercent)
        HStack(alignment: .firstTextBaseline) {
            Text(MetricFormat.percent(status?.usedPercent))
                .font(.title2)
                .fontWeight(.semibold)
                .monospacedDigit()
            Spacer()
            Text("内存压力：\(pressureLabel(status?.pressure))")
                .foregroundStyle(pressureColor(status?.pressure))
        }
        ProgressView(value: percent, total: 100)
            .accessibilityLabel("内存使用率")
        LabeledContent("已用", value: MetricFormat.bytes(status?.used))
        LabeledContent("可用", value: MetricFormat.bytes(status?.available))
        LabeledContent("总数", value: MetricFormat.bytes(status?.total))
        LabeledContent("交换空间", value: MetricFormat.bytes(status?.swapUsed))
    }

    @ViewBuilder
    private func diskContent(_ disk: DiskInfo?) -> some View {
        let percent = clampedPercent(disk?.usedPercent)
        HStack(alignment: .firstTextBaseline) {
            Text(MetricFormat.percent(disk?.usedPercent))
                .font(.title2)
                .fontWeight(.semibold)
                .monospacedDigit()
            Spacer()
            Text("可用 \(MetricFormat.bytes(disk?.freeBytes))")
                .foregroundStyle(.secondary)
        }
        ProgressView(value: percent, total: 100)
            .accessibilityLabel("磁盘使用率")
        LabeledContent("已用", value: MetricFormat.bytes(disk?.used))
        LabeledContent("总数", value: MetricFormat.bytes(disk?.total))
        if let fileSystem = disk?.fstype, !fileSystem.isEmpty {
            LabeledContent("文件系统", value: fileSystem.uppercased())
        }
        Button("打开磁盘分析") { goTo(.disk) }
    }

    @ViewBuilder
    private func networkContent(_ snapshot: StatusSnapshot) -> some View {
        let rxHistory = snapshot.networkHistory?.rxHistory ?? []
        let rx = rxHistory.last ?? (snapshot.network ?? []).compactMap(\.rxRateMbs).max() ?? 0
        let tx = snapshot.networkHistory?.txHistory?.last
            ?? (snapshot.network ?? []).compactMap(\.txRateMbs).max() ?? 0

        LabeledContent("下载", value: MetricFormat.rate(rx))
        LabeledContent("上传", value: MetricFormat.rate(tx))
        LabeledContent("网络接口", value: "\(snapshot.network?.count ?? 0) 个")
        if snapshot.proxy?.enabled == true {
            LabeledContent("代理", value: snapshot.proxy?.type ?? "已启用")
        }
    }

    @ViewBuilder
    private func batteryContent(_ snapshot: StatusSnapshot) -> some View {
        if let battery = snapshot.batteries?.first {
            HStack(alignment: .firstTextBaseline) {
                Text(MetricFormat.percent(battery.percent))
                    .font(.title2)
                    .fontWeight(.semibold)
                    .monospacedDigit()
                Spacer()
                Text(batteryStatusLabel(battery.status))
                    .foregroundStyle(.secondary)
            }
            ProgressView(value: clampedPercent(battery.percent), total: 100)
                .accessibilityLabel("电池电量")
            LabeledContent("健康状况", value: battery.health ?? "—")
            LabeledContent("循环次数", value: battery.cycleCount.map { "\(Int($0))" } ?? "—")
            LabeledContent("容量", value: battery.capacity.map { "\(Int($0))%" } ?? "—")
            if let temperature = snapshot.thermal?.batteryTemp {
                LabeledContent("电池温度", value: "\(MetricFormat.number(temperature, digits: 1)) °C")
            }
            if let timeLeft = battery.timeLeft, !timeLeft.isEmpty {
                LabeledContent("剩余时间", value: timeLeft)
            }
        } else {
            Label("未检测到电池", systemImage: "powerplug")
                .foregroundStyle(.secondary)
        }
    }

    @ViewBuilder
    private func processContent(_ snapshot: StatusSnapshot, notice: String?) -> some View {
        if let processes = snapshot.topProcesses, !processes.isEmpty {
            let rows = Array(processes.prefix(6).enumerated()).map {
                ProcessRow(id: $0.offset, sample: $0.element)
            }
            Table(rows) {
                TableColumn("进程") { row in
                    Text(row.sample.name ?? "未知进程")
                        .lineLimit(1)
                }
                TableColumn("PID") { row in
                    Text(row.sample.pid.map { String(Int($0)) } ?? "—")
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
                .width(min: 50, ideal: 64, max: 90)
                TableColumn("CPU") { row in
                    Text(MetricFormat.percent(row.sample.cpu))
                        .monospacedDigit()
                        .frame(maxWidth: .infinity, alignment: .trailing)
                }
                .width(min: 50, ideal: 64, max: 90)
                TableColumn("内存") { row in
                    Text(MetricFormat.percent(row.sample.memory))
                        .monospacedDigit()
                        .frame(maxWidth: .infinity, alignment: .trailing)
                }
                .width(min: 50, ideal: 64, max: 90)
            }
            .tableStyle(.inset(alternatesRowBackgrounds: true))
            .frame(height: 190)
        } else {
            Label("还没有进程采样", systemImage: "hourglass")
                .foregroundStyle(.secondary)
            Text(notice ?? "Mole CLI 正在采集进程信息，稍后会自动显示。")
                .font(.callout)
                .foregroundStyle(.secondary)
        }
    }

    private func scoreWord(_ score: Int) -> String {
        switch score {
        case 85...: return "状况出色"
        case 70..<85: return "总体尚可"
        case 50..<70: return "值得关注"
        default: return "需要维护"
        }
    }

    private var statusLabel: String {
        switch bridge.streamState {
        case .live: return "正在实时更新"
        case .starting: return "正在连接…"
        case .failed: return "连接失败"
        case .stopped: return "未连接"
        }
    }

    private var statusSymbol: String {
        switch bridge.streamState {
        case .live: return "checkmark.circle"
        case .starting: return "arrow.triangle.2.circlepath"
        case .failed: return "exclamationmark.triangle"
        case .stopped: return "circle"
        }
    }

    private func clampedPercent(_ value: Double?) -> Double {
        guard let value, value.isFinite else { return 0 }
        return min(100, max(0, value))
    }

    private func loadAverages(_ status: CPUStatus?) -> String {
        [status?.load1, status?.load5, status?.load15]
            .map { value in
                guard let value, value.isFinite else { return "—" }
                return String(format: "%.2f", value)
            }
            .joined(separator: " / ")
    }
}

private struct ProcessRow: Identifiable {
    let id: Int
    let sample: ProcessSample
}
