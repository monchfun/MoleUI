import AppKit
import Combine
import Foundation

enum MoleBridgeError: LocalizedError {
    case cliMissing
    case commandFailed(String)
    case invalidPayload(String)
    case terminalOpenFailed

    var errorDescription: String? {
        switch self {
        case .cliMissing:
            return "未找到内置的 Mole CLI。请运行 macos/scripts/build-app.sh 重新打包。"
        case .commandFailed(let message):
            return message.isEmpty ? "Mole CLI 执行失败。" : message
        case .invalidPayload(let message):
            return "无法解析 Mole CLI 的 JSON 输出：\(message)"
        case .terminalOpenFailed:
            return "无法打开终端。请确认系统默认使用“终端”打开 .command 文件。"
        }
    }
}

@MainActor
final class MoleBridge: ObservableObject {
    enum StreamState: Equatable {
        case stopped
        case starting
        case live
        case failed(String)

        var isLive: Bool {
            if case .live = self { return true }
            return false
        }
    }

    @Published private(set) var snapshot: StatusSnapshot?
    @Published private(set) var streamState: StreamState = .stopped
    @Published private(set) var statusNotice: String?
    @Published private(set) var lastSnapshotDate: Date?
    @Published private(set) var cliVersion: String = "正在读取版本…"

    let cliRoot: URL
    var moleExecutableURL: URL { cliRoot.appendingPathComponent("mole") }

    private var statusProcess: Process?
    private var statusBuffer = Data()
    private var stopping = false

    init(cliRoot: URL? = nil) {
        self.cliRoot = cliRoot ?? Self.locateCLI()
        Task { [weak self] in
            await self?.loadVersion()
        }
    }

    var isCLIAvailable: Bool {
        FileManager.default.isExecutableFile(atPath: moleExecutableURL.path)
    }

    private static func locateCLI() -> URL {
        let fm = FileManager.default
        let environment = ProcessInfo.processInfo.environment

        if let override = environment["MOLEUI_CLI_ROOT"], !override.isEmpty {
            return URL(fileURLWithPath: override, isDirectory: true).standardizedFileURL
        }

        if let resource = Bundle.main.resourceURL {
            let bundled = resource.appendingPathComponent("MoleCLI", isDirectory: true)
            if fm.isExecutableFile(atPath: bundled.appendingPathComponent("mole").path) {
                return bundled
            }
        }

        // Developer convenience for `swift run`: the package lives at
        // <repo>/macos, while the CLI lives at <repo>/mole.
        let cwd = URL(fileURLWithPath: fm.currentDirectoryPath, isDirectory: true)
        for candidate in [cwd, cwd.deletingLastPathComponent()] {
            if fm.isExecutableFile(atPath: candidate.appendingPathComponent("mole").path),
               fm.fileExists(atPath: candidate.appendingPathComponent("lib/core/common.sh").path) {
                return candidate.standardizedFileURL
            }
        }

        return (Bundle.main.resourceURL ?? cwd).appendingPathComponent("MoleCLI", isDirectory: true)
    }

    private func loadVersion() async {
        guard isCLIAvailable else {
            cliVersion = "未找到内置 CLI"
            return
        }
        do {
            let result = try await ProcessRunner.run(
                executable: moleExecutableURL,
                arguments: ["--version"],
                workingDirectory: cliRoot
            )
            if let range = result.stdout.range(of: #"Mole version [0-9][0-9A-Za-z.\-]*"#,
                                               options: .regularExpression) {
                let line = String(result.stdout[range])
                cliVersion = line.replacingOccurrences(of: "Mole version ", with: "Mole CLI ")
            } else {
                cliVersion = result.exitCode == 0 ? "Mole CLI" : "无法读取 CLI 版本"
            }
        } catch {
            cliVersion = "无法读取 CLI 版本"
        }
    }

    // MARK: - Live status stream

