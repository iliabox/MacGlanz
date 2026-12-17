// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Darwin
import Foundation
import MacGlanzClean
import MacGlanzCore
import MacGlanzSystem
import XCTest

/// The app, the CLI and the MCP server write the same files. Each store instance here stands for
/// one process: it has its own memory and takes its own lock on a real temporary folder.
final class SharedStoresOnDiskTests: XCTestCase {
    private static let writers = 4
    private static let writesEach = 25

    private func withFolder(_ body: (URL) throws -> Void) throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "MacGlanzShared-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        try body(folder)
    }

    private static func event(_ name: String) -> AuditEvent {
        AuditEvent(time: Date(timeIntervalSince1970: 2_000_000_000), type: .scanStarted, actor: .user, details: ["name": name])
    }

    func testTheAuditChainHoldsWithSeveralWriters() throws {
        try withFolder { folder in
            let file = folder.appending(path: "audit.jsonl", directoryHint: .notDirectory)
            let logs = (0..<Self.writers).map { _ in
                FileAuditLog(fileURL: file, store: FileManagerFileStore(lockTimeout: 60))
            }

            DispatchQueue.concurrentPerform(iterations: Self.writers) { writer in
                for index in 0..<Self.writesEach { logs[writer].append(Self.event("\(writer)-\(index)")) }
            }

            XCTAssertEqual(logs[0].verify(), .valid(lines: Self.writers * Self.writesEach))
            XCTAssertEqual(Set(try logs[0].events().compactMap { $0.details["name"] }).count, Self.writers * Self.writesEach)
        }
    }

    func testNoHistoryEntryIsLostWithSeveralWriters() throws {
        try withFolder { folder in
            let file = folder.appending(path: "history.json", directoryHint: .notDirectory)
            let date = Date(timeIntervalSince1970: 2_000_000_000)

            DispatchQueue.concurrentPerform(iterations: Self.writers) { _ in
                let history = FileHistoryStore(fileURL: file, store: FileManagerFileStore(lockTimeout: 60))
                for _ in 0..<Self.writesEach {
                    try? history.record(CleanOperation(startedAt: date, finishedAt: date, dryRun: false, results: []))
                }
            }

            let history = FileHistoryStore(fileURL: file, store: FileManagerFileStore())
            XCTAssertEqual(try history.operations().count, Self.writers * Self.writesEach)
        }
    }

    /// Another process stops in the middle of a write: the app goes on and writes the event later.
    func testAnEventWaitsInMemoryWhileAnotherProcessHoldsTheLock() throws {
        try withFolder { folder in
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let file = folder.appending(path: "audit.jsonl", directoryHint: .notDirectory)
            let log = FileAuditLog(fileURL: file, store: FileManagerFileStore(lockTimeout: 0.05))
            let other = open(folder.path(percentEncoded: false), O_RDONLY)
            XCTAssertEqual(flock(other, LOCK_EX), 0)

            log.append(Self.event("first"))
            XCTAssertEqual(log.pendingCount, 1)
            XCTAssertFalse(FileManager.default.fileExists(atPath: file.path(percentEncoded: false)))

            close(other)
            log.append(Self.event("second"))
            XCTAssertEqual(try log.events().compactMap { $0.details["name"] }, ["first", "second"])
            XCTAssertEqual(log.verify(), .valid(lines: 2))
        }
    }

    func testAFolderThatCannotBeOpenedIsAnError() throws {
        try withFolder { folder in
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: folder.path(percentEncoded: false))
            defer {
                try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: folder.path(percentEncoded: false))
            }
            let store = FileManagerFileStore()
            XCTAssertThrowsError(try store.withExclusiveAccess(to: folder.appending(path: "history.json")) {
                XCTFail("nothing runs without the lock")
            })
        }
    }
}
