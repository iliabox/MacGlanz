// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore

/// The MCP server's way to ask the running app whether the person said yes (SPEC-016 §5). The agent
/// owns the only mach service, so it says where the app listens; then the app itself is checked by
/// its code signature before its answer counts. No agent, no app, a wrong signature or no answer in
/// time all read as "no".
public struct AppApprovalClient: HumanApprovalChecking {
    /// An endpoint is made to be handed around; it has no state of its own.
    private struct Endpoint: @unchecked Sendable {
        let value: NSXPCListenerEndpoint
    }

    private let agentConnection: @Sendable () -> NSXPCConnection
    private let appRequirement: String?
    private let timeout: Duration
    private let checkInWait: Duration

    /// `appRequirement`: the code signature the app must have; nil accepts any process, for tests
    /// only. `checkInWait`: how long a just started agent gets to hear from the app.
    public init(
        appRequirement: String?, timeout: Duration = AgentXPCClient.defaultTimeout, checkInWait: Duration = .seconds(1),
        agentConnection: @escaping @Sendable () -> NSXPCConnection
    ) {
        self.appRequirement = appRequirement
        self.timeout = timeout
        self.checkInWait = checkInWait
        self.agentConnection = agentConnection
    }

    /// The installed app, signed like this process.
    public static func live(names: any AgentServiceNameProviding = AppAgentServiceNameProvider()) -> AppApprovalClient {
        let serviceName = names.serviceName
        return AppApprovalClient(appRequirement: XPCPeerRequirement.current(identifiers: [AppConstants.bundleID])) {
            NSXPCConnection(machServiceName: serviceName)
        }
    }

    public func isApproved(_ key: String) async -> Bool {
        var endpoint = await appEndpoint()
        if endpoint == nil {
            // Asking may be what started the agent; the app checks in as soon as it hears of it.
            try? await Task.sleep(for: checkInWait)
            endpoint = await appEndpoint()
        }
        guard let endpoint else { return false }
        let connection = NSXPCConnection(listenerEndpoint: endpoint.value)
        if let appRequirement { connection.setCodeSigningRequirement(appRequirement) }
        let approved: Bool? = await XPCCall.once(
            connection, NSXPCInterface(with: AgentXPCRemote.self), timeout: timeout
        ) { (app: any AgentXPCRemote, answer) in
            app.isApproved(key) { answer.resume($0) }
        }
        return approved ?? false
    }

    private func appEndpoint() async -> Endpoint? {
        let found: Endpoint?? = await XPCCall.once(
            agentConnection(), NSXPCInterface(with: AgentCheckIn.self), timeout: timeout
        ) { (agent: any AgentCheckIn, answer) in
            agent.appEndpoint { answer.resume($0.map(Endpoint.init(value:))) }
        }
        return found ?? nil
    }
}
