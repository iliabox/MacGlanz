// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore
import TestingUtilities
import XCTest
@testable import MacGlanzUI

/// SPEC-014 with owner decisions 6A, 7A and 9A: scans, settings, shredding and app quits are
/// logged too; the Activity tab lists events newest first with a type filter, search, a log
/// check and JSON export. A spy log only.
@MainActor
final class ActivityTests: XCTestCase {
    func testScansAndSettingsAreLogged() async throws {
        let fixture = JunkFixture()
        let model = try fixture.makeModel()

        await model.smartScan.scan()
        model.settings.setDryRun(true)

        let types = fixture.audit.recorded.map(\.type)
        XCTAssertEqual(Array(types.prefix(2)), [.scanStarted, .scanFinished])
        XCTAssertEqual(fixture.audit.recorded.first { $0.type == .scanFinished }?.details["items"], "\(fixture.items.count)")
        let setting = fixture.audit.recorded.last
        XCTAssertEqual(setting?.type, .settingsChanged)
        XCTAssertEqual(setting?.details, ["setting": "dryRun", "value": "true"])
    }

    func testShreddingAndQuittingAppsAreLogged() async throws {
        let video = ScanItem(path: URL(filePath: "/Users/test/Movies/old.mov"), size: 900, category: .largeOldFiles)
        let editor = RunningProcess(pid: 10, name: "Editor", cpuPercent: 1, memory: 1, canQuit: true)
        let fixture = JunkFixture(items: [video], processes: StubProcesses([editor]))
        let model = try fixture.makeModel()
        await model.smartScan.scan()
        model.settings.setAllowsShredding(true)
        await model.performance.refreshProcesses()

        await model.shredder.shredFile(path: "/Users/test/Movies/old.mov")
        model.performance.quitProcess(pid: 10)

        let shred = fixture.audit.recorded.first { $0.type == .itemShredded }
        XCTAssertEqual(shred?.details["path"], "/Users/test/Movies/old.mov")
        let quit = fixture.audit.recorded.first { $0.type == .appQuit }
        XCTAssertEqual(quit?.details["name"], "Editor")
    }

    func testActivityIsNewestFirstWithFilterAndSearch() async throws {
        let fixture = JunkFixture()
        let base = Date(timeIntervalSince1970: 2_000_000_000)
        fixture.audit.append(AuditEvent(time: base, type: .scanStarted, actor: .user))
        fixture.audit.append(AuditEvent(time: base + 1, type: .itemMovedToTrash, actor: .schedule, details: ["path": "/Users/test/a.log"]))
        fixture.audit.append(AuditEvent(time: base + 2, type: .itemMovedToTrash, actor: .user, details: ["path": "/Users/test/b.zip"]))
        let model = try fixture.makeModel()

        await model.activityLog.loadActivity()
        XCTAssertEqual(model.activityLog.activity.map(\.time), [base + 2, base + 1, base])

        model.activityLog.activityFilter = .itemMovedToTrash
        XCTAssertEqual(model.activityLog.visibleActivity.count, 2)
        model.activityLog.activitySearch = "a.log"
        XCTAssertEqual(model.activityLog.visibleActivity.map(\.time), [base + 1])
    }

    func testTheLogCanBeCheckedAndExported() async throws {
        let fixture = JunkFixture()
        fixture.audit.append(AuditEvent(time: Date(timeIntervalSince1970: 0), type: .undo, actor: .user, details: ["restored": "2"]))
        let model = try fixture.makeModel()
        await model.activityLog.loadActivity()

        model.activityLog.verifyActivityLog()
        XCTAssertEqual(model.activityLog.activityVerification, .valid(lines: 1))

        let exported = try JSONDecoder().decode([JSONValue].self, from: model.activityLog.activityExport())
        XCTAssertEqual(exported.first?["event"]?.stringValue, "undo")
        XCTAssertEqual(exported.first?["details"]?.objectValue?["restored"]?.stringValue, "2")
    }

    func testTheReportCanBeExportedAsPDF() async throws {
        let fixture = JunkFixture()
        fixture.audit.append(AuditEvent(time: Date(timeIntervalSince1970: 0), type: .undo, actor: .user, details: ["restored": "2"]))
        let model = try fixture.makeModel()
        await model.activityLog.loadActivity()

        let pdf = model.activityLog.activityPDFExport()

        XCTAssertEqual(pdf, fixture.auditRenderer.pdfBytes, "the model renders through the injected port")
        guard let document = fixture.auditRenderer.rendered.first else {
            XCTFail("the renderer was not called")
            return
        }
        XCTAssertEqual(document.appVersion, "9.9-test")
        XCTAssertEqual(document.events.count, 1)
        XCTAssertTrue(document.rulesSummary.contains("xcode.derived-data"))
    }
}
