// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore
import MacGlanzScan
import TestingUtilities
import XCTest

/// SPEC-006 REQ-DUP-01/05: SHA-256 of a file's content, read in 1 MiB chunks, on a mock
/// file system: no real file is ever read.
final class HashingTests: XCTestCase {
    private func write(_ name: String, _ data: Data, store: MockFileStore) -> URL {
        store.addFileData("/files/" + name, data)
        return URL(filePath: "/files/" + name)
    }

    func testKnownVectors() throws {
        let store = MockFileStore()
        let hasher = SHA256Hasher(fileSystem: store)
        XCTAssertEqual(
            try hasher.hash(write("empty", Data(), store: store)),
            "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855"
        )
        XCTAssertEqual(
            try hasher.hash(write("abc", Data("abc".utf8), store: store)),
            "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"
        )
    }

    func testFilesLargerThanOneChunkHashTheWholeContent() throws {
        let store = MockFileStore()
        let size = SHA256Hasher.chunkSize * 2 + 7
        let one = write("one", Data(repeating: 0x61, count: size), store: store)
        var changed = Data(repeating: 0x61, count: size)
        changed[size - 1] = 0x62
        let two = write("two", changed, store: store)
        let hasher = SHA256Hasher(fileSystem: store)
        XCTAssertEqual(SHA256Hasher.chunkSize, 1_048_576)
        XCTAssertNotEqual(try hasher.hash(one), try hasher.hash(two))
        XCTAssertEqual(try hasher.hash(one), try hasher.hash(write("three", Data(repeating: 0x61, count: size), store: store)))
    }

    func testTheFingerprintTellsApartEndsAndNotTheMiddle() throws {
        let store = MockFileStore()
        let size = SHA256Hasher.endSize * 4
        let hasher = SHA256Hasher(fileSystem: store)
        let print = { (name: String, changed: Int?) throws -> String in
            var data = Data(repeating: 0x61, count: size)
            if let changed { data[changed] = 0x62 }
            return try hasher.fingerprint(self.write(name, data, store: store))
        }

        let plain = try print("plain", nil)

        XCTAssertEqual(try print("middle", size / 2), plain)
        XCTAssertNotEqual(try print("first", 0), plain)
        XCTAssertNotEqual(try print("last", size - 1), plain)
        XCTAssertThrowsError(try hasher.fingerprint(URL(filePath: "/files/missing")))
    }

    func testAMissingFileThrows() {
        let store = MockFileStore()
        XCTAssertThrowsError(try SHA256Hasher(fileSystem: store).hash(URL(filePath: "/files/missing")))
    }
}
