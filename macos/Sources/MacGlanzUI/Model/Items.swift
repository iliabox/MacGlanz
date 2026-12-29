// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import MacGlanzCore
import SwiftUI

/// A junk category on the System Junk screen (SPEC-004).
public struct JunkCategory: Identifiable, Hashable, Sendable {
    public let id: String
    public let title: String
    public let detail: String
    public let size: Int64
    public let tint: Color
    /// Opt-in categories (e.g. mail attachments) start unchecked.
    public let selectedByDefault: Bool
    /// The rules whose items belong here (CON-01: every item names its rule).
    public let ruleIDs: Set<String>

    public init(
        id: String, title: String, detail: String, size: Int64, tint: Color,
        selectedByDefault: Bool = true, ruleIDs: Set<String> = []
    ) {
        self.id = id
        self.title = title
        self.detail = detail
        self.size = size
        self.tint = tint
        self.selectedByDefault = selectedByDefault
        self.ruleIDs = ruleIDs
    }

    func withSize(_ size: Int64) -> JunkCategory {
        JunkCategory(
            id: id, title: title, detail: detail, size: size, tint: tint,
            selectedByDefault: selectedByDefault, ruleIDs: ruleIDs
        )
    }

    /// One category per rule file, in a fixed order. Browser caches start unchecked (REQ-JNK-07).
    public static func categories(for rules: RuleSet) -> [JunkCategory] {
        var sources: [String] = []
        for rule in rules.all where !sources.contains(rule.source) {
            sources.append(rule.source)
        }
        let order = ["xcode", "packages", "system", "browsers", "tmp"]
        return sources
            .sorted { (order.firstIndex(of: $0) ?? order.count, $0) < (order.firstIndex(of: $1) ?? order.count, $1) }
            .map { source in
                category(source: source, ruleIDs: Set(rules.all.filter { $0.source == source }.map(\.id)))
            }
    }

    private static func category(source: String, ruleIDs: Set<String>) -> JunkCategory {
        switch source {
        case "xcode":
            JunkCategory(id: source, title: loc("Developer Data"), detail: loc("Xcode build caches, archives and device support"),
                         size: 0, tint: .orange, ruleIDs: ruleIDs)
        case "packages":
            JunkCategory(id: source, title: loc("Package Caches"),
                         detail: loc("Downloads kept by npm, pip, Homebrew and other package managers. Off by default."),
                         size: 0, tint: .teal, selectedByDefault: false, ruleIDs: ruleIDs)
        case "system":
            JunkCategory(id: source, title: loc("System Logs"), detail: loc("Crash reports and diagnostic logs"),
                         size: 0, tint: .pink, ruleIDs: ruleIDs)
        case "browsers":
            JunkCategory(id: source, title: loc("Browser Caches"), detail: loc("Safari, Chrome and Firefox caches. Off by default."),
                         size: 0, tint: .blue, selectedByDefault: false, ruleIDs: ruleIDs)
        case "tmp":
            JunkCategory(id: source, title: loc("Temporary Files"),
                         detail: loc("System temporary files. Open or recently modified files are skipped."),
                         size: 0, tint: .gray, ruleIDs: ruleIDs)
        default:
            JunkCategory(id: source, title: loc("Other Junk"), detail: ruleIDs.sorted().joined(separator: ", "),
                         size: 0, tint: .teal, ruleIDs: ruleIDs)
        }
    }
}

/// A large or old file on the Large Files screen (SPEC-005).
public struct LargeFile: Identifiable, Hashable, Sendable {
    public let id: String
    public let name: String
    public let location: String
    public let kind: String
    public let symbol: String
    public let modifiedAt: Date
    /// What the file takes on disk.
    public let size: Int64
    /// What removing it is sure to free.
    public let freeable: Int64
    public let isOld: Bool

    public init(
        id: String, name: String, location: String, kind: String, symbol: String,
        modifiedAt: Date, size: Int64, isOld: Bool, freeable: Int64? = nil
    ) {
        self.freeable = freeable ?? size
        self.id = id
        self.name = name
        self.location = location
        self.kind = kind
        self.symbol = symbol
        self.modifiedAt = modifiedAt
        self.size = size
        self.isOld = isOld
    }
}

/// One part of an app's footprint (bundle, support files, caches…).
public struct AppComponent: Identifiable, Hashable, Sendable {
    public let title: String
    public let size: Int64
    public var id: String { title }
}

/// An installed app on the Applications screen (SPEC-007).
public struct InstalledApp: Identifiable, Hashable, Sendable {
    public let id: String
    public let name: String
    public let version: String
    /// What the bundle takes on disk.
    public let size: Int64
    /// What removing it is sure to free.
    public let freeableSize: Int64
    /// Nil when Spotlight does not know.
    public let lastUsed: Date?
    public let isUnused: Bool
    public let tint: Color
    /// Apple and system apps are shown but never uninstalled.
    public let isReadOnly: Bool
    /// The bundle on disk; nil for sample apps.
    public let path: URL?

    public init(
        id: String, name: String, version: String, size: Int64, lastUsed: Date?, isUnused: Bool, tint: Color,
        isReadOnly: Bool = false, path: URL? = nil, freeableSize: Int64? = nil
    ) {
        self.freeableSize = freeableSize ?? size
        self.id = id
        self.name = name
        self.version = version
        self.size = size
        self.lastUsed = lastUsed
        self.isUnused = isUnused
        self.tint = tint
        self.isReadOnly = isReadOnly
        self.path = path
    }

    var initial: String { String(name.prefix(1)) }

    /// Placeholder split until the real leftovers scanner exists (SPEC-007).
    var components: [AppComponent] {
        let shares: [(String, Double)] = [
            (loc("Application"), 0.74),
            (loc("Application Support"), 0.15),
            (loc("Caches"), 0.08),
            (loc("Preferences"), 0.02),
            (loc("Logs and Reports"), 0.01)
        ]
        return shares.map { AppComponent(title: $0.0, size: Int64(Double(size) * $0.1)) }
    }
}

/// How much of a storage category could be read.
public enum StorageAccess: Sendable, Hashable {
    case full
    /// The size is only what could be read.
    case partial
    /// Nothing worth showing could be read; the bytes are counted in "Other".
    case denied
}

/// A slice of the storage bar on the Smart Scan screen (SPEC-005).
public struct StorageSegment: Identifiable, Hashable, Sendable {
    /// What no category accounts for.
    static let otherID = "other"

    public let id: String
    public let title: String
    public let size: Int64
    public let color: Color
    public let access: StorageAccess

    public init(id: String, title: String, size: Int64, color: Color, access: StorageAccess = .full) {
        self.id = id
        self.title = title
        self.size = size
        self.color = color
        self.access = access
    }

    /// The size as the screen says it.
    var sizeText: String {
        switch access {
        case .full: size.byteString
        case .partial: loc("\(size.byteString) · partly readable")
        case .denied: loc("No access")
        }
    }
}

/// Filter on the Large Files screen.
public enum FileFilter: String, CaseIterable, Identifiable, Sendable {
    case all
    case large
    case old

    public var id: String { rawValue }

    var title: String {
        switch self {
        case .all: loc("All")
        case .large: loc("Over 1 GB")
        case .old: loc("Old")
        }
    }

    func includes(_ file: LargeFile) -> Bool {
        switch self {
        case .all: true
        case .large: file.size >= .gigabyte
        case .old: file.isOld
        }
    }
}
