// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore
import Synchronization

/// Finds files with the same content (SPEC-006): group by size on disk and length, hash only those
/// that repeat
/// and whose first and last bytes agree, group by hash. Hard links to one file are one file under several names, not copies.
/// In each group the first path alphabetically is the original and is never offered
/// (REQ-DUP-03), except that a file with more hard-linked names comes first: moving one of them
/// frees nothing. Clones are copies, but their size is not promised back, and clones of one file
/// are read once (REQ-DUP-07, REQ-DUP-08). Read only; packages (.app, Photos libraries…) are never opened, so a file
/// inside one is never offered, and protected, excluded, ignored and trashed paths are skipped.
public final class DuplicateFinder: Scanning, DuplicateFinding {
    public static let maxDepth = 32
    public let name = "duplicates"
    /// The app's smallest file, so the list is not flooded with tiny copies.
    public static let appMinimumSize: Int64 = 1_048_576

    private let fileSystem: any FileAttributesReading & DirectoryListing & FileIdentityReading & CloneReading
    private let hasher: any Hashing
    private let roots: [URL]
    private let excluded: [URL]
    private let ignoreSource: any IgnoreListProviding
    private let homeDirectory: URL
    private let minSize: Int64
    private let clock: any Clock

    /// `minSize` is the default smallest file checked; empty files are never duplicates.
    public init(
        fileSystem: any FileAttributesReading & DirectoryListing & FileIdentityReading & CloneReading, hasher: any Hashing,
        roots: [URL], excluding: [URL] = [],
        ignore: any IgnoreListProviding, homeDirectory: URL,
        minSize: Int64 = 1, clock: any Clock = SystemClock()
    ) {
        self.fileSystem = fileSystem
        self.hasher = hasher
        self.roots = roots
        self.excluded = excluding
        self.ignoreSource = ignore
        self.homeDirectory = homeDirectory
        self.minSize = minSize
        self.clock = clock
    }

    /// `context.roots` and `context.minSize` replace the configured ones when set.
    public func findDuplicates(
        _ context: ScanContext, progress: @escaping @Sendable (Double) -> Void = { _ in }
    ) async -> DuplicateResult {
        let walk = Walk(
            ignore: ignoreSource.current, minSize: max(1, context.minSize > 0 ? context.minSize : minSize),
            excluded: excluded.map { PathMath.path(of: $0) },
            checker: ProtectedPaths.Checker(homeDirectory: homeDirectory), workers: ParallelWalk()
        )
        var found = Found()
        let searched = context.roots.isEmpty ? roots : context.roots
        for root in searched {
            found.add(walk.workers.run { collect(WalkLocation(root: root), depth: 0, walk: walk) })
        }
        let sameSize = Self.repeatingSizes(distinctFiles(Self.repeatingSizes(found.files))).sorted { $0.text < $1.text }
        let reading = Reading(severalAtOnce: searched.allSatisfy(hasher.readsSeveralAtOnce), workers: walk.workers)
        let alike = sameEnds(sameSize, reading: reading, warnings: &found.warnings) { progress($0 * Self.endsShare) }
        let hashed = hashes(of: alike, reading: reading, warnings: &found.warnings) {
            progress(Self.endsShare + $0 * (1 - Self.endsShare))
        }
        progress(1)
        let groups = hashed.compactMap { key, files -> DuplicateGroup? in
            let sorted = files.sorted { ($1.names, $0.text) < ($0.names, $1.text) }.map(\.path)
            guard let original = sorted.first, sorted.count > 1 else { return nil }
            return DuplicateGroup(
                hash: key.hash, size: key.size, original: original, copies: Array(sorted.dropFirst()),
                sharing: sharing(sorted, size: key.size)
            )
        }
        .sorted { ($0.reclaimableBytes, $1.hash) > ($1.reclaimableBytes, $0.hash) }
        return DuplicateResult(groups: groups, warnings: found.warnings)
    }

    /// Every copy as an item; the originals are never in the report.
    public func scan(_ context: ScanContext, progress: @escaping @Sendable (Double) -> Void) async -> ScanReport {
        let startedAt = clock.now()
        let result = await findDuplicates(context, progress: progress)
        let items = result.groups.flatMap { group in
            group.copies.map {
                ScanItem(
                    path: $0, size: group.freeableBytes(of: $0), category: .duplicates,
                    fileID: fileSystem.identityOrNil(of: $0)
                )
            }
        }
        return ScanReport(module: name, items: items, startedAt: startedAt, finishedAt: clock.now(), warnings: result.warnings)
    }

