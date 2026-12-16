// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore
import Synchronization

/// An in-memory `ReportStore` for tests; every test creates its own instance.
public final class InMemoryReportStore: ReportStore, @unchecked Sendable {
    private let state = Mutex<[UUID: ScanReport]>([:])

    public init() {}

    public var stored: [ScanReport] { state.withLock { Array($0.values) } }

    public func save(_ report: ScanReport) throws -> UUID {
        let id = UUID()
        state.withLock { $0[id] = report }
        return id
    }

    public func report(id: UUID) throws -> ScanReport? {
        state.withLock { $0[id] }
    }

    public func reports() throws -> [ScanReport] {
        state.withLock { $0.values.sorted { $0.finishedAt > $1.finishedAt } }
    }
}
