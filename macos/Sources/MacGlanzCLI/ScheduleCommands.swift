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
            try Self.ensureScheduleNotManaged(services)
            if let preferences = services.preferences {
                var settings = preferences.schedule
                if let frequency = Self.frequency(seconds) { settings.frequency = frequency }
                preferences.setSchedule(settings)
                services.audit.append(AuditEvent(
                    time: services.clock.now(), type: .settingsChanged, actor: .user,
                    details: ["setting": "schedule", "value": "\(seconds)s"]
                ))
            }
            if launchd {
                guard let manager = services.launchdJobs else {
                    throw CommandFailure.runtime("launchd is not available in this build (the MAS build cannot use it).")
                }
                let job = LaunchdJob(
                    label: Self.jobLabel,
                    programArguments: [services.programPath, "scan"],
                    startInterval: seconds
                )
                try manager.install(job)
            }
            return try report(status(json: json), action: "set", json: json)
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
            return try report(status(json: json), action: "remove", json: json)
        case let .status(json):
            return try report(status(json: json), action: nil, json: json)
        }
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

    private func report(_ status: (LaunchdJobStatus?, ScheduleSettings?), action: String?, json: Bool) throws -> ExitCode {
        let (job, settings) = status
        if json {
            services.console.write(try CLIJSON.encode(ScheduleDTO(
                action: action, launchdInstalled: job?.installed, launchdLoaded: job?.loaded,
                frequency: settings?.frequency.rawValue
            )))
        } else {
            var lines: [String] = []
            if let action { lines.append("schedule \(action) done.") }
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
