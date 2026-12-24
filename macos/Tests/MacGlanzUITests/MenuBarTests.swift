// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore
import TestingUtilities
import XCTest
@testable import MacGlanzUI

/// SPEC-010 with owner decision 4A: a menu bar item inside MacGlanz, off by default, with CPU,
/// memory, free space, battery and Trash size, Open MacGlanz and Open Trash. It never empties the Trash.
@MainActor
final class MenuBarTests: XCTestCase {
    private static let health = HealthStatus(
        osVersion: "26.2", disk: DiskCapacity(total: 1_000, available: 400),
        memory: MemoryStatus(total: 16, used: 8, pressure: .normal),
        battery: BatteryStatus(chargePercent: 64, isCharging: false, cycleCount: 10, healthPercent: 95)
    )

    func testOffByDefaultAndSwitchedInSettings() throws {
        let fixture = JunkFixture()
        let model = try fixture.makeModel()
        XCTAssertFalse(model.settings.showsMenuBarItem)

        model.settings.setShowsMenuBarItem(true)

        XCTAssertTrue(model.settings.showsMenuBarItem)
        XCTAssertTrue(fixture.preferences.showsMenuBarItem)
    }

    func testTheReadingsComeFromTheSystem() async throws {
        let fixture = JunkFixture(trashSize: 2_048, health: StubHealth(Self.health), cpuLoad: StubCPULoad(12.5))
        let model = try fixture.makeModel()

        await model.menuBar.refresh()

        XCTAssertEqual(model.menuBar.cpuPercent, 12.5)
        XCTAssertEqual(model.performance.health, Self.health)
        XCTAssertEqual(model.trash.trashSize, 2_048)
    }

    func testOpenTrashOnlyOpensIt() throws {
        let fixture = JunkFixture()
        let model = try fixture.makeModel()
        model.trash.openTrash()
        XCTAssertEqual(fixture.trashOpener.openCount, 1)
        XCTAssertEqual(fixture.trash.calls.moved, [])
    }

    func testNetworkThroughputIsReadAndPackedIntoTheAgentStatus() async throws {
        let fixture = JunkFixture(
            trashSize: 2_048, health: StubHealth(Self.health),
            cpuLoad: StubCPULoad(12.5), networkActivity: StubNetworkSampler(rates: [42_000])
        )
        let model = try fixture.makeModel()

        await model.menuBar.refresh()

        XCTAssertEqual(model.menuBar.networkBytesPerSecond, 42_000)
        let status = model.agentStatus()
        XCTAssertEqual(status.networkBytesPerSecond, 42_000)
        XCTAssertEqual(status.cpuPercent, 12.5)
        XCTAssertEqual(status.ramUsedBytes, 8)
        XCTAssertEqual(status.freeDiskBytes, 400)
        XCTAssertEqual(status.batteryPercent, 64)
        XCTAssertEqual(status.trashBytes, 2_048)
        XCTAssertTrue(status.appRunning)
    }

    func testTheAgentStartsAtLoginOnlyWhenTurnedOnAndThroughThePort() throws {
        let registrar = StubAgentLoginItem()
        let fixture = JunkFixture(agentLoginItem: registrar)
        let model = try fixture.makeModel()
        XCTAssertFalse(model.settings.agentStartsAtLogin)
        XCTAssertFalse(registrar.isRegistered)

        model.settings.setAgentStartsAtLogin(true)

        XCTAssertTrue(model.settings.agentStartsAtLogin)
        XCTAssertTrue(fixture.preferences.agentStartsAtLogin)
        XCTAssertTrue(registrar.isRegistered, "activation goes through the port (SMAppService in production)")
        XCTAssertTrue(fixture.audit.recorded.contains {
            $0.type == .settingsChanged && $0.details["setting"] == "agentStartsAtLogin"
        })

    }

    /// macOS writes the menu bar item's state back on its own; only a real change is one (SPEC-014).
    func testSettingTheMenuBarItemToWhatItIsIsNotLogged() throws {
        let fixture = JunkFixture()
        let model = try fixture.makeModel()
        let shown = model.settings.showsMenuBarItem

        model.settings.setShowsMenuBarItem(shown)
        XCTAssertFalse(fixture.audit.recorded.contains { $0.type == .settingsChanged })

        model.settings.setShowsMenuBarItem(!shown)
        model.settings.setShowsMenuBarItem(!shown)
        XCTAssertEqual(
            fixture.audit.recorded.filter { $0.type == .settingsChanged }.map(\.details),
            [["setting": "menuBarItem", "value": "\(!shown)"]]
        )
    }

    func testAFailedRegistrationIsShownAndTheSwitchStaysOff() throws {
        let fixture = JunkFixture(agentLoginItem: StubAgentLoginItem(error: CocoaError(.fileWriteUnknown)))
        let model = try fixture.makeModel()

        model.settings.setAgentStartsAtLogin(true)

        XCTAssertNotNil(model.settings.agentLoginItemError)
        XCTAssertFalse(model.settings.agentStartsAtLogin)
        XCTAssertFalse(fixture.preferences.agentStartsAtLogin)
    }

    func testARegistrationThatNeedsApprovalStaysOnAndSaysWhere() throws {
        let fixture = JunkFixture(agentLoginItem: StubAgentLoginItem(error: AgentLoginItemError.needsApproval))
        let model = try fixture.makeModel()

        model.settings.setAgentStartsAtLogin(true)

        XCTAssertTrue(model.settings.agentStartsAtLogin)
        XCTAssertTrue(try XCTUnwrap(model.settings.agentLoginItemError).contains("MacGlanz"))
    }

    func testAManagedSettingRegistersTheAgentAndThePersonCannotChangeIt() throws {
        let registrar = StubAgentLoginItem()
        let model = try JunkFixture(
            managed: ManagedConfig(agentStartsAtLogin: true), agentLoginItem: registrar
        ).makeModel()

        model.settings.applyManagedAgentSetting()
        XCTAssertTrue(registrar.isRegistered)

        model.settings.setAgentStartsAtLogin(false)
        XCTAssertTrue(registrar.isRegistered)
        XCTAssertTrue(model.settings.agentStartsAtLogin)
    }

    func testWithoutAManagedSettingNothingIsRegisteredSilently() throws {
        let registrar = StubAgentLoginItem()
        let fixture = JunkFixture(agentLoginItem: registrar)
        fixture.preferences.setAgentStartsAtLogin(true)
        let model = try fixture.makeModel()

        model.settings.applyManagedAgentSetting()

        XCTAssertFalse(registrar.isRegistered, "REQ-MBA-05")
    }
}
