// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation

/// One place an agent's request touches, for the human who approves it (SPEC-016 §5). Together the
/// places cover every item of the plan: a list of only the largest files could hide a small one.
public struct AgentRequestLocation: Codable, Sendable, Equatable {
    /// `~/Library/Caches/com.example` for several items there, or the path of the only one.
    public let path: String
    public let itemCount: Int
    public let totalBytes: Int64

    public init(path: String, itemCount: Int, totalBytes: Int64) {
        self.path = path
        self.itemCount = itemCount
        self.totalBytes = totalBytes
    }

    /// Groups the items by folder. The person's own folders come first and `~/Library` and system
    /// folders, where junk normally is, after them; the largest first in both.
    public static func places(of items: [(path: URL, size: Int64)], homeDirectory: URL) -> [AgentRequestLocation] {
        let paths = items.map { (path: PathMath.abbreviatingHome($0.path, homeDirectory: homeDirectory), size: $0.size) }
        let places = Dictionary(grouping: paths) { folder(of: $0.path) }.map { folder, members in
            AgentRequestLocation(
                path: members.count == 1 ? members[0].path : folder,
                itemCount: members.count, totalBytes: members.reduce(0) { $0 + $1.size }
            )
        }
        return places.sorted { first, second in
            if first.isPersonal != second.isPersonal { return first.isPersonal }
            return first.totalBytes == second.totalBytes ? first.path < second.path : first.totalBytes > second.totalBytes
        }
    }

    private var isPersonal: Bool {
        path.hasPrefix("~/") && !PathMath.isSameOrDescendant(path, of: "~/Library")
    }

    /// `~/Documents/Taxes`, but `~/Library/Caches/com.example`: one level more where apps keep files.
    private static func folder(of path: String) -> String {
        let depth = path.hasPrefix("~/") && !path.hasPrefix("~/Library/") ? 3 : 4
        return path.split(separator: "/", omittingEmptySubsequences: false).prefix(depth).joined(separator: "/")
    }
}
