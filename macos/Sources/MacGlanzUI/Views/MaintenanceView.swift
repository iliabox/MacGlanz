// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import MacGlanzCore
import SwiftUI

/// Performance (SPEC-008): Health, Maintenance and Processes, one tab each.
struct PerformanceView: View {
    private enum Tab: Hashable {
        case health
        case maintenance
        case processes
    }

    @State private var tab = Tab.health

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            PageHeader(
                title: loc("Performance"),
                subtitle: loc("How this Mac is doing: health readings, maintenance tasks and heavy processes.")
            ) {
                Picker(loc("View"), selection: $tab) {
                    Text(loc("Health")).tag(Tab.health)
                    Text(loc("Maintenance")).tag(Tab.maintenance)
                    Text(loc("Processes")).tag(Tab.processes)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
            }
            switch tab {
            case .health: HealthView()
            case .maintenance: MaintenanceView()
            case .processes: ProcessesView()
            }
        }
        .padding(24)
    }
}

/// Maintenance (SPEC-008): tasks that need no administrator run here; for the
/// others MacGlanz shows the exact command to copy into Terminal. It never asks for a password.
struct MaintenanceView: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                PageHeader(
                    title: loc("Maintenance"),
                    subtitle: loc("Safe checks run here. Tasks that need an administrator are shown as a command for Terminal.")
                )
                ForEach(MaintenanceTaskID.allCases) { task in
                    MaintenanceRow(task: task)
                }
            }
            .padding(24)
        }
    }
}

private struct MaintenanceRow: View {
    @Environment(PerformanceModel.self) private var performance
    @Environment(DiskUsageModel.self) private var disk
    let task: MaintenanceTaskID

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(title).font(.headline)
                    Text(details)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 12)
                action
            }
            if let command = task.administratorCommand {
                VStack(alignment: .leading, spacing: 6) {
                    Text(loc("""
                        Needs an administrator. \(BuildFlavor.appName) never asks for \
                        your password: copy the command and run it in Terminal.
                        """))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(verbatim: command)
                        .font(.callout.monospaced())
                        .textSelection(.enabled)
                        .padding(8)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(.quaternary, in: .rect(cornerRadius: 8))
                }
            }
            if let result = performance.maintenanceResults[task] {
                ResultText(result: result)
            }
        }
        .card(padding: 18)
    }

    @ViewBuilder
    private var action: some View {
        if task.runsInMacGlanz {
            if performance.runningMaintenance == task {
                ProgressView().controlSize(.small)
            } else {
                Button(loc("Run")) { performance.startMaintenance(task) }
                    .buttonStyle(.glass)
                    .disabled(performance.runningMaintenance != nil)
            }
        } else {
            let copied = performance.copiedMaintenanceCommand == task
            Button(copied ? loc("Copied") : loc("Copy Command"), systemImage: "doc.on.clipboard") {
                performance.copyAdministratorCommand(task)
            }
            .buttonStyle(.glass)
        }
    }

    private var title: String {
        switch task {
        case .verifyDisk: loc("Verify Startup Disk")
        case .listSnapshots: loc("Time Machine Local Snapshots")
        case .purgeableSpace: loc("Purgeable Space")
        case .flushDNS: loc("Flush DNS Cache")
        case .rebuildSpotlight: loc("Rebuild Spotlight Index")
        case .deleteSnapshots: loc("Delete Time Machine Local Snapshots")
        }
    }

    private var details: String {
        switch task {
        case .verifyDisk: loc("Checks the startup disk’s file system for errors. Nothing is changed.")
        case .listSnapshots: loc("Lists the snapshots Time Machine keeps on this disk. macOS removes them by itself when space is needed.")
        case .purgeableSpace: loc("Space macOS frees by itself when needed, such as caches and local snapshots.")
        case .flushDNS: loc("Can help when websites do not load after a network change.")
        case .rebuildSpotlight: loc("Can help when search misses files. Rebuilding takes a while and uses the processor.")
        case .deleteSnapshots: loc("Frees their space now. Backups on your Time Machine disk are not affected.")
        }
    }
}

private struct ResultText: View {
    let result: MaintenanceResult

    var body: some View {
        switch result {
        case .finished(.diskVerified(true, _)):
            Label(loc("No problems found."), systemImage: "checkmark.circle.fill").foregroundStyle(.green)
        case .finished(.diskVerified(false, let log)):
            VStack(alignment: .leading, spacing: 6) {
                Label(
                    loc("The check reported problems. Disk Utility’s First Aid can repair them."),
                    systemImage: "exclamationmark.triangle.fill"
                )
                .foregroundStyle(.orange)
                Text(verbatim: log)
                    .font(.caption.monospaced())
                    .textSelection(.enabled)
                    .lineLimit(8)
            }
        case .finished(.snapshots(let names)) where names.isEmpty:
            Label(loc("No local snapshots."), systemImage: "checkmark.circle.fill").foregroundStyle(.green)
        case .finished(.snapshots(let names)):
            VStack(alignment: .leading, spacing: 4) {
                Text(loc("\(names.count) local snapshots")).font(.callout.weight(.semibold))
                ForEach(names, id: \.self) { Text(verbatim: $0).font(.caption.monospaced()).foregroundStyle(.secondary) }
            }
        case .finished(.purgeable(let bytes)):
            Text(loc("\(bytes.byteString) purgeable")).font(.callout.weight(.semibold))
        case .failed(let code?):
            let exitCode = Int(code)
            Label(loc("The task failed with code \(exitCode)."), systemImage: "xmark.octagon.fill").foregroundStyle(.red)
        case .failed(nil):
            Label(loc("The task could not run."), systemImage: "xmark.octagon.fill").foregroundStyle(.red)
        }
    }
}
