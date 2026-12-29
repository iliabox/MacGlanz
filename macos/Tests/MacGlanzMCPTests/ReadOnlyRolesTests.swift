// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore
import MacGlanzMCP
import TestingUtilities
import XCTest

/// The agent's server only reads the history: it is given a type that cannot write it. This file
/// stops compiling if the server asks for more.
final class ReadOnlyRolesTests: XCTestCase {
    private struct HistoryReader: HistoryReading {
        func operations() throws -> [CleanOperation] { [] }
        func operation(id: UUID) throws -> CleanOperation? { nil }
    }

    func testTheCleaningToolsNeedOnlyToReadTheHistory() throws {
        let services = CleaningToolServices(cleaner: UnusedCleaner(), history: HistoryReader())

        XCTAssertTrue(try services.history.operations().isEmpty)
    }

    private struct UnusedCleaner: Cleaning {
        func clean(_ items: [ScanItem], confirmed: Bool, dryRun: Bool, actor: AuditActor) -> AsyncStream<CleanProgress> {
            AsyncStream { $0.finish() }
        }

        func undo(_ operation: CleanOperation) async -> [RestoreResult] { [] }
    }
}
