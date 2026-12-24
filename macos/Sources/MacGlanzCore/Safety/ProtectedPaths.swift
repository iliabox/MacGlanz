// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation

/// System locations that are read-only for every write operation (REQ-SAF-02).
/// Scanners and the Cleaner both use this one list (SPEC-001 §4).
public enum ProtectedPaths {
    /// Nothing at or below these prefixes is ever moved, restored over or shredded.
    public static let prefixes: [String] = [
        "/System", "/usr", "/bin", "/sbin", "/private/etc", "/Library/Apple", "/dev"
    ]

    /// Top-level folders that may contain junk but must never be removed as a whole.
    public static let exactPaths: [String] = [
        "/", "/Applications", "/Library", "/Users", "/Volumes", "/private", "/private/var", "/private/tmp"
    ]

    /// The user's own top-level folders, protected as a whole for the same reason.
    static let homeFolders = ["", "Library", "Desktop", "Documents", "Downloads", "Movies", "Music", "Pictures"]

    /// Folders in ~/Library that hold the data of every app: an app's own folder inside may go, the
    /// whole folder never. A rule may start from them, as the bundled rule for `~/Library/Logs` does.
    static let sharedLibraryFolders = [
        "Application Support", "Caches", "Containers", "Group Containers", "Preferences", "Saved Application State",
        "LaunchAgents", "Logs", "Developer", "HTTPStorages", "WebKit"
    ]

    /// Personal data in the home folder, read-only with everything below (owner decision, 2026-12-12).
    /// Their sizes can still be read (Space Map); nothing in them is ever moved.
    static let homeSubtrees = [
        "Library/Keychains", "Library/Mobile Documents", "Library/Mail", "Library/Messages",
        "Library/Calendars", "Library/Application Support/AddressBook", ".ssh", ".gnupg"
    ]

    /// Apple apps' sandbox containers are read-only with everything below: `com.apple.*`, and shared
    /// ones such as `group.com.apple.notes`, where Notes keeps its notes.
    static let appleContainerID = "com.apple."

    public static func isProtected(
        _ url: URL,
        homeDirectory: URL
    ) -> Bool {
        let candidates = variants(of: url)
        guard !candidates.isEmpty else { return true }
        let home = PathMath.path(of: homeDirectory).lowercased()
        let exact = Set(exactPaths.map { $0.lowercased() } + homeFolders.map { PathMath.normalized(home + "/" + $0.lowercased()) }
            + sharedLibraryFolders.map { home + "/library/" + $0.lowercased() })
        return candidates.contains { candidate in
            exact.contains(candidate) || isInProtectedTree(candidate, home: home) || isAncestorOfProtectedSubtree(candidate, home: home)
        }
    }

    /// A folder that holds a protected subtree is protected as a whole (SPEC-022 REQ-SEC-10): moving
    /// it would move what is inside. Generic, so a subtree added to the list protects its parents too.
    private static func isAncestorOfProtectedSubtree(_ candidate: String, home: String) -> Bool {
        homeSubtrees.contains { PathMath.isSameOrDescendant(home + "/" + $0.lowercased(), of: candidate) }
    }

    /// True when a cleaning rule may be rooted here (SPEC-021): the folder can be entered (not
    /// below a protected prefix) and it is not the home folder or one of its top-level folders.
    /// A system folder protected only as a whole is allowed only under `/private/` (the tmp
    /// areas) and for the shared ~/Library folders; `/Applications`, `~`, `/System` stay rejected. The root itself is never a scan
    /// item and the Cleaner re-checks every path (SPEC-001).
    public static func canBeRuleRoot(_ url: URL, homeDirectory: URL) -> Bool {
        guard canEnter(url, homeDirectory: homeDirectory) else { return false }
        let home = PathMath.path(of: homeDirectory).lowercased()
        let homeExact = Set(homeFolders.map { PathMath.normalized(home + "/" + $0.lowercased()) })
        let candidates = variants(of: url)
        if candidates.contains(where: homeExact.contains) { return false }
        if isProtected(url, homeDirectory: homeDirectory) {
            let shared = Set(sharedLibraryFolders.map { home + "/library/" + $0.lowercased() })
            return candidates.contains { $0.hasPrefix("/private/") || shared.contains($0) }
        }
        return true
    }

    /// True when a scanner may look inside the folder: it is not at or below a protected prefix.
    /// Folders protected only as a whole (`/Applications`, `~/Documents`…) can be entered; their
    /// contents may be reported, the folders themselves never.
    public static func canEnter(_ url: URL, homeDirectory: URL) -> Bool {
        let candidates = variants(of: url)
        guard !candidates.isEmpty else { return false }
        let home = PathMath.path(of: homeDirectory).lowercased()
        return !candidates.contains { isInProtectedTree($0, home: home) }
    }

    /// At or below a system prefix, a personal-data folder in ~/Library or an Apple container.
    /// `candidate` and `home` are lowercased paths.
    private static func isInProtectedTree(_ candidate: String, home: String) -> Bool {
        if prefixes.contains(where: { PathMath.isSameOrDescendant(candidate, of: $0.lowercased()) }) { return true }
        if homeSubtrees.contains(where: { PathMath.isSameOrDescendant(candidate, of: home + "/" + $0.lowercased()) }) {
            return true
        }
        return ["containers", "group containers"].contains { folder in
            let containers = home + "/library/" + folder + "/"
            guard candidate.hasPrefix(containers) else { return false }
            let container = candidate.dropFirst(containers.count).prefix { $0 != "/" }
            return container.hasPrefix(appleContainerID) || container.contains("." + appleContainerID)
        }
    }

    /// Lowercased spellings of the same location: as given, with symbolic links resolved,
    /// and with the `/etc`, `/var`, `/tmp` aliases of `/private` (APFS is case-insensitive).
    /// A relative path yields nothing, which counts as protected.
    static func variants(of url: URL) -> [String] {
        let standardized = PathMath.path(of: url)
        guard standardized.hasPrefix("/") else { return [] }
        let resolved = PathMath.path(of: url.standardizedFileURL.resolvingSymlinksInPath())
        var result: Set<String> = [standardized.lowercased(), resolved.lowercased()]
        for path in result {
            for alias in ["/etc", "/var", "/tmp"] where PathMath.isSameOrDescendant(path, of: alias) {
                result.insert("/private" + path)
            }
        }
        return Array(result)
    }
}
