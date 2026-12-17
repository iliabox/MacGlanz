// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore

/// `macglanz-cli schedule …` (SPEC-013 REQ-AUT-01/02): `set --every 1d` stores the schedule and, with
/// `--launchd`, installs a per-user launchd job that runs `macglanz-cli scan`; `remove` unloads it and
/// deletes the plist; `status` reports both. Activation goes through the injected port.
struct ScheduleCommand {
    /// The launchd label of the scheduled scan.
    static let jobLabel = "dev.aistra.macglanz.scan"

    let services: CLIServices

    func run(_ action: ScheduleAction) throws -> ExitCode {
        switch action {
        case let .set(seconds, launchd, json):
            return try set(seconds, launchd: launchd, json: json)
        case let .remove(json):
            try Self.ensureScheduleNotManaged(services)
            if let preferences = services.preferences {
                var settings = preferences.schedule
                settings.frequency = .off
                preferences.setSchedule(settings)
            }
            try? services.launchdJobs?.remove(label: Self.jobLabel)
            services.audit.append(AuditEvent(
                time: services.clock.now(), type: .settingsChanged, actor: .user,
                details: ["setting": "schedule", "value": "off"]
            ))
            if let job = services.launchdJobs?.status(label: Self.jobLabel), job.installed || job.loaded {
                throw CommandFailure.runtime("The in-app schedule is off, but the launchd job \(Self.jobLabel) could not be removed.")
            }
            return try report(status(json: json), action: "remove", json: json)
        case let .status(json):
            return try report(status(json: json), action: nil, json: json)
        }
    }

    /// Reports success only for what really changed: an interval nothing can store is refused, and the
    /// stored schedule changes only after the launchd job is in place.
    private func set(_ seconds: Int, launchd: Bool, json: Bool) throws -> ExitCode {
        try Self.ensureScheduleNotManaged(services)
        let frequency = Self.frequency(seconds)
        if launchd {
            guard let manager = services.launchdJobs else {
                throw CommandFailure.runtime("launchd is not available in this build (the MAS build cannot use it).")
            }
            do {
                try manager.install(LaunchdJob(
                    label: Self.jobLabel,
                    programArguments: [services.programPath, "scan"],
                    startInterval: seconds
                ))
            } catch {
                throw CommandFailure.runtime("The launchd job was not installed: \(error.localizedDescription)")
            }
        } else if frequency == nil {
            let hint = services.launchdJobs == nil ? "" : " For any other interval add --launchd."
            throw CommandFailure.usage("The in-app schedule runs only daily (1d) or weekly (7d); nothing was changed.\(hint)")
        } else if services.preferences == nil {
            throw CommandFailure.runtime("The app settings are not available; the schedule was not stored.")
        }
        if let frequency, let preferences = services.preferences {
            var settings = preferences.schedule
            settings.frequency = frequency
            preferences.setSchedule(settings)
        }
        services.audit.append(AuditEvent(
            time: services.clock.now(), type: .settingsChanged, actor: .user,
            details: ["setting": "schedule", "value": "\(seconds)s"]
        ))
        let note = frequency == nil ? "The interval applies to the launchd job only; the in-app schedule is unchanged." : nil
        return try report(status(json: json), action: "set", note: note, json: json)
    }

    /// A managed schedule is locked: `schedule set/remove` on it fails (SPEC-020 §6, REQ-MDM-02).
    private static func ensureScheduleNotManaged(_ services: CLIServices) throws {
        if services.managedConfig?.managedConfig()?.schedule != nil {
            throw CommandFailure.runtime("The schedule is managed by your organization (managed-config.json).")
        }
    }

    /// Daily and weekly map to the stored frequencies; other intervals apply to the launchd job only.
    private static func frequency(_ seconds: Int) -> ScheduleFrequency? {
        switch seconds {
        case 86_400: .daily
        case 7 * 86_400: .weekly
        default: nil
        }
    }

    private func status(json: Bool) -> (LaunchdJobStatus?, ScheduleSettings?) {
        (services.launchdJobs?.status(label: Self.jobLabel), services.preferences?.schedule)
    }

    private func report(
        _ status: (LaunchdJobStatus?, ScheduleSettings?), action: String?, note: String? = nil, json: Bool
    ) throws -> ExitCode {
        let (job, settings) = status
        if json {
            services.console.write(try CLIJSON.encode(ScheduleDTO(
                action: action, launchdInstalled: job?.installed, launchdLoaded: job?.loaded,
                frequency: settings?.frequency.rawValue
            )))
        } else {
            var lines: [String] = []
            if let action { lines.append("schedule \(action) done.") }
            if let note { lines.append(note) }
            lines.append("In-app schedule: \(settings?.frequency.rawValue ?? "unknown")")
            if let job {
                let installed = job.installed ? "plist installed" : "no plist"
                let loaded = job.loaded ? "loaded" : "not loaded"
                lines.append("launchd job \(Self.jobLabel): \(installed), \(loaded)")
            } else {
                lines.append("launchd: not available in this build.")
            }
            services.console.write(lines.joined(separator: "\n") + "\n")
        }
        return .success
    }
}

private struct ScheduleDTO: Encodable {
    let action: String?
    let launchdInstalled: Bool?
    let launchdLoaded: Bool?
    let frequency: String?
}
