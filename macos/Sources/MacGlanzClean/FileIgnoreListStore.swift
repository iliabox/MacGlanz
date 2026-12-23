// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore
import Synchronization

/// The user's ignore list as a JSON file in Application Support (REQ-SAF-03). It is kept in memory,
/// so scanners can ask for it on every path, and read again when the file changes: the app, the CLI
/// and the MCP server run side by side. A damaged file is never overwritten, and it stops every
/// clean until the user fixes or removes it.
public final class FileIgnoreListStore: IgnoreListStore {
    /// What the file looked like when it was last read.
    private enum Stamp: Equatable {
        case missing
        case unknown
        case file(FileAttributes)
    }

    private struct State {
        var list = IgnoreList()
        var loadError: String?
        var stamp = Stamp.missing
        var checkedAt = Date.distantPast
    }

    /// Looking at the file for every scanned path would slow a scan down.
    static let checkInterval: TimeInterval = 1

    private let fileURL: URL
    private let store: any SharedFileAccess
    private let clock: any Clock
    private let state = Mutex(State())

    public init(fileURL: URL, store: any SharedFileAccess, clock: any Clock = SystemClock()) {
        self.fileURL = fileURL
        self.store = store
        self.clock = clock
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
        _ managed: ManagedConfig?, fileURL: URL = defaultLocation(), store: any SharedFileAccess, homeDirectory: URL
    ) -> UnionIgnoreListStore {
        UnionIgnoreListStore(
            store: FileIgnoreListStore(fileURL: fileURL, store: store),
            extraPaths: managed?.ignorePaths ?? [], homeDirectory: homeDirectory
        )
    }

    public var current: IgnoreList {
        state.withLock { state in
            refresh(&state)
            return state.list
        }
    }

    public var isUnreadable: Bool {
        state.withLock { state in
            refresh(&state)
            return state.loadError != nil
        }
    }

    public func add(path: URL) throws {
        try change { $0.adding(path: path) }
    }

    public func remove(path: String) throws {
        try change { $0.removing(path: path) }
    }

    private func change(_ transform: (IgnoreList) -> IgnoreList) throws {
        try state.withLock { state in
            try store.withExclusiveAccess(to: fileURL) {
                refresh(&state, force: true)
                if let loadError = state.loadError {
                    throw CocoaError(.fileReadCorruptFile, userInfo: [NSLocalizedDescriptionKey: loadError])
                }
                let changed = transform(state.list)
                try save(changed)
                state.list = changed
                state.stamp = stamp()
            }
        }
    }

    /// Reads the file again if it changed. From a damaged file the last good list stays, so what it
    /// names is still left out of scans.
    private func refresh(_ state: inout State, force: Bool = false) {
        let now = clock.now()
        guard force || abs(now.timeIntervalSince(state.checkedAt)) >= Self.checkInterval else { return }
        state.checkedAt = now
        // Taken before reading: a change in between is noticed next time.
        let stamp = stamp()
        guard stamp != state.stamp else { return }
        state.stamp = stamp
        guard stamp != .missing else {
            state.list = IgnoreList()
            state.loadError = nil
            return
        }
        do {
            state.list = try JSONDecoder().decode(IgnoreList.self, from: try store.data(contentsOf: fileURL))
            state.loadError = nil
        } catch {
            state.loadError = "The ignore list at \(fileURL.path(percentEncoded: false)) cannot be read: \(error)"
        }
    }

    private func stamp() -> Stamp {
        // A new URL each time: a URL keeps the file attributes it has read once.
        let url = URL(filePath: fileURL.path(percentEncoded: false), directoryHint: .notDirectory)
        guard store.exists(url) else { return .missing }
        return (try? store.attributes(of: url)).map(Stamp.file) ?? .unknown
    }

    private func save(_ list: IgnoreList) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try store.createDirectory(at: fileURL.deletingLastPathComponent())
        try store.write(encoder.encode(list), to: fileURL)
    }
}
