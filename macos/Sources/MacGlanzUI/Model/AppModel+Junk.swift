// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore

/// The System Junk flow (SPEC-004 REQ-JNK-04): scan, review categories, confirm, clean to the
/// Trash with progress, show the result, undo. Every `start…` method is what a button calls;
/// the `async` twin does the work and is what tests await.
extension AppModel {
    public var isScanning: Bool {
        if case .scanning = scanPhase { return true }
        return false
    }

    public var isCleaning: Bool {
        if case .cleaning = cleanPhase { return true }
        return false
    }

    /// Runs the scan. Without services (previews) it does nothing.
    public func startScan() {
        guard services != nil, !isScanning, !isCleaning else { return }
        scanTask = Task { await scan() }
    }

    /// Runs Smart Scan. If its task is cancelled (`stopScan()`), the partial result is dropped
    /// and the screen goes back to the phase it had before.
    /// `actor` says who asked, for the audit log; a scheduled scan runs at lower priority.
    public func scan(actor: AuditActor = .user) async {
        guard let services, !isScanning, !isCleaning else { return }
        let previousPhase = scanPhase
        scanPhase = .scanning(progress: 0)
        logEvent(.scanStarted, actor: actor)
        let report = await services.smartScanner.scan(ScanContext(trigger: actor == .user ? .user : .automatic)) { [weak self] fraction in
            Task { @MainActor [weak self] in self?.updateScanProgress(fraction) }
        }
        if Task.isCancelled {
            scanPhase = previousPhase
            return
        }
        apply(report)
        await refreshTrashSize()
        logEvent(.scanFinished, actor: actor, [
            "items": "\(report.items.count)", "bytes": "\(report.items.reduce(0) { $0 + $1.size })",
            "warnings": "\(report.warnings.count)"
        ])
        // SPEC-015 REQ-HST-01: every completed scan, manual or scheduled, stores a snapshot.
        await captureSnapshot(actor: actor)
        // The Applications tile counts unused apps. These three are independent; the storage
        // bar must not wait for the (slow) app-index walk, so they run concurrently.
        let apps = Task { await loadApps() }
        await refreshDiskUsage()
        await computeStorageCategories()
        await apps.value
    }

    /// Stops a running scan (SPEC-003 REQ-SCN-03); the scanners stop promptly.
    public func stopScan() {
        guard isScanning else { return }
        scanTask?.cancel()
    }

    public func startCleaningSelectedJunk() {
        guard services != nil, !isScanning, !isCleaning else { return }
        Task { await cleanSelectedJunk() }
    }

    /// Moves the items of the selected categories to the Trash. The user has already
    /// confirmed (`confirm(_:)`), so the Cleaner gets `confirmed: true`.
    public func cleanSelectedJunk() async {
        guard let services, !isScanning, !isCleaning else { return }
        let ruleIDs = junk.filter { junkSelection.contains($0.id) }.reduce(into: Set<String>()) { $0.formUnion($1.ruleIDs) }
        let items = junkItems.filter { item in
            !excludedJunkItems.contains(item.id) && (item.ruleID.map(ruleIDs.contains) ?? false)
        }
        await moveToTrash(items, using: services)
    }

    /// The one path to the Trash for every screen: the Cleaner moves, records History and
    /// reports progress; the result banner offers Undo. In dry-run mode the Cleaner runs every
    /// check and moves nothing, records nothing and leaves nothing to undo (REQ-SAF-04).
    func moveToTrash(_ items: [ScanItem], using services: AppServices, actor: AuditActor = .user) async {
        guard !items.isEmpty else { return }
        cleanPhase = .cleaning(progress: 0)
        for await event in services.cleaner.clean(items, confirmed: true, dryRun: isDryRun, actor: actor) {
            switch event {
            case let .item(_, completed, total):
                cleanPhase = .cleaning(progress: Double(completed) / Double(max(total, 1)))
            case let .finished(operation, warnings):
                scanWarnings += warnings
                finishCleaning(operation)
                await refreshTrashSize()
            }
        }
    }

    public func startUndoingLastClean() {
        guard services != nil, !isScanning, !isCleaning else { return }
        Task { await undoLastClean() }
    }

    /// Puts the last clean back from the Trash, then scans again so the sizes are true.
    public func undoLastClean() async {
        guard let services, case .finished(let operation) = cleanPhase else { return }
        let results = await services.cleaner.undo(operation)
        cleanPhase = .undone(failures: results.filter { $0.error != nil }.count)
        loadHistory()
        await scan()
        // What came back shows on the map again.
        if spaceMap != nil { await buildSpaceMap() }
        if duplicatePhase == .ready { await findDuplicates() }
        if orphanPhase == .ready { await findOrphans() }
        if browserData != nil { await loadBrowserData() }
    }

    public func dismissCleanResult() {
        if !isCleaning { cleanPhase = .idle }
    }

    private func updateScanProgress(_ fraction: Double) {
        guard isScanning else { return }
        scanPhase = .scanning(progress: fraction)
    }

    private func apply(_ report: ScanReport) {
        junkItems = report.items.filter { $0.category == .systemJunk }
        largeFileItems = report.items.filter { $0.category == .largeOldFiles }
        // SPEC-021: items the scan marked in use / recently modified are never cleanable.
        excludedJunkItems = Set(report.items.filter { $0.skipReason != nil }.map(\.id))
        fileSelection = []
        refreshFiles()
        scanWarnings = report.warnings
        recomputeJunkSizes()
        scanPhase = .finished(reclaimable: totalJunkSize)
    }

    private func finishCleaning(_ operation: CleanOperation) {
        removeFromLists(operation.movedResults.map(\.originalPath))
        excludedJunkItems.subtract(operation.movedResults.map(\.itemID))
        // A clean from any screen leaves Smart Scan showing what is left, even before a scan.
        scanPhase = .finished(reclaimable: totalJunkSize)
        cleanPhase = .finished(operation)
        loadHistory()
        Task { await refreshDiskUsage() }
    }

    /// Files that are no longer where they were leave every screen's list, however they went.
    func removeFromLists(_ paths: [URL]) {
        // The same path can be in several lists (large junk); it leaves all of them.
        let gone = Set(paths.map { PathMath.path(of: $0) })
        let isGone = { (item: ScanItem) in gone.contains(PathMath.path(of: item.path)) }
        junkItems.removeAll(where: isGone)
        largeFileItems.removeAll(where: isGone)
        removeFromSpaceMap(paths)
        removeFromDuplicates(paths)
        removeFromSimilarPhotos(paths)
        removeUninstalledApps(paths)
        removeMovedOrphans(paths)
        removeClearedBrowserData(paths)
        refreshFiles()
        recomputeJunkSizes()
        if case .finished = scanPhase { scanPhase = .finished(reclaimable: totalJunkSize) }
    }

    /// A category's size counts only the items that will be cleaned (checked in the review).
    func recomputeJunkSizes() {
        var sizes: [String: Int64] = [:]
        for item in junkItems where !excludedJunkItems.contains(item.id) {
            if let ruleID = item.ruleID { sizes[ruleID, default: 0] += item.size }
        }
        junk = junk.map { category in
            category.withSize(category.ruleIDs.reduce(0) { $0 + (sizes[$1] ?? 0) })
        }
    }
}
