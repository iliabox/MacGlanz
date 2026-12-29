// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore
import Observation

/// One kind of one browser's data, as checked in the list.
struct BrowserDataChoice: Hashable {
    let browser: Browser
    let kind: BrowserDataKind
}

/// The Privacy screen (SPEC-009): browser data, the recent-items lists and the permissions audit.
@MainActor
@Observable
public final class PrivacyModel: ItemListingFeature {
    struct Dependencies {
        let browserData: any BrowserDataLocating
        let runningApps: any RunningAppControlling
        /// Nil in previews and tests without it.
        let recentItems: (any RecentItemsClearing)?
        let permissions: any PermissionAuditing
    }

    /// Browser data (SPEC-009): nil until read; the checked browser and kind pairs.
    public internal(set) var browserData: [BrowserData]?
    var checkedBrowserData: Set<BrowserDataChoice> = []
    /// The last permissions audit; nil until read.
    public internal(set) var permissionAudit: PermissionAudit?
    public internal(set) var recentItemsError: String?
    private let session: CleanSession
    private let events: EventLog
    private let dependencies: Dependencies?

    init(session: CleanSession, events: EventLog, _ dependencies: Dependencies?) {
        self.session = session
        self.events = events
        self.dependencies = dependencies
    }

    /// Reads the browsers' data off the main thread; the cache of each is checked.
    public func loadBrowserData() async {
        guard let locator = dependencies?.browserData else { return }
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
        checkedBrowserItems.flatMap(\.item.files).map {
            ScanItem(path: $0.path, size: $0.freeableSize, category: .browserData, diskSize: $0.size)
        }
    }

    public var browserDataToClearSize: Int64 { browserDataToClear.reduce(0) { $0 + $1.size } }

    /// Checked data of a browser that is running; it must be quit first.
    public var runningBrowsersWithCheckedData: [Browser] {
        Browser.allCases.filter { browser in
            checkedBrowserItems.contains { $0.browser == browser } && isBrowserRunning(browser)
        }
    }

    public func isBrowserRunning(_ browser: Browser) -> Bool {
        dependencies?.runningApps.isRunning(bundleID: browser.bundleID) ?? false
    }

    /// Asks the browser to quit the normal way; it may ask to save first.
    public func quitBrowser(_ browser: Browser) {
        dependencies?.runningApps.quit(bundleID: browser.bundleID)
        events.record(.appQuit, ["name": browser.name, "bundleID": browser.bundleID])
    }

    public func requestClearBrowserData() {
        guard session.canStart, !browserDataToClear.isEmpty, runningBrowsersWithCheckedData.isEmpty else { return }
        let size = browserDataToClearSize.byteString
        let signsOut = checkedBrowserItems.contains { $0.item.kind == .cookies }
        let undo = loc("It goes to the Trash (\(size)); you can put it back with Undo or from History.")
        session.ask({
            PendingConfirmation(
                kind: .clearBrowserData,
                title: loc("Clear the checked browser data?"),
                message: signsOut ? undo + " " + loc("Clearing cookies signs you out of websites.") : undo,
                confirmTitle: loc("Move to Trash"),
                isDestructive: signsOut
            )
        }, unlessDryRun: startClearingBrowserData)
    }

    public func startClearingBrowserData() {
        guard session.canStart else { return }
        Task { await clearBrowserData() }
    }

    /// The person has confirmed; a browser that runs again by now keeps its data.
    public func clearBrowserData() async {
        guard runningBrowsersWithCheckedData.isEmpty, session.canStart else { return }
        await session.move(browserDataToClear)
    }

    func itemsRestored() async {
        if browserData != nil { await loadBrowserData() }
    }

    /// Called when a clean finishes: moved files leave the list.
    func itemsRemoved(_ paths: [URL]) {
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

    public var canClearRecentItems: Bool { dependencies?.recentItems != nil }

    public func requestClearRecentItems() {
        guard dependencies?.recentItems != nil else { return }
        session.pendingConfirmation = PendingConfirmation(
            kind: .clearRecentItems,
            title: loc("Clear recent items?"),
            message: loc("Clears the recent apps and documents in the Apple menu. This cannot be undone."),
            confirmTitle: loc("Clear Recent Items"),
            isDestructive: true
        )
    }

    /// The person confirmed (the warning is in the dialog); runs the port and logs the result.
    public func clearRecentItems() {
        guard let clearer = dependencies?.recentItems else { return }
        do {
            let domains = try clearer.clearRecentItems()
            recentItemsError = nil
            events.record(.recentItemsCleared, ["result": "done", "domains": domains.joined(separator: ",")])
        } catch {
            recentItemsError = String(describing: error)
            events.record(.recentItemsCleared, ["result": "failed", "error": String(describing: error)])
        }
    }

    /// Reads the privacy databases off the main thread.
    public func loadPermissions() async {
        guard let auditor = dependencies?.permissions else { return }
        permissionAudit = await Task.detached { auditor.audit() }.value
    }
}
