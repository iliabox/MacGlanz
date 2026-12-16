// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore

/// One kind of one browser's data, as checked in the list.
struct BrowserDataChoice: Hashable {
    let browser: Browser
    let kind: BrowserDataKind
}

/// Browser data (SPEC-009 REQ-PRV-01/02, owner decision 1A): per browser, cache, history and
/// cookies; only the cache is checked at first. A running browser must be quit first, the normal
/// way like ⌘Q; MacGlanz never forces it. The checked files go to the Trash through the Cleaner in
/// one confirmed operation, with History and Undo, following the dry-run switch.
extension AppModel {
    /// Reads the browsers' data off the main thread; the cache of each is checked.
    public func loadBrowserData() async {
        guard let services else { return }
        let locator = services.browserData
        let data = await Task.detached { locator.browserData() }.value
        browserData = data
        checkedBrowserData = Set(data.flatMap { entry in
            entry.items.filter { $0.kind == .cache && !$0.files.isEmpty }.map { BrowserDataChoice(browser: entry.browser, kind: $0.kind) }
        })
    }

    public func isBrowserDataChecked(_ browser: Browser, _ kind: BrowserDataKind) -> Bool {
        checkedBrowserData.contains(BrowserDataChoice(browser: browser, kind: kind))
    }

    public func toggleBrowserData(_ browser: Browser, _ kind: BrowserDataKind) {
        let choice = BrowserDataChoice(browser: browser, kind: kind)
        if checkedBrowserData.contains(choice) {
            checkedBrowserData.remove(choice)
        } else {
            checkedBrowserData.insert(choice)
        }
    }

    private var checkedBrowserItems: [(browser: Browser, item: BrowserDataItem)] {
        (browserData ?? []).flatMap { entry in
            entry.items.filter { isBrowserDataChecked(entry.browser, $0.kind) && !$0.files.isEmpty }.map { (entry.browser, $0) }
        }
    }

    var browserDataToClear: [ScanItem] {
        checkedBrowserItems.flatMap(\.item.files).map { ScanItem(path: $0.path, size: $0.size, category: .browserData) }
    }

    public var browserDataToClearSize: Int64 { browserDataToClear.reduce(0) { $0 + $1.size } }

    /// Checked data of a browser that is running; it must be quit first.
    public var runningBrowsersWithCheckedData: [Browser] {
        Browser.allCases.filter { browser in
            checkedBrowserItems.contains { $0.browser == browser } && isBrowserRunning(browser)
        }
    }

    public func isBrowserRunning(_ browser: Browser) -> Bool {
        services?.runningApps.isRunning(bundleID: browser.bundleID) ?? false
    }

    /// Asks the browser to quit the normal way; it may ask to save first.
    public func quitBrowser(_ browser: Browser) {
        services?.runningApps.quit(bundleID: browser.bundleID)
        logEvent(.appQuit, ["name": browser.name, "bundleID": browser.bundleID])
    }

    public func requestClearBrowserData() {
        guard services != nil, !browserDataToClear.isEmpty, runningBrowsersWithCheckedData.isEmpty, !isCleaning, !isScanning
        else { return }
        // A check moves nothing, so it needs no question.
        if isDryRun { return startClearingBrowserData() }
        let size = browserDataToClearSize.byteString
        let signsOut = checkedBrowserItems.contains { $0.item.kind == .cookies }
        let undo = loc("It goes to the Trash (\(size)); you can put it back with Undo or from History.")
        pendingConfirmation = PendingConfirmation(
            kind: .clearBrowserData,
            title: loc("Clear the checked browser data?"),
            message: signsOut ? undo + " " + loc("Clearing cookies signs you out of websites.") : undo,
            confirmTitle: loc("Move to Trash"),
            isDestructive: signsOut
        )
    }

    public func startClearingBrowserData() {
        guard services != nil, !isScanning, !isCleaning else { return }
        Task { await clearBrowserData() }
    }

    /// The person has confirmed; a browser that runs again by now keeps its data.
    public func clearBrowserData() async {
        guard let services, runningBrowsersWithCheckedData.isEmpty, !isScanning, !isCleaning else { return }
        await moveToTrash(browserDataToClear, using: services)
    }

    /// Called when a clean finishes: moved files leave the list.
    func removeClearedBrowserData(_ paths: [URL]) {
        let moved = Set(paths.map { PathMath.path(of: $0) })
        guard !moved.isEmpty, let data = browserData else { return }
        browserData = data.map { entry in
            BrowserData(browser: entry.browser, items: entry.items.map { item in
                BrowserDataItem(
                    kind: item.kind, files: item.files.filter { !moved.contains($0.id) }, needsFullDiskAccess: item.needsFullDiskAccess
                )
            })
        }
    }
}
