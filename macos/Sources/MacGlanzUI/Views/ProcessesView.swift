// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import MacGlanzCore
import SwiftUI

/// Heavy processes (SPEC-008 REQ-PRF-04/05): what uses the processor and memory now. Regular
/// apps can be quit the normal way after a confirmation; nothing else is touched, and there is no
/// "free RAM" button: macOS manages memory itself.
struct ProcessesView: View {
    @Environment(AppModel.self) private var model
    private static let refreshInterval = Duration.seconds(3)

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            PageHeader(
                title: loc("Processes"),
                subtitle: loc("What uses the processor and memory right now. Only regular apps can be quit, the normal way.")
            )
            if let memory = model.performance.health?.memory {
                Label(pressureText(memory), systemImage: "memorychip")
                    .font(.callout)
                    .foregroundStyle(memory.pressure == .normal ? AnyShapeStyle(.secondary) : AnyShapeStyle(.orange))
            }
            HStack(alignment: .top, spacing: 16) {
                ProcessList(title: loc("Processor"), processes: model.performance.topProcessesByCPU) { process in
                    Text((process.cpuPercent / 100).formatted(.percent.precision(.fractionLength(1))))
                }
                ProcessList(title: loc("Memory"), processes: model.performance.topProcessesByMemory) { process in
                    Text(process.memory.byteString)
                }
            }
        }
        .padding(24)
        .task {
            await model.performance.refreshHealth()
            while !Task.isCancelled {
                await model.performance.refreshProcesses()
                try? await Task.sleep(for: Self.refreshInterval)
            }
        }
    }

    private func pressureText(_ memory: MemoryStatus) -> String {
        switch memory.pressure {
        case .normal: loc("Memory pressure is normal. macOS is managing memory well.")
        case .warning: loc("Memory pressure is high. Quitting apps you are not using helps.")
        case .critical: loc("Memory pressure is critical. Quit apps you are not using or restart the Mac.")
        }
    }
}

private struct ProcessList<Value: View>: View {
    @Environment(AppModel.self) private var model
    let title: String
    let processes: [RunningProcess]
    @ViewBuilder let value: (RunningProcess) -> Value

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.headline)
            List(processes) { process in
                HStack(spacing: 8) {
                    Image(systemName: process.canQuit ? "app" : "gearshape")
                        .foregroundStyle(.secondary)
                        .accessibilityLabel(process.canQuit ? loc("App") : loc("Background process"))
                    Text(process.name)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Spacer(minLength: 8)
                    value(process)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                    if process.canQuit {
                        Button(loc("Quit")) { model.performance.requestQuitProcess(process) }
                            .buttonStyle(.borderless)
                            .font(.caption)
                    }
                }
            }
            .listStyle(.inset)
            .scrollContentBackground(.hidden)
        }
        .card(padding: 12)
    }
}
