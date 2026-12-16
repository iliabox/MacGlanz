// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import IOKit.ps
import MacGlanzCore

/// On battery or in Low Power Mode, scheduled runs wait (SPEC-013 REQ-AUT-05). Read only.
public struct SystemPowerState: PowerStateReading {
    public init() {}

    public var shouldSaveEnergy: Bool {
        if ProcessInfo.processInfo.isLowPowerModeEnabled { return true }
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let source = IOPSGetProvidingPowerSourceType(info)?.takeUnretainedValue() as String?
        else { return false }
        return source == kIOPSBatteryPowerValue
    }
}
