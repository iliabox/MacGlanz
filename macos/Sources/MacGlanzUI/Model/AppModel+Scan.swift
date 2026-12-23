// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore

extension AppModel {
    public var isScanning: Bool {
        if case .scanning = scanPhase { return true }
        return false
    }

    /// Runs the scan. Without services (previews) it does nothing.
    public func startScan() {
        guard dependencies != nil, !isScanning, !isCleaning else { return }
        scanTask = Task { await scan() }
    }

    /// Runs Smart Scan. If its task is cancelled (`stopScan()`), the partial result is dropped
    /// and the screen goes back to the phase it had before.
    /// `actor` says who asked, for the audit log; a scheduled scan runs at lower priority.
    public func scan(actor: AuditActor = .user) async {
        guard let dependencies, !isScanning, !isCleaning else { return }
        let previousPhase = scanPhase
        scanPhase = .scanning(progress: 0)
        events.record(.scanStarted, actor: actor)
        let report = await dependencies.scanner.scan(ScanContext(trigger: actor == .user ? .user : .automatic)) { [weak self] fraction in
            Task { @MainActor [weak self] in self?.updateScanProgress(fraction) }
        }
        if Task.isCancelled {
            scanPhase = previousPhase
            return
        }
        apply(report)
        await trash.refreshTrashSize()
        events.record(.scanFinished, actor: actor, [
            "items": "\(report.items.count)", "bytes": "\(report.items.reduce(0) { $0 + $1.size })",
            "warnings": "\(report.warnings.count)"
        ])
        // SPEC-015 REQ-HST-01: every completed scan, manual or scheduled, stores a snapshot.
        await diskHistory.captureSnapshot(actor: actor)
        // The Applications tile counts unused apps. These three are independent; the storage
        // bar must not wait for the (slow) app-index walk, so they run concurrently.
        let apps = Task { await applications.loadApps() }
        await disk.refreshDiskUsage()
        await disk.computeStorageCategories()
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
        cleanup.load(report)
        largeFiles.load(report)
        session.warnings = report.warnings
        scanPhase = .finished(reclaimable: cleanup.totalJunkSize)
    }
}
