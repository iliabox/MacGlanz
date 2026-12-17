// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore
import ServiceManagement

/// The agent's start-at-login registration (SPEC-010 REQ-MBA-05): `SMAppService` only, and only
/// when the user turned the switch on — the app never registers itself silently. macOS reads the
/// launchd job from the app bundle (`Contents/Library/LaunchAgents`) and starts the agent at once
/// and at every login.
struct SMAppServiceRegistrar: AgentLoginItemControlling {
    private let plistName: String

    /// Nil when the app has no agent inside: a `swift run` binary or the Mac App Store edition.
    init?(bundle: Bundle = .main, names: any AgentServiceNameProviding = AppAgentServiceNameProvider()) {
        plistName = names.serviceName + ".plist"
        let job = bundle.bundleURL.appending(path: "Contents/Library/LaunchAgents/\(plistName)")
        guard FileManager.default.fileExists(atPath: job.path) else { return nil }
    }

    private var service: SMAppService { .agent(plistName: plistName) }

    var isRegistered: Bool { service.status == .enabled }

    func setRegistered(_ registered: Bool) throws {
        let service = service
        if registered {
            // Registering an item that waits for approval throws; its status says what is missing.
            do { try service.register() } catch where service.status == .requiresApproval {}
            if service.status == .requiresApproval { throw AgentLoginItemError.needsApproval }
        } else if service.status == .enabled || service.status == .requiresApproval {
            try service.unregister()
        }
    }
}
