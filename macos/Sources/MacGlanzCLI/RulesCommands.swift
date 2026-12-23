// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore

/// `macglanz-cli rules list` / `rules validate` (SPEC-011 REQ-CLI-06, SPEC-019 REQ-RUL-14):
/// the bundled rule files plus the plugin directories.
struct RulesCommand {
    struct Dependencies {
        let console: any Console
        let loadRules: (@Sendable () throws -> RuleSet)?
        let ruleFiles: (@Sendable () throws -> [(name: String, data: Data)])?
        let loadRulesWithPlugins: (@Sendable () throws -> PluginLoadResult)?
        let homeDirectory: URL
    }

    let dependencies: Dependencies

    func run(_ action: RulesAction) throws -> ExitCode {
        switch action {
        case .list(let json): return try list(json: json)
        case .validate(let json): return try validate(json: json)
        }
    }

    private func list(json: Bool) throws -> ExitCode {
        if let loadRulesWithPlugins = dependencies.loadRulesWithPlugins {
            let result: PluginLoadResult
            do {
                result = try loadRulesWithPlugins()
            } catch {
                throw CommandFailure.runtime("The rules could not be loaded: \(String(describing: error))")
            }
            if json {
                let rows = result.ruleSet.all.map { rule in
                    RuleDTO(
                        id: rule.id, summary: rule.summary, safety: rule.safety.rawValue,
                        source: rule.source, origin: result.origin(of: rule.id)
                    )
                }
                dependencies.console.write(try CLIJSON.encode(rows))
            } else {
                let lines = result.ruleSet.all.map { rule in
                    "\(rule.id)\t\(rule.summary)\t\(result.origin(of: rule.id))"
                }
                dependencies.console.write(lines.joined(separator: "\n") + "\n")
            }
            return .success
        }
        guard let loadRules = dependencies.loadRules else {
            throw CommandFailure.runtime("The rules are not available in this build.")
        }
        let rules: [PathRule]
        do {
            rules = try loadRules().all
        } catch {
            throw CommandFailure.runtime("The rules could not be loaded: \(String(describing: error))")
        }
        if json {
            dependencies.console.write(try CLIJSON.encode(rules))
        } else {
            dependencies.console.write(rules.map { "\($0.id)\t\($0.summary)" }.joined(separator: "\n") + "\n")
        }
        return .success
    }

    /// Checks every rule file, bundled and plugin (SPEC-019 REQ-RUL-12/14); prints one error per
    /// invalid file and exits 1.
    private func validate(json: Bool) throws -> ExitCode {
        if let loadRulesWithPlugins = dependencies.loadRulesWithPlugins {
            let result: PluginLoadResult
            do {
                result = try loadRulesWithPlugins()
            } catch {
                throw CommandFailure.runtime("The rules could not be loaded: \(String(describing: error))")
            }
            for warning in result.warnings {
                dependencies.console.log("warning: \(warning)\n")
            }
            return try report(json: json, errors: result.errors, filesChecked: result.filesLoaded)
        }
        guard let ruleFiles = dependencies.ruleFiles else {
            throw CommandFailure.runtime("The rules are not available in this build.")
        }
        let files: [(name: String, data: Data)]
        do {
            files = try ruleFiles()
        } catch {
            throw CommandFailure.runtime("The rule files could not be read: \(String(describing: error))")
        }
        var errors: [String] = []
        for file in files {
            do {
                _ = try RuleSet(json: file.data, source: file.name, homeDirectory: dependencies.homeDirectory)
            } catch {
                errors.append("\(file.name): \(String(describing: error))")
            }
        }
        return try report(json: json, errors: errors, filesChecked: files.count)
    }

    private func report(json: Bool, errors: [String], filesChecked: Int) throws -> ExitCode {
        if json {
            dependencies.console.write(try CLIJSON.encode(ValidationDTO(valid: errors.isEmpty, errors: errors)))
        } else {
            for error in errors { dependencies.console.log("invalid: \(error)\n") }
            if errors.isEmpty {
                dependencies.console.write("All \(CLIText.count(filesChecked, "rule file")) are valid.\n")
            }
        }
        return errors.isEmpty ? .success : .failure
    }
}

/// One row of `macglanz-cli rules list --json` (SPEC-019 REQ-RUL-14): the rule plus where it came from.
private struct RuleDTO: Encodable {
    let id: String
    let summary: String
    let safety: String
    let source: String
    let origin: String
}

private struct ValidationDTO: Encodable {
    let valid: Bool
    let errors: [String]
}
