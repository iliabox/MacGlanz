// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzClean
import MacGlanzCore
import TestingUtilities
import XCTest

/// SPEC-016 REQ-MCP-13: agent policies as a JSON file. A damaged file is never overwritten —
/// changes are refused until the user fixes or removes it. A mock store only, never a real file.
final class FileAgentPolicyStoreTests: XCTestCase {
    private let file = URL(filePath: "/store/agent-policies.json", directoryHint: .notDirectory)
    private static let time = Date(timeIntervalSince1970: 1_800_000_000)

    private func policy(_ label: String, cap: Int64 = 1000) -> AgentPolicy {
        AgentPolicy(label: label, capBytes: cap, createdAt: Self.time)
    }

    func testAPolicyIsAddedAndSurvivesARestart() throws {
        let store = MockFileStore()
        let policy = policy("nightly", cap: 5000)

        try FileAgentPolicyStore(fileURL: file, store: store).add(policy)

        let reloaded = try FileAgentPolicyStore(fileURL: file, store: store).policies()
        XCTAssertEqual(reloaded, [policy])
        XCTAssertEqual(try FileAgentPolicyStore(fileURL: file, store: store).activePolicy(id: policy.id), policy)
    }

    func testARevokedPolicyIsListedButNoLongerActive() throws {
        let store = MockFileStore()
        let store1 = FileAgentPolicyStore(fileURL: file, store: store)
        let policy = policy("old")
        try store1.add(policy)

        try FileAgentPolicyStore(fileURL: file, store: store).revoke(id: policy.id, at: Self.time)

        let reloaded = FileAgentPolicyStore(fileURL: file, store: store)
        XCTAssertEqual(try reloaded.policies(), [policy.revoked(at: Self.time)])
        XCTAssertNil(try reloaded.activePolicy(id: policy.id), "a revoked policy approves nothing")
    }

    func testARunningServerSeesARevokedPolicyAtOnce() throws {
        let store = MockFileStore()
        let server = FileAgentPolicyStore(fileURL: file, store: store)
        let cli = FileAgentPolicyStore(fileURL: file, store: store)
        let policy = policy("agent")
        try cli.add(policy)
        XCTAssertEqual(try server.activePolicy(id: policy.id), policy)

        try cli.revoke(id: policy.id, at: Self.time)
        XCTAssertNil(try server.activePolicy(id: policy.id))

        try server.add(self.policy("second"))
        XCTAssertNil(try cli.activePolicy(id: policy.id), "a change by the other process does not bring it back")
        XCTAssertEqual(try cli.policies().count, 2)
    }

    func testRevokingAnUnknownIDChangesNothing() throws {
        let store = MockFileStore()
        let policy = policy("kept")
        try FileAgentPolicyStore(fileURL: file, store: store).add(policy)
        let unknown = UUID(uuidString: "FFFFFFFF-FFFF-FFFF-FFFF-FFFFFFFFFFFF")!

        try FileAgentPolicyStore(fileURL: file, store: store).revoke(id: unknown, at: Self.time)

        XCTAssertEqual(try FileAgentPolicyStore(fileURL: file, store: store).policies(), [policy])
    }

    func testActivePolicyIsNilForAnUnknownID() throws {
        let store = MockFileStore()
        let unknown = UUID(uuidString: "FFFFFFFF-FFFF-FFFF-FFFF-FFFFFFFFFFFF")!
        XCTAssertNil(try FileAgentPolicyStore(fileURL: file, store: store).activePolicy(id: unknown))
    }

    func testADamagedFileRefusesEveryChangeAndIsNeverOverwritten() throws {
        let store = MockFileStore()
        let damaged = Data("{ not json".utf8)
        store.addFileData("/store/agent-policies.json", damaged)
        let reader = FileAgentPolicyStore(fileURL: file, store: store)

        XCTAssertThrowsError(try reader.policies()) { error in
            XCTAssertEqual((error as NSError).code, CocoaError.fileReadCorruptFile.rawValue)
        }
        XCTAssertThrowsError(try reader.add(policy("nightly"))) { error in
            XCTAssertEqual((error as NSError).code, CocoaError.fileReadCorruptFile.rawValue)
        }
        XCTAssertThrowsError(try reader.revoke(id: UUID(), at: Self.time))
        XCTAssertEqual(try store.data(contentsOf: file), damaged, "the damaged file was not overwritten")
    }

    func testDefaultLocationPointsIntoApplicationSupportUnderTheBundleID() {
        let url = FileAgentPolicyStore.defaultLocation(bundleID: "com.example.test")

        XCTAssertEqual(url.lastPathComponent, "agent-policies.json")
        XCTAssertEqual(url.deletingLastPathComponent().lastPathComponent, "com.example.test")
    }
}
