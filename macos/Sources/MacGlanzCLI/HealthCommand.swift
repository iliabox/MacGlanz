// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore

/// `macglanz-cli health` (SPEC-011 REQ-CLI-01, SPEC-008): real readings, read only.
struct HealthCommand {
    struct Dependencies {
        let console: any Console
        let health: (any HealthChecking)?
    }

    let dependencies: Dependencies

    func run(json: Bool) throws -> ExitCode {
        guard let health = dependencies.health else {
            throw CommandFailure.runtime("The health check is not available in this build.")
        }
        let status = health.status()
        if json {
            dependencies.console.write(try CLIJSON.encode(HealthDTO(status)))
        } else {
            dependencies.console.write(text(status))
        }
        return .success
    }

    private func text(_ status: HealthStatus) -> String {
        var lines = ["macOS \(status.osVersion)"]
        if let disk = status.disk {
            lines.append("Disk: \(CLIText.size(disk.total - disk.available)) used of \(CLIText.size(disk.total))")
        }
        if let memory = status.memory {
            lines.append("Memory: \(CLIText.size(memory.used)) of \(CLIText.size(memory.total)), pressure \(memory.pressure)")
        }
        if let battery = status.battery {
            lines.append("Battery: \(battery.chargePercent)%\(battery.isCharging ? ", charging" : "")")
        }
        if let smart = status.smart {
            lines.append("Disk SMART: \(smart.health)")
        }
        return lines.joined(separator: "\n") + "\n"
    }
}

private struct HealthDTO: Encodable {
    let osVersion: String
    let disk: DiskDTO?
    let memory: MemoryDTO?
    let battery: BatteryDTO?
    let smart: SmartDTO?

    init(_ status: HealthStatus) {
        osVersion = status.osVersion
        disk = status.disk.map { DiskDTO(total: $0.total, available: $0.available) }
        memory = status.memory.map { MemoryDTO(total: $0.total, used: $0.used, pressure: "\($0.pressure)") }
        battery = status.battery.map { battery in
            BatteryDTO(
                chargePercent: battery.chargePercent, isCharging: battery.isCharging,
                cycleCount: battery.cycleCount, healthPercent: battery.healthPercent
            )
        }
        smart = status.smart.map { SmartDTO(health: $0.health) }
    }
}

private struct SmartDTO: Encodable {
    let health: String
}

private struct DiskDTO: Encodable {
    let total: Int64
    let available: Int64
}

private struct MemoryDTO: Encodable {
    let total: Int64
    let used: Int64
    let pressure: String
}

private struct BatteryDTO: Encodable {
    let chargePercent: Int
    let isCharging: Bool
    let cycleCount: Int?
    let healthPercent: Int?
}
