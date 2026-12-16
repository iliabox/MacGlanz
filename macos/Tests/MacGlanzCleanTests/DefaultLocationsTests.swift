// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzClean
import XCTest

/// Every local store's `defaultLocation(bundleID:)` points into Application Support under the
/// bundle id. Only the URL is computed here; no file is ever touched.
final class DefaultLocationsTests: XCTestCase {
    private func check(_ url: URL, _ fileName: String, bundleID: String = "com.example.test") {
        XCTAssertEqual(url.lastPathComponent, fileName)
        XCTAssertEqual(url.deletingLastPathComponent().lastPathComponent, bundleID)
    }

    func testAuditLogDefaultLocation() {
        check(FileAuditLog.defaultLocation(bundleID: "com.example.test"), "audit.jsonl")
    }

    func testHistoryStoreDefaultLocation() {
        check(FileHistoryStore.defaultLocation(bundleID: "com.example.test"), "history.json")
    }

    func testIgnoreListStoreDefaultLocation() {
        check(FileIgnoreListStore.defaultLocation(bundleID: "com.example.test"), "ignore.json")
    }

    func testReportStoreDefaultLocation() {
        check(FileReportStore.defaultLocation(bundleID: "com.example.test"), "reports")
    }

    func testSnapshotStoreDefaultLocation() {
        check(FileSnapshotStore.defaultLocation(bundleID: "com.example.test"), "snapshots")
    }

    func testAgentPolicyStoreDefaultLocation() {
        check(FileAgentPolicyStore.defaultLocation(bundleID: "com.example.test"), "agent-policies.json")
    }

    func testApprovalBridgeDefaultLocations() {
        let locations = FileAgentApprovalBridge.defaultLocations(bundleID: "com.example.test")
        check(locations.pending, "mcp-pending.json")
        check(locations.decisions, "mcp-decisions.json")
    }
}
