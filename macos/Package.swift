// swift-tools-version: 6.2
// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import PackageDescription

/// Zero-tolerance policy (docs/05): every compiler warning, deprecation included, is an error.
let strictSettings: [SwiftSetting] = [
    .treatAllWarnings(as: .error)
]

let package = Package(
    name: "MacGlanz",
    defaultLocalization: "en",
    platforms: [.macOS(.v26)],
    products: [
        .executable(name: "MacGlanz", targets: ["MacGlanzApp"]),
        .executable(name: "MacGlanzAgent", targets: ["MacGlanzAgent"]),
        // Not `macglanz`: on a case-insensitive disk (the macOS default) that is the same file as the
        // app's `MacGlanz`, and the build fails.
        .executable(name: "macglanz-cli", targets: ["MacGlanzCLITool"]),
        .executable(name: "macglanz-mcp", targets: ["MacGlanzMCPTool"]),
        .library(name: "MacGlanzCore", targets: ["MacGlanzCore"]),
        .library(name: "MacGlanzScan", targets: ["MacGlanzScan"]),
        .library(name: "MacGlanzClean", targets: ["MacGlanzClean"]),
        .library(name: "MacGlanzSystem", targets: ["MacGlanzSystem"]),
        .library(name: "MacGlanzUI", targets: ["MacGlanzUI"]),
        .library(name: "MacGlanzCLI", targets: ["MacGlanzCLI"]),
        .library(name: "MacGlanzMCP", targets: ["MacGlanzMCP"]),
        .library(name: "MacGlanzRuntime", targets: ["MacGlanzRuntime"])
    ],
    targets: [
        // Models, protocols, rules, protected paths, ignore list (docs/03).
        .target(
            name: "MacGlanzCore",
            swiftSettings: strictSettings
        ),
        // Read-only scanners and the bundled rules (copy of the repository's rules/).
        .target(
            name: "MacGlanzScan",
            dependencies: ["MacGlanzCore"],
            resources: [.copy("Resources/rules")],
            swiftSettings: strictSettings
        ),
        // Trash-first Cleaner, history, undo, Shredder.
        .target(
            name: "MacGlanzClean",
            dependencies: ["MacGlanzCore"],
            swiftSettings: strictSettings
        ),
        // SystemOps (docs/03): health check, maintenance tasks, processes. Reads the system.
        .target(
            name: "MacGlanzSystem",
            dependencies: ["MacGlanzCore"],
            swiftSettings: strictSettings
        ),
        // The one engine graph the three programs share (SPEC-024).
        .target(
            name: "MacGlanzRuntime",
            dependencies: ["MacGlanzCore", "MacGlanzScan", "MacGlanzClean", "MacGlanzSystem"],
            swiftSettings: strictSettings
        ),
        .target(
            name: "MacGlanzUI",
            dependencies: ["MacGlanzCore"],
            resources: [.process("Resources")],
            swiftSettings: strictSettings
        ),
        .executableTarget(
            name: "MacGlanzApp",
            dependencies: ["MacGlanzUI", "MacGlanzCore", "MacGlanzScan", "MacGlanzClean", "MacGlanzSystem", "MacGlanzRuntime"],
            swiftSettings: strictSettings
        ),
        // The separate LSUIElement menu bar agent (SPEC-010 REQ-MBA-01/04/05): talks to the main
        // app over XPC, or reads light metrics itself when the app is not running.
        .executableTarget(
            name: "MacGlanzAgent",
            dependencies: ["MacGlanzCore", "MacGlanzClean", "MacGlanzSystem"],
            resources: [.process("Resources")],
            swiftSettings: strictSettings
        ),
        // The `macglanz-cli` command layer (SPEC-011): parsing and commands over Core protocols only.
        .target(
            name: "MacGlanzCLI",
            dependencies: ["MacGlanzCore"],
            swiftSettings: strictSettings
        ),
        // The `macglanz-cli` executable: the CLI's composition root, nothing else.
        .executableTarget(
            name: "MacGlanzCLITool",
            dependencies: ["MacGlanzCLI", "MacGlanzCore", "MacGlanzScan", "MacGlanzClean", "MacGlanzSystem", "MacGlanzRuntime"],
            swiftSettings: strictSettings
        ),
        // The MCP server (SPEC-016): JSON-RPC tools over stdio for AI agents.
        .target(
            name: "MacGlanzMCP",
            dependencies: ["MacGlanzCore", "MacGlanzScan"],
            swiftSettings: strictSettings
        ),
        // The `macglanz-mcp` executable: the server's composition root, nothing else.
        .executableTarget(
            name: "MacGlanzMCPTool",
            dependencies: ["MacGlanzMCP", "MacGlanzCore", "MacGlanzScan", "MacGlanzClean", "MacGlanzSystem", "MacGlanzRuntime"],
            swiftSettings: strictSettings
        ),
        // Fakes for tests only (docs/05 §2, LSP).
        .target(
            name: "TestingUtilities",
            dependencies: ["MacGlanzCore", "MacGlanzClean"],
            swiftSettings: strictSettings
        ),
        .testTarget(
            name: "MacGlanzCoreTests",
            dependencies: ["MacGlanzCore", "MacGlanzSystem", "TestingUtilities"],
            swiftSettings: strictSettings
        ),
        .testTarget(
            name: "MacGlanzScanTests",
            dependencies: ["MacGlanzCore", "MacGlanzScan", "MacGlanzSystem", "TestingUtilities"],
            swiftSettings: strictSettings
        ),
        .testTarget(
            name: "MacGlanzCleanTests",
            dependencies: ["MacGlanzCore", "MacGlanzClean", "MacGlanzSystem", "TestingUtilities"],
            swiftSettings: strictSettings
        ),
        .testTarget(
            name: "MacGlanzSystemTests",
            dependencies: ["MacGlanzCore", "MacGlanzClean", "MacGlanzScan", "MacGlanzSystem", "TestingUtilities"],
            swiftSettings: strictSettings
        ),
        .testTarget(
            name: "MacGlanzRuntimeTests",
            dependencies: ["MacGlanzRuntime", "MacGlanzCore", "TestingUtilities"],
            swiftSettings: strictSettings
        ),
        .testTarget(
            name: "MacGlanzCLITests",
            dependencies: ["MacGlanzCLI", "MacGlanzCore", "MacGlanzScan", "MacGlanzClean", "MacGlanzSystem", "TestingUtilities"],
            swiftSettings: strictSettings
        ),
        .testTarget(
            name: "MacGlanzUITests",
            dependencies: ["MacGlanzUI", "MacGlanzCore", "MacGlanzScan", "MacGlanzClean", "TestingUtilities"],
            swiftSettings: strictSettings
        ),
        .testTarget(
            name: "MacGlanzMCPTests",
            dependencies: ["MacGlanzMCP", "MacGlanzCore", "MacGlanzScan", "MacGlanzClean", "TestingUtilities"],
            swiftSettings: strictSettings
        )
    ]
)
