// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation

/// Where a read-only walk is: `PathMath.path(of:)` and the spellings `ProtectedPaths` compares, for
/// an entry without asking the disk about it again. Both are the folder's own plus the name, which
/// holds only while the entry is not a symbolic link: a walk must never follow one. What moves or
/// removes files asks `ProtectedPaths` about the URL itself.
public struct WalkLocation: Sendable {
    public let url: URL
    public let path: String
    let variants: [String]
    /// True when the entries here must be asked from the disk.
    private let readsEntries: Bool

    /// Folders whose entries are not simply their path and a name: the system writes `/private/var`
    /// as `/var`, and the magic folders at the top of the disk lead elsewhere.
    private static let specialFolders: Set<String> = ["/", "/private", "/.nofollow", "/.resolve", "/.vol"]

    /// `/var`, `/tmp` and `/etc` are written without `/private` only for what the disk lets one look
    /// at, so the folders below them are asked: a locked one keeps `/private`.
    private var isUnderAlias: Bool {
        ["/var", "/tmp", "/etc"].contains { PathMath.isSameOrDescendant(path, of: $0) }
    }

    /// The start of a walk, asked from the disk. So are its direct entries: a folder reached through
    /// a link lists them under its real path.
    public init(root url: URL) {
        self.init(asking: url, isRoot: true)
    }

    private init(asking url: URL, isRoot: Bool) {
        let path = PathMath.path(of: url)
        self.url = url
        self.path = path
        variants = ProtectedPaths.variants(of: url)
        readsEntries = isRoot || Self.specialFolders.contains(path.lowercased())
    }

    private init(url: URL, path: String, variants: [String]) {
        self.url = url
        self.path = path
        self.variants = variants
        readsEntries = false
    }

    /// An entry listed in this folder that is not a symbolic link. For a link the answers are those of
    /// its own name, not of where it leads.
    public func entry(_ url: URL) -> WalkLocation {
        guard !readsEntries, !isUnderAlias || !url.hasDirectoryPath else {
            return WalkLocation(asking: url, isRoot: false)
        }
        let name = url.lastPathComponent
        let lowercased = name.lowercased()
        return WalkLocation(
            url: url, path: PathMath.path(appending: name, to: path),
            variants: variants.map { PathMath.path(appending: lowercased, to: $0) }
        )
    }
}
