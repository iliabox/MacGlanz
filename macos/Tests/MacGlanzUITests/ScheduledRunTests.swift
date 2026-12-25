// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore
import TestingUtilities
import XCTest
@testable import MacGlanzUI

/// SPEC-013 through the UI model with owner decisions 1A–5A: a due run scans as "schedule";
/// it waits on battery or Low Power Mode; auto-clean is opt-in and takes only safe items, within
/// the dry-run switch; one silent notification only when something was found. Fakes only.
@MainActor
final class ScheduledRunTests: XCTestCase {
    private static let now = Date(timeIntervalSince1970: 2_000_000_000)
    private static let twoDaysAgo = now - 2 * 86_400
    private static let unruled = ScanItem(path: URL(filePath: "/Users/test/Library/Caches/other/x"), size: 7, category: .systemJunk)

    private func fixture(
        _ schedule: ScheduleSettings, onBattery: Bool = false, dryRun: Bool = false, items: [ScanItem] = JunkFixture.defaultItems
    ) -> JunkFixture {
        let preferences = InMemoryPreferencesStore(dryRun: dryRun)
        preferences.setSchedule(schedule)
        return JunkFixture(items: items, now: Self.now, preferences: preferences, power: StubPowerState(onBattery: onBattery))
    }

    func testOffDoesNothing() async throws {
        let fixture = fixture(ScheduleSettings())
        let model = try fixture.makeModel()

        await model.scheduler.runScheduledTaskIfDue()

        XCTAssertEqual(fixture.audit.recorded, [])
        XCTAssertEqual(fixture.notifier.sent, [])
    }

    func testADueRunScansNotifiesOnceAndRemembersTheTime() async throws {
        let fixture = fixture(ScheduleSettings(frequency: .daily, lastRun: Self.twoDaysAgo))
        let model = try fixture.makeModel()

        await model.scheduler.runScheduledTaskIfDue()
        await model.scheduler.runScheduledTaskIfDue()

        let scans = fixture.audit.recorded.filter { $0.type == .scanStarted }
        XCTAssertEqual(scans.map(\.actor), [.schedule], "the second call is not due any more")
        XCTAssertEqual(fixture.preferences.schedule.lastRun, Self.now)
        XCTAssertEqual(fixture.notifier.sent.count, 1)
        XCTAssertEqual(fixture.trash.calls.moved, [], "without auto-clean a run only scans")
        XCTAssertEqual(fixture.audit.recorded.last?.type, .scheduleRun)
    }

    func testAManagedScheduleRunsOncePerIntervalAndStaysLocked() async throws {
        let managed = ManagedConfig(schedule: ManagedSchedule(frequency: .daily, autoClean: false))
        let fixture = JunkFixture(now: Self.now, managed: managed)
        let model = try fixture.makeModel()

        await model.scheduler.runScheduledTaskIfDue()
        await model.scheduler.runScheduledTaskIfDue()
        model.scheduler.setScheduleFrequency(.off)
        model.scheduler.setAutoClean(true)

        XCTAssertEqual(fixture.audit.recorded.filter { $0.type == .scanStarted }.count, 1, "not again at the next look")
        XCTAssertEqual(fixture.preferences.schedule, ScheduleSettings(lastRun: Self.now), "the person's own settings stay")
        XCTAssertEqual(model.scheduler.schedule, ScheduleSettings(frequency: .daily, lastRun: Self.now))
        XCTAssertFalse(fixture.audit.recorded.contains { $0.type == .settingsChanged })
    }

    /// Changes a setting while the scan runs, as a person in Settings would.
    private struct ChangingScanner: Scanning {
        let name = "changing"
        let items: [ScanItem]
        let change: @Sendable () -> Void

        func scan(_ context: ScanContext, progress: @escaping @Sendable (Double) -> Void) async -> ScanReport {
            change()
            return ScanReport(module: name, items: items, startedAt: .distantPast, finishedAt: .distantPast)
        }
    }

    func testTurningTheScheduleOffDuringARunWins() async throws {
        let preferences = InMemoryPreferencesStore()
        preferences.setSchedule(ScheduleSettings(frequency: .daily, autoClean: true, lastRun: Self.twoDaysAgo))
        let off = ScheduleSettings(lastRun: Self.twoDaysAgo)
        let scanner = ChangingScanner(items: JunkFixture.defaultItems) { preferences.setSchedule(off) }
        let fixture = JunkFixture(scanner: scanner, now: Self.now, preferences: preferences)
        let model = try fixture.makeModel()

        await model.scheduler.runScheduledTaskIfDue()

        XCTAssertEqual(fixture.trash.calls.moved, [], "auto-clean was off by the time the scan ended")
        XCTAssertEqual(preferences.schedule, ScheduleSettings(lastRun: Self.now), "the run does not turn it on again")
    }

