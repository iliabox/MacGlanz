// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Darwin
import Foundation
import IOKit
import MacGlanzCore

/// The real readings: the startup volume, the kernel's VM statistics and the AppleSmartBattery
/// service. Read only, nothing is changed.
public struct SystemReadings: SystemReading, PurgeableSpaceReading {
    public init() {}

    public func osVersion() -> String {
        let version = ProcessInfo.processInfo.operatingSystemVersion
        return "\(version.majorVersion).\(version.minorVersion).\(version.patchVersion)"
    }

    public func diskCapacity() -> DiskCapacity? {
        let keys: Set<URLResourceKey> = [.volumeTotalCapacityKey, .volumeAvailableCapacityForImportantUsageKey]
        guard let values = try? URL(filePath: "/").resourceValues(forKeys: keys),
              let total = values.volumeTotalCapacity,
              let available = values.volumeAvailableCapacityForImportantUsage
        else { return nil }
        return DiskCapacity(total: Int64(total), available: available)
    }

    /// Space macOS can free by itself (caches, local snapshots): available for important use
    /// minus plainly free.
    public func purgeableBytes() -> Int64? {
        let keys: Set<URLResourceKey> = [.volumeAvailableCapacityKey, .volumeAvailableCapacityForImportantUsageKey]
        guard let values = try? URL(filePath: "/").resourceValues(forKeys: keys),
              let free = values.volumeAvailableCapacity, let important = values.volumeAvailableCapacityForImportantUsage
        else { return nil }
        return max(0, important - Int64(free))
    }

    public func memoryReading() -> RawMemory? {
        var stats = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &stats) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return nil }
        // App memory as Activity Monitor counts it: anonymous pages that are not purgeable.
        let appPages = Int64(stats.internal_page_count) - Int64(stats.purgeable_count)
        return RawMemory(
            total: Int64(ProcessInfo.processInfo.physicalMemory), pageSize: Int64(getpagesize()),
            appPages: max(0, appPages), wiredPages: Int64(stats.wire_count),
            compressedPages: Int64(stats.compressor_page_count), pressureLevel: pressureLevel()
        )
    }

    /// SMART data of the first block-storage driver that reports it, if any (REQ-PRF-01).
    public func smartReading() -> DiskSmartStatus? {
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOBlockStorageDriver"), &iterator) == KERN_SUCCESS
        else { return nil }
        defer { IOObjectRelease(iterator) }
        while true {
            let service = IOIteratorNext(iterator)
            guard service != 0 else { return nil }
            defer { IOObjectRelease(service) }
            var properties: Unmanaged<CFMutableDictionary>?
            guard IORegistryEntryCreateCFProperties(service, &properties, kCFAllocatorDefault, 0) == KERN_SUCCESS,
                  let info = properties?.takeRetainedValue(),
                  let smart = Self.smart(fromProperties: info)
            else { continue }
            return smart
        }
    }

    /// Parses the `SMART Information` dictionary of an IOBlockStorageDriver's properties.
    /// Split from `smartReading()` so the CF access is covered by tests without the IOKit service.
    static func smart(fromProperties info: CFDictionary) -> DiskSmartStatus? {
        func string(_ key: String, in dict: CFDictionary) -> String? {
            let cfKey = key as CFString
            guard let raw = CFDictionaryGetValue(dict, Unmanaged.passUnretained(cfKey).toOpaque()),
                  CFGetTypeID(unsafeBitCast(raw, to: CFTypeRef.self)) == CFStringGetTypeID()
            else { return nil }
            return unsafeBitCast(raw, to: CFString.self) as String
        }
        let infoKey = "SMART Information" as CFString
        guard let rawInfo = CFDictionaryGetValue(info, Unmanaged.passUnretained(infoKey).toOpaque()),
              CFGetTypeID(unsafeBitCast(rawInfo, to: CFTypeRef.self)) == CFDictionaryGetTypeID()
        else { return nil }
        let information = unsafeBitCast(rawInfo, to: CFDictionary.self)
        guard let health = string("Overall Health", in: information) else { return nil }
        return DiskSmartStatus(health: health)
    }

    public func batteryReading() -> RawBattery? {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSmartBattery"))
        guard service != 0 else { return nil }
        defer { IOObjectRelease(service) }
        var properties: Unmanaged<CFMutableDictionary>?
        guard IORegistryEntryCreateCFProperties(service, &properties, kCFAllocatorDefault, 0) == KERN_SUCCESS,
              let info = properties?.takeRetainedValue()
        else { return nil }
        return Self.battery(fromProperties: info)
    }

    /// Parses the AppleSmartBattery registry properties. Split from `batteryReading()` so the CF
    /// access is covered by tests without the IOKit service.
    static func battery(fromProperties info: CFDictionary) -> RawBattery? {
        // Typed CF getters: the registry dictionary holds CFNumbers and CFBooleans, read as such
        // instead of casting through `Any`. CFDictionaryGetValue speaks UnsafeRawPointer in Swift;
        // the bridged CFString key is bound to a local so it stays alive across the call — an inline
        // `key as CFString` temporary can be released before the dictionary dereferences the key.
        func int(_ key: String) -> Int? {
            let cfKey = key as CFString
            guard let raw = CFDictionaryGetValue(info, Unmanaged.passUnretained(cfKey).toOpaque()),
                  CFGetTypeID(unsafeBitCast(raw, to: CFTypeRef.self)) == CFNumberGetTypeID()
            else { return nil }
            var result = Int(0)
            return CFNumberGetValue(unsafeBitCast(raw, to: CFNumber.self), .sInt32Type, &result) ? result : nil
        }
        func bool(_ key: String) -> Bool? {
            let cfKey = key as CFString
            guard let raw = CFDictionaryGetValue(info, Unmanaged.passUnretained(cfKey).toOpaque()),
                  CFGetTypeID(unsafeBitCast(raw, to: CFTypeRef.self)) == CFBooleanGetTypeID()
            else { return nil }
            return CFBooleanGetValue(unsafeBitCast(raw, to: CFBoolean.self))
        }
        guard let current = int("CurrentCapacity"), let max = int("MaxCapacity") else { return nil }
        return RawBattery(
            currentCapacity: current, maxCapacity: max, designCapacity: int("DesignCapacity") ?? 0,
            rawMaxCapacity: int("AppleRawMaxCapacity"), cycleCount: int("CycleCount"),
            isCharging: bool("IsCharging") ?? false
        )
    }

    private func pressureLevel() -> Int32 {
        var level: Int32 = 0
        var size = MemoryLayout<Int32>.size
        guard sysctlbyname("kern.memorystatus_vm_pressure_level", &level, &size, nil, 0) == 0 else { return 0 }
        return level
    }
}
