// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import MacGlanzCore
import SwiftUI

/// Measures the categories of the startup volume for the Smart Scan storage bar (SPEC-005
/// REQ-STO-07). Kept out of `AppModel` so the model only orchestrates; everything is `nonisolated`
/// and runs off the main actor. No byte is counted in two categories.
enum StorageMeasurer {
    /// One category of the startup volume: the folders it adds up, label and color.
    struct CategoryFolder: Sendable {
        let id: String
        let title: String
        let paths: [URL]
        /// Folders inside `paths` that another category counts.
        var excluded: [URL] = []
        let color: Color
        /// Leaves the category out of the bar and legend when there is nothing in it.
        var isOptional = false
    }

    /// Downloaded Xcode parts that macOS keeps under `/System`, though they take data-volume space.
    private static let developerAssets = [
        "iOSSimulatorRuntime", "watchOSSimulatorRuntime", "appleTVOSSimulatorRuntime", "xrOSSimulatorRuntime",
        "AppleDeveloperDocumentation", "MetalToolchain"
    ].map { folder("/System/Library/AssetsV2/com_apple_MobileAsset_\($0)") }

    private static func folder(_ path: String) -> URL {
        URL(filePath: path, directoryHint: .isDirectory)
    }

    /// The categories in display order.
    static func categoryFolders(home: URL) -> [CategoryFolder] {
        let inHome = { (name: String) in home.appending(path: name, directoryHint: .isDirectory) }
        let personal = { (id: String, title: String, name: String, color: Color) in
            CategoryFolder(id: id, title: title, paths: [inHome(name)], color: color)
        }
        let userLibrary = inHome("Library")
        let userDeveloper = inHome("Library/Developer")
        let systemDeveloper = folder("/Library/Developer")
        let personalFolders = [
            personal("photos", loc("Photos"), "Pictures", .teal),
            personal("music", loc("Music"), "Music", .pink),
            personal("movies", loc("Movies"), "Movies", .purple),
            personal("documents", loc("Documents"), "Documents", .orange),
            personal("downloads", loc("Downloads"), "Downloads", .green),
            personal("desktop", loc("Desktop"), "Desktop", .yellow)
        ]
        return [
            CategoryFolder(id: "system", title: loc("System"), paths: [folder("/System")], excluded: developerAssets, color: .gray),
            CategoryFolder(id: "apps", title: loc("Applications"), paths: [folder("/Applications")], color: .blue),
            CategoryFolder(
                id: "developer", title: loc("Developer"), paths: [userDeveloper, systemDeveloper] + developerAssets,
                color: .indigo, isOptional: true
            ),
            CategoryFolder(
                id: "appData", title: loc("App Data"), paths: [userLibrary], excluded: [userDeveloper],
                color: .brown, isOptional: true
            ),
            CategoryFolder(
                id: "shared", title: loc("Shared Data"),
                paths: ["/Library", "/private", "/opt", "/usr/local", "/Users/Shared"].map(folder),
                excluded: [systemDeveloper], color: .mint, isOptional: true
            )
        ] + personalFolders + [
            CategoryFolder(
                id: "homeFiles", title: loc("Other Home Files"), paths: [home],
                excluded: [userLibrary] + personalFolders.flatMap(\.paths), color: .red, isOptional: true
            ),
            CategoryFolder(
                id: "otherUsers", title: loc("Other Users"), paths: [folder("/Users")],
                excluded: [home, folder("/Users/Shared")], color: .cyan, isOptional: true
            )
        ]
    }

    /// Space in use on the startup volume, purgeable files not counted.
    static func usedSpace() -> Int64 {
        let root = URL(filePath: "/")
        let keys: Set<URLResourceKey> = [.volumeTotalCapacityKey, .volumeAvailableCapacityForImportantUsageKey]
        guard let values = try? root.resourceValues(forKeys: keys), let total = values.volumeTotalCapacity,
              let available = values.volumeAvailableCapacityForImportantUsage else { return 0 }
        return max(0, Int64(total) - available)
    }

    /// The segments of the bar. Every folder is walked at the same time: the walks are slow and
    /// independent. "Other" is whatever is left of `used`.
    static func measureCategories(home: URL, index: any DiskIndexing, used: Int64) async -> [StorageSegment] {
        let folders = categoryFolders(home: home)
        let sizes = await withTaskGroup(of: (Int, Int64).self) { group in
            for (position, category) in folders.enumerated() {
                for path in category.paths {
                    group.addTask { (position, index.measure(of: path, excluding: category.excluded).bytes) }
                }
            }
            return await group.reduce(into: [Int: Int64]()) { $0[$1.0, default: 0] += $1.1 }
        }
        var segments = folders.enumerated().compactMap { position, category -> StorageSegment? in
            let size = sizes[position] ?? 0
            if category.isOptional, size == 0 { return nil }
            return StorageSegment(id: category.id, title: category.title, size: size, color: category.color)
        }
        let other = used - segments.reduce(0) { $0 + $1.size }
        if other > 0 {
            segments.append(StorageSegment(
                id: StorageSegment.otherID, title: loc("Other"), size: other, color: .gray.opacity(0.45)
            ))
        }
        return segments
    }
}
