// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import SwiftUI
import XCTest
import MacGlanzCore
@testable import MacGlanzUI

@MainActor
final class AppModelTests: XCTestCase {
    private func makeModel() -> AppModel {
        AppModel(
            junk: [
                JunkCategory(id: "caches", title: "Caches", detail: "", size: 3 * .gigabyte, tint: .blue),
                JunkCategory(id: "mail", title: "Mail", detail: "", size: 1 * .gigabyte, tint: .blue, selectedByDefault: false)
            ],
            files: [
                LargeFile(id: "big-old", name: "a", location: "~", kind: "", symbol: "doc",
                          modifiedAt: .distantPast, size: 2 * .gigabyte, isOld: true),
                LargeFile(id: "small-new", name: "b", location: "~", kind: "", symbol: "doc",
                          modifiedAt: .now, size: 500 * .megabyte, isOld: false)
            ],
            apps: [
                InstalledApp(id: "one", name: "One", version: "1", size: .gigabyte, lastUsed: .now, isUnused: true, tint: .red)
            ],
            storage: [StorageSegment(id: "apps", title: "Apps", size: 100 * .gigabyte, color: .blue)],
            capacity: 512 * .gigabyte
        )
    }

    func testStartsOnSmartScanWithFirstAppSelected() {
        let model = makeModel()
        XCTAssertEqual(model.navigation.selection, .smartScan)
        XCTAssertEqual(model.applications.selectedAppID, "one")
        XCTAssertEqual(model.smartScan.scanPhase, .idle)
    }

    func testOptInJunkCategoriesStartUnchecked() {
        let model = makeModel()
        XCTAssertEqual(model.cleanup.junkSelection, ["caches"])
        XCTAssertEqual(model.cleanup.selectedJunkSize, 3 * .gigabyte)
        XCTAssertEqual(model.cleanup.totalJunkSize, 4 * .gigabyte)
    }

    func testToggleAllJunkSelectsEverythingThenNothing() {
        let model = makeModel()
        model.cleanup.toggleAllJunk()
        XCTAssertTrue(model.cleanup.allJunkSelected)
        model.cleanup.toggleAllJunk()
        XCTAssertTrue(model.cleanup.junkSelection.isEmpty)
    }

    func testCleanWithNothingSelectedAsksNothing() {
        let model = makeModel()
        model.cleanup.setJunk("caches", selected: false)
        model.cleanup.requestCleanJunk()
        XCTAssertNil(model.pendingConfirmation)
    }

    func testCleanAsksForNonDestructiveTrashConfirmation() {
        let model = makeModel()
        model.cleanup.requestCleanJunk()
        XCTAssertEqual(model.pendingConfirmation?.kind, .cleanJunk)
        XCTAssertEqual(model.pendingConfirmation?.isDestructive, false)
    }

    func testSampleAppsCannotBeUninstalled() {
        let model = makeModel()
        model.applications.requestUninstall()
        XCTAssertNil(model.pendingConfirmation, "previews have no real app to uninstall")
    }

    func testJunkSelectionCanBeSetAndRead() {
        let model = makeModel()
        XCTAssertTrue(model.cleanup.isJunkSelected("caches"))

        model.cleanup.setJunk("mail", selected: true)
        model.cleanup.setJunk("caches", selected: false)

        XCTAssertTrue(model.cleanup.isJunkSelected("mail"))
        XCTAssertFalse(model.cleanup.isJunkSelected("caches"))
    }

    func testSidebarBadgesShowTheSizeAndTheCounts() {
        let model = makeModel()

        XCTAssertEqual(model.badge(for: .cleanup), model.cleanup.totalJunkSize.byteString)
        XCTAssertEqual(model.badge(for: .storage), "2")
        XCTAssertEqual(model.badge(for: .applications), "1")
        XCTAssertNil(model.badge(for: .settings), "a section without a badge shows none")
    }

    func testAConfirmationIsIdentifiedByItsTitle() {
        let model = makeModel()

        model.cleanup.requestCleanJunk()

        XCTAssertEqual(model.pendingConfirmation?.id, model.pendingConfirmation?.title)
    }

    func testConfirmAndCancelDismissTheConfirmation() {
        let model = makeModel()
        model.cleanup.requestCleanJunk()
        if let pending = model.pendingConfirmation { model.confirm(pending) }
        XCTAssertNil(model.pendingConfirmation)
        model.cleanup.requestCleanJunk()
        model.cancelConfirmation()
        XCTAssertNil(model.pendingConfirmation)
    }

    func testFileFiltersNarrowTheList() {
        let model = makeModel()
        XCTAssertEqual(model.largeFiles.visibleFiles.map(\.id), ["big-old", "small-new"])
        model.largeFiles.fileFilter = .large
        XCTAssertEqual(model.largeFiles.visibleFiles.map(\.id), ["big-old"])
        model.largeFiles.fileFilter = .old
        XCTAssertEqual(model.largeFiles.visibleFiles.map(\.id), ["big-old"])
    }

    func testMoveToTrashNeedsASelection() {
        let model = makeModel()
        model.largeFiles.requestMoveFilesToTrash()
        XCTAssertNil(model.pendingConfirmation)
        model.largeFiles.fileSelection = ["small-new"]
        model.largeFiles.requestMoveFilesToTrash()
        XCTAssertEqual(model.pendingConfirmation?.kind, .moveFilesToTrash)
        XCTAssertEqual(model.largeFiles.selectedFilesSize, 500 * .megabyte)
    }

    /// The row keeps the size of the file; the question adds up what removal frees.
    func testASharedLargeFileIsShownWholeAndPromisedInPart() {
        let item = ScanItem(
            path: URL(filePath: "/Users/test/clone.mov"), size: 1, category: .largeOldFiles, diskSize: .gigabyte
        )
        let file = LargeFile(item: item, homeDirectory: URL(filePath: "/Users/test"), oldBefore: .distantPast)
        let model = makeModel()
        model.largeFiles.files = [file]
        model.largeFiles.fileSelection = [file.id]

        XCTAssertEqual(file.size, .gigabyte)
        XCTAssertEqual(model.largeFiles.selectedFilesSize, 1)
    }

    func testFreeSpaceIsCapacityMinusUsed() {
        let model = makeModel()
        XCTAssertEqual(model.disk.usedSpace, 100 * .gigabyte)
        XCTAssertEqual(model.disk.freeSpace, 412 * .gigabyte)
    }

    func testWithoutServicesScanAndCleanDoNothing() async {
        let model = makeModel()
        model.smartScan.startScan()
        await model.smartScan.scan()
        XCTAssertEqual(model.smartScan.scanPhase, .idle, "previews have no scanner")
        await model.cleanup.cleanSelectedJunk()
        XCTAssertEqual(model.cleanPhase, .idle)
    }
}
