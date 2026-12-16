// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation

/// An installed app (SPEC-007 §4).
public struct AppInfo: Identifiable, Sendable, Equatable, Codable {
    public let bundleID: String
    public let name: String
    public let path: URL
    public let version: String
    public let size: Int64
    public let lastUsed: Date?

    public init(bundleID: String, name: String, path: URL, version: String = "", size: Int64 = 0, lastUsed: Date? = nil) {
        self.bundleID = bundleID
        self.name = name
        self.path = path
        self.version = version
        self.size = size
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
    public let path: URL
    public let size: Int64

    public init(path: URL, size: Int64) {
        self.path = path
        self.size = size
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

/// A newer version an app's own update feed offers (SPEC-007 REQ-APP-06).
public struct AppUpdate: Identifiable, Sendable, Equatable {
    public let appPath: URL
    public let name: String
    public let installedVersion: String
    public let newVersion: String

    public init(appPath: URL, name: String, installedVersion: String, newVersion: String) {
        self.appPath = appPath
        self.name = name
        self.installedVersion = installedVersion
        self.newVersion = newVersion
    }

    public var id: String { PathMath.path(of: appPath) }
}

/// What one check found: apps with a readable HTTPS feed, feeds that failed, and updates.
public struct UpdateCheckResult: Sendable, Equatable {
    public let checked: Int
    public let failed: Int
    public let updates: [AppUpdate]

    public init(checked: Int, failed: Int, updates: [AppUpdate]) {
        self.checked = checked
        self.failed = failed
        self.updates = updates
    }
}

/// Checks app update feeds on request only; downloads and installs nothing (owner decision 5A).
public protocol UpdateChecking: Sendable {
    func check(appsAt paths: [URL]) async -> UpdateCheckResult
}

/// Opens an app so it can update itself.
public protocol AppOpening: Sendable {
    @MainActor func openApp(at url: URL)
}
