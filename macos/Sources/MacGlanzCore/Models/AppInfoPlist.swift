// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation

/// The keys of an app bundle's Info.plist that MacGlanz reads, as a real type instead of
/// `[String: Any]`. Every key is optional; a missing key decodes as nil.
public struct AppInfoPlist: Codable, Sendable, Equatable {
    public var bundleIdentifier: String?
    public var displayName: String?
    public var name: String?
    public var shortVersionString: String?
    public var build: String?

    public init(
        bundleIdentifier: String? = nil, displayName: String? = nil, name: String? = nil,
        shortVersionString: String? = nil, build: String? = nil
    ) {
        self.bundleIdentifier = bundleIdentifier
        self.displayName = displayName
        self.name = name
        self.shortVersionString = shortVersionString
        self.build = build
    }

    /// The Info.plist of a loaded bundle, wherever the bundle keeps the file.
    public init(bundle: Bundle) {
        let value = { (key: CodingKeys) in bundle.object(forInfoDictionaryKey: key.rawValue) as? String }
        self.init(
            bundleIdentifier: value(.bundleIdentifier), displayName: value(.displayName), name: value(.name),
            shortVersionString: value(.shortVersionString), build: value(.build)
        )
    }

    enum CodingKeys: String, CodingKey {
        case bundleIdentifier = "CFBundleIdentifier"
        case displayName = "CFBundleDisplayName"
        case name = "CFBundleName"
        case shortVersionString = "CFBundleShortVersionString"
        case build = "CFBundleVersion"
    }

    /// Decodes a plist file's data; nil when the data is not a plist dictionary.
    public static func decode(_ data: Data) -> AppInfoPlist? {
        try? PropertyListDecoder().decode(AppInfoPlist.self, from: data)
    }
}
