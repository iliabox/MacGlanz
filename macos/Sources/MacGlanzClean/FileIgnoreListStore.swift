// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore
import Synchronization

/// The user's ignore list as a JSON file in Application Support (REQ-SAF-03). It is read once
/// and kept in memory, so scanners can ask for it on every path. A damaged file is never
/// overwritten: changes are refused until the user fixes or removes it.
public final class FileIgnoreListStore: IgnoreListStore {
    private struct State {
        var list = IgnoreList()
        var loadError: String?
    }

    private let fileURL: URL
    private let store: any FileStore
    private let state: Mutex<State>

    public init(fileURL: URL, store: any FileStore) {
        self.fileURL = fileURL
        self.store = store
        state = Mutex(Self.load(fileURL, store: store))
    }

    /// `~/Library/Application Support/<bundle id>/ignore.json`.
    public static func defaultLocation(bundleID: String = "dev.aistra.macglanz") -> URL {
        URL.applicationSupportDirectory
            .appending(component: bundleID, directoryHint: .isDirectory)
            .appending(component: "ignore.json", directoryHint: .notDirectory)
    }

    /// The ignore list the app, the CLI and the MCP server all use: the person's own file plus the
    /// admin's `ignorePaths` (SPEC-020 REQ-MDM-01).
    public static func withManagedPaths(
        _ managed: ManagedConfig?, fileURL: URL = defaultLocation(), store: any FileStore, homeDirectory: URL
    ) -> UnionIgnoreListStore {
        UnionIgnoreListStore(
            store: FileIgnoreListStore(fileURL: fileURL, store: store),
            extraPaths: managed?.ignorePaths ?? [], homeDirectory: homeDirectory
        )
    }

    public var current: IgnoreList { state.withLock { $0.list } }

    public func add(path: URL) throws {
        try change { $0.adding(path: path) }
    }

    public func remove(path: String) throws {
        try change { $0.removing(path: path) }
    }

    private func change(_ transform: (IgnoreList) -> IgnoreList) throws {
        try state.withLock { state in
            if let loadError = state.loadError {
                throw CocoaError(.fileReadCorruptFile, userInfo: [NSLocalizedDescriptionKey: loadError])
            }
            let changed = transform(state.list)
            try save(changed)
            state.list = changed
        }
    }

    private static func load(_ fileURL: URL, store: any FileStore) -> State {
        guard store.exists(fileURL) else { return State() }
        do {
            return State(list: try JSONDecoder().decode(IgnoreList.self, from: try store.data(contentsOf: fileURL)))
        } catch {
            return State(loadError: "The ignore list at \(fileURL.path(percentEncoded: false)) cannot be read: \(error)")
        }
    }

    private func save(_ list: IgnoreList) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try store.createDirectory(at: fileURL.deletingLastPathComponent())
        try store.write(encoder.encode(list), to: fileURL)
    }
}
