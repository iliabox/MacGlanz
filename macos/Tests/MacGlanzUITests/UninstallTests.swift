// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore
import TestingUtilities
import XCTest
@testable import MacGlanzUI

/// SPEC-007 REQ-APP-01/02/03 through the UI model, with the owner's decisions: Apple and system
/// apps are read only; a running app must be quit first; every leftover is listed and checked and
/// any can be unchecked; the app and the checked leftovers go to the Trash in one operation.
@MainActor
final class UninstallTests: XCTestCase {
    private static let now = Date(timeIntervalSince1970: 2_000_000_000)
    private static let day: TimeInterval = 86_400

    private static let atlas = AppInfo(
        bundleID: "com.example.Atlas", name: "Atlas", path: URL(filePath: "/Applications/Atlas.app"), version: "2.0",
        size: 4_000, lastUsed: now - 200 * day
    )
    private static let lumen = AppInfo(
        bundleID: "com.example.Lumen", name: "Lumen", path: URL(filePath: "/Applications/Lumen.app"), version: "4",
        size: 3_000, lastUsed: now - 3 * day
    )
    private static let pages = AppInfo(
        bundleID: "com.apple.iWork.Pages", name: "Pages", path: URL(filePath: "/Applications/Pages.app"), size: 900
    )
    private static let safari = AppInfo(
        bundleID: "com.apple.Safari", name: "Safari", path: URL(filePath: "/System/Applications/Safari.app"), size: 800
    )
    private static let caches = Leftover(path: URL(filePath: "/Users/test/Library/Caches/com.example.Atlas"), size: 300)
    private static let prefs = Leftover(path: URL(filePath: "/Users/test/Library/Preferences/com.example.Atlas.plist"), size: 20)

    private func fixture(running: Set<String> = [], dryRun: Bool = false) -> JunkFixture {
        let paths = [Self.atlas.path, Self.caches.path, Self.prefs.path]
        return JunkFixture(
            items: paths.map { ScanItem(path: $0, size: 1, category: .appLeftovers) }, now: Self.now,
            preferences: InMemoryPreferencesStore(dryRun: dryRun),
            appIndex: StubAppIndex([Self.atlas, Self.lumen, Self.pages, Self.safari]),
            leftoverLocator: StubLeftoverLocator([Self.atlas.id: [Self.caches, Self.prefs]]),
            runningApps: SpyRunningApps(running: running)
        )
    }

    private func loaded(running: Set<String> = [], dryRun: Bool = false) async throws -> (AppModel, JunkFixture) {
        let fixture = fixture(running: running, dryRun: dryRun)
        let model = try fixture.makeModel()
        await model.loadApps()
        model.selectedAppID = Self.atlas.id
        await model.loadSelectedAppLeftovers()
        return (model, fixture)
    }

    private func moved(_ fixture: JunkFixture) -> [String] {
        fixture.trash.calls.moved.map { PathMath.path(of: $0) }.sorted()
    }

    func testTheRealAppShowsInstalledAppsNotSamples() async throws {
        let fixture = fixture()
        let model = try fixture.makeModel()
        XCTAssertEqual(model.apps, [])

        await model.loadApps()

        XCTAssertEqual(model.apps.map(\.name), ["Atlas", "Lumen", "Pages", "Safari"])
        let atlas = model.apps[0]
        XCTAssertEqual(atlas.version, "2.0")
        XCTAssertEqual(atlas.size, 4_000)
        XCTAssertTrue(atlas.isUnused, "not opened for 180 days or more")
        XCTAssertFalse(model.apps[1].isUnused)
        XCTAssertFalse(model.apps[2].isUnused, "an unknown last use is not counted as unused")
        XCTAssertEqual(model.apps.map(\.isReadOnly), [false, false, true, true])
        XCTAssertEqual(model.unusedAppsCount, 1)
    }

    func testLeftoversAreListedAndAllChecked() async throws {
        let (model, _) = try await loaded()

        XCTAssertEqual(model.selectedAppLeftovers.map(\.id), [Self.caches.id, Self.prefs.id])
        XCTAssertTrue(model.isLeftoverChecked(Self.caches))
        XCTAssertEqual(model.uninstallSize, 4_000 + 300 + 20)
    }

