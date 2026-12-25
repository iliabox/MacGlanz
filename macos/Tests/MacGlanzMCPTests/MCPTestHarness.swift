// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzClean
import MacGlanzCore
import MacGlanzMCP
import Synchronization
import TestingUtilities
import XCTest

/// One JSON-RPC test double per protocol: fixed scan modules, health, duplicates.
struct StubModules: ScanModuleProviding {
    let items: [ScanItem]
    /// What "rooted" finds when it starts from each folder; nil stands for no folder.
    var byRoot: [String?: [ScanItem]] = [:]
    /// The person's own files, found by "everything" only.
    var personal: [ScanItem] = []
    var moduleNames: [String] { ["stub", "everything"] }
    var defaultScanModules: [String] { ["everything"] }
    var defaultPlanModules: [String] { ["stub"] }
    func scanner(for module: String, root: URL?) throws -> (any Scanning)? {
        switch module {
        case "stub": StubScanner(items: items)
        case "rooted": StubScanner(items: byRoot[root.map { PathMath.path(of: $0) }] ?? [])
        case "everything": StubScanner(items: items + personal)
        default: nil
        }
    }
}

struct StubHealth: HealthChecking {
    let result: HealthStatus

    init(_ result: HealthStatus = HealthStatus(
        osVersion: "26.0", disk: DiskCapacity(total: 1_000_000_000_000, available: 500_000_000_000), memory: nil, battery: nil
    )) {
        self.result = result
    }

    func status() -> HealthStatus { result }
}

struct StubDuplicates: DuplicateFinding {
    let result: DuplicateResult

    init(_ result: DuplicateResult = DuplicateResult(groups: [], warnings: [])) {
        self.result = result
    }

    func findDuplicates(_ context: ScanContext, progress: @escaping @Sendable (Double) -> Void) async -> DuplicateResult {
        result
    }
}

/// Records audit events in memory instead of a file.
final class MCPAuditSpy: AuditLogging {
    private let state = Mutex<[AuditEvent]>([])
    func append(_ event: AuditEvent) { state.withLock { $0.append(event) } }
    var events: [AuditEvent] { state.withLock { $0 } }
}

/// A ready-to-drive `MCPServer` with spy Trash/audit and stub services (SPEC-016 §9).
/// Every instance is fresh; nothing is shared between tests. All mutable state is mutex-guarded.
final class MCPTestHarness: @unchecked Sendable {
    let items: [ScanItem]
    let trash = SpyTrashService()
    let history = InMemoryHistoryStore()
    let audit = MCPAuditSpy()
    let policies = StubAgentPolicyStore()
    let approvals = StubApprovalBridge()
    /// What the person said yes to in the running app.
    let human = HumanApprovals()
    let server: MCPServer
    let confirmations: ConfirmationService
    let transport = InMemoryMCPTransport()

    init(
        items: [ScanItem], byRoot: [String?: [ScanItem]] = [:], personal: [ScanItem] = [],
        rules: RuleSet? = nil, clock: any Clock = SystemClock(),
        apps: [AppInfo] = [], leftovers: [String: [Leftover]] = [:],
        health: HealthStatus? = nil, duplicates: DuplicateResult? = nil, maxItemsPerClean: Int = 10_000,
        maxItemsPerScan: Int = 1_000,
        cleaner: (any Cleaning)? = nil, rulesError: (any Error)? = nil, restrictions: CleanRestrictions = .none,
        activity: (any ActivityChecking)? = nil
    ) {
        self.items = items
        let fileSystem = MockFileStore()
        for item in items { fileSystem.addFile(PathMath.path(of: item.path), size: item.size) }
        let home = URL(filePath: "/Users/test", directoryHint: .isDirectory)
        let engine = cleaner ?? Cleaner.testing(
            trash: trash, history: history, fileSystem: fileSystem, homeDirectory: home, audit: audit,
            restrictions: restrictions
        )
        let rules = rules ?? {
            guard let rule = try? PathRule(
                id: "test.cache", summary: "Test cache", safety: .safe, rootPath: "~/Library/Caches/test",
                pattern: "**", source: "test", homeDirectory: home
            ) else {
                XCTFail("Invalid test rule")
                return RuleSet(rules: [])
            }
            return RuleSet(rules: [rule])
        }()
        let services = MCPServices(
            modules: StubModules(items: items, byRoot: byRoot, personal: personal),
            cleaner: engine,
            history: history,
            audit: audit,
            policies: policies,
            approvals: approvals,
            human: human,
            rules: {
                if let rulesError { throw rulesError }
                return rules
            },
            health: StubHealth(health ?? HealthStatus(
                osVersion: "26.0", disk: DiskCapacity(total: 1_000_000_000_000, available: 500_000_000_000),
                memory: nil, battery: nil
            )),
            duplicates: StubDuplicates(duplicates ?? DuplicateResult(groups: [], warnings: [])),
            apps: StubAppIndex(apps),
            leftovers: StubLeftoverLocator(leftovers),
            homeDirectory: home,
            clock: clock,
            maxItemsPerClean: maxItemsPerClean,
            maxItemsPerScan: maxItemsPerScan,
            restrictions: restrictions,
            activity: activity
        )
        confirmations = ConfirmationService(clock: clock)
        server = MCPServer(services: services, confirmations: confirmations)
    }

