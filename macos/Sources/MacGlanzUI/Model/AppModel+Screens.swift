// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation

/// The screens' models by name, and what every screen reads of the shared session.
extension AppModel {
    public var session: CleanSession { screens.session }
    public var cleanup: CleanupModel { screens.cleanup }
    public var largeFiles: LargeFilesModel { screens.largeFiles }
    public var storageMap: SpaceMapModel { screens.storageMap }
    public var duplicates: DuplicatesModel { screens.duplicates }
    public var similarPhotos: SimilarPhotosModel { screens.similarPhotos }
    public var applications: ApplicationsModel { screens.applications }
    public var privacy: PrivacyModel { screens.privacy }
    public var performance: PerformanceModel { screens.performance }
    public var cloud: CloudModel { screens.cloud }
    public var pastCleans: HistoryModel { screens.pastCleans }
    public var diskHistory: DiskHistoryModel { screens.diskHistory }
    public var trash: TrashModel { screens.trash }
    public var activityLog: ActivityModel { screens.activityLog }
    public var agentRequests: AgentRequestsModel { screens.agentRequests }
    public var settings: SettingsModel { screens.settings }
    public var folders: FoldersModel { screens.folders }
    public var scheduler: ScheduleModel { screens.scheduler }
    public var menuBar: MenuBarModel { screens.menuBar }

    public var shredder: ShredderModel { screens.shredder }
    public var orphans: OrphansModel { screens.orphans }
    public var loginItems: LoginItemsModel { screens.loginItems }
    public var disk: DiskUsageModel { screens.disk }

    public var smartScan: ScanModel { screens.smartScan }
    public var navigation: Navigation { screens.navigation }
    public var paths: PathsModel { screens.paths }

    public var cleanPhase: CleanPhase { session.phase }

    public var pendingConfirmation: PendingConfirmation? {
        get { session.pendingConfirmation }
        set { session.pendingConfirmation = newValue }
    }

    /// Set in Settings; the screens show Check instead of Clean while it is on.
    public var isDryRun: Bool { session.isDryRun }

    public var scanWarnings: [String] { session.warnings }

    public var isCleaning: Bool { session.isCleaning }
}
