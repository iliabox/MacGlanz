// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore
import Observation

/// The Cloud screen (SPEC-018): a read-only analysis of the cloud folders and eviction of one item.
@MainActor
@Observable
public final class CloudModel {
    struct Dependencies {
        /// Both are nil in previews.
        let analyzer: (any CloudStorageAnalyzing)?
        let evictor: (any CloudEvicting)?
        let homeDirectory: URL
    }

    /// The last per-item eviction error, shown on the item that could not be evicted.
    public internal(set) var cloudEvictError: String?
    private let events: EventLog
    private let dependencies: Dependencies?

    init(events: EventLog, _ dependencies: Dependencies?) {
        self.events = events
        self.dependencies = dependencies
    }

    /// The last cloud-storage analysis; nil until one runs.
    public internal(set) var cloudReport: CloudStorageReport?
    /// True while a cloud-storage analysis runs.
    public internal(set) var isCloudAnalysisRunning = false

    /// Runs the read-only analysis over the cloud-sync folders (REQ-CLD-01..03).
    public func runCloudStorageAnalysis() async {
        guard let dependencies, let analyzer = dependencies.analyzer else { return }
        isCloudAnalysisRunning = true
        cloudEvictError = nil
        let report = await analyzer.analyze(home: dependencies.homeDirectory)
        isCloudAnalysisRunning = false
        cloudReport = report
        cloudEvictError = nil
    }

    /// Evicts exactly one item's local copy through the OS mechanism (REQ-CLD-04/05): the evictor
    /// is called for this item and nothing else, and the action is audited (SPEC-014).
    public func evictCloudItem(_ item: CloudItem) {
        guard let evictor = dependencies?.evictor else { return }
        let url = URL(filePath: item.path)
        do {
            try evictor.evict(url)
            events.record(.cloudItemEvicted, ["path": item.path, "size": "\(item.freeableSize)"])
            cloudEvictError = nil
        } catch {
            // The OS refused (e.g. file in use): the file stays, the error is shown, others continue.
            cloudEvictError = String(describing: error)
            events.record(.cloudItemEvicted, ["path": item.path, "result": "failed", "error": String(describing: error)])
        }
    }
}
