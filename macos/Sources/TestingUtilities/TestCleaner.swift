// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzClean
import MacGlanzCore

extension Cleaner {
    /// A Cleaner for a test that is not about the safety dependencies: nothing ignored, no audit,
    /// no managed limits, no open files. The real `init` has no such defaults (SPEC-024 REQ-SOL-02).
    public static func testing(
        trash: any TrashService,
        history: any HistoryStore,
        fileSystem: any FileSystemProviding,
        ignore: any IgnoreListProviding = IgnoreList(),
        homeDirectory: URL,
        audit: any AuditLogging = NoAuditLog(),
        clock: any Clock = SystemClock(),
        restrictions: CleanRestrictions = .none,
        openFiles: any OpenFileChecking = NoOpenFileChecking()
    ) -> Cleaner {
        Cleaner(
            trash: trash, history: history, fileSystem: fileSystem, ignore: ignore, homeDirectory: homeDirectory,
            audit: audit, clock: clock, restrictions: restrictions, openFiles: openFiles
        )
    }
}
