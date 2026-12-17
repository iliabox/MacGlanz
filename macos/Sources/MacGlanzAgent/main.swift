// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import AppKit
import Foundation
import MacGlanzCore
import MacGlanzSystem
import Observation
import ServiceManagement
import SwiftUI

/// The separate menu bar agent (SPEC-010 REQ-MBA-01): an `LSUIElement` app with a template
/// (monochrome) status icon. It gets its metrics from the main app over XPC (REQ-MBA-04), or
/// reads the light metrics itself when the main app is not running. It starts at login only when
/// the user enabled that in MacGlanz's Settings (REQ-MBA-05, `SMAppService`, never by itself).
@main
struct MacGlanzAgentApp: App {
    @NSApplicationDelegateAdaptor(AgentDelegate.self) private var agentDelegate
    @State private var client = AgentXPCClient(serviceNameProvider: AppAgentServiceNameProvider())

    var body: some Scene {
        MenuBarExtra(isInserted: .constant(true)) {
            AgentPopover(client: client)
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
        // REQ-MBA-05: apply the user's choice from the shared preferences; never register silently.
        let startsAtLogin = UserDefaults.standard.bool(forKey: DefaultsPreferencesStore.agentLoginKey)
        if startsAtLogin {
            try? SMAppService.mainApp.register()
        } else {
            try? SMAppService.mainApp.unregister()
        }
    }
}

/// The agent's popover: the status fields and the quick actions (REQ-MBA-02/03/06).
struct AgentPopover: View {
    @Bindable var client: AgentXPCClient
    private static let refreshInterval = Duration.seconds(5)

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(verbatim: "MacGlanz").font(.headline)
            if let status = client.status {
                row("Processor", "cpu", status.cpuPercent.map { ($0 / 100).formatted(.percent.precision(.fractionLength(0))) })
                row("Memory", "memorychip", "\(status.ramUsedBytes.byteString) used")
                row("Startup Disk", "internaldrive", "\(status.freeDiskBytes.byteString) available")
                if let battery = status.batteryPercent {
                    row("Battery", "battery.75", (Double(battery) / 100).formatted(.percent))
                }
                row("Network", "network", status.networkBytesPerSecond.map { "\($0.byteString)/s" })
                row("Trash", "trash", status.trashBytes.byteString)
                if !status.appRunning {
                    Text(verbatim: "MacGlanz is not running").font(.caption).foregroundStyle(.secondary)
                }
            } else {
                ProgressView("Reading…")
            }
            Divider()
            Button("Open MacGlanz") { client.openReport() }
            Button("Quit Agent") { NSApp.terminate(nil) }
        }
        .buttonStyle(.borderless)
        .padding(14)
        .frame(width: 260)
        .task {
            client.start()
            while !Task.isCancelled {
                client.refresh()
                try? await Task.sleep(for: Self.refreshInterval)
            }
        }
    }

    private func row(_ title: String, _ symbol: String, _ value: String?) -> some View {
        HStack {
            Label(title, systemImage: symbol)
            Spacer(minLength: 12)
            Text(value ?? "—").monospacedDigit().foregroundStyle(.secondary)
        }
        .font(.callout)
        .accessibilityElement(children: .combine)
    }
}

/// Talks to the main app over XPC (contract `MacGlanzAgent.v1`); falls back to reading the light
/// metrics itself when the main app is not running (REQ-MBA-04). Reconnects on the next tick
/// when the connection drops — never crashes.
@Observable
final class AgentXPCClient: @unchecked Sendable {
    /// Mutated only on the main actor; the XPC reply closure is @Sendable.
    var status: AgentStatus?

    private let serviceNameProvider: any AgentServiceNameProviding
    private let localMetrics = LocalAgentMetrics()
    private var connection: NSXPCConnection?

    init(serviceNameProvider: any AgentServiceNameProviding) {
        self.serviceNameProvider = serviceNameProvider
    }

    func start() { refresh() }

    func refresh() {
        guard let remote = remote(), let decoded = try? JSONDecoder().decode(AgentStatus.self, from: remote.statusData()),
              decoded.appRunning
        else {
            // The main app is not running (or did not answer): read the light metrics ourselves.
            status = localMetrics.status()
            return
        }
        status = decoded
    }

    func openReport() {
        if let remote = remote() {
            remote.openReport()
        } else {
            // The main app is not running: launch it (its window opens on its own).
            NSWorkspace.shared.openApplication(
                at: Bundle.main.bundleURL, configuration: .init(), completionHandler: nil
            )
        }
    }

    private func remote() -> AgentXPCRemote? {
        if let connection { return connection.remoteObjectProxy as? AgentXPCRemote }
        let newConnection = NSXPCConnection(machServiceName: serviceNameProvider.serviceName)
        newConnection.remoteObjectInterface = NSXPCInterface(with: AgentXPCRemote.self)
        newConnection.invalidationHandler = { [weak self] in self?.connection = nil }
        newConnection.resume()
        connection = newConnection
        return newConnection.remoteObjectProxy as? AgentXPCRemote
    }
}

/// The fallback when the main app is not running: the agent reads the light metrics itself and
/// never touches scan results or user files (REQ-MBA-04).
struct LocalAgentMetrics {
    private let health = HealthChecker(readings: SystemReadings())
    private let cpu = CPULoad(sampler: HostCPUTicks())
    private let network = NetworkThroughput(reading: SystemNetworkBytes(), clock: SystemClock())

    func status() -> AgentStatus {
        let healthStatus = health.status()
        return AgentStatus(
            cpuPercent: cpu.cpuPercent(),
            ramUsedBytes: healthStatus.memory?.used ?? 0,
            freeDiskBytes: healthStatus.disk?.available ?? 0,
            batteryPercent: healthStatus.battery?.chargePercent,
            trashBytes: 0,
            networkBytesPerSecond: network.bytesPerSecond(),
            appRunning: false
        )
    }
}