    func testAMissedRunCatchesUpOnceAndIsLoggedAsCatchUp() async throws {
        // Two days since the last run with a daily schedule: the run due yesterday was missed
        // while the Mac was asleep, so this one is a catch-up (§6, decision 1A).
        let fixture = fixture(ScheduleSettings(frequency: .daily, lastRun: Self.twoDaysAgo))
        let model = try fixture.makeModel()

        await model.scheduler.runScheduledTaskIfDue()
        await model.scheduler.runScheduledTaskIfDue()

        let runs = fixture.audit.recorded.filter { $0.type == .scheduleRun }
        XCTAssertEqual(runs.map { $0.details["result"] }, ["catch-up"], "logged as catch-up")
        XCTAssertEqual(runs.count, 1, "a missed run happens once at the next start")
        XCTAssertTrue(model.scheduler.lastScheduledRunWasCatchUp)
    }

    func testARunPickedUpOnTimeIsNotACatchUp() async throws {
        // Due one minute ago: the in-app timer picked it up on time, nothing was missed.
        let fixture = fixture(ScheduleSettings(frequency: .daily, lastRun: Self.now - 86_400 - 60))
        let model = try fixture.makeModel()

        await model.scheduler.runScheduledTaskIfDue()

        let runs = fixture.audit.recorded.filter { $0.type == .scheduleRun }
        XCTAssertEqual(runs.map { $0.details["result"] }, ["done"])
        XCTAssertFalse(model.scheduler.lastScheduledRunWasCatchUp)
    }

    func testOnBatteryTheRunWaits() async throws {
        let fixture = fixture(ScheduleSettings(frequency: .daily, lastRun: Self.twoDaysAgo), onBattery: true)
        let model = try fixture.makeModel()

        await model.scheduler.runScheduledTaskIfDue()
        await model.scheduler.runScheduledTaskIfDue()

        XCTAssertFalse(fixture.audit.recorded.contains { $0.type == .scanStarted })
        let postponed = fixture.audit.recorded.filter { $0.type == .scheduleRun }
        XCTAssertEqual(postponed.map { $0.details["result"] }, ["postponed"], "logged once")
        XCTAssertEqual(fixture.preferences.schedule.lastRun, Self.twoDaysAgo)
    }

    func testAutoCleanTakesOnlySafeItems() async throws {
        let items = JunkFixture.defaultItems + [Self.unruled]
        let fixture = fixture(ScheduleSettings(frequency: .daily, autoClean: true, lastRun: Self.twoDaysAgo), items: items)
        let model = try fixture.makeModel()

        await model.scheduler.runScheduledTaskIfDue()

        XCTAssertEqual(Set(fixture.trash.calls.moved), Set(JunkFixture.defaultItems.map(\.path)))
        XCTAssertTrue(fixture.audit.recorded.filter { $0.type == .itemMovedToTrash }.allSatisfy { $0.actor == .schedule })
        XCTAssertEqual(fixture.notifier.sent.count, 1)
    }

    func testAutoCleanObeysTheDryRunSwitch() async throws {
        let fixture = fixture(ScheduleSettings(frequency: .daily, autoClean: true, lastRun: Self.twoDaysAgo), dryRun: true)
        let model = try fixture.makeModel()

        await model.scheduler.runScheduledTaskIfDue()

        XCTAssertEqual(fixture.trash.calls.moved, [])
    }

    private func autoCleanFixture(_ preferences: InMemoryPreferencesStore, activity: StubActivity) -> JunkFixture {
        preferences.setSchedule(ScheduleSettings(frequency: .daily, autoClean: true, lastRun: Self.twoDaysAgo))
        return JunkFixture(now: Self.now, preferences: preferences, activity: activity)
    }

