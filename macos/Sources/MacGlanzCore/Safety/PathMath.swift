// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation

/// Plain string math on absolute file paths. Comparisons are per path component, so
/// `/usr` never matches `/usrdata`.
public enum PathMath {
    /// Standardized absolute path without a trailing slash (`/` stays `/`).
    public static func path(of url: URL) -> String {
        normalized(url.standardizedFileURL.path(percentEncoded: false))
    }

    /// The path of an entry of `folder`, itself a result of `path(of:)`. Plain text, unlike
    /// `path(of:)`, which asks the disk: a walk over millions of files cannot afford that.
    public static func path(appending name: String, to folder: String) -> String {
        folder == "/" ? "/" + name : folder + "/" + name
    }

    /// macOS also opens `<path>` as `/.nofollow<path>` and `/.resolve/<number><path>`, spellings that
    /// resolving symbolic links leaves as they are. Gives `<path>`; other paths stay as they are.
    /// Whatever compares paths as text compares this one, or a protected file has a second name.
    public static func withoutMagicPrefix(_ path: String) -> String {
        guard path.hasPrefix("/.") else { return path }
        var components = path.split(separator: "/")[...]
        while let first = components.first?.lowercased() {
            if first == ".nofollow" {
                components = components.dropFirst()
            } else if first == ".resolve", components.dropFirst().first?.allSatisfy(\.isNumber) == true {
                components = components.dropFirst(2)
            } else {
                break
            }
        }
        return "/" + components.joined(separator: "/")
    }

    /// `path(of:)` of the file itself, however it was spelled.
    public static func plainPath(of url: URL) -> String {
        path(of: URL(filePath: withoutMagicPrefix(path(of: url))))
    }

    public static func normalized(_ path: String) -> String {
        var result = path
        while result.count > 1, result.hasSuffix("/") {
            result.removeLast()
        }
        return result
    }

    public static func isSameOrDescendant(_ path: String, of ancestor: String) -> Bool {
        if ancestor == "/" { return path.hasPrefix("/") }
        return path == ancestor || path.hasPrefix(ancestor + "/")
    }

    public static func isSameOrDescendant(_ path: URL, of ancestor: URL) -> Bool {
        isSameOrDescendant(self.path(of: path), of: self.path(of: ancestor))
    }

    /// The system's own aliases at the top of the disk, which are symbolic links by design.
    private static let systemAliases: Set<String> = ["/var", "/tmp", "/etc"]

    /// True when a folder on the way to `url` (or `url` itself) is a symbolic link, other than the
    /// system aliases `/var`, `/tmp` and `/etc` (SPEC-022 REQ-SEC-02/03). A path that does not exist
    /// is not a link. Reads the real disk, one `lstat` per path component.
    public static func hasUnexpectedSymlink(_ url: URL) -> Bool {
        var current = ""
        for component in withoutMagicPrefix(path(of: url)).split(separator: "/") {
            current += "/" + component
            guard !systemAliases.contains(current) else { continue }
            let values = try? URL(filePath: current).resourceValues(forKeys: [.isSymbolicLinkKey])
            if values?.isSymbolicLink == true { return true }
        }
        return false
    }

    /// True when one path contains the other.
    public static func overlaps(_ first: URL, _ second: URL) -> Bool {
        isSameOrDescendant(first, of: second) || isSameOrDescendant(second, of: first)
    }

    /// `a/b` for `/root/a/b` under `/root`; nil for the root itself or a path outside it.
    public static func relativePath(of url: URL, under root: URL) -> String? {
        let itemPath = self.path(of: url)
        let rootPath = self.path(of: root)
        guard itemPath != rootPath, isSameOrDescendant(itemPath, of: rootPath) else { return nil }
        return String(itemPath.dropFirst(rootPath == "/" ? 1 : rootPath.count + 1))
    }

    /// Items inside a Trash folder are never cleaned again.
    public static func isInTrash(_ url: URL) -> Bool {
        url.standardizedFileURL.pathComponents.contains(where: isTrashFolder)
    }

    /// `isInTrash(_:)` for a caller that already has `path(of:)`, as a walk does.
    public static func isInTrash(standardizedPath: String) -> Bool {
        standardizedPath.split(separator: "/").contains { isTrashFolder(String($0)) }
    }

    private static func isTrashFolder(_ name: String) -> Bool {
        name == ".Trash" || name == ".Trashes"
    }

    /// Expands a leading `~` with the given home folder.
    public static func expandingTilde(_ path: String, homeDirectory: URL) -> String {
        if path == "~" { return self.path(of: homeDirectory) }
        guard path.hasPrefix("~/") else { return path }
        return self.path(of: homeDirectory) + String(path.dropFirst(1))
    }

    /// `~/a/b` for `/Users/me/a/b` when the home folder is `/Users/me`; other paths stay as they are.
    public static func abbreviatingHome(_ url: URL, homeDirectory: URL) -> String {
        let itemPath = path(of: url)
        if itemPath == path(of: homeDirectory) { return "~" }
        guard let relative = relativePath(of: url, under: homeDirectory) else { return itemPath }
        return "~/" + relative
    }
}
