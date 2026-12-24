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
        let paths = [Self.atlas.path, Self.lumen.path, Self.caches.path, Self.prefs.path]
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
        await model.applications.loadApps()
        model.applications.selectedAppID = Self.atlas.id
        await model.applications.loadSelectedAppLeftovers()
        return (model, fixture)
    }

    private func moved(_ fixture: JunkFixture) -> [String] {
        fixture.trash.calls.moved.map { PathMath.path(of: $0) }.sorted()
    }

    func testTheRealAppShowsInstalledAppsNotSamples() async throws {
        let fixture = fixture()
        let model = try fixture.makeModel()
        XCTAssertEqual(model.applications.apps, [])

        await model.applications.loadApps()

        XCTAssertEqual(model.applications.apps.map(\.name), ["Atlas", "Lumen", "Pages", "Safari"])
        let atlas = model.applications.apps[0]
        XCTAssertEqual(atlas.version, "2.0")
        XCTAssertEqual(atlas.size, 4_000)
        XCTAssertTrue(atlas.isUnused, "not opened for 180 days or more")
        XCTAssertFalse(model.applications.apps[1].isUnused)
        XCTAssertFalse(model.applications.apps[2].isUnused, "an unknown last use is not counted as unused")
        XCTAssertEqual(model.applications.apps.map(\.isReadOnly), [false, false, true, true])
        XCTAssertEqual(model.applications.unusedAppsCount, 1)
    }

    func testLeftoversAreListedAndAllChecked() async throws {
        let (model, _) = try await loaded()

        XCTAssertEqual(model.applications.selectedAppLeftovers.map(\.id), [Self.caches.id, Self.prefs.id])
        XCTAssertTrue(model.applications.isLeftoverChecked(Self.caches))
        XCTAssertEqual(model.applications.uninstallSize, 4_000 + 300 + 20)
    }

    func testAnotherAppsLeftoversAreNeverUninstalledWithTheNewSelection() async throws {
        let (model, fixture) = try await loaded()

        // Lumen is picked and Uninstall is pressed before its leftovers have loaded.
        model.applications.selectedAppID = Self.lumen.id

        XCTAssertEqual(model.applications.selectedAppLeftovers, [])
        XCTAssertEqual(model.applications.uninstallSize, 3_000)
        await model.applications.uninstallSelectedApp()
        XCTAssertEqual(moved(fixture), [PathMath.path(of: Self.lumen.path)])
    }

    func testUninstallAsksFirstThenMovesTheAppAndCheckedLeftoversTogether() async throws {
        let (model, fixture) = try await loaded()
        model.applications.toggleLeftover(Self.prefs)
        XCTAssertEqual(model.applications.uninstallSize, 4_300)

        model.applications.requestUninstall()
        XCTAssertEqual(model.pendingConfirmation?.kind, .uninstall(appID: Self.atlas.id))
        XCTAssertEqual(model.pendingConfirmation?.isDestructive, true)
        XCTAssertTrue(model.pendingConfirmation?.title.contains("Atlas") ?? false)
        XCTAssertEqual(moved(fixture), [], "asking moves nothing")
        await model.applications.uninstallSelectedApp()

        XCTAssertEqual(moved(fixture), ["/Applications/Atlas.app", "/Users/test/Library/Caches/com.example.Atlas"])
        XCTAssertEqual(try fixture.history.operations().count, 1, "one operation, one Undo")
        XCTAssertFalse(model.applications.apps.contains { $0.id == Self.atlas.id })
        guard case .finished = model.cleanPhase else { return XCTFail("expected the result banner with Undo") }
    }

    func testAppleAndSystemAppsAreReadOnly() async throws {
        let (model, fixture) = try await loaded()
        for app in [Self.pages, Self.safari] {
            model.applications.selectedAppID = app.id
            await model.applications.loadSelectedAppLeftovers()
            XCTAssertFalse(model.applications.canUninstallSelectedApp)
            model.applications.requestUninstall()
            XCTAssertNil(model.pendingConfirmation)
            await model.applications.uninstallSelectedApp()
        }
        XCTAssertEqual(moved(fixture), [])
    }

    func testARunningAppMustBeQuitFirst() async throws {
        let (model, fixture) = try await loaded(running: [Self.atlas.bundleID])

        XCTAssertTrue(model.applications.isSelectedAppRunning)
        XCTAssertFalse(model.applications.canUninstallSelectedApp)
        model.applications.requestUninstall()
        XCTAssertNil(model.pendingConfirmation)

        model.applications.quitSelectedApp()
        XCTAssertEqual(fixture.runningApps.quitRequests, [Self.atlas.bundleID])
        fixture.runningApps.setRunning([])
        XCTAssertTrue(model.applications.canUninstallSelectedApp)
    }

    func testUndoPutsEverythingBackAndListsTheAppAgain() async throws {
        let (model, fixture) = try await loaded()
        await model.applications.uninstallSelectedApp()

        await model.undoLastClean()

        XCTAssertEqual(fixture.trash.calls.restored.count, 3)
        XCTAssertTrue(model.applications.apps.contains { $0.id == Self.atlas.id })
    }

    func testInDryRunModeItOnlyChecks() async throws {
        let (model, fixture) = try await loaded(dryRun: true)

        model.applications.requestUninstall()
        XCTAssertNil(model.pendingConfirmation)
        await model.applications.uninstallSelectedApp()

        XCTAssertEqual(moved(fixture), [])
        XCTAssertTrue(model.applications.apps.contains { $0.id == Self.atlas.id })
    }

    func testWithoutASelectedAppThereAreNoLeftovers() async throws {
        let fixture = fixture()
        let model = try fixture.makeModel()
        await model.applications.loadApps()
        model.applications.selectedAppID = nil

        await model.applications.loadSelectedAppLeftovers()

        XCTAssertEqual(model.applications.selectedAppLeftovers, [])
    }

    func testALeftoverCanBeUncheckedAndCheckedAgain() async throws {
        let (model, _) = try await loaded()

        model.applications.toggleLeftover(Self.prefs)
        XCTAssertFalse(model.applications.isLeftoverChecked(Self.prefs))

        model.applications.toggleLeftover(Self.prefs)
        XCTAssertTrue(model.applications.isLeftoverChecked(Self.prefs))
    }
}