    func startStatusStream() {
        guard isCLIAvailable else {
            streamState = .failed("未找到内置 Mole CLI")
            return
        }
        guard statusProcess == nil else { return }

        stopping = false
        statusBuffer.removeAll(keepingCapacity: true)
        statusNotice = nil
        streamState = .starting

        let process = Process()
        process.executableURL = moleExecutableURL
        process.arguments = ["status", "--watch", "--interval", "2s"]
        process.environment = ProcessRunner.environment()
        process.currentDirectoryURL = cliRoot
        process.standardInput = FileHandle.nullDevice

        let stdoutPipe = Pipe()
        let stderrPipe = Pipe()
        process.standardOutput = stdoutPipe
        process.standardError = stderrPipe

        stdoutPipe.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            if data.isEmpty {
                handle.readabilityHandler = nil
            } else {
                Task { @MainActor [weak self] in
                    self?.consumeStatusOutput(data)
                }
            }
        }
        stderrPipe.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            if data.isEmpty {
                handle.readabilityHandler = nil
            } else {
                let line = String(decoding: data, as: UTF8.self)
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                Task { @MainActor [weak self] in
                    if !line.isEmpty { self?.statusNotice = line }
                }
            }
        }
        process.terminationHandler = { [weak self] finished in
            stdoutPipe.fileHandleForReading.readabilityHandler = nil
            stderrPipe.fileHandleForReading.readabilityHandler = nil
            Task { @MainActor [weak self] in
                self?.handleStatusTermination(finished)
            }
        }

        statusProcess = process
        do {
            try process.run()
            if streamState == .starting { streamState = .live }
        } catch {
            statusProcess = nil
            streamState = .failed(error.localizedDescription)
        }
    }

    func stopStatusStream() {
        guard let process = statusProcess else {
            streamState = .stopped
            return
        }
        stopping = true
        if process.isRunning {
            process.terminate()
        }
    }

    func reconnectStatusStream() {
        let old = statusProcess
        statusProcess = nil
        stopping = false
        old?.terminate()
        statusBuffer.removeAll(keepingCapacity: true)
        streamState = .starting
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
            self?.startStatusStream()
        }
    }

    private func consumeStatusOutput(_ data: Data) {
        statusBuffer.append(data)
        while let newline = statusBuffer.firstIndex(of: 0x0A) {
            let lineData = statusBuffer.subdata(in: statusBuffer.startIndex..<newline)
            statusBuffer.removeSubrange(statusBuffer.startIndex...newline)
            guard !lineData.isEmpty else { continue }
            do {
                let decoded = try JSONDecoder.mole.decode(StatusSnapshot.self, from: lineData)
                snapshot = decoded
                lastSnapshotDate = Date()
                if streamState != .live { streamState = .live }
            } catch {
                statusNotice = "状态数据解析失败：\(error.localizedDescription)"
            }
        }
    }

    private func handleStatusTermination(_ finished: Process) {
        guard statusProcess === finished else { return }
        statusProcess = nil
        statusBuffer.removeAll(keepingCapacity: true)
        if stopping {
            stopping = false
            streamState = .stopped
        } else {
            streamState = .failed("状态流已退出（代码 \(finished.terminationStatus)）")
        }
    }

    // MARK: - One-shot JSON commands

    func runJSON<T: Decodable>(_ type: T.Type, arguments: [String]) async throws -> T {
        guard isCLIAvailable else { throw MoleBridgeError.cliMissing }
        let result = try await ProcessRunner.run(
            executable: moleExecutableURL,
            arguments: arguments,
            workingDirectory: cliRoot
        )
        guard result.exitCode == 0 else {
            throw MoleBridgeError.commandFailed(Self.diagnostic(from: result))
        }
        do {
            return try JSONDecoder.mole.decode(T.self, from: Data(result.stdout.utf8))
        } catch {
            throw MoleBridgeError.invalidPayload(error.localizedDescription)
        }
    }

    static func diagnostic(from result: CLIResult) -> String {
        let stderr = result.stderr.trimmingCharacters(in: .whitespacesAndNewlines)
        let stdout = result.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
        let message = !stderr.isEmpty ? stderr : (stdout.isEmpty ? "退出代码 \(result.exitCode)" : stdout)
        return message.count > 700 ? String(message.prefix(700)) + "…" : message
    }

    // MARK: - Interactive commands in Terminal

    /// Write operations stay in Terminal so Mole's own TTY prompts, dry-run
    /// semantics and sudo handling remain authoritative.
    func makeTerminalCommand(arguments: [String]) throws -> URL {
        guard isCLIAvailable else { throw MoleBridgeError.cliMissing }

        let directory = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("MoleUI/Terminal", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)

        let label = ["mo"] + arguments
        let command = ([shellQuoted(moleExecutableURL.path)] + arguments.map(shellQuoted))
            .joined(separator: " ")
        let pathValue = ProcessRunner.environment()["PATH"] ?? "/usr/bin:/bin:/usr/sbin:/sbin"
        let script = """
        #!/bin/bash
        export PATH=\(shellQuoted(pathValue))
        printf '\\033[1;36mMoleUI\\033[0m  →  Mole CLI\\n'
        printf '\\033[2m%s\\033[0m\\n\\n' \(shellQuoted(label.joined(separator: " ")))
        \(command)
        status=$?
        printf '\\nMole CLI 已退出（状态码 %d）。按回车关闭窗口。\\n' "$status"
        read -r _
        exit "$status"
        """

        let baseName = (arguments.first ?? "command")
            .replacingOccurrences(of: "[^A-Za-z0-9_-]", with: "-", options: .regularExpression)
        // Each launch gets its own script so reopening a command cannot
        // overwrite a script that another Terminal window is still reading.
        let suffix = UUID().uuidString.prefix(8)
        let file = directory.appendingPathComponent("MoleUI-\(baseName)-\(suffix).command")
        try script.write(to: file, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: file.path)
        return file
    }

    func openInTerminal(arguments: [String]) throws {
        let file = try makeTerminalCommand(arguments: arguments)
        guard NSWorkspace.shared.open(file) else {
            throw MoleBridgeError.terminalOpenFailed
        }
    }

    private func shellQuoted(_ value: String) -> String {
        "'" + value.replacingOccurrences(of: "'", with: "'\"'\"'") + "'"
    }
}
