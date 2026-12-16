// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import AppKit
import Foundation
import MacGlanzCore

/// Renders the audit report as PDF bytes (SPEC-014 REQ-AUD-05), fully in memory via an NSView's
/// `dataWithPDFInsideRect` — no file is touched. AppKit paginates the tall view across A4 pages.
public struct PDFKitAuditReportRenderer: AuditReportRendering {
    static let pageWidth: CGFloat = 595
    static let pageHeight: CGFloat = 842
    static let margin: CGFloat = 48
    static let lineHeight: CGFloat = 15

    public init() {}

    public func renderPDF(_ document: AuditReportDocument) throws -> Data {
        // NSView work is main-actor-isolated; callers (the app, the CLI) already run on the main thread.
        let bytes: [UInt8] = MainActor.assumeIsolated {
            let view = AuditReportView(lines: Self.lines(document))
            return [UInt8](view.dataWithPDF(inside: view.bounds))
        }
        let data = Data(bytes)
        guard data.starts(with: Data("%PDF-".utf8)) else { throw CocoaError(.fileWriteUnknown) }
        return data
    }

    /// The report's text lines: header, metadata, then one line per event, newest first.
    static func lines(_ document: AuditReportDocument) -> [String] {
        var lines = [
            "\(document.appName) — Audit Report",
            "",
            "App: \(document.appName) \(document.appVersion)",
            "Rules: \(document.rulesSummary)",
            "Generated: \(document.generatedAt.formatted(.iso8601))",
            "Events: \(document.events.count)",
            ""
        ]
        for event in document.events.sorted(by: { $0.time > $1.time }) {
            let details = event.details.sorted { $0.key < $1.key }
                .map { "\($0.key): \($0.value)" }.joined(separator: ", ")
            var line = "\(event.time.formatted(.iso8601))  \(event.type.rawValue)  (\(event.actor.rawValue))"
            if !details.isEmpty { line += "  —  \(details)" }
            lines.append(line)
        }
        return lines
    }
}

/// The report as a view: one line of text per `lineHeight`, drawn wherever the page's dirty rect
/// falls, so AppKit's PDF generation tiles it across as many A4 pages as needed.
private final class AuditReportView: NSView {
    private let lines: [String]

    init(lines: [String]) {
        self.lines = lines
        let height = PDFKitAuditReportRenderer.margin * 2 + CGFloat(lines.count) * PDFKitAuditReportRenderer.lineHeight
        super.init(frame: NSRect(x: 0, y: 0, width: PDFKitAuditReportRenderer.pageWidth, height: height))
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override func draw(_ dirtyRect: NSRect) {
        var lineY = bounds.height - PDFKitAuditReportRenderer.margin - PDFKitAuditReportRenderer.lineHeight
        for (index, line) in lines.enumerated() {
            let lineRect = NSRect(
                x: PDFKitAuditReportRenderer.margin, y: lineY,
                width: bounds.width - PDFKitAuditReportRenderer.margin * 2, height: PDFKitAuditReportRenderer.lineHeight
            )
            if lineRect.intersects(dirtyRect) {
                let font = index == 0 ? NSFont.boldSystemFont(ofSize: 12) : NSFont.systemFont(ofSize: 10)
                let attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: NSColor.black]
                (line as NSString).draw(in: lineRect, withAttributes: attributes)
            }
            lineY -= PDFKitAuditReportRenderer.lineHeight
        }
    }
}
