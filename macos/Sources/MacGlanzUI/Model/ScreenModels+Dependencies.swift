// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore

extension SettingsModel.Dependencies {
    init(_ services: AppServices) {
        self.init(
            preferences: services.settings.preferences, managedSettings: services.settings.managedSettings,
            relauncher: services.settings.relauncher,
            agentLoginItem: services.settings.agentLoginItem, ignoreStore: services.cleaning.ignoreStore,
            rulePlugins: services.settings.rulePlugins,
            ruleCount: services.cleaning.junkRules.all.count, homeDirectory: services.homeDirectory
        )
    }
}

extension ScheduleModel.Dependencies {
    init(_ services: AppServices) {
        self.init(
            preferences: services.settings.preferences, managedSettings: services.settings.managedSettings,
            power: services.automation.power,
            notifier: services.automation.notifier, clock: services.clock, diskIndex: services.storage.diskIndex,
            restrictions: services.cleaning.restrictions, rules: services.cleaning.junkRules, activity: services.automation.activity
        )
    }
}

extension MenuBarModel.Dependencies {
    init(_ services: AppServices) {
        self.init(cpuLoad: services.performance.cpuLoad, networkActivity: services.performance.networkActivity)
    }
}

extension PrivacyModel.Dependencies {
    init(_ services: AppServices) {
        self.init(
            browserData: services.privacy.browserData, runningApps: services.applications.runningApps,
            recentItems: services.privacy.recentItems,
            permissions: services.privacy.permissions
        )
    }
}

extension PerformanceModel.Dependencies {
    init(_ services: AppServices) {
        self.init(
            health: services.performance.health, maintenance: services.performance.maintenance, clipboard: services.performance.clipboard,
            processes: services.performance.processes, appQuitter: services.performance.appQuitter
        )
    }
}

extension CloudModel.Dependencies {
    init(_ services: AppServices, edition: EditionFeatures = EditionFeatures()) {
        self.init(
            analyzer: services.storage.cloudAnalyzer,
            evictor: edition.evictsCloudDownloads ? services.storage.cloudEvictor : nil,
            homeDirectory: services.homeDirectory
        )
    }
}

extension SimilarPhotosModel.Dependencies {
    init(_ services: AppServices, chosenFolders: @escaping @MainActor () -> [URL]) {
        self.init(
            finder: services.storage.similarPhotoFinder, chosenFolders: chosenFolders,
            preferences: services.storage.folderGrants == nil ? services.settings.preferences : nil,
            homeDirectory: services.homeDirectory
        )
    }
}

extension DuplicatesModel.Dependencies {
    init(_ services: AppServices, chosenFolders: @escaping @MainActor () -> [URL]) {
        self.init(finder: services.storage.duplicateFinder, chosenFolders: chosenFolders, filePresenter: services.filePresenter)
    }
}

extension SpaceMapModel.Dependencies {
    init(_ services: AppServices) {
        self.init(
            builder: services.storage.spaceMapBuilder, volumes: services.storage.volumes, grants: services.storage.folderGrants,
            homeDirectory: services.homeDirectory, filePresenter: services.filePresenter, ignoreStore: services.cleaning.ignoreStore
        )
    }
}

extension ApplicationsModel.Dependencies {
    init(_ services: AppServices) {
        self.init(
            appIndex: services.applications.appIndex, leftoverLocator: services.applications.leftoverLocator,
            runningApps: services.applications.runningApps, clock: services.clock
        )
    }
}

extension OrphansModel.Dependencies {
    init(_ services: AppServices) {
        self.init(orphanFinder: services.applications.orphanFinder)
    }
}

extension LoginItemsModel.Dependencies {
    init(_ services: AppServices) {
        self.init(
            loginItems: services.applications.loginItems, loginItemSettings: services.applications.loginItemSettings,
            filePresenter: services.filePresenter
        )
    }
}

extension DiskUsageModel.Dependencies {
    init(_ services: AppServices) {
        self.init(health: services.performance.health, diskIndex: services.storage.diskIndex, homeDirectory: services.homeDirectory)
    }
}

extension ActivityModel.Dependencies {
    init(_ services: AppServices) {
        self.init(
            audit: services.records.audit, renderer: services.records.auditRenderer, appVersion: services.records.appVersion,
            rules: services.cleaning.junkRules, clock: services.clock
        )
    }
}

extension AgentRequestsModel.Dependencies {
    init(_ services: AppServices) {
        self.init(
            approvals: services.automation.approvals, policies: services.automation.policies,
            helper: services.settings.agentLoginItem, notifier: services.automation.notifier, clock: services.clock
        )
    }
}

extension TrashModel.Dependencies {
    init(_ services: AppServices) {
        self.init(inspector: services.cleaning.trashInspector, opener: services.cleaning.trashOpener)
    }
}

extension HistoryModel.Dependencies {
    init(_ services: AppServices) {
        self.init(history: services.cleaning.history, cleaner: services.cleaning.cleaner)
    }
}

extension DiskHistoryModel.Dependencies {
    init(_ services: AppServices, edition: EditionFeatures = EditionFeatures()) {
        self.init(
            store: edition.tracksDiskChanges ? services.records.snapshotStore : nil,
            capturer: edition.tracksDiskChanges ? services.records.snapshotCapturer : nil,
            homeDirectory: services.homeDirectory, clock: services.clock
        )
    }
}

extension AppModel.Dependencies {
    init(_ services: AppServices) {
        self.init(
            cleaner: services.cleaning.cleaner,
            ignoreStore: services.cleaning.ignoreStore
        )
    }
}

extension CleanupModel.Dependencies {
    init(_ services: AppServices) {
        self.init(rules: services.cleaning.junkRules, homeDirectory: services.homeDirectory)
    }
}

extension LargeFilesModel.Dependencies {
    init(_ services: AppServices) {
        self.init(
            clock: services.clock, homeDirectory: services.homeDirectory, filePresenter: services.filePresenter,
            ignoreStore: services.cleaning.ignoreStore
        )
    }
}

extension ShredderModel.Dependencies {
    init(_ services: AppServices, allowsShredding: @escaping @MainActor () -> Bool) {
        self.init(shredder: services.cleaning.shredder, homeDirectory: services.homeDirectory, allowsShredding: allowsShredding)
    }
}

extension ScanModel.Dependencies {
    init(_ services: AppServices) {
        self.init(scanner: services.cleaning.smartScanner)
    }
}

extension PathsModel.Dependencies {
    init(_ services: AppServices) {
        self.init(homeDirectory: services.homeDirectory, filePresenter: services.filePresenter)
    }
}
