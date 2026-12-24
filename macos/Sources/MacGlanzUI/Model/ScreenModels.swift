// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore

/// Builds every screen's model, each with only what it uses (SPEC-024 REQ-SOL-06). Without
/// services (previews) the models have no dependencies and do nothing.
@MainActor
struct ScreenModels {
    let session: CleanSession
    let cleanup: CleanupModel
    let smartScan: ScanModel
    let navigation = Navigation()
    let paths: PathsModel
    let largeFiles: LargeFilesModel
    let shredder: ShredderModel
    let folders: FoldersModel
    let settings: SettingsModel
    let scheduler: ScheduleModel
    let menuBar: MenuBarModel
    let privacy: PrivacyModel
    let performance: PerformanceModel
    let cloud: CloudModel
    let similarPhotos: SimilarPhotosModel
    let duplicates: DuplicatesModel
    let storageMap: SpaceMapModel
    let applications: ApplicationsModel
    let orphans: OrphansModel
    let loginItems: LoginItemsModel
    let disk: DiskUsageModel
    let activityLog: ActivityModel
    let agentRequests: AgentRequestsModel
    let trash: TrashModel
    let pastCleans: HistoryModel
    let diskHistory: DiskHistoryModel

    init(
        services: AppServices?, junk: [JunkCategory], sampleFiles: [LargeFile], sampleApps: [InstalledApp],
        storage: [StorageSegment], capacity: Int64
    ) {
        let events = EventLog(audit: services?.records.audit, clock: services?.clock ?? SystemClock())
        let session = CleanSession(cleaner: services?.cleaning.cleaner, isDryRun: services?.settings.preferences.dryRun ?? false)
        let folders = FoldersModel(grants: services?.storage.folderGrants)
        let chosen: @MainActor () -> [URL] = { folders.chosenFolders }
        self.session = session
        self.folders = folders
        let settings = SettingsModel(session: session, events: events, services.map { .init($0) })
        self.settings = settings
        cleanup = CleanupModel(session: session, junk: junk, services.map { .init($0) })
        let largeFiles = LargeFilesModel(session: session, samples: sampleFiles, services.map { .init($0) })
        self.largeFiles = largeFiles
        shredder = ShredderModel(session: session, events: events, files: largeFiles, services.map {
            .init($0, allowsShredding: { settings.allowsShredding })
        })
        scheduler = ScheduleModel(session: session, events: events, services.map { .init($0) })
        menuBar = MenuBarModel(services.map { .init($0) })
        privacy = PrivacyModel(session: session, events: events, services.map { .init($0) })
        performance = PerformanceModel(session: session, events: events, services.map { .init($0) })
        cloud = CloudModel(events: events, services.map { .init($0) })
        similarPhotos = SimilarPhotosModel(session: session, services.map { .init($0, chosenFolders: chosen) })
        duplicates = DuplicatesModel(session: session, services.map { .init($0, chosenFolders: chosen) })
        storageMap = SpaceMapModel(session: session, services.map { .init($0) })
        applications = ApplicationsModel(session: session, events: events, samples: sampleApps, services.map { .init($0) })
        orphans = OrphansModel(session: session, services.map { .init($0) })
        loginItems = LoginItemsModel(services.map { .init($0) })
        disk = DiskUsageModel(storage: storage, capacity: capacity, services.map { .init($0) })
        activityLog = ActivityModel(services.map { .init($0) })
        let trash = TrashModel(services.map { .init($0) })
        self.trash = trash
        pastCleans = HistoryModel(session: session, trash: trash, services.map { .init($0) })
        diskHistory = DiskHistoryModel(events: events, services.map { .init($0) })
        agentRequests = AgentRequestsModel(events: events, services.map { .init($0) })
        paths = PathsModel(services.map { .init($0) })
        smartScan = ScanModel(
            session: session, events: events,
            screens: .init(
                cleanup: cleanup, largeFiles: largeFiles, applications: applications,
                disk: disk, trash: trash, diskHistory: diskHistory
            ),
            services.map { .init($0) }
        )
    }
}
