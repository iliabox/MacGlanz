// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore
import Synchronization

/// Where the agent learns how to reach the app (SPEC-010 REQ-MBA-04). Only a process that launchd
/// starts can own a mach service, and the app is started by the person, so the agent owns the
/// service and the app checks in with the endpoint of its own anonymous listener.
/// `NSXPCListener` does not retain its delegate, so the owner must keep this object.
public final class AgentCheckInListener: NSObject, NSXPCListenerDelegate, AgentCheckIn, Sendable {
    /// An endpoint is made to be handed around; it has no state of its own.
    private struct Endpoint: @unchecked Sendable {
        let value: NSXPCListenerEndpoint
    }

    private nonisolated(unsafe) let listener: NSXPCListener
    private let app = Mutex<Endpoint?>(nil)

    public init(listener: NSXPCListener) {
        self.listener = listener
        super.init()
        listener.delegate = self
        listener.resume()
    }

    deinit {
        listener.invalidate()
    }

    /// A new connection to the app that checked in last; nil when none did. The app may have quit
    /// since: then calls on the connection fail, which `AgentXPCClient` reports as not reachable.
    public func connectionToApp() -> NSXPCConnection? {
        app.withLock { $0 }.map { NSXPCConnection(listenerEndpoint: $0.value) }
    }

    public func listener(_ listener: NSXPCListener, shouldAcceptNewConnection connection: NSXPCConnection) -> Bool {
        connection.exportedInterface = NSXPCInterface(with: AgentCheckIn.self)
        connection.exportedObject = self
        connection.resume()
        return true
    }

    public func appIsRunning(at endpoint: NSXPCListenerEndpoint, reply: @escaping @Sendable () -> Void) {
        let checkedIn = Endpoint(value: endpoint)
        app.withLock { $0 = checkedIn }
        reply()
    }
}
