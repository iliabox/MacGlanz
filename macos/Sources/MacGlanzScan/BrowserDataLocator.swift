// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore

/// Browser data (SPEC-009 REQ-PRV-01): for each installed browser, its cache
/// folders and the exact history and cookie files of every profile, with SQLite's side files.
/// Only what exists is returned; links and protected paths never are, so Safari's cookies in its
/// Apple container are not offered. Firefox keeps history and bookmarks in one file, so its
/// history is not offered either. Read only.
public struct BrowserDataLocator: BrowserDataLocating {
    /// Where one browser keeps its data, relative to ~/Library.
    private struct Layout {
        let caches: [String]
        let profileRoot: String
        /// Profiles are the folders inside `profileRoot`; otherwise `profileRoot` is the one profile.
        let profilesAreSubfolders: Bool
        let history: [String]?
        let cookies: [String]?
    }

    private static let sideFiles = ["-journal", "-wal", "-shm"]

    private static func layout(of browser: Browser) -> Layout {
        switch browser {
        case .safari:
            Layout(caches: ["Caches/com.apple.Safari"], profileRoot: "Safari", profilesAreSubfolders: false,
                   history: ["History.db"], cookies: nil)
        case .chrome:
            Layout(caches: ["Caches/Google/Chrome"], profileRoot: "Application Support/Google/Chrome", profilesAreSubfolders: true,
                   history: ["History"], cookies: ["Cookies", "Network/Cookies"])
        case .firefox:
            Layout(caches: ["Caches/Firefox"], profileRoot: "Application Support/Firefox/Profiles", profilesAreSubfolders: true,
                   history: nil, cookies: ["cookies.sqlite"])
        case .edge:
            Layout(caches: ["Caches/Microsoft Edge"], profileRoot: "Application Support/Microsoft Edge", profilesAreSubfolders: true,
                   history: ["History"], cookies: ["Cookies", "Network/Cookies"])
        }
    }

    private let fileSystem: any FileAttributesReading & DirectoryListing
    private let diskIndex: any DiskIndexing
    private let installed: any InstalledAppChecking
    private let homeDirectory: URL

    public init(
        fileSystem: any FileAttributesReading & DirectoryListing, diskIndex: any DiskIndexing,
        installed: any InstalledAppChecking, homeDirectory: URL
    ) {
        self.fileSystem = fileSystem
        self.diskIndex = diskIndex
        self.installed = installed
        self.homeDirectory = homeDirectory
    }

    public func browserData() -> [BrowserData] {
        Browser.allCases.filter { installed.isInstalled(bundleID: $0.bundleID) }.map { browser in
            let layout = Self.layout(of: browser)
            var items = [BrowserDataItem(kind: .cache, files: layout.caches.compactMap { existing(library.appending(path: $0)) })]
            let profiles = profiles(layout)
            for (kind, names) in [(BrowserDataKind.history, layout.history), (.cookies, layout.cookies)] {
                guard let names else { continue }
                items.append(BrowserDataItem(kind: kind, files: files(names, in: profiles.folders), needsFullDiskAccess: profiles.hidden))
            }
            return BrowserData(browser: browser, items: items)
        }
    }

    private var library: URL {
        homeDirectory.appending(component: "Library", directoryHint: .isDirectory)
    }

    /// The profile folders, and whether macOS hid them (Full Disk Access).
    private func profiles(_ layout: Layout) -> (folders: [URL], hidden: Bool) {
        let root = library.appending(path: layout.profileRoot, directoryHint: .isDirectory)
        let contents: [URL]
        do {
            contents = try fileSystem.contentsOfDirectory(at: root)
        } catch MacGlanzError.permissionDenied {
            return ([], true)
        } catch {
            return ([], false)
        }
        guard layout.profilesAreSubfolders else { return ([root], false) }
        let folders = contents.filter { (try? fileSystem.attributes(of: $0).kind) == .directory }
        return (folders.sorted { PathMath.path(of: $0) < PathMath.path(of: $1) }, false)
    }

    private func files(_ names: [String], in profiles: [URL]) -> [Leftover] {
        profiles.flatMap { profile in
            names.flatMap { name in
                ([name] + Self.sideFiles.map { name + $0 }).compactMap { existing(profile.appending(path: $0), filesOnly: true) }
            }
        }
    }

    private func existing(_ url: URL, filesOnly: Bool = false) -> Leftover? {
        guard !ProtectedPaths.isProtected(url, homeDirectory: homeDirectory),
              let kind = try? fileSystem.attributes(of: url).kind,
              kind == .file || (kind == .directory && !filesOnly)
        else { return nil }
        let sizes = diskIndex.sizes(of: url)
        return Leftover(path: url, size: sizes.onDisk, freeableSize: sizes.freeable)
    }
}
