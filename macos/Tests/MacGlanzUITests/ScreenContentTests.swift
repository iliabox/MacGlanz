// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import AppKit
import MacGlanzCore
import SwiftUI
import TestingUtilities
import XCTest
@testable import MacGlanzUI

/// SPEC-024 REQ-SOL-09: every screen draws what its model holds. Each screen is rendered offscreen
/// for an empty and for a filled model; the pictures must differ, so a screen wired to the wrong
/// state after the model is split fails here. No pixel goldens: the same model is also rendered
/// twice to show the picture is stable, or a difference would prove nothing.
@MainActor
final class ScreenContentTests: XCTestCase {
    private func pixels(_ view: some View, _ model: AppModel) throws -> Data {
        let host = NSHostingView(
            rootView: view.appModels(model).environment(\.colorScheme, .light)
                .frame(width: 900, height: 700).background(Color(nsColor: .windowBackgroundColor))
        )
        host.appearance = NSAppearance(named: .aqua)
        host.frame = CGRect(x: 0, y: 0, width: 900, height: 700)
        // A list draws its rows only inside a window, after the run loop has turned; the window is
        // never shown.
        let window = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        defer { window.close() }
        host.layoutSubtreeIfNeeded()
        RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.2))
        host.layoutSubtreeIfNeeded()
        let rep = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: rep)
        return try XCTUnwrap(rep.representation(using: .png, properties: [:]))
    }

    private func assertShows(
        _ view: some View, empty: AppModel, filled: AppModel, file: StaticString = #filePath, line: UInt = #line
    ) throws {
        let before = try pixels(view, empty)
        XCTAssertEqual(before, try pixels(view, empty), "the empty screen is not stable", file: file, line: line)
        XCTAssertNotEqual(before, try pixels(view, filled), "the screen does not show the model", file: file, line: line)
    }

    private func leftover(_ path: String, _ size: Int64) -> Leftover {
        Leftover(path: URL(filePath: path), size: size)
    }

    // MARK: - Cleaning and files

    func testCleanupShowsTheScanResult() async throws {
        let empty = try JunkFixture(items: []).makeModel()
        let filled = try JunkFixture().makeModel()
        await filled.smartScan.scan()

        try assertShows(CleanupView(), empty: empty, filled: filled)
        try assertShows(SmartScanView(), empty: empty, filled: filled)
    }

    func testLargeFilesShowsTheFiles() async throws {
        let video = ScanItem(path: URL(filePath: "/Users/test/Movies/old.mov"), size: 900, category: .largeOldFiles)
        let empty = try JunkFixture(items: []).makeModel()
        let filled = try JunkFixture(items: [video]).makeModel()
        await filled.smartScan.scan()

        try assertShows(LargeFilesView(), empty: empty, filled: filled)
    }

    func testHistoryShowsPastCleans() async throws {
        let empty = try JunkFixture().makeModel()
        let filled = try JunkFixture().makeModel()
        await filled.smartScan.scan()
        await filled.cleanup.cleanSelectedJunk()

        try assertShows(HistoryScreen(), empty: empty, filled: filled)
    }

    func testDuplicatesShowsTheGroups() async throws {
        let group = DuplicateGroup(
            hash: "p", size: 1_000, original: URL(filePath: "/Users/test/a/photo.jpg"),
            copies: [URL(filePath: "/Users/test/b/photo.jpg")]
        )
        let finder = { StubDuplicateFinder(DuplicateResult(groups: [group], warnings: [])) }
        let empty = try JunkFixture(duplicateFinder: finder()).makeModel()
        let filled = try JunkFixture(duplicateFinder: finder()).makeModel()
        await filled.duplicates.findDuplicates()

        try assertShows(DuplicatesView(), empty: empty, filled: filled)
    }

    func testSpaceMapShowsTheMap() async throws {
        let movie = SpaceNode(path: URL(filePath: "/Users/test/movie.mov"), size: 800, kind: .file, isProtected: false)
        let root = SpaceNode(
            path: URL(filePath: "/Users/test", directoryHint: .isDirectory), size: 800, kind: .directory,
            isProtected: true, children: [movie]
        )
        let builder = { StubSpaceMapBuilder([SpaceMap(root: root, warnings: [])]) }
        let empty = try JunkFixture(spaceMapBuilder: builder()).makeModel()
        let filled = try JunkFixture(spaceMapBuilder: builder()).makeModel()
        await filled.storageMap.buildSpaceMap()

        try assertShows(SpaceMapView(), empty: empty, filled: filled)
    }

    // MARK: - Applications

    func testApplicationsShowsTheApps() async throws {
        let atlas = AppInfo(
            bundleID: "com.example.Atlas", name: "Atlas", path: URL(filePath: "/Applications/Atlas.app"), version: "2.0",
            size: 4_000
        )
        let empty = try JunkFixture().makeModel()
        await empty.applications.loadApps()
        let filled = try JunkFixture(appIndex: StubAppIndex([atlas])).makeModel()
        await filled.applications.loadApps()

        try assertShows(ApplicationsView(), empty: empty, filled: filled)
    }

    func testOrphansShowsTheLeftovers() async throws {
        let gone = Orphan(bundleID: "com.gone.Editor", leftovers: [leftover("/Users/test/Library/Caches/com.gone.Editor", 100)])
        let empty = try JunkFixture().makeModel()
        await empty.orphans.findOrphans()
        let filled = try JunkFixture(orphanFinder: StubOrphanFinder([gone])).makeModel()
        await filled.orphans.findOrphans()

        try assertShows(OrphansView(), empty: empty, filled: filled)
    }

    func testLoginItemsShowsTheItems() async throws {
        let sync = LoginItem(
            label: "com.example.sync", program: "/opt/sync", startsAtLogin: true, scope: .currentUser,
            plist: URL(filePath: "/Users/test/Library/LaunchAgents/com.example.sync.plist")
        )
        let empty = try JunkFixture().makeModel()
        let filled = try JunkFixture(loginItems: StubLoginItems([sync])).makeModel()
        await filled.loginItems.loadLoginItems()

        try assertShows(LoginItemsView(), empty: empty, filled: filled)
    }

    // MARK: - Performance, privacy, cloud

    func testHealthShowsTheReadings() async throws {
        let status = HealthStatus(
            osVersion: "26.2", disk: DiskCapacity(total: 1_000, available: 100),
            memory: MemoryStatus(total: 16, used: 12, pressure: .warning), battery: nil
        )
        let empty = try JunkFixture().makeModel()
        await empty.performance.refreshHealth()
        let filled = try JunkFixture(health: StubHealth(status)).makeModel()
        await filled.performance.refreshHealth()

        try assertShows(HealthView(), empty: empty, filled: filled)
    }

    func testMaintenanceShowsTheResult() async throws {
        let empty = try JunkFixture().makeModel()
        let filled = try JunkFixture().makeModel()
        let task = try XCTUnwrap(MaintenanceTaskID.allCases.first(where: \.runsInMacGlanz))
        await filled.performance.runMaintenance(task)

        try assertShows(MaintenanceView(), empty: empty, filled: filled)
    }

    func testProcessesShowsTheProcesses() async throws {
        let editor = RunningProcess(pid: 10, name: "Editor", cpuPercent: 80, memory: 2_000, canQuit: true)
        let empty = try JunkFixture().makeModel()
        let filled = try JunkFixture(processes: StubProcesses([editor])).makeModel()
        await filled.performance.refreshProcesses()

        try assertShows(ProcessesView(), empty: empty, filled: filled)
    }

    func testBrowserDataShowsTheBrowsers() async throws {
        let chrome = BrowserData(browser: .chrome, items: [
            BrowserDataItem(kind: .cache, files: [leftover("/Users/test/Library/Caches/Google/Chrome", 100)])
        ])
        let empty = try JunkFixture().makeModel()
        await empty.privacy.loadBrowserData()
        let filled = try JunkFixture(browserData: StubBrowserData([chrome])).makeModel()
        await filled.privacy.loadBrowserData()

        try assertShows(BrowserDataView(), empty: empty, filled: filled)
    }

    func testRecentItemsShowsAFailure() throws {
        let empty = try JunkFixture().makeModel()
        let filled = try JunkFixture(recentItems: StubRecentItemsClearer(fail: true)).makeModel()
        filled.privacy.clearRecentItems()

        try assertShows(RecentItemsView(), empty: empty, filled: filled)
    }

    func testPermissionsShowsTheAudit() async throws {
        let audit = PermissionAudit(grants: [], isComplete: false) // the default stub reports a complete audit
        let empty = try JunkFixture().makeModel()
        await empty.privacy.loadPermissions()
        let filled = try JunkFixture(permissions: StubPermissions(audit)).makeModel()
        await filled.privacy.loadPermissions()

        try assertShows(PermissionsView(), empty: empty, filled: filled)
    }

    func testCloudStorageShowsTheReport() async throws {
        let report = CloudStorageReport(folders: [CloudFolderReport(
            provider: "iCloud Drive", path: "/Users/test/Library/Mobile Documents", localBytes: 3_000,
            onlineOnlyBytes: 5_000, fileCount: 3, reclaimableBytes: 3_000, subfolders: [], evictableItems: []
        )])
        let empty = try JunkFixture(cloudAnalyzer: StubCloudAnalyzer(report)).makeModel()
        let filled = try JunkFixture(cloudAnalyzer: StubCloudAnalyzer(report)).makeModel()
        await filled.cloud.runCloudStorageAnalysis()

        try assertShows(CloudStorageView(), empty: empty, filled: filled)
    }

    // MARK: - Activity, changes, settings, menu bar

    func testActivityShowsTheEvents() async throws {
        let fixture = JunkFixture()
        fixture.audit.append(AuditEvent(time: Date(timeIntervalSince1970: 0), type: .undo, actor: .user))
        let empty = try JunkFixture().makeModel()
        let filled = try fixture.makeModel()
        await filled.activityLog.loadActivity()

        try assertShows(ActivityView(), empty: empty, filled: filled)
    }

    func testChangesShowsTheDifference() async throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let older = DiskSnapshot(takenAt: now - 86_400, entries: [])
        let newer = DiskSnapshot(takenAt: now, entries: [PathSize(path: "/Users/test/Downloads/big.dmg", size: 5_000)])
        let empty = try JunkFixture(snapshotStore: InMemorySnapshotStore()).makeModel()
        await empty.diskHistory.loadDiskHistory()
        let filled = try JunkFixture(snapshotStore: InMemorySnapshotStore([newer, older])).makeModel()
        await filled.diskHistory.loadDiskHistory()

        try assertShows(ChangesView(), empty: empty, filled: filled)
    }

    /// SPEC-023: the App Store edition draws the cloud folders without the evict button.
    func testCloudStorageDiffersByEdition() async throws {
        let model = try JunkFixture(cloudAnalyzer: OneFolderAnalyzer()).makeModel()
        await model.cloud.runCloudStorageAnalysis()

        let direct = try pixels(CloudStorageView(edition: EditionFeatures(isMAS: false)), model)
        let appStore = try pixels(CloudStorageView(edition: EditionFeatures(isMAS: true)), model)
        XCTAssertNotEqual(direct, appStore)
    }

    private struct OneFolderAnalyzer: CloudStorageAnalyzing {
        func analyze(home: URL) async -> CloudStorageReport {
            CloudStorageReport(folders: [CloudFolderReport(
                provider: "iCloud Drive", path: "/Users/test/Cloud",
                localBytes: 3_000, onlineOnlyBytes: 0, fileCount: 1, reclaimableBytes: 3_000, subfolders: [],
                evictableItems: [CloudItem(path: "/Users/test/Cloud/a.pdf", size: 3_000, onlineOnly: false)]
            )])
        }
    }

    func testSettingsShowsTheSwitches() throws {
        let empty = try JunkFixture().makeModel()
        let filled = try JunkFixture().makeModel()
        filled.settings.setDryRun(true)
        filled.settings.setAllowsShredding(true)

        try assertShows(SettingsView(), empty: empty, filled: filled)
    }

    func testMenuBarShowsAnAgentRequest() async throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let fixture = JunkFixture(now: now)
        try fixture.approvals.publish(PendingAgentRequest(
            code: "GLZ-AAAA", action: .clean, summary: "s", itemCount: 2, totalBytes: 4_000, requestedAt: now
        ))
        let empty = try JunkFixture(now: now).makeModel()
        let filled = try fixture.makeModel()
        await filled.agentRequests.refreshAgentApproval()

        try assertShows(MenuBarContent(showMainWindow: { false }, quitApp: {}), empty: empty, filled: filled)
    }
}

private final class StubCloudAnalyzer: CloudStorageAnalyzing {
    private let report: CloudStorageReport
    init(_ report: CloudStorageReport) { self.report = report }
    func analyze(home: URL) async -> CloudStorageReport { report }
}
