// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore
import Synchronization

/// Scan reports as one JSON file per report in Application Support (SPEC-011 §10: stored report
/// ids for `clean --report <id>`). Local only; reads tolerate a missing folder (empty). A report is
/// kept as long as the activity log keeps its events.
public final class FileReportStore: ReportStore {
    private let folderURL: URL
    private let store: any DirectoryListing & FileDataReading & FileWriting
    private let lock = Mutex(())

    public init(folderURL: URL, store: any DirectoryListing & FileDataReading & FileWriting) {
        self.folderURL = folderURL
        self.store = store
    }

    /// `~/Library/Application Support/<bundle id>/reports/`.
    public static func defaultLocation(bundleID: String = "dev.aistra.macglanz") -> URL {
        URL.applicationSupportDirectory
            .appending(component: bundleID, directoryHint: .isDirectory)
            .appending(component: "reports", directoryHint: .isDirectory)
    }

    public func save(_ report: ScanReport) throws -> UUID {
        try lock.withLock { _ in
            try store.createDirectory(at: folderURL)
            let id = UUID()
            let file = folderURL.appending(component: "\(id.uuidString).json", directoryHint: .notDirectory)
            try store.write(CLIJSONLike.encode(report), to: file)
            let cutoff = report.finishedAt.addingTimeInterval(-FileAuditLog.retention)
            for stored in loadAll() where stored.report.finishedAt < cutoff {
                try? store.removeItem(at: stored.file)
            }
            return id
        }
    }

    public func report(id: UUID) throws -> ScanReport? {
        lock.withLock { _ in
            let file = folderURL.appending(component: "\(id.uuidString).json", directoryHint: .notDirectory)
            guard let data = try? store.data(contentsOf: file) else { return nil }
            return try? CLIJSONLike.decode(ScanReport.self, from: data)
        }
    }

    public func reports() throws -> [ScanReport] {
        lock.withLock { _ in loadAll().map(\.report).sorted { $0.finishedAt > $1.finishedAt } }
    }

    /// Every readable report with its file.
    private func loadAll() -> [(file: URL, report: ScanReport)] {
        guard let entries = try? store.contentsOfDirectory(at: folderURL) else { return [] }
        return entries.compactMap { entry in
            guard entry.pathExtension == "json",
                  UUID(uuidString: entry.deletingPathExtension().lastPathComponent) != nil,
                  let data = try? store.data(contentsOf: entry),
                  let report = try? CLIJSONLike.decode(ScanReport.self, from: data)
            else { return nil }
            return (entry, report)
        }
    }
}

/// ISO 8601 dates, like the CLI and history write them (SPEC-011 §4).
enum CLIJSONLike {
    static func encode(_ report: ScanReport) throws -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(report)
    }

    static func decode<Value: Decodable>(_ type: Value.Type, from data: Data) throws -> Value {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(type, from: data)
    }
}
