// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore
import Observation

/// What the health screen suggests from the readings; never an action of its own.
public enum HealthAdvice: Equatable, Sendable {
    case lowDiskSpace
    case memoryPressure
    case batteryService
}

public enum MaintenanceResult: Equatable, Sendable {
    case finished(MaintenanceOutcome)
    case failed(exitCode: Int32?)
}

/// The Performance screen (SPEC-008): the health check, maintenance tasks and heavy processes.
/// The menu bar item reads the health from here too.
@MainActor
@Observable
public final class PerformanceModel {
    struct Dependencies {
        let health: any HealthChecking
        let maintenance: any MaintenanceRunning
        let clipboard: any ClipboardWriting
        let processes: any ProcessListing
        let appQuitter: any AppQuitting
    }

    /// The last health reading, nil until the screen asks.
    public internal(set) var health: HealthStatus?
    /// The maintenance task running now and the last result of each.
    public internal(set) var runningMaintenance: MaintenanceTaskID?
    public internal(set) var maintenanceResults: [MaintenanceTaskID: MaintenanceResult] = [:]
    public internal(set) var copiedMaintenanceCommand: MaintenanceTaskID?
    /// The last look at the running processes (REQ-PRF-04).
    public internal(set) var runningProcesses: [RunningProcess] = []
    private let session: CleanSession
    private let events: EventLog
    private let dependencies: Dependencies?

    init(session: CleanSession, events: EventLog, _ dependencies: Dependencies?) {
        self.session = session
        self.events = events
        self.dependencies = dependencies
    }

    /// Less free space than this share of the disk is worth a look.
    static let lowDiskFraction = 0.15
    /// Below this, macOS itself recommends a battery service.
    static let batteryServicePercent = 80

    public func startRefreshingHealth() {
        Task { await refreshHealth() }
    }

    /// Reads the system off the main thread.
    public func refreshHealth() async {
        guard let checker = dependencies?.health else { return }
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

    public func startMaintenance(_ task: MaintenanceTaskID) {
        Task { await runMaintenance(task) }
    }

    public func runMaintenance(_ task: MaintenanceTaskID) async {
        guard let dependencies, task.runsInMacGlanz, runningMaintenance == nil else { return }
        runningMaintenance = task
        defer { runningMaintenance = nil }
        do {
            maintenanceResults[task] = .finished(try await dependencies.maintenance.run(task))
        } catch MaintenanceError.failed(let code, _) {
            maintenanceResults[task] = .failed(exitCode: code)
        } catch {
            maintenanceResults[task] = .failed(exitCode: nil)
        }
    }

    public func copyAdministratorCommand(_ task: MaintenanceTaskID) {
        guard let dependencies, let command = task.administratorCommand else { return }
        dependencies.clipboard.copy(command)
        copiedMaintenanceCommand = task
    }

    /// How many of each list the screen shows.
    static let topProcessCount = 10

    /// Takes another look off the main thread; processor shares are since the last look.
    public func refreshProcesses() async {
        guard let listing = dependencies?.processes else { return }
        runningProcesses = await Task.detached { listing.snapshot() }.value
    }

    public var topProcessesByCPU: [RunningProcess] {
        Array(runningProcesses.sorted { ($0.cpuPercent, $0.memory) > ($1.cpuPercent, $1.memory) }.prefix(Self.topProcessCount))
    }

    public var topProcessesByMemory: [RunningProcess] {
        Array(runningProcesses.sorted { ($0.memory, $0.cpuPercent) > ($1.memory, $1.cpuPercent) }.prefix(Self.topProcessCount))
    }

    public func requestQuitProcess(_ process: RunningProcess) {
        guard dependencies != nil, process.canQuit else { return }
        session.pendingConfirmation = PendingConfirmation(
            kind: .quitProcess(pid: process.pid),
            title: loc("Quit “\(process.name)”?"),
            message: loc("The app quits the normal way and may ask you to save your work first."),
            confirmTitle: loc("Quit"),
            isDestructive: false
        )
    }

    /// Only an app that the last look listed as a regular app is asked to quit.
    public func quitProcess(pid: Int32) {
        guard let dependencies, runningProcesses.contains(where: { $0.pid == pid && $0.canQuit }) else { return }
        dependencies.appQuitter.quit(processID: pid)
        let name = runningProcesses.first { $0.pid == pid }?.name ?? "\(pid)"
        events.record(.appQuit, ["name": name, "pid": "\(pid)"])
    }
}
