// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore
import MacGlanzUI

/// Hosts the menu bar agent's XPC listener (SPEC-010 REQ-MBA-04, contract `MacGlanzAgent.v1`).
/// The agent gets the status as JSON bytes and can ask for the report window; it never gets scan
/// results or files. The mach service needs the signed build's entitlements to be reachable.
final class AgentXPCHost: NSObject, NSXPCListenerDelegate, AgentXPCRemote, @unchecked Sendable {
    private let serviceNameProvider: any AgentServiceNameProviding
    private let listener: NSXPCListener
    private let model: AppModel

    init(model: AppModel, serviceNameProvider: any AgentServiceNameProviding) {
        self.model = model
        self.serviceNameProvider = serviceNameProvider
        listener = NSXPCListener(machServiceName: serviceNameProvider.serviceName)
        super.init()
        listener.delegate = self
        listener.resume()
    }

    func listener(_ listener: NSXPCListener, shouldAcceptNewConnection connection: NSXPCConnection) -> Bool {
        connection.exportedInterface = NSXPCInterface(with: AgentXPCRemote.self)
        connection.exportedObject = self
        connection.resume()
        return true
    }

    func statusData() -> Data {
        // Called on an XPC queue; the model lives on the main actor, so hop over synchronously.
        let model = model
        return DispatchQueue.main.sync {
            (try? JSONEncoder().encode(model.agentStatus())) ?? Data()
        }
    }

    func openReport() {
        Task { @MainActor in
            _ = MenuBarActions.showMainWindow()
        }
    }
}
