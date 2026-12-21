import SwiftUI

struct OverviewView: View {
    @EnvironmentObject private var bridge: MoleBridge
    let goTo: (AppSection) -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                PageTitle("系统概览", headerSubtitle) {
                    StatusBadge()
                }

                if let snapshot = bridge.snapshot {
                    HStack(alignment: .top, spacing: 14) {
                        HealthCard(snapshot: snapshot)
                            .frame(maxWidth: .infinity, minHeight: 218, alignment: .topLeading)
                        CPUCard(status: snapshot.cpu)
                            .frame(maxWidth: .infinity, minHeight: 218, alignment: .topLeading)
                        MemoryCard(status: snapshot.memory)
                            .frame(maxWidth: .infinity, minHeight: 218, alignment: .topLeading)
                    }

                    HStack(alignment: .top, spacing: 14) {
                        DiskCard(snapshot: snapshot, openDisk: { goTo(.disk) })
                            .frame(maxWidth: .infinity, minHeight: 198, alignment: .topLeading)
                        NetworkCard(snapshot: snapshot)
                            .frame(maxWidth: .infinity, minHeight: 198, alignment: .topLeading)
                        BatteryCard(snapshot: snapshot)
                            .frame(maxWidth: .infinity, minHeight: 198, alignment: .topLeading)
                    }

                    ProcessCard(snapshot: snapshot, notice: bridge.statusNotice)
                } else {
                    waitingState
                }
            }
            .padding(.horizontal, 26)
            .padding(.bottom, 26)
        }
        .scrollIndicators(.hidden)
    }

    private var headerSubtitle: String {
        guard let snapshot = bridge.snapshot else {
            return "由内置 Mole CLI 提供实时数据"
        }
        let os = snapshot.hardware?.osVersion?.isEmpty == false
            ? snapshot.hardware?.osVersion ?? ""
            : snapshot.platform ?? ""
        let uptime = snapshot.uptime.map { "已运行 \($0)" } ?? ""
        return [snapshot.title, os, uptime].filter { !$0.isEmpty }.joined(separator: "  ·  ")
    }

    private var waitingState: some View {
        VStack(spacing: 10) {
            switch bridge.streamState {
            case .failed(let message):
                EmptyStateView(symbol: "antenna.radiowaves.left.and.right.slash",
                               title: "状态流没有连接上",
                               message: "\(message)\n请确认内置 Mole CLI 已正确打包。",
                               tint: .moleAmber)
                Button("重新连接") { bridge.reconnectStatusStream() }
                    .buttonStyle(SecondaryButtonStyle())
            case .starting:
                EmptyStateView(symbol: "waveform.path.ecg",
                               title: "正在读取系统状态",
                               message: "首次采样需要几秒钟。Mole CLI 正在以 JSON 流持续返回数据。")
            default:
                EmptyStateView(symbol: "bolt.horizontal.circle",
                               title: "等待状态数据",
                               message: "点击重试以启动 `mo status --watch`。")
                Button("启动状态流") { bridge.startStatusStream() }
                    .buttonStyle(PrimaryButtonStyle())
            }
        }
        .frame(maxWidth: .infinity, minHeight: 440)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous)
            .strokeBorder(Color.primary.opacity(0.07), lineWidth: 1))
    }
}

private struct StatusBadge: View {
    @EnvironmentObject private var bridge: MoleBridge

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { _ in
            HStack(spacing: 8) {
                HStack(spacing: 6) {
                    Circle()
                        .fill(color)
                        .frame(width: 7, height: 7)
                    Text(label)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(Color.primary.opacity(0.055), in: Capsule())

                if !bridge.streamState.isLive {
                    Button("重试") { bridge.reconnectStatusStream() }
                        .buttonStyle(SecondaryButtonStyle())
                }
            }
        }
    }

    private var color: Color {
        if bridge.streamState.isLive { return .moleAccent }
        if case .failed = bridge.streamState { return .moleRose }
        return .moleAmber
    }

    private var label: String {
        switch bridge.streamState {
        case .live:
            guard let date = bridge.lastSnapshotDate else { return "实时数据" }
            return "实时 · \(max(0, Int(Date().timeIntervalSince(date)))) 秒前"
        case .starting: return "正在采样…"
        case .failed: return "连接失败"
        case .stopped: return "未连接"
        }
    }
}

private struct HealthCard: View {
    let snapshot: StatusSnapshot

