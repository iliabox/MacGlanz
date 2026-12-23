// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore
import TestingUtilities
import XCTest
@testable import MacGlanzUI

/// SPEC-009 REQ-PRV-01/02 through the UI model (owner decision 1A): per browser, cache, history
/// and cookies; only cache checked at first; a running browser must be quit first (the normal
/// way); the checked files go to the Trash in one confirmed operation with Undo.
@MainActor
final class BrowserDataTests: XCTestCase {
    private static let cache = Leftover(path: URL(filePath: "/Users/test/Library/Caches/Google/Chrome"), size: 100)
    private static let profile = "/Users/test/Library/Application Support/Google/Chrome/Default"
    private static let history = Leftover(path: URL(filePath: "\(profile)/History"), size: 40)
    private static let cookies = Leftover(path: URL(filePath: "\(profile)/Cookies"), size: 30)
    private static let chrome = BrowserData(browser: .chrome, items: [
        BrowserDataItem(kind: .cache, files: [cache]), BrowserDataItem(kind: .history, files: [history]),
        BrowserDataItem(kind: .cookies, files: [cookies])
    ])

    private func fixture(running: Set<String> = []) -> JunkFixture {
        JunkFixture(
            items: [Self.cache, Self.history, Self.cookies].map { ScanItem(path: $0.path, size: $0.size, category: .browserData) },
            runningApps: SpyRunningApps(running: running), browserData: StubBrowserData([Self.chrome])
        )
    }

    func testOnlyTheCacheIsCheckedAtFirst() async throws {
        let model = try fixture().makeModel()

        await model.privacy.loadBrowserData()

        XCTAssertEqual(model.privacy.browserData, [Self.chrome])
        XCTAssertTrue(model.privacy.isBrowserDataChecked(.chrome, .cache))
        XCTAssertFalse(model.privacy.isBrowserDataChecked(.chrome, .history))
        XCTAssertFalse(model.privacy.isBrowserDataChecked(.chrome, .cookies))
        XCTAssertEqual(model.privacy.browserDataToClearSize, 100)
    }

    func testARunningBrowserMustBeQuitFirst() async throws {
        let fixture = fixture(running: ["com.google.Chrome"])
        let model = try fixture.makeModel()
        await model.privacy.loadBrowserData()

        XCTAssertTrue(model.privacy.isBrowserRunning(.chrome))
        model.privacy.requestClearBrowserData()
        XCTAssertNil(model.pendingConfirmation, "nothing is cleared while it runs")
        await model.privacy.clearBrowserData()
        XCTAssertEqual(fixture.trash.calls.moved, [])

        model.privacy.quitBrowser(.chrome)
        XCTAssertEqual(fixture.runningApps.quitRequests, ["com.google.Chrome"])
    }

    func testCheckedFilesGoToTheTrashAfterConfirming() async throws {
        let fixture = fixture()
        let model = try fixture.makeModel()
        await model.privacy.loadBrowserData()
        model.privacy.toggleBrowserData(.chrome, .cookies)

        model.privacy.requestClearBrowserData()
        XCTAssertEqual(model.pendingConfirmation?.kind, .clearBrowserData)
        XCTAssertEqual(fixture.trash.calls.moved, [], "asking moves nothing")
        await model.privacy.clearBrowserData()

        XCTAssertEqual(Set(fixture.trash.calls.moved), [Self.cache.path, Self.cookies.path])
        let left = model.privacy.browserData?.first?.items.filter { !$0.files.isEmpty }.map(\.kind)
        XCTAssertEqual(left, [.history])
    }
}
