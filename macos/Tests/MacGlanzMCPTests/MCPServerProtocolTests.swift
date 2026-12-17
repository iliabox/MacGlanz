// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore
import MacGlanzMCP
import Synchronization
import TestingUtilities
import XCTest

/// SPEC-016 §6: the server loop and the remaining protocol methods (ping, resources, prompts)
/// and the tool argument validation (REQ-MCP-10), over the shared in-memory harness.
final class MCPServerProtocolTests: XCTestCase {
    /// One JSON-RPC request line, so the call sites stay readable.
    private func rpc(_ id: Int, _ method: String, _ params: String = "") -> String {
        params.isEmpty
            ? "{\"jsonrpc\":\"2.0\",\"id\":\(id),\"method\":\"\(method)\"}"
            : "{\"jsonrpc\":\"2.0\",\"id\":\(id),\"method\":\"\(method)\",\"params\":\(params)}"
    }

    private func read(_ harness: MCPTestHarness, _ id: Int, _ uri: String) async -> [String: JSONValue] {
        await harness.call(rpc(id, "resources/read", "{\"uri\":\"\(uri)\"}"))
    }

    private func text(of reply: [String: JSONValue]) -> String {
        reply["result"]?["contents"]?.arrayValue?.first?["text"]?.stringValue ?? ""
    }

    // MARK: The loop and the basic methods (REQ-MCP-01/10)

    func testLoopAnswersEveryLineUntilTheInputEnds() async throws {
        let harness = MCPTestHarness(items: [])
        let transport = InMemoryMCPTransport(messages: [
            rpc(1, "initialize", "{}"),
            "{\"jsonrpc\":\"2.0\",\"method\":\"notifications/initialized\"}",
            rpc(2, "ping"),
            rpc(3, "bogus")
        ])

        try await harness.server.loop(transport: transport)

        let sent = transport.sentMessages
        XCTAssertEqual(sent.count, 3, "the notification gets no reply")
        XCTAssertEqual(sent[0]["id"]?.intValue, 1)
        XCTAssertNotNil(sent[0]["result"])
        XCTAssertEqual(sent[1]["id"]?.intValue, 2)
        XCTAssertEqual(sent[1]["result"]?.objectValue?.isEmpty, true)
        XCTAssertEqual(sent[2]["id"]?.intValue, 3)
        XCTAssertEqual(sent[2]["error"]?.objectValue?["code"]?.intValue, Int64(JSONRPC.methodNotFound))
    }

    func testPingRepliesAnEmptyResult() async {
        let harness = MCPTestHarness(items: [])
        let reply = await harness.call(rpc(7, "ping"))
        XCTAssertEqual(reply["id"]?.intValue, 7)
        XCTAssertEqual(reply["result"]?.objectValue?.isEmpty, true)
    }

    func testAParseErrorWithAStringIDStillGetsAReply() async {
        let harness = MCPTestHarness(items: [])
        let line = "{\"jsonrpc\":\"2.0\",\"id\":\"abc-1\",\"method\":\"tools/call\",\"params\":{broken"
        let reply = await harness.call(line)
        XCTAssertEqual(reply["id"]?.stringValue, "abc-1")
        XCTAssertEqual(reply["error"]?.objectValue?["code"]?.intValue, Int64(JSONRPC.parseError))
    }

    // MARK: Resources (resources/list, resources/read)

    func testResourcesAreListedAndRead() async {
        let harness = MCPTestHarness(items: [])
        let list = await harness.call(rpc(1, "resources/list"))
        let uris = list["result"]?["resources"]?.arrayValue?.compactMap { $0["uri"]?.stringValue }
        XCTAssertEqual(uris, ["macglanz://health", "macglanz://history", "macglanz://report/latest"])

        let health = await read(harness, 2, "macglanz://health")
        let contents = health["result"]?["contents"]?.arrayValue
        XCTAssertEqual(contents?.first?["uri"]?.stringValue, "macglanz://health")
        XCTAssertEqual(contents?.first?["mimeType"]?.stringValue, "application/json")
        XCTAssertTrue(text(of: health).contains("\"osVersion\":\"26.0\""))

        let history = await read(harness, 3, "macglanz://history")
        XCTAssertEqual(text(of: history), "[]", "no operations yet")

        let latest = await read(harness, 4, "macglanz://report/latest")
        XCTAssertEqual(text(of: latest), "null")
    }

