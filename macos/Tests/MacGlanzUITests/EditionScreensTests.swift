// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore
import MacGlanzScan
import TestingUtilities
import XCTest
@testable import MacGlanzUI

/// SPEC-023 REQ-MAS-03: nothing of a hidden feature shows up on the screens that stay.
final class EditionScreensTests: XCTestCase {
    func testRegularEditionShowsEverything() {
        let edition = EditionFeatures(isMAS: false)

        XCTAssertEqual(edition.summarySections, [.cleanup, .storage, .applications])
        XCTAssertTrue(edition.cleansJunk)
        XCTAssertTrue(edition.hasMenuBarItem)
        XCTAssertTrue(edition.asksForFullDiskAccess)
        XCTAssertEqual(edition.sidebarGroups, SidebarGroup.allCases)
        XCTAssertEqual(edition.activityEventTypes, AuditEventType.allCases)
        XCTAssertTrue(edition.tracksDiskChanges)
        XCTAssertTrue(edition.evictsCloudDownloads)
    }

    func testAppStoreEditionHidesWhatItCannotDo() {
        let edition = EditionFeatures(isMAS: true)

        XCTAssertEqual(edition.summarySections, [.storage])
        XCTAssertFalse(edition.cleansJunk, "no junk cleanup, browser caches or auto-clean")
        XCTAssertFalse(edition.hasMenuBarItem)
        XCTAssertFalse(edition.asksForFullDiskAccess)
        XCTAssertEqual(edition.sidebarGroups, [.clean, .more], "no empty Care heading")
        XCTAssertFalse(edition.activityEventTypes.contains(.mcpToolCall))
        XCTAssertFalse(edition.activityEventTypes.contains(.agentDecision))
        XCTAssertFalse(edition.activityEventTypes.contains(.appQuit))
        XCTAssertTrue(edition.activityEventTypes.contains(.itemMovedToTrash))
        XCTAssertFalse(edition.tracksDiskChanges, "the sandbox cannot list the home folder")
        XCTAssertFalse(edition.evictsCloudDownloads, "brctl refuses a sandboxed process")
        for type in [AuditEventType.snapshotSaved, .snapshotStoreCorrupt, .cloudItemEvicted] {
            XCTAssertFalse(edition.activityEventTypes.contains(type))
        }
    }

    func testRegularEditionNamesTheWholeHome() {
        let edition = EditionFeatures(isMAS: false)

        XCTAssertTrue(edition.duplicatesExplanation.contains("home folder"))
        XCTAssertTrue(edition.similarPhotosSubtitle.contains("folders below"))
        XCTAssertTrue(edition.storageSubtitle.contains("your disk"))
        XCTAssertEqual(edition.spaceMapTargetLabel, "Disk")
        XCTAssertTrue(edition.cloudExplanation.contains("Evict download"))
        XCTAssertTrue(edition.cloudExplanation.contains("iCloud Drive"))
        XCTAssertTrue(edition.noCloudFoldersText.contains("home folder"))
    }

    /// SPEC-018 REQ-CLD-04: `brctl` refuses anything outside iCloud.
    func testOnlyICloudDriveDownloadsCanBeEvicted() {
        func folder(_ provider: String) -> CloudFolderReport {
            CloudFolderReport(
                provider: provider, path: "/Users/test/Cloud", localBytes: 0, onlineOnlyBytes: 0, fileCount: 0,
                reclaimableBytes: 0, subfolders: [], evictableItems: []
            )
        }

        XCTAssertTrue(EditionFeatures(isMAS: false).offersEviction(in: folder("iCloud Drive")))
        XCTAssertFalse(EditionFeatures(isMAS: true).offersEviction(in: folder("iCloud Drive")))
        for provider in ["Dropbox", "Google Drive", "OneDrive"] {
            XCTAssertFalse(EditionFeatures(isMAS: false).offersEviction(in: folder(provider)), provider)
        }
    }

    func testAppStoreEditionNamesOnlyTheChosenFolders() {
        let edition = EditionFeatures(isMAS: true)

        XCTAssertTrue(edition.duplicatesExplanation.contains("folders you choose"))
        XCTAssertFalse(edition.duplicatesExplanation.contains("home folder"))
        XCTAssertTrue(edition.similarPhotosSubtitle.contains("folders you choose"))
        XCTAssertFalse(edition.similarPhotosSubtitle.contains("~/Pictures"))
        XCTAssertTrue(edition.storageSubtitle.contains("your folders"))
        XCTAssertEqual(edition.spaceMapTargetLabel, "Folder")
        XCTAssertFalse(edition.cloudExplanation.contains("Evict"))
        XCTAssertTrue(edition.cloudExplanation.contains("chosen folders"))
        XCTAssertFalse(edition.noCloudFoldersText.contains("home folder"))
    }

    private struct UnusedEvictor: CloudEvicting {
        func evict(_ url: URL) throws {}
    }

    /// The gate is in the models' dependencies: nothing can call what the edition does not have.
    @MainActor
    func testAppStoreEditionWiresNoEvictorAndNoSnapshots() throws {
        let services = try JunkFixture(
            snapshotStore: InMemorySnapshotStore(),
            snapshotCapturer: DiskSnapshotBuilder(fileSystem: MockFileStore(), ignore: IgnoreList()),
            cloudEvictor: UnusedEvictor()
        ).makeServices()
        let store = EditionFeatures(isMAS: true)
        let direct = EditionFeatures(isMAS: false)

        XCTAssertNil(CloudModel.Dependencies(services, edition: store).evictor)
        XCTAssertNotNil(CloudModel.Dependencies(services, edition: direct).evictor)
        XCTAssertNil(DiskHistoryModel.Dependencies(services, edition: store).store)
        XCTAssertNil(DiskHistoryModel.Dependencies(services, edition: store).capturer)
        XCTAssertNotNil(DiskHistoryModel.Dependencies(services, edition: direct).store)
        XCTAssertNotNil(DiskHistoryModel.Dependencies(services, edition: direct).capturer)
    }
}