    private struct GroupKey: Hashable {
        let size: Int64
        let hash: String
    }

    private struct Candidate: Sendable {
        let path: URL
        /// `PathMath.path(of:)`, which asks the disk and so is asked only once.
        let text: String
        let size: Int64
        /// Bytes of content. `size` is rounded to whole blocks, so files of different lengths share it.
        let length: Int64
        /// How many of the paths found are this file: more than one for hard links.
        var names = 1
    }

    /// Files this short are read whole at once: looking at their ends first would save nothing.
    private static let shortFile = Int64(2 * SHA256Hasher.endSize)

    /// The part of the progress bar that looking at the ends takes.
    private static let endsShare = 0.1

    private struct Reading {
        let severalAtOnce: Bool
        let workers: ParallelWalk
    }

    /// How much of one pass over the files each of them is, and who hears how far the pass is.
    private struct Pass: Sendable {
        let weight: @Sendable (Candidate) -> Int64
        let progress: @Sendable (Double) -> Void
    }

    /// `read` for each file, several at once where that is faster, warnings in the order of the files.
    /// The progress of the pass never goes back.
    private func read(
        _ files: [Candidate], reading: Reading, pass: Pass, warnings: inout [String],
        _ read: @escaping @Sendable (Candidate) throws -> String
    ) -> [(file: Candidate, value: String)] {
        let total = Double(max(files.reduce(0) { $0 + pass.weight($1) }, 1))
        let done = Mutex<Int64>(0)
        let one = { @Sendable (file: Candidate) -> (file: Candidate, value: Result<String, any Error>)? in
            guard !reading.workers.isCancelled else { return nil }
            let value = Result { try read(file) }
            // Inside the lock, so the bar hears the values in the order they were added up.
            done.withLock {
                $0 += pass.weight(file)
                pass.progress(Double($0) / total)
            }
            return (file, value)
        }
        let results = reading.severalAtOnce
            ? reading.workers.run { reading.workers.map(files, atDepth: 0, one) }
            : files.map(one)
        return results.compactMap { result in
            guard let result else { return nil }
            switch result.value {
            case let .success(value): return (result.file, value)
            case let .failure(error):
                warnings.append(Self.unreadable(result.file, error))
                return nil
            }
        }
    }

    /// The files that have another of the same sizes and ends.
    private func sameEnds(
        _ files: [Candidate], reading: Reading, warnings: inout [String], progress: @escaping @Sendable (Double) -> Void
    ) -> [Candidate] {
        let pass = Pass(weight: { _ in 1 }, progress: progress)
        let ends = read(files, reading: reading, pass: pass, warnings: &warnings) {
            $0.length > Self.shortFile ? try self.hasher.fingerprint($0.path) : ""
        }
        let alike = Dictionary(grouping: ends) {
            Ends(sizes: Sizes(onDisk: $0.file.size, length: $0.file.length), print: $0.value)
        }
        return alike.values.filter { $0.count > 1 }.flatMap { $0.map(\.file) }.sorted { $0.text < $1.text }
    }

    private func hashes(
        of files: [Candidate], reading: Reading, warnings: inout [String], progress: @escaping @Sendable (Double) -> Void
    ) -> [GroupKey: [Candidate]] {
        let families = families(of: files, workers: reading.workers)
        let hash = { @Sendable (file: Candidate) in try self.hasher.hash(file.path) }
        let pass = Pass(weight: { $0.length }, progress: progress)
        var hashed = read(families.map(\.first), reading: reading, pass: pass, warnings: &warnings, hash)
        let values = Dictionary(hashed.map { ($0.file.text, $0.value) }) { first, _ in first }
        var unproven: [Candidate] = []
        for family in families where !family.clones.isEmpty {
            // Asked again: the file read may have changed since it was found to be a clone.
            if let value = values[family.first.text], fileSystem.cloneIdentity(of: family.first.path) == family.identity {
                hashed += family.clones.map { ($0, value) }
            } else {
                unproven += family.clones
            }
        }
        // The bar has arrived by now; it does not start over for these.
        let quiet = Pass(weight: { _ in 0 }, progress: { _ in })
        hashed += read(unproven, reading: reading, pass: quiet, warnings: &warnings, hash)
        return Dictionary(grouping: hashed) { GroupKey(size: $0.file.size, hash: $0.value) }.mapValues { $0.map(\.file) }
    }

