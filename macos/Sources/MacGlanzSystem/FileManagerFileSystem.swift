// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore

/// The real file system through `FileManager` and URL resource values. Infrastructure adapter:
/// it lives outside MacGlanzCore, which only defines the `FileSystemProviding` protocol.
public struct FileManagerFileSystem: FileSystemProviding {
    static let keys: [URLResourceKey] = [
        .isRegularFileKey, .isDirectoryKey, .isSymbolicLinkKey, .totalFileAllocatedSizeKey, .fileSizeKey,
        .contentModificationDateKey, .isVolumeKey,
        .linkCountKey, .mayShareFileContentKey
    ]

    private static let keySet = Set(keys)

    private let feed: WorkFeed?

    /// `feed` hears which folder or large file is being read.
    public init(feed: WorkFeed? = nil) {
        self.feed = feed
    }

    public func attributes(of url: URL) throws -> FileAttributes {
        let values: URLResourceValues
        do {
            values = try url.resourceValues(forKeys: Self.keySet)
        } catch {
            throw Self.mapped(error, url: url)
        }
        if values.isSymbolicLink == true { return FileAttributes(kind: .symbolicLink) }
        if values.isDirectory == true {
            return FileAttributes(
                kind: .directory, modifiedAt: values.contentModificationDate, isVolume: values.isVolume == true
            )
        }
        if values.isRegularFile == true {
            let size = values.totalFileAllocatedSize ?? values.fileSize ?? 0
            // The two keys come with the listing, so only a file that shares something is asked about.
            let isShared = (values.linkCount ?? 1) > 1 || values.mayShareFileContent == true
            return FileAttributes(
                kind: .file, size: Int64(size), modifiedAt: values.contentModificationDate,
                logicalSize: values.fileSize.map { Int64($0) }, freeable: isShared ? freeableLimit(of: url) : nil
            )
        }
        return FileAttributes(kind: .other)
    }

    public func identity(of url: URL) throws -> FileIdentity? {
        var info = stat()
        guard lstat(url.path(percentEncoded: false), &info) == 0 else { throw Self.mapped(CocoaError(.fileNoSuchFile), url: url) }
        return FileIdentity(device: UInt64(bitPattern: Int64(info.st_dev)), inode: UInt64(info.st_ino))
    }

    public func contentsOfDirectory(at url: URL) throws -> [URL] {
        feed?.note(url)
        do {
            return try FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: Self.keys, options: [])
        } catch {
            throw Self.mapped(error, url: url)
        }
    }

    public func data(contentsOf url: URL) throws -> Data {
        do {
            return try Data(contentsOf: url)
        } catch {
            throw Self.mapped(error, url: url)
        }
    }

    /// Holds one chunk in memory at a time, whatever the size of the file.
    public func readChunks(of url: URL, size: Int, _ body: (Data) throws -> Void) throws {
        feed?.note(url)
        do {
            let file = try FileHandle(forReadingFrom: url)
            defer { try? file.close() }
            // The pool frees each chunk before the next one is read.
            while try autoreleasepool(invoking: {
                guard let chunk = try file.read(upToCount: size), !chunk.isEmpty else { return false }
                try body(chunk)
                return true
            }) {}
        } catch {
            throw Self.mapped(error, url: url)
        }
    }

    public func readEnds(of url: URL, length: Int) throws -> Data {
        feed?.note(url)
        do {
            let file = try FileHandle(forReadingFrom: url)
            defer { try? file.close() }
            let head = try file.read(upToCount: length) ?? Data()
            let end = try file.seekToEnd()
            try file.seek(toOffset: end - min(end, UInt64(length)))
            return head + (try file.read(upToCount: length) ?? Data())
        } catch {
            throw Self.mapped(error, url: url)
        }
    }

    /// Only the Mac's own disk: an external one may be a spinning disk, which loses time jumping
    /// between files.
    public func readsSeveralAtOnce(under url: URL) -> Bool {
        (try? url.resourceValues(forKeys: [.volumeIsInternalKey]))?.volumeIsInternal == true
    }

    static func mapped(_ error: any Error, url: URL) -> any Error {
        guard let cocoa = error as? CocoaError else { return error }
        switch cocoa.code {
        case .fileReadNoSuchFile, .fileNoSuchFile: return MacGlanzError.notFound(url)
        case .fileReadNoPermission: return MacGlanzError.permissionDenied(url)
        default: return error
        }
    }
}
