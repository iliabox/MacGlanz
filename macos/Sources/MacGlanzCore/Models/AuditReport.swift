// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation

/// The exportable report (SPEC-014 REQ-AUD-05): app version, the rules that were loaded and every
/// audit event, in one document — as JSON (the Activity view) or as PDF (support, compliance).
public struct AuditReportDocument: Sendable, Equatable {
    public let appName: String
    public let appVersion: String
    /// Human-readable rules fingerprint, e.g. "17 rules (ids sorted, first: …)".
    public let rulesSummary: String
    public let generatedAt: Date
    public let events: [AuditEvent]

    public init(appName: String, appVersion: String, rulesSummary: String, generatedAt: Date, events: [AuditEvent]) {
        self.appName = appName
        self.appVersion = appVersion
        self.rulesSummary = rulesSummary
        self.generatedAt = generatedAt
        self.events = events
    }
}

/// Renders the audit report as a PDF file's bytes (REQ-AUD-05). The production adapter uses
/// PDFKit (a system framework); tests inject a fake, so no PDF is ever built in tests.
public protocol AuditReportRendering: Sendable {
    func renderPDF(_ document: AuditReportDocument) throws -> Data
}
