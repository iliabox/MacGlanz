// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore

/// What the custom About panel shows: app identity, version and copyright with the author
/// (SPEC-012). The name never falls back to the bundle URL: under `swift run`
/// that URL is `.build/debug/`, which would show "Debug" as the app name.
public struct AppMetadata: Equatable, Sendable {
    public let name: String
    public let version: String
    public let build: String?
    public let copyrightLine: String
    public let repositoryURL: URL
    public let supportURL: URL?
    /// Nil in the App Store edition: it comes under Apple's Standard EULA.
    public let licenseLine: String?

    public static let defaultRepositoryURL = URL(string: "https://github.com/iliabox/MacGlanz")!
    public static let defaultSupportURL = URL(string: "https://buymeacoffee.com/stirling")!
    public static let defaultLicenseLine = "GPL-3.0-only"
    /// Opened by the browser from About and the Help menu, in both editions.
    public static let privacyPolicyURL = URL(string: "https://github.com/iliabox/MacGlanz/blob/main/PRIVACY.md")!

    public init(name: String, version: String, build: String?, copyrightLine: String,
                repositoryURL: URL = defaultRepositoryURL, supportURL: URL? = defaultSupportURL,
                licenseLine: String? = defaultLicenseLine) {
        self.name = name
        self.version = version
        self.build = build
        self.copyrightLine = copyrightLine
        self.repositoryURL = repositoryURL
        self.supportURL = supportURL
        self.licenseLine = licenseLine
    }

    /// The running app's bundle. A `swift run` executable has no Info.plist, so the defaults apply.
    public static func ofRunningApp(_ bundle: Bundle = .main) -> AppMetadata {
        metadata(plist: AppInfoPlist(bundle: bundle), isMAS: BuildFlavor.isMAS)
    }

    /// The Buy Me a Coffee link (SPEC-000 CON-09) and the GPL line are only in the regular edition.
    static func metadata(plist: AppInfoPlist?, isMAS: Bool = BuildFlavor.isMAS) -> AppMetadata {
        let name = plist?.displayName ?? plist?.name ?? BuildFlavor.appName(isMAS: isMAS)
        let version = plist?.shortVersionString ?? plist?.build ?? AppConstants.version
        return AppMetadata(
            name: name, version: version, build: plist?.build,
            copyrightLine: "Copyright © 2026 Ilia Bulychov glanz@aistra.dev",
            supportURL: isMAS ? nil : defaultSupportURL,
            licenseLine: isMAS ? nil : defaultLicenseLine
        )
    }
}
