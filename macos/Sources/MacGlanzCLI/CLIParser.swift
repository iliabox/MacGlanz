// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation

/// Turns the arguments after the program name into a `CLICommand` (SPEC-011 §5: no dependency).
public enum CLIParser {
    /// Every command once (SPEC-024): a new one adds its syntax here.
    private static let commands: [any CommandSyntax.Type] = [
        ScanSyntax.self, CleanSyntax.self, DuplicatesSyntax.self, UninstallSyntax.self, UndoSyntax.self,
        HealthSyntax.self, HistorySyntax.self, RulesSyntax.self, ConfigSyntax.self, AuditSyntax.self,
        PolicySyntax.self, CancelSyntax.self, ScheduleSyntax.self
    ]

    public static func parse(_ arguments: [String], currentDirectory: URL, homeDirectory: URL) throws(UsageError) -> CLICommand {
        guard let name = arguments.first else { return .help }
        if ["help", "--help", "-h"].contains(name) { return .help }
        guard let command = commands.first(where: { $0.name == name }) else { throw UsageError("Unknown command '\(name)'.") }
        var rest = Arguments(Array(arguments.dropFirst()), command: name, currentDirectory: currentDirectory, homeDirectory: homeDirectory)
        return try command.parse(&rest)
    }
}

/// How one command is written on the command line.
protocol CommandSyntax: SendableMetatype {
    static var name: String { get }
    /// Reads what follows the command's name.
    static func parse(_ rest: inout Arguments) throws(UsageError) -> CLICommand
}
