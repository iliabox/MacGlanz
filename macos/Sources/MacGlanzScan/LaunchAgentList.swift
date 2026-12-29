// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore

/// A LaunchAgents folder and whose it is.
public struct LaunchAgentFolder: Sendable {
    public let url: URL
    public let scope: LoginItem.Scope

    public init(url: URL, scope: LoginItem.Scope) {
        self.url = url
        self.scope = scope
    }
}

/// Launch agents read from their plists (SPEC-007 REQ-APP-05). Read only: nothing is loaded,
/// changed or removed. An agent starts at login when its plist says `RunAtLoad` or `KeepAlive`
/// and does not say `Disabled`; overrides kept by launchd itself are not read.
public struct LaunchAgentList: LoginItemListing {
    private let folders: [LaunchAgentFolder]
    private let fileSystem: any DirectoryListing & FileDataReading

    public init(folders: [LaunchAgentFolder], fileSystem: any DirectoryListing & FileDataReading) {
        self.folders = folders
        self.fileSystem = fileSystem
    }

    public func loginItems() -> [LoginItem] {
        folders.flatMap { folder -> [LoginItem] in
            let files = (try? fileSystem.contentsOfDirectory(at: folder.url)) ?? []
            return files.filter { $0.pathExtension == "plist" }.compactMap { item(at: $0, scope: folder.scope) }
        }
        .sorted { $0.label.localizedCaseInsensitiveCompare($1.label) == .orderedAscending }
    }

    private func item(at plist: URL, scope: LoginItem.Scope) -> LoginItem? {
        guard let data = try? fileSystem.data(contentsOf: plist),
              let info = LaunchAgentPlist.decode(data)
        else { return nil }
        let program = info.program ?? info.programArguments?.first ?? ""
        let keepAlive = info.keepAlive?.isActive ?? false
        let starts = (info.runAtLoad ?? false || keepAlive) && !(info.disabled ?? false)
        return LoginItem(
            label: info.label ?? plist.deletingPathExtension().lastPathComponent,
            program: program, startsAtLogin: starts, scope: scope, plist: plist
        )
    }
}

/// A launch agent's plist, as a real type instead of `[String: Any]`. Every key is optional.
public struct LaunchAgentPlist: Codable, Sendable, Equatable {
    public var label: String?
    public var program: String?
    public var programArguments: [String]?
    public var keepAlive: KeepAlive?
    public var runAtLoad: Bool?
    public var disabled: Bool?

    public init(
        label: String? = nil, program: String? = nil, programArguments: [String]? = nil,
        keepAlive: KeepAlive? = nil, runAtLoad: Bool? = nil, disabled: Bool? = nil
    ) {
        self.label = label
        self.program = program
        self.programArguments = programArguments
        self.keepAlive = keepAlive
        self.runAtLoad = runAtLoad
        self.disabled = disabled
    }

    enum CodingKeys: String, CodingKey {
        case label = "Label"
        case program = "Program"
        case programArguments = "ProgramArguments"
        case keepAlive = "KeepAlive"
        case runAtLoad = "RunAtLoad"
        case disabled = "Disabled"
    }

    /// Decodes a plist file's data; nil when the data is not a plist dictionary.
    public static func decode(_ data: Data) -> LaunchAgentPlist? {
        try? PropertyListDecoder().decode(LaunchAgentPlist.self, from: data)
    }

    /// `KeepAlive` is either a plain bool or a dictionary of conditions (launchd); both mean the
    /// agent is kept alive.
    public enum KeepAlive: Codable, Sendable, Equatable {
        case bool(Bool)
        case conditions

        public var isActive: Bool {
            switch self {
            case .bool(let value): value
            case .conditions: true
            }
        }

        public init(from decoder: Decoder) throws {
            let container = try decoder.singleValueContainer()
            if let bool = try? container.decode(Bool.self) {
                self = .bool(bool)
            } else if (try? container.decode([String: JSONValue].self)) != nil {
                self = .conditions
            } else {
                self = .bool(false)
            }
        }

        public func encode(to encoder: Encoder) throws {
            var container = encoder.singleValueContainer()
            switch self {
            case .bool(let value): try container.encode(value)
            case .conditions: try container.encode([String: JSONValue]())
            }
        }
    }
}