/// What may belong to something else is listed with its reason and left unchecked.
@MainActor
final class SharedLeftoverTests: XCTestCase {
    private static let atlas = AppInfo(
        bundleID: "com.example.Atlas", name: "Atlas", path: URL(filePath: "/Applications/Atlas.app"), size: 4_000
    )
    private static let caches = Leftover(path: URL(filePath: "/Users/test/Library/Caches/com.example.Atlas"), size: 300)
    private static let logs = Leftover(path: URL(filePath: "/Users/test/Library/Logs/Atlas"), size: 20, match: .name)

    private func selected(with others: [AppInfo]) async throws -> (AppModel, JunkFixture) {
        let paths = [Self.atlas.path, Self.caches.path, Self.logs.path]
        let fixture = JunkFixture(
            items: paths.map { ScanItem(path: $0, size: 1, category: .appLeftovers) },
            appIndex: StubAppIndex([Self.atlas] + others),
            leftoverLocator: StubLeftoverLocator([Self.atlas.id: [Self.caches, Self.logs]])
        )
        let model = try fixture.makeModel()
        await model.applications.loadApps()
        model.applications.selectedAppID = Self.atlas.id
        await model.applications.loadSelectedAppLeftovers()
        return (model, fixture)
    }

    private func checked(_ model: AppModel) -> [Bool] {
        model.applications.selectedAppLeftovers.map { model.applications.isLeftoverChecked($0) }
    }

    private func moved(_ fixture: JunkFixture) -> [String] {
        fixture.trash.calls.moved.map { PathMath.path(of: $0) }.sorted()
    }

    func testWhatOnlyTheNameMatchedIsListedButNotChecked() async throws {
        let (model, fixture) = try await selected(with: [])

        XCTAssertEqual(model.applications.selectedAppLeftovers.map(\.id), [Self.caches.id, Self.logs.id])
        XCTAssertEqual(checked(model), [true, false])
        await model.applications.uninstallSelectedApp()
        XCTAssertEqual(moved(fixture), ["/Applications/Atlas.app", "/Users/test/Library/Caches/com.example.Atlas"])
    }

    func testASecondCopyOfTheAppKeepsTheSharedFiles() async throws {
        let copy = AppInfo(bundleID: "com.example.Atlas", name: "Atlas", path: URL(filePath: "/Applications/Atlas 2.app"))
        let (model, fixture) = try await selected(with: [copy])

        XCTAssertEqual(model.applications.selectedAppLeftovers.map(\.sharedWith), [copy.path, copy.path])
        XCTAssertEqual(checked(model), [false, false])
        await model.applications.uninstallSelectedApp()
        XCTAssertEqual(moved(fixture), ["/Applications/Atlas.app"])
    }

    func testAnotherAppWithTheSameNameKeepsWhatIsNamedAfterIt() async throws {
        let namesake = AppInfo(bundleID: "org.other.Atlas", name: "Atlas", path: URL(filePath: "/Applications/Other/Atlas.app"))
        let (model, _) = try await selected(with: [namesake])

        XCTAssertEqual(model.applications.selectedAppLeftovers.map(\.sharedWith), [nil, namesake.path])
        XCTAssertEqual(checked(model), [true, false])
    }

    func testAnUncheckedLeftoverCanBeChosen() async throws {
        let (model, fixture) = try await selected(with: [])

        model.applications.toggleLeftover(model.applications.selectedAppLeftovers[1])
        await model.applications.uninstallSelectedApp()

        XCTAssertEqual(moved(fixture).count, 3)
    }
}

@MainActor
final class SmartScanAppsTests: XCTestCase {
    /// The tile says the same threshold as the one the badge is given by.
    func testTheUnusedCaptionNamesTheThreshold() {
        let months = Int(ApplicationsModel.unusedAfter / 86_400) / 30

        XCTAssertTrue(ApplicationsModel.unusedCaption.contains("\(months)"), ApplicationsModel.unusedCaption)
    }

    func testAnAppIsUnusedFrom180DaysOn() async throws {
        let now = Date(timeIntervalSince1970: 2_000_000_000)
        let apps = [179, 180].map { days in
            AppInfo(
                bundleID: "com.example.Day\(days)", name: "Day\(days)", path: URL(filePath: "/Applications/Day\(days).app"),
                lastUsed: now - TimeInterval(days) * 86_400
            )
        }
        let model = try JunkFixture(now: now, appIndex: StubAppIndex(apps)).makeModel()

        await model.applications.loadApps()

        XCTAssertEqual(model.applications.apps.map(\.isUnused), [false, true])
    }

    func testSmartScanCountsUnusedApps() async throws {
        let old = AppInfo(
            bundleID: "com.example.Old", name: "Old", path: URL(filePath: "/Applications/Old.app"),
            lastUsed: Date(timeIntervalSince1970: 0)
        )
        let fixture = JunkFixture(now: Date(timeIntervalSince1970: 2_000_000_000), appIndex: StubAppIndex([old]))
        let model = try fixture.makeModel()

        await model.smartScan.scan()

        XCTAssertEqual(model.applications.apps.count, 1)
        XCTAssertEqual(model.applications.unusedAppsCount, 1)
    }
}
