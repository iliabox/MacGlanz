// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore
import ServiceManagement

/// The agent's start-at-login registration (SPEC-010 REQ-MBA-05): `SMAppService` only, and only
/// when the user turned the switch on — the app never registers itself silently.
public struct SMAppServiceRegistrar: AgentLoginItemControlling {
    public init() {}

    public var isRegistered: Bool {
        SMAppService.mainApp.status == .enabled
    }

    public func setRegistered(_ registered: Bool) throws {
        if registered {
            try SMAppService.mainApp.register()
        } else {
            try? SMAppService.mainApp.unregister()
        }
    }
}
