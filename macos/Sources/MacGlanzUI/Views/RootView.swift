// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import AppKit
import SwiftUI

/// The main window: sidebar + detail (REQ-UI-01/02), onboarding and confirmations.
public struct RootView: View {
    @Environment(AppModel.self) private var model
    @AppStorage("didShowOnboarding") private var didShowOnboarding = false
    @State private var showsOnboarding = false

    public init() {}

    public var body: some View {
        HStack(spacing: 0) {
            SidebarView()
                // Wide enough for the longest section name in any of the languages.
                .frame(minWidth: 250, idealWidth: 250, maxWidth: 300)
            Divider()
            DetailView()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(minWidth: 820, minHeight: 560)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                if model.session.isScanning {
                    Button(loc("Stop Scan"), systemImage: "stop.fill") {
                        model.smartScan.stopScan()
                    }
                    .buttonStyle(.glassProminent)
                } else {
                    Button(loc("Scan"), systemImage: "magnifyingglass") {
                        model.smartScan.startScan()
                    }
                    .buttonStyle(.glassProminent)
                    .help(loc("Run Smart Scan (⌘R)"))
                }
            }
        }
        .confirmationDialog(
            model.pendingConfirmation?.title ?? "",
            isPresented: confirmationShown,
            titleVisibility: .visible,
            presenting: model.pendingConfirmation
        ) { pending in
            Button(pending.confirmTitle, role: pending.isDestructive ? .destructive : nil) {
                model.confirm(pending)
            }
            Button(loc("Cancel"), role: .cancel) {
                model.cancelConfirmation()
            }
        } message: { pending in
            Text(pending.message)
        }
        .sheet(isPresented: $showsOnboarding) {
            OnboardingSheet {
                didShowOnboarding = true
                showsOnboarding = false
            }
        }
        .onAppear {
            if !didShowOnboarding { showsOnboarding = true }
            // SPEC-013: the schedule's timer runs while the window or the menu bar item does.
            model.scheduler.startSchedule()
            model.trash.startActivationWatcher()
            Task { await model.disk.refreshDiskUsage() }
        }
        .task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(30))
                await model.disk.refreshDiskUsage()
                model.trash.recheckWhileInUse(appIsActive: NSApp.isActive)
            }
        }
    }

    private var confirmationShown: Binding<Bool> {
        Binding(
            get: { model.pendingConfirmation != nil },
            set: { if !$0 { model.cancelConfirmation() } }
        )
    }
}

struct SidebarView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var navigation = model.navigation
        List(selection: $navigation.selection) {
            ForEach(EditionFeatures().sidebarGroups) { group in
                Section(group.title) {
                    ForEach(AppSection.visible().filter { $0.group == group }) { section in
                        Button {
                            model.navigation.select(section)
                        } label: {
                            Label(section.title, systemImage: section.symbol)
                                .badge(model.badge(for: section).map { Text($0) })
                        }
                        .buttonStyle(.plain)
                        .tag(section)
                    }
                }
            }
        }
        .listStyle(.sidebar)
        .safeAreaInset(edge: .bottom) {
            DiskUsageFooter()
                .padding(12)
        }
    }
}

/// "Macintosh HD — N available of 512 GB" at the bottom of the sidebar.
struct DiskUsageFooter: View {
    @Environment(DiskUsageModel.self) private var disk

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("Macintosh HD", systemImage: "internaldrive")
                .font(.caption.weight(.semibold))
            if disk.isKnown {
                ProgressView(value: Double(disk.usedSpace), total: Double(disk.diskCapacity))
                    .progressViewStyle(.linear)
                Text(loc("\(disk.freeSpace.byteString) available of \(disk.diskCapacity.byteString)"))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(12)
        .background(.fill.quaternary, in: .rect(cornerRadius: 14, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

struct DetailView: View {
    @Environment(Navigation.self) private var navigation
    @Environment(FoldersModel.self) private var folders

    private var section: AppSection { navigation.selection ?? .smartScan }

    var body: some View {
        Group {
            if folders.needsFolderChoice && section != .settings {
                FolderWelcomeView()
            } else {
                sectionView
            }
        }
        .id(section)
        .navigationTitle(section.title)
    }

    @ViewBuilder private var sectionView: some View {
        Group {
            switch section {
            case .smartScan: SmartScanView()
            case .cleanup: CleanupView()
            case .storage: StorageView()
            case .cloud: CloudStorageView()
            case .applications: ApplicationsView()
            case .history: HistoryScreen()
            case .changes: ChangesView()
            case .settings: SettingsView()
            case .performance: PerformanceView()
            case .privacy: PrivacyView()
            }
        }
    }
}
