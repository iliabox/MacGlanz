// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import MacGlanzCore
import SwiftUI

/// Modules without a designed screen yet.
struct ModulePlaceholderView: View {
    let section: AppSection

    var body: some View {
        ContentUnavailableView {
            Label(section.title, systemImage: section.symbol)
        } description: {
            Text(section.placeholderText)
        }
    }
}

/// Settings (sidebar entry and ⌘,). The scanning and notification toggles are stored but have
/// no effect yet (SPEC-013); language, dry-run and the ignore list are real (docs/04 v0.1,
/// REQ-SAF-03/04).
public struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @AppStorage("scanAtLaunch") private var scanAtLaunch = false
    @AppStorage("notifyWhenDone") private var notifyWhenDone = true
    @AppStorage("includeBrowserCaches") private var includeBrowserCaches = false

    public init() {}

    private var shredderExplanation: String {
        loc("Adds Shred… to a large file’s menu: it deletes without the Trash. On SSDs it cannot guarantee the data is gone.")
    }

    private var menuBarExplanation: String {
        loc("Processor, memory, free space, battery and Trash at a glance. MacGlanz keeps running there when its window closes.")
    }

    public var body: some View {
        Form {
            languageSection
            Section(loc("Scanning")) {
                Toggle(loc("Scan automatically at launch"), isOn: $scanAtLaunch)
                Toggle(loc("Include browser caches"), isOn: $includeBrowserCaches)
            }
            Section(loc("Notifications")) {
                Toggle(loc("Notify me when a scan finishes"), isOn: $notifyWhenDone)
            }
            if model.folders.hasFolderGrants { FolderSettingsSection() }
            Section(loc("Safety")) {
                Toggle(isOn: Binding(get: { model.isDryRun }, set: { model.settings.setDryRun($0) })) {
                    Text(loc("Only show what would be cleaned"))
                    Text(loc("Clean becomes Check: it shows what would go to the Trash and moves nothing."))
                }
                .disabled(model.settings.isSettingManaged(.dryRun))
                managedNote(.dryRun)
                LabeledContent(loc("Cleaned files go to")) {
                    Text(loc("Trash"))
                }
                Toggle(isOn: Binding(get: { model.settings.allowsShredding }, set: { model.settings.setAllowsShredding($0) })) {
                    Text(loc("Allow shredding single files"))
                    Text(shredderExplanation)
                }
                .disabled(model.settings.isSettingManaged(.shredder))
                managedNote(.shredder)
            }
            Section(loc("Schedule")) {
                Picker(loc("Scan automatically"), selection: Binding(
                    get: { model.scheduler.schedule.frequency }, set: { model.scheduler.setScheduleFrequency($0) }
                )) {
                    ForEach(ScheduleFrequency.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                .disabled(model.scheduler.schedule.frequency == .off || model.settings.isSettingManaged(.schedule))
                Toggle(isOn: Binding(get: { model.scheduler.schedule.autoClean }, set: { model.scheduler.setAutoClean($0) })) {
                    Text(loc("Also clean safe items"))
                    Text(loc("Only items of safe rules, up to 10 GB per run, go to the Trash. You can undo it in History."))
                }
                .disabled(model.scheduler.schedule.frequency == .off || model.settings.isSettingManaged(.schedule))
                managedNote(.schedule)
                if model.scheduler.lastScheduledRunWasCatchUp {
                    Text(loc("The last run caught up a scan missed while the Mac was asleep."))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Text(loc("Runs while MacGlanz or its menu bar item is open, and waits while the Mac is on battery or in Low Power Mode."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Section(loc("Menu Bar")) {
                Toggle(isOn: Binding(get: { model.settings.showsMenuBarItem }, set: { model.settings.setShowsMenuBarItem($0) })) {
                    Text(loc("Show MacGlanz in the menu bar"))
                    Text(menuBarExplanation)
                }
                .disabled(model.settings.isSettingManaged(.menuBarItem))
                managedNote(.menuBarItem)
                if model.settings.canStartAgentAtLogin {
                    Toggle(isOn: Binding(get: { model.settings.agentStartsAtLogin }, set: { model.settings.setAgentStartsAtLogin($0) })) {
                        Text(loc("Start the menu bar agent at login"))
                        Text(loc("Only when you turn it on; MacGlanz never registers itself silently (REQ-MBA-05)."))
                    }
                    .disabled(model.settings.isSettingManaged(.agentStartsAtLogin))
                    managedNote(.agentStartsAtLogin)
                }
                if let error = model.settings.agentLoginItemError {
                    Text(error).foregroundStyle(.red).font(.caption)
                }
            }
            Section(loc("Ignored Items")) {
                if model.settings.ignoredPaths.isEmpty {
                    Text(loc("Nothing is ignored. Use Add to Ignore List on a file to keep it out of scans."))
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(model.settings.ignoredPaths, id: \.self) { path in
                        LabeledContent {
                            Button(loc("Stop Ignoring")) { model.settings.stopIgnoring(path) }
                        } label: {
                            Text(path)
                                .font(.callout.monospaced())
                                .lineLimit(1)
                                .truncationMode(.middle)
                        }
                    }
                }
            }
            rulesSection
        }
        .formStyle(.grouped)
        .frame(minWidth: 460, minHeight: 320)
    }

    /// SPEC-020 REQ-MDM-02: the lock note under a managed (pinned) setting.
    private func managedNote(_ setting: ManagedSetting) -> some View {
        Group {
            if model.settings.isSettingManaged(setting) {
                Label(loc("Managed by your organization"), systemImage: "lock.fill")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    /// Settings → Rules (SPEC-019): the bundled rules plus every loaded plugin file.
    private var rulesSection: some View {
        Section(loc("Rules")) {
            LabeledContent(loc("Bundled cleaning rules")) {
                Text("\(model.settings.junkRuleCount)")
            }
            if model.settings.loadedPluginRules.isEmpty {
                Text(String(format: loc("No plugin rules installed. Add data-only JSON rule files to %@."),
                            model.settings.userPluginDirectoryPath))
                    .foregroundStyle(.secondary)
            } else {
                ForEach(model.settings.loadedPluginRules, id: \.sourcePath) { plugin in
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(plugin.name) \(plugin.version)")
                        if !plugin.author.isEmpty {
                            Text(plugin.author).font(.caption).foregroundStyle(.secondary)
                        }
                        Text(plugin.sourcePath)
                            .font(.caption.monospaced())
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                }
            }
        }
    }

    /// Owner decision: "Same as System" or one of the 7 languages, applied after a restart.
    private var languageSection: some View {
        Section(loc("Language")) {
            Picker(loc("Language"), selection: Binding(get: { model.settings.language }, set: { model.settings.setLanguage($0) })) {
                ForEach(AppLanguage.allCases) { language in
                    Text(language.title).tag(language)
                }
            }
            .disabled(model.settings.isSettingManaged(.language))
            managedNote(.language)
            if model.settings.languageNeedsRestart {
                LabeledContent {
                    Button(loc("Restart Now")) { model.settings.restartToApplyLanguage() }
                } label: {
                    Text(loc("The new language applies after MacGlanz restarts."))
                        .foregroundStyle(.secondary)
                }
            }
        }
    }
}

/// First-run sheet explaining Trash-first and Full Disk Access (REQ-UI-09).
struct OnboardingSheet: View {
    @Environment(\.openURL) private var openURL
    let onContinue: () -> Void

    /// The System Settings deep link to the Full Disk Access pane (REQ-UI-09); static so tests
    /// can assert it without a real preferences store.
    static let fullDiskAccessURL = URL(
        string: "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Privacy_AllFiles"
    )

    var body: some View {
        VStack(spacing: 20) {
            Image(systemName: "sparkles")
                .font(.system(size: 40, weight: .semibold))
                .foregroundStyle(.tint)
            Text(loc("Welcome to MacGlanz"))
                .font(.title.bold())
            VStack(alignment: .leading, spacing: 14) {
                point("trash", loc("Nothing is deleted permanently: everything goes to the Trash first."))
                point("doc.text.magnifyingglass", loc("Every file shows its path, size and the rule that found it."))
                point("lock.shield", loc("Full Disk Access lets MacGlanz read caches and logs. It never needs your password."))
            }
            HStack(spacing: 12) {
                Button(loc("Open Privacy Settings")) {
                    if let url = Self.fullDiskAccessURL { openURL(url) }
                }
                .buttonStyle(.glass)
                Button(loc("Continue"), action: onContinue)
                    .buttonStyle(.glassProminent)
                    .keyboardShortcut(.defaultAction)
            }
            .controlSize(.large)
        }
        .padding(32)
        .frame(width: 460)
    }

    private func point(_ symbol: String, _ text: String) -> some View {
        Label {
            Text(text)
                .fixedSize(horizontal: false, vertical: true)
        } icon: {
            Image(systemName: symbol)
                .foregroundStyle(.tint)
                .frame(width: 24)
        }
    }
}

/// App menu commands (REQ-UI-10).
public struct MacGlanzCommands: Commands {
    private let model: AppModel

    public init(model: AppModel) {
        self.model = model
    }

    public var body: some Commands {
        SidebarCommands()
        CommandGroup(after: .singleWindowList) {
            ForEach(AppSection.visible()) { section in
                Button(section.title) { model.select(section) }
                    .keyboardShortcut(KeyEquivalent(section.commandShortcut), modifiers: .command)
            }
        }
        CommandMenu(loc("Scan")) {
            Button(loc("Run Smart Scan")) {
                model.startScan()
            }
            .keyboardShortcut("r", modifiers: .command)
            Button(loc("Stop Scan")) {
                model.stopScan()
            }
            .keyboardShortcut(".", modifiers: .command)
            .disabled(!model.isScanning)
        }
    }
}
