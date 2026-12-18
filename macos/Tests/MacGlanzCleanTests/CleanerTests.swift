// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzClean
import MacGlanzCore
import MacGlanzSystem
import Synchronization
import TestingUtilities
import XCTest

/// A Trash that really moves items inside the mock store, so the tests can assert where files
/// ended up. Every test builds its own fresh instance.
private final class StoreTrashService: TrashService {
    private let store: MockFileStore
    private let homeDirectory: URL
    private let calls = Mutex<(moved: [URL], restored: [URL])>(([], []))

    init(store: MockFileStore, homeDirectory: URL) {
        self.store = store
        self.homeDirectory = homeDirectory
    }

    var moved: [URL] { calls.withLock { $0.moved } }
    var restored: [URL] { calls.withLock { $0.restored } }

    func moveToTrash(_ path: URL) throws -> URL {
        calls.withLock { $0.moved.append(path) }
        return try store.trashItem(at: path)
    }

    @discardableResult
    func restore(_ trashURL: URL, to destination: URL) throws -> URL {
        calls.withLock { $0.restored.append(destination) }
        return try TrashRestorer.restore(trashURL, to: destination, homeDirectory: homeDirectory, store: store)
    }
}

/// A file system whose `attributes` fails with a non-notFound error for one path.
private struct FailingAttributesFileSystem: FileSystemProviding {
    let base: MockFileStore
    let failing: String

    func attributes(of url: URL) throws -> FileAttributes {
        if PathMath.path(of: url) == failing { throw CocoaError(.fileReadNoPermission) }
        return try base.attributes(of: url)
    }

    func contentsOfDirectory(at url: URL) throws -> [URL] { try base.contentsOfDirectory(at: url) }
    func data(contentsOf url: URL) throws -> Data { try base.data(contentsOf: url) }
}

/// Everything one test needs; the "files" live only in a mock store.
private struct Fixture {
    let store = MockFileStore()
    let history = InMemoryHistoryStore()
    let home = URL(filePath: "/Users/test", directoryHint: .isDirectory)

    func cleaner(trash: any TrashService, ignore: IgnoreList = IgnoreList()) -> Cleaner {
        Cleaner(trash: trash, history: history, fileSystem: store, ignore: ignore, homeDirectory: home)
    }

    func storeTrash() -> StoreTrashService {
        StoreTrashService(store: store, homeDirectory: home)
    }

    func addFile(_ path: String, size: Int64 = 16) -> URL {
        store.addFile(path, size: size)
        return URL(filePath: path)
    }

    func item(_ url: URL, rule: String = "test.rule", skipReason: SkipReason? = nil) -> ScanItem {
        ScanItem(path: url, size: 16, category: .systemJunk, ruleID: rule, skipReason: skipReason)
    }

    func run(_ cleaner: Cleaner, _ items: [ScanItem], confirmed: Bool = true, dryRun: Bool = false) async -> CleanOperation? {
        var operation: CleanOperation?
        for await event in cleaner.clean(items, confirmed: confirmed, dryRun: dryRun) {
            if case .finished(let finished, _) = event { operation = finished }
        }
        return operation
    }
}

/// SPEC-001 and SPEC-004: Trash-first cleaning, skips, dry run, undo. The "Trash" is a folder
/// inside the mock store, never the user's real Trash.
final class CleanerTests: XCTestCase {
    func testMovesItemsToTrashAndRecordsHistory() async throws {
        let fix = Fixture()
        let file = fix.addFile("/Users/test/Library/Caches/app/blob")
        let operation = await fix.run(fix.cleaner(trash: fix.storeTrash()), [fix.item(file)])

        let result = try XCTUnwrap(operation?.results.first)
        XCTAssertEqual(result.status, .movedToTrash)
        XCTAssertFalse(fix.store.exists(file), "the file must leave its original place")
        XCTAssertTrue(fix.store.exists(try XCTUnwrap(result.trashURL)), "the file must be in the Trash")
        XCTAssertEqual(try fix.history.operations().first?.results.first?.trashURL, result.trashURL)
        XCTAssertEqual(operation?.freedBytes, 16)
    }

