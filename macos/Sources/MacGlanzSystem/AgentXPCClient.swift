// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore
import Synchronization

/// The agent's side of the channel to the main app (SPEC-010 REQ-MBA-04). Every call uses its own
/// connection and always ends: with the answer, or with "not reachable" when the app is not
/// running, quits halfway or does not answer in time.
public struct AgentXPCClient: Sendable {
    public static let defaultTimeout: Duration = .seconds(3)

    private let makeConnection: @Sendable () -> NSXPCConnection?
    private let timeout: Duration

    public init(timeout: Duration = Self.defaultTimeout, makeConnection: @escaping @Sendable () -> NSXPCConnection?) {
        self.timeout = timeout
        self.makeConnection = makeConnection
    }

    /// The running app's status; nil when the app is not reachable.
    public func status() async -> AgentStatus? {
        let data: Data? = await call { remote, answer in
            remote.fetchStatus { answer.resume($0) }
        }
        return data.flatMap { try? JSONDecoder().decode(AgentStatus.self, from: $0) }
    }

    /// Asks the running app to show its window; false when the app is not reachable.
    public func openReport() async -> Bool {
        let shown: Bool? = await call { remote, answer in
            remote.openReport { answer.resume(true) }
        }
        return shown ?? false
    }

    private func call<Value: Sendable>(_ send: (any AgentXPCRemote, Answer<Value>) -> Void) async -> Value? {
        guard let connection = makeConnection() else { return nil }
        return await XPCCall.once(connection, NSXPCInterface(with: AgentXPCRemote.self), timeout: timeout, send)
    }
}

/// One question over a connection of its own, which always ends: with the answer, or with nil.
enum XPCCall {
    static func once<Remote, Value: Sendable>(
        _ connection: NSXPCConnection, _ interface: NSXPCInterface, timeout: Duration,
        _ send: (Remote, Answer<Value>) -> Void
    ) async -> Value? {
        connection.remoteObjectInterface = interface
        connection.resume()
        defer { connection.invalidate() }
        return await withCheckedContinuation { continuation in
            let answer = Answer(continuation)
            let proxy = connection.remoteObjectProxyWithErrorHandler { _ in answer.resume(nil) }
            guard let remote = proxy as? Remote else { return answer.resume(nil) }
            send(remote, answer)
            Task {
                try? await Task.sleep(for: timeout)
                answer.resume(nil)
            }
        }
    }
}

/// Resumes its continuation once: the reply, the error handler and the timeout all race for it.
final class Answer<Value: Sendable>: Sendable {
    private let continuation: Mutex<CheckedContinuation<Value?, Never>?>

    init(_ continuation: CheckedContinuation<Value?, Never>) {
        self.continuation = Mutex(continuation)
    }

    func resume(_ value: Value?) {
        let waiting = continuation.withLock { stored in
            defer { stored = nil }
            return stored
        }
        waiting?.resume(returning: value)
    }
}
