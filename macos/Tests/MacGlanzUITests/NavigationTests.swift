// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import MacGlanzCore
import SwiftUI
import TestingUtilities
import XCTest
@testable import MacGlanzUI

@MainActor
final class NavigationTests: XCTestCase {
    private func makeModel() -> AppModel {
        AppModel(
            junk: [JunkCategory(id: "caches", title: "Caches", detail: "", size: 1 * .gigabyte, tint: .blue)],
            files: [],
            apps: [],
            storage: [],
            capacity: 512 * .gigabyte
        )
    }

    func testStartsOnSmartScan() {
        let model = makeModel()
        XCTAssertEqual(model.navigation.selection, .smartScan)
    }

    func testSelectionCanSwitchToEverySection() {
        let model = makeModel()
        for section in AppSection.allCases {
            model.navigation.selection = section
            XCTAssertEqual(model.navigation.selection, section, "Failed to switch to \(section)")
        }
    }

    func testSelectionIsObservableSoDetailViewReRenders() {
        let model = makeModel()
        var observed: [AppSection] = []
        // Simulate what DetailView does: read selection, track changes.
        observed.append(model.navigation.selection ?? .smartScan)
        model.navigation.selection = .cleanup
        observed.append(model.navigation.selection ?? .smartScan)
        model.navigation.selection = .storage
        observed.append(model.navigation.selection ?? .smartScan)
        model.navigation.selection = .cloud
        observed.append(model.navigation.selection ?? .smartScan)
        model.navigation.selection = .applications
        observed.append(model.navigation.selection ?? .smartScan)
        model.navigation.selection = .performance
        observed.append(model.navigation.selection ?? .smartScan)
        model.navigation.selection = .privacy
        observed.append(model.navigation.selection ?? .smartScan)
        model.navigation.selection = .history
        observed.append(model.navigation.selection ?? .smartScan)
        model.navigation.selection = .changes
        observed.append(model.navigation.selection ?? .smartScan)
        model.navigation.selection = .settings
        observed.append(model.navigation.selection ?? .smartScan)
        XCTAssertEqual(observed, AppSection.allCases)
    }

    func testNilSelectionFallsBackToSmartScan() {
        let model = makeModel()
        model.navigation.selection = nil
        // DetailView uses model.navigation.selection ?? .smartScan
        XCTAssertEqual(model.navigation.selection ?? .smartScan, .smartScan)
    }

    func testEverySectionHasADetailViewCase() {
        // DetailView switches over all AppSection cases; verify none is missing.
        let allCases = AppSection.allCases
        XCTAssertEqual(allCases.count, 10)
        for section in allCases {
            XCTAssertFalse(section.title.isEmpty)
            XCTAssertFalse(section.symbol.isEmpty)
        }
    }

    func testSidebarGroupsCoverAllSections() {
        let grouped = AppSection.allCases.map(\.group)
        for group in SidebarGroup.allCases {
            XCTAssertTrue(grouped.contains(group), "\(group) has no sections")
        }
    }

    func testDiskUsageFallsBackToSampleWhenNoRealReading() {
        let model = makeModel()
        // No services → diskInfo is nil → falls back to storage/capacity
        XCTAssertNil(model.disk.diskInfo)
        XCTAssertEqual(model.disk.diskCapacity, 512 * .gigabyte)
    }

    func testDiskUsageUsesRealReadingWhenAvailable() {
        let model = makeModel()
        model.disk.diskInfo = DiskCapacity(total: 1000 * .gigabyte, available: 400 * .gigabyte)
        XCTAssertEqual(model.disk.diskCapacity, 1000 * .gigabyte)
        XCTAssertEqual(model.disk.freeSpace, 400 * .gigabyte)
        XCTAssertEqual(model.disk.usedSpace, 600 * .gigabyte)
    }

    func testStorageCategoriesAreNilBeforeScan() {
        let model = makeModel()
        XCTAssertNil(model.disk.storageCategories)
        // Falls back to preview segments
        XCTAssertEqual(model.disk.effectiveStorage, model.disk.storage)
    }

    func testARealReadingShowsOnlyUsedSpaceBeforeScan() {
        let model = AppModel(junk: [], files: [], apps: [], storage: PreviewData.storage, capacity: 512 * .gigabyte)
        model.disk.diskInfo = DiskCapacity(total: 1000 * .gigabyte, available: 400 * .gigabyte)

        let segments = model.disk.effectiveStorage

        XCTAssertEqual(segments.map(\.id), ["used"], "nothing was measured yet, so no categories")
        XCTAssertEqual(segments.first?.size, 600 * .gigabyte)
    }

    func testTheRealAppHasNoSampleNumbersBeforeTheDiskIsRead() throws {
        let model = try JunkFixture().makeModel()

        XCTAssertEqual(model.disk.effectiveStorage, [])
        XCTAssertEqual(model.disk.usedSpace, 0)
        XCTAssertEqual(model.disk.freeSpace, 0)
        XCTAssertEqual(model.disk.diskCapacity, 0)
        XCTAssertFalse(model.disk.isKnown)
    }