    func testStreamsOneEventPerItemThenTheOperation() async throws {
        let fix = Fixture()
        let files = [fix.addFile("/Users/test/Library/Caches/a"), fix.addFile("/Users/test/Library/Caches/b")]
        var completed: [Int] = []
        var finished = false
        for await event in fix.cleaner(trash: SpyTrashService()).clean(files.map { fix.item($0) }, confirmed: true, dryRun: false) {
            switch event {
            case .item(_, let done, let total):
                XCTAssertEqual(total, 2)
                completed.append(done)
            case .finished:
                finished = true
            }
        }
        XCTAssertEqual(completed, [1, 2])
        XCTAssertTrue(finished)
    }

    func testSkipsProtectedPaths() async throws {
        let fix = Fixture()
        let trash = SpyTrashService()
        let protected = fix.item(URL(filePath: "/System/Library/CoreServices/SystemVersion.plist"))
        let operation = await fix.run(fix.cleaner(trash: trash), [protected])
        XCTAssertEqual(operation?.results.first?.skipReason, .protectedPath)
        XCTAssertTrue(trash.calls.moved.isEmpty, "no write may be attempted")
    }

    /// SPEC-021 REQ-TMP-05/06: an item the scan marked in use is never moved, even confirmed.
    func testSkipsItemsMarkedInUseByTheScan() async throws {
        let fix = Fixture()
        let trash = SpyTrashService()
        let file = fix.addFile("/tmp/session-lock")
        let inUse = fix.item(file, rule: "tmp.private-tmp", skipReason: .inUse)
        let operation = await fix.run(fix.cleaner(trash: trash), [inUse])
        XCTAssertEqual(operation?.results.first?.status, .skipped)
        XCTAssertEqual(operation?.results.first?.skipReason, .inUse)
        XCTAssertTrue(trash.calls.moved.isEmpty, "an in-use file must never be moved")
        XCTAssertTrue(fix.store.exists(file))
    }

    func testSkipsIgnoredRule() async throws {
        let fix = Fixture()
        let file = fix.addFile("/Users/test/Library/Caches/keep/blob")
        let trash = SpyTrashService()
        let cleaner = fix.cleaner(trash: trash, ignore: IgnoreList(ruleIDs: ["keep.rule"]))
        let operation = await fix.run(cleaner, [fix.item(file, rule: "keep.rule")])
        XCTAssertEqual(operation?.results.first?.skipReason, .ignored)
        XCTAssertTrue(trash.calls.moved.isEmpty)
        XCTAssertTrue(fix.store.exists(file))
    }

    func testDryRunNeverCallsTheTrashAndRecordsNothing() async throws {
        let fix = Fixture()
        let file = fix.addFile("/Users/test/Library/Caches/app/blob")
        let trash = SpyTrashService()
        let operation = await fix.run(fix.cleaner(trash: trash), [fix.item(file)], dryRun: true)
        XCTAssertEqual(operation?.results.first?.skipReason, .dryRun)
        XCTAssertEqual(operation?.dryRun, true)
        XCTAssertTrue(trash.calls.moved.isEmpty)
        XCTAssertTrue(try fix.history.operations().isEmpty)
        XCTAssertTrue(fix.store.exists(file))
    }

    func testWithoutConfirmationNothingIsMoved() async throws {
        let fix = Fixture()
        let file = fix.addFile("/Users/test/Library/Caches/app/blob")
        let trash = SpyTrashService()
        let operation = await fix.run(fix.cleaner(trash: trash), [fix.item(file)], confirmed: false)
        XCTAssertEqual(operation?.results.first?.skipReason, .notConfirmed)
        XCTAssertTrue(trash.calls.moved.isEmpty)
        XCTAssertTrue(try fix.history.operations().isEmpty)
        XCTAssertTrue(fix.store.exists(file))
    }

