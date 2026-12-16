// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Darwin
import Foundation
import MacGlanzCore
import Synchronization

/// Network throughput between two looks (SPEC-010 REQ-MBA-02). Time comes from the injected
/// `Clock` port, never from `Date()` directly.
public final class NetworkThroughput: NetworkActivitySampling, @unchecked Sendable {
    private let reading: any NetworkActivityReading
    private let clock: any Clock
    private let last = Mutex<(bytes: Int64, at: Date)?>(nil)

    public init(reading: any NetworkActivityReading, clock: any Clock) {
        self.reading = reading
        self.clock = clock
    }

    public func bytesPerSecond() -> Int64? {
        guard let now = reading.totalBytes() else { return nil }
        let total = now.received + now.sent
        let sampledAt = clock.now()
        let before = last.withLock { previous in
            defer { previous = (total, sampledAt) }
            return previous
        }
        guard let before, total >= before.bytes else { return nil }
        let elapsed = sampledAt.timeIntervalSince(before.at)
        guard elapsed > 0 else { return nil }
        return Int64(Double(total - before.bytes) / elapsed)
    }
}

/// The kernel's per-interface byte counters (`sysctl NET_RT_IFLIST2`). Read only.
public struct SystemNetworkBytes: NetworkActivityReading {
    public init() {}

    public func totalBytes() -> (received: Int64, sent: Int64)? {
        var mib: [Int32] = [CTL_NET, PF_ROUTE, 0, 0, NET_RT_IFLIST2, 0]
        var size = 0
        guard sysctl(&mib, UInt32(mib.count), nil, &size, nil, 0) == 0, size > 0 else { return nil }
        var buffer = [UInt8](repeating: 0, count: size)
        guard sysctl(&mib, UInt32(mib.count), &buffer, &size, nil, 0) == 0 else { return nil }
        return Self.parse(Data(buffer.prefix(size)))
    }

    /// Sums `ifi_ibytes`/`ifi_obytes` over the `if_msghdr2` messages. Split from `totalBytes()`
    /// so the walk is covered by tests without sysctl.
    static func parse(_ data: Data) -> (received: Int64, sent: Int64)? {
        var received: Int64 = 0
        var sent: Int64 = 0
        var offset = 0
        while offset + MemoryLayout<if_msghdr2>.size <= data.count {
            let message = data.withUnsafeBytes { raw in
                raw.load(fromByteOffset: offset, as: if_msghdr2.self)
            }
            let length = Int(message.ifm_msglen)
            guard length >= MemoryLayout<if_msghdr2>.size, offset + length <= data.count else { break }
            received += Int64(message.ifm_data.ifi_ibytes)
            sent += Int64(message.ifm_data.ifi_obytes)
            offset += length
        }
        guard offset > 0 else { return nil }
        return (received, sent)
    }
}
