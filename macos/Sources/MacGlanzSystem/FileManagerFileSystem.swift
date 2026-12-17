// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore

/// The real file system through `FileManager` and URL resource values. Infrastructure adapter:
/// it lives outside MacGlanzCore, which only defines the `FileSystemProviding` protocol.
public struct FileManagerFileSystem: FileSystemProviding {
    static let keys: [URLResourceKey] = [
        .isRegularFileKey, .isDirectoryKey, .isSymbolicLinkKey, .totalFileAllocatedSizeKey, .fileSizeKey,
        .contentModificationDateKey
    ]

    public init() {}

    public func attributes(of url: URL) throws -> FileAttributes {
        let values: URLResourceValues
        do {
            values = try url.resourceValues(forKeys: Set(Self.keys))
        } catch {
            throw Self.mapped(error, url: url)
        }
        if values.isSymbolicLink == true { return FileAttributes(kind: .symbolicLink) }
        if values.isDirectory == true {
            return FileAttributes(kind: .directory, modifiedAt: values.contentModificationDate)
        }
        if values.isRegularFile == true {
            let size = values.totalFileAllocatedSize ?? values.fileSize ?? 0
            return FileAttributes(kind: .file, size: Int64(size), modifiedAt: values.contentModificationDate)
        }
        return FileAttributes(kind: .other)
    }

    public func contentsOfDirectory(at url: URL) throws -> [URL] {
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

    static func mapped(_ error: any Error, url: URL) -> any Error {
        guard let cocoa = error as? CocoaError else { return error }
        switch cocoa.code {
        case .fileReadNoSuchFile, .fileNoSuchFile: return MacGlanzError.notFound(url)
        case .fileReadNoPermission: return MacGlanzError.permissionDenied(url)
        default: return error
        }
    }
}