    func testUnreadableMetadataIsNotASkipReason() async throws {
        let fix = Fixture()
        let file = fix.addFile("/Users/test/Library/Caches/test/a")
        let fileSystem = FailingAttributesFileSystem(base: fix.store, failing: "/Users/test/Library/Caches/test/a")
        let cleaner = Cleaner(trash: fix.storeTrash(), history: fix.history, fileSystem: fileSystem,
                              ignore: IgnoreList(), homeDirectory: fix.home)

        let operation = await fix.run(cleaner, [fix.item(file)], dryRun: true)

        XCTAssertEqual(operation?.results.first?.skipReason, .dryRun, "a metadata read error must not skip the item")
    }

    func testMissingAndTrashedItemsAreSkippedAndFailuresReported() async throws {
        let fix = Fixture()
        let missing = URL(filePath: "/Users/test/gone")
        let inTrash = fix.addFile("/Users/test/.Trash/old")
        let failing = fix.addFile("/Users/test/Library/Caches/locked")
        let trash = SpyTrashService(failing: [failing])
        let operation = await fix.run(fix.cleaner(trash: trash), [fix.item(missing), fix.item(inTrash), fix.item(failing)])
        XCTAssertEqual(operation?.results.map(\.skipReason), [.notFound, .alreadyInTrash, nil])
        XCTAssertEqual(operation?.results.last?.status, .failed)
        XCTAssertNotNil(operation?.results.last?.error)
        XCTAssertTrue(trash.calls.moved.isEmpty)
        XCTAssertTrue(fix.store.exists(failing))
    }

    func testHistoryFailureIsAWarningNotACrash() async throws {
        let fix = Fixture()
        let file = fix.addFile("/Users/test/Library/Caches/app/blob")
        let cleaner = Cleaner(
            trash: SpyTrashService(), history: InMemoryHistoryStore(failsToRecord: true),
            fileSystem: fix.store, homeDirectory: fix.home
        )
        var warnings: [String] = []
        for await event in cleaner.clean([fix.item(file)], confirmed: true, dryRun: false) {
            if case .finished(_, let found) = event { warnings = found }
        }
        XCTAssertEqual(warnings.count, 1)
    }

    func testUndoRestoresMovedItems() async throws {
        let fix = Fixture()
        let file = fix.addFile("/Users/test/Library/Caches/app/blob")
        let cleaner = fix.cleaner(trash: fix.storeTrash())
        let moved = await fix.run(cleaner, [fix.item(file)])
        let operation = try XCTUnwrap(moved)
        XCTAssertFalse(fix.store.exists(file))

        let restored = await cleaner.undo(operation)
        XCTAssertEqual(restored.count, 1)
        XCTAssertNil(restored.first?.error)
        XCTAssertTrue(fix.store.exists(file), "the file must be back at its original path")
    }

    func testUndoRenamesOnCollision() async throws {
        let fix = Fixture()
        let file = fix.addFile("/Users/test/Library/Caches/app/blob.txt")
        let cleaner = fix.cleaner(trash: fix.storeTrash())
        let moved = await fix.run(cleaner, [fix.item(file)])
        let operation = try XCTUnwrap(moved)
        _ = fix.addFile("/Users/test/Library/Caches/app/blob.txt")

        let restored = await cleaner.undo(operation)
        XCTAssertEqual(restored.first?.restoredURL?.lastPathComponent, "blob-restored.txt")
        XCTAssertTrue(fix.store.exists(file))
    }

    func testUndoMarksTheOperationUndoneInHistory() async throws {
        let fix = Fixture()
        let file = fix.addFile("/Users/test/Library/Caches/app/blob")
        let cleaner = fix.cleaner(trash: fix.storeTrash())
        let moved = await fix.run(cleaner, [fix.item(file)])
        let operation = try XCTUnwrap(moved)
        XCTAssertNil(try fix.history.operation(id: operation.id)?.undoneAt)

        _ = await cleaner.undo(operation)

        XCTAssertNotNil(try fix.history.operation(id: operation.id)?.undoneAt)
    }