    /// The default items are Xcode build products (kept while xcodebuild runs), archives and a Safari cache,
    /// so the first check asks twice.
    func testAProgramStartedAfterTheFirstCheckKeepsItsItems() async throws {
        let paths = JunkFixture.defaultItems.map(\.path)
        let cases = [("com.apple.Safari", [paths[0], paths[1]]), ("xcodebuild", [paths[1], paths[2]])]
        for (program, moved) in cases {
            let activity = StubActivity()
            activity.change(after: 2) { $0.run(program) }
            let fixture = autoCleanFixture(InMemoryPreferencesStore(), activity: activity)
            let model = try fixture.makeModel()

            await model.scheduler.runScheduledTaskIfDue()

            XCTAssertEqual(Set(fixture.trash.calls.moved), Set(moved), program)
            let run = fixture.audit.recorded.last { $0.type == .scheduleRun }
            let movedBytes = JunkFixture.defaultItems.filter { moved.contains($0.path) }.reduce(0) { $0 + $1.size }
            XCTAssertEqual(run?.details["cleanedBytes"], "\(movedBytes)", program)
            XCTAssertNil(run?.details["overCapBytes"], program)
        }
    }

    func testTurningAutoCleanOffDuringTheSecondCheckMovesNothing() async throws {
        let preferences = InMemoryPreferencesStore()
        let activity = StubActivity()
        let off = ScheduleSettings(lastRun: Self.twoDaysAgo)
        activity.change(after: 2) { _ in preferences.setSchedule(off) }
        let fixture = autoCleanFixture(preferences, activity: activity)
        let model = try fixture.makeModel()

        await model.scheduler.runScheduledTaskIfDue()

        XCTAssertEqual(fixture.trash.calls.moved, [])
    }

    func testNothingFoundMeansNoNotification() async throws {
        let fixture = fixture(ScheduleSettings(frequency: .weekly, lastRun: nil), items: [])
        let model = try fixture.makeModel()

        await model.scheduler.runScheduledTaskIfDue()

        XCTAssertEqual(fixture.notifier.sent, [])
        XCTAssertEqual(fixture.preferences.schedule.lastRun, Self.now)
    }

    func testChangingTheScheduleIsStoredAndLogged() async throws {
        let fixture = fixture(ScheduleSettings())
        let model = try fixture.makeModel()

        model.scheduler.setScheduleFrequency(.weekly)
        model.scheduler.setAutoClean(true)

        XCTAssertEqual(fixture.preferences.schedule, ScheduleSettings(frequency: .weekly, autoClean: true))
        XCTAssertEqual(model.scheduler.schedule, fixture.preferences.schedule)
        XCTAssertEqual(fixture.audit.recorded.map { $0.details["setting"] }, ["schedule", "autoClean"])
    }

    func testAlert5_ManagedCapLimitsTheAutoClean() async throws {
        for cap: Int64 in [0, 3_000] {
            let preferences = InMemoryPreferencesStore()
            preferences.setSchedule(ScheduleSettings(frequency: .daily, autoClean: true, lastRun: Self.twoDaysAgo))
            let sizes = Dictionary(uniqueKeysWithValues: JunkFixture.defaultItems.map { ($0.path.path, $0.size) })
            let fixture = JunkFixture(
                diskIndex: StubDiskIndex(sizes: sizes),
                now: Self.now, preferences: preferences, managed: ManagedConfig(autoCleanCapBytes: cap),
                power: StubPowerState(onBattery: false)
            )
            let model = try fixture.makeModel()

            await model.scheduler.runScheduledTaskIfDue()

            let movedBytes = JunkFixture.defaultItems.filter { fixture.trash.calls.moved.contains($0.path) }.reduce(0) { $0 + $1.size }
            XCTAssertLessThanOrEqual(movedBytes, cap, "cap \(cap)")
            if cap == 0 { XCTAssertEqual(fixture.trash.calls.moved, []) }
        }
    }

    func testThePersonIsToldWhatTheCapLeftBehind() async throws {
        let preferences = InMemoryPreferencesStore()
        preferences.setSchedule(ScheduleSettings(frequency: .daily, autoClean: true, lastRun: Self.twoDaysAgo))
        let sizes = Dictionary(uniqueKeysWithValues: JunkFixture.defaultItems.map { ($0.path.path, $0.size) })
        let fixture = JunkFixture(
            diskIndex: StubDiskIndex(sizes: sizes), now: Self.now, preferences: preferences,
            managed: ManagedConfig(autoCleanCapBytes: 1_500)
        )
        let model = try fixture.makeModel()

        await model.scheduler.runScheduledTaskIfDue()

        let notice = try XCTUnwrap(fixture.notifier.sent.first)
        XCTAssertTrue(notice.hasSuffix("per run: 1"), notice)
        XCTAssertEqual(fixture.audit.recorded.last?.details["overCapBytes"], "3000")
    }

