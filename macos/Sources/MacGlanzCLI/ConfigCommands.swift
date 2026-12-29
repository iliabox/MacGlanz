// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore

/// `macglanz-cli config show|validate` (SPEC-020 REQ-MDM-04/05): the effective configuration with
/// the source of every key (`managed` file, `profile` or `defaults write`, `user`), and strict validation
/// of a config file — one invalid key exits 1 and names the key.
struct ConfigCommand {
    struct Dependencies {
        let console: any Console
        let readFile: @Sendable (URL) throws -> Data
        let preferences: (any PreferencesStore)?
        let managedConfig: (any ManagedConfigReading)?
    }

    let dependencies: Dependencies

    func run(_ action: ConfigAction) throws -> ExitCode {
        switch action {
        case .show(let json): return try show(json: json)
        case .validate(let file, let json): return try validate(file: file, json: json)
        }
    }

    private func show(json: Bool) throws -> ExitCode {
        let managed = dependencies.managedConfig?.managedConfig()
        let preferences = dependencies.preferences
        let profile = dependencies.managedConfig?.profileSettings ?? []
        func source(_ setting: ManagedSetting) -> String {
            guard managed?.pins(setting) == true else { return "user" }
            return profile.contains(setting) ? "profile" : "managed"
        }
        var rows: [ConfigRowDTO] = []
        if let preferences {
            rows = [
                ConfigRowDTO(key: "language", value: preferences.language.rawValue, source: source(.language)),
                ConfigRowDTO(key: "dryRun", value: "\(preferences.dryRun)", source: source(.dryRun)),
                ConfigRowDTO(
                    key: "schedule",
                    value: "\(preferences.schedule.frequency.rawValue), autoClean=\(preferences.schedule.autoClean)",
                    source: source(.schedule)
                ),
                ConfigRowDTO(key: "autoCleanCapBytes", value: managed?.autoCleanCapBytes.map(String.init) ?? "default",
                             source: source(.autoCleanCapBytes)),
                ConfigRowDTO(key: "ignorePaths", value: managed?.ignorePaths?.joined(separator: ", ") ?? "[]",
                             source: source(.ignorePaths)),
                ConfigRowDTO(key: "menuBarItem", value: "\(preferences.showsMenuBarItem)",
                             source: source(.menuBarItem)),
                ConfigRowDTO(key: "agentStartsAtLogin", value: "\(preferences.agentStartsAtLogin)",
                             source: source(.agentStartsAtLogin)),
                ConfigRowDTO(key: "shredder", value: "\(preferences.allowsShredding)",
                             source: source(.shredder))
            ]
        }
        if json {
            dependencies.console.write(try CLIJSON.encode(rows))
        } else {
            let lines = rows.map { "\($0.key) = \($0.value) (\($0.source))" }
            dependencies.console.write(lines.joined(separator: "\n") + "\n")
        }
        return .success
    }

    /// Checks a config file (default: the managed-config location); exits 1 naming the key.
    private func validate(file: URL?, json: Bool) throws -> ExitCode {
        let url = file ?? ManagedConfig.defaultFileLocation()
        let data: Data
        do {
            data = try dependencies.readFile(url)
        } catch {
            throw CommandFailure.runtime("Could not read \(url.path): \(String(describing: error))")
        }
        do {
            _ = try ManagedConfig.validate(json: data)
        } catch {
            let message = "\(url.path): \(Self.describe(error))"
            if json {
                dependencies.console.write(try CLIJSON.encode(ValidationDTO(valid: false, errors: [message])))
            } else {
                dependencies.console.log("invalid: \(message)\n")
            }
            return .failure
        }
        if json {
            dependencies.console.write(try CLIJSON.encode(ValidationDTO(valid: true, errors: [])))
        } else {
            dependencies.console.write("\(url.path) is valid.\n")
        }
        return .success
    }

    private static func describe(_ error: Error) -> String {
        switch error {
        case ManagedConfigError.unknownKey(let key):
            return "unknown key '\(key)'"
        case ManagedConfigError.loosensSafety(let key):
            return "'\(key)' would loosen safety; managed config may only tighten it"
        case ManagedConfigError.invalid(let reason):
            return reason
        default:
            return String(describing: error)
        }
    }
}

/// One line of `macglanz-cli config show --json`: the key, its effective value and its source.
private struct ConfigRowDTO: Encodable {
    let key: String
    let value: String
    let source: String
}

private struct ValidationDTO: Encodable {
    let valid: Bool
    let errors: [String]
}
