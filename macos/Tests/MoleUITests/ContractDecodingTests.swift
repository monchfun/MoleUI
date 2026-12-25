import XCTest
@testable import MoleUI

final class ContractDecodingTests: XCTestCase {
    func testStatusSnapshotDecodesKnownAndUnknownFields() throws {
        let json = """
        {
          "collected_at": "2026-12-21T12:00:00+08:00",
          "host": "test-mac",
          "platform": "darwin 26.0",
          "uptime": "2d 3h",
          "procs": 321,
          "hardware": {"model": "MacBook Pro", "cpu_model": "Apple M3", "os_version": "macOS 26"},
          "health_score": 91,
          "health_score_msg": "Excellent",
          "cpu": {"usage": 17.5, "per_core": [10, 20], "load1": 1.2, "load5": 1.1, "load15": 1.0,
                  "core_count": 8, "logical_cpu": 8, "new_upstream_field": true},
          "memory": {"used": 8589934592, "total": 17179869184, "available": 8589934592,
                     "used_percent": 50.0, "swap_used": 0, "swap_total": 0, "pressure": "ok"},
          "disks": [{"mount": "/", "used": 1000, "total": 4000, "used_percent": 25.0}],
          "network": [{"name": "en0", "rx_rate_mbs": 1.25, "tx_rate_mbs": 0.4, "ip": "192.0.2.1"}],
          "network_history": {"rx_history": [0, 1.25], "tx_history": [0, 0.4]},
          "batteries": [{"percent": 77, "status": "discharging", "health": "Good", "cycle_count": 10}],
          "top_processes": [{"pid": 42, "name": "Finder", "cpu": 3.0, "memory": 2.0}],
          "a_future_top_level_field": {"anything": [1, 2, 3]}
        }
        """
        let snapshot = try JSONDecoder.mole.decode(StatusSnapshot.self, from: Data(json.utf8))
        XCTAssertEqual(snapshot.healthScore, 91)
        XCTAssertEqual(snapshot.hardware?.cpuModel, "Apple M3")
        XCTAssertEqual(snapshot.cpu?.perCore?.count, 2)
        XCTAssertEqual(snapshot.mainDisk?.freeBytes ?? 0, 3000, accuracy: 0.01)
        XCTAssertEqual(snapshot.networkHistory?.rxHistory?.last, 1.25)
        XCTAssertEqual(snapshot.topProcesses?.first?.name, "Finder")
        XCTAssertEqual(snapshot.title, "MacBook Pro · Apple M3")
    }

