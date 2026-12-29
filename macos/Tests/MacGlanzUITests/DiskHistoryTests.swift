// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore
import MacGlanzScan
import TestingUtilities
import XCTest
@testable import MacGlanzUI

/// SPEC-015 REQ-HST-01: after every completed scan (manual or scheduled) a snapshot built from
/// the disk index is stored; a corrupt store is logged and rebuilt by the next scan (§6).
@MainActor
final class DiskHistoryTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func fixture(
        store: InMemorySnapshotStore? = InMemorySnapshotStore(),
        capturer: (any SnapshotCapturing)? = nil
    ) -> JunkFixture {
        let resolved: (any SnapshotCapturing)? =
            capturer ?? (store != nil ? DiskSnapshotBuilder(fileSystem: MockFileStore(), ignore: IgnoreList()) : nil)
        return JunkFixture(snapshotStore: store, snapshotCapturer: resolved)
    }

    func testCompletedScanStoresASnapshotBuiltFromTheDiskIndex() async throws {
        let store = InMemorySnapshotStore()
        let fixture = fixture(store: store)
        let model = try fixture.makeModel()
        await model.smartScan.scan()
        XCTAssertEqual(store.saved.count, 1, "one snapshot per completed scan")
        XCTAssertEqual(store.saved[0].takenAt, now, "snapshot time comes from the injected clock")
        XCTAssertEqual(model.diskHistory.diskSnapshots.count, 1)
        XCTAssertEqual(model.diskHistory.diskSnapshots[0].entries, store.saved[0].entries)
        XCTAssertTrue(fixture.audit.recorded.contains { $0.type == .snapshotSaved })
    }

    func testSnapshotCaptureWalksTheHomeFolder() async throws {
        let store = InMemorySnapshotStore()
        let fileSystem = MockFileStore()
        fileSystem.addFile("/Users/test/Downloads/big.dmg", size: 5_000)
        fileSystem.addFile("/Users/test/Documents/note.txt", size: 100)
        let capturer = DiskSnapshotBuilder(fileSystem: fileSystem, ignore: IgnoreList())
        let fixture = fixture(store: store, capturer: capturer)
        let model = try fixture.makeModel()
        await model.smartScan.scan()
        XCTAssertEqual(store.saved[0].entries, [
            PathSize(path: "/Users/test/Documents/note.txt", size: 100),
            PathSize(path: "/Users/test/Downloads/big.dmg", size: 5_000)
        ])
    }

    func testScheduledScanAlsoStoresASnapshot() async throws {
        let store = InMemorySnapshotStore()
        let fixture = fixture(store: store)
        let model = try fixture.makeModel()
        await model.smartScan.scan(actor: .schedule)
        XCTAssertEqual(store.saved.count, 1)
        XCTAssertTrue(fixture.audit.recorded.contains { $0.type == .snapshotSaved && $0.actor == .schedule })
    }

    func testUnwritableStoreIsLoggedAndDoesNotStopTheScan() async throws {
        let store = InMemorySnapshotStore()
        store.failSave = true
        let fixture = fixture(store: store)
        let model = try fixture.makeModel()
        await model.smartScan.scan()
        XCTAssertEqual(model.smartScan.scanPhase, .finished(reclaimable: 4_500), "the scan result is unaffected")
        XCTAssertTrue(fixture.audit.recorded.contains { $0.type == .snapshotStoreCorrupt })
        XCTAssertEqual(store.saved.count, 0)
    }

    func testUnreadableStoreShowsEmptyAndIsLoggedSoTheNextScanRebuildsIt() async throws {
        let store = InMemorySnapshotStore()
        store.failRead = true
        let fixture = fixture(store: store)
        let model = try fixture.makeModel()
        await model.smartScan.scan()
        XCTAssertEqual(model.diskHistory.diskSnapshots, [], "corrupt store reads as empty (§6)")
        XCTAssertEqual(store.saved.count, 1, "the fresh snapshot is still stored, rebuilding the store")
        XCTAssertTrue(fixture.audit.recorded.contains { $0.type == .snapshotStoreCorrupt })
    }

    func testScanWithoutSnapshotServicesDoesNothing() async throws {
        let fixture = JunkFixture()
        let model = try fixture.makeModel()
        await model.smartScan.scan()
        XCTAssertEqual(model.diskHistory.diskSnapshots, [])
        XCTAssertFalse(fixture.audit.recorded.contains { $0.type == .snapshotSaved })
    }

    func testWithoutAStoreTheHistoryIsEmpty() async throws {
        let model = try JunkFixture().makeModel()

        await model.diskHistory.loadDiskHistory()

        XCTAssertEqual(model.diskHistory.diskSnapshots, [])
    }

    func testChangesDiffIsNilUntilTwoSnapshotsAreStored() async throws {
        let older = DiskSnapshot(takenAt: now, entries: [PathSize(path: "/Users/test/x", size: 1)])
        let newer = DiskSnapshot(takenAt: now + 60, entries: [PathSize(path: "/Users/test/x", size: 3)])
        let store = InMemorySnapshotStore([newer, older])
        let fixture = fixture(store: store)
        let model = try fixture.makeModel()
        await model.diskHistory.loadDiskHistory()
        XCTAssertEqual(model.diskHistory.diskSnapshots.map(\.takenAt), [newer.takenAt, older.takenAt], "newest first")
        let diff = try XCTUnwrap(model.diskHistory.changesDiff)
        XCTAssertEqual(diff.grown, [DiskDiff.Change(path: "/Users/test/x", delta: 2)])
    }

    func testChangesDiffIsNilWithFewerThanTwoSnapshots() async throws {
        let store = InMemorySnapshotStore([DiskSnapshot(takenAt: now, entries: [])])
        let fixture = fixture(store: store)
        let model = try fixture.makeModel()
        await model.diskHistory.loadDiskHistory()
        XCTAssertNil(model.diskHistory.changesDiff)
    }

    func testChangesSummaryGroupsTheDiffByTopLevelFolder() async throws {
        let home = JunkFixture.home
        let older = DiskSnapshot(takenAt: now, entries: [
            PathSize(path: "\(home.path)/Downloads/a.dmg", size: 1_000_000_000)
        ])
        let newer = DiskSnapshot(takenAt: now + 60, entries: [
            PathSize(path: "\(home.path)/Downloads/a.dmg", size: 3_000_000_000),
            PathSize(path: "\(home.path)/Documents/new.txt", size: 500_000_000)
        ])
        let store = InMemorySnapshotStore([newer, older])
        let fixture = fixture(store: store)
        let model = try fixture.makeModel()
        await model.diskHistory.loadDiskHistory()
        let summary = try XCTUnwrap(model.diskHistory.changesSummary)
        XCTAssertEqual(summary.totalDelta, 2_500_000_000)
        XCTAssertEqual(summary.folders.map(\.folder), ["Downloads", "Documents"])
    }

    func testChangesSummaryIsNilWithoutServices() {
        let model = AppModel()
        XCTAssertNil(model.diskHistory.changesSummary)
        XCTAssertNil(model.diskHistory.changesDiff)
    }
}
