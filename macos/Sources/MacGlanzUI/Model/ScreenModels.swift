// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import MacGlanzCore

/// Builds every screen's model from the services, each with only what it uses (SPEC-024
/// REQ-SOL-06). Without services (previews) the models have no dependencies and do nothing.
@MainActor
struct ScreenModels {
    let session: CleanSession
    let privacy: PrivacyModel
    let performance: PerformanceModel
    let cloud: CloudModel
    let similarPhotos: SimilarPhotosModel
    let duplicates: DuplicatesModel
    let storageMap: SpaceMapModel
    let applications: ApplicationsModel
    let activityLog: ActivityModel
    let agentRequests: AgentRequestsModel

    init(services: AppServices?, sampleApps: [InstalledApp]) {
        let events = EventLog(audit: services?.audit, clock: services?.clock ?? SystemClock())
        let session = CleanSession(cleaner: services?.cleaner, isDryRun: services?.preferences.dryRun ?? false)
        self.session = session
        privacy = PrivacyModel(session: session, events: events, services.map {
            PrivacyModel.Dependencies(
                browserData: $0.browserData, runningApps: $0.runningApps, recentItems: $0.recentItems, permissions: $0.permissions
            )
        })
        performance = PerformanceModel(session: session, events: events, services.map {
            PerformanceModel.Dependencies(
                health: $0.health, maintenance: $0.maintenance, clipboard: $0.clipboard, processes: $0.processes,
                appQuitter: $0.appQuitter
            )
        })
        cloud = CloudModel(events: events, services.map {
            CloudModel.Dependencies(analyzer: $0.cloudAnalyzer, evictor: $0.cloudEvictor, homeDirectory: $0.homeDirectory)
        })
        similarPhotos = SimilarPhotosModel(session: session, services.map {
            SimilarPhotosModel.Dependencies(finder: $0.similarPhotoFinder, grants: $0.folderGrants)
        })
        duplicates = DuplicatesModel(session: session, services.map {
            DuplicatesModel.Dependencies(finder: $0.duplicateFinder, grants: $0.folderGrants, filePresenter: $0.filePresenter)
        })
        storageMap = SpaceMapModel(session: session, services.map {
            SpaceMapModel.Dependencies(
                builder: $0.spaceMapBuilder, volumes: $0.volumes, grants: $0.folderGrants,
                homeDirectory: $0.homeDirectory, filePresenter: $0.filePresenter, ignoreStore: $0.ignoreStore
            )
        })
        applications = ApplicationsModel(session: session, events: events, samples: sampleApps, services.map {
            ApplicationsModel.Dependencies(
                appIndex: $0.appIndex, leftoverLocator: $0.leftoverLocator, runningApps: $0.runningApps,
                orphanFinder: $0.orphanFinder, loginItems: $0.loginItems, loginItemSettings: $0.loginItemSettings,
                filePresenter: $0.filePresenter, clock: $0.clock
            )
        })
        agentRequests = AgentRequestsModel(events: events, services.map {
            AgentRequestsModel.Dependencies(approvals: $0.approvals, notifier: $0.notifier, clock: $0.clock)
        })
        activityLog = ActivityModel(services.map {
            ActivityModel.Dependencies(
                audit: $0.audit, renderer: $0.auditRenderer, appVersion: $0.appVersion, rules: $0.junkRules, clock: $0.clock
            )
        })
    }
}
