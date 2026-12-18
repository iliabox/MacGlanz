// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore

/// The schedule (SPEC-013, owner decisions 1A–5A): a timer inside MacGlanz while its window or menu
/// bar item runs. A due run scans; with auto-clean on, only items of safe rules go to the Trash, up
/// to the cap, through the Cleaner (protected paths, ignore list, History, Undo, dry run). On battery
/// or in Low Power Mode the run waits. One quiet notification, only when something was found.
extension AppModel {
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
        guard let services, !isScanning, !isCleaning else { return }
        let settings = services.preferences.schedule
        let now = services.clock.now()
        guard settings.frequency.isDue(lastRun: settings.lastRun, now: now) else { return }
        guard !services.power.shouldSaveEnergy else {
            if !loggedPostponedRun {
                loggedPostponedRun = true
                logEvent(.scheduleRun, actor: .schedule, ["result": "postponed", "reason": "power"])
            }
            return
        }
        loggedPostponedRun = false
        // A run due this long after the last one was missed while MacGlanz was not running
        // (Mac asleep, app closed): it runs once now and is logged as "catch-up" (§6, decision 1A).
        let interval = settings.frequency.interval ?? 0
        let catchUp = settings.lastRun.map { now.timeIntervalSince($0) >= interval + Self.scheduleCheckIntervalSeconds } ?? false
        await scan(actor: .schedule)
        let found = junkItems.reduce(0) { $0 + $1.size }
        var cleaned: Int64 = 0
        // Read again: the person may have turned auto-clean off while the scan ran.
        if services.preferences.schedule.autoClean {
            let policy = AutoCleanPolicy(capBytes: services.restrictions.cap(AutoCleanPolicy.defaultCapBytes))
            let (items, rules, index) = (junkItems, services.junkRules, services.diskIndex)
            // SPEC-022 REQ-SEC-06: sizes are measured again right now, off the main thread.
            let selection = await Task.detached {
                policy.select(items, rules: rules, measure: { index.measure(of: $0.path) })
            }.value
            await moveToTrash(selection.toClean, using: services, actor: .schedule)
            if !isDryRun { cleaned = selection.toClean.reduce(0) { $0 + $1.size } }
        }
        updateSchedule { $0.lastRun = now }
        lastScheduledRunWasCatchUp = catchUp
        logEvent(.scheduleRun, actor: .schedule, [
            "result": catchUp ? "catch-up" : "done", "foundBytes": "\(found)", "cleanedBytes": "\(cleaned)"
        ])
        notifyAboutRun(found: found, cleaned: cleaned)
    }

    private func notifyAboutRun(found: Int64, cleaned: Int64) {
        guard found > 0, let services else { return }
        let body = cleaned > 0
            ? loc("Moved \(cleaned.formatted(.byteCount(style: .file))) to the Trash. You can undo it in History.")
            : loc("Found \(found.formatted(.byteCount(style: .file))) that can be cleaned.")
        services.notifier.notify(title: loc("Scheduled scan finished"), body: body)
    }

    public func setScheduleFrequency(_ frequency: ScheduleFrequency) {
        guard !isSettingManaged(.schedule) else { return }
        updateSchedule { $0.frequency = frequency }
        logEvent(.settingsChanged, ["setting": "schedule", "value": frequency.rawValue])
    }

    public func setAutoClean(_ autoClean: Bool) {
        guard !isSettingManaged(.schedule) else { return }
        updateSchedule { $0.autoClean = autoClean }
        logEvent(.settingsChanged, ["setting": "autoClean", "value": "\(autoClean)"])
    }

    private func updateSchedule(_ change: (inout ScheduleSettings) -> Void) {
        var settings = services?.preferences.schedule ?? schedule
        change(&settings)
        services?.preferences.setSchedule(settings)
        schedule = settings
    }
}

extension ScheduleFrequency {
    public var title: String {
        switch self {
        case .off: loc("Off")
        case .daily: loc("Daily")
        case .weekly: loc("Weekly")
        }
    }
}