    func testTheLatestReportResourceReturnsTheNewestOperation() async throws {
        let harness = MCPTestHarness(items: [])
        let operation = CleanOperation(
            id: UUID(uuidString: "11111111-1111-1111-1111-111111111111")!,
            startedAt: Date(timeIntervalSince1970: 1_000), finishedAt: Date(timeIntervalSince1970: 1_010),
            dryRun: false, results: []
        )
        try harness.history.record(operation)

        let reply = await read(harness, 1, "macglanz://report/latest")
        let body = try XCTUnwrap(text(of: reply).data(using: .utf8))
        let object = try XCTUnwrap(try JSONDecoder().decode(JSONValue.self, from: body).objectValue)
        XCTAssertEqual(object["id"]?.stringValue, "11111111-1111-1111-1111-111111111111")
    }

    func testReadingAnUnknownResourceOrOneWithoutURIIsAnError() async {
        let harness = MCPTestHarness(items: [])
        let unknown = await read(harness, 1, "macglanz://nope")
        let unknownError = unknown["error"]?.objectValue
        XCTAssertEqual(unknownError?["code"]?.intValue, Int64(JSONRPC.invalidParams))
        XCTAssertTrue((unknownError?["message"]?.stringValue ?? "").contains("RESOURCE_NOT_FOUND"))

        let missing = await harness.call(rpc(2, "resources/read", "{}"))
        let missingError = missing["error"]?.objectValue?["message"]?.stringValue ?? ""
        XCTAssertTrue(missingError.contains("INVALID_PARAMS"))
    }

    // MARK: Prompts (prompts/list, prompts/get)

    func testPromptsAreListedAndFetched() async {
        let harness = MCPTestHarness(items: [])
        let list = await harness.call(rpc(1, "prompts/list"))
        let names = list["result"]?["prompts"]?.arrayValue?.compactMap { $0["name"]?.stringValue }
        XCTAssertEqual(names, ["safe-cleanup", "weekly-maintenance"])

        let safe = await harness.call(rpc(2, "prompts/get", "{\"name\":\"safe-cleanup\"}"))
        let messages = safe["result"]?["messages"]?.arrayValue
        let safeText = messages?.first?["content"]?["text"]?.stringValue ?? ""
        XCTAssertTrue(safeText.contains("plan_clean"))

        let weekly = await harness.call(rpc(3, "prompts/get", "{\"name\":\"weekly-maintenance\"}"))
        XCTAssertNotNil(weekly["result"]?["messages"])

        let unknown = await harness.call(rpc(4, "prompts/get", "{\"name\":\"nope\"}"))
        let unknownError = unknown["error"]?.objectValue?["message"]?.stringValue ?? ""
        XCTAssertTrue(unknownError.contains("PROMPT_NOT_FOUND"))
        let missing = await harness.call(rpc(5, "prompts/get", "{}"))
        let missingError = missing["error"]?.objectValue?["message"]?.stringValue ?? ""
        XCTAssertTrue(missingError.contains("INVALID_PARAMS"))
    }

    // MARK: Tool argument validation and the remaining tools (REQ-MCP-10)