    func testAnOperationIsNeverUndoneTwice() async throws {
        let fix = Fixture()
        let file = fix.addFile("/Users/test/Library/Caches/app/blob")
        let trash = fix.storeTrash()
        let cleaner = fix.cleaner(trash: trash)
        let moved = await fix.run(cleaner, [fix.item(file)])
        let operation = try XCTUnwrap(moved)
        _ = await cleaner.undo(operation)

        let second = await cleaner.undo(operation)

        XCTAssertTrue(second.isEmpty, "a second undo restores nothing")
        XCTAssertEqual(trash.restored.count, 1)
    }

    func testUndoThatRestoredNothingCanBeTriedAgain() async throws {
        let fix = Fixture()
        let file = fix.addFile("/Users/test/Library/Caches/app/blob")
        let trash = SpyTrashService(failingRestores: [file])
        let cleaner = fix.cleaner(trash: trash)
        let moved = await fix.run(cleaner, [fix.item(file)])
        let operation = try XCTUnwrap(moved)

        let results = await cleaner.undo(operation)

        XCTAssertNotNil(results.first?.error)
        XCTAssertNil(try fix.history.operation(id: operation.id)?.undoneAt, "nothing came back, so it stays undoable")
    }

    /// REQ-SAF-03: the Cleaner reads the ignore list when it cleans, not when it was built.
    func testAPathIgnoredAfterTheScanIsSkippedWhenCleaning() async throws {
        let fix = Fixture()
        let file = fix.addFile("/Users/test/Movies/keep.mov")
        let trash = SpyTrashService()
        let ignoreStore = InMemoryIgnoreListStore()
        let cleaner = Cleaner(
            trash: trash, history: fix.history, fileSystem: fix.store, ignore: ignoreStore, homeDirectory: fix.home
        )
        try ignoreStore.add(path: file)

        let operation = await fix.run(cleaner, [fix.item(file)])

        XCTAssertEqual(operation?.results.first?.skipReason, .ignored)
        XCTAssertTrue(trash.calls.moved.isEmpty)
    }

    /// A damaged ignore list may name any of the items, so nothing at all is moved.
    func testADamagedIgnoreListStopsTheClean() async throws {
        let fix = Fixture()
        let file = fix.addFile("/Users/test/Library/Caches/app/blob")
        let trash = SpyTrashService()
        let cleaner = Cleaner(
            trash: trash, history: fix.history, fileSystem: fix.store,
            ignore: InMemoryIgnoreListStore(isUnreadable: true), homeDirectory: fix.home
        )

        for dryRun in [false, true] {
            let operation = await fix.run(cleaner, [fix.item(file)], dryRun: dryRun)
            XCTAssertEqual(operation?.results.first?.skipReason, .ignoreListUnreadable)
            XCTAssertEqual(operation?.isBlockedByIgnoreList, true)
        }
        XCTAssertTrue(trash.calls.moved.isEmpty)
    }

    func testUndoReportsAProtectedOriginalPathAsAnError() async {
        let fix = Fixture()
        let item = fix.item(URL(filePath: "/System/Library/CoreServices/SystemVersion.plist"))
        let operation = CleanOperation(
            id: UUID(), startedAt: Date(timeIntervalSince1970: 1_000), finishedAt: Date(timeIntervalSince1970: 1_010),
            dryRun: false, results: [CleanResult.moved(item, to: URL(filePath: "/Users/test/.Trash/SystemVersion.plist"))]
        )

        let results = await fix.cleaner(trash: fix.storeTrash()).undo(operation)

        XCTAssertEqual(results.count, 1)
        XCTAssertNil(results.first?.restoredURL)
        XCTAssertNotNil(results.first?.error, "a protected path is never restored into")
    }

    func testUnreadableMetadataDoesNotSkipTheItem() async throws {
        let fix = Fixture()
        fix.store.addUnreadableDirectory("/Users/test/Library/Caches/mystery")
        let file = URL(filePath: "/Users/test/Library/Caches/mystery")

        let operation = await fix.run(fix.cleaner(trash: fix.storeTrash()), [fix.item(file)])

        XCTAssertEqual(operation?.results.first?.status, .movedToTrash,
                       "the Trash move reports its own error; unreadable metadata alone never skips")
    }

