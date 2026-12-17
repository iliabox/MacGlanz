// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import MacGlanzCore
import SwiftUI

/// The menu bar item's panel (SPEC-010, owner decision 4A): live readings, Open MacGlanz, Open
/// Trash and Quit. It never empties the Trash and reads no scan results or files.
public struct MenuBarContent: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openWindow) private var openWindow
    private static let refreshInterval = Duration.seconds(5)

    private let showMainWindow: @MainActor () -> Bool
    private let quitApp: @MainActor () -> Void

    /// `showMainWindow` brings an open window forward and says whether there was one.
    public init(showMainWindow: @escaping @MainActor () -> Bool, quitApp: @escaping @MainActor () -> Void) {
        self.showMainWindow = showMainWindow
        self.quitApp = quitApp
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(verbatim: "MacGlanz").font(.headline)
            reading(loc("Processor"), symbol: "cpu", value: processor)
            reading(loc("Memory"), symbol: "memorychip", value: memory)
            reading(loc("Network"), symbol: "network", value: network)
            reading(loc("Startup Disk"), symbol: "internaldrive", value: freeSpace)
            if let battery = model.health?.battery {
                reading(loc("Battery"), symbol: battery.isCharging ? "battery.100.bolt" : "battery.75",
                        value: (Double(battery.chargePercent) / 100).formatted(.percent))
            }
            reading(loc("Trash"), symbol: "trash", value: model.trashSize.map(\.byteString))
            if let request = model.pendingAgentRequest {
                Divider()
                agentRequestCard(request)
            }
            Divider()
            Button(loc("Open MacGlanz")) {
                if !showMainWindow() { openWindow(id: "main") }
            }
            Button(loc("Open Trash")) { model.openTrash() }
            Divider()
            Button(loc("Quit MacGlanz")) { quitApp() }
        }
        .buttonStyle(.borderless)
        .padding(14)
        .frame(width: 260)
        .task {
            model.startSchedule()
            // Even if the main window was never opened, activation still re-reads disk and Trash.
            model.startActivationWatcher()
            while !Task.isCancelled {
                await model.refreshMenuBar()
                await model.refreshAgentApproval()
                try? await Task.sleep(for: Self.refreshInterval)
            }
        }
    }

    /// The code an AI agent needs the human to read off this screen (SPEC-016 §5) — it never
    /// travels through the agent channel.
    private func agentRequestCard(_ request: PendingAgentRequest) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(loc("AI assistant request"), systemImage: "sparkles")
                .font(.callout.bold())
            Text(AppModel.question(for: request) + " " + request.totalBytes.byteString)
                .font(.callout)
                .foregroundStyle(.secondary)
            if let locations = request.locations, !locations.isEmpty {
                AgentRequestLocations(locations: locations)
            }
            Text(request.code)
                .font(.system(size: 22, weight: .bold, design: .monospaced))
                .foregroundStyle(.primary)
                .accessibilityLabel(loc("Approval code"))
            Text(loc("Approve here, or type this code in the chat."))
                .font(.caption)
                .foregroundStyle(.secondary)
            HStack(spacing: 8) {
                Button(loc("Approve"), role: .destructive) {
                    model.approveAgentRequest(request)
                }
                Button(loc("Cancel")) {
                    model.cancelAgentRequest(request)
                }
            }
            .buttonStyle(.bordered)
            if let error = model.agentDecisionError {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(.red)
            }
        }
    }

    private var processor: String? {
        model.cpuPercent.map { ($0 / 100).formatted(.percent.precision(.fractionLength(0))) }
    }

    private var freeSpace: String? {
        model.health?.disk.map { loc("\($0.available.byteString) available") }
    }

    private var memory: String? {
        model.health?.memory.map { loc("\($0.used.byteString) of \($0.total.byteString) used") }
    }

    private var network: String? {
        model.networkBytesPerSecond.map { loc("\($0.byteString)/s") }
    }

    private func reading(_ title: String, symbol: String, value: String?) -> some View {
        HStack {
            Label(title, systemImage: symbol)
            Spacer(minLength: 12)
            Text(value ?? "—")
                .monospacedDigit()
                .foregroundStyle(.secondary)
        }
        .font(.callout)
        .accessibilityElement(children: .combine)
    }
}
