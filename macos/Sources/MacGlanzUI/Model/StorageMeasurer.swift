// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import MacGlanzCore
import SwiftUI

/// Measures the categories of the startup volume for the Smart Scan storage bar (SPEC-005
/// REQ-STO-07). Kept out of `AppModel` so the model only orchestrates; everything is `nonisolated`
/// and runs off the main actor. No byte is counted in two categories.
enum StorageMeasurer {
    /// What an unreadable folder inside means for the size.
    enum Reading: Sendable {
        /// The person's own folder: the size is marked as partial.
        case personal
        /// Some system-owned folders are always closed: the size is shown as measured.
        case system
        /// Only public leftovers can be read: no size at all.
        case allOrNothing
    }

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
        var reading = Reading.system

        func access(bytes: Int64, complete: Bool) -> StorageAccess {
            if complete { return .full }
            // A closed folder would otherwise show the few kilobytes next to it as its size.
            if bytes < StorageMeasurer.smallestTrustedSize || reading == .allOrNothing { return .denied }
            return reading == .personal ? .partial : .full
        }
    }

    private static let smallestTrustedSize: Int64 = 1_000_000

    /// The named system colors that are left look like the ones already taken.
    private static let olive = Color(red: 0.55, green: 0.62, blue: 0.20)
    private static let maroon = Color(red: 0.62, green: 0.25, blue: 0.36)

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
            CategoryFolder(id: id, title: title, paths: [inHome(name)], color: color, reading: .personal)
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
                excluded: [userLibrary] + personalFolders.flatMap(\.paths), color: olive, isOptional: true
            ),
            CategoryFolder(
                id: "otherUsers", title: loc("Other Users"), paths: [folder("/Users")],
                excluded: [home, folder("/Users/Shared")], color: maroon, isOptional: true, reading: .allOrNothing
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
        let measured = await withTaskGroup(of: (Int, Int64, Bool).self) { group in
            for (position, category) in folders.enumerated() {
                for path in category.paths {
                    group.addTask {
                        let size = index.measure(of: path, excluding: category.excluded)
                        return (position, size.bytes, size.complete)
                    }
                }
            }
            return await group.reduce(into: [Int: (bytes: Int64, complete: Bool)]()) { sums, size in
                let sum = sums[size.0] ?? (0, true)
                sums[size.0] = (sum.bytes + size.1, sum.complete && size.2)
            }
        }
        var segments = folders.enumerated().compactMap { position, category -> StorageSegment? in
            let sum = measured[position] ?? (0, true)
            if category.isOptional, sum.bytes == 0, sum.complete { return nil }
            let access = category.access(bytes: sum.bytes, complete: sum.complete)
            return StorageSegment(
                id: category.id, title: category.title, size: access == .denied ? 0 : sum.bytes,
                color: category.color, access: access
            )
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
