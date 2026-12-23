// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore

/// The real Trash through `FileManager.trashItem`, so Finder's "Put Back" keeps working.
public struct FileManagerTrashService: TrashService {
    private let store: any FileWriting & TrashMoving
    private let homeDirectory: URL

    public init(store: any FileWriting & TrashMoving, homeDirectory: URL) {
        self.store = store
        self.homeDirectory = homeDirectory
    }

    public func moveToTrash(_ path: URL) throws -> URL {
        guard !ProtectedPaths.isProtected(path, homeDirectory: homeDirectory) else {
            throw MacGlanzError.protectedPath(path)
        }
        do {
            return try store.trashItem(at: path)
        } catch {
            throw MacGlanzError.trashFailed(path, underlying: error.localizedDescription)
        }
    }

    @discardableResult
    public func restore(_ trashURL: URL, to destination: URL) throws -> URL {
        try TrashRestorer.restore(trashURL, to: destination, homeDirectory: homeDirectory, store: store)
    }
}

/// Moves an item from the Trash back to where it was (REQ-SAF-05). Shared by the real
/// Trash service and the test Trash so that both restore the same way.
public enum TrashRestorer {
    @discardableResult
    public static func restore(
        _ trashURL: URL, to destination: URL, homeDirectory: URL, store: any FileWriting & TrashMoving
    ) throws -> URL {
        guard !ProtectedPaths.isProtected(destination, homeDirectory: homeDirectory) else {
            throw MacGlanzError.protectedPath(destination)
        }
        guard store.exists(trashURL) else {
            throw MacGlanzError.notFound(trashURL)
        }
        let target = availableDestination(for: destination) { store.exists($0) }
        do {
            try store.createDirectory(at: target.deletingLastPathComponent())
            try store.moveItem(at: trashURL, to: target)
        } catch {
            throw MacGlanzError.restoreFailed(destination, underlying: error.localizedDescription)
        }
        return target
    }

    /// `name.ext`, then `name-restored.ext`, `name-restored-2.ext`… until the name is free.
    public static func availableDestination(for destination: URL, exists: (URL) -> Bool) -> URL {
        guard exists(destination) else { return destination }
        let ext = destination.pathExtension
        let base = destination.deletingPathExtension().lastPathComponent
        let parent = destination.deletingLastPathComponent()
        var attempt = 1
        while true {
            let suffix = attempt == 1 ? "-restored" : "-restored-\(attempt)"
            let name = ext.isEmpty ? base + suffix : "\(base)\(suffix).\(ext)"
            let candidate = parent.appending(component: name, directoryHint: .inferFromPath)
            if !exists(candidate) { return candidate }
            attempt += 1
        }
    }
}
