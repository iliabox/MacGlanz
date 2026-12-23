// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore

/// `macglanz-cli audit export [--json|--pdf] [--output <path>]` (SPEC-014 REQ-AUD-05): the audit log plus
/// app version and rules fingerprint, as JSON (default, stdout) or PDF (needs --output).
struct AuditCommand {
    struct Dependencies {
        let console: any Console
        let clock: any Clock
        let loadRules: (@Sendable () throws -> RuleSet)?
        let auditLog: (any AuditLogStore)?
        let reportRenderer: (any AuditReportRendering)?
        let writeFile: (@Sendable (Data, URL) throws -> Void)?
        let appVersion: String
    }

    let dependencies: Dependencies

    func run(_ action: AuditAction) throws -> ExitCode {
        guard case let .export(format, output) = action else { return .success }
        guard let log = dependencies.auditLog else {
            throw CommandFailure.runtime("No audit log is wired for this build.")
        }
        let events: [AuditEvent]
        do {
            events = try log.events()
        } catch {
            throw CommandFailure.runtime("Could not read the audit log: \(String(describing: error))")
        }
        let document = AuditReportDocument(
            appName: "MacGlanz", appVersion: dependencies.appVersion,
            rulesSummary: rulesSummary(), generatedAt: dependencies.clock.now(), events: events
        )
        switch format {
        case .json:
            let data = Self.json(document)
            if let output {
                try write(data, to: output)
            } else {
                dependencies.console.write(String(bytes: data, encoding: .utf8) ?? "")
            }
        case .pdf:
            guard let renderer = dependencies.reportRenderer else {
                throw CommandFailure.runtime("PDF export is not available in this build; use --json.")
            }
            guard let output else {
                throw CommandFailure.runtime("PDF export needs --output <path> (binary data).")
            }
            let pdf = try renderer.renderPDF(document)
            try write(pdf, to: output)
            dependencies.console.log("Wrote the PDF report to \(output.path(percentEncoded: false)).\n")
        }
        return .success
    }

    private func write(_ data: Data, to url: URL) throws {
        guard let writeFile = dependencies.writeFile else {
            throw CommandFailure.runtime("This build cannot write files.")
        }
        do {
            try writeFile(data, url)
        } catch {
            throw CommandFailure.runtime("Could not write \(url.path(percentEncoded: false)): \(String(describing: error))")
        }
    }

    private static func json(_ document: AuditReportDocument) -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let report = AuditReportJSON(
            app: document.appName, appVersion: document.appVersion, rules: document.rulesSummary,
            generatedAt: document.generatedAt,
            events: document.events.map { event in
                AuditReportEventJSON(
                    timestamp: event.time, event: event.type.rawValue,
                    actor: event.actor.rawValue, details: event.details
                )
            }
        )
        return (try? encoder.encode(report)) ?? Data()
    }

    private func rulesSummary() -> String {
        guard let loadRules = dependencies.loadRules, let rules = try? loadRules() else {
            return "unknown"
        }
        let ids = rules.all.map(\.id).sorted()
        return "\(ids.count) rules (\(ids.joined(separator: ", ")))"
    }
}

/// The JSON shape of `macglanz-cli audit export --json`.
private struct AuditReportJSON: Encodable {
    let app: String
    let appVersion: String
    let rules: String
    let generatedAt: Date
    let events: [AuditReportEventJSON]

    enum CodingKeys: String, CodingKey {
        case app
        case appVersion
        case rules
        case generatedAt
        case events
    }
}

/// One audit event in the JSON report.
private struct AuditReportEventJSON: Encodable {
    let timestamp: Date
    let event: String
    let actor: String
    let details: [String: String]

    enum CodingKeys: String, CodingKey {
        case timestamp = "ts"
        case event
        case actor
        case details
    }
}
