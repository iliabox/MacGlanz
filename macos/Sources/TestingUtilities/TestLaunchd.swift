// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore
import Synchronization

/// A fake launchd controller for tests: records load/unload calls, programmable loaded state.
public final class StubLaunchdController: LaunchdControlling, @unchecked Sendable {
    private struct State {
        var loaded: [String: Bool] = [:]
        var loads: [String] = []
        var unloads: [String] = []
    }

    private let state = Mutex(State())

    public init() {}

    public var loads: [String] { state.withLock { $0.loads } }
    public var unloads: [String] { state.withLock { $0.unloads } }

    public func load(jobAt url: URL, label: String) throws {
        state.withLock { $0.loads.append(label); $0.loaded[label] = true }
    }

    public func unload(jobAt url: URL, label: String) throws {
        state.withLock { $0.unloads.append(label); $0.loaded[label] = false }
    }

    public func isLoaded(label: String) -> Bool {
        state.withLock { $0.loaded[label] ?? false }
    }
}

/// A fake job manager for CLI tests: records installs and removals, programmable status.
public final class StubLaunchdJobManager: LaunchdJobManaging, @unchecked Sendable {
    private struct State {
        var installed: [LaunchdJob] = []
        var removed: [String] = []
        var status = LaunchdJobStatus(installed: false, loaded: false)
    }

    private let state = Mutex(State())

    public init() {}

    public var installed: [LaunchdJob] { state.withLock { $0.installed } }
    public var removed: [String] { state.withLock { $0.removed } }

    public func install(_ job: LaunchdJob) throws {
        state.withLock {
            $0.installed.append(job)
            $0.status = LaunchdJobStatus(installed: true, loaded: true)
        }
    }

    public func remove(label: String) throws {
        state.withLock {
            $0.removed.append(label)
            $0.installed.removeAll { $0.label == label }
            $0.status = LaunchdJobStatus(installed: false, loaded: false)
        }
    }

    public func status(label: String) -> LaunchdJobStatus {
        state.withLock { $0.status }
    }
}
