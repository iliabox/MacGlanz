// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore

/// What the health screen suggests from the readings; never an action of its own.
public enum HealthAdvice: Equatable, Sendable {
    case lowDiskSpace
    case memoryPressure
    case batteryService
}

/// The health check (SPEC-008 REQ-PRF-01): real readings only, refreshed when the screen asks.
extension AppModel {
    /// Less free space than this share of the disk is worth a look.
    static let lowDiskFraction = 0.15
    /// Below this, macOS itself recommends a battery service.
    static let batteryServicePercent = 80

    public func startRefreshingHealth() {
        Task { await refreshHealth() }
    }

    /// Reads the system off the main thread.
    public func refreshHealth() async {
        guard let services else { return }
        let checker = services.health
        health = await Task.detached { checker.status() }.value
    }

    public var healthAdvice: [HealthAdvice] {
        guard let health else { return [] }
        var advice: [HealthAdvice] = []
        if let disk = health.disk, disk.total > 0, Double(disk.available) / Double(disk.total) < Self.lowDiskFraction {
            advice.append(.lowDiskSpace)
        }
        if let memory = health.memory, memory.pressure != .normal { advice.append(.memoryPressure) }
        if let percent = health.battery?.healthPercent, percent < Self.batteryServicePercent { advice.append(.batteryService) }
        return advice
    }
}
