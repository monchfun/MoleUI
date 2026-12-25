import SwiftUI

enum MetricFormat {
    static func bytes(_ value: Double?) -> String {
        guard let value, value.isFinite else { return "—" }
        let units = ["B", "KB", "MB", "GB", "TB", "PB"]
        var amount = max(0, value)
        var unit = 0
        while amount >= 1024, unit < units.count - 1 {
            amount /= 1024
            unit += 1
        }
        if unit == 0 {
            return String(format: "%.0f %@", amount, units[unit])
        }
        if amount >= 100 {
            return String(format: "%.0f %@", amount, units[unit])
        }
        if amount >= 10 {
            return String(format: "%.1f %@", amount, units[unit])
        }
        return String(format: "%.2f %@", amount, units[unit])
    }

    static func rate(_ value: Double?) -> String {
        guard let value, value.isFinite else { return "—" }
        if abs(value) < 0.005 { return "0 MB/s" }
        return String(format: "%.2f MB/s", value)
    }

    static func percent(_ value: Double?) -> String {
        guard let value, value.isFinite else { return "—" }
        return String(format: "%.0f%%", value)
    }

    static func number(_ value: Double?, digits: Int = 0) -> String {
        guard let value, value.isFinite else { return "—" }
        return String(format: "%.\(digits)f", value)
    }

    static func compactCount(_ value: Double?) -> String {
        guard let value, value.isFinite else { return "—" }
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.maximumFractionDigits = 0
        return formatter.string(from: NSNumber(value: value)) ?? String(format: "%.0f", value)
    }
}

enum ByteSizeParser {
    /// Parses the compact display sizes emitted by `mo uninstall --list`,
    /// such as `909.0MB` or `2.43GB`. Non-numeric labels remain unsized.
    static func bytes(_ text: String?) -> Double? {
        guard let raw = text?.trimmingCharacters(in: .whitespacesAndNewlines),
              !raw.isEmpty else { return nil }
        let numberText = raw.prefix { $0.isNumber || $0 == "." }
        guard let amount = Double(numberText), amount.isFinite else { return nil }
        let unit = raw.dropFirst(numberText.count)
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .uppercased()
        let exponent: Int
        switch unit {
        case "", "B": exponent = 0
        case "KB", "KIB": exponent = 1
        case "MB", "MIB": exponent = 2
        case "GB", "GIB": exponent = 3
        case "TB", "TIB": exponent = 4
        case "PB", "PIB": exponent = 5
        case "EB", "EIB": exponent = 6
        default: return nil
        }
        return amount * pow(1024, Double(exponent))
    }
}

func usageColor(_ percent: Double?) -> Color {
    guard let percent, (0...100).contains(percent) else { return MoleTheme.neutral }
    switch percent {
    case 85...: return MoleTheme.danger
    case 60...: return MoleTheme.warning
    default: return MoleTheme.positive
    }
}

func diskUsageColor(_ disk: DiskInfo?) -> Color {
    guard let disk, let percent = disk.usedPercent, (0...100).contains(percent) else {
        return MoleTheme.neutral
    }
    // Match the low-space condition used by the bundled status collector.
    if percent >= 90, let total = disk.total, let used = disk.used,
       total > 0, used >= 0, total - used < 30_000_000_000 {
        return MoleTheme.danger
    }
    return percent >= 80 ? MoleTheme.warning : MoleTheme.positive
}

func batteryLevelColor(_ percent: Double?) -> Color {
    guard let percent, percent.isFinite else { return MoleTheme.neutral }
    switch percent {
    case ..<20: return MoleTheme.danger
    case ..<50: return MoleTheme.warning
    default: return MoleTheme.positive
    }
}

func temperatureColor(_ celsius: Double?) -> Color {
    guard let celsius, celsius.isFinite, celsius > 0 else { return MoleTheme.neutral }
    switch celsius {
    case 85...: return MoleTheme.danger
    case 65...: return MoleTheme.warning
    default: return MoleTheme.positive
    }
}

func scoreColor(_ score: Int) -> Color {
    switch score {
    case 70...: return MoleTheme.positive
    case 50..<70: return MoleTheme.warning
    default: return MoleTheme.danger
    }
}

func pressureLabel(_ raw: String?) -> String {
    switch raw?.lowercased() {
    case "warn", "warning": return "偏高"
    case "critical": return "紧张"
    case "ok", "normal": return "正常"
    default: return "—"
    }
}

func pressureColor(_ raw: String?) -> Color {
    switch raw?.lowercased() {
    case "ok", "normal": return MoleTheme.positive
    case "warn", "warning": return MoleTheme.warning
    case "critical": return MoleTheme.danger
    default: return MoleTheme.neutral
    }
}

func batteryStatusLabel(_ raw: String?) -> String {
    switch raw?.lowercased() {
    case "charging": return "正在充电"
    case "discharging": return "使用电池"
    case "charged", "full": return "已充满"
    case "acpower": return "连接电源"
    default: return raw ?? "—"
    }
}

func commandBaseName(_ command: String?) -> String? {
    guard let normalized = command?.lowercased(), !normalized.isEmpty else { return nil }
    let suffix = "-dry-run"
    return normalized.hasSuffix(suffix) ? String(normalized.dropLast(suffix.count)) : normalized
}

func commandDisplayName(_ command: String?) -> String {
    let isDryRun = command?.lowercased().hasSuffix("-dry-run") == true
    let title: String
    switch commandBaseName(command) {
    case "clean": title = "清理"
    case "uninstall": title = "卸载"
    case "optimize": title = "优化"
    case "purge": title = "项目清理"
    case "installer": title = "安装包"
    case "slim": title = "应用瘦身"
    case "remove": title = "移除 Mole"
    case "update": title = "更新 Mole"
    default: return command ?? "未知操作"
    }
    return isDryRun ? "\(title)预览" : title
}

enum ANSIText {
    private static let patterns: [NSRegularExpression] = {
        let raw = [
            "\u{001B}\\[[0-?]*[ -/]*[@-~]",
            "\u{001B}\\][^\u{0007}\u{001B}]*(?:\u{0007}|\u{001B}\\\\)",
            "\u{001B}[@-Z\\\\-_]"
        ]
        return raw.compactMap { try? NSRegularExpression(pattern: $0) }
    }()

    static func clean(_ text: String) -> String {
        var value = text.replacingOccurrences(of: "\r\n", with: "\n")
        for pattern in patterns {
            let range = NSRange(value.startIndex..<value.endIndex, in: value)
            value = pattern.stringByReplacingMatches(in: value, range: range, withTemplate: "")
        }

        // Commands without a TTY still occasionally use carriage returns for
        // progress updates. Keep only the final state of each line.
        value = value
            .split(separator: "\n", omittingEmptySubsequences: false)
            .map { part -> String in
                let line = String(part)
                guard let cursor = line.lastIndex(of: "\r") else { return line }
                return String(line[line.index(after: cursor)...])
            }
            .joined(separator: "\n")

        let scalars = value.unicodeScalars.filter { scalar in
            scalar == "\n" || scalar == "\t" || (scalar.value >= 32 && scalar.value != 127)
        }
        return String(String.UnicodeScalarView(scalars))
    }
}
