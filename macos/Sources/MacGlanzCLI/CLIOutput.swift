// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore

/// JSON as the history file writes it: ISO 8601 dates (SPEC-011 §4).
enum CLIJSON {
    static func encode(_ value: some Encodable) throws -> String {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        // JSONEncoder always writes UTF-8.
        return (String(bytes: try encoder.encode(value), encoding: .utf8) ?? "") + "\n"
    }

    static func decode<Value: Decodable>(_ type: Value.Type, from data: Data) throws -> Value {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(type, from: data)
    }
}

/// Human-readable text. The CLI speaks English, so scripts and logs read the same everywhere.
enum CLIText {
    private static let locale = Locale(identifier: "en")

    /// Said when the managed config allows only dry runs (SPEC-022 REQ-SEC-07).
    static let managedDryRun = "Dry run enforced by your organization: nothing was moved.\n"

    static func size(_ bytes: Int64) -> String {
        bytes.formatted(.byteCount(style: .file).locale(locale))
    }

    static func count(_ number: Int, _ noun: String) -> String {
        number == 1 ? "1 \(noun)" : "\(number) \(noun)s"
    }

    static func path(_ url: URL) -> String {
        PathMath.path(of: url)
    }

    static func date(_ date: Date) -> String {
        date.ISO8601Format()
    }

    /// Size right-aligned in a fixed column, then the path.
    static func row(_ bytes: Int64, _ url: URL) -> String {
        let size = size(bytes)
        return String(repeating: " ", count: max(0, 10 - size.count)) + size + "  " + path(url)
    }

    /// Said after a row whose removal frees less than the size shown.
    static func shared(_ bytes: Int64, freeable: Int64) -> String {
        freeable < bytes ? "  (sure to free only \(size(freeable)))" : ""
    }

    /// Failed items are a failure, skipped ones are not (SPEC-011), unless a damaged ignore list
    /// stopped everything: a script must not take that for a finished clean.
    static func exitCode(of operation: CleanOperation, console: any Console) -> ExitCode {
        if operation.isBlockedByIgnoreList {
            warnings(["the ignore list (ignore.json) is damaged, so nothing is moved. Restore or delete it and try again."], to: console)
            return .failure
        }
        return operation.results.contains { $0.status == .failed } ? .failure : .success
    }

    static func warnings(_ warnings: [String], to console: any Console) {
        for warning in warnings {
            console.log("warning: \(warning)\n")
        }
    }
}
