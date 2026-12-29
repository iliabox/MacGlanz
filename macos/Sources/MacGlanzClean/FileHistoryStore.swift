// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore
import Synchronization

/// Clean history as a JSON file in Application Support (SPEC-004 §5). Writes are atomic. An
/// operation is kept as long as the activity log keeps its events.
public final class FileHistoryStore: HistoryStore {
    private struct Contents: Codable {
        var version = 1
        var operations: [CleanOperation]
    }

    private let fileURL: URL
    private let store: any SharedFileAccess
    private let lock = Mutex(())

    public init(fileURL: URL, store: any SharedFileAccess) {
        self.fileURL = fileURL
        self.store = store
    }

    /// `~/Library/Application Support/<bundle id>/history.json`.
    public static func defaultLocation(bundleID: String = "dev.aistra.macglanz") -> URL {
        URL.applicationSupportDirectory
            .appending(component: bundleID, directoryHint: .isDirectory)
            .appending(component: "history.json", directoryHint: .notDirectory)
    }

    public func record(_ operation: CleanOperation) throws {
        let cutoff = operation.finishedAt.addingTimeInterval(-FileAuditLog.retention)
        try change { operations in
            operations.removeAll { $0.finishedAt < cutoff }
            operations.append(operation)
        }
    }

    public func operations() throws -> [CleanOperation] {
        try lock.withLock { _ in try load() }
    }

    public func operation(id: UUID) throws -> CleanOperation? {
        try operations().first { $0.id == id }
    }

    public func markUndone(id: UUID, at date: Date) throws {
        try change { operations in
            guard let index = operations.firstIndex(where: { $0.id == id }) else { return }
            operations[index] = operations[index].markedUndone(at: date)
        }
    }

    /// Another process may record an operation at the same moment: both must stay.
    private func change(_ transform: (inout [CleanOperation]) -> Void) throws {
        try lock.withLock { _ in
            try store.withExclusiveAccess(to: fileURL) {
                let before = try load()
                var operations = before
                transform(&operations)
                if operations != before { try save(operations) }
            }
        }
    }

    private func load() throws -> [CleanOperation] {
        guard store.exists(fileURL) else { return [] }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(Contents.self, from: store.data(contentsOf: fileURL)).operations
    }

    private func save(_ operations: [CleanOperation]) throws {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try store.createDirectory(at: fileURL.deletingLastPathComponent())
        try store.write(encoder.encode(Contents(operations: operations)), to: fileURL)
    }
}
