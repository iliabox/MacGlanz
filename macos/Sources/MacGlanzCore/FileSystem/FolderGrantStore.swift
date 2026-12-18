// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import Synchronization

/// One folder the person chose in the open panel (SPEC-023 REQ-MAS-04).
public struct FolderGrant: Codable, Identifiable, Sendable, Equatable {
    public let id: UUID
    public var displayName: String
    public var bookmark: Data
}

/// Where a grant stands now (REQ-MAS-06).
public enum FolderGrantStatus: Sendable, Equatable {
    case ready(URL)
    /// Moved, deleted, on an unmounted volume or not resolvable: the person must choose it again.
    case needsAttention
}

public enum FolderGrantAddResult: Sendable, Equatable {
    case added(FolderGrant)
    /// An existing grant already includes this folder.
    case alreadyCovered
    case failed
}

/// The security-scoped bookmark calls, so tests need no sandbox.
public protocol BookmarkResolving: Sendable {
    func makeBookmark(for url: URL) throws -> Data
    /// The folder and whether the bookmark has gone stale.
    func resolve(_ bookmark: Data) throws -> (url: URL, isStale: Bool)
    func startAccessing(_ url: URL) -> Bool
    func stopAccessing(_ url: URL)
}

/// Security-scoped bookmarks of the chosen folders, saved as JSON in the app's container
/// (SPEC-023 §5.2). A raw path alone is never kept: in the sandbox it grants nothing.
public final class FolderGrantStore: Sendable {
    private let fileURL: URL
    private let resolver: any BookmarkResolving
    private let grantsState: Mutex<[FolderGrant]>
    /// Folders whose access is open now: kept open while the app runs so scans, cleans and Undo,
    /// which run at any time, can reach them. `remove` closes it.
    private let active = Mutex<[UUID: URL]>([:])

    public init(fileURL: URL, resolver: any BookmarkResolving) {
        self.fileURL = fileURL
        self.resolver = resolver
        let saved = (try? Data(contentsOf: fileURL)).flatMap { try? JSONDecoder().decode([FolderGrant].self, from: $0) }
        grantsState = Mutex(saved ?? [])
        for grant in grants { activate(grant) }
    }

    public var grants: [FolderGrant] { grantsState.withLock { $0 } }

    public func add(_ folder: URL) -> FolderGrantAddResult {
        let target = folder.standardizedFileURL.resolvingSymlinksInPath()
        for grant in grants {
            if case .ready(let root) = status(of: grant), Self.contains(root, target) { return .alreadyCovered }
        }
        guard let bookmark = try? resolver.makeBookmark(for: target) else { return .failed }
        let grant = FolderGrant(id: UUID(), displayName: target.lastPathComponent, bookmark: bookmark)
        mutate { $0.append(grant) }
        activate(grant)
        return .added(grant)
    }

    /// Drops the grant; the caller drops the results that came from it.
    public func remove(_ id: UUID) {
        if let url = active.withLock({ $0.removeValue(forKey: id) }) { resolver.stopAccessing(url) }
        mutate { $0.removeAll { $0.id == id } }
    }

    /// The folders that can be read now, for the scanners.
    public var readyFolders: [URL] {
        grants.compactMap { grant in
            if case .ready(let url) = status(of: grant) { url } else { nil }
        }
    }

    private func activate(_ grant: FolderGrant) {
        guard case .ready(let url) = status(of: grant), resolver.startAccessing(url) else { return }
        active.withLock { $0[grant.id] = url }
    }

    /// Resolves the bookmark; a stale one is made again from the resolved folder.
    public func status(of grant: FolderGrant) -> FolderGrantStatus {
        guard let (url, stale) = try? resolver.resolve(grant.bookmark) else { return .needsAttention }
        if stale {
            guard let fresh = try? resolver.makeBookmark(for: url) else { return .needsAttention }
            mutate { list in
                if let index = list.firstIndex(where: { $0.id == grant.id }) { list[index].bookmark = fresh }
            }
        }
        return .ready(url)
    }

    /// Runs `body` with access to the folder; nil when the grant is gone or needs attention.
    public func withAccess<T>(to id: UUID, _ body: (URL) throws -> T) rethrows -> T? {
        guard let grant = grants.first(where: { $0.id == id }), case .ready(let url) = status(of: grant),
              resolver.startAccessing(url)
        else { return nil }
        defer { resolver.stopAccessing(url) }
        return try body(url)
    }

    private func mutate(_ change: (inout [FolderGrant]) -> Void) {
        let snapshot = grantsState.withLock { list -> [FolderGrant] in
            change(&list)
            return list
        }
        if let data = try? JSONEncoder().encode(snapshot) { try? data.write(to: fileURL, options: .atomic) }
    }

    private static func contains(_ root: URL, _ path: URL) -> Bool {
        let base = root.standardizedFileURL.resolvingSymlinksInPath().path
        return path.path == base || path.path.hasPrefix(base.hasSuffix("/") ? base : base + "/")
    }
}
