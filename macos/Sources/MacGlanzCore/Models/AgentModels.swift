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

/// The versioned agent contract (SPEC-010 REQ-MBA-04). The XPC host in the main app implements it;
/// the separate agent target calls it. The agent never reads scan results or user files.
public protocol AgentService: Sendable {
    func status() async -> AgentStatus
    /// Brings the main app's report forward.
    func openReport()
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
    func setRegistered(_ registered: Bool) throws
}

/// The XPC boundary (SPEC-010 §4): the agent calls these on the main app's listener. Status crosses
/// as JSON bytes so the wire type stays `Codable`, not `NSObject`-bridged.
@objc public protocol AgentXPCRemote: NSObjectProtocol {
    /// The current status, JSON-encoded. Synchronous so no reply closure crosses threads.
    func statusData() -> Data
    func openReport()
}

/// Where consumers get the agent's XPC mach service name from (SPEC-010 REQ-MBA-04).
/// The name is a deployment constant shared by the listener (main app) and the
/// client (agent); DI lets tests inject a fake.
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
