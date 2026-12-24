// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore
import Observation

/// How the lists write a path and show a file.
@MainActor
@Observable
public final class PathsModel {
    struct Dependencies {
        let homeDirectory: URL
        let filePresenter: any FilePresenting
    }

    private let dependencies: Dependencies?

    init(_ dependencies: Dependencies?) {
        self.dependencies = dependencies
    }

    /// A path with the home folder written as `~`.
    public func displayPath(_ path: URL) -> String {
        guard let home = dependencies?.homeDirectory else { return PathMath.path(of: path) }
        return PathMath.abbreviatingHome(path, homeDirectory: home)
    }

    /// Shows any file of a list in Finder.
    public func revealPath(_ path: URL) {
        dependencies?.filePresenter.reveal([path])
    }
}
