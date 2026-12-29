// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation

/// The browsers whose data MacGlanz knows (SPEC-009 REQ-PRV-01).
public enum Browser: String, CaseIterable, Sendable, Codable {
    case safari
    case chrome
    case firefox
    case edge

    public var bundleID: String {
        switch self {
        case .safari: "com.apple.Safari"
        case .chrome: "com.google.Chrome"
        case .firefox: "org.mozilla.firefox"
        case .edge: "com.microsoft.edgemac"
        }
    }

    public var name: String {
        switch self {
        case .safari: "Safari"
        case .chrome: "Google Chrome"
        case .firefox: "Firefox"
        case .edge: "Microsoft Edge"
        }
    }
}

public enum BrowserDataKind: String, CaseIterable, Sendable, Codable {
    case cache
    case history
    case cookies
}

/// One kind of a browser's data: the exact files, their size, and whether macOS hid them.
public struct BrowserDataItem: Sendable, Equatable, Identifiable {
    public let kind: BrowserDataKind
    public let files: [Leftover]
    /// The files could not be read without Full Disk Access.
    public let needsFullDiskAccess: Bool

    public init(kind: BrowserDataKind, files: [Leftover], needsFullDiskAccess: Bool = false) {
        self.kind = kind
        self.files = files
        self.needsFullDiskAccess = needsFullDiskAccess
    }

    public var id: BrowserDataKind { kind }
    /// What the files take on disk.
    public var size: Int64 { files.reduce(0) { $0 + $1.size } }
    /// What removing them is sure to free.
    public var freeableSize: Int64 { files.reduce(0) { $0 + $1.freeableSize } }
}

public struct BrowserData: Sendable, Equatable, Identifiable {
    public let browser: Browser
    public let items: [BrowserDataItem]

    public init(browser: Browser, items: [BrowserDataItem]) {
        self.browser = browser
        self.items = items
    }

    public var id: Browser { browser }
}

public protocol BrowserDataLocating: Sendable {
    /// Installed browsers with their data, in `Browser.allCases` order. Read only.
    func browserData() -> [BrowserData]
}

/// Sensitive permissions the audit shows (SPEC-009 REQ-PRV-04).
public enum PrivacyPermission: String, CaseIterable, Sendable, Codable {
    case camera
    case microphone
    case contacts
    case fullDiskAccess
}

/// One app or tool and the sensitive permissions it holds.
public struct PermissionGrant: Sendable, Equatable, Identifiable {
    /// Bundle id, or the path of a tool.
    public let client: String
    public let name: String
    public let permissions: [PrivacyPermission]

    public init(client: String, name: String, permissions: [PrivacyPermission]) {
        self.client = client
        self.name = name
        self.permissions = permissions
    }

    public var id: String { client }
}

/// The audit: nil grants when macOS hides the privacy database (Full Disk Access).
public struct PermissionAudit: Sendable, Equatable {
    public let grants: [PermissionGrant]?
    /// False when some of it could not be read, such as Full Disk Access grants.
    public let isComplete: Bool

    public init(grants: [PermissionGrant]?, isComplete: Bool) {
        self.grants = grants
        self.isComplete = isComplete
    }
}

/// Read only; never revokes anything.
public protocol PermissionAuditing: Sendable {
    func audit() -> PermissionAudit
}

/// One row of the TCC `access` table the audit reads.
public struct TCCAccessRow: Sendable, Equatable {
    public let service: String
    public let client: String
    /// 1 when `client` is a path, 0 when it is a bundle id.
    public let clientIsPath: Bool
    public let authValue: Int32

    public init(service: String, client: String, clientIsPath: Bool, authValue: Int32) {
        self.service = service
        self.client = client
        self.clientIsPath = clientIsPath
        self.authValue = authValue
    }
}

/// Reads the privacy databases (TCC). `nil` when a database cannot be opened read-only.
public protocol TCCDatabaseReading: Sendable {
    func accessRows(in database: URL) -> [TCCAccessRow]?
}

public protocol AppNameResolving: Sendable {
    func name(forBundleID bundleID: String) -> String?
}

/// Clears macOS recent-items lists (REQ-PRV-03). This changes preferences directly — it cannot go
/// through the Trash or be undone — so the UI must warn and ask first.
public protocol RecentItemsClearing: Sendable {
    /// Clears the recent items; returns the defaults domains that were reset.
    func clearRecentItems() throws -> [String]
}

/// The defaults domains that hold the recent apps/documents lists (REQ-PRV-03) — a closed list,
/// never an interpolated domain. The Dock's own preferences are not among them.
public enum RecentItemsDomain {
    public static let list = ["com.apple.recentapps"]
}
