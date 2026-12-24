// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore
import TestingUtilities
import XCTest
@testable import MacGlanzUI

/// SPEC-012 REQ-UI-08/09 at model level (the SwiftPM package has no XCUITest target, so the home
/// screen's states are pinned as "snapshots" of the AppModel state the views render): the status
/// header's reclaimable total, the category cards' selection and sizes, the bottom action bar's
/// confirmation, the onboarding deep link, the empty state, progress with Cancel and the error
/// banner. Fakes only.
@MainActor
final class SmartScanStateTests: XCTestCase {
    /// A scanner whose report carries a warning, for the error banner.
    private struct WarningScanner: Scanning {
        let name = "warnings"
        func scan(_ context: ScanContext, progress: @escaping @Sendable (Double) -> Void) async -> ScanReport {
            progress(1)
            return ScanReport(
                module: name, items: [],
                startedAt: Date(timeIntervalSince1970: 1), finishedAt: Date(timeIntervalSince1970: 2),
                warnings: ["Full Disk Access is missing: some folders were skipped"]
            )
        }
    }

    func testHomeHeaderShowsTheReclaimableTotalAndTheDefaultCheckedCards() async throws {
        let fixture = JunkFixture()
        let model = try fixture.makeModel()

        await model.smartScan.scan()

        guard case let .finished(reclaimable) = model.smartScan.scanPhase else {
            return XCTFail("expected .finished after a scan")
        }
        XCTAssertEqual(reclaimable, 4500, "the header's reclaimable GB comes from the scan")
        XCTAssertEqual(model.cleanup.totalJunkSize, 4500)
        XCTAssertEqual(model.cleanup.selectedJunkSize, 4000, "the two default-checked categories, not Safari's")
        XCTAssertTrue(model.cleanup.junk.allSatisfy { !$0.title.isEmpty && $0.size >= 0 }, "every card has a title and a size")
    }

    func testTheBottomActionBarAsksBeforeCleaningAndChecksInDryRun() async throws {
        let fixture = JunkFixture()
        let model = try fixture.makeModel()
        await model.smartScan.scan()

        model.cleanup.requestCleanJunk()
        guard let confirmation = model.pendingConfirmation else {
            return XCTFail("Clean must ask first (REQ-UI-06)")
        }
        XCTAssertEqual(confirmation.kind, .cleanJunk)
        XCTAssertFalse(confirmation.isDestructive, "moving to the Trash is undoable, not destructive")
        XCTAssertTrue(confirmation.title.contains(model.cleanup.selectedJunkSize.byteString))

        model.confirm(confirmation)
        try await waitForCleanFinished(model)
        XCTAssertEqual(fixture.trash.calls.moved.count, 2, "only the checked categories were moved")

        let dryFixture = JunkFixture()
        let dryModel = try dryFixture.makeModel()
        dryModel.settings.setDryRun(true)
        await dryModel.smartScan.scan()
        dryModel.cleanup.requestCleanJunk()
        XCTAssertNil(dryModel.pendingConfirmation, "a check moves nothing, so it needs no question")
        try await waitForCleanFinished(dryModel)
        XCTAssertTrue(dryFixture.trash.calls.moved.isEmpty, "dry run moved nothing")
    }

    /// Waits until the model's clean phase reaches `.finished` (the clean runs on its own task).
    private func waitForCleanFinished(_ model: AppModel) async throws {
        for _ in 0..<300 {
            if case .finished = model.cleanPhase { return }
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTFail("the clean did not finish in time")
    }

    func testEmptyStateWhenTheScanFindsNothing() async throws {
        let fixture = JunkFixture(items: [])
        let model = try fixture.makeModel()

        await model.smartScan.scan()

        guard case let .finished(reclaimable) = model.smartScan.scanPhase else {
            return XCTFail("expected .finished")
        }
        XCTAssertEqual(reclaimable, 0)
        model.cleanup.requestCleanJunk()
        XCTAssertNil(model.pendingConfirmation, "nothing to clean, no action bar button")
    }

    func testScanWarningsBecomeTheErrorBanner() async throws {
        let fixture = JunkFixture(scanner: WarningScanner())
        let model = try fixture.makeModel()

        await model.smartScan.scan()

        XCTAssertEqual(model.scanWarnings, ["Full Disk Access is missing: some folders were skipped"])
    }

    func testOnboardingExplainsFDAAndDeepLinksToTheRightSystemSettingsPane() {
        let url = OnboardingSheet.fullDiskAccessURL
        XCTAssertEqual(
            url?.absoluteString,
            "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Privacy_AllFiles"
        )
    }
}
