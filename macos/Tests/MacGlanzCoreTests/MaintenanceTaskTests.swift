// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import MacGlanzCore
import XCTest

/// SPEC-008 owner decision 1A: tasks that need an administrator are shown as the exact command
/// for the person to run in Terminal.
final class MaintenanceTaskTests: XCTestCase {
    func testWhichTasksRunHereAndWhichAreCommandsToCopy() {
        XCTAssertEqual(MaintenanceTaskID.allCases.filter(\.runsInMacGlanz), [.verifyDisk, .listSnapshots, .purgeableSpace])
        XCTAssertEqual(MaintenanceTaskID.flushDNS.administratorCommand,
                       "sudo dscacheutil -flushcache; sudo killall -HUP mDNSResponder")
        XCTAssertEqual(MaintenanceTaskID.rebuildSpotlight.administratorCommand, "sudo mdutil -E /")
        XCTAssertEqual(MaintenanceTaskID.deleteSnapshots.administratorCommand, "sudo tmutil deletelocalsnapshots /")
        XCTAssertNil(MaintenanceTaskID.verifyDisk.administratorCommand)
    }

    func testATaskIsIdentifiedByItsRawValue() {
        XCTAssertEqual(MaintenanceTaskID.allCases.map(\.id), MaintenanceTaskID.allCases.map(\.rawValue))
        XCTAssertEqual(MaintenanceTaskID.flushDNS.id, "flush-dns")
    }
}