    /// A file to read and the clones of it, which need no reading: they hold the same data.
    private struct Family {
        let first: Candidate
        let identity: CloneIdentity?
        var clones: [Candidate] = []
    }

    private func families(of files: [Candidate], workers: ParallelWalk) -> [Family] {
        var found: [CloneIdentity: Int] = [:]
        var families: [Family] = []
        for file in files {
            if workers.isCancelled { break }
            let identity = fileSystem.cloneIdentity(of: file.path)
            if let identity, let index = found[identity], families[index].first.length == file.length {
                families[index].clones.append(file)
                continue
            }
            if let identity { found[identity] = families.count }
            families.append(Family(first: file, identity: identity))
        }
        return families
    }

    /// The files that free less than their size.
    private func sharing(_ files: [URL], size: Int64) -> [URL: Int64] {
        var sharing: [URL: Int64] = [:]
        for file in files {
            if let limit = fileSystem.freeableLimit(of: file), limit < size { sharing[file] = max(0, limit) }
        }
        return sharing
    }

    private static func unreadable(_ file: Candidate, _ error: any Error) -> String {
        "Could not read \(file.text): \(String(describing: error))"
    }

    private struct Ends: Hashable {
        let sizes: Sizes
        let print: String
    }

    private struct Sizes: Hashable {
        let onDisk: Int64
        let length: Int64
    }

    private static func repeatingSizes(_ files: [Candidate]) -> [Candidate] {
        Dictionary(grouping: files) { Sizes(onDisk: $0.size, length: $0.length) }.values.filter { $0.count > 1 }.flatMap { $0 }
    }

    /// One entry for each file on disk, under its first path alphabetically: paths with the same
    /// device and inode are hard links. A path whose identity is unknown stays a file of its own.
    private func distinctFiles(_ files: [Candidate]) -> [Candidate] {
        var found: [FileIdentity: Int] = [:]
        var distinct: [Candidate] = []
        for file in files.sorted(by: { $0.text < $1.text }) {
            if Task.isCancelled { break }
            if let identity = fileSystem.identityOrNil(of: file.path) {
                if let index = found[identity] {
                    distinct[index].names += 1
                    continue
                }
                found[identity] = distinct.count
            }
            distinct.append(file)
        }
        return distinct
    }

    private struct Walk: Sendable {
        let ignore: IgnoreList
        let minSize: Int64
        let excluded: [String]
        let checker: ProtectedPaths.Checker
        let workers: ParallelWalk
    }

    /// What one entry and everything below it gave.
    private struct Found: Sendable {
        var files: [Candidate] = []
        var warnings: [String] = []

        mutating func add(_ other: Found) {
            files += other.files
            warnings += other.warnings
        }
    }

    private func collect(_ location: WalkLocation, depth: Int, walk: Walk) -> Found {
        let path = location.url
        var found = Found()
        guard depth < Self.maxDepth, !walk.workers.isCancelled, canEnter(location, walk: walk),
              let attributes = try? fileSystem.attributes(of: path) else { return found }
        switch attributes.kind {
        case .file:
            guard attributes.size >= walk.minSize, !walk.checker.isProtected(location) else { return found }
            found.files.append(
                Candidate(path: path, text: location.path, size: attributes.size, length: attributes.logicalSize)
            )
        case .directory where LargeOldFilesScanner.isPackage(path):
            break
        case .directory:
            do {
                var children = try fileSystem.contentsOfDirectory(at: path)
                if location.path == "/" {
                    children.removeAll { DiskIndex.magicFolders.contains(PathMath.path(of: $0)) }
                }
                for part in walk.workers.map(children, atDepth: depth, {
                    collect(location.entry($0), depth: depth + 1, walk: walk)
                }) {
                    found.add(part)
                }
            } catch MacGlanzError.notFound {
                return found
            } catch {
                found.warnings.append("Could not read \(PathMath.path(of: path)): \(String(describing: error))")
            }
        case .symbolicLink, .other:
            break
        }
        return found
    }

    private func canEnter(_ location: WalkLocation, walk: Walk) -> Bool {
        !walk.excluded.contains { PathMath.isSameOrDescendant(location.path, of: $0) }
            && walk.checker.canEnter(location)
            && !walk.ignore.isIgnored(standardizedPath: location.path)
            && !PathMath.isInTrash(standardizedPath: location.path)
    }
}