    func testLeftoversListsTheFilesOfAnInstalledApp() async {
        let app = AppInfo(bundleID: "com.example.atlas", name: "Atlas", path: URL(filePath: "/Applications/Atlas.app"), version: "3")
        let leftover = Leftover(path: URL(filePath: "/Users/test/Library/Caches/com.example.atlas"), size: 42)
        let harness = MCPTestHarness(items: [], apps: [app], leftovers: ["/Applications/Atlas.app": [leftover]])

        let payload = harness.toolJSON(await harness.callTool("leftovers", ["bundleID": "COM.EXAMPLE.ATLAS"]))
        XCTAssertEqual(payload?["bundleID"]?.stringValue, "com.example.atlas", "bundle ids compare case ignored")
        let found = payload?["leftovers"]?.arrayValue
        XCTAssertEqual(found?.first?["path"]?.stringValue, "/Users/test/Library/Caches/com.example.atlas")
        XCTAssertEqual(found?.first?["size"]?.intValue, 42)

        let missing = await harness.callTool("leftovers", ["bundleID": "com.gone.App"], id: 2)
        let missingError = missing["error"]?.objectValue?["message"]?.stringValue ?? ""
        XCTAssertTrue(missingError.contains("APP_NOT_FOUND"))
        let noArg = await harness.callTool("leftovers", [:], id: 3)
        let noArgError = noArg["error"]?.objectValue?["message"]?.stringValue ?? ""
        XCTAssertTrue(noArgError.contains("INVALID_PARAMS"))
    }

    func testScanWithAnUnknownModuleNamesTheKnownOnes() async {
        let harness = MCPTestHarness(items: [])
        let reply = await harness.callTool("scan", ["modules": ["nope"]])
        let error = reply["error"]?.objectValue
        XCTAssertEqual(error?["code"]?.intValue, Int64(JSONRPC.invalidParams))
        XCTAssertTrue((error?["message"]?.stringValue ?? "").contains("UNKNOWN_MODULE"))
        XCTAssertTrue((error?["message"]?.stringValue ?? "").contains("stub"))
    }

    func testScanRefusesMoreItemsThanTheServerAllows() async {
        let items = [MCPTestHarness.item("/Users/test/Library/Caches/test/a"), MCPTestHarness.item("/Users/test/Library/Caches/test/b")]
        let harness = MCPTestHarness(items: items, maxItemsPerClean: 1)
        let reply = await harness.callTool("scan", ["modules": ["stub"]])
        let message = reply["error"]?.objectValue?["message"]?.stringValue ?? ""
        XCTAssertTrue(message.contains("TOO_MANY_ITEMS"))
    }

    func testMalformedToolArgumentsAreInvalidParams() async {
        let harness = MCPTestHarness(items: [])
        let notString = await harness.callTool("leftovers", ["bundleID": 5])
        let notStringMsg = notString["error"]?.objectValue?["message"]?.stringValue ?? ""
        XCTAssertTrue(notStringMsg.contains("must be a string"))
        let notArray = await harness.callTool("scan", ["modules": "stub"])
        let notArrayMsg = notArray["error"]?.objectValue?["message"]?.stringValue ?? ""
        XCTAssertTrue(notArrayMsg.contains("array of strings"))
        let notNumber = await harness.callTool("scan", ["minSize": "big"])
        let notNumberMsg = notNumber["error"]?.objectValue?["message"]?.stringValue ?? ""
        XCTAssertTrue(notNumberMsg.contains("must be a number"))
    }

    func testHealthToolReportsDiskMemoryAndBattery() async {
        let health = HealthStatus(
            osVersion: "26.0",
            disk: DiskCapacity(total: 1000, available: 250),
            memory: MemoryStatus(total: 16_000, used: 8_000, pressure: .warning),
            battery: BatteryStatus(chargePercent: 55, isCharging: false, cycleCount: 120, healthPercent: 89)
        )
        let harness = MCPTestHarness(items: [], health: health)
        let payload = harness.toolJSON(await harness.callTool("health"))
        XCTAssertEqual(payload?["osVersion"]?.stringValue, "26.0")
        XCTAssertEqual(payload?["disk"]?.objectValue?["availableBytes"]?.intValue, 250)
        XCTAssertEqual(payload?["memory"]?.objectValue?["pressure"]?.stringValue, "warning")
        let battery = payload?["battery"]?.objectValue
        XCTAssertEqual(battery?["chargePercent"]?.intValue, 55)
        XCTAssertEqual(battery?["cycleCount"]?.intValue, 120)
        XCTAssertEqual(battery?["healthPercent"]?.intValue, 89)
    }

