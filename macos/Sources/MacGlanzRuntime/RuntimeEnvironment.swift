// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore

/// What differs between the programs that build an `Engine` (SPEC-024 §6).
public struct RuntimeEnvironment: Sendable {
    public let homeDirectory: URL
    /// History, audit log, ignore list and the other local stores; tests pass a temporary folder.
    public let supportDirectory: URL
    public let managedConfigFile: URL
    /// What a profile or `defaults write` pins; tests pass their own.
    public let managedPreferences: any ManagedPreferenceSource
    /// The App Store edition scans only the folders the person chose.
    public let chosenRoots: (@Sendable () -> [URL])?
    public let ruleLoading: Engine.RuleLoading
    /// Old audit events are cut at start when set; only the app does it.
    public let auditRetention: TimeInterval?

    public init(
        homeDirectory: URL,
        supportDirectory: URL = RuntimeEnvironment.defaultSupportDirectory(),
        managedConfigFile: URL = ManagedConfig.defaultFileLocation(),
        managedPreferences: any ManagedPreferenceSource = SystemManagedPreferences(),
        chosenRoots: (@Sendable () -> [URL])? = nil,
        ruleLoading: Engine.RuleLoading = .perRequest,
        auditRetention: TimeInterval? = nil
    ) {
        self.homeDirectory = homeDirectory
        self.supportDirectory = supportDirectory
        self.managedConfigFile = managedConfigFile
        self.managedPreferences = managedPreferences
        self.chosenRoots = chosenRoots
        self.ruleLoading = ruleLoading
        self.auditRetention = auditRetention
    }

    /// `~/Library/Application Support/<bundle id>`.
    public static func defaultSupportDirectory() -> URL {
        URL.applicationSupportDirectory.appending(component: AppConstants.bundleID, directoryHint: .isDirectory)
    }
}
