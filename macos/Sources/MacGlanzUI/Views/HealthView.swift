// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import MacGlanzCore
import SwiftUI

/// Performance → Health (SPEC-008 REQ-PRF-01): real readings of disk, memory and battery, with
/// plain advice. Nothing here changes the Mac.
struct HealthView: View {
    @Environment(PerformanceModel.self) private var performance
    @Environment(DiskUsageModel.self) private var disk

    private let columns = [GridItem(.adaptive(minimum: 240), spacing: 16)]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                PageHeader(
                    title: loc("Health"),
                    subtitle: loc("Real readings from this Mac. Nothing here changes anything.")
                ) {
                    Button(loc("Refresh"), systemImage: "arrow.clockwise") { performance.startRefreshingHealth() }
                        .buttonStyle(.glass)
                }
                if let health = performance.health {
                    LazyVGrid(columns: columns, alignment: .leading, spacing: 16) {
                        macCard(health)
                        diskCard(health.disk)
                        smartCard(health.smart)
                        memoryCard(health.memory)
                        batteryCard(health.battery)
                    }
                    ForEach(performance.healthAdvice, id: \.self) { advice in
                        Label(text(for: advice), systemImage: "lightbulb")
                            .font(.callout)
                            .padding(12)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(.orange.opacity(0.12), in: .rect(cornerRadius: 12))
                    }
                } else {
                    ProgressView(loc("Reading this Mac…"))
                        .frame(maxWidth: .infinity, minHeight: 200)
                }
            }
            .padding(24)
        }
        .task { await performance.refreshHealth() }
    }

    private func macCard(_ health: HealthStatus) -> some View {
        HealthCard(title: loc("macOS"), symbol: "apple.logo", value: health.osVersion, detail: nil, fraction: nil)
    }

    private func diskCard(_ disk: DiskCapacity?) -> some View {
        HealthCard(
            title: loc("Startup Disk"), symbol: "internaldrive",
            value: disk.map { loc("\($0.available.byteString) available") } ?? loc("Unavailable"),
            detail: disk.map { loc("of \($0.total.byteString)") }, fraction: disk?.usedFraction
        )
    }

    /// SMART verdict where the disk reports one; hidden when it does not (REQ-PRF-01).
    private func smartCard(_ smart: DiskSmartStatus?) -> some View {
        HealthCard(
            title: loc("Disk SMART"), symbol: "checkmark.shield",
            value: smart.map { SystemTexts.smartVerdict($0.health) } ?? loc("Not reported by this disk"),
            detail: nil, fraction: nil
        )
    }

    private func memoryCard(_ memory: MemoryStatus?) -> some View {
        HealthCard(
            title: loc("Memory"), symbol: "memorychip",
            value: memory.map { loc("\($0.used.byteString) of \($0.total.byteString) used") } ?? loc("Unavailable"),
            detail: memory.map { pressureText($0.pressure) },
            fraction: memory.map { $0.total > 0 ? Double($0.used) / Double($0.total) : 0 }
        )
    }

    private func batteryCard(_ battery: BatteryStatus?) -> some View {
        guard let battery else {
            return HealthCard(title: loc("Battery"), symbol: "battery.0", value: loc("No battery"), detail: nil, fraction: nil)
        }
        var details: [String] = []
        if let cycles = battery.cycleCount { details.append(loc("\(cycles) cycles")) }
        if let health = battery.healthPercent { details.append(loc("Condition \((Double(health) / 100).formatted(.percent))")) }
        if battery.isCharging { details.append(loc("Charging")) }
        return HealthCard(
            title: loc("Battery"), symbol: battery.isCharging ? "battery.100.bolt" : "battery.75",
            value: (Double(battery.chargePercent) / 100).formatted(.percent), detail: details.joined(separator: " · "),
            fraction: Double(battery.chargePercent) / 100
        )
    }

    private func pressureText(_ pressure: MemoryPressure) -> String {
        switch pressure {
        case .normal: loc("Memory pressure: normal")
        case .warning: loc("Memory pressure: high")
        case .critical: loc("Memory pressure: critical")
        }
    }

    private func text(for advice: HealthAdvice) -> String {
        switch advice {
        case .lowDiskSpace: loc("The startup disk is almost full. System Junk, Space Map and Duplicates can help free space.")
        case .memoryPressure: loc("macOS is short of memory. Quitting apps you are not using helps; restarting the Mac also does.")
        case .batteryService: loc("The battery holds less than 80 percent of its original charge. Apple may recommend a service.")
        }
    }
}

private struct HealthCard: View {
    let title: String
    let symbol: String
    let value: String
    let detail: String?
    let fraction: Double?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(title, systemImage: symbol)
                .font(.callout.weight(.semibold))
                .foregroundStyle(.secondary)
            Text(value)
                .font(.title3.bold())
                .monospacedDigit()
            if let fraction {
                ProgressView(value: min(1, max(0, fraction)))
                    .accessibilityHidden(true)
            }
            if let detail, !detail.isEmpty {
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(padding: 18)
        .accessibilityElement(children: .combine)
    }
}
