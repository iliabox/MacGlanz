// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore
import Observation

extension ScheduleFrequency {
    public var title: String {
        switch self {
        case .off: loc("Off")
        case .daily: loc("Daily")
        case .weekly: loc("Weekly")
        }
    }
}

/// The scheduled scan and auto-clean (SPEC-013).
@MainActor
@Observable
public final class ScheduleModel {
    struct Dependencies {
        let preferences: any SchedulePreference
        let managedSettings: any ManagedSettingsReporting
        let power: any PowerStateReading
        let notifier: any RunNotifying
        let clock: any Clock
        let diskIndex: any DiskIndexing
        let restrictions: CleanRestrictions
        let rules: RuleSet
        let activity: any ActivityChecking
    }

    /// The schedule as stored.
    public internal(set) var schedule = ScheduleSettings()
    /// A postponed run is logged once.
    var loggedPostponedRun = false
    /// True when the last scheduled run caught up a run missed while the Mac was asleep (§6).
    public internal(set) var lastScheduledRunWasCatchUp = false
    @ObservationIgnored var scheduleTask: Task<Void, Never>?
    /// Runs a scan for the schedule and returns the junk it found; nil when the scan did not finish.
    @ObservationIgnored var scan: @MainActor () async -> [ScanItem]? = { nil }
    private let session: CleanSession
    private let events: EventLog
    private let dependencies: Dependencies?

    init(session: CleanSession, events: EventLog, _ dependencies: Dependencies?) {
        self.session = session
        self.events = events
        self.dependencies = dependencies
        schedule = dependencies?.preferences.schedule ?? ScheduleSettings()
    }

    private var isScheduleManaged: Bool { dependencies?.managedSettings.isManaged(.schedule) ?? false }

    /// How often the timer looks whether a run is due.
    static let scheduleCheckInterval: Duration = .seconds(15 * 60)
    static let scheduleCheckIntervalSeconds: TimeInterval = 15 * 60

    /// Starts the timer once; the first look happens at once, so a missed run catches up at launch.
    public func startSchedule() {
        guard scheduleTask == nil else { return }
        scheduleTask = Task { [weak self] in
            while !Task.isCancelled {
                await self?.runScheduledTaskIfDue()
                try? await Task.sleep(for: Self.scheduleCheckInterval)
            }
        }
    }

    public func runScheduledTaskIfDue() async {
        guard let dependencies, session.canStart else { return }
        let settings = dependencies.preferences.schedule
        let now = dependencies.clock.now()
        guard settings.frequency.isDue(lastRun: settings.lastRun, now: now) else { return }
        guard !dependencies.power.shouldSaveEnergy else {
            if !loggedPostponedRun {
                loggedPostponedRun = true
                events.record(.scheduleRun, actor: .schedule, ["result": "postponed", "reason": "power"])
            }
            return
        }
        loggedPostponedRun = false
        // A run due this long after the last one was missed while MacGlanz was not running
        // (Mac asleep, app closed): it runs once now and is logged as "catch-up" (§6, decision 1A).
        let interval = settings.frequency.interval ?? 0
        let catchUp = settings.lastRun.map { now.timeIntervalSince($0) >= interval + Self.scheduleCheckIntervalSeconds } ?? false
        guard let junkItems = await scan() else {
            // Stopped by the person: nothing is cleaned, and the next try is a whole interval away.
            updateSchedule { $0.lastRun = now }
            events.record(.scheduleRun, actor: .schedule, ["result": "stopped"])
            return
        }
        let found = junkItems.reduce(0) { $0 + $1.size }
        var cleaned: Int64 = 0
        var overCap: [ScanItem] = []
        var cap: Int64 = 0
        // Read again: the person may have turned auto-clean off while the scan ran.
        if dependencies.preferences.schedule.autoClean {
            cap = dependencies.restrictions.cap(AutoCleanPolicy.defaultCapBytes)
            let policy = AutoCleanPolicy(capBytes: cap)
            let (items, rules, index) = (junkItems, dependencies.rules, dependencies.diskIndex)
            let conditions = AutoCleanConditions(activity: dependencies.activity, index: index, now: now)
            // SPEC-022 REQ-SEC-06: sizes are measured again right now, off the main thread.
            let selection = await Task.detached {
                policy.select(items, rules: rules, conditions: conditions, measure: { index.measure(of: $0.path) })
            }.value
            // Measuring took time: the person may have turned auto-clean off or started something.
            if session.canStart, dependencies.preferences.schedule.autoClean {
                overCap = selection.overCap
                let operation = await session.move(selection.toClean, actor: .schedule)
                // What really reached the Trash: a move can fail or be refused item by item.
                if !session.isDryRun { cleaned = operation?.freedBytes ?? 0 }
            }
        }
        updateSchedule { $0.lastRun = now }
        lastScheduledRunWasCatchUp = catchUp
        var details = ["result": catchUp ? "catch-up" : "done", "foundBytes": "\(found)", "cleanedBytes": "\(cleaned)"]
        if !overCap.isEmpty { details["overCapBytes"] = "\(overCap.reduce(0) { $0 + $1.size })" }
        events.record(.scheduleRun, actor: .schedule, details)
        notifyAboutRun(found: found, cleaned: cleaned, overCap: overCap.count, cap: cap)
    }

    private func notifyAboutRun(found: Int64, cleaned: Int64, overCap: Int, cap: Int64) {
        guard found > 0, let dependencies else { return }
        var body = cleaned > 0
            ? loc("Moved \(cleaned.formatted(.byteCount(style: .file))) to the Trash. You can undo it in History.")
            : loc("Found \(found.formatted(.byteCount(style: .file))) that can be cleaned.")
        if overCap > 0 {
            body += " " + loc("Left in place by the limit of \(cap.formatted(.byteCount(style: .file))) per run: \(overCap)")
        }
        dependencies.notifier.notify(title: loc("Scheduled scan finished"), body: body)
    }

    public func setScheduleFrequency(_ frequency: ScheduleFrequency) {
        guard !isScheduleManaged else { return }
        updateSchedule { $0.frequency = frequency }
        events.record(.settingsChanged, ["setting": "schedule", "value": frequency.rawValue])
    }

    public func setAutoClean(_ autoClean: Bool) {
        guard !isScheduleManaged else { return }
        updateSchedule { $0.autoClean = autoClean }
        events.record(.settingsChanged, ["setting": "autoClean", "value": "\(autoClean)"])
    }

    private func updateSchedule(_ change: (inout ScheduleSettings) -> Void) {
        var settings = dependencies?.preferences.schedule ?? schedule
        change(&settings)
        dependencies?.preferences.setSchedule(settings)
        schedule = settings
    }
}
