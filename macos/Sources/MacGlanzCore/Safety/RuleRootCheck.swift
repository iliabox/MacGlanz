// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation

extension FileAttributesReading {
    /// Why a scanner must not walk a rule's root, or nil when it may (SPEC-022 REQ-SEC-02): the root,
    /// or a folder above it, is a symbolic link, so a scan would read somewhere else than the
    /// rule says. Fails closed: the rule is skipped and the report says so.
    public func symlinkedRootWarning(_ root: URL, ruleID: String) -> String? {
        let isLink = (try? attributes(of: root))?.kind == .symbolicLink
        guard isLink || PathMath.hasUnexpectedSymlink(root) else { return nil }
        return "Skipped rule \(ruleID): \(PathMath.path(of: root)) is, or lies behind, a symbolic link"
    }
}
