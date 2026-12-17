// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzClean
import MacGlanzCore
import TestingUtilities
import XCTest

/// SPEC-016 §5: the file channel between the MCP server and the app/CLI — one pending-request
/// file and one decisions file. A mock store only, never a real file.
final class FileAgentApprovalBridgeTests: XCTestCase {
    private let pending = URL(filePath: "/store/mcp-pending.json", directoryHint: .notDirectory)
    private let decisions = URL(filePath: "/store/mcp-decisions.json", directoryHint: .notDirectory)
    private static let time = Date(timeIntervalSince1970: 1_800_000_000)

    private func bridge(_ store: MockFileStore) -> FileAgentApprovalBridge {
        FileAgentApprovalBridge(pendingURL: pending, decisionsURL: decisions, store: store)
    }

    private func request(_ code: String) -> PendingAgentRequest {
        PendingAgentRequest(
            code: code, action: .clean, summary: "Move 2 items (3000 bytes) to the Trash?",
            itemCount: 2, totalBytes: 3000, requestedAt: Self.time
        )
    }

    func testPublishWritesTheRequestAndPendingReadsItBack() throws {
        let store = MockFileStore()
        let bridge = bridge(store)
        let request = request("GLZ-AAAA")

        try bridge.publish(request)

        XCTAssertEqual(try bridge.pending(), request)
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        XCTAssertEqual(try decoder.decode(PendingAgentRequest.self, from: store.data(contentsOf: pending)), request)
    }

    func testARequestFromAnOlderServerHasNoPlaces() throws {
        let store = MockFileStore()
        store.addFileData("/store/mcp-pending.json", Data("""
        {"code": "GLZ-AAAA", "action": "clean", "summary": "Move 2 items?", "itemCount": 2, "totalBytes": 3000,
         "requestedAt": "2026-12-01T10:00:00Z"}
        """.utf8))

        let request = try XCTUnwrap(bridge(store).pending())

        XCTAssertEqual(request.code, "GLZ-AAAA")
        XCTAssertNil(request.locations)
    }

    func testPendingIsNilWhenNothingWasPublished() throws {
        let store = MockFileStore()
        XCTAssertNil(try bridge(store).pending())
    }

    func testADamagedPendingFileThrowsOnRead() throws {
        let store = MockFileStore()
        store.addFileData("/store/mcp-pending.json", Data("{ not json".utf8))

        XCTAssertThrowsError(try bridge(store).pending())
    }

    func testAnUnreadableDecisionsFileLoadsAsEmptyAndIsNeverOverwritten() throws {
        let store = MockFileStore()
        let damaged = Data("{ not json".utf8)
        store.addFileData("/store/mcp-decisions.json", damaged)
        let bridge = bridge(store)

        XCTAssertNil(bridge.decision(for: "GLZ-AAAA"), "a damaged file is ignored, not fatal")
        try bridge.publish(request("GLZ-BBBB"))
        XCTAssertEqual(try bridge.pending()?.code, "GLZ-BBBB")
        XCTAssertEqual(try store.data(contentsOf: decisions), damaged, "decide() would rewrite it, but publish() must not")
    }

    func testPublishNilClearsThePendingFile() throws {
        let store = MockFileStore()
        let bridge = bridge(store)
        try bridge.publish(request("GLZ-AAAA"))
        XCTAssertTrue(store.exists(pending))

        try bridge.publish(nil)

        XCTAssertFalse(store.exists(pending))
        XCTAssertNil(try bridge.pending())
        XCTAssertTrue(store.removed.contains(pending))
    }

    func testDecideRecordsTheDecisionAndPersistsItForTheNextLaunch() throws {
        let store = MockFileStore()
        let decision = AgentDecision(code: "GLZ-AAAA", approved: true, decidedAt: Self.time)

        try bridge(store).decide(decision)

        XCTAssertEqual(bridge(store).decision(for: "GLZ-AAAA"), decision, "a fresh instance loads the decisions file")
        XCTAssertNil(bridge(store).decision(for: "GLZ-BBBB"))
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let list = try decoder.decode([AgentDecision].self, from: try store.data(contentsOf: decisions))
        XCTAssertEqual(list, [decision])
    }

