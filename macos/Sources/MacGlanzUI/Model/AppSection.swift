// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore

/// Sidebar groups, in display order.
public enum SidebarGroup: String, CaseIterable, Identifiable, Sendable {
    case clean
    case care
    case more

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .clean: loc("Clean Up")
        case .care: loc("Care")
        case .more: loc("More")
        }
    }
}

/// The app's modules as listed in the sidebar (REQ-UI-02).
public enum AppSection: String, CaseIterable, Identifiable, Sendable {
    case smartScan
    case cleanup
    case storage
    case cloud
    case applications
    case performance
    case privacy
    case history
    case changes
    case settings

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .smartScan: loc("Smart Scan")
        case .cleanup: loc("System Junk")
        case .storage: loc("Large Files")
        case .cloud: loc("Cloud Storage")
        case .applications: loc("Applications")
        case .performance: loc("Performance")
        case .privacy: loc("Privacy")
        case .history: loc("History")
        case .changes: loc("Changes")
        case .settings: loc("Settings")
        }
    }

    /// SF Symbol name (SF Symbols 7).
    public var symbol: String {
        switch self {
        case .smartScan: "gauge.with.dots.needle.67percent"
        case .cleanup: "trash"
        case .storage: "doc.on.doc"
        case .cloud: "icloud"
        case .applications: "square.grid.2x2"
        case .performance: "speedometer"
        case .privacy: "hand.raised"
        case .history: "clock.arrow.circlepath"
        case .changes: "chart.line.uptrend.xyaxis"
        case .settings: "gearshape"
        }
    }

    public var group: SidebarGroup {
        switch self {
        case .smartScan, .cleanup, .storage, .cloud, .applications: .clean
        case .performance, .privacy: .care
        case .history, .changes, .settings: .more
        }
    }

    /// The ⌘N shortcut for this section in the Window menu, 1-based in display order (REQ-UI-10).
    public var commandShortcut: Character {
        let digits = "1234567890"
        let index = AppSection.allCases.firstIndex(of: self) ?? 0
        return digits[digits.index(digits.startIndex, offsetBy: index)]
    }

    /// False for modules that cannot work in the sandboxed App Store edition (SPEC-023 §4): they
    /// need the real `~/Library`, other apps or other programs. They are hidden, not disabled.
    public var existsInAppStoreEdition: Bool {
        switch self {
        case .cleanup, .applications, .performance, .privacy: false
        case .smartScan, .storage, .cloud, .history, .changes, .settings: true
        }
    }

    /// The modules this edition shows, in display order.
    public static func visible(isMAS: Bool = BuildFlavor.isMAS) -> [AppSection] {
        allCases.filter { !isMAS || $0.existsInAppStoreEdition }
    }

    /// Short explanation shown on modules that have no designed screen yet.
    var placeholderText: String {
        switch self {
        case .performance: loc("Health check, maintenance tasks and heavy processes will live here (SPEC-008).")
        case .privacy: loc("Browser data, recent items and a permissions audit will live here (SPEC-009).")
        default: ""
        }
    }
}