    func testDuplicatesToolListsGroupsAndWarnings() async {
        let group = DuplicateGroup(
            hash: "abc", size: 10, original: URL(filePath: "/Users/test/a.bin"), copies: [URL(filePath: "/Users/test/b.bin")]
        )
        let harness = MCPTestHarness(items: [], duplicates: DuplicateResult(groups: [group], warnings: ["unreadable"]))
        let payload = harness.toolJSON(await harness.callTool("duplicates", ["minSize": 1]))
        let groups = payload?["groups"]?.arrayValue
        XCTAssertEqual(groups?.first?["hash"]?.stringValue, "abc")
        XCTAssertEqual(groups?.first?["copies"]?.arrayValue?.compactMap { $0.stringValue }, ["/Users/test/b.bin"])
        XCTAssertEqual(payload?["warnings"]?.arrayValue?.compactMap { $0.stringValue }, ["unreadable"])
    }

    // MARK: Request validation (REQ-MCP-10) and destructive-tool error paths

    func testToolsCallWithoutANameIsInvalidParams() async {
        let harness = MCPTestHarness(items: [])
        let reply = await harness.call(rpc(1, "tools/call", "{\"arguments\":{}}"))
        let error = reply["error"]?.objectValue
        XCTAssertEqual(error?["code"]?.intValue, Int64(JSONRPC.invalidParams))
        XCTAssertTrue((error?["message"]?.stringValue ?? "").contains("INVALID_PARAMS"))
    }

    func testARequestWithoutMethodIsAnInvalidRequestAndABadIDGetsNoReply() async {
        let harness = MCPTestHarness(items: [])
        let noMethod = await harness.call("{\"jsonrpc\":\"2.0\",\"id\":1,\"params\":{}}")
        XCTAssertEqual(noMethod["error"]?.objectValue?["code"]?.intValue, Int64(JSONRPC.invalidRequest))

        // A bad id has nobody to answer to, so the server stays silent (REQ-MCP-10).
        let badID = try? await harness.server.handle(Data("{\"jsonrpc\":\"2.0\",\"id\":[1],\"method\":\"ping\"}".utf8))
        XCTAssertNil(badID)
    }

    func testPlanCleanRefusesMoreItemsThanTheServerAllows() async {
        let items = [MCPTestHarness.item("/Users/test/Library/Caches/test/a"), MCPTestHarness.item("/Users/test/Library/Caches/test/b")]
        let harness = MCPTestHarness(items: items, maxItemsPerClean: 1)
        let reply = await harness.callTool("plan_clean", ["modules": ["stub"]])
        let message = reply["error"]?.objectValue?["message"]?.stringValue ?? ""
        XCTAssertTrue(message.contains("TOO_MANY_ITEMS"))
    }

    func testCleanRejectsATokenThatIsNotForACleanPlan() async throws {
        let harness = MCPTestHarness(items: [MCPTestHarness.item("/Users/test/Library/Caches/test/a")])
        // Record an undoable operation, ask for its undo token, then try it on `clean`.
        let operation = CleanOperation(
            id: UUID(), startedAt: Date(timeIntervalSince1970: 1_000), finishedAt: Date(timeIntervalSince1970: 1_010),
            dryRun: false, results: [CleanResult.moved(
                MCPTestHarness.item("/Users/test/Library/Caches/test/a"), to: URL(filePath: "/Users/test/.Trash/a")
            )]
        )
        try harness.history.record(operation)
        let ask = harness.toolJSON(await harness.callTool("undo", ["operationID": .string(operation.id.uuidString)]))
        let undoToken = try XCTUnwrap(ask?["confirmToken"]?.stringValue)

        let reply = await harness.callTool("clean", ["confirmToken": .string(undoToken), "humanCode": "GLZ-ZZZZ"], id: 2)
        let message = reply["error"]?.objectValue?["message"]?.stringValue ?? ""
        XCTAssertTrue(message.contains("not for a clean plan"))
        XCTAssertTrue(harness.trash.calls.moved.isEmpty)
    }

