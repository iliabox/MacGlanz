// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
@testable import MacGlanzClean
import MacGlanzCore
import TestingUtilities
import XCTest

/// SPEC-014 REQ-AUD-01/03/07: one JSON object per line, appended only; each line carries the
/// SHA-256 of the previous line so an edit is found. A mock store only, never a real file.
final class FileAuditLogTests: XCTestCase {
    private let file = URL(filePath: "/store/audit.jsonl", directoryHint: .notDirectory)
    private static let time = Date(timeIntervalSince1970: 2_000_000_000)

    private func event(_ type: AuditEventType, _ details: [String: String] = [:]) -> AuditEvent {
        AuditEvent(time: Self.time, type: type, actor: .user, details: details)
    }

    private func lines(_ store: MockFileStore) throws -> [String] {
        let text = try XCTUnwrap(String(data: store.data(contentsOf: file), encoding: .utf8))
        return text.split(separator: "\n").map(String.init)
    }

    /// Verify Log hashes every line, and a long log has tens of thousands. Compared with writing the
    /// digits through `String(format:)`, which is what made it slow, so no number of seconds counts.
    func testHashingALineDoesNotFormatItByteByByte() {
        XCTAssertEqual(FileAuditLog.hash("abc"), "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
        let lines = (0..<5_000).map { "line \($0)" }
        let clock = ContinuousClock()

        let formatting = clock.measure {
            for _ in lines { _ = (0..<32).map { String(format: "%02x", UInt8($0)) }.joined() }
        }
        let hashing = clock.measure { for line in lines { _ = FileAuditLog.hash(line) } }

        XCTAssertLessThan(hashing, formatting / 3)
    }

    func testEachEventIsOneJSONLine() throws {
        let store = MockFileStore()
        let log = FileAuditLog(fileURL: file, store: store)
        log.append(event(.itemMovedToTrash, ["path": "/Users/test/Library/Caches/x", "size": "12", "ruleID": "caches.user"]))

        let line = try XCTUnwrap(try lines(store).first)
        let object = try XCTUnwrap(try JSONDecoder().decode(JSONValue.self, from: Data(line.utf8)).objectValue)
        XCTAssertEqual(object["event"]?.stringValue, "item_moved_to_trash")
        XCTAssertEqual(object["actor"]?.stringValue, "user")
        XCTAssertEqual(object["ts"]?.stringValue, "2033-05-18T03:33:20Z")
        XCTAssertEqual(object["details"]?.objectValue?["ruleID"]?.stringValue, "caches.user")
        XCTAssertEqual(object["prevHash"]?.stringValue, "")
    }

    func testAppendingNeverChangesEarlierLines() throws {
        let store = MockFileStore()
        let log = FileAuditLog(fileURL: file, store: store)
        log.append(event(.scanStarted))
        let before = try store.data(contentsOf: file)

        FileAuditLog(fileURL: file, store: store).append(event(.scanFinished, ["items": "3"]))

        let after = try store.data(contentsOf: file)
        XCTAssertEqual(after.prefix(before.count), before)
        XCTAssertEqual(try lines(store).count, 2)
    }

    func testTwoRunningProcessesKeepOneChain() throws {
        let store = MockFileStore()
        let app = FileAuditLog(fileURL: file, store: store)
        let server = FileAuditLog(fileURL: file, store: store)
        app.append(event(.scanStarted))
        server.append(event(.scanStarted))
        app.append(event(.scanFinished))
        server.append(event(.scanFinished))

        XCTAssertEqual(app.verify(), .valid(lines: 4))
    }

    func testTheChainValidatesAndFindsAnEditedLine() throws {
        let store = MockFileStore()
        let log = FileAuditLog(fileURL: file, store: store)
        log.append(event(.cleanStarted))
        log.append(event(.itemMovedToTrash, ["path": "/a"]))
        log.append(event(.cleanFinished))
        XCTAssertEqual(FileAuditLog.verify(fileURL: file, store: store), .valid(lines: 3))

        var edited = try lines(store)
        edited[1] = edited[1].replacingOccurrences(of: "/a", with: "/b")
        try store.write(Data((edited.joined(separator: "\n") + "\n").utf8), to: file)

        XCTAssertEqual(FileAuditLog.verify(fileURL: file, store: store), .broken(line: 3), "the next line no longer matches the edited one")
    }

    /// The limit of a chain without a key: no line holds the last one's hash, so what happens at
    /// the end goes unnoticed. The app and the docs promise no more than this.
    func testAChangeAtTheEndOfTheLogIsNotDetected() throws {
        let store = MockFileStore()
        let log = FileAuditLog(fileURL: file, store: store)
        log.append(event(.cleanStarted))
        log.append(event(.itemMovedToTrash, ["path": "/a"]))
        let written = try lines(store)

        let editedLast = [written[0], written[1].replacingOccurrences(of: "/a", with: "/b")]
        for (changed, count) in [(editedLast, 2), ([written[0]], 1)] {
            try store.write(Data((changed.joined(separator: "\n") + "\n").utf8), to: file)
            XCTAssertEqual(FileAuditLog.verify(fileURL: file, store: store), .valid(lines: count))
        }
    }

    func testEventsAreReadBackNewestLast() throws {
        let store = MockFileStore()
        let log = FileAuditLog(fileURL: file, store: store)
        log.append(event(.scanStarted))
        log.append(event(.undo, ["operation": "42"]))

        XCTAssertEqual(try log.events().map(\.type), [.scanStarted, .undo])
        XCTAssertEqual(try log.events().last?.details, ["operation": "42"])
    }

    func testAnUnwritableLogNeverStopsTheApp() throws {
        let store = MockFileStore()
        store.failWrites = true
        let log = FileAuditLog(fileURL: file, store: store)

        log.append(event(.scanStarted))

        XCTAssertEqual(log.pendingCount, 1, "kept in memory to retry")
    }

    func testOldLinesAreCutAfterNinetyDaysAndThatIsLogged() throws {
        let day: TimeInterval = 86_400
        let store = MockFileStore()
        let log = FileAuditLog(fileURL: file, store: store)
        for offset in [0, 100, 150] as [TimeInterval] {
            log.append(AuditEvent(time: Self.time + offset * day, type: .scanStarted, actor: .user))
        }
        let kept = Array(try lines(store).suffix(2))

        log.removeEvents(olderThan: FileAuditLog.retention, now: Self.time + 150 * day)

        let after = try lines(store)
        XCTAssertEqual(Array(after.prefix(2)), kept, "kept lines stay byte-identical")
        XCTAssertEqual(try log.events().last?.type, .logRotated)
        XCTAssertEqual(try log.events().last?.details, ["removedLines": "1"])
        XCTAssertEqual(FileAuditLog.verify(fileURL: file, store: store), .valid(lines: 3))
        XCTAssertEqual(FileAuditLog.retention, 90 * day)
    }

    func testNothingOldMeansNoRewrite() throws {
        let store = MockFileStore()
        let log = FileAuditLog(fileURL: file, store: store)
        log.append(event(.scanStarted))
        let before = try store.data(contentsOf: file)

        log.removeEvents(olderThan: FileAuditLog.retention, now: Self.time)

        XCTAssertEqual(try store.data(contentsOf: file), before)
        XCTAssertTrue(store.written.isEmpty, "no rewrite happened")
    }

    func testVerifyOfAMissingFileIsValidWithZeroLines() {
        let store = MockFileStore()
        XCTAssertEqual(FileAuditLog.verify(fileURL: file, store: store), .valid(lines: 0))
        XCTAssertEqual(FileAuditLog(fileURL: file, store: store).verify(), .valid(lines: 0))
    }

    func testVerifyOfAnUnreadableFileIsBrokenAtLineOne() {
        let store = MockFileStore()
        store.addFile("/store/audit.jsonl", size: 10) // a file node without data cannot be read
        XCTAssertEqual(FileAuditLog.verify(fileURL: file, store: store), .broken(line: 1))
    }

    func testEventsThrowOnACorruptLine() throws {
        let store = MockFileStore()
        let log = FileAuditLog(fileURL: file, store: store)
        log.append(event(.scanStarted))
        try store.write(Data("{ not json\n".utf8), to: file)

        XCTAssertThrowsError(try log.events())
    }

    func testRemoveEventsOnAMissingFileDoesNothing() {
        let store = MockFileStore()
        FileAuditLog(fileURL: file, store: store).removeEvents(olderThan: FileAuditLog.retention, now: Self.time)
        XCTAssertFalse(store.exists(file))
        XCTAssertTrue(store.written.isEmpty)
    }

    func testARemoveThatCannotBeWrittenNeverThrows() throws {
        let day: TimeInterval = 86_400
        let store = MockFileStore()
        let log = FileAuditLog(fileURL: file, store: store)
        log.append(AuditEvent(time: Self.time - 200 * day, type: .scanStarted, actor: .user))
        store.failWrites = true

        log.removeEvents(olderThan: FileAuditLog.retention, now: Self.time)

        XCTAssertEqual(try log.events().count, 1, "the rewrite failed, the log is untouched")
    }

    func testANonUTF8LogFileIsCorrupt() {
        let store = MockFileStore()
        store.addFileData("/store/audit.jsonl", Data([0xFF, 0xFE, 0x00]))

        XCTAssertEqual(FileAuditLog.verify(fileURL: file, store: store), .broken(line: 1))
        XCTAssertThrowsError(try FileAuditLog(fileURL: file, store: store).events())
    }
}
