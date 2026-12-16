// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Darwin
import Foundation

/// Reads the processes this user can see through libproc: name, processor time and memory
/// footprint. Read only; processes it may not read are skipped.
public struct ProcSampler: ProcessSampling {
    public init() {}

    public func sample() -> [ProcessSample] {
        let capacity = Int(proc_listallpids(nil, 0)) + 64
        guard capacity > 64 else { return [] }
        var pids = [Int32](repeating: 0, count: capacity)
        let count = Int(pids.withUnsafeMutableBytes { proc_listallpids($0.baseAddress, Int32($0.count)) })
        let timebase = Self.timebase()
        return pids.prefix(max(0, count)).filter { $0 > 0 }.compactMap { pid in
            guard let usage = Self.usage(pid) else { return nil }
            let ticks = usage.ri_user_time + usage.ri_system_time
            return ProcessSample(
                pid: pid, name: Self.name(pid), cpuTime: ticks * UInt64(timebase.numer) / UInt64(max(1, timebase.denom)),
                memory: Int64(usage.ri_phys_footprint)
            )
        }
    }

    private static func usage(_ pid: Int32) -> rusage_info_v2? {
        var info = rusage_info_v2()
        let result = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(pid, RUSAGE_INFO_V2, $0) }
        }
        return result == 0 ? info : nil
    }

    private static func name(_ pid: Int32) -> String {
        var buffer = [CChar](repeating: 0, count: 256)
        let length = proc_name(pid, &buffer, UInt32(buffer.count))
        guard length > 0 else { return "\(pid)" }
        return String(bytes: buffer.prefix(Int(length)).map { UInt8(bitPattern: $0) }, encoding: .utf8) ?? "\(pid)"
    }

    private static func timebase() -> mach_timebase_info_data_t {
        var info = mach_timebase_info_data_t()
        mach_timebase_info(&info)
        return info
    }
}