    /// SPEC-022 REQ-SEC-07: the admin's dry run holds even when the caller asks for a real clean.
    func testCleanerForcedDryRunMovesNothing() async throws {
        let fix = Fixture()
        let file = fix.addFile("/Users/test/Library/Caches/app/blob")
        let trash = fix.storeTrash()
        let audit = RecordingAuditLog()
        let cleaner = Cleaner(
            trash: trash, history: fix.history, fileSystem: fix.store, homeDirectory: fix.home, audit: audit,
            restrictions: CleanRestrictions(forceDryRun: true, autoCleanCap: nil)
        )

        let operation = await fix.run(cleaner, [fix.item(file)], dryRun: false)

        XCTAssertEqual(operation?.dryRun, true)
        XCTAssertEqual(operation?.results.first?.skipReason, .dryRun)
        XCTAssertEqual(trash.moved, [])
        XCTAssertTrue(fix.store.exists(file))
        XCTAssertEqual(audit.events.first { $0.type == .cleanStarted }?.details["managedDryRun"], "true")
    }

    // MARK: SPEC-022 REQ-SEC-03

    /// A folder above the item became a symbolic link after the review: what the path now reaches
    /// is not what was scanned, so nothing moves.
    func testAlert15_SwappedParentIsSkipped() async throws {
        let base = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        let documents = base.appending(path: "Documents", directoryHint: .isDirectory)
        let scanned = base.appending(path: "a", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: documents, withIntermediateDirectories: true)
        try Data(count: 8).write(to: documents.appending(path: "f"))
        defer { try? FileManager.default.removeItem(at: base) }
        try FileManager.default.createSymbolicLink(at: scanned, withDestinationURL: documents)
        let trash = SpyTrashService()
        let fileSystem = FileManagerFileSystem()
        let item = ScanItem(path: scanned.appending(path: "f"), size: 8, category: .systemJunk, ruleID: "x")
        let cleaner = Cleaner(
            trash: trash, history: InMemoryHistoryStore(), fileSystem: fileSystem,
            homeDirectory: URL(filePath: "/Users/nobody", directoryHint: .isDirectory)
        )

        var result: CleanResult?
        for await event in cleaner.clean([item], confirmed: true, dryRun: false) {
            if case .finished(let operation, _) = event { result = operation.results.first }
        }

        XCTAssertEqual(result?.skipReason, .changedSinceScan)
        XCTAssertEqual(trash.calls.moved, [])
        XCTAssertTrue(FileManager.default.fileExists(atPath: documents.appending(path: "f").path(percentEncoded: false)))
    }

    func testReplacedFileIsSkipped() async throws {
        let fix = Fixture()
        let file = fix.addFile("/Users/test/Library/Caches/app/blob")
        let reviewed = ScanItem(
            path: file, size: 16, category: .systemJunk, ruleID: "x", fileID: MockFileStore.identity(forPath: file.path())
        )
        fix.store.setIdentity(file.path(), FileIdentity(device: 9, inode: 9))
        let trash = fix.storeTrash()

        let operation = await fix.run(fix.cleaner(trash: trash), [reviewed])

        XCTAssertEqual(operation?.results.first?.skipReason, .changedSinceScan)
        XCTAssertEqual(trash.moved, [])
        XCTAssertTrue(fix.store.exists(file))
    }

    func testAnUnchangedFileIsStillMoved() async throws {
        let fix = Fixture()
        let file = fix.addFile("/Users/test/Library/Caches/app/blob")
        let reviewed = ScanItem(
            path: file, size: 16, category: .systemJunk, ruleID: "x", fileID: MockFileStore.identity(forPath: file.path())
        )

        let operation = await fix.run(fix.cleaner(trash: fix.storeTrash()), [reviewed])

        XCTAssertEqual(operation?.results.first?.status, .movedToTrash)
    }

    func testItemWithoutIdentityStillCleansWithHumanConfirm() async throws {
        let fix = Fixture()
        let file = fix.addFile("/Users/test/Library/Caches/app/blob")

        let operation = await fix.run(fix.cleaner(trash: fix.storeTrash()), [fix.item(file)])

        XCTAssertEqual(operation?.results.first?.status, .movedToTrash)
    }
}
