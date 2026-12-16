// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Darwin
import MacGlanzCore
import Synchronization

/// Processor ticks of all cores together since the Mac started.
public struct CPUTicks: Sendable, Equatable {
    public let busy: UInt64
    public let idle: UInt64

    public init(busy: UInt64, idle: UInt64) {
        self.busy = busy
        self.idle = idle
    }
}

public protocol CPUTickSampling: Sendable {
    func ticks() -> CPUTicks?
}

/// Processor load between two looks (SPEC-010 REQ-MBA-02). Read only.
public final class CPULoad: CPULoadReading {
    private let sampler: any CPUTickSampling
    private let last = Mutex<CPUTicks?>(nil)

    public init(sampler: any CPUTickSampling) {
        self.sampler = sampler
    }

    public func cpuPercent() -> Double? {
        guard let now = sampler.ticks() else { return nil }
        let before = last.withLock { previous in
            defer { previous = now }
            return previous
        }
        guard let before, now.busy >= before.busy, now.idle >= before.idle else { return nil }
        let busy = now.busy - before.busy
        let total = busy + (now.idle - before.idle)
        guard total > 0 else { return nil }
        return Double(busy) / Double(total) * 100
    }
}

/// The kernel's processor tick counters.
public struct HostCPUTicks: CPUTickSampling {
    public init() {}

    public func ticks() -> CPUTicks? {
        var info = host_cpu_load_info()
        var count = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics(mach_host_self(), HOST_CPU_LOAD_INFO, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return nil }
        let (user, system, idle, nice) = info.cpu_ticks
        return CPUTicks(busy: UInt64(user) + UInt64(system) + UInt64(nice), idle: UInt64(idle))
    }
}
