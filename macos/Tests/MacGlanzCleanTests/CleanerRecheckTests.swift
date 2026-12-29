// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzClean
import MacGlanzCore
import MacGlanzSystem
import TestingUtilities
import XCTest

/// SPEC-022 REQ-SEC-03/04: at move time the Cleaner checks again what the scan found hours ago.
final class CleanerRecheckTests: XCTestCase {
    // MARK: SPEC-022 REQ-SEC-03

    /// A folder above the item became a symbolic link after the review: what the path now reaches
    /// is not what was scanned, so nothing moves.
    func testASwappedParentIsSkipped() async throws {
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
        let cleaner = Cleaner.testing(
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

    // MARK: SPEC-022 REQ-SEC-04

    private func tmpItem(_ fix: Fixture, _ path: String, modifiedAt: Date? = nil) -> (ScanItem, URL) {
        fix.store.addFile(path, size: 16, modifiedAt: modifiedAt)
        let url = URL(filePath: path)
        return (ScanItem(path: url, size: 16, category: .systemJunk, ruleID: "tmp.private-tmp"), url)
    }

    private func tmpCleaner(_ fix: Fixture, trash: any TrashService, checker: any OpenFileChecking, now: Date) -> Cleaner {
        Cleaner.testing(
            trash: trash, history: fix.history, fileSystem: fix.store, homeDirectory: fix.home,
            clock: MockClock(now), openFiles: checker
        )
    }

    private static let cleanNow = Date(timeIntervalSince1970: 1_800_000_000)

    func testATmpItemInUseAtCleanIsSkipped() async throws {
        let fix = Fixture()
        let (item, url) = tmpItem(fix, "/private/tmp/work.dat", modifiedAt: Self.cleanNow.addingTimeInterval(-86_400))
        let checker = StubOpenFileChecker(paths: ["/private/tmp/work.dat"])
        let trash = fix.storeTrash()

        let operation = await fix.run(tmpCleaner(fix, trash: trash, checker: checker, now: Self.cleanNow), [item])

        XCTAssertEqual(operation?.results.first?.skipReason, .inUse)
        XCTAssertTrue(fix.store.exists(url))
        XCTAssertEqual(trash.moved, [])
    }

    func testAnOpenTmpFileIsKnownUnderAMagicPrefix() async throws {
        let fix = Fixture()
        let (item, url) = tmpItem(fix, "/.nofollow/private/tmp/work.dat", modifiedAt: Self.cleanNow.addingTimeInterval(-86_400))
        let checker = StubOpenFileChecker(paths: ["/private/tmp/work.dat"])

        let operation = await fix.run(
            tmpCleaner(fix, trash: fix.storeTrash(), checker: checker, now: Self.cleanNow), [item]
        )

        XCTAssertEqual(operation?.results.first?.skipReason, .inUse)
        XCTAssertTrue(fix.store.exists(url))
    }

    func testTmpItemModifiedAfterScanIsSkipped() async throws {
        let fix = Fixture()
        let (item, _) = tmpItem(fix, "/private/tmp/work.dat", modifiedAt: Self.cleanNow.addingTimeInterval(-60))

        let operation = await fix.run(
            tmpCleaner(fix, trash: fix.storeTrash(), checker: StubOpenFileChecker(), now: Self.cleanNow), [item]
        )

        XCTAssertEqual(operation?.results.first?.skipReason, .recentlyModified)
    }

    func testLsofFailureSkipsTmpItems() async throws {
        let fix = Fixture()
        let (item, url) = tmpItem(fix, "/private/tmp/work.dat", modifiedAt: Self.cleanNow.addingTimeInterval(-86_400))
        let checker = StubOpenFileChecker()
        checker.failWith(OpenFileError.lsofFailed(exitCode: 1, output: ""))

        let operation = await fix.run(
            tmpCleaner(fix, trash: fix.storeTrash(), checker: checker, now: Self.cleanNow), [item]
        )

        XCTAssertEqual(operation?.results.first?.skipReason, .inUse, "nobody can say what is open: fail closed")
        XCTAssertTrue(fix.store.exists(url))
    }

    func testAnIdleTmpItemIsMovedAndLsofRunsOnce() async throws {
        let fix = Fixture()
        let (first, _) = tmpItem(fix, "/private/tmp/a", modifiedAt: Self.cleanNow.addingTimeInterval(-86_400))
        let (second, _) = tmpItem(fix, "/private/tmp/b", modifiedAt: Self.cleanNow.addingTimeInterval(-86_400))
        let checker = StubOpenFileChecker(paths: ["/private/tmp/other"])

        let operation = await fix.run(
            tmpCleaner(fix, trash: fix.storeTrash(), checker: checker, now: Self.cleanNow), [first, second]
        )

        XCTAssertEqual(operation?.movedResults.count, 2)
        XCTAssertEqual(checker.calls, 1, "one pass for the whole clean")
    }

    func testNonTmpItemsDoNotRunLsof() async throws {
        let fix = Fixture()
        let file = fix.addFile("/Users/test/Library/Caches/app/blob")
        let checker = StubOpenFileChecker()

        _ = await fix.run(tmpCleaner(fix, trash: fix.storeTrash(), checker: checker, now: Self.cleanNow), [fix.item(file)])

        XCTAssertEqual(checker.calls, 0)
    }
}
