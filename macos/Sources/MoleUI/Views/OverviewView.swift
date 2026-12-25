import SwiftUI

struct OverviewView: View {
    @EnvironmentObject private var bridge: MoleBridge
    let goTo: (AppSection) -> Void

    var body: some View {
        Group {
            if let snapshot = bridge.snapshot {
                dashboard(snapshot)
            } else {
                waitingState
            }
        }
    }

    // MARK: - Waiting state

    private var waitingState: some View {
        VStack(spacing: 14) {
            switch bridge.streamState {
            case .failed(let message):
                Image(systemName: "antenna.radiowaves.left.and.right.slash")
                    .font(.system(size: 34, weight: .medium))
                    .foregroundStyle(MoleTheme.neutral)
                Text("无法读取系统状态")
                    .font(.system(size: 22, weight: .semibold))
                Text("\(message)\n请确认内置的 Mole CLI 已正确打包。")
                    .font(.callout)
                    .foregroundStyle(MoleTheme.muted)
                    .multilineTextAlignment(.center)
                Button("重新连接") { bridge.reconnectStatusStream() }
                    .moleAction(prominent: true)
            case .starting:
                ProgressView()
                Text("正在读取系统状态…")
                    .foregroundStyle(MoleTheme.muted)
            default:
                Image(systemName: "waveform.path.ecg")
                    .font(.system(size: 34, weight: .medium))
                    .foregroundStyle(MoleTheme.neutral)
                Text("没有系统状态数据")
                    .font(.system(size: 22, weight: .semibold))
                Text("启动状态流后，系统概览会显示在这里。")
                    .foregroundStyle(MoleTheme.muted)
                Button("启动状态流") { bridge.startStatusStream() }
                    .moleAction(prominent: true)
            }
        }
        .padding(40)
        .frame(maxWidth: 460)
        .moleCard(padding: 30, radius: 28)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - Dashboard

    private func dashboard(_ snapshot: StatusSnapshot) -> some View {
        ScrollView {
            MoleGlassContainer(spacing: 14) {
                VStack(alignment: .leading, spacing: 14) {
                    HStack(alignment: .top, spacing: 14) {
                    VStack(spacing: 14) {
                        deviceStrip(snapshot)
                        healthCard(snapshot)
                    }
                    .frame(minWidth: 340, idealWidth: 380, maxWidth: 410)
                    VStack(spacing: 14) {
                        HStack(spacing: 14) {
                            headline(
                                "CPU 使用率",
                                MetricFormat.percent(snapshot.cpu?.usage),
                                snapshot.cpu?.usage,
                                usageColor(snapshot.cpu?.usage)
                            )
                            headline(
                                "内存使用率",
                                MetricFormat.percent(snapshot.memory?.usedPercent),
                                snapshot.memory?.usedPercent,
                                pressureColor(snapshot.memory?.pressure)
                            )
                            headline(
                                "磁盘可用",
                                MetricFormat.bytes(snapshot.mainDisk?.freeBytes),
                                snapshot.mainDisk?.usedPercent.map { 100 - $0 },
                                diskUsageColor(snapshot.mainDisk)
                            )
                        }
                        diskCard(snapshot)
                    }
                    .frame(maxWidth: .infinity)
                }

                HStack(alignment: .top, spacing: 14) {
                    cpuCard(snapshot.cpu)
                    memoryCard(snapshot.memory)
                }
                networkCard(snapshot)

                if !(snapshot.gpu ?? []).isEmpty || hasThermalData(snapshot) {
                    HStack(alignment: .top, spacing: 14) {
                        if !(snapshot.gpu ?? []).isEmpty {
                            gpuCard(snapshot.gpu ?? [])
                        }
                        if hasThermalData(snapshot) {
                            thermalCard(snapshot.thermal)
                        }
                    }
                }

                processCard(snapshot)

                    HStack(alignment: .top, spacing: 14) {
                        systemCard(snapshot)
                        batteryCard(snapshot)
                    }
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 4)
            .padding(.bottom, 30)
        }
    }

    private func headline(_ title: String, _ value: String, _ percent: Double?, _ tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(title).font(.system(size: 14, weight: .medium))
            Text(value).font(.system(size: 36, weight: .light)).monospacedDigit()
                .lineLimit(1).minimumScaleFactor(0.52)
            HStack(spacing: 3) {
                ForEach(0..<20, id: \.self) { index in
                    RoundedRectangle(cornerRadius: 3)
                        .fill(Double(index * 5) < clampedPercent(percent) ? tint : MoleTheme.canvasDeep)
                }
            }
            .frame(height: 17)
            .accessibilityHidden(true)
        }
        .foregroundStyle(MoleTheme.ink)
        .moleCard(padding: 16)
    }

    private func deviceStrip(_ snapshot: StatusSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(snapshot.title).font(.system(size: 19, weight: .medium))
            HStack {
                if let os = snapshot.hardware?.osVersion, !os.isEmpty { Text(os) }
                if let uptime = snapshot.uptime, !uptime.isEmpty { Text("已运行 \(uptime)") }
            }
            .font(.caption).foregroundStyle(MoleTheme.muted)
            if let bytes = snapshot.mainDisk?.purgeable {
                Text("可清除空间").foregroundStyle(MoleTheme.muted)
                Text(MetricFormat.bytes(bytes)).font(.system(size: 42, weight: .light)).monospacedDigit()
            }
            MoleGlassContainer(spacing: 6) {
                HStack(spacing: 8) {
                    Button { goTo(.disk) } label: {
                        Label("磁盘分析", systemImage: "chart.bar.xaxis")
                    }
                    .moleAction(prominent: true)
                    Button { goTo(.apps) } label: {
                        Label("卸载应用", systemImage: "shippingbox")
                    }
                    .moleAction()
                }
            }
            if !bridge.streamState.isLive {
                Button("重新连接") { bridge.reconnectStatusStream() }.moleAction()
            }
        }
        .foregroundStyle(MoleTheme.ink)
        .moleCard(fill: .clear)
        .background(LinearGradient(colors: [MoleTheme.neutralSoft, MoleTheme.surface], startPoint: .topLeading, endPoint: .bottomTrailing), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    private func healthCard(_ snapshot: StatusSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            MoleSectionHeader(title: "健康状况", symbol: "heart.text.square.fill", trailing: snapshot.healthScoreMsg)

            if let score = snapshot.healthScore {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text("\(score)")
                        .font(.system(size: 76, weight: .light))
                        .foregroundStyle(MoleTheme.ink)
                        .tracking(-4)
                    Text("/ 100")
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(MoleTheme.muted)
                    Spacer()
                    Text(scoreWord(score))
                        .font(.callout.weight(.semibold))
                        .foregroundStyle(scoreColor(score))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(scoreColor(score).opacity(0.12), in: Capsule())
                }
                MoleProgressBar(value: Double(min(100, max(0, score))), tint: scoreColor(score), height: 10)
                Text("来自 `mo status --watch` 的实时健康评估")
                    .font(.caption)
                    .foregroundStyle(MoleTheme.muted)
            } else {
                Text("健康评分暂不可用")
                    .font(.headline)
                    .foregroundStyle(MoleTheme.muted)
            }

            HStack(spacing: 8) {
                MolePill(title: statusLabel, symbol: statusSymbol, tint: MoleTheme.neutralSoft)
                if let procs = snapshot.procs {
                    MolePill(title: "\(MetricFormat.compactCount(procs)) 个进程", tint: MoleTheme.neutralSoft)
                }
            }
        }
        .moleCard(padding: 22, radius: 26, fill: MoleTheme.surface)
    }

