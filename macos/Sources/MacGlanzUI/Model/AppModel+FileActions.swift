// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore

/// The Large Files context menu (SPEC-005) and the ignore list (SPEC-001 REQ-SAF-03).
/// Reveal and Quick Look only show files; ignoring only stops showing and cleaning them.
extension AppModel {
    /// Reads the ignored paths again for Settings, with `~` for the home folder.
    func refreshIgnoredPaths() {
        guard let services else { return }
        ignoredPaths = services.ignoreStore.current.paths.map {
            PathMath.abbreviatingHome(URL(filePath: $0), homeDirectory: services.homeDirectory)
        }
    }

    /// A path with the home folder written as `~`.
    public func displayPath(_ path: URL) -> String {
        guard let services else { return PathMath.path(of: path) }
        return PathMath.abbreviatingHome(path, homeDirectory: services.homeDirectory)
    }

    /// Shows any file of a list in Finder.
    public func revealPath(_ path: URL) {
        services?.filePresenter.reveal([path])
    }

    public func revealFiles(_ ids: Set<LargeFile.ID>) {
        services?.filePresenter.reveal(urls(of: ids))
    }

    public func quickLookFiles(_ ids: Set<LargeFile.ID>) {
        services?.filePresenter.preview(urls(of: ids))
    }

    /// Adds the files to the ignore list and hides them. Nothing happens to the files.
    public func ignoreFiles(_ ids: Set<LargeFile.ID>) {
        guard let services, !isCleaning else { return }
        let urls = urls(of: ids)
        do {
            for url in urls {
                try services.ignoreStore.add(path: url)
            }
        } catch {
            scanWarnings.append(loc("The ignore list could not be saved."))
            return
        }
        fileSelection.subtract(ids)
        applyIgnoreList()
    }

    /// Hides everything the ignore list now covers and shows the list again in Settings.
    func applyIgnoreList() {
        guard let services else { return }
        let ignored = services.ignoreStore.current
        largeFileItems.removeAll(where: ignored.isIgnored)
        junkItems.removeAll(where: ignored.isIgnored)
        refreshFiles()
        recomputeJunkSizes()
        refreshIgnoredPaths()
    }

    /// Takes a path off the ignore list (`~` paths as `ignoredPaths` shows them, or absolute).
    /// It shows up again from the next scan.
    public func stopIgnoring(_ path: String) {
        guard let services else { return }
        let absolute = PathMath.expandingTilde(path, homeDirectory: services.homeDirectory)
        do {
            try services.ignoreStore.remove(path: absolute)
        } catch {
            scanWarnings.append(loc("The ignore list could not be saved."))
        }
        refreshIgnoredPaths()
    }

    private func urls(of ids: Set<LargeFile.ID>) -> [URL] {
        largeFileItems.filter { ids.contains(LargeFile.id(for: $0)) }.map(\.path)
    }
}
