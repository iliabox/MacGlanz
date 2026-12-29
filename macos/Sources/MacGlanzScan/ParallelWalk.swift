// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation

/// The threads of one walk. The entries of the folders near its root go into one queue that all of
/// them take from: a disk answers many questions at once far faster than one after another, and
/// one huge folder such as ~/Library does not stay with one thread. Results keep the order of the
/// listing, so a walk answers the same as one done in turn.
///
/// Made where the walk starts and used only until it returns; one walk at a time, several in turn. The threads are GCD's and run at the
/// caller's priority.
final class ParallelWalk: @unchecked Sendable {
    /// Folders this far below the root or deeper are walked by the thread that reached them.
    static let depth = 8
    /// More gain little and only make the rest of the Mac wait.
    private static let threads = min(ProcessInfo.processInfo.activeProcessorCount, 8)

    private final class Batch {
        let depth: Int
        let count: Int
        let work: (Int) -> Void
        var taken = 0
        var done = 0

        init(depth: Int, count: Int, work: @escaping (Int) -> Void) {
            self.depth = depth
            self.count = count
            self.work = work
        }
    }

    private let task: UnsafeCurrentTask?
    /// Guards everything below and every batch.
    private let condition = NSCondition()
    /// Batches with entries nobody has taken yet.
    private var open: [Batch] = []
    private var started = false
    private var finished = false

    init() {
        task = withUnsafeCurrentTask { $0 }
    }

    /// Whether the task that made this was cancelled: `Task.isCancelled` is false on the helpers.
    var isCancelled: Bool { task?.isCancelled ?? false }

    /// Runs the walk, with the other threads helping wherever it asks `map`.
    func run<Output: Sendable>(_ walk: @Sendable () -> Output) -> Output {
        // The threads of an earlier walk are all gone by now.
        condition.withLock {
            started = false
            finished = false
        }
        var output: Output?
        withUnsafeMutablePointer(to: &output) { pointer in
            // Only the thread that walks writes here.
            nonisolated(unsafe) let result = pointer
            withoutActuallyEscaping(walk) { walk in
                DispatchQueue.concurrentPerform(iterations: Self.threads) { _ in
                    // Whichever starts first walks: GCD may give fewer threads than asked for.
                    guard claimStart() else { return help() }
                    result.pointee = walk()
                    finish()
                }
            }
        }
        // concurrentPerform returns after every iteration, the one that walked among them.
        return output!
    }

    /// `body` for each entry of a folder `depth` levels below the root.
    func map<Item: Sendable, Output: Sendable>(
        _ items: [Item], atDepth depth: Int, _ body: @Sendable (Item) -> Output
    ) -> [Output] {
        guard depth < Self.depth, items.count > 1 else { return items.map(body) }
        var results = [Output?](repeating: nil, count: items.count)
        results.withUnsafeMutableBufferPointer { buffer in
            // Each index is taken once, so no two threads write to one place.
            nonisolated(unsafe) let slots = buffer
            withoutActuallyEscaping(body) { body in
                share(Batch(depth: depth, count: items.count) { slots[$0] = body(items[$0]) })
            }
        }
        return results.compactMap(\.self)
    }

    private func claimStart() -> Bool {
        condition.lock()
        defer { condition.unlock() }
        defer { started = true }
        return !started
    }

    private func finish() {
        condition.lock()
        defer { condition.unlock() }
        finished = true
        condition.broadcast()
    }

    /// Offers a batch, works on it, and returns when all of it is done. While others finish its last
    /// entries this thread takes work from deeper batches only, which keeps its stack short.
    private func share(_ batch: Batch) {
        condition.lock()
        defer { condition.unlock() }
        open.append(batch)
        condition.broadcast()
        while batch.done < batch.count {
            if batch.taken < batch.count {
                takeOne(of: batch)
            } else if let other = open.last(where: { $0.depth > batch.depth }) {
                takeOne(of: other)
            } else {
                condition.wait()
            }
        }
    }

    private func help() {
        condition.lock()
        defer { condition.unlock() }
        while !finished {
            if let batch = open.last {
                takeOne(of: batch)
            } else {
                condition.wait()
            }
        }
    }

    /// Called and left with the lock held; the entry itself runs without it.
    private func takeOne(of batch: Batch) {
        let index = batch.taken
        batch.taken += 1
        if batch.taken == batch.count {
            open.removeAll { $0 === batch }
        }
        condition.unlock()
        // Without a pool of its own a thread keeps every URL until the whole walk ends.
        autoreleasepool { batch.work(index) }
        condition.lock()
        batch.done += 1
        if batch.done == batch.count {
            condition.broadcast()
        }
    }
}
