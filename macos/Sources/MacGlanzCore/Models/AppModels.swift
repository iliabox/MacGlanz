// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation

/// An installed app (SPEC-007 §4).
public struct AppInfo: Identifiable, Sendable, Equatable, Codable {
    public let bundleID: String
    public let name: String
    public let path: URL
    public let version: String
    /// What the bundle takes on disk.
    public let size: Int64
    /// What removing it is sure to free: less when it shares space through clones or hard links.
    public let freeableSize: Int64
    public let lastUsed: Date?

    public init(
        bundleID: String, name: String, path: URL, version: String = "", size: Int64 = 0, lastUsed: Date? = nil,
        freeableSize: Int64? = nil
    ) {
        self.bundleID = bundleID
        self.name = name
        self.path = path
        self.version = version
        self.size = size
        self.freeableSize = freeableSize ?? size
        self.lastUsed = lastUsed
    }

    public var id: String { PathMath.path(of: path) }
    /// Made by Apple (bundle id `com.apple.…`).
    public var isApple: Bool { bundleID.hasPrefix("com.apple.") }
    /// Part of macOS, on the sealed system volume.
    public var isSystem: Bool { PathMath.isSameOrDescendant(path, of: URL(filePath: "/System", directoryHint: .isDirectory)) }
}

/// What an app bundle says about itself in its Info.plist.
public struct BundleMetadata: Sendable, Equatable {
    public let bundleID: String?
    public let name: String?
    public let version: String?
    public let lastUsed: Date?

    public init(bundleID: String?, name: String?, version: String?, lastUsed: Date? = nil) {
        self.bundleID = bundleID
        self.name = name
        self.version = version
        self.lastUsed = lastUsed
    }
}

public protocol BundleMetadataReading: Sendable {
    /// Nil when the bundle cannot be read.
    func metadata(ofBundleAt url: URL) -> BundleMetadata?
}

/// When an app was last opened, from Spotlight (SPEC-007 REQ-APP-01).
public protocol LastUsedReading: Sendable {
    func lastUsed(_ url: URL) -> Date?
}

/// The installed apps (REQ-APP-01).
public protocol AppIndexing: Sendable {
    func allApps() -> [AppInfo]
}

/// A file or folder an app left in the user's Library (REQ-APP-02).
public struct Leftover: Identifiable, Sendable, Equatable {
    /// What the item's name was compared with. A name is a guess: other software may use it too.
    public enum Match: Sendable, Equatable {
        case bundleID
        case name
    }

    public let path: URL
    /// What the item takes on disk.
    public let size: Int64
    /// What removing it is sure to free: less when it shares space through clones or hard links.
    public let freeableSize: Int64
    public let match: Match
    /// Another installed app with the same bundle id or name (whichever matched), which may use the item.
    public let sharedWith: URL?

    public init(path: URL, size: Int64, match: Match = .bundleID, sharedWith: URL? = nil, freeableSize: Int64? = nil) {
        self.path = path
        self.size = size
        self.freeableSize = freeableSize ?? size
        self.match = match
        self.sharedWith = sharedWith
    }

    /// True when the item surely belongs to the app alone, so it may be chosen without asking.
    public var isSelectedByDefault: Bool { match == .bundleID && sharedWith == nil }

    /// The same item, told apart from what the other installed apps may use.
    public func compared(for app: AppInfo, with installed: [AppInfo]) -> Leftover {
        let key = { (info: AppInfo) in (match == .bundleID ? info.bundleID : info.name).lowercased() }
        let wanted = key(app)
        let other = wanted.isEmpty ? nil : installed.first { $0.id != app.id && key($0) == wanted }
        return Leftover(path: path, size: size, match: match, sharedWith: other?.path, freeableSize: freeableSize)
    }

    public var id: String { PathMath.path(of: path) }
}

public protocol LeftoverLocating: Sendable {
    func leftovers(for app: AppInfo) -> [Leftover]
}

/// Which apps are running, and asking one to quit the normal way, like ⌘Q (SPEC-007 §6).
public protocol RunningAppControlling: Sendable {
    func isRunning(bundleID: String) -> Bool
    func quit(bundleID: String)
}

/// Whether any app with this bundle id is on the Mac. Bundle ids are compared with case ignored,
/// as Launch Services does.
public protocol InstalledAppChecking: Sendable {
    func isInstalled(bundleID: String) -> Bool
}

/// Files an app that is no longer installed left behind, under one bundle id (REQ-APP-04).
public struct Orphan: Identifiable, Sendable, Equatable {
    public let bundleID: String
    public let leftovers: [Leftover]

    public init(bundleID: String, leftovers: [Leftover]) {
        self.bundleID = bundleID
        self.leftovers = leftovers
    }

    public var id: String { bundleID }
    public var size: Int64 { leftovers.reduce(0) { $0 + $1.size } }
}

public protocol OrphanFinding: Sendable {
    func orphans() -> [Orphan]
}

/// Something that starts when the person logs in (SPEC-007 REQ-APP-05). Read only.
public struct LoginItem: Identifiable, Sendable, Equatable {
    public enum Scope: Sendable, Equatable {
        /// ~/Library/LaunchAgents
        case currentUser
        /// /Library/LaunchAgents
        case allUsers
    }

    public let label: String
    /// The program it runs; empty when the plist names none.
    public let program: String
    public let startsAtLogin: Bool
    public let scope: Scope
    public let plist: URL

    public init(label: String, program: String, startsAtLogin: Bool, scope: Scope, plist: URL) {
        self.label = label
        self.program = program
        self.startsAtLogin = startsAtLogin
        self.scope = scope
        self.plist = plist
    }

    public var id: String { PathMath.path(of: plist) }
}

public protocol LoginItemListing: Sendable {
    func loginItems() -> [LoginItem]
}

/// Opens System Settings → General → Login Items, where the person changes them.
public protocol LoginItemSettingsOpening: Sendable {
    func openLoginItemSettings()
}
