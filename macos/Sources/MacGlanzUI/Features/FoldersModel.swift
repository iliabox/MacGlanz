// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore
import Observation

/// A chosen folder as Settings shows it (SPEC-023 REQ-MAS-05/06).
public struct FolderRow: Identifiable, Sendable, Equatable {
    public let id: UUID
    public let name: String
    /// Shown with `~`; nil when the bookmark no longer resolves.
    public let path: String?
    public var needsAttention: Bool { path == nil }
}

/// The folders the person chose; only the App Store edition has them (SPEC-023).
@MainActor
@Observable
public final class FoldersModel {
    /// Newest last; empty in the regular edition.
    public internal(set) var folderRows: [FolderRow] = []
    /// Runs when the access changed: results that may come from a removed folder are dropped.
    @ObservationIgnored var didChange: @MainActor () -> Void = {}
    private let grants: FolderGrantStore?

    init(grants: FolderGrantStore?) {
        self.grants = grants
        folderRows = grants.map(Self.rows(of:)) ?? []
    }

    /// The welcome screen shows until a folder is chosen (REQ-MAS-07).
    public var needsFolderChoice: Bool {
        grants != nil && folderRows.isEmpty
    }

    /// True in the App Store edition, where Settings lists the chosen folders.
    public var hasFolderGrants: Bool { grants != nil }

    /// Where duplicates and similar photos look: the chosen folders in the App Store edition,
    /// empty (the finders' own defaults) in the regular one.
    var chosenFolders: [URL] { grants?.readyFolders ?? [] }

    /// The person chose `url` in the open panel.
    public func addFolder(_ url: URL) {
        guard let grants else { return }
        let result = grants.add(url)
        folderRows = Self.rows(of: grants)
        if case .added = result { didChange() }
    }

    /// Forgets the access and every result that may come from it (REQ-MAS-05).
    public func removeFolder(_ id: UUID) {
        guard let grants else { return }
        grants.remove(id)
        folderRows = Self.rows(of: grants)
        didChange()
    }

    /// Looks at every bookmark again, e.g. after a folder was moved.
    public func refreshFolders() {
        guard let grants else { return }
        folderRows = Self.rows(of: grants)
    }

    static func rows(of grants: FolderGrantStore) -> [FolderRow] {
        grants.grants.map { grant in
            switch grants.status(of: grant) {
            case .ready(let url): FolderRow(id: grant.id, name: grant.displayName, path: PathMath.path(of: url))
            case .needsAttention: FolderRow(id: grant.id, name: grant.displayName, path: nil)
            }
        }
    }
}
