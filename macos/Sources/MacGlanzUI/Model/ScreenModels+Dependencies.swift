// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore

extension SettingsModel.Dependencies {
    init(_ services: AppServices) {
        self.init(
            preferences: services.preferences, managedSettings: services.managedSettings, relauncher: services.relauncher,
            agentLoginItem: services.agentLoginItem, ignoreStore: services.ignoreStore, rulePlugins: services.rulePlugins,
            ruleCount: services.junkRules.all.count, homeDirectory: services.homeDirectory
        )
    }
}

extension ScheduleModel.Dependencies {
    init(_ services: AppServices) {
        self.init(
            preferences: services.preferences, managedSettings: services.managedSettings, power: services.power,
            notifier: services.notifier, clock: services.clock, diskIndex: services.diskIndex,
            restrictions: services.restrictions, rules: services.junkRules
        )
    }
}

extension MenuBarModel.Dependencies {
    init(_ services: AppServices) {
        self.init(cpuLoad: services.cpuLoad, networkActivity: services.networkActivity)
    }
}

extension PrivacyModel.Dependencies {
    init(_ services: AppServices) {
        self.init(
            browserData: services.browserData, runningApps: services.runningApps, recentItems: services.recentItems,
            permissions: services.permissions
        )
    }
}

extension PerformanceModel.Dependencies {
    init(_ services: AppServices) {
        self.init(
            health: services.health, maintenance: services.maintenance, clipboard: services.clipboard,
            processes: services.processes, appQuitter: services.appQuitter
        )
    }
}

extension CloudModel.Dependencies {
    init(_ services: AppServices) {
        self.init(analyzer: services.cloudAnalyzer, evictor: services.cloudEvictor, homeDirectory: services.homeDirectory)
    }
}

extension SimilarPhotosModel.Dependencies {
    init(_ services: AppServices, chosenFolders: @escaping @MainActor () -> [URL]) {
        self.init(finder: services.similarPhotoFinder, chosenFolders: chosenFolders)
    }
}

extension DuplicatesModel.Dependencies {
    init(_ services: AppServices, chosenFolders: @escaping @MainActor () -> [URL]) {
        self.init(finder: services.duplicateFinder, chosenFolders: chosenFolders, filePresenter: services.filePresenter)
    }
}

extension SpaceMapModel.Dependencies {
    init(_ services: AppServices) {
        self.init(
            builder: services.spaceMapBuilder, volumes: services.volumes, grants: services.folderGrants,
            homeDirectory: services.homeDirectory, filePresenter: services.filePresenter, ignoreStore: services.ignoreStore
        )
    }
}

extension ApplicationsModel.Dependencies {
    init(_ services: AppServices) {
        self.init(
            appIndex: services.appIndex, leftoverLocator: services.leftoverLocator, runningApps: services.runningApps,
            orphanFinder: services.orphanFinder, loginItems: services.loginItems,
            loginItemSettings: services.loginItemSettings, filePresenter: services.filePresenter, clock: services.clock
        )
    }
}

extension ActivityModel.Dependencies {
    init(_ services: AppServices) {
        self.init(
            audit: services.audit, renderer: services.auditRenderer, appVersion: services.appVersion,
            rules: services.junkRules, clock: services.clock
        )
    }
}

extension AgentRequestsModel.Dependencies {
    init(_ services: AppServices) {
        self.init(approvals: services.approvals, notifier: services.notifier, clock: services.clock)
    }
}

extension TrashModel.Dependencies {
    init(_ services: AppServices) {
        self.init(inspector: services.trashInspector, opener: services.trashOpener)
    }
}

extension HistoryModel.Dependencies {
    init(_ services: AppServices) {
        self.init(history: services.history, cleaner: services.cleaner)
    }
}

extension DiskHistoryModel.Dependencies {
    init(_ services: AppServices) {
        self.init(
            store: services.snapshotStore, capturer: services.snapshotCapturer, homeDirectory: services.homeDirectory,
            clock: services.clock
        )
    }
}

extension AppModel.Dependencies {
    init(_ services: AppServices) {
        self.init(
            scanner: services.smartScanner, cleaner: services.cleaner, health: services.health,
            diskIndex: services.diskIndex, ignoreStore: services.ignoreStore, filePresenter: services.filePresenter,
            homeDirectory: services.homeDirectory
        )
    }
}

extension CleanupModel.Dependencies {
    init(_ services: AppServices) {
        self.init(rules: services.junkRules, homeDirectory: services.homeDirectory)
    }
}

extension LargeFilesModel.Dependencies {
    init(_ services: AppServices, allowsShredding: @escaping @MainActor () -> Bool) {
        self.init(
            clock: services.clock, homeDirectory: services.homeDirectory, filePresenter: services.filePresenter,
            ignoreStore: services.ignoreStore, shredder: services.shredder, allowsShredding: allowsShredding
        )
    }
}
