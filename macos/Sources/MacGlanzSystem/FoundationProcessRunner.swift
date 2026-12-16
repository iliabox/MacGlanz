// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation

/// Runs a allowed command with `Process`: fixed executable and arguments, no shell, no root
/// (SPEC-008 REQ-PRF-02). Output and errors are read together.
public struct FoundationProcessRunner: ProcessRunning {
    public init() {}

    public func run(_ command: AllowedCommand) async throws -> ProcessOutput {
        try await Task.detached(priority: .utility) {
            let process = Process()
            process.executableURL = URL(filePath: command.executable)
            process.arguments = command.arguments
            let pipe = Pipe()
            process.standardOutput = pipe
            process.standardError = pipe
            try process.run()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            return ProcessOutput(exitCode: process.terminationStatus, output: String(bytes: data, encoding: .utf8) ?? "")
        }.value
    }
}
