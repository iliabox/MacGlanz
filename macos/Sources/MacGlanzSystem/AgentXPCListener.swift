// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore

/// The main app's side of the agent channel (SPEC-010 REQ-MBA-04, contract `MacGlanzAgent.v1`).
/// The agent gets the status as JSON bytes and can ask for the report window; the MCP server asks
/// whether the person said yes to something. Neither gets scan results or files.
/// `NSXPCListener` does not retain its delegate, so the owner must keep this object.
public final class AgentXPCListener: NSObject, NSXPCListenerDelegate, AgentXPCRemote, Sendable {
    private nonisolated(unsafe) let listener: NSXPCListener
    private let currentStatus: @Sendable () async -> AgentStatus
    private let showReport: @Sendable () async -> Void
    private let peerRequirement: String?
    private let approvals: any HumanApprovalChecking

    /// `peerRequirement`: see `AgentCheckInListener`; nil accepts any local process, for tests only.
    public init(
        listener: NSXPCListener, peerRequirement: String? = nil, status: @escaping @Sendable () async -> AgentStatus,
        showReport: @escaping @Sendable () async -> Void,
        approvals: any HumanApprovalChecking = HumanApprovals()
    ) {
        self.approvals = approvals
        self.peerRequirement = peerRequirement
        self.listener = listener
        currentStatus = status
        self.showReport = showReport
        super.init()
        listener.delegate = self
        listener.resume()
    }

    deinit {
        listener.invalidate()
    }

    /// Tells the agent on the other end of `connection` how to reach this listener; false when no
    /// agent answers.
    public func checkIn(over connection: NSXPCConnection) async -> Bool {
        connection.remoteObjectInterface = NSXPCInterface(with: AgentCheckIn.self)
        connection.resume()
        defer { connection.invalidate() }
        return await withCheckedContinuation { continuation in
            let proxy = connection.remoteObjectProxyWithErrorHandler { _ in continuation.resume(returning: false) }
            guard let agent = proxy as? any AgentCheckIn else { return continuation.resume(returning: false) }
            agent.appIsRunning(at: listener.endpoint) { continuation.resume(returning: true) }
        }
    }

    public func listener(_ listener: NSXPCListener, shouldAcceptNewConnection connection: NSXPCConnection) -> Bool {
        if let peerRequirement { connection.setCodeSigningRequirement(peerRequirement) }
        connection.exportedInterface = NSXPCInterface(with: AgentXPCRemote.self)
        connection.exportedObject = self
        connection.resume()
        return true
    }

    public func fetchStatus(reply: @escaping @Sendable (Data) -> Void) {
        Task { [currentStatus] in
            // Data that does not decode reads as "no answer" on the agent's side.
            reply((try? JSONEncoder().encode(await currentStatus())) ?? Data())
        }
    }

    public func openReport(reply: @escaping @Sendable () -> Void) {
        Task { [showReport] in
            await showReport()
            reply()
        }
    }

    public func isApproved(_ key: String, reply: @escaping @Sendable (Bool) -> Void) {
        Task { [approvals] in
            reply(await approvals.isApproved(key))
        }
    }
}