    var body: some View {
        let score = snapshot.healthScore ?? 0
        Panel("Mole 健康评分", symbol: "heart.text.square.fill", tint: scoreColor(score)) {
            HStack(alignment: .center, spacing: 13) {
                ScoreRing(score: score, size: 112, lineWidth: 11)
                VStack(alignment: .leading, spacing: 7) {
                    Text(scoreWord(score))
                        .font(.system(size: 17, weight: .bold, design: .rounded))
                        .foregroundStyle(scoreColor(score))
                    Text(snapshot.healthScoreMsg ?? "等待健康诊断")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(4)
                        .lineSpacing(2)
                    Pill(text: score >= 80 ? "状态良好" : "建议查看", color: scoreColor(score))
                }
            }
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
}

private struct CPUCard: View {
    let status: CPUStatus?

    var body: some View {
        let usage = status?.usage ?? 0
        Panel("处理器", symbol: "cpu.fill", tint: .moleSky) {
            HStack(alignment: .firstTextBaseline) {
                Text(MetricFormat.percent(usage))
                    .font(.system(size: 30, weight: .heavy, design: .rounded))
                    .monospacedDigit()
                Spacer()
                Text("\(MetricFormat.number(status?.logicalCpu ?? status?.coreCount)) 核")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)
            }
            MetricBar(value: usage, tint: .moleSky)

            if let cores = status?.perCore, !cores.isEmpty {
                HStack(alignment: .bottom, spacing: 4) {
                    ForEach(Array(cores.prefix(20).enumerated()), id: \.offset) { _, value in
                        GeometryReader { geometry in
                            ZStack(alignment: .bottom) {
                                Capsule().fill(Color.primary.opacity(0.075))
                                Capsule()
                                    .fill(Color.moleSky.opacity(0.86))
                                    .frame(height: max(3, geometry.size.height * CGFloat(clamp01(value / 100))))
                            }
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
                .frame(height: 27)
            }

            HStack(spacing: 12) {
                loadItem("1m", status?.load1)
                loadItem("5m", status?.load5)
                loadItem("15m", status?.load15)
            }
        }
    }

    private func loadItem(_ label: String, _ value: Double?) -> some View {
        HStack(spacing: 3) {
            Text(label).foregroundStyle(.tertiary)
            Text(String(format: "%.2f", value ?? 0)).monospacedDigit()
        }
        .font(.system(size: 10.5, weight: .medium))
    }

    private func clamp01(_ value: Double) -> Double {
        min(1, max(0, value.isFinite ? value : 0))
    }
}

private struct MemoryCard: View {
    let status: MemoryStatus?

    var body: some View {
        let percent = status?.usedPercent ?? 0
        Panel("内存", symbol: "memorychip.fill", tint: .moleViolet) {
            HStack(alignment: .firstTextBaseline) {
                Text(MetricFormat.percent(percent))
                    .font(.system(size: 30, weight: .heavy, design: .rounded))
                    .monospacedDigit()
                Spacer()
                Pill(text: pressureLabel(status?.pressure), color: pressureColor(status?.pressure))
            }
            MetricBar(value: percent, tint: .moleViolet)
            HStack {
                Text("已用 \(MetricFormat.bytes(status?.used))")
                Spacer()
                Text("共 \(MetricFormat.bytes(status?.total))")
            }
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(.secondary)
            HStack(spacing: 12) {
                labelValue("可用", MetricFormat.bytes(status?.available))
                labelValue("交换", MetricFormat.bytes(status?.swapUsed))
            }
        }
    }

    private func labelValue(_ label: String, _ value: String) -> some View {
        HStack(spacing: 4) {
            Text(label).foregroundStyle(.tertiary)
            Text(value).foregroundStyle(.secondary)
        }
        .font(.system(size: 10.5, weight: .medium))
    }
}

private struct DiskCard: View {
    let snapshot: StatusSnapshot
    let openDisk: () -> Void

    var body: some View {
        let disk = snapshot.mainDisk
        let percent = disk?.usedPercent ?? 0
        Panel("主磁盘", symbol: "internaldrive.fill", tint: .moleAccent) {
            HStack(alignment: .firstTextBaseline) {
                Text(MetricFormat.percent(percent))
                    .font(.system(size: 26, weight: .heavy, design: .rounded))
                    .monospacedDigit()
                Spacer()
                Text("可用 \(MetricFormat.bytes(disk?.freeBytes))")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)
            }
            MetricBar(value: percent, tint: .moleAccent)
            HStack {
                Text("已用 \(MetricFormat.bytes(disk?.used)) / \(MetricFormat.bytes(disk?.total))")
                Spacer()
            }
            .font(.system(size: 10.5, weight: .medium))
            .foregroundStyle(.secondary)
            HStack {
                Text(disk?.fstype?.uppercased() ?? "—")
                    .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                    .foregroundStyle(.tertiary)
                Spacer()
                Button(action: openDisk) {
                    HStack(spacing: 4) {
                        Text("磁盘分析")
                        Image(systemName: "arrow.right")
                    }
                }
                .buttonStyle(SecondaryButtonStyle(tint: .moleAccent))
            }
        }
    }
}

private struct NetworkCard: View {
    let snapshot: StatusSnapshot

    var body: some View {
        let rxHistory = snapshot.networkHistory?.rxHistory ?? []
        let rx = rxHistory.last ?? (snapshot.network ?? []).compactMap(\.rxRateMbs).max() ?? 0
        let tx = snapshot.networkHistory?.txHistory?.last
            ?? (snapshot.network ?? []).compactMap(\.txRateMbs).max() ?? 0
        Panel("网络", symbol: "arrow.up.arrow.down", tint: .moleSky) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(MetricFormat.rate(rx))
                        .font(.system(size: 19, weight: .bold, design: .rounded))
                        .monospacedDigit()
                    Text("下载").font(.system(size: 10)).foregroundStyle(.secondary)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 2) {
                    Text(MetricFormat.rate(tx))
                        .font(.system(size: 14, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                    Text("上传").font(.system(size: 10)).foregroundStyle(.secondary)
                }
            }
            Sparkline(values: rxHistory, color: .moleSky)
                .frame(height: 30)
            HStack(spacing: 5) {
                Image(systemName: "point.3.connected.trianglepath.dotted")
                Text("\(snapshot.network?.count ?? 0) 个接口")
                if snapshot.proxy?.enabled == true {
                    Text("· 代理 \(snapshot.proxy?.type ?? "")").lineLimit(1)
                }
            }
            .font(.system(size: 10, weight: .medium))
            .foregroundStyle(.tertiary)
        }
    }
}

private struct BatteryCard: View {
    let snapshot: StatusSnapshot

    var body: some View {
        let battery = snapshot.batteries?.first
        Panel("电池与温度", symbol: "battery.75percent", tint: .moleAmber) {
            if let battery {
                HStack(alignment: .firstTextBaseline) {
                    Text(MetricFormat.percent(battery.percent))
                        .font(.system(size: 26, weight: .heavy, design: .rounded))
                        .monospacedDigit()
                    Spacer()
                    Text(batteryStatusLabel(battery.status))
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                }
                MetricBar(value: battery.percent ?? 0, tint: .moleAmber)
                HStack(spacing: 10) {
                    tinyValue("健康", battery.health ?? "—")
                    tinyValue("循环", battery.cycleCount.map { "\(Int($0))" } ?? "—")
                    tinyValue("容量", battery.capacity.map { "\(Int($0))%" } ?? "—")
                }
                Text("电池温度 \(MetricFormat.number(snapshot.thermal?.batteryTemp, digits: 1))°C"
                     + (battery.timeLeft.map { " · 剩余 \($0)" } ?? ""))
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
            } else {
                HStack(spacing: 10) {
                    Image(systemName: "powerplug.fill")
                        .font(.system(size: 22))
                        .foregroundStyle(Color.moleAmber)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("未检测到电池").font(.system(size: 12, weight: .semibold))
                        Text("Mac 可能正在使用外接电源").font(.system(size: 10)).foregroundStyle(.secondary)
                    }
                }
                Spacer(minLength: 0)
            }
        }
    }

    private func tinyValue(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(label).font(.system(size: 9)).foregroundStyle(.tertiary)
            Text(value).font(.system(size: 10.5, weight: .semibold)).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct ProcessCard: View {
    let snapshot: StatusSnapshot
    let notice: String?

    var body: some View {
        Panel("占用最高的进程", symbol: "list.number", tint: .moleAmber) {
            if let processes = snapshot.topProcesses, !processes.isEmpty {
                VStack(spacing: 0) {
                    ForEach(Array(processes.prefix(6).enumerated()), id: \.offset) { index, process in
                        processRow(process)
                        if index < min(processes.count, 6) - 1 {
                            Divider().opacity(0.55)
                        }
                    }
                }
            } else {
                HStack(spacing: 10) {
                    Image(systemName: "hourglass")
                        .font(.system(size: 16, weight: .medium))
                        .foregroundStyle(Color.moleAmber)
                    VStack(alignment: .leading, spacing: 3) {
                        Text("还没有进程采样")
                            .font(.system(size: 12, weight: .semibold))
                        Text(notice ?? "CLI 正在预热采集器，稍后会自动显示 CPU 与内存占用最高的进程。")
                            .font(.system(size: 10.5))
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                    }
                }
                .padding(.vertical, 5)
            }
        }
    }

    private func processRow(_ process: ProcessSample) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "terminal.fill")
                .font(.system(size: 10))
                .foregroundStyle(.tertiary)
                .frame(width: 18)
            VStack(alignment: .leading, spacing: 1) {
                Text(process.name ?? "未知进程")
                    .font(.system(size: 12, weight: .semibold))
                    .lineLimit(1)
                Text("PID \(process.pid.map { String(Int($0)) } ?? "—")")
                    .font(.system(size: 9.5, design: .monospaced))
                    .foregroundStyle(.tertiary)
            }
            Spacer(minLength: 10)
            Text(MetricFormat.percent(process.cpu))
                .font(.system(size: 12, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .frame(width: 50, alignment: .trailing)
            Text("CPU")
                .font(.system(size: 9, weight: .medium))
                .foregroundStyle(.tertiary)
                .frame(width: 25, alignment: .leading)
            MetricBar(value: min(100, process.cpu ?? 0), tint: .moleAmber, height: 4)
                .frame(width: 90)
            Text(MetricFormat.percent(process.memory))
                .font(.system(size: 10.5, weight: .medium))
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .frame(width: 42, alignment: .trailing)
            Text("内存")
                .font(.system(size: 9, weight: .medium))
                .foregroundStyle(.tertiary)
        }
        .padding(.vertical, 7)
    }
}