    func testARunningServerSeesAnAnswerFromAnotherProcess() throws {
        let store = MockFileStore()
        let server = bridge(store)
        XCTAssertNil(server.decision(for: "GLZ-AAAA"))

        try bridge(store).decide(AgentDecision(code: "GLZ-AAAA", approved: true, decidedAt: Self.time))
        XCTAssertEqual(server.decision(for: "GLZ-AAAA")?.approved, true)

        try bridge(store).decide(AgentDecision(code: "GLZ-AAAA", approved: false, decidedAt: Self.time))
        XCTAssertEqual(server.decision(for: "GLZ-AAAA")?.approved, false)
    }

    func testTheAppAndTheCLIKeepEachOthersAnswers() throws {
        let store = MockFileStore()
        let app = bridge(store)
        let commandLine = bridge(store)

        try app.decide(AgentDecision(code: "GLZ-AAAA", approved: false, decidedAt: Self.time))
        try commandLine.decide(AgentDecision(code: "GLZ-BBBB", approved: true, decidedAt: Self.time))
        try app.decide(AgentDecision(code: "GLZ-CCCC", approved: true, decidedAt: Self.time))

        XCTAssertEqual(app.decision(for: "GLZ-AAAA")?.approved, false)
        XCTAssertEqual(app.decision(for: "GLZ-BBBB")?.approved, true)
        XCTAssertEqual(commandLine.decision(for: "GLZ-CCCC")?.approved, true)
    }

    func testCancelClearsThePendingRequestAndApproveKeepsIt() throws {
        let store = MockFileStore()
        let bridge = bridge(store)
        try bridge.publish(request("GLZ-AAAA"))

        try bridge.decide(AgentDecision(code: "GLZ-AAAA", approved: true, decidedAt: Self.time))
        XCTAssertEqual(try bridge.pending()?.code, "GLZ-AAAA", "its code stays on the screen until it is used")

        try bridge.decide(AgentDecision(code: "GLZ-AAAA", approved: false, decidedAt: Self.time))
        XCTAssertNil(try bridge.pending(), "a cancelled request no longer waits in the UI")
    }

    func testDecideKeepsOnlyTheHundredMostRecentDecisions() throws {
        let store = MockFileStore()
        let sut = bridge(store)
        for index in 0..<105 {
            let code = String(format: "GLZ-%04d", index)
            try sut.decide(AgentDecision(
                code: code, approved: true, decidedAt: Self.time.addingTimeInterval(TimeInterval(index))
            ))
        }

        XCTAssertNil(bridge(store).decision(for: "GLZ-0000"), "the oldest five fell off")
        XCTAssertNil(bridge(store).decision(for: "GLZ-0004"))
        XCTAssertNotNil(bridge(store).decision(for: "GLZ-0005"))
        XCTAssertNotNil(bridge(store).decision(for: "GLZ-0104"))
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let list = try decoder.decode([AgentDecision].self, from: store.data(contentsOf: decisions))
        XCTAssertEqual(list.count, 100)
        XCTAssertEqual(list.first?.code, "GLZ-0104", "newest first in the file")
    }

    func testDefaultLocationsPointIntoApplicationSupportUnderTheBundleID() {
        let locations = FileAgentApprovalBridge.defaultLocations(bundleID: "com.example.test")

        XCTAssertEqual(locations.pending.lastPathComponent, "mcp-pending.json")
        XCTAssertEqual(locations.decisions.lastPathComponent, "mcp-decisions.json")
        XCTAssertEqual(locations.pending.deletingLastPathComponent(), locations.decisions.deletingLastPathComponent())
        XCTAssertEqual(locations.pending.deletingLastPathComponent().lastPathComponent, "com.example.test")
    }

    func testDefaultBridgeRoundTripsThroughTheDefaultLocations() throws {
        let store = MockFileStore()
        let bridge = FileAgentApprovalBridge.default(store: store, bundleID: "com.example.test")

        try bridge.publish(request("GLZ-CCCC"))

        XCTAssertEqual(try bridge.pending()?.code, "GLZ-CCCC")
        let locations = FileAgentApprovalBridge.defaultLocations(bundleID: "com.example.test")
        XCTAssertTrue(store.exists(locations.pending))
    }
}
