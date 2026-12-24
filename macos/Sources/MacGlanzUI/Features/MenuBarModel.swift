// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import MacGlanzCore
import Observation

/// The processor and network readings of the menu bar item (SPEC-010).
@MainActor
@Observable
public final class MenuBarModel {
    struct Dependencies {
        let cpuLoad: any CPULoadReading
        /// Nil in previews.
        let networkActivity: (any NetworkActivitySampling)?
    }

    public internal(set) var cpuPercent: Double?
    /// The last network throughput reading (REQ-MBA-02).
    public internal(set) var networkBytesPerSecond: Int64?
    private let dependencies: Dependencies?

    /// The other readings the menu bar panel shows.
    @ObservationIgnored var didReadLoad: @MainActor () async -> Void = {}

    init(_ dependencies: Dependencies?) {
        self.dependencies = dependencies
    }

    /// Reads both off the main thread; a reading that fails keeps the last one.
    func readLoad() async {
        guard let dependencies else { return }
        let load = dependencies.cpuLoad
        cpuPercent = await Task.detached { load.cpuPercent() }.value ?? cpuPercent
        if let network = dependencies.networkActivity {
            networkBytesPerSecond = await Task.detached { network.bytesPerSecond() }.value ?? networkBytesPerSecond
        }
    }

    /// Reads processor load, network throughput, health and the Trash size off the main thread.
    public func refresh() async {
        guard dependencies != nil else { return }
        await readLoad()
        await didReadLoad()
    }
}
