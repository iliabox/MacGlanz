// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore

/// Activity (SPEC-014 REQ-AUD-04, owner decisions 6A, 7A, 9A): the audit log newest first, with a
/// type filter and search, a check of the hash chain and a JSON export. The model also logs what
/// the Cleaner does not see: scans, settings, shredding and app quits. The log stays on the Mac.
extension AppModel {
    /// Reads the log off the main thread.
    public func loadActivity() async {
        guard let services else { return }
        let log = services.audit
        let events = await Task.detached { (try? log.events()) ?? [] }.value
        activity = events.sorted { $0.time > $1.time }
    }

    public var visibleActivity: [AuditEvent] {
        let search = activitySearch.trimmingCharacters(in: .whitespaces)
        return activity.filter { event in
            (activityFilter == nil || event.type == activityFilter)
                && (search.isEmpty || event.details.values.contains { $0.localizedCaseInsensitiveContains(search) }
                    || event.type.rawValue.localizedCaseInsensitiveContains(search))
        }
    }

    /// Checks that no line was edited (REQ-AUD-07).
    public func verifyActivityLog() {
        activityVerification = services?.audit.verify()
    }

    /// The visible events as a JSON array, for support or records (REQ-AUD-04).
    public func activityExport() -> Data {
        let entries = visibleActivity.map { event in
            ActivityExportEntry(
                timestamp: event.time.formatted(.iso8601), event: event.type.rawValue,
                actor: event.actor.rawValue, details: event.details
            )
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return (try? encoder.encode(entries)) ?? Data()
    }

    /// The audit report as PDF bytes (REQ-AUD-05): app version, rules fingerprint and the visible
    /// events. Empty when no renderer is wired (previews, tests without a fake).
    public func activityPDFExport() -> Data {
        guard let services, let renderer = services.auditRenderer else { return Data() }
        let document = AuditReportDocument(
            appName: "MacGlanz", appVersion: services.appVersion,
            rulesSummary: Self.rulesSummary(services.junkRules),
            generatedAt: services.clock.now(), events: visibleActivity
        )
        return (try? renderer.renderPDF(document)) ?? Data()
    }

    /// "N rules (id, id, …)" — the rules fingerprint printed into the report (REQ-AUD-05).
    static func rulesSummary(_ rules: RuleSet) -> String {
        let ids = rules.all.map(\.id).sorted()
        return "\(ids.count) rules (\(ids.joined(separator: ", ")))"
    }

    func logEvent(_ type: AuditEventType, actor: AuditActor = .user, _ details: [String: String] = [:]) {
        if let services {
            services.audit.append(AuditEvent(time: services.clock.now(), type: type, actor: actor, details: details))
        }
    }
}

/// One exported activity line (REQ-AUD-04): ISO 8601 time, event and actor names, details.
private struct ActivityExportEntry: Encodable {
    let timestamp: String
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
