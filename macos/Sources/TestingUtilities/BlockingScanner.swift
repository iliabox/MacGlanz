// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore
import Synchronization

/// A scanner that runs until its task is cancelled, for cancellation tests. It records that
/// it saw the cancellation and returns an empty report.
public final class BlockingScanner: Scanning {
    public let name = "blocking"
    private let started: AsyncStream<Void>
    private let startedContinuation: AsyncStream<Void>.Continuation
    private let cancelled = Mutex(false)

    public init() {
        (started, startedContinuation) = AsyncStream<Void>.makeStream()
    }

    public var sawCancellation: Bool { cancelled.withLock { $0 } }

    /// True once `scan` is running; false if it did not start within `timeout`, so a broken
    /// implementation fails the test instead of hanging it.
    public func waitUntilStarted(timeout: Duration = .seconds(5)) async -> Bool {
        await withTaskGroup(of: Bool.self) { group in
            group.addTask { [started] in
                for await _ in started { return true }
                return false
            }
            group.addTask {
                try? await Task.sleep(for: timeout)
                return false
            }
            let first = await group.next() ?? false
            group.cancelAll()
            return first
        }
    }

    public func scan(_ context: ScanContext, progress: @escaping @Sendable (Double) -> Void) async -> ScanReport {
        let startedAt = Date(timeIntervalSince1970: 1_700_000_000)
        startedContinuation.yield()
        while !Task.isCancelled {
            try? await Task.sleep(for: .seconds(60))
        }
        cancelled.withLock { $0 = true }
        return ScanReport(
            module: name, items: [], startedAt: startedAt, finishedAt: Date(timeIntervalSince1970: 1_700_000_010)
        )
    }
}

/// Records the context of every scan and returns an empty report.
public final class ContextRecordingScanner: Scanning {
    public let name = "recording"
    private let recorded = Mutex<[ScanContext]>([])

    public init() {}

    public var contexts: [ScanContext] { recorded.withLock { $0 } }

    public func scan(_ context: ScanContext, progress: @escaping @Sendable (Double) -> Void) async -> ScanReport {
        recorded.withLock { $0.append(context) }
        return ScanReport(
            module: name, items: [], startedAt: Date(timeIntervalSince1970: 1_700_000_000),
            finishedAt: Date(timeIntervalSince1970: 1_700_000_010)
        )
    }
}
