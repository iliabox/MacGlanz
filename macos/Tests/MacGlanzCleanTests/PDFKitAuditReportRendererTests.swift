// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore
import PDFKit
@testable import MacGlanzClean
import XCTest

/// SPEC-014 REQ-AUD-05: the PDFKit adapter renders the audit report fully in memory.
final class PDFKitAuditReportRendererTests: XCTestCase {
    private let time = Date(timeIntervalSince1970: 1_800_000_000)

    private func document(_ events: [AuditEvent]) -> AuditReportDocument {
        AuditReportDocument(
            appName: "MacGlanz", appVersion: "1.0", rulesSummary: "2 rules (a, b)",
            generatedAt: time, events: events
        )
    }

    func testRenderProducesAPDF() throws {
        let renderer = PDFKitAuditReportRenderer()
        let pdf = try renderer.renderPDF(document([
            AuditEvent(time: time, type: .scanStarted, actor: .user),
            AuditEvent(time: time + 1, type: .itemMovedToTrash, actor: .schedule, details: ["path": "/Users/test/a.log"])
        ]))

        XCTAssertTrue(pdf.starts(with: Data("%PDF-".utf8)), "a PDF starts with the %PDF- magic")
        XCTAssertGreaterThan(pdf.count, 500)
    }

    func testRenderPaginatesLongLogs() throws {
        let renderer = PDFKitAuditReportRenderer()
        let events = (0..<200).map { index in
            AuditEvent(time: time + TimeInterval(index), type: .itemSkipped, actor: .user, details: ["reason": "protected"])
        }

        let pdf = try renderer.renderPDF(document(events))

        XCTAssertTrue(pdf.starts(with: Data("%PDF-".utf8)))
        XCTAssertGreaterThan(pdf.count, 2000, "200 events span several pages")
    }

    /// The CLI runs its commands off the main thread, where view drawing traps.
    func testRenderWorksOffTheMainThread() async throws {
        let report = document([AuditEvent(time: time, type: .scanStarted, actor: .user)])

        let pdf = try await Task.detached { try PDFKitAuditReportRenderer().renderPDF(report) }.value

        XCTAssertTrue(pdf.starts(with: Data("%PDF-".utf8)))
    }

    func testEveryLineIsOnSomePageAndCanBeRead() throws {
        let events = (0..<200).map { index in
            AuditEvent(time: time + TimeInterval(index), type: .itemSkipped, actor: .user, details: ["n": "\(index)"])
        }

        let pdf = try XCTUnwrap(PDFDocument(data: PDFKitAuditReportRenderer().renderPDF(document(events))))
        let text = try XCTUnwrap(pdf.string)

        XCTAssertEqual(pdf.pageCount, 5, "207 lines, 49 to an A4 page")
        XCTAssertTrue(text.contains("MacGlanz — Audit Report"))
        XCTAssertTrue(text.contains("n: 199"))
        XCTAssertTrue(text.contains("n: 0"))
    }

    func testTheLinesListTheMetadataAndTheEventsNewestFirst() {
        let lines = PDFKitAuditReportRenderer.lines(document([
            AuditEvent(time: time, type: .scanStarted, actor: .user),
            AuditEvent(time: time + 60, type: .cleanFinished, actor: .schedule, details: ["freed": "3"])
        ]))

        XCTAssertTrue(lines.contains("App: MacGlanz 1.0"))
        XCTAssertTrue(lines.contains("Rules: 2 rules (a, b)"))
        XCTAssertTrue(lines.contains("Events: 2"))
        let eventLines = lines.filter { $0.contains("clean_finished") || $0.contains("scan_started") }
        XCTAssertEqual(eventLines.count, 2)
        XCTAssertTrue(eventLines.first?.contains("clean_finished") == true, "newest first")
        XCTAssertTrue(eventLines.first?.contains("freed: 3") == true)
    }
}
