// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import CoreText
import Foundation
import MacGlanzCore

/// Renders the audit report as PDF bytes (SPEC-014 REQ-AUD-05), fully in memory with Core Graphics:
/// no view is involved, so any thread may call it. One line of text per `lineHeight`, on A4 pages.
public struct PDFKitAuditReportRenderer: AuditReportRendering {
    static let pageWidth: CGFloat = 595
    static let pageHeight: CGFloat = 842
    static let margin: CGFloat = 48
    static let lineHeight: CGFloat = 15

    public init() {}

    public func renderPDF(_ document: AuditReportDocument) throws -> Data {
        let output = NSMutableData()
        var page = CGRect(x: 0, y: 0, width: Self.pageWidth, height: Self.pageHeight)
        guard let consumer = CGDataConsumer(data: output),
              let context = CGContext(consumer: consumer, mediaBox: &page, nil)
        else { throw CocoaError(.fileWriteUnknown) }
        let lines = Self.lines(document)
        let perPage = Int((Self.pageHeight - Self.margin * 2) / Self.lineHeight)
        for start in stride(from: 0, to: lines.count, by: perPage) {
            context.beginPDFPage(nil)
            var baseline = Self.pageHeight - Self.margin - Self.lineHeight
            for index in start..<min(start + perPage, lines.count) {
                context.textPosition = CGPoint(x: Self.margin, y: baseline)
                CTLineDraw(Self.typeset(lines[index], isTitle: index == 0), context)
                baseline -= Self.lineHeight
            }
            context.endPDFPage()
        }
        context.closePDF()
        return output as Data
    }

    /// The line cut with an ellipsis where it would leave the page.
    private static func typeset(_ text: String, isTitle: Bool) -> CTLine {
        let font = CTFontCreateUIFontForLanguage(isTitle ? .emphasizedSystem : .system, isTitle ? 12 : 10, nil)
        let attributes = [kCTFontAttributeName: font as Any] as CFDictionary
        let line = CTLineCreateWithAttributedString(CFAttributedStringCreate(nil, text as CFString, attributes))
        let dots = CTLineCreateWithAttributedString(CFAttributedStringCreate(nil, "…" as CFString, attributes))
        return CTLineCreateTruncatedLine(line, Double(pageWidth - margin * 2), .end, dots) ?? line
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
