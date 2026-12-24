// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation

/// What the menu bar agent shows (SPEC-010 §4, contract `MacGlanzAgent.v1`). Codable so it can
/// cross the XPC boundary as JSON.
public struct AgentStatus: Codable, Sendable, Equatable {
    public var cpuPercent: Double?
    public var ramUsedBytes: Int64
    public var freeDiskBytes: Int64
    public var batteryPercent: Int?
    public var trashBytes: Int64
    /// Network throughput since the last look (REQ-MBA-02); nil until two looks exist.
    public var networkBytesPerSecond: Int64?
    /// Whether the main app is running right now (REQ-MBA-04).
    public var appRunning: Bool

    public init(
        cpuPercent: Double?, ramUsedBytes: Int64, freeDiskBytes: Int64, batteryPercent: Int?,
        trashBytes: Int64, networkBytesPerSecond: Int64?, appRunning: Bool
    ) {
        self.cpuPercent = cpuPercent
        self.ramUsedBytes = ramUsedBytes
        self.freeDiskBytes = freeDiskBytes
        self.batteryPercent = batteryPercent
        self.trashBytes = trashBytes
        self.networkBytesPerSecond = networkBytesPerSecond
        self.appRunning = appRunning
    }
}

/// Cumulative network bytes since boot (REQ-MBA-02). Read only.
public protocol NetworkActivityReading: Sendable {
    /// `(received, sent)` bytes across all interfaces, or nil when unreadable.
    func totalBytes() -> (received: Int64, sent: Int64)?
}

/// Network throughput between two looks, like `CPULoadReading` for the processor (REQ-MBA-02).
public protocol NetworkActivitySampling: Sendable {
    /// Bytes per second since the last call; nil until there are two looks.
    func bytesPerSecond() -> Int64?
}

/// Starts the agent at login only when the user enabled it (SPEC-010 REQ-MBA-05). Production
/// uses `SMAppService`; activation stays behind this port.
public protocol AgentLoginItemControlling: Sendable {
    var isRegistered: Bool { get }
    /// Throws `AgentLoginItemError.needsApproval` when macOS waits for the person's permission.
    func setRegistered(_ registered: Bool) throws
}

public enum AgentLoginItemError: Error, Equatable, Sendable {
    /// Registered, but switched off in System Settings → General → Login Items.
    case needsApproval
}

/// The XPC boundary (SPEC-010 §4): the agent calls these on the main app's listener. Status crosses
/// as JSON bytes so the wire type stays `Codable`, not `NSObject`-bridged. Every method answers through
/// a reply block: XPC has no return values, a method with one throws as soon as it is called.
@objc public protocol AgentXPCRemote {
    /// The current status, JSON-encoded.
    func fetchStatus(reply: @escaping @Sendable (Data) -> Void)
    /// Brings the main app's window forward; the reply tells the agent that the app got the request.
    func openReport(reply: @escaping @Sendable () -> Void)
    /// Whether the person said yes in the app to this `approvalKey` (SPEC-016 §5).
    func isApproved(_ key: String, reply: @escaping @Sendable (Bool) -> Void)
}

/// What the agent's mach service accepts: the running app says how to reach it, and the MCP server
/// asks for that.
@objc public protocol AgentCheckIn {
    func appIsRunning(at endpoint: NSXPCListenerEndpoint, reply: @escaping @Sendable () -> Void)
    /// The endpoint of the app that checked in last; nil when none did. The caller checks who is there.
    func appEndpoint(reply: @escaping @Sendable (NSXPCListenerEndpoint?) -> Void)
}

/// Where consumers get the agent's XPC mach service name from (SPEC-010 REQ-MBA-04). It is also the
/// agent's bundle id and its launchd label. The name is a deployment constant shared by the
/// listener (agent) and the main app; DI lets tests inject a fake.
public protocol AgentServiceNameProviding: Sendable {
    var serviceName: String { get }
}

/// The default provider: the service name is the bundle id plus ".agent"
/// (`AppConstants.bundleID + ".agent"`), so a fork with its own bundle id
/// gets its own service name automatically.
public struct AppAgentServiceNameProvider: AgentServiceNameProviding, Sendable {
    public let serviceName: String

    public init(serviceName: String = AppConstants.bundleID + ".agent") {
        self.serviceName = serviceName
    }
}

extension Notification.Name {
    /// Posted between processes by the agent once it listens, so a running app checks in. Carries nothing.
    public static let macGlanzAgentStarted = Notification.Name(AppConstants.bundleID + ".agent.started")
}
