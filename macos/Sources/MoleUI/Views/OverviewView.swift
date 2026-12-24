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
                if let totalRAM = snapshot.hardware?.totalRam, !totalRAM.isEmpty {
                    LabeledContent("内存容量", value: totalRAM)
                }
                if let diskSize = snapshot.hardware?.diskSize, !diskSize.isEmpty {
                    LabeledContent("存储容量", value: diskSize)
                }
                if let refreshRate = snapshot.hardware?.refreshRate, !refreshRate.isEmpty {
                    LabeledContent("刷新率", value: refreshRate)
                }
                if let processes = snapshot.procs {
                    LabeledContent("进程总数", value: MetricFormat.compactCount(processes))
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

            if let gpu = snapshot.gpu, !gpu.isEmpty {
                Section("图形处理器") {
                    gpuContent(gpu)
                }
            }

            Section("内存") {
                memoryContent(snapshot.memory)
            }

            Section("磁盘") {
                diskContent(snapshot)
            }

            Section("网络") {
                networkContent(snapshot)
            }

            Section("电池") {
                batteryContent(snapshot)
            }

            if hasThermalData(snapshot) {
                Section("温度与供电") {
                    thermalContent(snapshot.thermal)
                }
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

        if let pCores = status?.pCoreCount, let eCores = status?.eCoreCount,
           pCores > 0 || eCores > 0 {
            LabeledContent("性能核 / 能效核", value: "\(Int(pCores)) / \(Int(eCores))")
        }

        if let cores = status?.perCore, !cores.isEmpty {
            DisclosureGroup(status?.perCoreEstimated == true ? "各核心使用率（估算）" : "各核心使用率") {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 44), spacing: 8)],
                          alignment: .leading, spacing: 8) {
                    ForEach(Array(cores.enumerated()), id: \.offset) { index, value in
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
    private func gpuContent(_ gpus: [GPUInfo]) -> some View {
        ForEach(Array(gpus.enumerated()), id: \.offset) { index, gpu in
            VStack(alignment: .leading, spacing: 5) {
                HStack(alignment: .firstTextBaseline) {
                    Text(gpu.name?.isEmpty == false ? gpu.name! : "图形处理器 \(index + 1)")
                        .font(.callout)
                        .fontWeight(.medium)
                    Spacer()
                    if let cores = gpu.coreCount, cores > 0 {
                        Text("\(Int(cores)) 核")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }
                }

                if let usage = gpu.usage, usage >= 0 {
                    HStack(alignment: .firstTextBaseline) {
                        ProgressView(value: clampedPercent(usage), total: 100)
                            .accessibilityLabel("图形处理器使用率")
                        Text(MetricFormat.percent(usage))
                            .font(.callout)
                            .monospacedDigit()
                            .frame(minWidth: 44, alignment: .trailing)
                    }
                } else {
                    Text("使用率不可用")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }

                if let used = gpu.memoryUsed, let total = gpu.memoryTotal, total > 0 {
                    LabeledContent("显存", value: "\(MetricFormat.bytes(used)) / \(MetricFormat.bytes(total))")
                }
            }
            .padding(.vertical, 3)
        }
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
        if let cached = status?.cached, cached > 0 {
            LabeledContent("可回收缓存", value: MetricFormat.bytes(cached))
        }
        if let total = status?.swapTotal, total > 0 {
            LabeledContent("交换空间", value: "\(MetricFormat.bytes(status?.swapUsed)) / \(MetricFormat.bytes(total))")
        } else {
            LabeledContent("交换空间", value: MetricFormat.bytes(status?.swapUsed))
        }
    }

    @ViewBuilder
    private func diskContent(_ snapshot: StatusSnapshot) -> some View {
        let disk = snapshot.mainDisk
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
        if let smart = disk?.smartStatus, !smart.isEmpty {
            LabeledContent("SMART", value: smart)
        }
        if let purgeable = disk?.purgeable, purgeable > 0 {
            LabeledContent("可清除空间", value: MetricFormat.bytes(purgeable))
        }
        if let diskIO = snapshot.diskIo {
            LabeledContent(
                "磁盘读写",
                value: "读 \(MetricFormat.rate(diskIO.readRate)) · 写 \(MetricFormat.rate(diskIO.writeRate))"
            )
        }
        if let trashSize = snapshot.trashSize {
            let prefix = snapshot.trashApprox == true ? "约 " : ""
            LabeledContent("废纸篓", value: prefix + MetricFormat.bytes(trashSize))
        }
        if let disks = snapshot.disks, disks.count > 1 {
            DisclosureGroup("所有磁盘") {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(Array(disks.enumerated()), id: \.offset) { _, item in
                        HStack(alignment: .firstTextBaseline) {
                            VStack(alignment: .leading, spacing: 1) {
                                Text(item.mount ?? "未命名卷")
                                    .font(.callout)
                                Text(diskDetail(item))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Text("\(MetricFormat.bytes(item.used)) / \(MetricFormat.bytes(item.total))")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .monospacedDigit()
                        }
                    }
                }
                .padding(.vertical, 4)
            }
        }
        Button("打开磁盘分析") { goTo(.disk) }
    }

    private func diskDetail(_ disk: DiskInfo) -> String {
        let fs = (disk.fstype ?? "").uppercased()
        let external = disk.external == true ? "外置" : ""
        return [fs, external, disk.smartStatus ?? ""].filter { !$0.isEmpty }.joined(separator: " · ")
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
        if let interfaces = snapshot.network, !interfaces.isEmpty {
            DisclosureGroup("各接口实时速率") {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(Array(interfaces.enumerated()), id: \.offset) { _, item in
                        HStack(alignment: .firstTextBaseline) {
                            VStack(alignment: .leading, spacing: 1) {
                                Text(item.name ?? "未知接口")
                                    .font(.callout)
                                if let ip = item.ip, !ip.isEmpty {
                                    Text(ip)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                        .textSelection(.enabled)
                                }
                            }
                            Spacer()
                            Text("↓ \(MetricFormat.rate(item.rxRateMbs))  ↑ \(MetricFormat.rate(item.txRateMbs))")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .monospacedDigit()
                        }
                    }
                }
                .padding(.vertical, 4)
            }
        }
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

    private func hasThermalData(_ snapshot: StatusSnapshot) -> Bool {
        guard let thermal = snapshot.thermal else { return false }
        return (thermal.cpuTemp ?? 0) > 0 ||
            (thermal.gpuTemp ?? 0) > 0 ||
            (thermal.batteryTemp ?? 0) > 0 ||
            (thermal.fanSpeed ?? 0) > 0 ||
            (thermal.systemPower ?? 0) > 0 ||
            (thermal.adapterPower ?? 0) > 0 ||
            abs(thermal.batteryPower ?? 0) > 0
    }

    @ViewBuilder
    private func thermalContent(_ thermal: ThermalInfo?) -> some View {
        if let value = thermal?.cpuTemp, value > 0 {
            LabeledContent("CPU 温度", value: "\(MetricFormat.number(value, digits: 1)) °C")
        }
        if let value = thermal?.gpuTemp, value > 0 {
            LabeledContent("GPU 温度", value: "\(MetricFormat.number(value, digits: 1)) °C")
        }
        if let value = thermal?.batteryTemp, value > 0 {
            LabeledContent("电池温度", value: "\(MetricFormat.number(value, digits: 1)) °C")
        }
        if let fanCount = thermal?.fanCount, fanCount > 0 {
            LabeledContent("风扇", value: "\(Int(fanCount)) 个 · \(Int(thermal?.fanSpeed ?? 0)) RPM")
        } else if let speed = thermal?.fanSpeed, speed > 0 {
            LabeledContent("风扇转速", value: "\(Int(speed)) RPM")
        }
        if let value = thermal?.systemPower, value > 0 {
            LabeledContent("系统功耗", value: "\(MetricFormat.number(value, digits: 1)) W")
        }
        if let value = thermal?.adapterPower, value > 0 {
            LabeledContent("电源适配器", value: "\(MetricFormat.number(value, digits: 1)) W")
        }
        if let value = thermal?.batteryPower, value != 0 {
            let direction = value > 0 ? "放电" : "充电"
            LabeledContent("电池功率", value: "\(direction) \(MetricFormat.number(abs(value), digits: 1)) W")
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

            if snapshot.processStale == true {
                Label("进程采样暂时不可用，当前显示的是最近一次成功采样。", systemImage: "clock.badge.exclamationmark")
                    .font(.callout)
                    .foregroundStyle(.orange)
            }

            if let alerts = snapshot.processAlerts, !alerts.isEmpty {
                ForEach(Array(alerts.enumerated()), id: \.offset) { _, alert in
                    Label(processAlertText(alert), systemImage: "exclamationmark.triangle")
                        .font(.callout)
                        .foregroundStyle(.orange)
                }
            }

            if let zombieCount = snapshot.zombieCount, zombieCount > 0 {
                LabeledContent("僵尸进程", value: "\(zombieCount) 个")
                if let parents = snapshot.zombieParents, !parents.isEmpty {
                    ForEach(Array(parents.enumerated()), id: \.offset) { _, parent in
                        HStack(spacing: 6) {
                            Image(systemName: "person.crop.circle.badge.xmark")
                                .foregroundStyle(.secondary)
                            Text(zombieParentText(parent))
                                .font(.callout)
                                .foregroundStyle(.secondary)
                        }
                    }
                    if snapshot.zombieParentsComplete == false {
                        Text("父进程归属不完整，可能还有未列出的僵尸进程。")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }

            if let watch = snapshot.processWatch, watch.enabled == true {
                Text("持续高 CPU 告警：≥ \(MetricFormat.percent(watch.cpuThreshold))，持续 \(watch.window ?? "—")")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            if let notice = notice, !notice.isEmpty {
                Text(notice)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
            }
        } else {
            Label("还没有进程采样", systemImage: "hourglass")
                .foregroundStyle(.secondary)
            Text(notice ?? "Mole CLI 正在采集进程信息，稍后会自动显示。")
                .font(.callout)
                .foregroundStyle(.secondary)
        }
    }

    private func processAlertText(_ alert: ProcessAlertInfo) -> String {
        let name = alert.name ?? "未知进程"
        let pid = alert.pid.map { "（PID \(Int($0))）" } ?? ""
        let cpu = alert.cpu.map { " \(MetricFormat.percent($0))" } ?? ""
        let threshold = alert.threshold.map { " ≥ \(MetricFormat.percent($0))" } ?? ""
        let window = alert.window.map { "，持续 \($0)" } ?? ""
        return "\(name)\(pid)：\(cpu)\(threshold)\(window)"
    }

    private func zombieParentText(_ parent: ZombieParent) -> String {
        let name = parent.name ?? "未知父进程"
        let pid = parent.pid.map { "（PID \(Int($0))）" } ?? ""
        let count = parent.count.map { " × \(Int($0))" } ?? ""
        return "\(name)\(pid)\(count)"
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