    func testACancelledHumanCodeFailsTheClean() async throws {
        let harness = MCPTestHarness(items: [MCPTestHarness.item("/Users/test/Library/Caches/test/a")])
        let plan = harness.toolJSON(await harness.callTool("plan_clean", ["modules": ["stub"]]))
        let token = plan?["confirmToken"]?.stringValue ?? ""
        let request = try XCTUnwrap(harness.approvals.pending())
        try harness.approvals.decide(AgentDecision(
            code: request.code, approved: false, decidedAt: Date(timeIntervalSince1970: 1_800_000_000)
        ))

        let reply = await harness.callTool("clean", ["confirmToken": .string(token), "humanCode": .string(request.code)], id: 2)

        XCTAssertTrue((reply["error"]?.objectValue?["message"]?.stringValue ?? "").contains("CONFIRMATION_REQUIRED"))
        XCTAssertTrue(harness.trash.calls.moved.isEmpty, "a cancelled code moves nothing")
    }

    func testUndoRejectsABadUnknownOrNotUndoableOperation() async throws {
        let harness = MCPTestHarness(items: [])

        let badID = await harness.callTool("undo", ["operationID": "not-a-uuid"])
        XCTAssertTrue((badID["error"]?.objectValue?["message"]?.stringValue ?? "").contains("INVALID_PARAMS"))

        let unknown = await harness.callTool("undo", ["operationID": .string(UUID().uuidString)], id: 2)
        XCTAssertTrue((unknown["error"]?.objectValue?["message"]?.stringValue ?? "").contains("NOT_FOUND"))

        let dryRun = CleanOperation(
            id: UUID(), startedAt: Date(timeIntervalSince1970: 1_000), finishedAt: Date(timeIntervalSince1970: 1_010),
            dryRun: true, results: [CleanResult.moved(
                MCPTestHarness.item("/Users/test/Library/Caches/test/a"), to: URL(filePath: "/Users/test/.Trash/a")
            )]
        )
        try harness.history.record(dryRun)
        let notUndoable = await harness.callTool("undo", ["operationID": .string(dryRun.id.uuidString)], id: 3)
        XCTAssertTrue((notUndoable["error"]?.objectValue?["message"]?.stringValue ?? "").contains("NOT_UNDOABLE"))
    }

    func testUndoWithAPolicyIdNeedsNoHumanCode() async throws {
        let harness = MCPTestHarness(items: [MCPTestHarness.item("/Users/test/Library/Caches/test/a")])
        let policy = AgentPolicy(label: "undo-policy", capBytes: 10_000)
        try harness.policies.add(policy)
        let operationID = try harness.recordUndoableOperation()

        let ask = harness.toolJSON(await harness.callTool("undo", ["operationID": .string(operationID.uuidString)]))
        let token = try XCTUnwrap(ask?["confirmToken"]?.stringValue)
        let undone = await harness.callTool("undo", [
            "operationID": .string(operationID.uuidString), "confirmToken": .string(token), "policyId": .string(policy.id.uuidString)
        ], id: 2)

        let results = try XCTUnwrap(harness.toolJSONList(undone))
        XCTAssertNotNil(results.first?["restoredURL"])
        XCTAssertEqual(harness.trash.calls.restored.count, 1)
    }

    func testPingWithAStringIDAnswersWithThatString() async {
        let harness = MCPTestHarness(items: [])
        let reply = await harness.call("{\"jsonrpc\":\"2.0\",\"id\":\"req-9\",\"method\":\"ping\"}")
        XCTAssertEqual(reply["id"]?.stringValue, "req-9")
        XCTAssertNotNil(reply["result"])
    }

    func testCleanWithoutATokenIsInvalidParams() async {
        let harness = MCPTestHarness(items: [])
        let reply = await harness.callTool("clean", ["humanCode": "GLZ-ZZZZ"])
        let error = reply["error"]?.objectValue
        XCTAssertEqual(error?["code"]?.intValue, Int64(JSONRPC.invalidParams))
        XCTAssertTrue((error?["message"]?.stringValue ?? "").contains("Run plan_clean first"))
    }

