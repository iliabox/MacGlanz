// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzClean
import MacGlanzCore
import Synchronization

/// Records calls instead of touching any file. `failing` paths throw `trashFailed`.
public final class SpyTrashService: TrashService {
    public struct Calls: Sendable, Equatable {
        public var moved: [URL] = []
        public var restored: [URL] = []
    }

    private let state = Mutex(Calls())
    private let failing: Set<URL>
    private let failingRestores: Set<URL>

    /// `failing` paths cannot be moved to the Trash; `failingRestores` cannot be put back.
    public init(failing: Set<URL> = [], failingRestores: Set<URL> = []) {
        self.failing = failing
        self.failingRestores = failingRestores
    }

    public var calls: Calls { state.withLock { $0 } }

    public func moveToTrash(_ path: URL) throws -> URL {
        if failing.contains(path) { throw MacGlanzError.trashFailed(path, underlying: "test failure") }
        state.withLock { $0.moved.append(path) }
        return URL(filePath: "/test-trash", directoryHint: .isDirectory).appending(component: path.lastPathComponent)
    }

    @discardableResult
    public func restore(_ trashURL: URL, to destination: URL) throws -> URL {
        if failingRestores.contains(destination) {
            throw MacGlanzError.restoreFailed(destination, underlying: "test failure")
        }
        state.withLock { $0.restored.append(destination) }
        return destination
    }
}

/// History kept in memory. `failsToRecord` simulates an unwritable history file.
public final class InMemoryHistoryStore: HistoryStore {
    private let state = Mutex<[CleanOperation]>([])
    private let failsToRecord: Bool

    public init(failsToRecord: Bool = false) {
        self.failsToRecord = failsToRecord
    }

    public func record(_ operation: CleanOperation) throws {
        if failsToRecord { throw CocoaError(.fileWriteNoPermission) }
        state.withLock { $0.append(operation) }
    }

    public func operations() throws -> [CleanOperation] {
        state.withLock { $0 }
    }

    public func operation(id: UUID) throws -> CleanOperation? {
        state.withLock { operations in operations.first { $0.id == id } }
    }

    public func markUndone(id: UUID, at date: Date) throws {
        state.withLock { operations in
            guard let index = operations.firstIndex(where: { $0.id == id }) else { return }
            operations[index] = operations[index].markedUndone(at: date)
        }
    }
}

/// A scanner that returns a fixed report.
public struct StubScanner: Scanning {
    public let name = "stub"
    private let report: ScanReport

    public init(items: [ScanItem]) {
        self.report = ScanReport(
            module: "stub", items: items,
            startedAt: Date(timeIntervalSince1970: 1_700_000_000), finishedAt: Date(timeIntervalSince1970: 1_700_000_010)
        )
    }

    public func scan(_ context: ScanContext, progress: @escaping @Sendable (Double) -> Void) async -> ScanReport {
        progress(1)
        return report
    }
}

/// Records files it was asked to shred instead of touching them.
public final class SpyShredder: FileShredding {
    private let paths = Mutex<[URL]>([])

    public init() {}

    public var shredded: [URL] { paths.withLock { $0 } }

    public func shred(_ path: URL) throws {
        paths.withLock { $0.append(path) }
    }
}

/// Keeps audit events in memory instead of a file.
public final class SpyAuditLog: AuditLogStore {
    private let stored = Mutex<[AuditEvent]>([])

    public init() {}

    public var recorded: [AuditEvent] { stored.withLock { $0 } }

    public func append(_ event: AuditEvent) {
        stored.withLock { $0.append(event) }
    }

    public func events() throws -> [AuditEvent] { recorded }

    public func verify() -> AuditVerification { .valid(lines: recorded.count) }
}
