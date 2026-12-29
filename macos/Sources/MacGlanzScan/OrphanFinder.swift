// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore

/// Leftovers of apps that are no longer installed (SPEC-007 REQ-APP-04).
/// Only the bundle-id places of ~/Library are read, and only items named exactly like a bundle id
/// (three or more parts, like `com.example.App`); names are never guessed. An item is an orphan
/// when no installed app has that bundle id or a shorter one it extends (`com.example.App.helper`
/// belongs to `com.example.App`), and no launch agent with that id still has its program: command-line
/// tools such as Homebrew services are not apps, but they are in use. Apple ids, protected paths and
/// links are never reported. Read only.
public struct OrphanFinder: OrphanFinding {
    private struct Place {
        let folder: String
        var suffix = ""
    }

    private static let agentsFolder = "LaunchAgents"
    private static let agentSuffix = ".plist"

    private static let places = [
        Place(folder: "Caches"),
        Place(folder: "Containers"),
        Place(folder: "Preferences", suffix: ".plist"),
        Place(folder: "Saved Application State", suffix: ".savedState"),
        Place(folder: agentsFolder, suffix: agentSuffix)
    ]

    private let fileSystem: any FileAttributesReading & DirectoryListing & FileDataReading
    private let diskIndex: any DiskIndexing
    private let installed: any InstalledAppChecking
    private let homeDirectory: URL

    public init(
        fileSystem: any FileAttributesReading & DirectoryListing & FileDataReading, diskIndex: any DiskIndexing,
        installed: any InstalledAppChecking,
        homeDirectory: URL
    ) {
        self.fileSystem = fileSystem
        self.diskIndex = diskIndex
        self.installed = installed
        self.homeDirectory = homeDirectory
    }

    public func orphans() -> [Orphan] {
        let library = homeDirectory.appending(component: "Library", directoryHint: .isDirectory)
        let agents = agentsInUse(library: library)
        var found: [String: [Leftover]] = [:]
        for place in Self.places {
            let folder = library.appending(component: place.folder, directoryHint: .isDirectory)
            for path in (try? fileSystem.contentsOfDirectory(at: folder)) ?? [] {
                guard let bundleID = Self.bundleID(of: path.lastPathComponent, suffix: place.suffix),
                      !isInUse(bundleID, agents: agents),
                      !ProtectedPaths.isProtected(path, homeDirectory: homeDirectory),
                      let kind = try? fileSystem.attributes(of: path).kind, kind == .file || kind == .directory
                else { continue }
                let sizes = diskIndex.sizes(of: path)
                found[bundleID, default: []].append(Leftover(path: path, size: sizes.onDisk, freeableSize: sizes.freeable))
            }
        }
        return found.map { Orphan(bundleID: $0.key, leftovers: $0.value) }
            .sorted { ($0.size, $1.bundleID) > ($1.size, $0.bundleID) }
    }

    /// The bundle id an item is named after, or nil when its name is not one.
    static func bundleID(of name: String, suffix: String) -> String? {
        var name = name
        if !suffix.isEmpty {
            guard name.hasSuffix(suffix) else { return nil }
            name.removeLast(suffix.count)
        }
        let parts = name.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count >= 3, parts.allSatisfy(isBundlePart), parts[0].allSatisfy(\.isLetter),
              !name.lowercased().hasPrefix("com.apple.") else { return nil }
        return name
    }

    private static func isBundlePart(_ part: Substring) -> Bool {
        !part.isEmpty && part.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-" || $0 == "_") }
    }

    /// True when the id or any shorter id it extends (down to three parts) is an installed app or a
    /// launch agent in use.
    private func isInUse(_ bundleID: String, agents: Set<String>) -> Bool {
        let parts = bundleID.split(separator: ".")
        return (3...parts.count).contains { count in
            let id = parts.prefix(count).joined(separator: ".")
            return agents.contains(id.lowercased()) || installed.isInstalled(bundleID: id)
        }
    }

    /// The lowercased ids of the user's launch agents that can still start something.
    private func agentsInUse(library: URL) -> Set<String> {
        let folder = library.appending(component: Self.agentsFolder, directoryHint: .isDirectory)
        let plists = (try? fileSystem.contentsOfDirectory(at: folder)) ?? []
        return Set(plists.compactMap { plist in
            guard let id = Self.bundleID(of: plist.lastPathComponent, suffix: Self.agentSuffix), canStart(plist) else { return nil }
            return id.lowercased()
        })
    }

    /// False only when it is certain that the agent starts nothing: its plist names no program, or the
    /// program is gone. An unreadable plist or a program without a full path counts as in use.
    private func canStart(_ plist: URL) -> Bool {
        guard let data = try? fileSystem.data(contentsOf: plist), let agent = LaunchAgentPlist.decode(data) else { return true }
        guard let program = agent.program ?? agent.programArguments?.first else { return false }
        guard program.hasPrefix("/") else { return true }
        do {
            _ = try fileSystem.attributes(of: URL(filePath: program, directoryHint: .notDirectory))
            return true
        } catch MacGlanzError.notFound {
            return false
        } catch {
            return true
        }
    }
}
