// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCLI
import MacGlanzCore
import TestingUtilities
import XCTest

/// SPEC-016 REQ-MCP-13/§5: `macglanz-cli policy …` and `cancel` — parsing and behavior over stubs.
final class CLIPolicyTests: XCTestCase {
    private let cwd = URL(filePath: "/work", directoryHint: .isDirectory)

    private func parse(_ arguments: String...) throws -> CLICommand {
        try CLIParser.parse(arguments, currentDirectory: cwd, homeDirectory: CLIHarness.home)
    }

    private func usageError(_ arguments: String...) -> String? {
        do {
            _ = try CLIParser.parse(arguments, currentDirectory: cwd, homeDirectory: CLIHarness.home)
            return nil
        } catch let error {
            return error.message
        }
    }

    func testPolicyAllowParsesRulesCapAndLabel() throws {
        let command = try parse("policy", "allow", "--rules", "safe", "--cap", "10GB", "--label", "nightly")
        XCTAssertEqual(command, .policy(.allow(rules: "safe", capBytes: 10_000_000_000, label: "nightly")))
    }

    func testPolicyCapAcceptsPlainBytes() throws {
        let command = try parse("policy", "allow", "--cap", "1048576")
        XCTAssertEqual(command, .policy(.allow(rules: "safe", capBytes: 1_048_576, label: "agent policy")))
    }

    func testPolicyRejectsNonSafeRulesAndBadSizes() {
        XCTAssertNotNil(usageError("policy", "allow", "--rules", "everything", "--cap", "10GB"))
        XCTAssertNotNil(usageError("policy", "allow", "--cap", "a lot"))
        XCTAssertNotNil(usageError("policy", "allow"))
        XCTAssertEqual(try? parse("policy", "list"), .policy(.list))
        XCTAssertEqual(try? parse("policy", "revoke", "some-id"), .policy(.revoke(id: "some-id")))
        XCTAssertNotNil(usageError("policy", "revoke"))
    }

    func testCancelParsesTheCode() throws {
        XCTAssertEqual(try parse("cancel", "GLZ-2345"), .cancel(code: "GLZ-2345"))
        XCTAssertNotNil(usageError("cancel"))
        XCTAssertNotNil(usageError("approve", "GLZ-ABCD"), "a plan is approved only in the app, where it is on the screen")
        XCTAssertNotNil(usageError("cancel", "GLZ-0000")) // 0 is not in the unambiguous alphabet
        XCTAssertNotNil(usageError("cancel", "hello"))
    }

    func testHelpDescribesAllCommandsIncludingMCP() async {
        let harness = CLIHarness()
        let code = await harness.run("--help")
        XCTAssertEqual(code, .success)
        for text in ["macglanz-cli scan", "macglanz-cli clean", "macglanz-cli history", "macglanz-cli undo",
                     "macglanz-cli policy allow", "macglanz-cli policy list", "macglanz-cli policy revoke",
                     "macglanz-cli cancel", "macglanz-mcp"] {
            XCTAssertTrue(harness.console.output.contains(text), "help should mention \(text)")
        }
    }

    func testPolicyAllowListRevokeOverStubStore() async throws {
        let harness = CLIHarness()
        let store = StubAgentPolicyStore()
        let tool = CommandLineTool(services: CLIServices(
            modules: harness.modules, cleaner: harness.cleaner, history: harness.history,
            console: harness.console, readFile: { _ in Data() }, audit: NoAuditLog(),
            policies: store, approvals: StubApprovalBridge(), restrictions: .none
        ))
        let allow = await tool.run(
            ["policy", "allow", "--rules", "safe", "--cap", "1GB", "--label", "nightly"],
            currentDirectory: cwd, homeDirectory: CLIHarness.home
        )
        XCTAssertEqual(allow, .success)
        let stored = try XCTUnwrap(try store.policies().first)
        XCTAssertEqual(stored.capBytes, 1_000_000_000)
        let list = await tool.run(["policy", "list"], currentDirectory: cwd, homeDirectory: CLIHarness.home)
        XCTAssertEqual(list, .success)
        XCTAssertTrue(harness.console.output.contains(stored.id.uuidString))
        let revoke = await tool.run(["policy", "revoke", stored.id.uuidString], currentDirectory: cwd, homeDirectory: CLIHarness.home)
        XCTAssertEqual(revoke, .success)
        XCTAssertEqual(try store.activePolicy(id: stored.id), nil)
    }

    func testCancelRecordsTheDecision() async {
        let harness = CLIHarness()
        let bridge = StubApprovalBridge()
        let tool = CommandLineTool(services: CLIServices(
            modules: harness.modules, cleaner: harness.cleaner, history: harness.history,
            console: harness.console, readFile: { _ in Data() }, audit: NoAuditLog(),
            policies: StubAgentPolicyStore(), approvals: bridge, restrictions: .none
        ))
        let cancel = await tool.run(["cancel", "GLZ-ABCD"], currentDirectory: cwd, homeDirectory: CLIHarness.home)
        XCTAssertEqual(cancel, .success)
        XCTAssertEqual(bridge.decision(for: "GLZ-ABCD")?.approved, false)
    }
}
