// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore
import Synchronization

/// Disk snapshots as one zlib-compressed JSON file per snapshot in Application Support
/// (SPEC-015 REQ-HST-01/05). Local only (CON-06); writes are atomic; reads tolerate a
/// missing folder (empty) and skip unreadable files.
public final class FileSnapshotStore: SnapshotStore {
    private let folderURL: URL
    private let store: any DirectoryListing & FileDataReading & FileWriting
    private let lock = Mutex(())

    public init(folderURL: URL, store: any DirectoryListing & FileDataReading & FileWriting) {
        self.folderURL = folderURL
        self.store = store
    }

    /// `~/Library/Application Support/<bundle id>/snapshots/`.
    public static func defaultLocation(bundleID: String = "dev.aistra.macglanz") -> URL {
        URL.applicationSupportDirectory
            .appending(component: bundleID, directoryHint: .isDirectory)
            .appending(component: "snapshots", directoryHint: .isDirectory)
    }

    public func save(_ snapshot: DiskSnapshot) throws {
        try lock.withLock { _ in
            try store.createDirectory(at: folderURL)
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .iso8601
            encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
            let compressed = try (encoder.encode(snapshot) as NSData).compressed(using: .zlib)
            let file = folderURL.appending(component: Self.fileName(for: snapshot.takenAt), directoryHint: .notDirectory)
            try store.write(compressed as Data, to: file)
        }
    }

    public func snapshots() throws -> [DiskSnapshot] {
        try lock.withLock { _ in try loadAll().map(\.snapshot) }
    }

    public func prune(keeping policy: RetentionPolicy) throws {
        try lock.withLock { _ in
            let all = try loadAll()
            let keep = Set(policy.select(all.map(\.snapshot)))
            for entry in all where !keep.contains(entry.snapshot) {
                try? store.removeItem(at: entry.file)
            }
        }
    }

    /// Every stored snapshot with its file, newest first.
    private func loadAll() throws -> [(file: URL, snapshot: DiskSnapshot)] {
        guard let entries = try? store.contentsOfDirectory(at: folderURL) else { return [] }
        let names = entries.map { $0.lastPathComponent }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return names
            .filter { $0.hasSuffix(".jsonz") }
            .compactMap { name -> (URL, DiskSnapshot)? in
                let file = folderURL.appending(component: name, directoryHint: .notDirectory)
                guard let data = try? store.data(contentsOf: file),
                      let plain = try? (data as NSData).decompressed(using: .zlib) as Data,
                      let snapshot = try? decoder.decode(DiskSnapshot.self, from: plain)
                else { return nil }
                return (file, snapshot)
            }
            .sorted { $0.snapshot.takenAt > $1.snapshot.takenAt }
    }

    /// Millisecond timestamp + UUID: unique, sortable, no characters a file name cannot hold.
    private static func fileName(for date: Date) -> String {
        "\(Int(date.timeIntervalSince1970 * 1000))-\(UUID().uuidString).jsonz"
    }
}
