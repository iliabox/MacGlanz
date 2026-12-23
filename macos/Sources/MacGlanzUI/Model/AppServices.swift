// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore

/// The real modules behind the UI, by topic, built by the composition root (docs/05 §3).
/// Screens never see this: each gets its own `Dependencies` (SPEC-024 REQ-SOL-06).
public struct AppServices: Sendable {
    public let cleaning: CleaningModules
    public let storage: StorageModules
    public let applications: ApplicationModules
    public let performance: PerformanceModules
    public let privacy: PrivacyModules
    public let settings: SettingsModules
    public let automation: AutomationModules
    public let records: RecordModules
    /// Paths inside it are shown with `~`.
    public let homeDirectory: URL
    /// The clock that decides which files count as old.
    public let clock: any Clock
    /// Reveal in Finder and Quick Look.
    public let filePresenter: any FilePresenting

    public init(
        cleaning: CleaningModules, storage: StorageModules, applications: ApplicationModules, performance: PerformanceModules,
        privacy: PrivacyModules, settings: SettingsModules, automation: AutomationModules, records: RecordModules,
        homeDirectory: URL, clock: any Clock = SystemClock(), filePresenter: any FilePresenting
    ) {
        self.cleaning = cleaning
        self.storage = storage
        self.applications = applications
        self.performance = performance
        self.privacy = privacy
        self.settings = settings
        self.automation = automation
        self.records = records
        self.homeDirectory = homeDirectory
        self.clock = clock
        self.filePresenter = filePresenter
    }
}
