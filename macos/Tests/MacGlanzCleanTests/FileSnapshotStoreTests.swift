// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzClean
import MacGlanzCore
import TestingUtilities
import XCTest

/// SPEC-015 REQ-HST-01/04/05: snapshots stored as compressed in a mock store, newest first,
/// pruned to the retention policy. No real file is ever written.
final class FileSnapshotStoreTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private let folder = URL(filePath: "/store/snapshots", directoryHint: .isDirectory)

    private func snap(at date: Date, size: Int64 = 1) -> DiskSnapshot {
        DiskSnapshot(takenAt: date, entries: [PathSize(path: "/a", size: size)])
    }

    private func makeStore(_ store: MockFileStore) -> FileSnapshotStore {
        FileSnapshotStore(folderURL: folder, store: store)
    }

    func testSaveAndReadBackNewestFirst() throws {
        let store = MockFileStore()
        let older = snap(at: Date(timeIntervalSince1970: 1_000), size: 10)
        let newer = snap(at: Date(timeIntervalSince1970: 2_000), size: 20)

        try makeStore(store).save(older)
        try makeStore(store).save(newer)

        let reopened = makeStore(store)
        XCTAssertEqual(try reopened.snapshots(), [newer, older])
    }

    /// REQ-HST-05: the stored files are compressed, never plain JSON (and they still read back).
    func testFilesOnDiskAreCompressedNotPlainJSON() throws {
        let store = MockFileStore()
        let snapshot = snap(at: now)
        try makeStore(store).save(snapshot)

        let names = try store.contentsOfDirectory(at: folder).map { $0.lastPathComponent }
        XCTAssertEqual(names, names.filter { $0.hasSuffix(".jsonz") })
        let data = try XCTUnwrap(store.written.first?.data)
        XCTAssertFalse(data.starts(with: Data("{".utf8)))
        XCTAssertEqual(try makeStore(store).snapshots(), [snapshot])
    }

    /// REQ-HST-04: 40+ stored snapshots are pruned to the newest 30 daily + 12 weekly.
    func testPruneKeepsThirtyDailyPlusTwelveWeekly() throws {
        let store = MockFileStore()
        let snapshotStore = makeStore(store)
        for day in 0..<30 { try snapshotStore.save(snap(at: now.addingTimeInterval(-Double(day) * 86_400))) }
        for week in 5...19 { try snapshotStore.save(snap(at: now.addingTimeInterval(-Double(week) * 7 * 86_400))) }
        XCTAssertEqual(try snapshotStore.snapshots().count, 45)

        try snapshotStore.prune(keeping: .default)

        XCTAssertEqual(try snapshotStore.snapshots().count, 42)
        XCTAssertEqual(store.removed.count, 3)
    }

    func testPruneWithFewSnapshotsKeepsEverything() throws {
        let store = MockFileStore()
        let snapshotStore = makeStore(store)
        for day in 0..<3 { try snapshotStore.save(snap(at: now.addingTimeInterval(-Double(day) * 86_400))) }

        try snapshotStore.prune(keeping: .default)

        XCTAssertEqual(try snapshotStore.snapshots().count, 3)
    }

    func testMissingFolderReadsAsEmptyAndPruneDoesNotThrow() throws {
        let store = MockFileStore()
        let snapshotStore = makeStore(store)

        XCTAssertTrue(try snapshotStore.snapshots().isEmpty)
        try snapshotStore.prune(keeping: .default)
        XCTAssertTrue(try snapshotStore.snapshots().isEmpty)
    }

    /// A snapshot file is written once and never changed, and reading a hundred thousand entries
    /// takes a while: each file is read once, however often the screens ask.
    func testEachSnapshotFileIsReadOnce() throws {
        let store = MockFileStore()
        try makeStore(store).save(snap(at: now))
        let snapshotStore = makeStore(store)
        XCTAssertEqual(try snapshotStore.snapshots(), [snap(at: now)])

        let file = try XCTUnwrap(store.written.first?.url)
        store.addFileData(file.path(percentEncoded: false), Data("not read again".utf8))

        XCTAssertEqual(try snapshotStore.snapshots(), [snap(at: now)])
        try snapshotStore.prune(keeping: .default)
        XCTAssertEqual(try snapshotStore.snapshots(), [snap(at: now)])
    }

    /// What was removed from the folder is gone from the answer too.
    func testARemovedSnapshotIsForgotten() throws {
        let store = MockFileStore()
        let snapshotStore = makeStore(store)
        try snapshotStore.save(snap(at: now))
        XCTAssertEqual(try snapshotStore.snapshots().count, 1)

        try store.removeItem(at: try XCTUnwrap(store.written.first?.url))

        XCTAssertTrue(try snapshotStore.snapshots().isEmpty)
    }
}
