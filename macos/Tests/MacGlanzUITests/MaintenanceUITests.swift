// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore
import TestingUtilities
import XCTest
@testable import MacGlanzUI

/// SPEC-008 REQ-PRF-02/03 through the UI model (owner decision 1A): one task at a time, a
/// result per task, administrator tasks only copied for Terminal.
@MainActor
final class MaintenanceUITests: XCTestCase {
    private func fixture(_ outcomes: [MaintenanceTaskID: Result<MaintenanceOutcome, MaintenanceError>]) -> JunkFixture {
        JunkFixture(maintenance: StubMaintenance(outcomes))
    }

    func testRunningATaskStoresItsResult() async throws {
        let fixture = fixture([.listSnapshots: .success(.snapshots(["com.apple.TimeMachine.1.local"]))])
        let model = try fixture.makeModel()

        await model.performance.runMaintenance(.listSnapshots)

        XCTAssertEqual(fixture.maintenance.ran, [.listSnapshots])
        XCTAssertEqual(model.performance.maintenanceResults[.listSnapshots], .finished(.snapshots(["com.apple.TimeMachine.1.local"])))
        XCTAssertNil(model.performance.runningMaintenance)
    }

    func testAFailureIsShownAndOtherTasksStillRun() async throws {
        let fixture = fixture([
            .verifyDisk: .failure(.failed(exitCode: 1, output: "boom")), .purgeableSpace: .success(.purgeable(10))
        ])
        let model = try fixture.makeModel()

        await model.performance.runMaintenance(.verifyDisk)
        await model.performance.runMaintenance(.purgeableSpace)

        XCTAssertEqual(model.performance.maintenanceResults[.verifyDisk], .failed(exitCode: 1))
        XCTAssertEqual(model.performance.maintenanceResults[.purgeableSpace], .finished(.purgeable(10)))
    }

    func testAdministratorTasksAreNeverRunOnlyCopied() async throws {
        let fixture = fixture([:])
        let model = try fixture.makeModel()

        await model.performance.runMaintenance(.rebuildSpotlight)
        model.performance.copyAdministratorCommand(.rebuildSpotlight)
        model.performance.copyAdministratorCommand(.verifyDisk)

        XCTAssertEqual(fixture.maintenance.ran, [])
        XCTAssertEqual(fixture.clipboard.copied, ["sudo mdutil -E /"])
        XCTAssertEqual(model.performance.copiedMaintenanceCommand, .rebuildSpotlight)
    }

    func testAnUnexpectedMaintenanceErrorShowsAsAFailureWithoutACode() async throws {
        let fixture = fixture([:])
        let model = try fixture.makeModel()

        await model.performance.runMaintenance(.verifyDisk)

        XCTAssertEqual(model.performance.maintenanceResults[.verifyDisk], .failed(exitCode: nil))
        XCTAssertNil(model.performance.runningMaintenance)
    }

    func testOnlyOneTaskRunsAtATime() async throws {
        let fixture = fixture([.purgeableSpace: .success(.purgeable(1))])
        let model = try fixture.makeModel()
        model.performance.runningMaintenance = .verifyDisk

        await model.performance.runMaintenance(.purgeableSpace)

        XCTAssertEqual(fixture.maintenance.ran, [])
    }
}
