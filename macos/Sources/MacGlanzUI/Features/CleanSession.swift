// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import MacGlanzCore
import Observation

/// What every screen shares to remove files (SPEC-024 REQ-SOL-06): the one path to the Trash,
/// the question asked before it, dry run, progress and the warnings shown afterwards.
@MainActor
@Observable
public final class CleanSession {
    public internal(set) var phase: CleanPhase = .idle
    public var pendingConfirmation: PendingConfirmation?
    /// Settings → "Only show what would be cleaned": Clean becomes Check and moves nothing.
    public internal(set) var isDryRun: Bool
    public internal(set) var warnings: [String] = []
    /// Set by the scan: nothing is moved while one runs.
    public internal(set) var isScanning = false
    /// Undo of the last clean concerns every screen, so the coordinator does it.
    @ObservationIgnored var undo: @MainActor () -> Void = {}
    /// Runs when the Cleaner has finished, before its last events are read.
    @ObservationIgnored var didClean: @MainActor (CleanOperation) async -> Void = { _ in }
    private let cleaner: (any Cleaning)?

    init(cleaner: (any Cleaning)?, isDryRun: Bool) {
        self.cleaner = cleaner
        self.isDryRun = isDryRun
    }

    public var isCleaning: Bool {
        if case .cleaning = phase { return true }
        return false
    }

    /// The System Junk button: Clean, or Check in dry-run mode.
    public var cleanActionTitle: String { cleanActionTitle(dryRun: isDryRun) }

    public func cleanActionTitle(dryRun: Bool) -> String {
        dryRun ? loc("Check") : loc("Clean")
    }

    /// "Clean 4 GB", or "Check 4 GB" in dry-run mode. One string, so each language orders the words.
    public func cleanTitle(size: String) -> String {
        isDryRun ? loc("Check \(size)") : loc("Clean \(size)")
    }

    /// The Large Files button: Move to Trash, or Check in dry-run mode.
    public var moveFilesActionTitle: String { isDryRun ? loc("Check") : loc("Move to Trash") }

    public func startUndoingLastClean() {
        undo()
    }

    public func dismissCleanResult() {
        if !isCleaning { phase = .idle }
    }

    var canStart: Bool { cleaner != nil && !isScanning && !isCleaning }

    /// A check moves nothing, so in dry-run mode it runs without a question (REQ-SAF-04).
    func ask(_ question: () -> PendingConfirmation, unlessDryRun check: () -> Void) {
        if isDryRun { return check() }
        pendingConfirmation = question()
    }

    /// The Cleaner moves, records History and reports progress; the result banner offers Undo.
    /// The person has confirmed by now, so the Cleaner gets `confirmed: true`.
    /// Returns what the Cleaner did, nil when nothing was given to it: there is nothing to move, or a
    /// scan or another clean runs. The check and the change of phase happen with nothing in between.
    @discardableResult
    func move(_ items: [ScanItem], actor: AuditActor = .user) async -> CleanOperation? {
        guard canStart, let cleaner, !items.isEmpty else { return nil }
        var finished: CleanOperation?
        phase = .cleaning(progress: 0)
        for await event in cleaner.clean(items, confirmed: true, dryRun: isDryRun, actor: actor) {
            switch event {
            case let .item(_, completed, total):
                phase = .cleaning(progress: Double(completed) / Double(max(total, 1)))
            case let .finished(operation, warnings):
                self.warnings += warnings
                await didClean(operation)
                finished = operation
            }
        }
        return finished
    }
}
