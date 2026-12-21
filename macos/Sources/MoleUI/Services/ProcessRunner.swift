import Foundation

struct CLIResult: Sendable {
    let stdout: String
    let stderr: String
    let exitCode: Int32

    var combined: String {
        if stdout.isEmpty { return stderr }
        if stderr.isEmpty { return stdout }
        return stdout + (stdout.hasSuffix("\n") ? "\n" : "\n\n") + stderr
    }
}

enum CLIProcessError: LocalizedError {
    case launchFailed(String)

    var errorDescription: String? {
        switch self {
        case .launchFailed(let message):
            return "无法启动 Mole CLI：\(message)"
        }
    }
}

final class CLIProcessController: @unchecked Sendable {
    private let lock = NSLock()
    private var process: Process?

    func set(_ process: Process?) {
        lock.lock()
        self.process = process
        lock.unlock()
    }

    func finish(_ finished: Process) {
        lock.lock()
        if process === finished { process = nil }
        lock.unlock()
    }

    func cancel() {
        lock.lock()
        let running = process
        lock.unlock()
        if let running, running.isRunning {
            running.terminate()
        }
    }
}

private final class OutputCollector: @unchecked Sendable {
    private let lock = NSLock()
    private var stdoutData = Data()
    private var stderrData = Data()
    private let onOutput: (@Sendable (String) -> Void)?

    init(onOutput: (@Sendable (String) -> Void)?) {
        self.onOutput = onOutput
    }

    func append(_ data: Data, stream: Bool) {
        guard !data.isEmpty else { return }
        lock.lock()
        if stream {
            stdoutData.append(data)
        } else {
            stderrData.append(data)
        }
        lock.unlock()
        onOutput?(String(decoding: data, as: UTF8.self))
    }

    func snapshot() -> (stdout: Data, stderr: Data) {
        lock.lock()
        defer { lock.unlock() }
        return (stdoutData, stderrData)
    }
}

enum ProcessRunner {
    static func environment(extra: [String: String] = [:]) -> [String: String] {
        var environment = ProcessInfo.processInfo.environment
        let fallbackPath = "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"
        if let current = environment["PATH"], !current.isEmpty {
            environment["PATH"] = fallbackPath + ":" + current
        } else {
            environment["PATH"] = fallbackPath
        }
        environment["HOME"] = FileManager.default.homeDirectoryForCurrentUser.path
        if environment["LANG"] == nil {
            environment["LANG"] = "en_US.UTF-8"
        }
        for (key, value) in extra {
            environment[key] = value
        }
        return environment
    }

    /// Runs a CLI process without passing through a shell. `onOutput` is called
    /// from a background reader; callers are responsible for hopping to their
    /// actor before touching UI state.
    static func run(
        executable: URL,
        arguments: [String],
        workingDirectory: URL? = nil,
        extraEnvironment: [String: String] = [:],
        controller: CLIProcessController? = nil,
        onOutput: (@Sendable (String) -> Void)? = nil
    ) async throws -> CLIResult {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<CLIResult, Error>) in
            let process = Process()
            process.executableURL = executable
            process.arguments = arguments
            process.environment = environment(extra: extraEnvironment)
            if let workingDirectory {
                process.currentDirectoryURL = workingDirectory
            }

            let stdoutPipe = Pipe()
            let stderrPipe = Pipe()
            process.standardOutput = stdoutPipe
            process.standardError = stderrPipe
            process.standardInput = FileHandle.nullDevice

            let collector = OutputCollector(onOutput: onOutput)

            stdoutPipe.fileHandleForReading.readabilityHandler = { handle in
                let data = handle.availableData
                if data.isEmpty {
                    handle.readabilityHandler = nil
                } else {
                    collector.append(data, stream: true)
                }
            }
            stderrPipe.fileHandleForReading.readabilityHandler = { handle in
                let data = handle.availableData
                if data.isEmpty {
                    handle.readabilityHandler = nil
                } else {
                    collector.append(data, stream: false)
                }
            }

            process.terminationHandler = { finished in
                stdoutPipe.fileHandleForReading.readabilityHandler = nil
                stderrPipe.fileHandleForReading.readabilityHandler = nil
                let restOut = stdoutPipe.fileHandleForReading.readDataToEndOfFile()
                if !restOut.isEmpty {
                    collector.append(restOut, stream: true)
                }
                let restErr = stderrPipe.fileHandleForReading.readDataToEndOfFile()
                if !restErr.isEmpty {
                    collector.append(restErr, stream: false)
                }
                let collected = collector.snapshot()
                controller?.finish(finished)
                continuation.resume(returning: CLIResult(
                    stdout: String(decoding: collected.stdout, as: UTF8.self),
                    stderr: String(decoding: collected.stderr, as: UTF8.self),
                    exitCode: finished.terminationStatus
                ))
            }

            controller?.set(process)
            do {
                try process.run()
            } catch {
                controller?.finish(process)
                continuation.resume(throwing: CLIProcessError.launchFailed(error.localizedDescription))
            }
        }
    }
}

extension JSONDecoder {
    static var mole: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return decoder
    }
}
