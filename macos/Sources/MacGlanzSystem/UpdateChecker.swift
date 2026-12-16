// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore

/// An app's Sparkle feed and installed version, from its Info.plist.
public struct UpdateFeed: Sendable, Equatable {
    public let name: String
    public let url: URL
    public let version: String
    public let build: String

    public init(name: String, url: URL, version: String, build: String) {
        self.name = name
        self.url = url
        self.version = version
        self.build = build
    }
}

public protocol UpdateFeedReading: Sendable {
    func feed(ofBundleAt url: URL) -> UpdateFeed?
}

public protocol FeedFetching: Sendable {
    func data(from url: URL) async throws -> Data
}

/// Update check (SPEC-007 REQ-APP-06, owner decision 5A): only when asked, each app's own Sparkle
/// feed is read over HTTPS, and the newest release for this macOS on the default channel is
/// compared with the installed build. Nothing is downloaded or installed.
public struct UpdateChecker: UpdateChecking {
    /// How many feeds are read at the same time.
    static let parallelFeeds = 4

    private let feeds: any UpdateFeedReading
    private let fetcher: any FeedFetching
    private let systemVersion: String

    public init(feeds: any UpdateFeedReading, fetcher: any FeedFetching, systemVersion: String) {
        self.feeds = feeds
        self.fetcher = fetcher
        self.systemVersion = systemVersion
    }

    private enum Outcome: Sendable {
        case current
        case failed
        case update(AppUpdate)
    }

    public func check(appsAt paths: [URL]) async -> UpdateCheckResult {
        let checkable = paths.compactMap { path in
            feeds.feed(ofBundleAt: path).flatMap { $0.url.scheme?.lowercased() == "https" ? (path, $0) : nil }
        }
        var outcomes: [Outcome] = []
        await withTaskGroup(of: Outcome.self) { group in
            var pending = checkable[...]
            for _ in 0..<Self.parallelFeeds {
                guard let (path, feed) = pending.popFirst() else { break }
                group.addTask { await check(feed, at: path) }
            }
            for await outcome in group {
                outcomes.append(outcome)
                if let (path, feed) = pending.popFirst() {
                    group.addTask { await check(feed, at: path) }
                }
            }
        }
        let updates = outcomes.compactMap { outcome -> AppUpdate? in
            if case .update(let update) = outcome { return update }
            return nil
        }
        let failed = outcomes.filter { if case .failed = $0 { true } else { false } }.count
        return UpdateCheckResult(
            checked: checkable.count, failed: failed,
            updates: updates.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        )
    }

    private func check(_ feed: UpdateFeed, at path: URL) async -> Outcome {
        guard let data = try? await fetcher.data(from: feed.url), let items = try? Appcast.items(in: data) else {
            return .failed
        }
        let newest = items
            .filter { $0.channel == nil && isForThisSystem($0) }
            .compactMap { item in item.build.map { (build: $0, version: item.version ?? $0) } }
            .max { BuildVersion.isNewer($1.build, than: $0.build) }
        guard let newest, BuildVersion.isNewer(newest.build, than: feed.build) else { return .current }
        return .update(AppUpdate(appPath: path, name: feed.name, installedVersion: feed.version, newVersion: newest.version))
    }

    private func isForThisSystem(_ item: AppcastItem) -> Bool {
        guard let minimum = item.minimumSystemVersion else { return true }
        return !BuildVersion.isNewer(minimum, than: systemVersion)
    }
}

/// Version strings compared by their numbers, as Sparkle does for plain versions ("1.10" > "1.9").
public enum BuildVersion {
    public static func isNewer(_ candidate: String, than installed: String) -> Bool {
        let new = numbers(candidate)
        let old = numbers(installed)
        guard !new.isEmpty, !old.isEmpty else { return false }
        for index in 0..<max(new.count, old.count) {
            let lhs = index < new.count ? new[index] : 0
            let rhs = index < old.count ? old[index] : 0
            if lhs != rhs { return lhs > rhs }
        }
        return false
    }

    private static func numbers(_ version: String) -> [Int] {
        version.split { !$0.isNumber }.compactMap { Int($0) }
    }
}

/// Reads `SUFeedURL`, the name and the versions from an app's Info.plist.
public struct InfoPlistFeedReader: UpdateFeedReading {
    private let fileSystem: any FileSystemProviding

    public init(fileSystem: any FileSystemProviding) {
        self.fileSystem = fileSystem
    }

    public func feed(ofBundleAt url: URL) -> UpdateFeed? {
        let plistURL = url.appending(components: "Contents", "Info.plist")
        guard let data = try? fileSystem.data(contentsOf: plistURL),
              let info = AppInfoPlist.decode(data),
              let feed = info.feedURL.flatMap(URL.init(string:)),
              let build = info.build
        else { return nil }
        let name = info.displayName ?? info.name ?? url.deletingPathExtension().lastPathComponent
        return UpdateFeed(name: name, url: feed, version: info.shortVersionString ?? build, build: build)
    }
}
