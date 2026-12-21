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
}
