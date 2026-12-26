# MacGlanz — macOS app

The Swift package with the app, the menu bar agent, the `macglanz-cli` CLI, the `macglanz-mcp`
server, and all supporting libraries.

Requirements: macOS 26 or later (Liquid Glass design; tested up to 27.3), Apple Silicon,
Xcode 26+ (Swift 6.2).

```bash
cd macos
swift run MacGlanz          # build and launch the app
swift run macglanz-cli      # the CLI (try: swift run macglanz-cli -- --help)
swift run macglanz-mcp      # the MCP server for AI agents, stdio transport
swift build                 # build everything
swift test                  # unit tests
swiftlint lint --strict --config ../.swiftlint.yml
open Package.swift          # work on it in Xcode (SwiftUI previews, debugging)
```

To package a `.app` locally, run `bash scripts/package-app.sh [version]` in the repository root.
The script header explains signing and notarization through environment variables; credentials never
enter the repository.

## Xcode project

For building, signing and uploading by hand there is `project.yml` in the repository root
([XcodeGen](https://github.com/yonaskolb/XcodeGen)); the generated project is not committed.

```bash
brew install xcodegen
xcodegen && open MacGlanz.xcodeproj    # in the repository root
```

- Scheme **MacGlanz Direct**: the version for direct download, with the menu bar agent.
- Scheme **MacGlanz App Store**: sandboxed, without the agent.

Product → Archive, then Distribute App. The version and build number are in `project.yml`
(`MARKETING_VERSION`, `CURRENT_PROJECT_VERSION`); run `xcodegen` again after changing it.

## Layout

```
Sources/MacGlanzCore/  models, protocols, protected paths, ignore list, rule engine (glob, RuleSet)
Sources/MacGlanzScan/  JunkScanner, DiskIndex, duplicate/orphan/leftover finders, bundled copy
                       of ../rules (kept identical by a test)
Sources/MacGlanzClean/ Cleaner (Trash-first), Trash service and restore, history, Shredder, audit log
Sources/MacGlanzSystem/ system integrations: launchctl, processes, health, maintenance, network throughput
Sources/MacGlanzApp/   @main App: composition root (window, Settings scene, commands)
Sources/MacGlanzAgent/ menu bar agent (MacGlanzAgent)
Sources/MacGlanzCLI/   the macglanz-cli command-line interface
Sources/MacGlanzCLITool/ executable entry point `macglanz-cli`
Sources/MacGlanzMCP/   MCP server: JSON-RPC tools over stdio, human confirmations, policies
Sources/MacGlanzMCPTool/ executable entry point `macglanz-mcp`
Sources/MacGlanzUI/    screens and components
  Model/               AppSection (sidebar), AppModel (UI state + actions), items
  Views/               all screens and shared components
  Resources/           String Catalog with 7 languages, app/menu bar icons
Sources/TestingUtilities/ fakes for tests: in-memory file system, spy Trash, temp folders
Tests/                 unit tests per module; real files only in temporary folders, never the real Trash
Help/                  bundled help book (7 languages)
```

To add a new cleaning target, edit the JSON rules in `../rules/` — see
[`../rules/README.md`](../rules/README.md). When you change a file there, copy it to
`Sources/MacGlanzScan/Resources/rules/` too; `BundledRulesTests` fails until both copies
are identical.
