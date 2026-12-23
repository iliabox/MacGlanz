// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCLI
import MacGlanzClean
import MacGlanzCore
import Synchronization
import TestingUtilities

/// Records what `macglanz-cli` writes and answers its questions from a script.
final class SpyConsole: Console {
    private struct State {
        var output: [String] = []
        var errors: [String] = []
        var questions: [String] = []
        var answers: [String]
    }

    private let state: Mutex<State>
    private let interactive: Bool

    /// Not interactive: like a script or a pipe, nobody can answer.
    init(answers: [String]? = nil) {
        state = Mutex(State(answers: answers ?? []))
        interactive = answers != nil
    }

    var output: String { state.withLock { $0.output.joined() } }
    var errors: String { state.withLock { $0.errors.joined() } }
    var questions: [String] { state.withLock { $0.questions } }

    func write(_ text: String) { state.withLock { $0.output.append(text) } }

    func log(_ text: String) { state.withLock { $0.errors.append(text) } }

    func ask(_ question: String) -> String? {
        guard interactive else { return nil }
        return state.withLock { state in
            state.questions.append(question)
            return state.answers.isEmpty ? nil : state.answers.removeFirst()
        }
    }
}

/// Fixed modules: `stub` returns the given items, `recording` records its context, `broken` cannot load.
struct FakeModules: ScanModuleProviding {
    let items: [ScanItem]
    let recorder = ContextRecordingScanner()

    var moduleNames: [String] { ["broken", "recording", "stub"] }
    var defaultScanModules: [String] { moduleNames }
    var defaultPlanModules: [String] { moduleNames }

    func scanner(for module: String, root: URL?) throws -> (any Scanning)? {
        switch module {
        case "stub": StubScanner(items: items)
        case "recording": recorder
        case "broken": throw RuleError.invalidFile(source: "x.json", reason: "bad")
        default: nil
        }
    }
}

/// The command layer over test fakes: an in-memory file tree, a spy Trash and an in-memory history.
struct CLIHarness {
    static let cwd = URL(filePath: "/work", directoryHint: .isDirectory)
    static let home = URL(filePath: "/Users/test", directoryHint: .isDirectory)

    let console: SpyConsole
    let trash: SpyTrashService
    let history: InMemoryHistoryStore
    let modules: FakeModules
    let cleaner: Cleaner
    let tool: CommandLineTool

    init(
        items: [ScanItem] = [], files: [URL: Data] = [:], answers: [String]? = nil,
        existing: [ScanItem] = [], failing: Set<URL> = [], restrictions: CleanRestrictions = .none
    ) {
        let fileSystem = MockFileStore()
        for item in existing { fileSystem.addFile(PathMath.path(of: item.path), size: item.size) }
        console = SpyConsole(answers: answers)
        trash = SpyTrashService(failing: failing)
        history = InMemoryHistoryStore()
        modules = FakeModules(items: items)
        let cleaner = Cleaner.testing(
            trash: trash, history: history, fileSystem: fileSystem, homeDirectory: URL(filePath: "/Users/test"),
            restrictions: restrictions
        )
        self.cleaner = cleaner
        tool = CommandLineTool(services: CLIServices(
            modules: modules, cleaner: cleaner, history: history, console: console,
            readFile: { url in
                guard let data = files[url] else { throw CocoaError(.fileReadNoSuchFile) }
                return data
            },
            audit: NoAuditLog(), policies: StubAgentPolicyStore(), approvals: StubApprovalBridge(),
            restrictions: restrictions, homeDirectory: Self.home, currentDirectory: Self.cwd
        ))
    }

    func run(_ arguments: String...) async -> ExitCode {
        await tool.run(arguments, currentDirectory: Self.cwd, homeDirectory: Self.home)
    }
}

enum CLIJSONFixture {
    static func decoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }

    static func encode(_ report: ScanReport) throws -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode(report)
    }

    static func item(_ path: String, size: Int64 = 1000) -> ScanItem {
        ScanItem(path: URL(filePath: path), size: size, category: .systemJunk, ruleID: "test.cache")
    }
}