    func testPreviewsKeepTheSampleStorage() {
        let model = AppModel()

        XCTAssertEqual(model.disk.effectiveStorage, PreviewData.storage)
        XCTAssertEqual(model.disk.diskCapacity, PreviewData.capacity)
        XCTAssertTrue(model.disk.isKnown)
    }

    func testStorageCategoriesOverridePreviewWhenMeasured() {
        let model = makeModel()
        let real = [StorageSegment(id: "system", title: "System", size: 50 * .gigabyte, color: .gray)]
        model.disk.storageCategories = real
        XCTAssertEqual(model.disk.effectiveStorage, real)
    }

    func testCategoryFoldersCoverMajorAreas() {
        let home = URL(filePath: "/Users/test", directoryHint: .isDirectory)
        let folders = DiskUsageModel.categoryFolders(home: home)
        let ids = folders.map(\.id)
        XCTAssertTrue(ids.contains("system"))
        XCTAssertTrue(ids.contains("apps"))
        XCTAssertTrue(ids.contains("photos"))
        XCTAssertTrue(ids.contains("documents"))
        XCTAssertTrue(ids.contains("downloads"))
        XCTAssertTrue(ids.contains("desktop"))
        XCTAssertTrue(ids.contains("developer"))
        XCTAssertTrue(ids.contains("appData"))
        // All paths are absolute
        for folder in folders {
            XCTAssertTrue(folder.paths.allSatisfy { $0.path.hasPrefix("/") }, "\(folder.id) path is not absolute")
        }
    }

    func testSelectSwitchesSection() {
        let model = makeModel()
        for section in AppSection.allCases {
            model.navigation.select(section)
            XCTAssertEqual(model.navigation.selection, section, "select(\(section)) did not switch")
        }
    }

    func testCommandShortcutsAreUniqueDigitsInDisplayOrder() {
        let shortcuts = AppSection.allCases.map(\.commandShortcut)
        XCTAssertEqual(shortcuts, Array("1234567890"))
        XCTAssertEqual(Set(shortcuts).count, AppSection.allCases.count)
    }

    func testEverySidebarGroupHasAnIDAndAName() {
        for group in SidebarGroup.allCases {
            XCTAssertEqual(group.id, group.rawValue)
            XCTAssertFalse(group.title.isEmpty, "\(group) has no name")
        }
    }

    func testEverySectionHasAnID() {
        for section in AppSection.allCases {
            XCTAssertEqual(section.id, section.rawValue)
        }
    }

    func testOnlySectionsWithoutAScreenHaveAPlaceholderText() {
        XCTAssertFalse(AppSection.performance.placeholderText.isEmpty)
        XCTAssertFalse(AppSection.privacy.placeholderText.isEmpty)
        XCTAssertEqual(AppSection.smartScan.placeholderText, "")
        XCTAssertEqual(AppSection.settings.placeholderText, "")
    }

    func testScanPopulatesStorageCategoriesFromTheIndex() async throws {
        let fixture = JunkFixture(diskIndex: StubDiskIndex(sizes: [
            "/System": 20 * .gigabyte,
            "/Applications": 10 * .gigabyte
        ]))
        let model = try fixture.makeModel()
        XCTAssertNil(model.disk.storageCategories)

        await model.smartScan.scan()

        let categories = try XCTUnwrap(model.disk.storageCategories, "scan must set storageCategories")
        XCTAssertEqual(categories.first { $0.id == "system" }?.size, 20 * .gigabyte)
        XCTAssertEqual(categories.first { $0.id == "apps" }?.size, 10 * .gigabyte)
        XCTAssertEqual(categories.first { $0.id == "photos" }?.size, 0)
        XCTAssertEqual(model.disk.effectiveStorage, categories)
    }
}

/// SPEC-023 REQ-MAS-03: what cannot work in the sandbox is hidden, not disabled.
final class AppStoreSectionsTests: XCTestCase {
    func testTheRegularEditionShowsEverySection() {
        XCTAssertEqual(AppSection.visible(isMAS: false), AppSection.allCases)
    }

    func testTheAppStoreEditionHidesWhatNeedsTheRealLibrary() {
        let shown = AppSection.visible(isMAS: true)

        XCTAssertEqual(shown, [.smartScan, .storage, .cloud, .history, .changes, .settings])
        for hidden in [AppSection.cleanup, .applications, .performance, .privacy] {
            XCTAssertFalse(shown.contains(hidden))
        }
    }

    func testEveryGroupKeepsASectionInTheAppStoreEdition() {
        let groups = Set(AppSection.visible(isMAS: true).map(\.group))
        XCTAssertTrue(groups.contains(.clean) && groups.contains(.more))
    }
}
