// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import CryptoKit
import Foundation
import MacGlanzCore
import Synchronization

/// One line of `audit.jsonl`.
struct AuditLine: Codable {
    /// Written as `ts` (REQ-AUD-01).
    let timestamp: String
    let event: AuditEventType
    let actor: AuditActor
    let details: [String: String]
    let prevHash: String

    private enum CodingKeys: String, CodingKey {
        case timestamp = "ts", event, actor, details, prevHash
    }
}

/// The audit log (SPEC-014 REQ-AUD-01/03/07): `audit.jsonl` in Application Support, one JSON
/// object per line, only ever appended to. Each line holds `prevHash`, the SHA-256 of the line
/// before it, so an edited line is found unless it is the last one; lines cut off the end, or a log
/// rewritten with a new chain, are not found either. Writing never throws: if the file cannot be written the
/// events wait in memory and go out with the next append. The app, the CLI and the MCP server write
/// the same file, one at a time. Local only (CON-06).
public final class FileAuditLog: AuditLogStore {
    private struct State {
        /// The hash of the last line and what the file looked like then: reading the whole log for
        /// every event would be slow, but another process may have added lines since.
        var last: (hash: String, file: FileAttributes)?
        var pending: [AuditEvent] = []
    }

    private let fileURL: URL
    private let store: any SharedFileAccess
    private let state = Mutex(State())

    public init(fileURL: URL, store: any SharedFileAccess) {
        self.fileURL = fileURL
        self.store = store
    }

    /// `~/Library/Application Support/<bundle id>/audit.jsonl`.
    public static func defaultLocation(bundleID: String = "dev.aistra.macglanz") -> URL {
        URL.applicationSupportDirectory
            .appending(component: bundleID, directoryHint: .isDirectory)
            .appending(component: "audit.jsonl", directoryHint: .notDirectory)
    }

    /// Events that could not be written yet.
    public var pendingCount: Int { state.withLock { $0.pending.count } }

    public func append(_ event: AuditEvent) {
        state.withLock { state in
            state.pending.append(event)
            do {
                try store.withExclusiveAccess(to: fileURL) {
                    var previous = try lastLineHash(cached: state.last)
                    var text = ""
                    for waiting in state.pending {
                        let line = try Self.encode(waiting, previous: previous)
                        text += line + "\n"
                        previous = Self.hash(line)
                    }
                    try store.append(Data(text.utf8), to: fileURL)
                    state.pending = []
                    state.last = currentFile().map { (previous, $0) }
                }
            } catch {
                state.last = nil
            }
        }
    }

    /// How long events are kept.
    public static let retention: TimeInterval = 90 * 86_400

    /// The one exception to append-only (REQ-AUD-03): lines older than `age` are cut from the start,
    /// the rest stay byte-identical, and a `log_rotated` event records how many went.
    public func removeEvents(olderThan age: TimeInterval, now: Date) {
        let cutoff = now.addingTimeInterval(-age)
        guard store.exists(fileURL) else { return }
        state.withLock { state in
            state.last = nil
            try? store.withExclusiveAccess(to: fileURL) { try rotate(cutoff: cutoff, now: now) }
        }
    }

    private func rotate(cutoff: Date, now: Date) throws {
        let lines = try Self.lines(of: fileURL, store: store)
        let kept = Array(lines.drop { line in (try? Self.decode(line).time).map { $0 < cutoff } ?? false })
        let removed = lines.count - kept.count
        guard removed > 0 else { return }
        let rotated = AuditEvent(time: now, type: .logRotated, actor: .user, details: ["removedLines": "\(removed)"])
        let last = try Self.encode(rotated, previous: kept.last.map(Self.hash) ?? "")
        let text = (kept + [last]).joined(separator: "\n") + "\n"
        try store.write(Data(text.utf8), to: fileURL)
    }

    /// Every event in the file, oldest first.
    public func events() throws -> [AuditEvent] {
        try Self.lines(of: fileURL, store: store).map { try Self.decode($0) }
    }

    /// Checks the hash chain line by line.
    public func verify() -> AuditVerification {
        Self.verify(fileURL: fileURL, store: store)
    }

    public static func verify(fileURL: URL, store: any SharedFileAccess) -> AuditVerification {
        guard let lines = try? lines(of: fileURL, store: store) else { return .broken(line: 1) }
        for index in lines.indices.dropFirst() {
            guard let line = try? JSONDecoder().decode(AuditLine.self, from: Data(lines[index].utf8)),
                  line.prevHash == hash(lines[index - 1])
            else { return .broken(line: index + 1) }
        }
        return .valid(lines: lines.count)
    }

    static func encode(_ event: AuditEvent, previous: String) throws -> String {
        let line = AuditLine(
            timestamp: event.time.formatted(.iso8601), event: event.type, actor: event.actor, details: event.details, prevHash: previous
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        guard let text = String(bytes: try encoder.encode(line), encoding: .utf8) else { throw CocoaError(.fileWriteUnknown) }
        return text
    }

    static func decode(_ text: String) throws -> AuditEvent {
        let line = try JSONDecoder().decode(AuditLine.self, from: Data(text.utf8))
        let time = try Date(line.timestamp, strategy: .iso8601)
        return AuditEvent(time: time, type: line.event, actor: line.actor, details: line.details)
    }

    static func hash(_ line: String) -> String {
        // By hand: `String(format:)` for each byte takes most of the time of checking a long log.
        var text: [UInt8] = []
        text.reserveCapacity(SHA256.byteCount * 2)
        for byte in SHA256.hash(data: Data(line.utf8)) {
            text.append(hexDigits[Int(byte >> 4)])
            text.append(hexDigits[Int(byte & 0x0F)])
        }
        return String(bytes: text, encoding: .utf8) ?? ""
    }

    private static let hexDigits = [UInt8]("0123456789abcdef".utf8)

    static func lines(of url: URL, store: any SharedFileAccess) throws -> [String] {
        guard store.exists(url) else { return [] }
        guard let text = String(data: try store.data(contentsOf: url), encoding: .utf8) else {
            throw CocoaError(.fileReadCorruptFile)
        }
        return text.split(separator: "\n").map(String.init)
    }

    private func currentFile() -> FileAttributes? {
        // A new URL each time: a URL keeps the file attributes it has read once.
        try? store.attributes(of: URL(filePath: fileURL.path(percentEncoded: false), directoryHint: .notDirectory))
    }

    private func lastLineHash(cached: (hash: String, file: FileAttributes)?) throws -> String {
        if let cached, cached.file == currentFile() { return cached.hash }
        return try Self.lines(of: fileURL, store: store).last.map(Self.hash) ?? ""
    }
}
