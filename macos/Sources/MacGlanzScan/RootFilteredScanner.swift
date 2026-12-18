// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore

/// A root only narrows a scan (SPEC-022 REQ-SEC-01): the rules always belong to the real home
/// folder, so a caller-chosen folder can never bring its own rules. Items outside the root are dropped.
struct RootFilteredScanner: Scanning {
    let inner: any Scanning
    let root: URL

    var name: String { inner.name }

    func scan(_ context: ScanContext, progress: @escaping @Sendable (Double) -> Void) async -> ScanReport {
        let report = await inner.scan(context, progress: progress)
        let kept = report.items.filter { PathMath.isSameOrDescendant($0.path, of: root) }
        return ScanReport(
            module: report.module, items: kept, startedAt: report.startedAt, finishedAt: report.finishedAt,
            warnings: report.warnings
        )
    }
}