    func testUndoWithAWrongTokenOrWrongHumanCodeOnTheSecondCallFails() async throws {
        let harness = MCPTestHarness(items: [MCPTestHarness.item("/Users/test/Library/Caches/test/a")])
        let operationID = try harness.recordUndoableOperation()

        let ask = harness.toolJSON(await harness.callTool("undo", ["operationID": .string(operationID.uuidString)]))
        let token = try XCTUnwrap(ask?["confirmToken"]?.stringValue)
        let request = try XCTUnwrap(harness.approvals.pending())

        let wrongToken = await harness.callTool("undo", ["operationID": .string(operationID.uuidString), "confirmToken": "nope"], id: 2)
        XCTAssertTrue((wrongToken["error"]?.objectValue?["message"]?.stringValue ?? "").contains("Unknown or expired"))

        let wrongCode = await harness.callTool("undo", [
            "operationID": .string(operationID.uuidString), "confirmToken": .string(token), "humanCode": "GLZ-ZZZZ"
        ], id: 3)
        XCTAssertTrue((wrongCode["error"]?.objectValue?["message"]?.stringValue ?? "").contains("CONFIRMATION_REQUIRED"))
        XCTAssertTrue(harness.trash.calls.restored.isEmpty)
        _ = request
    }

    /// SPEC-016 §7: concurrent cleans are serialized; the second gets BUSY.
    func testASecondCleanWhileOneRunsIsBusy() async throws {
        let blocking = BlockingCleaner()
        let busyHarness = MCPTestHarness(
            items: [MCPTestHarness.item("/Users/test/Library/Caches/test/a")], cleaner: blocking
        )
        let planOne = busyHarness.toolJSON(await busyHarness.callTool("plan_clean", ["modules": ["stub"]], id: 1))
        let codeOne = try XCTUnwrap(busyHarness.approvals.pending()?.code)
        let planTwo = busyHarness.toolJSON(await busyHarness.callTool("plan_clean", ["modules": ["stub"]], id: 2))
        let codeTwo = try XCTUnwrap(busyHarness.approvals.pending()?.code)
        let tokenOne = planOne?["confirmToken"]?.stringValue ?? ""
        let tokenTwo = planTwo?["confirmToken"]?.stringValue ?? ""

        [codeOne, codeTwo].forEach(busyHarness.approve)
        let first = Task { () -> Bool in
            let reply = await busyHarness.callTool("clean", ["confirmToken": .string(tokenOne), "humanCode": .string(codeOne)], id: 3)
            return reply["error"] != nil
        }
        let started = await blocking.waitUntilStarted()
        XCTAssertTrue(started, "the first clean must reach the cleaner")
        let second = await busyHarness.callTool("clean", ["confirmToken": .string(tokenTwo), "humanCode": .string(codeTwo)], id: 4)

        XCTAssertTrue((second["error"]?.objectValue?["message"]?.stringValue ?? "").contains("BUSY"))
        XCTAssertNil(try busyHarness.approvals.pending(), "a used code leaves the screen even when the clean could not start")
        blocking.finish()
        _ = await first.value
    }
}

/// A cleaner that blocks inside `clean` until released, so a second clean hits the BUSY guard.
private final class BlockingCleaner: Cleaning {
    private let started = Mutex(false)
    private let release = Mutex(false)

    /// Polls up to ~10 seconds; false on timeout so a broken test fails instead of hanging CI.
    func waitUntilStarted() async -> Bool {
        for _ in 0..<5000 {
            if started.withLock({ $0 }) { return true }
            try? await Task.sleep(for: .milliseconds(2))
        }
        return false
    }

    func finish() { release.withLock { $0 = true } }

    func clean(_ items: [ScanItem], confirmed: Bool, dryRun: Bool, actor: AuditActor) -> AsyncStream<CleanProgress> {
        AsyncStream { continuation in
            started.withLock { $0 = true }
            Task.detached {
                while !self.release.withLock({ $0 }) { try? await Task.sleep(for: .milliseconds(2)) }
                continuation.finish()
            }
        }
    }

    func undo(_ operation: CleanOperation) async -> [RestoreResult] { [] }
}
