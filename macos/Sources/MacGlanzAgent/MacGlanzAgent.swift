// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import AppKit
import Foundation
import MacGlanzCore
import MacGlanzSystem
import Observation
import SwiftUI

/// The separate menu bar agent (SPEC-010 REQ-MBA-01): an `LSUIElement` app with a template
/// (monochrome) status icon. It gets its metrics from the main app over XPC (REQ-MBA-04), or
/// reads the light metrics itself when the main app is not running. launchd starts
/// it, and only when the user enabled that in MacGlanz's Settings (REQ-MBA-05).
@main
struct MacGlanzAgentApp: App {
    @NSApplicationDelegateAdaptor(AgentDelegate.self) private var agentDelegate
    @State private var model: AgentModel

    init() {
        let checkIns = AgentCheckInListener(
            listener: NSXPCListener(machServiceName: AppAgentServiceNameProvider().serviceName),
            peerRequirement: XPCPeerRequirement.current()
        )
        _model = State(initialValue: AgentModel(client: AgentXPCClient { checkIns.connectionToApp() }))
    }

    var body: some Scene {
        MenuBarExtra(isInserted: .constant(true)) {
            AgentPopover(model: model)
        } label: {
            // The bundled monochrome glyph renders as a template image: tinted by the menu bar.
            if let icon = MenuBarIcon.image() {
                Image(nsImage: icon)
                    .accessibilityLabel("MacGlanz")
            } else {
                Image(systemName: "sparkles")
                    .accessibilityLabel("MacGlanz")
            }
        }
        .menuBarExtraStyle(.window)
    }
}

@MainActor
final class AgentDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        // The service listens since `MacGlanzAgentApp.init`: a running MacGlanz can check in now.
        DistributedNotificationCenter.default().postNotificationName(
            .macGlanzAgentStarted, object: nil, userInfo: nil, deliverImmediately: true
        )
    }
}

/// The agent's popover: the status fields and the quick actions (REQ-MBA-02/03/06).
struct AgentPopover: View {
    let model: AgentModel
    private var text: AgentText { model.text }
    private static let refreshInterval = Duration.seconds(5)

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(verbatim: "MacGlanz").font(.headline)
            if let status = model.status {
                row(text.loc("Processor"), "cpu", status.cpuPercent.map { text.percent($0 / 100) })
                row(text.loc("Memory"), "memorychip", text.loc("\(text.bytes(status.ramUsedBytes)) used"))
                row(text.loc("Startup Disk"), "internaldrive", text.loc("\(text.bytes(status.freeDiskBytes)) available"))
                if let battery = status.batteryPercent {
                    row(text.loc("Battery"), "battery.75", text.percent(Double(battery) / 100))
                }
                row(text.loc("Network"), "network", status.networkBytesPerSecond.map { text.loc("\(text.bytes($0))/s") })
                row(text.loc("Trash"), "trash", model.isFromApp ? text.bytes(status.trashBytes) : nil)
                if !status.appRunning {
                    Text(text.loc("MacGlanz is not running")).font(.caption).foregroundStyle(.secondary)
                }
            } else {
                ProgressView(text.loc("Reading…"))
            }
            Divider()
            Button(text.loc("Open MacGlanz")) { Task { await model.openApp() } }
            Button(text.loc("Quit Agent")) { NSApp.terminate(nil) }
        }
        .buttonStyle(.borderless)
        // As wide as the longest row needs: some languages do not fit 260 points.
        .frame(minWidth: 232)
        .fixedSize(horizontal: true, vertical: false)
        .padding(14)
        .task {
            while !Task.isCancelled {
                await model.refresh()
                try? await Task.sleep(for: Self.refreshInterval)
            }
        }
    }

    private func row(_ title: String, _ symbol: String, _ value: String?) -> some View {
        HStack {
            // Never cut off: the popover widens instead.
            Label(title, systemImage: symbol).fixedSize()
            Spacer(minLength: 12)
            Text(value ?? "—").monospacedDigit().foregroundStyle(.secondary).fixedSize()
        }
        .font(.callout)
        .accessibilityElement(children: .combine)
    }
}

/// What the popover shows: the main app's status over XPC (contract `MacGlanzAgent.v1`), or the light
/// metrics the agent reads itself when the app does not answer (REQ-MBA-04).
@MainActor
@Observable
final class AgentModel {
    private(set) var status: AgentStatus?
    /// False when the figures are the agent's own, which have no Trash size.
    private(set) var isFromApp = false
    /// Read again at every refresh, so a language chosen in MacGlanz shows without restarting the agent.
    private(set) var text = AgentText()

    @ObservationIgnored private let client: AgentXPCClient
    @ObservationIgnored private let localMetrics = LocalAgentMetrics()

    init(client: AgentXPCClient) {
        self.client = client
    }

    func refresh() async {
        text = AgentText()
        let fromApp = await client.status()
        isFromApp = fromApp != nil
        status = fromApp ?? localMetrics.status(appRunning: Self.isAppRunning)
    }

    /// Shows the app's window; launches the app when it does not answer.
    func openApp() async {
        guard await !client.openReport() else { return }
        guard let app = Self.enclosingApp ?? NSWorkspace.shared.urlForApplication(withBundleIdentifier: AppConstants.bundleID) else {
            NSSound.beep()
            return
        }
        _ = try? await NSWorkspace.shared.openApplication(at: app, configuration: .init())
    }

    /// `MacGlanz.app` around this agent (`Contents/Library/LoginItems/MacGlanzAgent.app`).
    private static var enclosingApp: URL? {
        let app = (0..<4).reduce(Bundle.main.bundleURL) { url, _ in url.deletingLastPathComponent() }
        return app.pathExtension == "app" ? app : nil
    }

    private static var isAppRunning: Bool {
        !NSRunningApplication.runningApplications(withBundleIdentifier: AppConstants.bundleID).isEmpty
    }
}

/// The fallback when the main app is not running: the agent reads the light metrics itself and
/// never touches scan results or user files (REQ-MBA-04).
struct LocalAgentMetrics {
    private let health = HealthChecker(readings: SystemReadings())
    private let cpu = CPULoad(sampler: HostCPUTicks())
    private let network = NetworkThroughput(reading: SystemNetworkBytes(), clock: SystemClock())

    func status(appRunning: Bool) -> AgentStatus {
        let healthStatus = health.status()
        return AgentStatus(
            cpuPercent: cpu.cpuPercent(),
            ramUsedBytes: healthStatus.memory?.used ?? 0,
            freeDiskBytes: healthStatus.disk?.available ?? 0,
            batteryPercent: healthStatus.battery?.chargePercent,
            trashBytes: 0,
            networkBytesPerSecond: network.bytesPerSecond(),
            appRunning: appRunning
        )
    }
}