    @MainActor
    func testTouchIDViewModelLoadsStructuredStatus() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("moleui-touchid-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let script = """
        #!/bin/bash
        if [[ "$1" == "--version" ]]; then
          printf 'Mole version 1.77.0\\n'
        elif [[ "$1" == "touchid" && "$2" == "status" && "$3" == "--json" ]]; then
          printf '{"command":"touchid","enabled":true}\\n'
        else
          exit 2
        fi
        """
        let executable = directory.appendingPathComponent("mole")
        try script.write(to: executable, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: executable.path)

        let bridge = MoleBridge(cliRoot: directory)
        let model = TouchIDViewModel()
        await model.load(bridge: bridge)

        XCTAssertTrue(model.isEnabled == true)
        XCTAssertNil(model.errorMessage)
        XCTAssertFalse(model.isLoading)
    }

    func testAnalyzeReportSortsWithoutChangingTheSourceModel() throws {
        let json = """
        {
          "scan_status": "complete",
          "path": "/tmp/demo",
          "entries": [
            {"name": "small", "path": "/tmp/demo/small", "size": 10, "is_dir": false},
            {"name": "big", "path": "/tmp/demo/big", "size": 200, "is_dir": true}
          ],
          "large_files": [{"name": "movie.mov", "path": "/tmp/demo/movie.mov", "size": 100}],
          "total_size": 210,
          "total_files": 2,
          "duration_ms": 42
        }
        """
        let report = try JSONDecoder.mole.decode(AnalyzeReport.self, from: Data(json.utf8))
        XCTAssertEqual(report.scanStatus, "complete")
        XCTAssertEqual(report.allEntries.map(\.displayName), ["big", "small"])
        XCTAssertEqual(report.allLargeFiles.first?.sizeBytes, 100)
        XCTAssertEqual(report.durationMs, 42)
    }

    func testHistoryPayloadDecodesActionsAndDeletions() throws {
        let json = """
        {
          "sessions": [
            {"command": "uninstall", "run_id": "run-1", "started_at": "2026-12-21 10:00:00",
             "ended_at": "2026-12-21 10:00:09", "items": 2, "size": "10MB",
             "operation_count": 3, "failed_tasks": 0,
             "actions": {"trashed": 2, "removed": 1, "failed": 0}}
          ],
          "deletions": [
            {"timestamp": "2026-12-21T10:00:00+0800", "mode": "trash", "status": "ok", "size_kb": 100, "path": "/tmp/a"}
          ]
        }
        """
        let history = try JSONDecoder.mole.decode(HistoryPayload.self, from: Data(json.utf8))
        XCTAssertEqual(history.allSessions.count, 1)
        XCTAssertEqual(history.allSessions.first?.action("trashed"), 2)
        XCTAssertEqual(history.allSessions.first?.command, "uninstall")
        XCTAssertEqual(history.allDeletions.first?.sizeKb, 100)
    }

    func testHistoryCatalogFiltersSessionsAndDeletionsByLocalizedOrTechnicalTerms() throws {
        let json = """
        {
          "sessions": [
            {"command": "clean-dry-run", "started_at": "2026-12-21 10:00:00", "size": "1.2GB", "items": 4},
            {"command": "uninstall", "started_at": "2026-12-20 09:00:00", "size": "30MB", "items": 1}
          ],
          "deletions": [
            {"timestamp": "2026-12-21T10:00:00+0800", "mode": "trash", "status": "ok", "path": "/tmp/Demo.app"},
            {"timestamp": "2026-12-20T09:00:00+0800", "mode": "permanent", "status": "ok", "path": "/tmp/Other"}
          ]
        }
        """
        let history = try JSONDecoder.mole.decode(HistoryPayload.self, from: Data(json.utf8))

        XCTAssertEqual(
            HistoryCatalog.sessions(history.allSessions, query: "清理").map(\.command),
            ["clean-dry-run"]
        )
        XCTAssertEqual(
            HistoryCatalog.sessions(history.allSessions, query: "uninstall 30MB").map(\.command),
            ["uninstall"]
        )
        XCTAssertEqual(
            HistoryCatalog.deletions(history.allDeletions, query: "demo.app").map(\.path),
            ["/tmp/Demo.app"]
        )
        XCTAssertEqual(
            HistoryCatalog.deletions(history.allDeletions, query: "permanent").map(\.path),
            ["/tmp/Other"]
        )
        XCTAssertEqual(HistoryCatalog.sessions(history.allSessions, query: "  ").count, 2)
    }

    func testStatusSnapshotDecodesRichDiagnosticsForOverview() throws {
        let json = """
        {
          "cpu": {"usage": 10, "per_core": [10, 20, 30, 40], "per_core_estimated": true,
                  "p_core_count": 2, "e_core_count": 2},
          "gpu": [{"name": "Apple GPU", "usage": -1, "memory_used": 0, "memory_total": 0,
                   "core_count": 10, "note": "vendor"}],
          "disk_io": {"read_rate": 1.5, "write_rate": 2.5},
          "disks": [{"mount": "/", "used": 100, "total": 400, "used_percent": 25,
                     "fstype": "apfs", "external": false, "smart_status": "Verified",
                     "purgeable": 40}],
          "trash_size": 2048, "trash_approx": true,
          "thermal": {"cpu_temp": 45, "gpu_temp": 0, "battery_temp": 30,
                      "fan_speed": 1200, "fan_count": 1, "system_power": 12.5,
                      "adapter_power": 65, "battery_power": 0},
          "process_stale": true, "zombie_count": 2,
          "zombie_parents": [{"pid": 42, "name": "Demo", "count": 2}],
          "zombie_parents_complete": false,
          "process_watch": {"enabled": true, "cpu_threshold": 100, "window": "5m0s"},
          "process_alerts": [{"pid": 42, "name": "Demo", "cpu": 150, "threshold": 100,
                              "window": "5m0s", "status": "alerting"}],
          "a_future_field": true
        }
        """
        let snapshot = try JSONDecoder.mole.decode(StatusSnapshot.self, from: Data(json.utf8))

        XCTAssertTrue(snapshot.cpu?.perCoreEstimated == true)
        XCTAssertEqual(snapshot.cpu?.pCoreCount, 2)
        XCTAssertEqual(snapshot.gpu?.first?.coreCount, 10)
        XCTAssertEqual(snapshot.diskIo?.readRate, 1.5)
        XCTAssertEqual(snapshot.mainDisk?.purgeable, 40)
        XCTAssertEqual(snapshot.mainDisk?.smartStatus, "Verified")
        XCTAssertEqual(snapshot.trashSize, 2048)
        XCTAssertTrue(snapshot.trashApprox == true)
        XCTAssertEqual(snapshot.thermal?.fanSpeed, 1200)
        XCTAssertTrue(snapshot.processStale == true)
        XCTAssertEqual(snapshot.zombieCount, 2)
        XCTAssertEqual(snapshot.zombieParents?.first?.pid, 42)
        XCTAssertTrue(snapshot.zombieParentsComplete == false)
        XCTAssertEqual(snapshot.processWatch?.cpuThreshold, 100)
        XCTAssertEqual(snapshot.processAlerts?.first?.name, "Demo")
    }

    func testANSITextKeepsFinalCarriageReturnStateAndPlainUnicode() {
        let raw = "\u{001B}[32m13.4 GB\u{001B}[0m\rnew line\rfinal 结果\n\u{001B}[2Kdone\n"
        let cleaned = ANSIText.clean(raw)
        XCTAssertTrue(cleaned.contains("final 结果"))
        XCTAssertTrue(cleaned.contains("done"))
        XCTAssertFalse(cleaned.contains("GB"))
        XCTAssertFalse(cleaned.contains("\u{001B}"))
    }

    func testCommandDisplayNamesLocalizeDryRunSessions() {
        XCTAssertEqual(commandDisplayName("clean-dry-run"), "清理预览")
        XCTAssertEqual(commandDisplayName("optimize-dry-run"), "优化预览")
        XCTAssertEqual(commandDisplayName("purge-dry-run"), "项目清理预览")
        XCTAssertEqual(commandDisplayName("installer-dry-run"), "安装包预览")
        XCTAssertEqual(commandDisplayName("slim-dry-run"), "应用瘦身预览")
        XCTAssertEqual(commandDisplayName("uninstall"), "卸载")
    }

    func testUninstallInventoryDecodesAndOrdersByReportedSize() throws {
        let json = """
        [
          {"name": "Small", "bundle_id": "test.small", "source": "App", "uninstall_name": "Small", "path": "/Applications/Small.app", "size": "30.1MB", "future_field": 1},
          {"name": "Large", "bundle_id": "test.large", "source": "Homebrew", "uninstall_name": "homebrew-app", "path": "/Applications/Large.app", "size": "1.50GB"},
          {"name": "UnknownSize", "bundle_id": "test.unknown", "source": "App", "uninstall_name": "", "path": "/Applications/UnknownSize.app", "size": "N/A"}
        ]
        """
        let apps = try JSONDecoder.mole.decode([UninstallApp].self, from: Data(json.utf8))

        XCTAssertEqual(apps.map(\.displayName), ["Small", "Large", "UnknownSize"])
        XCTAssertEqual(apps[1].sourceLabel, "Homebrew")
        XCTAssertEqual(apps[2].commandName, "UnknownSize")
        XCTAssertEqual(ByteSizeParser.bytes("1.50GB"), 1.5 * 1024 * 1024 * 1024)
        XCTAssertNil(ByteSizeParser.bytes("N/A"))

        let bySize = UninstallCatalog.visible(apps: apps, query: "", sortOrder: .largest)
        XCTAssertEqual(bySize.map(\.displayName), ["Large", "Small", "UnknownSize"])

        let byName = UninstallCatalog.visible(apps: apps, query: "", sortOrder: .name)
        XCTAssertEqual(byName.map(\.displayName), ["Large", "Small", "UnknownSize"])
    }

    func testUninstallSearchMatchesBundleIDsPathsAndMultipleTerms() throws {
        let json = """
        [
          {"name": "Demo", "bundle_id": "com.example.Demo", "source": "App", "uninstall_name": "Demo", "path": "/Applications/Demo Tools.app", "size": "12.0MB"},
          {"name": "Other", "bundle_id": "org.example.Other", "source": "App", "uninstall_name": "Other", "path": "/Applications/Other.app", "size": "20.0MB"}
        ]
        """
        let apps = try JSONDecoder.mole.decode([UninstallApp].self, from: Data(json.utf8))

        XCTAssertEqual(
            UninstallCatalog.visible(apps: apps, query: "EXAMPLE demo", sortOrder: .largest).map(\.displayName),
            ["Demo"]
        )
        XCTAssertEqual(
            UninstallCatalog.visible(apps: apps, query: "applications/other.app", sortOrder: .largest).map(\.displayName),
            ["Other"]
        )
        XCTAssertTrue(
            UninstallCatalog.visible(apps: apps, query: "no-such-app", sortOrder: .largest).isEmpty
        )
    }

    @MainActor
    func testUninstallViewModelRequiresAFreshSuccessfulPreviewForEachApp() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("moleui-tests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let script = """
        #!/bin/bash
        if [[ "$1" == "--version" ]]; then
          printf 'Mole version 1.77.0\\n'
        elif [[ "$1" == "uninstall" && "$2" == "--list" ]]; then
          printf '%s\\n' '[{"name":"Demo App","bundle_id":"test.demo","source":"App","uninstall_name":"Demo App","path":"/Applications/Demo App.app","size":"12.0MB"},{"name":"Other","bundle_id":"test.other","source":"Homebrew","uninstall_name":"homebrew-app","path":"/Applications/Other.app","size":"20.0MB"}]'
        elif [[ "$1" == "uninstall" && "$2" == "--json-plan" && "$3" == "--" && "$4" == "/Applications/Demo App.app" ]]; then
          printf 'Scanning files...\\n' >&2
          printf '%s\\n' '{"schema_version":1,"command":"uninstall","dry_run":true,"data_selection":"own","delete_mode":"trash","plan_fingerprint":"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa","can_apply_in_app":true,"apply_block_code":null,"applications":[{"name":"Demo App","path":"/Applications/Demo App.app","bundle_id":"test.demo","size_bytes":12582912,"is_running":false,"has_sensitive_data":true,"needs_admin":false,"is_homebrew_cask":false,"homebrew_cask":"","automatic_files":["/Users/test/Library/Caches/test.demo/leftover"],"personal_data":[{"path":"/Users/test/Library/Preferences/test.demo.plist","selected":true},{"path":"/Users/test/Library/Application Support/Demo","selected":false}],"system_review_only_files":[],"login_item_helpers":[],"leftover_notes":[]}],"unsupported":[]}'
        else
          printf 'unexpected arguments: %s\\n' "$*" >&2
          exit 2
        fi
        """
        let executable = directory.appendingPathComponent("mole")
        try script.write(to: executable, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: executable.path)

        let bridge = MoleBridge(cliRoot: directory)
        let model = UninstallViewModel()
        await model.load(bridge: bridge)

        XCTAssertEqual(model.apps.count, 2)
        XCTAssertEqual(model.visibleApps.map(\.displayName), ["Other", "Demo App"])
        XCTAssertTrue(model.selectedIDs.isEmpty)
        XCTAssertFalse(model.canUninstallSelected)
        XCTAssertEqual(model.autoPreviewGeneration, 1)
        XCTAssertFalse(model.hasPreviewForSelectedApp)

        model.select(model.apps.first(where: { $0.displayName == "Demo App" })?.id)
        XCTAssertEqual(model.autoPreviewGeneration, 2)
        model.autoPreviewIfNeeded(bridge: bridge)
        for _ in 0..<300 where model.isPreviewing {
            try await Task.sleep(nanoseconds: 10_000_000)
        }

        XCTAssertFalse(model.isPreviewing)
        XCTAssertEqual(model.previewExitCode, 0)
        XCTAssertEqual(model.plan?.applications?.first?.name, "Demo App")
        XCTAssertEqual(model.plan?.applications?.first?.selectedPersonalPaths.count, 1)
        XCTAssertEqual(model.plan?.applications?.first?.keptPersonalPaths.count, 1)
        XCTAssertEqual(model.plan?.applications?.first?.automaticPaths.count, 1)
        XCTAssertTrue(model.canApplyInApp)
        XCTAssertNil(model.applyBlockMessage)
        XCTAssertEqual(model.selectedPersonalDataIndices, [0])
        XCTAssertTrue(model.canUninstallSelected)
        XCTAssertTrue(model.hasPreviewForSelectedApp)
        model.autoPreviewIfNeeded(bridge: bridge)
        XCTAssertFalse(model.isPreviewing)
        XCTAssertEqual(model.autoPreviewGeneration, 2)

        model.select(model.apps.first(where: { $0.displayName == "Other" })?.id)
        XCTAssertEqual(model.autoPreviewGeneration, 3)
        XCTAssertFalse(model.canUninstallSelected)
        XCTAssertNil(model.plan)
        XCTAssertTrue(model.previewOutput.isEmpty)
        XCTAssertNil(model.previewExitCode)

        model.select(model.apps.first(where: { $0.displayName == "Demo App" })?.id)
        XCTAssertEqual(model.autoPreviewGeneration, 4)
        model.autoPreviewIfNeeded(bridge: bridge)
        XCTAssertFalse(model.isPreviewing)
        XCTAssertEqual(model.plan?.applications?.first?.name, "Demo App")
        XCTAssertTrue(model.canApplyInApp)
        XCTAssertEqual(model.autoPreviewGeneration, 4)
    }

    func testOptimizePlanDecodesTaskSummariesAndOutcomes() throws {
        let json = """
        {
          "schema_version": 1,
          "command": "optimize",
          "dry_run": true,
          "plan_fingerprint": "cccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc",
          "can_apply_in_app": true,
          "apply_block_code": null,
          "summary": {"total": 3, "applied": 1, "unchanged": 1, "skipped": 1,
                      "unavailable": 0, "attention": 0, "failed": 0},
          "tasks": [
            {"id": "cache_refresh", "title": "Finder Cache Refresh",
             "description": "Refresh QuickLook thumbnails", "whitelist_name": "Finder Cache Refresh",
             "safe_for_automatic_execution": true, "outcome": "applied"},
            {"id": "network_optimization", "title": "Network Cache Refresh",
             "description": "Refresh DNS cache", "whitelist_name": "Network Cache Refresh",
             "safe_for_automatic_execution": true, "outcome": "skipped"},
            {"id": "future_task", "title": "Future Task", "description": "New outcome",
             "safe_for_automatic_execution": true, "outcome": "invented"}
          ]
        }
        """
        let plan = try JSONDecoder.mole.decode(OptimizePlan.self, from: Data(json.utf8))

        XCTAssertTrue(plan.dryRun == true)
        XCTAssertEqual(plan.taskCount, 3)
        XCTAssertEqual(plan.summary?.count(for: "applied"), 1)
        XCTAssertEqual(plan.summary?.count(for: "skipped"), 1)
        XCTAssertTrue(plan.tasks[0].safeForAutomaticExecution == true)
        XCTAssertEqual(plan.tasks[0].outcomeLabel, "将执行")
        XCTAssertEqual(plan.tasks[1].outcomeLabel, "已跳过")
        XCTAssertEqual(plan.tasks[2].normalizedOutcome, "invented")
        XCTAssertEqual(plan.tasks[2].outcomeLabel, "invented")
        XCTAssertTrue(plan.allowsInAppApply)
        XCTAssertNil(plan.applyBlockMessage)
    }

    func testInstallerPlanDecodesCandidatesAndSelectionRequirements() throws {
        let json = """
        {
          "schema_version": 1, "command": "installer", "dry_run": true,
          "plan_fingerprint": "dddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddd",
          "can_apply_in_app": true, "apply_block_code": null, "total_size_bytes": 4096,
          "candidates": [
            {"index": 0, "path": "/Users/test/Downloads/App.dmg", "size_bytes": 1024, "source": "Downloads"},
            {"index": 1, "path": "/Users/test/Downloads/哈希--Tool.pkg", "size_bytes": 3072, "source": "Homebrew"}
          ]
        }
        """
        let plan = try JSONDecoder.mole.decode(InstallerPlan.self, from: Data(json.utf8))

        XCTAssertTrue(plan.allowsInAppApply)
        XCTAssertEqual(plan.candidateList.count, 2)
        XCTAssertEqual(plan.totalSizeBytes, 4096)
        XCTAssertEqual(plan.candidateList[0].displayName, "App.dmg")
        XCTAssertEqual(plan.candidateList[1].sourceLabel, "Homebrew")
        XCTAssertNil(plan.applyBlockMessage)
    }

    @MainActor
    func testConsoleViewModelInstallerSelectionAndApplyRefreshesPlan() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("moleui-installer-apply-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let fingerprint = String(repeating: "d", count: 64)
        let script = """
        #!/bin/bash
        if [[ "$1" == "--version" ]]; then
          printf 'Mole version 1.77.0\\n'
        elif [[ "$1" == "installer" && "$2" == "--json-plan" ]]; then
          printf 'Scanning for installers...\\n' >&2
          printf '%s\\n' '{"schema_version":1,"command":"installer","dry_run":true,"plan_fingerprint":"\(fingerprint)","can_apply_in_app":true,"apply_block_code":null,"total_size_bytes":4096,"candidates":[{"index":0,"path":"/Users/test/Downloads/App.dmg","size_bytes":1024,"source":"Downloads"},{"index":1,"path":"/Users/test/Downloads/Tool.pkg","size_bytes":3072,"source":"Downloads"}]}'
        elif [[ "$1" == "installer" && "$2" == "--apply-plan" && "$3" == "\(fingerprint)" && "$4" == "--select" && "$5" == "1" ]]; then
          printf 'Reviewed installer cleanup plan verified.\\n' >&2
          printf 'Installers cleaned\\n'
        else
          printf 'unexpected arguments: %s\\n' "$*" >&2
          exit 2
        fi
        """
        let executable = directory.appendingPathComponent("mole")
        try script.write(to: executable, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: executable.path)

        let bridge = MoleBridge(cliRoot: directory)
        let model = ConsoleViewModel()
        model.select(try XCTUnwrap(model.commands.first(where: { $0.id == "installer" })))
        model.runPreview(bridge: bridge)
        for _ in 0..<300 where model.isRunning {
            try await Task.sleep(nanoseconds: 10_000_000)
        }

        XCTAssertEqual(model.installerPlan?.candidateList.count, 2)
        XCTAssertTrue(model.installerSelection.isEmpty)
        XCTAssertFalse(model.canApplyInstallerPlan)

        model.toggleInstallerSelection(1)
        XCTAssertEqual(model.installerSelection, [1])
        XCTAssertTrue(model.canApplyInstallerPlan)
        model.applyInstallerPlan(bridge: bridge)
        for _ in 0..<600 {
            if !model.isApplyingPlan && !model.isRunning { break }
            try await Task.sleep(nanoseconds: 10_000_000)
        }

        XCTAssertEqual(model.applyExitCode, 0)
        XCTAssertNil(model.applyErrorMessage)
        XCTAssertTrue(model.applyOutput.contains("Installers cleaned"))
        XCTAssertTrue(model.applyMessage?.contains("所选安装包已按已校验的计划清理") == true)
        XCTAssertTrue(model.installerSelection.isEmpty)
        XCTAssertNotNil(model.installerPlan)
        XCTAssertFalse(model.canApplyInstallerPlan)
    }

    func testSlimPlanDecodesCandidatesAndSelectionRequirements() throws {
        let json = """
        {
          "schema_version": 1, "command": "slim", "dry_run": true,
          "plan_fingerprint": "eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee",
          "can_apply_in_app": true, "apply_block_code": null, "total_size_bytes": 9000,
          "candidates": [
            {"index": 0, "path": "/Applications/Demo.app", "name": "Demo", "size_bytes": 4000, "team_id": "TEAM123456"},
            {"index": 1, "path": "/Applications/Tool.app", "name": "Tool", "size_bytes": 5000, "team_id": "TEAMABCDEF"}
          ]
        }
        """
        let plan = try JSONDecoder.mole.decode(SlimPlan.self, from: Data(json.utf8))

        XCTAssertTrue(plan.allowsInAppApply)
        XCTAssertEqual(plan.candidateList.count, 2)
        XCTAssertEqual(plan.totalSizeBytes, 9000)
        XCTAssertEqual(plan.candidateList[0].displayName, "Demo")
        XCTAssertEqual(plan.candidateList[0].teamID, "TEAM123456")
        XCTAssertNil(plan.applyBlockMessage)
    }

    @MainActor
    func testConsoleViewModelSlimSelectionAndApplyRefreshesPlan() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("moleui-slim-apply-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let fingerprint = String(repeating: "e", count: 64)
        let script = """
        #!/bin/bash
        if [[ "$1" == "--version" ]]; then
          printf 'Mole version 1.77.0\\n'
        elif [[ "$1" == "slim" && "$2" == "--json-plan" ]]; then
          printf 'Scanning apps...\\n' >&2
          printf '%s\\n' '{"schema_version":1,"command":"slim","dry_run":true,"plan_fingerprint":"\(fingerprint)","can_apply_in_app":true,"apply_block_code":null,"total_size_bytes":9000,"candidates":[{"index":0,"path":"/Applications/Demo.app","name":"Demo","size_bytes":4000,"team_id":"TEAM123456"},{"index":1,"path":"/Applications/Tool.app","name":"Tool","size_bytes":5000,"team_id":"TEAMABCDEF"}]}'
        elif [[ "$1" == "slim" && "$2" == "--apply-plan" && "$3" == "\(fingerprint)" && "$4" == "--select" && "$5" == "0" ]]; then
          printf 'Reviewed slim plan verified.\\n' >&2
          printf 'Slim complete\\n'
        else
          printf 'unexpected arguments: %s\\n' "$*" >&2
          exit 2
        fi
        """
        let executable = directory.appendingPathComponent("mole")
        try script.write(to: executable, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: executable.path)

        let bridge = MoleBridge(cliRoot: directory)
        let model = ConsoleViewModel()
        model.select(try XCTUnwrap(model.commands.first(where: { $0.id == "slim" })))
        model.runPreview(bridge: bridge)
        for _ in 0..<300 where model.isRunning {
            try await Task.sleep(nanoseconds: 10_000_000)
        }

        XCTAssertEqual(model.slimPlan?.candidateList.count, 2)
        XCTAssertTrue(model.slimSelection.isEmpty)
        XCTAssertFalse(model.canApplySlimPlan)

        model.toggleSlimSelection(0)
        XCTAssertEqual(model.slimSelection, [0])
        XCTAssertTrue(model.canApplySlimPlan)
        model.applySlimPlan(bridge: bridge)
        for _ in 0..<600 {
            if !model.isApplyingPlan && !model.isRunning { break }
            try await Task.sleep(nanoseconds: 10_000_000)
        }

        XCTAssertEqual(model.applyExitCode, 0)
        XCTAssertNil(model.applyErrorMessage)
        XCTAssertTrue(model.applyOutput.contains("Slim complete"))
        XCTAssertTrue(model.applyMessage?.contains("所选应用已按已校验的计划瘦身") == true)
        XCTAssertTrue(model.slimSelection.isEmpty)
        XCTAssertNotNil(model.slimPlan)
        XCTAssertFalse(model.canApplySlimPlan)
    }

    @MainActor
    func testConsoleViewModelRunsPurgeInAppAfterPreview() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("moleui-purge-apply-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let script = """
        #!/bin/bash
        if [[ "$1" == "--version" ]]; then
          printf 'Mole version 1.77.0\\n'
        elif [[ "$1" == "purge" && "$2" == "--dry-run" ]]; then
          printf 'Dry run complete - no changes made\\nWould free approximately: 10MB\\n'
        elif [[ "$1" == "purge" && "$2" == "--yes" ]]; then
          printf 'Purge complete\\n'
          printf 'Estimated space freed: 10MB | Items: 1\\n'
        else
          printf 'unexpected arguments: %s\\n' "$*" >&2
          exit 2
        fi
        """
        let executable = directory.appendingPathComponent("mole")
        try script.write(to: executable, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: executable.path)

        let bridge = MoleBridge(cliRoot: directory)
        let model = ConsoleViewModel()
        model.select(try XCTUnwrap(model.commands.first(where: { $0.id == "purge" })))
        model.runPreview(bridge: bridge)
        for _ in 0..<300 where model.isRunning {
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        XCTAssertTrue(model.canApplyCleanOrPurge)
        XCTAssertTrue(model.output.contains("Dry run complete"))

        model.applyCleanOrPurge(bridge: bridge)
        for _ in 0..<600 {
            if !model.isApplyingPlan && !model.isRunning { break }
            try await Task.sleep(nanoseconds: 10_000_000)
        }

        XCTAssertEqual(model.applyExitCode, 0)
        XCTAssertNil(model.applyErrorMessage)
        XCTAssertTrue(model.applyOutput.contains("Purge complete"))
        XCTAssertTrue(model.applyMessage?.contains("项目产物清理已执行完成") == true)
        XCTAssertTrue(model.output.contains("Dry run complete"))
    }

    @MainActor
    func testConsoleViewModelLoadsStructuredOptimizePlanAndClearsItOnSwitch() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("moleui-optimize-tests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let script = """
        #!/bin/bash
        if [[ "$1" == "--version" ]]; then
          printf 'Mole version 1.77.0\\n'
        elif [[ "$1" == "optimize" && "$2" == "--json-plan" ]]; then
          printf 'Optimize\\nDRY RUN MODE, No files will be modified\\n' >&2
          printf '%s\\n' '{"schema_version":1,"command":"optimize","dry_run":true,"summary":{"total":2,"applied":1,"unchanged":0,"skipped":1,"unavailable":0,"attention":0,"failed":0},"tasks":[{"id":"cache_refresh","title":"Finder Cache Refresh","description":"Refresh QuickLook thumbnails","whitelist_name":"Finder Cache Refresh","safe_for_automatic_execution":true,"outcome":"applied"},{"id":"network_optimization","title":"Network Cache Refresh","description":"Refresh DNS cache","whitelist_name":"Network Cache Refresh","safe_for_automatic_execution":true,"outcome":"skipped"}]}'
        else
          printf 'unexpected arguments: %s\\n' "$*" >&2
          exit 2
        fi
        """
        let executable = directory.appendingPathComponent("mole")
        try script.write(to: executable, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: executable.path)

        let bridge = MoleBridge(cliRoot: directory)
        let model = ConsoleViewModel()
        model.select(try XCTUnwrap(model.commands.first(where: { $0.id == "optimize" })))
        XCTAssertEqual(model.previewCommandLine, "mo optimize --json-plan")

        model.runPreview(bridge: bridge)
        for _ in 0..<300 where model.isRunning {
            try await Task.sleep(nanoseconds: 10_000_000)
        }

        XCTAssertFalse(model.isRunning)
        XCTAssertEqual(model.exitCode, 0)
        XCTAssertEqual(model.optimizePlan?.tasks.count, 2)
        XCTAssertEqual(model.optimizePlan?.tasks.first?.outcomeLabel, "将执行")
        XCTAssertTrue(model.output.contains("DRY RUN MODE"))
        XCTAssertFalse(model.output.contains("\"schema_version\""))

        model.select(try XCTUnwrap(model.commands.first(where: { $0.id == "clean" })))
        XCTAssertNil(model.optimizePlan)
        XCTAssertTrue(model.output.isEmpty)
    }

    @MainActor
    func testConsoleViewModelAppliesVerifiedOptimizePlanAndRefreshesPreview() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("moleui-optimize-apply-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let fingerprint = String(repeating: "c", count: 64)
        let script = """
        #!/bin/bash
        if [[ "$1" == "--version" ]]; then
          printf 'Mole version 1.77.0\\n'
        elif [[ "$1" == "optimize" && "$2" == "--json-plan" ]]; then
          printf 'Optimize\\nDRY RUN MODE, No files will be modified\\n' >&2
          printf '%s\\n' '{"schema_version":1,"command":"optimize","dry_run":true,"plan_fingerprint":"\(fingerprint)","can_apply_in_app":true,"apply_block_code":null,"summary":{"total":2,"applied":1,"unchanged":0,"skipped":1,"unavailable":0,"attention":0,"failed":0},"tasks":[{"id":"cache_refresh","title":"Finder Cache Refresh","description":"Refresh QuickLook thumbnails","whitelist_name":"Finder Cache Refresh","safe_for_automatic_execution":true,"outcome":"applied"},{"id":"network_optimization","title":"Network Cache Refresh","description":"Refresh DNS cache","whitelist_name":"Network Cache Refresh","safe_for_automatic_execution":true,"outcome":"skipped"}]}'
        elif [[ "$1" == "optimize" && "$2" == "--apply-plan" && "$3" == "\(fingerprint)" ]]; then
          printf 'Reviewed optimize plan verified.\\n' >&2
          printf 'Optimization Complete\\n'
        else
          printf 'unexpected arguments: %s\\n' "$*" >&2
          exit 2
        fi
        """
        let executable = directory.appendingPathComponent("mole")
        try script.write(to: executable, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: executable.path)

        let bridge = MoleBridge(cliRoot: directory)
        let model = ConsoleViewModel()
        model.select(try XCTUnwrap(model.commands.first(where: { $0.id == "optimize" })))
        model.runPreview(bridge: bridge)
        for _ in 0..<300 where model.isRunning {
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        XCTAssertTrue(model.canApplyOptimizePlan)

        model.applyOptimizePlan(bridge: bridge)
        for _ in 0..<600 {
            if !model.isApplyingPlan && !model.isRunning { break }
            try await Task.sleep(nanoseconds: 10_000_000)
        }

        XCTAssertFalse(model.isApplyingPlan)
        XCTAssertFalse(model.isRunning)
        XCTAssertEqual(model.applyExitCode, 0)
        XCTAssertNil(model.applyErrorMessage)
        XCTAssertTrue(model.applyOutput.contains("Optimization Complete"))
        XCTAssertTrue(model.applyMessage?.contains("优化已按已校验的计划执行完成") == true)
        XCTAssertNotNil(model.optimizePlan)
        XCTAssertTrue(model.output.contains("DRY RUN MODE"))
    }

    @MainActor
    func testSwitchingCommandsCancelsTheOldPreviewWithoutReusingItsResult() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("moleui-console-cancel-tests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let script = """
        #!/bin/bash
        if [[ "$1" == "--version" ]]; then
          printf 'Mole version 1.77.0\\n'
        elif [[ "$1" == "optimize" ]]; then
          sleep 1
          printf 'Optimize\\nDRY RUN MODE\\n' >&2
          printf '%s\\n' '{"schema_version":1,"command":"optimize","dry_run":true,"summary":{"total":0},"tasks":[]}'
        else
          exit 2
        fi
        """
        let executable = directory.appendingPathComponent("mole")
        try script.write(to: executable, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: executable.path)

        let bridge = MoleBridge(cliRoot: directory)
        let model = ConsoleViewModel()
        model.select(try XCTUnwrap(model.commands.first(where: { $0.id == "optimize" })))
        model.runPreview(bridge: bridge)
        XCTAssertTrue(model.isRunning)

        model.select(try XCTUnwrap(model.commands.first(where: { $0.id == "clean" })))
        XCTAssertFalse(model.isRunning)
        XCTAssertTrue(model.output.isEmpty)

        try await Task.sleep(nanoseconds: 1_200_000_000)
        XCTAssertFalse(model.isRunning)
        XCTAssertTrue(model.output.isEmpty)
        XCTAssertNil(model.optimizePlan)
        XCTAssertNil(model.exitCode)
    }

    func testUninstallPlanDecodesSelectedDataAndUnsupportedReasons() throws {
        let json = """
        {
          "schema_version": 1, "command": "uninstall", "dry_run": true,
          "data_selection": "own", "delete_mode": "trash",
          "plan_fingerprint": "0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef",
          "can_apply_in_app": false, "apply_block_code": "unsupported",
          "applications": [
            {"name": "Demo", "path": "/Applications/Demo.app", "bundle_id": "test.demo",
             "size_bytes": 4096, "is_running": false, "has_sensitive_data": true,
             "needs_admin": false, "is_homebrew_cask": false, "homebrew_cask": "",
             "automatic_files": ["/Users/test/Library/Caches/test.demo/a"],
             "personal_data": [
               {"path": "/Users/test/Library/Preferences/test.demo.plist", "selected": true},
               {"path": "/Users/test/Library/Application Support/Demo", "selected": false}
             ],
             "system_review_only_files": ["/Library/LaunchDaemons/test.demo.plist"],
             "login_item_helpers": ["test.demo.helper"], "leftover_notes": ["leftover kept"]}
          ],
          "unsupported": [
            {"name": "Protected", "reason": "manual_removal", "detail": ""},
            {"name": "Vendor App", "reason": "official_uninstaller", "detail": "Vendor"}
          ]
        }
        """
        let plan = try JSONDecoder.mole.decode(UninstallPlan.self, from: Data(json.utf8))

        XCTAssertEqual(plan.dataSelectionLabel, "应用自身标识的数据")
        XCTAssertEqual(plan.deleteModeLabel, "移入废纸篓")
        XCTAssertEqual(plan.totalSizeBytes, 4096)
        XCTAssertEqual(plan.selectedFileCount, 3)
        XCTAssertEqual(plan.applicationList.first?.selectedPersonalPaths.count, 1)
        XCTAssertEqual(plan.applicationList.first?.keptPersonalPaths.count, 1)
        XCTAssertEqual(plan.applicationList.first?.automaticPaths.count, 1)
        XCTAssertEqual(plan.applicationList.first?.reviewOnlyPaths.count, 1)
        XCTAssertEqual(plan.applicationList.first?.helperBundleIDs, ["test.demo.helper"])
        XCTAssertEqual(plan.unsupportedList[0].reasonText, "Mole 无法从当前位置安全移除，请在 Finder 中移到废纸篓")
        XCTAssertEqual(plan.unsupportedList[1].reasonText, "需要 Vendor 官方卸载器")
        XCTAssertTrue(plan.applyBlockMessage?.contains("无法从当前位置安全地直接卸载") == true)
    }

    @MainActor
    func testUninstallViewModelAppliesVerifiedPlanInAppAndRefreshesTheList() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("moleui-uninstall-apply-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let fingerprint = String(repeating: "a", count: 64)
        let script = """
        #!/bin/bash
        if [[ "$1" == "--version" ]]; then
          printf 'Mole version 1.77.0\\n'
        elif [[ "$1" == "uninstall" && "$2" == "--list" ]]; then
          if [[ -f "$(dirname "$0")/applied" ]]; then
            printf '%s\\n' '[]'
          else
            printf '%s\\n' '[{"name":"Demo App","bundle_id":"test.demo","source":"App","uninstall_name":"Demo App","path":"/Applications/Demo App.app","size":"12.0MB"}]'
          fi
        elif [[ "$1" == "uninstall" && "$2" == "--json-plan" && "$3" == "--" && "$4" == "/Applications/Demo App.app" ]]; then
          printf '%s\\n' '{"schema_version":1,"command":"uninstall","dry_run":true,"data_selection":"own","delete_mode":"trash","plan_fingerprint":"\(fingerprint)","can_apply_in_app":true,"apply_block_code":null,"applications":[{"name":"Demo App","path":"/Applications/Demo App.app","bundle_id":"test.demo","size_bytes":12582912,"is_running":false,"has_sensitive_data":true,"needs_admin":false,"is_homebrew_cask":false,"homebrew_cask":"","automatic_files":["/tmp/test.demo-leftover"],"personal_data":[{"path":"/tmp/test.demo.plist","selected":true}],"system_review_only_files":[],"login_item_helpers":[],"leftover_notes":[]}],"unsupported":[]}'
        elif [[ "$1" == "uninstall" && "$2" == "--apply-plan" && "$3" == "\(fingerprint)" && "$4" == "--select-data" && "$5" == "0:0" && "$6" == "--" && "$7" == "/Applications/Demo App.app" ]]; then
          printf 'Reviewed uninstall plan verified.\\n' >&2
          : > "$(dirname "$0")/applied"
          printf 'Uninstall complete.\\n'
        else
          printf 'unexpected arguments: %s\\n' "$*" >&2
          exit 2
        fi
        """
        let executable = directory.appendingPathComponent("mole")
        try script.write(to: executable, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: executable.path)

        let bridge = MoleBridge(cliRoot: directory)
        let model = UninstallViewModel()
        await model.load(bridge: bridge)
        model.select(try XCTUnwrap(model.apps.first).id)
        model.autoPreviewIfNeeded(bridge: bridge)
        for _ in 0..<300 where model.isPreviewing {
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        XCTAssertTrue(model.canApplyInApp)
        XCTAssertEqual(model.plan?.planFingerprint, fingerprint)

        model.applyInApp(bridge: bridge)
        for _ in 0..<600 {
            if !model.isApplying && !model.isLoading && model.apps.isEmpty { break }
            try await Task.sleep(nanoseconds: 10_000_000)
        }

        XCTAssertFalse(model.isApplying)
        XCTAssertEqual(model.applyExitCode, 0)
        XCTAssertNil(model.applyErrorMessage)
        XCTAssertTrue(model.applyOutput.contains("Uninstall complete."))
        XCTAssertTrue(model.actionMessage?.contains("已卸载 Demo App") == true)
        XCTAssertTrue(model.apps.isEmpty)
        XCTAssertNil(model.plan)
    }

    @MainActor
    func testUninstallViewModelRefusesInAppApplyWhenPlanIsBlocked() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("moleui-uninstall-blocked-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let script = """
        #!/bin/bash
        if [[ "$1" == "--version" ]]; then
          printf 'Mole version 1.77.0\\n'
        elif [[ "$1" == "uninstall" && "$2" == "--list" ]]; then
          printf '%s\\n' '[{"name":"Running App","bundle_id":"test.running","source":"App","uninstall_name":"Running App","path":"/Applications/Running App.app","size":"20.0MB"}]'
        elif [[ "$1" == "uninstall" && "$2" == "--json-plan" ]]; then
          printf '%s\\n' '{"schema_version":1,"command":"uninstall","dry_run":true,"data_selection":"own","delete_mode":"trash","plan_fingerprint":"bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb","can_apply_in_app":false,"apply_block_code":"running","applications":[{"name":"Running App","path":"/Applications/Running App.app","bundle_id":"test.running","size_bytes":20971520,"is_running":true,"has_sensitive_data":false,"needs_admin":false,"is_homebrew_cask":false,"homebrew_cask":"","automatic_files":[],"personal_data":[],"system_review_only_files":[],"login_item_helpers":[],"leftover_notes":[]}],"unsupported":[]}'
        elif [[ "$1" == "uninstall" && "$2" == "--apply-plan" ]]; then
          printf 'apply must not run for a blocked plan\\n' >&2
          exit 97
        else
          printf 'unexpected arguments: %s\\n' "$*" >&2
          exit 2
        fi
        """
        let executable = directory.appendingPathComponent("mole")
        try script.write(to: executable, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: executable.path)

        let bridge = MoleBridge(cliRoot: directory)
        let model = UninstallViewModel()
        await model.load(bridge: bridge)
        model.select(try XCTUnwrap(model.apps.first).id)
        model.autoPreviewIfNeeded(bridge: bridge)
        for _ in 0..<300 where model.isPreviewing {
            try await Task.sleep(nanoseconds: 10_000_000)
        }

        XCTAssertTrue(model.hasPreviewForSelectedApp)
        XCTAssertFalse(model.canApplyInApp)
        XCTAssertTrue(model.applyBlockMessage?.contains("应用正在运行") == true)
        XCTAssertTrue(model.canHandoffToTerminal)

        model.applyInApp(bridge: bridge)
        XCTAssertFalse(model.isApplying)
        XCTAssertTrue(model.applyErrorMessage?.contains("应用正在运行") == true)
        XCTAssertNil(model.applyExitCode)
        XCTAssertNil(model.actionMessage)
    }

    @MainActor
    func testUninstallViewModelAppliesMultipleAppsWithPerAppDataSelection() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("moleui-uninstall-multi-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let fingerprint = String(repeating: "f", count: 64)
        let plan = """
        {"schema_version":1,"command":"uninstall","dry_run":true,"data_selection":"own","delete_mode":"trash","plan_fingerprint":"\(fingerprint)","can_apply_in_app":true,"apply_block_code":null,"applications":[{"index":0,"name":"Demo App","path":"/Applications/Demo App.app","bundle_id":"test.demo","size_bytes":20971520,"is_running":false,"has_sensitive_data":true,"needs_admin":false,"is_homebrew_cask":false,"homebrew_cask":"","automatic_files":["/tmp/demo-leftover"],"personal_data":[{"index":0,"path":"/tmp/demo-a","selected":true},{"index":1,"path":"/tmp/demo-b","selected":true}],"system_review_only_files":[],"login_item_helpers":[],"leftover_notes":[]},{"index":1,"name":"Other","path":"/Applications/Other.app","bundle_id":"test.other","size_bytes":10485760,"is_running":false,"has_sensitive_data":true,"needs_admin":false,"is_homebrew_cask":false,"homebrew_cask":"","automatic_files":[],"personal_data":[{"index":0,"path":"/tmp/other-a","selected":true}],"system_review_only_files":[],"login_item_helpers":[],"leftover_notes":[]}],"unsupported":[]}
        """
        let script = """
        #!/bin/bash
        if [[ "$1" == "--version" ]]; then
          printf 'Mole version 1.77.0\\n'
        elif [[ "$1" == "uninstall" && "$2" == "--list" ]]; then
          printf '%s\\n' '[{"name":"Demo App","bundle_id":"test.demo","source":"App","uninstall_name":"Demo App","path":"/Applications/Demo App.app","size":"20.0MB"},{"name":"Other","bundle_id":"test.other","source":"Homebrew","uninstall_name":"homebrew-app","path":"/Applications/Other.app","size":"10.0MB"}]'
        elif [[ "$1" == "uninstall" && "$2" == "--json-plan" && "$3" == "--" && "$4" == "/Applications/Demo App.app" && "$5" == "/Applications/Other.app" ]]; then
          printf '%s\\n' '\(plan)'
        elif [[ "$1" == "uninstall" && "$2" == "--apply-plan" && "$3" == "\(fingerprint)" && "$4" == "--select-data" && "$5" == "0:0,1:" && "$6" == "--" && "$7" == "/Applications/Demo App.app" && "$8" == "/Applications/Other.app" ]]; then
          printf 'Reviewed uninstall plan verified.\\n' >&2
          printf 'Uninstall complete: two apps\\n'
        else
          printf 'unexpected arguments: %s\\n' "$*" >&2
          exit 2
        fi
        """
        let executable = directory.appendingPathComponent("mole")
        try script.write(to: executable, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: executable.path)

        let bridge = MoleBridge(cliRoot: directory)
        let model = UninstallViewModel()
        await model.load(bridge: bridge)
        model.setSelection(Set(model.apps.map(\.id)))
        model.autoPreviewIfNeeded(bridge: bridge)
        for _ in 0..<300 where model.isPreviewing {
            try await Task.sleep(nanoseconds: 10_000_000)
        }

        XCTAssertEqual(model.selectedApps.map(\.displayName), ["Demo App", "Other"])
        XCTAssertEqual(model.plan?.applicationList.count, 2)
        XCTAssertEqual(model.personalSelections[0], [0, 1])
        XCTAssertEqual(model.personalSelections[1], [0])
        XCTAssertTrue(model.canApplyInApp)

        model.togglePersonalDataSelection(appIndex: 0, index: 1)
        model.togglePersonalDataSelection(appIndex: 1, index: 0)
        XCTAssertEqual(model.personalSelections[0], [0])
        XCTAssertEqual(model.personalSelections[1], [])

        model.applyInApp(bridge: bridge)
        for _ in 0..<600 {
            if !model.isApplying && !model.isPreviewing { break }
            try await Task.sleep(nanoseconds: 10_000_000)
        }

        XCTAssertEqual(model.applyExitCode, 0)
        XCTAssertNil(model.applyErrorMessage)
        XCTAssertTrue(model.applyOutput.contains("Uninstall complete: two apps"))
        XCTAssertTrue(model.actionMessage?.contains("2 个应用") == true)
        model.autoPreviewIfNeeded(bridge: bridge)
        for _ in 0..<300 where model.isPreviewing {
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        XCTAssertEqual(model.plan?.applicationList.count, 2)
        XCTAssertEqual(model.personalSelections[0], [0, 1])
    }
}
