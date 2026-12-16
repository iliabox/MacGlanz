// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore
import TestingUtilities
import XCTest
@testable import MacGlanzUI

/// SPEC-007 REQ-APP-06 through the UI model (owner decision 5A): a manual Check for Updates over
/// the installed apps; newer versions are listed with Open App. Nothing is downloaded or installed.
@MainActor
final class UpdatesTests: XCTestCase {
    private static let atlas = AppInfo(bundleID: "com.example.Atlas", name: "Atlas", path: URL(filePath: "/Applications/Atlas.app"))
    private static let lumen = AppInfo(bundleID: "com.example.Lumen", name: "Lumen", path: URL(filePath: "/Applications/Lumen.app"))
    private static let update = AppUpdate(appPath: atlas.path, name: "Atlas", installedVersion: "2.0", newVersion: "2.1")

    private func fixture() -> JunkFixture {
        JunkFixture(
            appIndex: StubAppIndex([Self.atlas, Self.lumen]),
            updates: StubUpdateChecker(UpdateCheckResult(checked: 2, failed: 0, updates: [Self.update]))
        )
    }

    func testNothingIsCheckedUntilAsked() async throws {
        let fixture = fixture()
        let model = try fixture.makeModel()
        await model.loadApps()

        XCTAssertEqual(fixture.updates.checkedPaths, [])
        XCTAssertEqual(model.updateCheck, .idle)
    }

    func testCheckingLooksAtTheInstalledApps() async throws {
        let fixture = fixture()
        let model = try fixture.makeModel()

        await model.checkForUpdates()

        XCTAssertEqual(Set(fixture.updates.checkedPaths), [Self.atlas.path, Self.lumen.path])
        XCTAssertEqual(model.updateCheck, .done(UpdateCheckResult(checked: 2, failed: 0, updates: [Self.update])))
    }

    func testOpenAppOnlyOpensIt() async throws {
        let fixture = fixture()
        let model = try fixture.makeModel()
        await model.checkForUpdates()

        model.openApp(for: Self.update)

        XCTAssertEqual(fixture.appOpener.opened, [Self.atlas.path])
    }
}
