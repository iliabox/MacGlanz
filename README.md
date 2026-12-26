# MacGlanz — an open-source Mac cleaner

It keeps your Mac fast and tidy: finds junk, large and duplicate files, frees disk space,
and removes apps together with their leftovers — always showing what it will delete
before it deletes anything (Trash-first, with undo).

[![CI](https://github.com/iliabox/MacGlanz/actions/workflows/ci.yml/badge.svg)](https://github.com/iliabox/MacGlanz/actions/workflows/ci.yml)
[![Coverage](https://codecov.io/gh/iliabox/MacGlanz/branch/main/graph/badge.svg)](https://codecov.io/gh/iliabox/MacGlanz)
[![License](https://img.shields.io/github/license/iliabox/MacGlanz)](LICENSE)
[![Swift 6.2](https://img.shields.io/badge/swift-6.2-orange?logo=swift)](https://swift.org)
[![macOS 26+](https://img.shields.io/badge/macos-26%2B-black?logo=apple)](https://developer.apple.com/macos/)
<a href="https://buymeacoffee.com/stirling"><img src="https://img.buymeacoffee.com/button-api/?text=Buy%20me%20a%20coffee&emoji=%E2%98%95&slug=stirling&button_colour=FFDD00&font_colour=000000&font_family=Cookie&outline_colour=000000&coffee_colour=ffffff" alt="Buy Me a Coffee" height="20"></a>

![MacGlanz Smart Scan](assets/screenshot-smartscan.png)

MacGlanz is a native macOS app (SwiftUI, Swift 6) for keeping a Mac clean, fast, and private.
It is fully open source, has no telemetry, and is **Trash-first**: nothing is ever erased
permanently by default — cleaning moves items to the Trash, and every action is recorded
in an append-only audit log with undo.

## What it does

- **Smart Scan → Review → Clean → Undo** — rule-based junk scan, a review table where you
  pick what to remove, Trash-first cleaning with dry-run, history and undo.
- **Storage** — a Space Map treemap of your disk with Quick Look/Reveal, plus Large & Old
  Files lists.
- **Duplicates** — finds duplicate files by SHA-256 hash with a keep-one workflow.
- **Applications** — uninstalls apps together with their leftover files, lists orphan
  leftovers, and shows login items (read-only).
- **Performance & maintenance** — health check (disk / RAM / battery), a whitelist of safe
  maintenance tasks, and a list of heavy processes.
- **Privacy** — clears browser data and audits TCC permissions.
- **Menu bar agent** — a lightweight menu bar extra for quick scans and stats.
- **`macglanz-cli` CLI** — `scan`, `clean --dry-run`, `history`, `undo`, and more over the same
  modules as the app (`swift run macglanz-cli -- --help`).
- **`macglanz-mcp`** — an MCP server so AI agents can plan a dry-run scan and, only with a
  human-confirmed token, clean — Trash-first and fully audit-logged. Your yes comes from the running
  app over XPC, which needs the menu bar agent to be on; [what this does not
  protect against](SECURITY.md#ai-assistants-what-the-approval-protects).

## The two editions

The Mac App Store requires the macOS App Sandbox. There an app reads only its own container
and the folders you choose, and cannot work with other apps or run system tools, so the two
editions differ.

|  | MacGlanz (direct download) | Glanz for Mac (Mac App Store) |
|---|---|---|
| What it reads | Your home folder; Full Disk Access is optional | Only the folders you choose |
| Large and old files | Yes | In the chosen folders |
| Space map | Yes | In the chosen folders |
| Duplicates and similar photos | Yes | In the chosen folders |
| Cloud storage usage | Yes | Where a chosen folder contains the cloud folders |
| Move to Trash, History and Undo | Yes | Yes |
| Activity log with export | Yes | Yes |
| Ignore list and preview without moving | Yes | Yes |
| Shredder for a single file (off by default) | Yes | Yes |
| Scheduled scan while the app is open | Yes | Yes |
| System junk cleanup, browser caches, temporary files, Trash size | Yes | — |
| Automatic cleaning of safe items | Yes | — |
| Extra cleaning rules from JSON files | Yes | — |
| Uninstaller, leftovers of removed apps, login items | Yes | — |
| Health check, maintenance tasks, processes | Yes | — |
| Browser data, recent items, permissions audit | Yes | — |
| Menu bar item and agent | Yes | — |
| Command line tool and MCP server for AI assistants | Yes, a separate download | — |
| Price | Free | Free |
| License | GPL-3.0-only | Apple’s Standard EULA |

## Requirements

macOS 26 or later on Apple Silicon — every version with the Liquid Glass design (26.x and 27.x,
tested up to 27.3) — and Xcode 26+ (Swift 6.2) to build. For system-wide junk the app needs
**Full Disk Access** — it asks for it during onboarding.

## Build and run

```bash
cd macos
swift run MacGlanz         # build and launch the app
swift run macglanz-cli     # the CLI (try: swift run macglanz-cli -- --help)
swift run macglanz-mcp     # the MCP server for AI agents (stdio transport)
swift build                # build everything
swift test                 # run the test suite
swiftlint lint --strict --config ../.swiftlint.yml   # lint
open Package.swift         # open the package in Xcode
```

To distribute a `.app` locally: `bash scripts/package-app.sh [version]` (see the script header
for signing/notarization via environment variables — credentials never enter the repo).

## Adding new scan paths (cleaning rules)

Cleaning targets are defined as public, versioned JSON rules in [`rules/`](rules/) — one file
per domain (`system.json`, `browsers.json`, `xcode.json`, `tmp.json`). Each rule has a
`rootPath`, a glob `pattern`, a human-readable `summary`, and a `safety` level
(`safe` / `caution` / `neverAuto`).

**Read [`rules/README.md`](rules/README.md) for the full schema, the protected paths you
must never target, and a step-by-step example of adding a rule.** In short:

1. Add your rule to the matching file in `rules/` (or create a new domain file), using the
   narrowest `rootPath` that covers the target and the strictest sensible `safety` level.
2. Copy the changed file into `macos/Sources/MacGlanzScan/Resources/rules/` — the bundled
   copy must stay identical (a test enforces this).
3. Validate: `python3 -m json.tool rules/your-file.json` and `swift test --filter RuleSet`.
4. Open a PR — CI validates every `rules/*.json` and runs the full test suite.

## Repository layout

```
macos/              Swift package: the app, menu bar agent, core/scan/clean/system libraries,
                    CLI + MCP server, UI, help book (7 languages), and the test suite
rules/              JSON cleaning rules (public and versioned; schema and how-to in rules/README.md)
scripts/            packaging (package-app.sh), branding renderer, CI helper checks
site/               project website: landing page and privacy policy
assets/branding/    SVG sources for the app and menu bar icons (rendered by scripts/render-branding.mjs)
.github/workflows/  CI (lint, build, test, coverage gate) and the release workflow
```

See [`macos/README.md`](macos/README.md) for the module-by-module layout of the Swift package.

## Safety model

- Cleaning is always Trash-first; permanent deletion (shredding) is an explicit, separate action.
- Protected paths (`/System`, `/usr`, `/bin`, `/sbin`, `/private/etc`, `/Library/Apple`, `/dev`,
  `~/Library/Keychains`, `~/Library/Mail`, `~/Library/Messages`, …) are read-only for all write
  operations and are skipped at clean time regardless of rules.
- The user's ignore list (paths, rule ids, categories) is honored by every scanner and by the Cleaner.
- Every scan and clean is written to an append-only, hash-chained audit log. The chain has no key:
  it shows that a line in the middle was edited, not a change to the last line, lines cut off the
  end, or a log rewritten as a whole. It is a record of what MacGlanz did, not proof against
  someone who can write your files.

## Project status

MacGlanz is a non-commercial project maintained in spare time. Issues are read, but there is
no promised response time. Security reports come first: see [SECURITY.md](SECURITY.md).

## Contributing

Issues and ideas are welcome. Pull requests — new cleaning rules, bug fixes, translations
(the app ships in en, uk, pt-PT, es, fr, de, it), docs — are merged only after their author
has accepted the [CLA](CLA.md) by ticking a box; [CONTRIBUTING.md](CONTRIBUTING.md) explains why. CI must stay
green: SwiftLint (strict, zero warnings), `swift build`, `swift test` with a coverage gate,
JSON validation of all rules, license-header and localization checks.

The coverage gate (97%) counts the app's internal code only. The SwiftUI screens and the thin
adapters that only call macOS are left out (see [`scripts/check-coverage.sh`](scripts/check-coverage.sh),
which also prints the figure with them in).

## License

Official MacGlanz releases are free and will stay free, including the App Store edition: no
paid features, no subscriptions, no ads. Donations are welcome and unlock nothing.

- **This repository and the direct downloads:** [GPL-3.0-only](LICENSE). Whoever
  distributes the code or a work based on it must make the corresponding source available
  under GPL-3.0.
- **App Store edition** ("Glanz for Mac"): released by the rights holder, Ilia Bulychov,
  under [Apple's Standard EULA](https://www.apple.com/legal/internet-services/itunes/dev/stdeula/).

Terms of Use for the code and the direct downloads are in [TERMS.md](TERMS.md): the Software is provided "as is", with no warranty,
entirely at your own risk. See [NOTICE](NOTICE) for attribution requirements and
[TRADEMARKS.md](TRADEMARKS.md) for the names and icons.
