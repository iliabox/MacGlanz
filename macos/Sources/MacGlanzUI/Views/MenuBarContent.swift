// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import MacGlanzCore
import SwiftUI

/// The menu bar item's panel (SPEC-010): live readings, Open MacGlanz, Open
/// Trash and Quit. It never empties the Trash and reads no scan results or files.
public struct MenuBarContent: View {
    @Environment(PerformanceModel.self) private var performance
    @Environment(TrashModel.self) private var trash
    @Environment(AgentRequestsModel.self) private var agentRequests
    @Environment(ScheduleModel.self) private var scheduler
    @Environment(MenuBarModel.self) private var menuBar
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
            if let battery = performance.health?.battery {
                reading(loc("Battery"), symbol: battery.isCharging ? "battery.100.bolt" : "battery.75",
                        value: (Double(battery.chargePercent) / 100).formatted(.percent))
            }
            reading(loc("Trash"), symbol: "trash", value: trash.trashSize.map(\.byteString))
            if let request = agentRequests.pendingAgentRequest {
                Divider()
                agentRequestCard(request)
            }
            if !agentRequests.agentPolicies.isEmpty {
                Divider()
                agentPolicyList
            }
            if !agentRequests.canReachAssistant {
                assistantUnreachableHint
            }
            Divider()
            Button(loc("Open \(BuildFlavor.appName)")) {
                if !showMainWindow() { openWindow(id: "main") }
            }
            Button(loc("Open Trash")) { trash.openTrash() }
            Divider()
            Button(loc("Quit \(BuildFlavor.appName)")) { quitApp() }
        }
        .buttonStyle(.borderless)
        .padding(14)
        .frame(width: 260)
        .task {
            scheduler.startSchedule()
            // Even if the main window was never opened, activation still re-reads disk and Trash.
            trash.startActivationWatcher()
            while !Task.isCancelled {
                await menuBar.refresh()
                await agentRequests.refreshAgentApproval()
                try? await Task.sleep(for: Self.refreshInterval)
            }
        }
    }

    /// The plan first; the code the agent needs appears only after Approve (SPEC-016 §5). The human
    /// reads it off this screen: it never travels through the agent channel.
    private func agentRequestCard(_ request: PendingAgentRequest) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(loc("AI assistant request"), systemImage: "sparkles")
                .font(.callout.bold())
            Text(AgentRequestsModel.question(for: request) + " " + request.totalBytes.byteString)
                .font(.callout)
                .foregroundStyle(.secondary)
            if let locations = request.locations, !locations.isEmpty {
                AgentRequestLocations(locations: locations)
            }
            if agentRequests.isAgentRequestApproved {
                approvedSteps(request)
            } else {
                hint(loc("""
                    Nothing has changed yet. Check the request. If you agree, press \
                    Approve and \(BuildFlavor.appName) will show you a code.
                    """))
            }
            HStack(spacing: 8) {
                if !agentRequests.isAgentRequestApproved {
                    Button(loc("Approve"), role: .destructive) {
                        agentRequests.approveAgentRequest(request)
                    }
                }
                Button(loc("Cancel")) {
                    agentRequests.cancelAgentRequest(request)
                }
            }
            .buttonStyle(.bordered)
            if let error = agentRequests.agentDecisionError {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(.red)
            }
        }
    }

    private var assistantUnreachableHint: some View {
        hint(loc("""
            The assistant gets your answer only while the menu bar agent is on. \
            Turn on “Start the menu bar agent at login” in Settings.
            """))
    }

    /// What an assistant may clean without asking, once the person allows it here (REQ-MCP-13).
    private var agentPolicyList: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(loc("Cleaning without asking"), systemImage: "checkmark.shield")
                .font(.callout.bold())
            ForEach(agentRequests.agentPolicies) { policy in
                HStack {
                    Text(loc("\(policy.label): up to \(policy.capBytes.byteString)"))
                        .font(.callout)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 8)
                    if agentRequests.allowedPolicyIDs.contains(policy.id) {
                        hint(loc("Allowed until you quit"))
                    } else {
                        Button(loc("Allow")) { agentRequests.allowAgentPolicy(policy) }
                            .buttonStyle(.bordered)
                    }
                }
            }
        }
    }

    /// What to do with the code, and what happens if the human does nothing.
    @ViewBuilder
    private func approvedSteps(_ request: PendingAgentRequest) -> some View {
        Label(loc("Approved. One step left:"), systemImage: "checkmark.circle.fill")
            .font(.callout.bold())
        Text(loc("Type this code in the chat with your AI assistant:"))
            .font(.callout)
            .fixedSize(horizontal: false, vertical: true)
        Text(request.code)
            .font(.system(size: 22, weight: .bold, design: .monospaced))
            .textSelection(.enabled)
            .accessibilityLabel(loc("Approval code") + " " + request.code)
        let expiry = AgentRequestsModel.expiryTime(of: request)
        hint(loc("Nothing happens until you do. The code works once, only for this request, until \(expiry)."))
    }

    private func hint(_ text: String) -> some View {
        Text(text)
            .font(.caption)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }

    private var processor: String? {
        menuBar.cpuPercent.map { ($0 / 100).formatted(.percent.precision(.fractionLength(0))) }
    }

    private var freeSpace: String? {
        performance.health?.disk.map { loc("\($0.available.byteString) available") }
    }

    private var memory: String? {
        performance.health?.memory.map { loc("\($0.used.byteString) of \($0.total.byteString) used") }
    }

    private var network: String? {
        menuBar.networkBytesPerSecond.map { loc("\($0.byteString)/s") }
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
