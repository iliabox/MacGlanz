// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import MacGlanzCore
import SwiftUI

/// Measures the well-known top-level categories of the startup volume for the Smart Scan storage
/// bar (SPEC-005). Kept out of `AppModel` so the model only orchestrates; all methods are
/// `nonisolated` and pure, so they run inside `Task.detached` without touching the main actor.
enum StorageMeasurer {
    /// One top-level category of the startup volume: folder, label and color.
    struct CategoryFolder {
        let id: String
        let title: String
        let path: URL
        let color: Color
    }

    /// Folder paths and labels for the storage breakdown, in display order.
    static func categoryFolders(home: URL) -> [CategoryFolder] {
        let folder = { (name: String) in home.appending(component: name, directoryHint: .isDirectory) }
        return [
            CategoryFolder(
                id: "system", title: loc("System"),
                path: URL(filePath: "/System", directoryHint: .isDirectory), color: .gray
            ),
            CategoryFolder(
                id: "apps", title: loc("Applications"),
                path: URL(filePath: "/Applications", directoryHint: .isDirectory), color: .blue
            ),
            CategoryFolder(id: "photos", title: loc("Photos"), path: folder("Pictures"), color: .teal),
            CategoryFolder(id: "music", title: loc("Music"), path: folder("Music"), color: .pink),
            CategoryFolder(id: "movies", title: loc("Movies"), path: folder("Movies"), color: .purple),
            CategoryFolder(id: "documents", title: loc("Documents"), path: folder("Documents"), color: .orange),
            CategoryFolder(id: "downloads", title: loc("Downloads"), path: folder("Downloads"), color: .green),
            CategoryFolder(id: "desktop", title: loc("Desktop"), path: folder("Desktop"), color: .yellow)
        ]
    }

    static func measureCategories(home: URL, index: any DiskIndexing) -> [StorageSegment] {
        let folders = categoryFolders(home: home)
        var measured: [Int64] = []
        var total: Int64 = 0
        for folder in folders {
            let size = index.size(of: folder.path)
            measured.append(size)
            total += size
        }
        // "Other" is whatever is left on the volume.
        let root = URL(filePath: "/")
        let capacity = try? root.resourceValues(forKeys: [.volumeTotalCapacityKey, .volumeAvailableCapacityForImportantUsageKey])
        let used = max(0, capacity.flatMap { values -> Int64? in
            guard let totalCapacity = values.volumeTotalCapacity,
                  let available = values.volumeAvailableCapacityForImportantUsage else { return nil }
            return Int64(totalCapacity) - Int64(available)
        } ?? 0)
        let other = max(0, used - total)
        var segments = zip(folders, measured).map { folder, size in
            StorageSegment(id: folder.id, title: folder.title, size: size, color: folder.color)
        }
        if other > 0 {
            segments.append(StorageSegment(id: "other", title: loc("Other"), size: other, color: .secondary.opacity(0.5)))
        }
        return segments
    }
}
