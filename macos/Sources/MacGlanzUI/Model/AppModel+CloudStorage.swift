// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore

/// Cloud-storage analysis (SPEC-018): read-only report plus per-item eviction through the OS.
extension AppModel {
    /// The last cloud-storage analysis; nil until one runs.
    public var cloudReport: CloudStorageReport? { cloudState.report }
    /// True while a cloud-storage analysis runs.
    public var isCloudAnalysisRunning: Bool { cloudState.running }

    /// Runs the read-only analysis over the cloud-sync folders (REQ-CLD-01..03).
    public func runCloudStorageAnalysis() async {
        guard let analyzer = services?.cloudAnalyzer else { return }
        cloudState = CloudState(running: true, report: cloudState.report)
        let report = await analyzer.analyze(home: services?.homeDirectory ?? URL(filePath: "/"))
        cloudState = CloudState(running: false, report: report)
    }

    /// Evicts exactly one item's local copy through the OS mechanism (REQ-CLD-04/05): the evictor
    /// is called for this item and nothing else, and the action is audited (SPEC-014).
    public func evictCloudItem(_ item: CloudItem) {
        guard let evictor = services?.cloudEvictor else { return }
        let url = URL(filePath: item.path)
        do {
            try evictor.evict(url)
            logEvent(.cloudItemEvicted, ["path": item.path, "size": "\(item.size)"])
            cloudEvictError = nil
        } catch {
            // The OS refused (e.g. file in use): the file stays, the error is shown, others continue.
            cloudEvictError = String(describing: error)
            logEvent(.cloudItemEvicted, ["path": item.path, "result": "failed", "error": String(describing: error)])
        }
    }

    /// The last per-item eviction error, shown on the item that could not be evicted.
    public var cloudEvictError: String? {
        get { cloudState.evictError }
        set { cloudState.evictError = newValue }
    }
}

/// Mutable state for the cloud section, kept out of the main model file (file-length limit).
struct CloudState {
    var running = false
    var report: CloudStorageReport?
    var evictError: String?
}
