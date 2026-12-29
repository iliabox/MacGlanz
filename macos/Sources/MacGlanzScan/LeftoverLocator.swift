// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore

/// An app's files in the exact list of standard places in the user's Library (SPEC-007
/// REQ-APP-02). Only what exists is returned; protected paths and links never are, and a name or
/// bundle id that is empty or could leave its folder ("/", "..") is not used. Read only.
public struct LeftoverLocator: LeftoverLocating {
    /// A folder under ~/Library, which key names the item in it, and the suffix added to it.
    private struct Place {
        let folder: String
        let key: Leftover.Match
        var suffix = ""
    }

    /// A bundle id place comes before the name place in the same folder, so an app whose name is its
    /// bundle id is listed once, as found by the id. Group Containers are not guessed: a group's id
    /// does not follow from the bundle id.
    private static let places = [
        Place(folder: "Application Support", key: .bundleID),
        Place(folder: "Application Support", key: .name),
        Place(folder: "Caches", key: .bundleID),
        Place(folder: "Caches", key: .name),
        Place(folder: "Containers", key: .bundleID),
        Place(folder: "HTTPStorages", key: .bundleID),
        Place(folder: "HTTPStorages", key: .bundleID, suffix: ".binarycookies"),
        Place(folder: "WebKit", key: .bundleID),
        Place(folder: "Preferences", key: .bundleID, suffix: ".plist"),
        Place(folder: "LaunchAgents", key: .bundleID, suffix: ".plist"),
        Place(folder: "Logs", key: .name),
        Place(folder: "Saved Application State", key: .bundleID, suffix: ".savedState")
    ]

    private let fileSystem: any FileAttributesReading
    private let diskIndex: any DiskIndexing
    private let homeDirectory: URL

    public init(fileSystem: any FileAttributesReading, diskIndex: any DiskIndexing, homeDirectory: URL) {
        self.fileSystem = fileSystem
        self.diskIndex = diskIndex
        self.homeDirectory = homeDirectory
    }

    public func leftovers(for app: AppInfo) -> [Leftover] {
        let library = homeDirectory.appending(component: "Library", directoryHint: .isDirectory)
        var seen = Set<String>()
        return Self.places.compactMap { place -> Leftover? in
            let key = place.key == .bundleID ? app.bundleID : app.name
            guard Self.isSafe(key) else { return nil }
            let path = library.appending(component: place.folder, directoryHint: .isDirectory)
                .appending(component: key + place.suffix)
            guard seen.insert(PathMath.path(of: path)).inserted,
                  !ProtectedPaths.isProtected(path, homeDirectory: homeDirectory),
                  let kind = try? fileSystem.attributes(of: path).kind, kind == .file || kind == .directory
            else { return nil }
            let sizes = diskIndex.sizes(of: path)
            return Leftover(path: path, size: sizes.onDisk, match: place.key, freeableSize: sizes.freeable)
        }
    }

    private static func isSafe(_ component: String) -> Bool {
        !component.isEmpty && !component.contains("/") && component != "." && component != ".."
    }
}
