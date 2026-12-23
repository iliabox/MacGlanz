// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore
import TestingUtilities
import XCTest
@testable import MacGlanzUI

/// SPEC-008 REQ-PRF-04/05 through the UI model (owner decisions 2A, 3A): the heaviest processes;
/// a confirmed normal Quit only for regular apps; no "free RAM" action.
@MainActor
final class ProcessesTests: XCTestCase {
    private static let editor = RunningProcess(pid: 10, name: "Editor", cpuPercent: 80, memory: 2_000, canQuit: true)
    private static let indexer = RunningProcess(pid: 20, name: "mds_stores", cpuPercent: 120, memory: 500, canQuit: false)
    private static let browser = RunningProcess(pid: 30, name: "Browser", cpuPercent: 1, memory: 9_000, canQuit: true)

    private func fixture() -> JunkFixture {
        JunkFixture(processes: StubProcesses([Self.indexer, Self.editor, Self.browser]))
    }

    func testTopByProcessorAndByMemory() async throws {
        let model = try fixture().makeModel()

        await model.performance.refreshProcesses()

        XCTAssertEqual(model.performance.topProcessesByCPU.map(\.pid), [20, 10, 30])
        XCTAssertEqual(model.performance.topProcessesByMemory.map(\.pid), [30, 10, 20])
    }

    func testQuittingAsksFirstAndUsesANormalQuit() async throws {
        let fixture = fixture()
        let model = try fixture.makeModel()
        await model.performance.refreshProcesses()

        model.performance.requestQuitProcess(Self.editor)
        XCTAssertEqual(model.pendingConfirmation?.kind, .quitProcess(pid: 10))
        XCTAssertEqual(fixture.appQuitter.quitPIDs, [], "asking quits nothing")
        if let pending = model.pendingConfirmation { model.confirm(pending) }

        XCTAssertEqual(fixture.appQuitter.quitPIDs, [10])
    }

    func testBackgroundAndSystemProcessesAreNeverQuit() async throws {
        let fixture = fixture()
        let model = try fixture.makeModel()
        await model.performance.refreshProcesses()

        model.performance.requestQuitProcess(Self.indexer)
        XCTAssertNil(model.pendingConfirmation)
        model.performance.quitProcess(pid: 20)

        XCTAssertEqual(fixture.appQuitter.quitPIDs, [])
    }
}
