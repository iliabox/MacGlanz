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
/// before it, so an edited line is found. Writing never throws: if the file cannot be written the
/// events wait in memory and go out with the next append. Local only (CON-06).
public final class FileAuditLog: AuditLogStore {
    private struct State {
        var lastHash: String?
        var pending: [AuditEvent] = []
    }

    private let fileURL: URL
    private let store: any FileStore
    private let state = Mutex(State())

    public init(fileURL: URL, store: any FileStore) {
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
                var previous = try state.lastHash ?? lastLineHash()
                var text = ""
                for waiting in state.pending {
                    let line = try Self.encode(waiting, previous: previous)
                    text += line + "\n"
                    previous = Self.hash(line)
                }
                try store.append(Data(text.utf8), to: fileURL)
                state.lastHash = previous
                state.pending = []
            } catch {
                state.lastHash = nil
            }
        }
    }

    /// How long events are kept (owner decision 8A).
    public static let retention: TimeInterval = 90 * 86_400

    /// The one exception to append-only (REQ-AUD-03): lines older than `age` are cut from the start,
    /// the rest stay byte-identical, and a `log_rotated` event records how many went.
    public func removeEvents(olderThan age: TimeInterval, now: Date) {
        let cutoff = now.addingTimeInterval(-age)
        state.withLock { state in
            guard let lines = try? Self.lines(of: fileURL, store: store) else { return }
            let kept = Array(lines.drop { line in (try? Self.decode(line).time).map { $0 < cutoff } ?? false })
            let removed = lines.count - kept.count
            guard removed > 0 else { return }
            let rotated = AuditEvent(time: now, type: .logRotated, actor: .user, details: ["removedLines": "\(removed)"])
            guard let last = try? Self.encode(rotated, previous: kept.last.map(Self.hash) ?? "") else { return }
            let text = (kept + [last]).joined(separator: "\n") + "\n"
            do {
                try store.write(Data(text.utf8), to: fileURL)
                state.lastHash = Self.hash(last)
            } catch {
                state.lastHash = nil
            }
        }
    }

    /// Every event in the file, oldest first.
    public func events() throws -> [AuditEvent] {
        try Self.lines(of: fileURL, store: store).map { try Self.decode($0) }
    }

    /// Checks the hash chain line by line.
    public func verify() -> AuditVerification {
        Self.verify(fileURL: fileURL, store: store)
    }

    public static func verify(fileURL: URL, store: any FileStore) -> AuditVerification {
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
        SHA256.hash(data: Data(line.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    static func lines(of url: URL, store: any FileStore) throws -> [String] {
        guard store.exists(url) else { return [] }
        guard let text = String(data: try store.data(contentsOf: url), encoding: .utf8) else {
            throw CocoaError(.fileReadCorruptFile)
        }
        return text.split(separator: "\n").map(String.init)
    }

    private func lastLineHash() throws -> String {
        try Self.lines(of: fileURL, store: store).last.map(Self.hash) ?? ""
    }
}
