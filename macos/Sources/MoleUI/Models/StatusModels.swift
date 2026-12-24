import Foundation

// The models in this file intentionally cover only the fields MoleUI renders.
// Unknown fields are ignored by Codable, which keeps the UI tolerant of new
// columns added by upstream CLI releases.

struct StatusSnapshot: Decodable {
    let collectedAt: String?
    let host: String?
    let platform: String?
    let uptime: String?
    let uptimeSeconds: Double?
    let procs: Double?
    let hardware: HardwareInfo?
    let healthScore: Int?
    let healthScoreMsg: String?
    let cpu: CPUStatus?
    let gpu: [GPUInfo]?
    let memory: MemoryStatus?
    let disks: [DiskInfo]?
    let trashSize: Double?
    let trashApprox: Bool?
    let diskIo: DiskIOInfo?
    let network: [NetworkInterfaceInfo]?
    let networkHistory: NetworkHistory?
    let proxy: ProxyInfo?
    let batteries: [BatteryInfo]?
    let thermal: ThermalInfo?
    let topProcesses: [ProcessSample]?
    let processCollectedAt: String?
    let processStale: Bool?
    let zombieCount: Int?
    let zombieParents: [ZombieParent]?
    let zombieParentsComplete: Bool?
    let processWatch: ProcessWatchInfo?
    let processAlerts: [ProcessAlertInfo]?

    var mainDisk: DiskInfo? {
        disks?.first(where: { $0.mount == "/" }) ?? disks?.first
    }

    var title: String {
        let model = hardware?.model?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let chip = hardware?.cpuModel?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let parts = [model, chip].filter { !$0.isEmpty }
        return parts.isEmpty ? "此 Mac" : parts.joined(separator: " · ")
    }
}

struct HardwareInfo: Decodable {
    let model: String?
    let cpuModel: String?
    let totalRam: String?
    let diskSize: String?
    let osVersion: String?
    let refreshRate: String?
}

struct CPUStatus: Decodable {
    let usage: Double?
    let perCore: [Double]?
    let load1: Double?
    let load5: Double?
    let load15: Double?
    let coreCount: Double?
    let logicalCpu: Double?
    let pCoreCount: Double?
    let eCoreCount: Double?
    let perCoreEstimated: Bool?
}

struct GPUInfo: Decodable {
    let name: String?
    let usage: Double?
    let coreCount: Double?
    let memoryUsed: Double?
    let memoryTotal: Double?
    let note: String?
}

struct MemoryStatus: Decodable {
    let used: Double?
    let total: Double?
    let available: Double?
    let usedPercent: Double?
    let swapUsed: Double?
    let swapTotal: Double?
    let cached: Double?
    let pressure: String?
}

struct DiskInfo: Decodable {
    let mount: String?
    let device: String?
    let used: Double?
    let total: Double?
    let usedPercent: Double?
    let fstype: String?
    let external: Bool?
    let smartStatus: String?
    let purgeable: Double?

    var freeBytes: Double {
        max(0, (total ?? 0) - (used ?? 0))
    }
}

struct DiskIOInfo: Decodable {
    let readRate: Double?
    let writeRate: Double?
}

struct NetworkInterfaceInfo: Decodable {
    let name: String?
    let rxRateMbs: Double?
    let txRateMbs: Double?
    let ip: String?
}

struct NetworkHistory: Decodable {
    let rxHistory: [Double]?
    let txHistory: [Double]?
}

struct ProxyInfo: Decodable {
    let enabled: Bool?
    let type: String?
    let host: String?
}

struct BatteryInfo: Decodable {
    let percent: Double?
    let status: String?
    let timeLeft: String?
    let health: String?
    let cycleCount: Double?
    let capacity: Double?
}

struct ThermalInfo: Decodable {
    let cpuTemp: Double?
    let gpuTemp: Double?
    let batteryTemp: Double?
    let fanSpeed: Double?
    let fanCount: Double?
    let systemPower: Double?
    let adapterPower: Double?
    let batteryPower: Double?
}

struct ProcessSample: Decodable {
    let pid: Double?
    let ppid: Double?
    let name: String?
    let command: String?
    let cpu: Double?
    let memory: Double?
    let memoryBytes: Double?
}

struct ZombieParent: Decodable {
    let pid: Double?
    let name: String?
    let count: Double?
}

struct ProcessWatchInfo: Decodable {
    let enabled: Bool?
    let cpuThreshold: Double?
    let window: String?
}

struct ProcessAlertInfo: Decodable {
    let pid: Double?
    let name: String?
    let command: String?
    let cpu: Double?
    let threshold: Double?
    let window: String?
    let triggeredAt: String?
    let status: String?
}