    /// The human presses Approve in MacGlanz on the request with `code`.
    func approve(_ code: String) {
        guard let request = try? approvals.pending(), request.code == code else {
            return XCTFail("\(code) is not on the screen")
        }
        human.grant(request.approvalKey)
    }

    /// The human allows a policy in MacGlanz.
    func allow(_ policy: AgentPolicy) {
        XCTAssertNoThrow(try policies.add(policy))
        human.grant(policy.approvalKey)
    }

    /// Sends one JSON-RPC line and returns the reply object (fails the test on a transport error).
    func call(_ line: String) async -> [String: JSONValue] {
        transport.push(line)
        let reply = try? await server.handle(Data(line.utf8))
        guard let reply,
              let object = try? JSONDecoder().decode(JSONValue.self, from: reply).objectValue else {
            XCTFail("No JSON reply for: \(line)")
            return [:]
        }
        return object
    }

    func callTool(_ name: String, _ arguments: [String: JSONValue] = [:], id: Int = 1) async -> [String: JSONValue] {
        let argumentsJSON = try? JSONEncoder().encode(JSONValue.object(arguments))
        let argumentsText = argumentsJSON.flatMap { String(bytes: $0, encoding: .utf8) } ?? "{}"
        let line = "{\"jsonrpc\":\"2.0\",\"id\":\(id),\"method\":\"tools/call\","
            + "\"params\":{\"name\":\"\(name)\",\"arguments\":\(argumentsText)}}"
        let reply = await call(line)
        if let error = reply["error"]?.objectValue { return ["error": .object(error)] }
        return reply["result"]?.objectValue ?? [:]
    }

    /// The text content of a tools/call result, decoded as a JSON object.
    func toolJSON(_ result: [String: JSONValue]) -> [String: JSONValue]? {
        guard let content = result["content"]?.arrayValue,
              let text = content.first?["text"]?.stringValue,
              let data = text.data(using: .utf8),
              let object = try? JSONDecoder().decode(JSONValue.self, from: data).objectValue else { return nil }
        return object
    }

    /// The text content of a tools/call result, decoded as a JSON array of objects.
    func toolJSONList(_ result: [String: JSONValue]) -> [[String: JSONValue]]? {
        guard let content = result["content"]?.arrayValue,
              let text = content.first?["text"]?.stringValue,
              let data = text.data(using: .utf8),
              let array = try? JSONDecoder().decode([JSONValue].self, from: data) else { return nil }
        return array.compactMap { $0.objectValue }
    }

    static func item(_ path: String, size: Int64 = 1000, ruleID: String? = "test.cache", skipReason: SkipReason? = nil) -> ScanItem {
        ScanItem(
            path: URL(filePath: path), size: size, category: .systemJunk, ruleID: ruleID, skipReason: skipReason,
            fileID: MockFileStore.identity(forPath: path)
        )
    }

    /// Records one undoable operation in the history and returns its id.
    func recordUndoableOperation() throws -> UUID {
        let operation = CleanOperation(
            id: UUID(), startedAt: Date(timeIntervalSince1970: 1_000), finishedAt: Date(timeIntervalSince1970: 1_010),
            dryRun: false, results: [CleanResult.moved(
                MCPTestHarness.item("/Users/test/Library/Caches/test/a"), to: URL(filePath: "/Users/test/.Trash/a")
            )]
        )
        try history.record(operation)
        return operation.id
    }
}
