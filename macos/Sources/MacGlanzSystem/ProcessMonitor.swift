// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore
import Synchronization

/// One reading of a process: total processor time so far (nanoseconds) and memory footprint.
public struct ProcessSample: Sendable, Equatable {
    public let pid: Int32
    public let name: String
    public let cpuTime: UInt64
    public let memory: Int64

    public init(pid: Int32, name: String, cpuTime: UInt64, memory: Int64) {
        self.pid = pid
        self.name = name
        self.cpuTime = cpuTime
        self.memory = memory
    }
}

public protocol ProcessSampling: Sendable {
    func sample() -> [ProcessSample]
}

/// The person's own regular apps (in the Dock), by process id, with their names.
public protocol RegularAppListing: Sendable {
    func regularApps() -> [Int32: String]
}

/// Heavy processes (SPEC-008 REQ-PRF-04): processor share between two looks and memory
/// footprint, busiest first. Read only; quitting is left to `AppQuitting` and only offered for
/// the person's own regular apps (owner decision 2A).
public final class ProcessMonitor: ProcessListing {
    private struct Previous {
        var time: UInt64 = 0
        var cpuTimes: [Int32: UInt64] = [:]
    }

    private let sampler: any ProcessSampling
    private let apps: any RegularAppListing
    private let clock: @Sendable () -> UInt64
    private let previous = Mutex(Previous())

    public init(sampler: any ProcessSampling, apps: any RegularAppListing, clock: @escaping @Sendable () -> UInt64) {
        self.sampler = sampler
        self.apps = apps
        self.clock = clock
    }

    public func snapshot() -> [RunningProcess] {
        let now = clock()
        let samples = sampler.sample()
        let regular = apps.regularApps()
        let last = previous.withLock { state in
            defer { state = Previous(time: now, cpuTimes: Dictionary(samples.map { ($0.pid, $0.cpuTime) }) { first, _ in first }) }
            return state
        }
        let elapsed = now > last.time && !last.cpuTimes.isEmpty ? Double(now - last.time) : 0
        return samples.map { sample in
            var percent = 0.0
            if elapsed > 0, let before = last.cpuTimes[sample.pid], sample.cpuTime >= before {
                percent = Double(sample.cpuTime - before) / elapsed * 100
            }
            return RunningProcess(
                pid: sample.pid, name: regular[sample.pid] ?? sample.name, cpuPercent: percent, memory: sample.memory,
                canQuit: regular[sample.pid] != nil
            )
        }
        .sorted { ($0.cpuPercent, $0.memory) > ($1.cpuPercent, $1.memory) }
    }
}
