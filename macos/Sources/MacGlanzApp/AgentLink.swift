// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import AppKit
import MacGlanzCore
import MacGlanzSystem
import MacGlanzUI

/// The app's end of the agent channel (SPEC-010 REQ-MBA-04): answers the agent and the MCP server, and
/// checks in with the agent when either of the two starts. It never starts the agent: launchd would launch it for any
/// message to its mach service, so the app only writes to an agent that already runs.
@MainActor
final class AgentLink {
    private let listener: AgentXPCListener
    private let serviceName: String
    private var agentStarts: Task<Void, Never>?

    init(model: AppModel, names: any AgentServiceNameProviding = AppAgentServiceNameProvider()) {
        serviceName = names.serviceName
        listener = AgentXPCListener(
            listener: .anonymous(),
            peerRequirement: XPCPeerRequirement.current(),
            status: {
                await model.menuBar.refresh()
                return await model.agentStatus()
            },
            showReport: {
                await MainActor.run {
                    // No window left (closed, menu bar item on): reopening the app makes a new one.
                    if !MenuBarActions.showMainWindow() { NSWorkspace.shared.open(Bundle.main.bundleURL) }
                }
            },
            approvals: model.agentRequests.humanApprovals
        )
        agentStarts = Task { [listener, serviceName] in
            let started = DistributedNotificationCenter.default().notifications(named: .macGlanzAgentStarted).map { _ in }
            if !NSRunningApplication.runningApplications(withBundleIdentifier: serviceName).isEmpty {
                _ = await listener.checkIn(over: NSXPCConnection(machServiceName: serviceName))
            }
            for await _ in started {
                _ = await listener.checkIn(over: NSXPCConnection(machServiceName: serviceName))
            }
        }
    }

    deinit {
        agentStarts?.cancel()
    }
}