    func testUninstallAsksFirstThenMovesTheAppAndCheckedLeftoversTogether() async throws {
        let (model, fixture) = try await loaded()
        model.toggleLeftover(Self.prefs)
        XCTAssertEqual(model.uninstallSize, 4_300)

        model.requestUninstall()
        XCTAssertEqual(model.pendingConfirmation?.kind, .uninstall(appID: Self.atlas.id))
        XCTAssertEqual(model.pendingConfirmation?.isDestructive, true)
        XCTAssertTrue(model.pendingConfirmation?.title.contains("Atlas") ?? false)
        XCTAssertEqual(moved(fixture), [], "asking moves nothing")
        await model.uninstallSelectedApp()

        XCTAssertEqual(moved(fixture), ["/Applications/Atlas.app", "/Users/test/Library/Caches/com.example.Atlas"])
        XCTAssertEqual(try fixture.history.operations().count, 1, "one operation, one Undo")
        XCTAssertFalse(model.apps.contains { $0.id == Self.atlas.id })
        guard case .finished = model.cleanPhase else { return XCTFail("expected the result banner with Undo") }
    }

    func testAppleAndSystemAppsAreReadOnly() async throws {
        let (model, fixture) = try await loaded()
        for app in [Self.pages, Self.safari] {
            model.selectedAppID = app.id
            await model.loadSelectedAppLeftovers()
            XCTAssertFalse(model.canUninstallSelectedApp)
            model.requestUninstall()
            XCTAssertNil(model.pendingConfirmation)
            await model.uninstallSelectedApp()
        }
        XCTAssertEqual(moved(fixture), [])
    }

    func testARunningAppMustBeQuitFirst() async throws {
        let (model, fixture) = try await loaded(running: [Self.atlas.bundleID])

        XCTAssertTrue(model.isSelectedAppRunning)
        XCTAssertFalse(model.canUninstallSelectedApp)
        model.requestUninstall()
        XCTAssertNil(model.pendingConfirmation)

        model.quitSelectedApp()
        XCTAssertEqual(fixture.runningApps.quitRequests, [Self.atlas.bundleID])
        fixture.runningApps.setRunning([])
        XCTAssertTrue(model.canUninstallSelectedApp)
    }

    func testUndoPutsEverythingBackAndListsTheAppAgain() async throws {
        let (model, fixture) = try await loaded()
        await model.uninstallSelectedApp()

        await model.undoLastClean()

        XCTAssertEqual(fixture.trash.calls.restored.count, 3)
        XCTAssertTrue(model.apps.contains { $0.id == Self.atlas.id })
    }

    func testInDryRunModeItOnlyChecks() async throws {
        let (model, fixture) = try await loaded(dryRun: true)

        model.requestUninstall()
        XCTAssertNil(model.pendingConfirmation)
        await model.uninstallSelectedApp()

        XCTAssertEqual(moved(fixture), [])
        XCTAssertTrue(model.apps.contains { $0.id == Self.atlas.id })
    }

    func testWithoutASelectedAppThereAreNoLeftovers() async throws {
        let fixture = fixture()
        let model = try fixture.makeModel()
        await model.loadApps()
        model.selectedAppID = nil

        await model.loadSelectedAppLeftovers()

        XCTAssertEqual(model.selectedAppLeftovers, [])
    }

    func testALeftoverCanBeUncheckedAndCheckedAgain() async throws {
        let (model, _) = try await loaded()

        model.toggleLeftover(Self.prefs)
        XCTAssertFalse(model.isLeftoverChecked(Self.prefs))

        model.toggleLeftover(Self.prefs)
        XCTAssertTrue(model.isLeftoverChecked(Self.prefs))
    }
}

@MainActor
final class SmartScanAppsTests: XCTestCase {
    func testSmartScanCountsUnusedApps() async throws {
        let old = AppInfo(
            bundleID: "com.example.Old", name: "Old", path: URL(filePath: "/Applications/Old.app"),
            lastUsed: Date(timeIntervalSince1970: 0)
        )
        let fixture = JunkFixture(now: Date(timeIntervalSince1970: 2_000_000_000), appIndex: StubAppIndex([old]))
        let model = try fixture.makeModel()

        await model.scan()

        XCTAssertEqual(model.apps.count, 1)
        XCTAssertEqual(model.unusedAppsCount, 1)
    }
}
