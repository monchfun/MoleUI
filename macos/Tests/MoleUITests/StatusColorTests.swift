import XCTest
@testable import MoleUI

final class StatusColorTests: XCTestCase {
    func testUsageColorThresholds() {
        XCTAssertEqual(usageColor(59.9), MoleTheme.positive)
        XCTAssertEqual(usageColor(60), MoleTheme.warning)
        XCTAssertEqual(usageColor(85), MoleTheme.danger)
        XCTAssertEqual(usageColor(nil), MoleTheme.neutral)
    }

    func testMemoryPressureUsesReportedState() {
        XCTAssertEqual(pressureColor("normal"), MoleTheme.positive)
        XCTAssertEqual(pressureColor("warn"), MoleTheme.warning)
        XCTAssertEqual(pressureColor("critical"), MoleTheme.danger)
        XCTAssertEqual(pressureColor(nil), MoleTheme.neutral)
    }

    func testDiskPressureUsesFreeSpaceAsWellAsUsedPercent() {
        let roomy = DiskInfo(mount: nil, device: nil, used: 1_800_000_000_000,
                             total: 2_000_000_000_000, usedPercent: 90, fstype: nil,
                             external: nil, smartStatus: nil, purgeable: nil)
        let tight = DiskInfo(mount: nil, device: nil, used: 225_000_000_000,
                             total: 250_000_000_000, usedPercent: 90, fstype: nil,
                             external: nil, smartStatus: nil, purgeable: nil)

        XCTAssertEqual(diskUsageColor(roomy), MoleTheme.warning)
        XCTAssertEqual(diskUsageColor(tight), MoleTheme.danger)
        XCTAssertEqual(diskUsageColor(nil), MoleTheme.neutral)
    }
}