    func testOnlyWhatReachedTheTrashCountsAsCleaned() async throws {
        let preferences = InMemoryPreferencesStore()
        preferences.setSchedule(ScheduleSettings(frequency: .daily, autoClean: true, lastRun: Self.twoDaysAgo))
        let stuck = JunkFixture.defaultItems[0]
        let fixture = JunkFixture(trash: SpyTrashService(failing: [stuck.path]), now: Self.now, preferences: preferences)
        let model = try fixture.makeModel()

        await model.scheduler.runScheduledTaskIfDue()

        XCTAssertEqual(fixture.audit.recorded.last?.details["cleanedBytes"], "1500")
    }

    func testStoppingAScheduledScanCleansNothingAndWaitsForTheNextInterval() async throws {
        let preferences = InMemoryPreferencesStore()
        preferences.setSchedule(ScheduleSettings(frequency: .daily, autoClean: true, lastRun: Self.twoDaysAgo))
        let blocking = BlockingScanner()
        let fixture = JunkFixture(scanner: blocking, now: Self.now, preferences: preferences)
        let model = try fixture.makeModel()
        // Junk left on screen by an earlier scan must not be taken after a stop.
        model.cleanup.load(ScanReport(module: "junk", items: JunkFixture.defaultItems, startedAt: Self.now, finishedAt: Self.now))
        let run = Task { await model.scheduler.runScheduledTaskIfDue() }
        let started = await blocking.waitUntilStarted()
        XCTAssertTrue(started)

        model.smartScan.stopScan()
        let finished = expectation(description: "the run ends")
        Task {
            await run.value
            finished.fulfill()
        }
        await fulfillment(of: [finished], timeout: 5)
        run.cancel()

        XCTAssertTrue(blocking.sawCancellation)
        XCTAssertEqual(fixture.trash.calls.moved, [])
        XCTAssertEqual(preferences.schedule.lastRun, Self.now, "the next try is a whole interval away")
        XCTAssertEqual(fixture.audit.recorded.last?.details["result"], "stopped")
        XCTAssertEqual(fixture.notifier.sent, [])
    }

    /// Calls `onMeasure` while the auto-clean measures, the last thing before it moves.
    private struct ChangingDiskIndex: DiskIndexing {
        let onMeasure: @Sendable () -> Void
        func size(of path: URL) -> Int64 {
            // The scan measures folders of its own; only the items to be cleaned matter here.
            if path.lastPathComponent == "App-abc" { onMeasure() }
            return 1
        }
    }

    func testTurningAutoCleanOffWhileItMeasuresWins() async throws {
        let preferences = InMemoryPreferencesStore()
        preferences.setSchedule(ScheduleSettings(frequency: .daily, autoClean: true, lastRun: Self.twoDaysAgo))
        let off = ScheduleSettings(frequency: .daily, lastRun: Self.twoDaysAgo)
        let index = ChangingDiskIndex { preferences.setSchedule(off) }
        let fixture = JunkFixture(diskIndex: index, now: Self.now, preferences: preferences)
        let model = try fixture.makeModel()

        await model.scheduler.runScheduledTaskIfDue()

        XCTAssertEqual(fixture.trash.calls.moved, [])
    }

    func testNothingIsMovedWhileAScanRuns() async throws {
        let fixture = JunkFixture(now: Self.now)
        let model = try fixture.makeModel()
        model.session.isScanning = true

        await model.session.move(JunkFixture.defaultItems)

        XCTAssertEqual(fixture.trash.calls.moved, [])
    }

    func testASecondMoveWaitsForNothingAndMovesNothing() async throws {
        let fixture = JunkFixture(now: Self.now)
        let model = try fixture.makeModel()

        async let first = model.session.move(JunkFixture.defaultItems)
        async let second = model.session.move(JunkFixture.defaultItems)
        let results = await [first, second]

        XCTAssertEqual(results.compactMap { $0 }.count, 1)
        XCTAssertEqual(fixture.trash.calls.moved.count, JunkFixture.defaultItems.count)
    }

    func testTheScheduleTimerStartsOnceAndCanBeStopped() throws {
        let model = try fixture(ScheduleSettings()).makeModel()
        XCTAssertNil(model.scheduler.scheduleTask)

        model.scheduler.startSchedule()
        let timer = try XCTUnwrap(model.scheduler.scheduleTask)
        model.scheduler.startSchedule()
        XCTAssertNotNil(model.scheduler.scheduleTask, "a second start keeps the running timer")

        timer.cancel()
    }
}