    private func cpuCard(_ status: CPUStatus?) -> some View {
        let usage = clampedPercent(status?.usage)
        return VStack(alignment: .leading, spacing: 10) {
            MoleSectionHeader(
                title: "处理器",
                symbol: "cpu",
                trailing: status?.logicalCpu.map { "\(Int($0)) 线程" }
            )
            HStack(alignment: .firstTextBaseline) {
                Text(MetricFormat.percent(status?.usage))
                    .font(.system(size: 34, weight: .light))
                    .foregroundStyle(MoleTheme.ink)
                    .tracking(-1.2)
                Spacer()
                if let p = status?.pCoreCount, let e = status?.eCoreCount, p > 0 || e > 0 {
                    Text("性能 \(Int(p)) · 能效 \(Int(e))")
                        .font(.caption)
                        .foregroundStyle(MoleTheme.muted)
                }
            }
            MoleProgressBar(value: usage, tint: usageColor(status?.usage), height: 8)
            if let cores = status?.perCore, !cores.isEmpty {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 28), spacing: 5)], alignment: .leading, spacing: 5) {
                    ForEach(Array(cores.enumerated()), id: \.offset) { _, value in
                        Text("\(Int(value))")
                            .font(.system(size: 9, weight: .medium).monospacedDigit())
                            .foregroundStyle(MoleTheme.muted)
                            .frame(maxWidth: .infinity, minHeight: 18)
                            .background(
                                usageColor(value).opacity(0.10 + min(0.32, value / 300)),
                                in: RoundedRectangle(cornerRadius: 5, style: .continuous)
                            )
                    }
                }
                Text(status?.perCoreEstimated == true ? "核心使用率（估算）" : "核心使用率")
                    .font(.caption2)
                    .foregroundStyle(MoleTheme.muted)
            }
            MoleMetricRow(label: "负载均值 1 / 5 / 15", value: loadAverages(status))
        }
        .moleCard()
    }

    private func memoryCard(_ status: MemoryStatus?) -> some View {
        let usedPercent = clampedPercent(status?.usedPercent)
        let tint = pressureColor(status?.pressure)
        return VStack(alignment: .leading, spacing: 10) {
            MoleSectionHeader(
                title: "内存",
                symbol: "memorychip",
                trailing: pressureLabel(status?.pressure),
                trailingColor: tint
            )
            HStack(alignment: .firstTextBaseline) {
                Text(MetricFormat.bytes(status?.used))
                    .font(.system(size: 30, weight: .light))
                    .foregroundStyle(MoleTheme.ink)
                    .tracking(-0.8)
                Spacer()
                Text("共 \(MetricFormat.bytes(status?.total))")
                    .font(.caption)
                    .foregroundStyle(MoleTheme.muted)
            }
            MoleProgressBar(value: usedPercent, tint: tint, height: 8)
            MoleMetricRow(label: "可用", value: MetricFormat.bytes(status?.available))
            if let cached = status?.cached, cached > 0 {
                MoleMetricRow(label: "可回收缓存", value: MetricFormat.bytes(cached))
            }
            MoleMetricRow(
                label: "交换空间",
                value: (status?.swapTotal ?? 0) > 0
                    ? "\(MetricFormat.bytes(status?.swapUsed)) / \(MetricFormat.bytes(status?.swapTotal))"
                    : MetricFormat.bytes(status?.swapUsed)
            )
        }
        .moleCard()
    }

    private func diskCard(_ snapshot: StatusSnapshot) -> some View {
        let disk = snapshot.mainDisk
        let percent = clampedPercent(disk?.usedPercent)
        let tint = diskUsageColor(disk)
        return VStack(alignment: .leading, spacing: 12) {
            MoleSectionHeader(title: "磁盘", symbol: "internaldrive.fill", trailing: disk?.mount ?? "—")
            HStack(alignment: .firstTextBaseline) {
                Text(MetricFormat.bytes(disk?.used))
                    .font(.system(size: 32, weight: .light))
                    .foregroundStyle(MoleTheme.ink)
                Spacer()
                Text("可用 \(MetricFormat.bytes(disk?.freeBytes)) / \(MetricFormat.bytes(disk?.total))")
                    .font(.caption)
                    .foregroundStyle(MoleTheme.muted)
            }
            MoleProgressBar(value: percent, tint: tint, height: 10)
            HStack(spacing: 8) {
                MolePill(title: MetricFormat.percent(disk?.usedPercent), symbol: "chart.pie", tint: tint.opacity(0.12))
                if let fs = disk?.fstype, !fs.isEmpty {
                    MolePill(title: fs.uppercased(), tint: MoleTheme.surfaceMuted)
                }
                if disk?.external == true {
                    MolePill(title: "外置", tint: MoleTheme.neutralSoft)
                }
                if let smart = disk?.smartStatus, !smart.isEmpty {
                    MolePill(title: smart, tint: MoleTheme.neutralSoft)
                }
            }
            if let io = snapshot.diskIo {
                HStack(spacing: 14) {
                    MoleMetricRow(label: "读取", value: MetricFormat.rate(io.readRate))
                    MoleMetricRow(label: "写入", value: MetricFormat.rate(io.writeRate))
                }
            }
            if let purgeable = disk?.purgeable, purgeable > 0 {
                MoleMetricRow(label: "可清除空间", value: MetricFormat.bytes(purgeable))
            }
            if let trash = snapshot.trashSize {
                MoleMetricRow(
                    label: "废纸篓",
                    value: (snapshot.trashApprox == true ? "约 " : "") + MetricFormat.bytes(trash)
                )
            }
            if let disks = snapshot.disks, disks.count > 1 {
                DisclosureGroup("其他磁盘（\(disks.count - 1)）") {
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(Array(disks.enumerated()), id: \.offset) { _, item in
                            MoleMetricRow(
                                label: item.mount ?? "未命名卷",
                                value: "\(MetricFormat.bytes(item.used)) / \(MetricFormat.bytes(item.total))"
                            )
                        }
                    }
                    .padding(.top, 6)
                }
                .font(.caption)
                .foregroundStyle(MoleTheme.muted)
            }
        }
        .moleCard()
    }

    private func networkCard(_ snapshot: StatusSnapshot) -> some View {
        let rx = networkRate(snapshot, incoming: true)
        let tx = networkRate(snapshot, incoming: false)
        return VStack(alignment: .leading, spacing: 12) {
            MoleSectionHeader(
                title: "网络",
                symbol: "network",
                trailing: "\(snapshot.network?.count ?? 0) 个接口"
            )
            HStack(spacing: 14) {
                networkTile(title: "下载", value: MetricFormat.rate(rx), symbol: "arrow.down.left", tint: MoleTheme.neutralSoft)
                networkTile(title: "上传", value: MetricFormat.rate(tx), symbol: "arrow.up.right", tint: MoleTheme.neutralSoft)
            }
            if let proxy = snapshot.proxy, proxy.enabled == true {
                MolePill(title: "代理 \(proxy.type ?? "已启用")", symbol: "lock.shield", tint: MoleTheme.neutralSoft)
            }
            if let interfaces = snapshot.network, !interfaces.isEmpty {
                DisclosureGroup("各接口实时速率") {
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(Array(interfaces.enumerated()), id: \.offset) { _, item in
                            HStack(alignment: .firstTextBaseline) {
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(item.name ?? "未知接口")
                                        .font(.callout.weight(.medium))
                                    if let ip = item.ip, !ip.isEmpty {
                                        Text(ip)
                                            .font(.caption2)
                                            .foregroundStyle(MoleTheme.muted)
                                            .textSelection(.enabled)
                                    }
                                }
                                Spacer()
                                Text("↓ \(MetricFormat.rate(item.rxRateMbs))  ↑ \(MetricFormat.rate(item.txRateMbs))")
                                    .font(.caption)
                                    .foregroundStyle(MoleTheme.muted)
                                    .monospacedDigit()
                            }
                        }
                    }
                    .padding(.top, 6)
                }
                .font(.caption)
                .foregroundStyle(MoleTheme.muted)
            }
        }
        .moleCard()
    }

    private func networkTile(title: String, value: String, symbol: String, tint: Color) -> some View {
        HStack(spacing: 10) {
            Image(systemName: symbol)
                .font(.callout.weight(.semibold))
                .foregroundStyle(MoleTheme.ink.opacity(0.72))
                .frame(width: 30, height: 30)
                .background(tint, in: Circle())
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(.caption)
                    .foregroundStyle(MoleTheme.muted)
                Text(value)
                    .font(.callout.weight(.semibold))
                    .foregroundStyle(MoleTheme.ink)
                    .monospacedDigit()
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func gpuCard(_ gpus: [GPUInfo]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            MoleSectionHeader(title: "图形处理器", symbol: "rectangle.inset.filled.and.person.filled")
            ForEach(Array(gpus.enumerated()), id: \.offset) { _, gpu in
                VStack(alignment: .leading, spacing: 8) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(gpu.name?.isEmpty == false ? gpu.name! : "图形处理器")
                            .font(.callout.weight(.semibold))
                        Spacer()
                        if let cores = gpu.coreCount, cores > 0 {
                            Text("\(Int(cores)) 核")
                                .font(.caption)
                                .foregroundStyle(MoleTheme.muted)
                        }
                    }
                    if let usage = gpu.usage, usage >= 0 {
                        HStack(alignment: .firstTextBaseline, spacing: 10) {
                            MoleProgressBar(value: clampedPercent(usage), tint: usageColor(usage), height: 8)
                            Text(MetricFormat.percent(usage))
                                .font(.callout.weight(.medium))
                                .monospacedDigit()
                                .frame(minWidth: 46, alignment: .trailing)
                        }
                    } else {
                        Text("使用率不可用")
                            .font(.caption)
                            .foregroundStyle(MoleTheme.muted)
                    }
                    if let used = gpu.memoryUsed, let total = gpu.memoryTotal, total > 0 {
                        MoleMetricRow(label: "显存", value: "\(MetricFormat.bytes(used)) / \(MetricFormat.bytes(total))")
                    }
                }
            }
        }
        .moleCard()
        .frame(maxWidth: .infinity)
    }

    private func thermalCard(_ thermal: ThermalInfo?) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            MoleSectionHeader(title: "温度与供电", symbol: "thermometer.medium")
            if let value = thermal?.cpuTemp, value > 0 {
                MoleMetricRow(label: "CPU 温度", value: "\(MetricFormat.number(value, digits: 1)) °C", valueColor: temperatureColor(value))
            }
            if let value = thermal?.gpuTemp, value > 0 {
                MoleMetricRow(label: "GPU 温度", value: "\(MetricFormat.number(value, digits: 1)) °C", valueColor: temperatureColor(value))
            }
            if let value = thermal?.batteryTemp, value > 0 {
                MoleMetricRow(label: "电池温度", value: "\(MetricFormat.number(value, digits: 1)) °C", valueColor: temperatureColor(value))
            }
            if let fanCount = thermal?.fanCount, fanCount > 0 {
                MoleMetricRow(label: "风扇", value: "\(Int(fanCount)) 个 · \(Int(thermal?.fanSpeed ?? 0)) RPM")
            }
            if let value = thermal?.systemPower, value > 0 {
                MoleMetricRow(label: "系统功耗", value: "\(MetricFormat.number(value, digits: 1)) W")
            }
            if let value = thermal?.adapterPower, value > 0 {
                MoleMetricRow(label: "电源适配器", value: "\(MetricFormat.number(value, digits: 1)) W")
            }
            if let value = thermal?.batteryPower, value != 0 {
                MoleMetricRow(
                    label: "电池功率",
                    value: "\(value > 0 ? "放电" : "充电") \(MetricFormat.number(abs(value), digits: 1)) W"
                )
            }
        }
        .moleCard()
        .frame(maxWidth: .infinity)
    }

    private func processCard(_ snapshot: StatusSnapshot) -> some View {
        let processes = Array((snapshot.topProcesses ?? []).prefix(8))
        return VStack(alignment: .leading, spacing: 10) {
            MoleSectionHeader(
                title: "占用最高的进程",
                symbol: "list.number",
                trailing: snapshot.processWatch?.enabled == true
                    ? "高 CPU 告警已启用"
                    : nil
            )

            if processes.isEmpty {
                Label("还没有进程采样", systemImage: "hourglass")
                    .foregroundStyle(MoleTheme.muted)
            } else {
                HStack {
                    Text("进程").frame(maxWidth: .infinity, alignment: .leading)
                    Text("CPU").frame(width: 70, alignment: .trailing)
                    Text("内存").frame(width: 70, alignment: .trailing)
                }
                .font(.caption2.weight(.medium))
                .foregroundStyle(MoleTheme.muted)
                .padding(.horizontal, 8)

                ForEach(Array(processes.enumerated()), id: \.offset) { index, process in
                    HStack(spacing: 10) {
                        Text("\(index + 1)")
                            .font(.caption2.weight(.semibold).monospacedDigit())
                            .foregroundStyle(MoleTheme.muted)
                            .frame(width: 22, height: 22)
                            .background(MoleTheme.surfaceMuted, in: Circle())
                        VStack(alignment: .leading, spacing: 1) {
                            Text(process.name ?? "未知进程")
                                .font(.callout.weight(.medium))
                                .lineLimit(1)
                            Text("PID \(process.pid.map { String(Int($0)) } ?? "—")")
                                .font(.caption2)
                                .foregroundStyle(MoleTheme.muted)
                                .monospacedDigit()
                        }
                        Spacer()
                        Text(MetricFormat.percent(process.cpu))
                            .font(.callout.weight(.medium))
                            .monospacedDigit()
                            .frame(width: 70, alignment: .trailing)
                        Text(MetricFormat.percent(process.memory))
                            .font(.callout)
                            .foregroundStyle(MoleTheme.muted)
                            .monospacedDigit()
                            .frame(width: 70, alignment: .trailing)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 7)
                    if index < processes.count - 1 {
                        Divider().opacity(0.6)
                    }
                }
            }

            if snapshot.processStale == true {
                Label("进程采样暂时不可用，当前显示的是最近一次成功采样。", systemImage: "clock.badge.exclamationmark")
                    .font(.caption)
                    .foregroundStyle(MoleTheme.warning)
            }
            if let alerts = snapshot.processAlerts, !alerts.isEmpty {
                ForEach(Array(alerts.enumerated()), id: \.offset) { _, alert in
                    Label(processAlertText(alert), systemImage: "exclamationmark.triangle")
                        .font(.caption)
                        .foregroundStyle(MoleTheme.warning)
                }
            }
            if let zombies = snapshot.zombieCount, zombies > 0 {
                MoleMetricRow(label: "僵尸进程", value: "\(zombies) 个")
                if let parents = snapshot.zombieParents, !parents.isEmpty {
                    ForEach(Array(parents.enumerated()), id: \.offset) { _, parent in
                        Text(zombieParentText(parent))
                            .font(.caption)
                            .foregroundStyle(MoleTheme.muted)
                    }
                }
                if snapshot.zombieParentsComplete == false {
                    Text("父进程归属不完整，可能还有未列出的僵尸进程。")
                        .font(.caption2)
                        .foregroundStyle(MoleTheme.muted)
                }
            }
            if let watch = snapshot.processWatch, watch.enabled == true {
                Text("持续高 CPU 告警：≥ \(MetricFormat.percent(watch.cpuThreshold))，持续 \(watch.window ?? "—")")
                    .font(.caption2)
                    .foregroundStyle(MoleTheme.muted)
            }
            if let notice = bridge.statusNotice, !notice.isEmpty {
                Text(notice)
                    .font(.caption2)
                    .foregroundStyle(MoleTheme.muted)
                    .textSelection(.enabled)
            }
        }
        .moleCard()
    }

    private func systemCard(_ snapshot: StatusSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            MoleSectionHeader(title: "此 Mac", symbol: "desktopcomputer")
            MoleMetricRow(label: "机型", value: snapshot.hardware?.model ?? "—")
            MoleMetricRow(label: "芯片", value: snapshot.hardware?.cpuModel ?? "—")
            if let totalRAM = snapshot.hardware?.totalRam, !totalRAM.isEmpty {
                MoleMetricRow(label: "内存容量", value: totalRAM)
            }
            if let diskSize = snapshot.hardware?.diskSize, !diskSize.isEmpty {
                MoleMetricRow(label: "存储容量", value: diskSize)
            }
            if let refresh = snapshot.hardware?.refreshRate, !refresh.isEmpty {
                MoleMetricRow(label: "刷新率", value: refresh)
            }
            if let uptime = snapshot.uptime, !uptime.isEmpty {
                MoleMetricRow(label: "运行时间", value: uptime)
            }
            if let collected = snapshot.collectedAt, !collected.isEmpty {
                MoleMetricRow(label: "采样时间", value: shortTimestamp(collected))
            }
        }
        .moleCard()
        .frame(maxWidth: .infinity)
    }

    private func batteryCard(_ snapshot: StatusSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            MoleSectionHeader(title: "电池", symbol: "battery.75percent")
            if let batteries = snapshot.batteries, let battery = batteries.first {
                if let percent = battery.percent {
                    HStack(alignment: .firstTextBaseline) {
                        Text(MetricFormat.percent(percent))
                            .font(.system(size: 32, weight: .light))
                            .foregroundStyle(MoleTheme.ink)
                        Spacer()
                        Text(batteryStatusLabel(battery.status))
                            .font(.caption.weight(.medium))
                            .foregroundStyle(MoleTheme.muted)
                    }
                    MoleProgressBar(value: clampedPercent(percent), tint: batteryLevelColor(percent), height: 8)
                }
                if let health = battery.health, !health.isEmpty {
                    MoleMetricRow(label: "健康度", value: health)
                }
                if let cycles = battery.cycleCount {
                    MoleMetricRow(label: "循环次数", value: "\(Int(cycles)) 次")
                }
                if let capacity = battery.capacity, capacity > 0 {
                    MoleMetricRow(label: "最大容量", value: "\(Int(capacity))%")
                }
                if let timeLeft = battery.timeLeft, !timeLeft.isEmpty {
                    MoleMetricRow(label: "预计可用", value: timeLeft)
                }
                if batteries.count > 1 {
                    Text("另有 \(batteries.count - 1) 块电池")
                        .font(.caption2)
                        .foregroundStyle(MoleTheme.muted)
                }
            } else {
                Text("未检测到电池")
                    .font(.callout)
                    .foregroundStyle(MoleTheme.muted)
            }
        }
        .moleCard()
        .frame(maxWidth: .infinity)
    }

    // MARK: - Helpers

    private func networkRate(_ snapshot: StatusSnapshot, incoming: Bool) -> Double? {
        let history = incoming ? snapshot.networkHistory?.rxHistory : snapshot.networkHistory?.txHistory
        if let last = history?.last { return last }
        let values = (snapshot.network ?? []).compactMap {
            incoming ? $0.rxRateMbs : $0.txRateMbs
        }
        return values.max()
    }

    private func hasThermalData(_ snapshot: StatusSnapshot) -> Bool {
        guard let thermal = snapshot.thermal else { return false }
        return (thermal.cpuTemp ?? 0) > 0
            || (thermal.gpuTemp ?? 0) > 0
            || (thermal.batteryTemp ?? 0) > 0
            || (thermal.fanSpeed ?? 0) > 0
            || (thermal.systemPower ?? 0) > 0
            || (thermal.adapterPower ?? 0) > 0
            || abs(thermal.batteryPower ?? 0) > 0
    }

    private func scoreWord(_ score: Int) -> String {
        switch score {
        case 85...: return "状况出色"
        case 70..<85: return "总体尚可"
        case 50..<70: return "值得关注"
        default: return "需要维护"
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

    private func shortTimestamp(_ value: String) -> String {
        guard value.count >= 19 else { return value }
        return String(value.prefix(19))
            .replacingOccurrences(of: "T", with: " ")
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

    private var statusLabel: String {
        switch bridge.streamState {
        case .live: return "实时更新中"
        case .starting: return "正在连接"
        case .failed: return "连接失败"
        case .stopped: return "未连接"
        }
    }

    private var statusSymbol: String {
        switch bridge.streamState {
        case .live: return "dot.radiowaves.left.and.right"
        case .starting: return "arrow.triangle.2.circlepath"
        case .failed: return "exclamationmark.triangle"
        case .stopped: return "pause.circle"
        }
    }
}
