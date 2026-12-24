// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore
import MacGlanzSystem
import Synchronization
import XCTest

/// SPEC-010 REQ-MBA-04 over real XPC: an anonymous listener in this process stands in for the mach
/// service, so every message crosses `NSXPCConnection` as it does between the app and the agent.
final class AgentXPCTests: XCTestCase {
    private static let status = AgentStatus(
        cpuPercent: 12.5, ramUsedBytes: 8_000, freeDiskBytes: 9_000, batteryPercent: nil,
        trashBytes: 3_000, networkBytesPerSecond: 42, appRunning: true
    )

    /// An `NSXPCListenerEndpoint` is made to be handed to other threads and processes.
    private struct Endpoint: @unchecked Sendable {
        let value: NSXPCListenerEndpoint
    }

    private func client(of listener: NSXPCListener, timeout: Duration = .seconds(10)) -> AgentXPCClient {
        let endpoint = Endpoint(value: listener.endpoint)
        return AgentXPCClient(timeout: timeout) { NSXPCConnection(listenerEndpoint: endpoint.value) }
    }

    func testTheStatusCrossesTheConnectionEveryTime() async {
        let listener = NSXPCListener.anonymous()
        let host = AgentXPCListener(listener: listener, status: { Self.status }, showReport: {})
        let client = client(of: listener)

        let first = await client.status()
        let second = await client.status()

        XCTAssertEqual(first, Self.status)
        XCTAssertEqual(second, Self.status)
        withExtendedLifetime(host) {}
    }

    func testOpenReportReachesTheApp() async {
        let shown = Mutex(0)
        let listener = NSXPCListener.anonymous()
        let host = AgentXPCListener(listener: listener, status: { Self.status }, showReport: { shown.withLock { $0 += 1 } })

        let reached = await client(of: listener).openReport()

        XCTAssertTrue(reached)
        XCTAssertEqual(shown.withLock { $0 }, 1)
        withExtendedLifetime(host) {}
    }

    func testWithoutTheAppNothingIsReachableAndNothingCrashes() async {
        let client = AgentXPCClient { NSXPCConnection(machServiceName: "dev.aistra.macglanz.tests.\(UUID().uuidString)") }

        let status = await client.status()
        let reached = await client.openReport()

        XCTAssertNil(status)
        XCTAssertFalse(reached, "the agent then launches the app")
    }

    func testAnAppThatQuitIsNotReachable() async {
        let listener = NSXPCListener.anonymous()
        var host: AgentXPCListener? = AgentXPCListener(listener: listener, status: { Self.status }, showReport: {})
        let client = client(of: listener)
        let before = await client.status()
        XCTAssertNotNil(before)
        XCTAssertNotNil(host)

        weak let released = host
        host = nil
        // The first connection keeps its exported object until XPC has torn it down.
        for _ in 0..<500 where released != nil { try? await Task.sleep(for: .milliseconds(10)) }
        XCTAssertNil(released, "nothing may keep a listener alive once its owner is gone")

        let after = await client.status()
        XCTAssertNil(after)
    }

    func testTheAgentReachesTheAppOnlyAfterItCheckedIn() async {
        let service = NSXPCListener.anonymous()
        let agent = AgentCheckInListener(listener: service)
        let client = AgentXPCClient(timeout: .seconds(10)) { agent.connectionToApp() }
        let app = AgentXPCListener(listener: .anonymous(), status: { Self.status }, showReport: {})

        let before = await client.status()
        let reachedBefore = await client.openReport()
        let checkedIn = await app.checkIn(over: NSXPCConnection(listenerEndpoint: service.endpoint))
        let after = await client.status()

        XCTAssertNil(before)
        XCTAssertFalse(reachedBefore)
        XCTAssertTrue(checkedIn)
        XCTAssertEqual(after, Self.status)
        withExtendedLifetime(app) {}
    }

    func testCheckingInWithoutAnAgentFails() async {
        let app = AgentXPCListener(listener: .anonymous(), status: { Self.status }, showReport: {})
        let connection = NSXPCConnection(machServiceName: "dev.aistra.macglanz.tests.\(UUID().uuidString)")
        let checkedIn = await app.checkIn(over: connection)
        XCTAssertFalse(checkedIn)
    }

    func testAnAppThatDoesNotAnswerInTimeIsNotReachable() async {
        let listener = NSXPCListener.anonymous()
        let host = AgentXPCListener(
            listener: listener,
            status: {
                try? await Task.sleep(for: .seconds(30))
                return Self.status
            },
            showReport: {}
        )

        let status = await client(of: listener, timeout: .milliseconds(100)).status()

        XCTAssertNil(status)
        withExtendedLifetime(host) {}
    }

    // MARK: The person's answer, asked by the MCP server (SPEC-016 §5)

    /// An app that allows "yes", checked in with an agent.
    private struct Running {
        let agent: AgentCheckInListener
        let app: AgentXPCListener
        /// How to reach the agent.
        let endpoint: Endpoint
    }

    private func appAndAgent() async -> Running {
        let service = NSXPCListener.anonymous()
        let agent = AgentCheckInListener(listener: service)
        let approvals = HumanApprovals()
        approvals.grant("yes")
        let app = AgentXPCListener(listener: .anonymous(), status: { Self.status }, showReport: {}, approvals: approvals)
        _ = await app.checkIn(over: NSXPCConnection(listenerEndpoint: service.endpoint))
        return Running(agent: agent, app: app, endpoint: Endpoint(value: service.endpoint))
    }

    private func approvalClient(of agent: Endpoint, appRequirement: String? = nil) -> AppApprovalClient {
        AppApprovalClient(appRequirement: appRequirement, timeout: .seconds(10), checkInWait: .milliseconds(10)) {
            NSXPCConnection(listenerEndpoint: agent.value)
        }
    }

    func testTheAppsAnswerCrossesTheConnection() async {
        let running = await appAndAgent()
        let client = approvalClient(of: running.endpoint)

        let granted = await client.isApproved("yes")
        let other = await client.isApproved("something else")

        XCTAssertTrue(granted)
        XCTAssertFalse(other)
        withExtendedLifetime(running) {}
    }

    func testAnAppThatIsNotSignedAsRequiredIsNotBelieved() async {
        let running = await appAndAgent()
        let requirement = XPCPeerRequirement.requirement(teamID: "NOSUCHTEAM", identifiers: [AppConstants.bundleID])

        let granted = await approvalClient(of: running.endpoint, appRequirement: requirement).isApproved("yes")

        XCTAssertFalse(granted)
        withExtendedLifetime(running) {}
    }

    func testWithoutAnAppOrAnAgentTheAnswerIsNo() async {
        let service = NSXPCListener.anonymous()
        let agent = AgentCheckInListener(listener: service)
        let noApp = await approvalClient(of: Endpoint(value: service.endpoint)).isApproved("yes")
        let noAgent = await AppApprovalClient(appRequirement: nil, checkInWait: .milliseconds(10)) {
            NSXPCConnection(machServiceName: "dev.aistra.macglanz.tests.\(UUID().uuidString)")
        }.isApproved("yes")

        XCTAssertFalse(noApp)
        XCTAssertFalse(noAgent)
        withExtendedLifetime(agent) {}
    }
}
