// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore
import MacGlanzMCP
import TestingUtilities
import XCTest

/// The agent's server only reads the history and the policies: it is given types that cannot write
/// them. This file stops compiling if the server asks for more.
final class ReadOnlyRolesTests: XCTestCase {
    private struct HistoryReader: HistoryReading {
        func operations() throws -> [CleanOperation] { [] }
        func operation(id: UUID) throws -> CleanOperation? { nil }
    }

    func testTheCleaningToolsNeedOnlyToReadTheHistory() throws {
        let services = CleaningToolServices(cleaner: UnusedCleaner(), history: HistoryReader())

        XCTAssertTrue(try services.history.operations().isEmpty)
    }

    private struct PolicyReader: AgentPolicyReading {
        func policies() throws -> [AgentPolicy] { [] }
        func activePolicy(id: UUID) throws -> AgentPolicy? { nil }
    }

    /// An agent cannot give itself a policy: the server has no way to add one.
    func testApprovalNeedsOnlyToReadThePolicies() throws {
        let services = ApprovalServices(policies: PolicyReader(), approvals: StubApprovalBridge(), human: UnusedHuman())

        XCTAssertTrue(try services.policies.policies().isEmpty)
    }

    private struct UnusedHuman: HumanApprovalChecking {
        func isApproved(_ key: String) async -> Bool { false }
    }

    private struct UnusedCleaner: Cleaning {
        func clean(_ items: [ScanItem], confirmed: Bool, dryRun: Bool, actor: AuditActor) -> AsyncStream<CleanProgress> {
            AsyncStream { $0.finish() }
        }

        func undo(_ operation: CleanOperation) async -> [RestoreResult] { [] }
    }
}
