// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore
import Observation

/// Activity (SPEC-014 REQ-AUD-04): the audit log newest first, with a
/// type filter and search, a check of the hash chain and a JSON export. The model also logs what
/// the Cleaner does not see: scans, settings, shredding and app quits. The log stays on the Mac.
/// The Activity tab (SPEC-014 REQ-AUD-04): events newest first, filter, search, last check.
@MainActor
@Observable
public final class ActivityModel {
    struct Dependencies {
        let audit: any AuditLogStore
        let renderer: (any AuditReportRendering)?
        let appVersion: String
        /// Their fingerprint is printed into the report.
        let rules: RuleSet
        let clock: any Clock
    }

    public internal(set) var activity: [AuditEvent] = [] {
        didSet { filterActivity() }
    }
    public var activityFilter: AuditEventType? {
        didSet { filterActivity() }
    }
    public var activitySearch = "" {
        didSet { filterActivity() }
    }
    /// The events the filter and the search let through. Kept, because the screen reads it several
    /// times each time it draws, and the log holds tens of thousands.
    public private(set) var visibleActivity: [AuditEvent] = []
    public internal(set) var activityVerification: AuditVerification?
    public internal(set) var isLoading = false
    public internal(set) var isVerifying = false
    public internal(set) var isExporting = false
    private let dependencies: Dependencies?

    init(_ dependencies: Dependencies?) {
        self.dependencies = dependencies
    }

    /// Reads the log off the main thread.
    public func loadActivity() async {
        guard let log = dependencies?.audit else { return }
        isLoading = true
        defer { isLoading = false }
        activity = await Task.detached { ((try? log.events()) ?? []).sorted { $0.time > $1.time } }.value
    }

    /// Checks that no line was edited (REQ-AUD-07).
    public func verifyActivityLog() async {
        guard let log = dependencies?.audit, !isVerifying else { return }
        isVerifying = true
        defer { isVerifying = false }
        activityVerification = await Task.detached { log.verify() }.value
    }

    /// Whether a PDF can be made at all: previews have no renderer.
    public var canExportPDF: Bool { dependencies?.renderer != nil }

    /// The visible events as a JSON array, for support or records (REQ-AUD-04). Encoded off the main
    /// thread, and only when asked for: a long log takes a while.
    public func activityExport() async -> Data {
        let events = visibleActivity
        isExporting = true
        defer { isExporting = false }
        return await Task.detached { Self.json(events) }.value
    }

    /// The audit report as PDF bytes (REQ-AUD-05): app version, rules fingerprint and the visible
    /// events. Empty when no renderer is wired (previews, tests without a fake).
    public func activityPDFExport() async -> Data {
        guard let dependencies, let renderer = dependencies.renderer else { return Data() }
        let document = AuditReportDocument(
            appName: "MacGlanz", appVersion: dependencies.appVersion,
            rulesSummary: Self.rulesSummary(dependencies.rules),
            generatedAt: dependencies.clock.now(), events: visibleActivity
        )
        isExporting = true
        defer { isExporting = false }
        return await Task.detached { (try? renderer.renderPDF(document)) ?? Data() }.value
    }

    private func filterActivity() {
        let search = activitySearch.trimmingCharacters(in: .whitespaces)
        visibleActivity = activity.filter { event in
            (activityFilter == nil || event.type == activityFilter)
                && (search.isEmpty || event.details.values.contains { $0.localizedCaseInsensitiveContains(search) }
                    || event.type.rawValue.localizedCaseInsensitiveContains(search))
        }
    }

    private nonisolated static func json(_ events: [AuditEvent]) -> Data {
        let entries = events.map { event in
            ActivityExportEntry(
                timestamp: event.time.formatted(.iso8601), event: event.type.rawValue,
                actor: event.actor.rawValue, details: event.details
            )
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return (try? encoder.encode(entries)) ?? Data()
    }

    /// "N rules (id, id, …)" — the rules fingerprint printed into the report (REQ-AUD-05).
    static func rulesSummary(_ rules: RuleSet) -> String {
        let ids = rules.all.map(\.id).sorted()
        return "\(ids.count) rules (\(ids.joined(separator: ", ")))"
    }
}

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
