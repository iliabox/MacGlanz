// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzClean
import MacGlanzCore
import TestingUtilities
import XCTest

/// SPEC-014 REQ-AUD-01/02 with owner decision 6A: every clean and undo is logged by the Cleaner,
/// with who caused it. A spy log, a spy Trash and an in-memory file system; nothing is moved.
final class CleanerAuditTests: XCTestCase {
    private static let home = URL(filePath: "/Users/test", directoryHint: .isDirectory)

    private struct Setup {
        let cleaner: Cleaner
        let audit: SpyAuditLog
        let items: [ScanItem]
    }

    private func setUp(_ paths: [String]) -> Setup {
        let fileSystem = MockFileStore()
        for path in paths { fileSystem.addFile(path, size: 10) }
        let audit = SpyAuditLog()
        let cleaner = Cleaner.testing(
            trash: SpyTrashService(), history: InMemoryHistoryStore(), fileSystem: fileSystem, homeDirectory: Self.home, audit: audit
        )
        let items = paths.map { ScanItem(path: URL(filePath: $0), size: 10, category: .systemJunk, ruleID: "caches.user") }
        return Setup(cleaner: cleaner, audit: audit, items: items)
    }

    private func run(_ cleaner: Cleaner, _ items: [ScanItem], dryRun: Bool = false, actor: AuditActor = .user) async -> CleanOperation? {
        var operation: CleanOperation?
        for await event in cleaner.clean(items, confirmed: true, dryRun: dryRun, actor: actor) {
            if case .finished(let finished, _) = event { operation = finished }
        }
        return operation
    }

    func testACleanOfThreeItemsIsLoggedLineByLine() async throws {
        let paths = ["/Users/test/Library/Caches/a", "/Users/test/Library/Caches/b", "/Users/test/Library/Caches/c"]
        let setup = setUp(paths)
        let (cleaner, audit, items) = (setup.cleaner, setup.audit, setup.items)

        let operation = await run(cleaner, items)

        XCTAssertEqual(audit.recorded.map(\.type), [.cleanStarted, .itemMovedToTrash, .itemMovedToTrash, .itemMovedToTrash, .cleanFinished])
        let moved = audit.recorded[1]
        XCTAssertEqual(moved.details["path"], "/Users/test/Library/Caches/a")
        XCTAssertEqual(moved.details["size"], "10")
        XCTAssertEqual(moved.details["ruleID"], "caches.user")
        XCTAssertEqual(moved.details["trashURL"], "/test-trash/a")
        XCTAssertEqual(audit.recorded.first?.details["operation"], operation?.id.uuidString)
        XCTAssertEqual(audit.recorded.last?.details["moved"], "3")
        XCTAssertTrue(audit.recorded.allSatisfy { $0.actor == .user })
    }

    func testSkipsAreLoggedWithTheirReason() async throws {
        let setup = setUp(["/Users/test/Library/Caches/a"])
        let (cleaner, audit, items) = (setup.cleaner, setup.audit, setup.items)
        let missing = ScanItem(path: URL(filePath: "/Users/test/Library/Caches/gone"), size: 1, category: .systemJunk)

        _ = await run(cleaner, items + [missing], actor: .schedule)

        let skipped = audit.recorded.first { $0.type == .itemSkipped }
        XCTAssertEqual(skipped?.details["reason"], "notFound")
        XCTAssertEqual(skipped?.actor, .schedule)
    }

    func testADryRunLogsOnlyThatItChecked() async throws {
        let setup = setUp(["/Users/test/Library/Caches/a"])
        let (cleaner, audit, items) = (setup.cleaner, setup.audit, setup.items)

        _ = await run(cleaner, items, dryRun: true)

        XCTAssertEqual(audit.recorded.map(\.type), [.cleanStarted, .cleanFinished])
        XCTAssertEqual(audit.recorded.first?.details["dryRun"], "true")
    }

    func testUndoIsLogged() async throws {
        let setup = setUp(["/Users/test/Library/Caches/a"])
        let (cleaner, audit, items) = (setup.cleaner, setup.audit, setup.items)
        let finished = await run(cleaner, items)
        let operation = try XCTUnwrap(finished)

        _ = await cleaner.undo(operation)

        XCTAssertEqual(audit.recorded.last?.type, .undo)
        XCTAssertEqual(audit.recorded.last?.details["restored"], "1")
        XCTAssertEqual(audit.recorded.last?.details["operation"], operation.id.uuidString)
    }
}
