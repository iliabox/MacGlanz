// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore
import Observation

/// Where the scan is. Without services (previews) only `idle` is reachable.
public enum ScanPhase: Equatable, Sendable {
    case idle
    case scanning(progress: Double)
    case finished(reclaimable: Int64)
}

/// Smart Scan (SPEC-003): running and stopping it, and handing its report to the screens.
@MainActor
@Observable
public final class ScanModel {
    struct Dependencies {
        let scanner: any Scanning
    }

    /// The screens a scan fills.
    struct Screens {
        let cleanup: CleanupModel
        let largeFiles: LargeFilesModel
        let applications: ApplicationsModel
        let disk: DiskUsageModel
        let trash: TrashModel
        let diskHistory: DiskHistoryModel
    }

    public internal(set) var scanPhase: ScanPhase = .idle {
        didSet { session.isScanning = isScanning }
    }
    /// The running scan started by `startScan()`, so it can be stopped.
    @ObservationIgnored var scanTask: Task<Void, Never>?
    private let session: CleanSession
    private let events: EventLog
    private let screens: Screens
    private let dependencies: Dependencies?

    init(session: CleanSession, events: EventLog, screens: Screens, _ dependencies: Dependencies?) {
        self.session = session
        self.events = events
        self.screens = screens
        self.dependencies = dependencies
    }

    /// Smart Scan shows what is left after files went away.
    func showRemaining() {
        scanPhase = .finished(reclaimable: screens.cleanup.totalJunkSize)
    }

    public var isScanning: Bool {
        if case .scanning = scanPhase { return true }
        return false
    }

    /// Runs the scan. Without services (previews) it does nothing.
    public func startScan() {
        guard dependencies != nil, !isScanning, !session.isCleaning else { return }
        scanTask = Task { await scan() }
    }

    /// Runs Smart Scan. If its task is cancelled (`stopScan()`), the partial result is dropped
    /// and the screen goes back to the phase it had before.
    /// `actor` says who asked, for the audit log; a scheduled scan runs at lower priority.
    public func scan(actor: AuditActor = .user) async {
        guard let scanner = dependencies?.scanner, !isScanning, !session.isCleaning else { return }
        let previousPhase = scanPhase
        scanPhase = .scanning(progress: 0)
        events.record(.scanStarted, actor: actor)
        let report = await scanner.scan(ScanContext(trigger: actor == .user ? .user : .automatic)) { [weak self] fraction in
            Task { @MainActor [weak self] in self?.updateScanProgress(fraction) }
        }
        if Task.isCancelled {
            scanPhase = previousPhase
            return
        }
        apply(report)
        await screens.trash.refreshTrashSize()
        events.record(.scanFinished, actor: actor, [
            "items": "\(report.items.count)", "bytes": "\(report.items.reduce(0) { $0 + $1.size })",
            "warnings": "\(report.warnings.count)"
        ])
        // SPEC-015 REQ-HST-01: every completed scan, manual or scheduled, stores a snapshot.
        await screens.diskHistory.captureSnapshot(actor: actor)
        // The Applications tile counts unused apps. These three are independent; the storage
        // bar must not wait for the (slow) app-index walk, so they run concurrently.
        let apps = Task { await screens.applications.loadApps() }
        await screens.disk.refreshDiskUsage()
        await screens.disk.computeStorageCategories()
        await apps.value
    }

    /// Stops a running scan (SPEC-003 REQ-SCN-03); the scanners stop promptly.
    public func stopScan() {
        guard isScanning else { return }
        scanTask?.cancel()
    }

    private func updateScanProgress(_ fraction: Double) {
        guard isScanning else { return }
        scanPhase = .scanning(progress: fraction)
    }

    private func apply(_ report: ScanReport) {
        screens.cleanup.load(report)
        screens.largeFiles.load(report)
        session.warnings = report.warnings
        scanPhase = .finished(reclaimable: screens.cleanup.totalJunkSize)
    }
}
