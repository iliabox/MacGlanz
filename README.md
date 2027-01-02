# MacGlanz

**MacGlanz: a free, open-source Mac cleaner, secure by design.**

It finds junk, large and duplicate files, and removes apps together with their leftovers.

[![CI](https://github.com/iliabox/MacGlanz/actions/workflows/ci.yml/badge.svg)](https://github.com/iliabox/MacGlanz/actions/workflows/ci.yml)
[![License](https://img.shields.io/github/license/iliabox/MacGlanz)](LICENSE)
[![Swift 6.2](https://img.shields.io/badge/swift-6.2-orange?logo=swift)](https://swift.org)
[![macOS 26+](https://img.shields.io/badge/macos-26%2B-black?logo=apple)](https://developer.apple.com/macos/)
[![Notarized by Apple](https://img.shields.io/badge/notarized-by%20Apple-brightgreen)](https://developer.apple.com/documentation/security/notarizing-macos-software-before-distribution)

![The MacGlanz window on the Smart Scan screen, with a sidebar of tools, a Scan button, a storage bar and summary cards](assets/screenshot-smartscan.png)

## Why MacGlanz

- **Trash first, with Undo.** You confirm before files are cleaned, and they go to the Trash.
  Undo puts them back until you empty the Trash. Automatic cleaning is off until you turn it on.
  The one permanent deletion is the Shredder: off by default, one file at a time, and it asks twice.
- **Checked again before the move.** A scan can be old. Right before cleaning, MacGlanz checks
  protected paths and your ignore list again. For junk, temporary, large and duplicate files it
  also checks that the file is still the one it scanned.
- **Protected paths.** MacGlanz does not move to the Trash or shred anything in macOS system
  folders, your Keychains, Mail, Messages, Calendars, contacts, iCloud Drive or SSH and GnuPG keys
  ([full list](rules/README.md#safety-levels)).
- **No network code.** The app, the command line tool and the MCP server do not connect to the
  internet. A [check in CI](scripts/check-offline.sh) fails the build if network code appears.
- **AI agents need your yes.** An agent can clean only after you approve the request in MacGlanz,
  or allow a size-limited policy for safe items. This has
  [limits](SECURITY.md#ai-assistants-what-the-approval-protects).

## Install

You need macOS 26 or later on a Mac with Apple Silicon (tested up to 27.3).

1. Open the [latest release](https://github.com/iliabox/MacGlanz/releases/latest).
2. Download `MacGlanz-<version>.zip` and `checksums-<version>.txt` into the same folder.
3. In Terminal, go to that folder and check the download. Look for `OK` next to the zip name:

   ```bash
   shasum -a 256 --ignore-missing -c checksums-*.txt
   ```

4. Unzip and move `MacGlanz.app` to your Applications folder.

The release app is signed with a Developer ID and notarized by Apple. The checksum shows that the
file arrived unchanged. It comes from the same page, so it does not prove who made the file.

**Full Disk Access** is optional. Without it, macOS keeps MacGlanz out of some folders, such as the
Safari cache, so scans and sizes can be incomplete. To grant it, open System Settings → Privacy &
Security → Full Disk Access.

## The two editions

The Mac App Store requires the macOS App Sandbox. A sandboxed app reads only its own data and the
folders you choose. It cannot manage other apps or run system tools.

|  | Direct download | Mac App Store edition |
|---|---|---|
| What it reads | Your home folder; Full Disk Access is optional | Only the folders you choose |
| Large and old files, space map, duplicates, similar photos | Yes | In the chosen folders |
| Cloud storage usage | Yes | Where a chosen folder contains the cloud folders |
| Remove the local copy of a cloud file | Yes | — |
| Changes: what grew or shrank between scans | Yes | — |
| Trash, History and Undo, activity log, ignore list, preview | Yes | Yes |
| Shredder (off by default), scheduled scan while the app is open | Yes | Yes |
| System junk, browser data, automatic cleaning, extra rules | Yes | — |
| Uninstaller, leftovers, login items | Yes | — |
| Health check, maintenance, processes, permissions audit, recent items | Yes | — |
| Menu bar item, command line tool, MCP server | Yes | — |

## What it does

- **Smart Scan:** finds junk by public rules; you review the list, then clean.
- **Large files and space map:** shows large and old files and a treemap of your disk.
- **Duplicates and similar photos:** finds identical files and look-alike photos.
- **Cloud storage:** shows what cloud folders use and can remove the local copy of one item.
- **Applications:** uninstalls apps with their leftovers and lists login items.
- **Performance:** checks disk, memory and battery, runs a few safe tasks and lists heavy processes.
- **Privacy:** moves browser data to the Trash, clears recent items and audits app permissions.
- **History and Changes:** undo past cleans and see how disk usage changes.
- **Activity log:** an exportable, hash-chained record with [known limits](SECURITY.md#the-activity-log).
- **Menu bar and schedule:** quick status, quick scans and scheduled scans.

## Command line and AI agents

Releases also have `macglanz-cli-<version>.zip` with `macglanz-cli` and the MCP server
`macglanz-mcp`. Keep the files in that folder together. Run these inside it:

```bash
./macglanz-cli --help
./macglanz-cli rules list
./macglanz-cli scan --module junk
```

`scan` prints a report id. Use it to preview a clean; `--dry-run` moves nothing:

```bash
./macglanz-cli clean --report <report-id> --dry-run
```

To connect an AI agent, add the server to its MCP settings. Use the full path on your Mac:

```json
{
  "mcpServers": {
    "macglanz": { "command": "/path/to/cli-dist/macglanz-mcp" }
  }
}
```

Scans and other read-only tools need no approval, so the agent can see file names and sizes. What it
does with them depends on the agent. To approve cleaning, keep MacGlanz running and turn on
**Show MacGlanz in the menu bar** and **Start the menu bar agent at login** in Settings.

The approval does **not** protect against an agent that can run commands as you or control your
screen. Read [what it protects](SECURITY.md#ai-assistants-what-the-approval-protects) first.

## Build from source

You need Xcode with Swift 6.2 or later. CI and releases use Xcode 27.

```bash
cd macos
swift run MacGlanz
swift test
```

The project has 1,000+ tests. The 97% coverage gate counts internal code only, not the screens or
the thin macOS adapters ([details](CONTRIBUTING.md#tests-and-coverage)). More commands, packaging
and the code layout are in [macos/README.md](macos/README.md).

## Cleaning rules

What counts as junk is defined in public JSON files in [`rules/`](rules/).
[rules/README.md](rules/README.md) explains the format and how to add a rule.

## Contributing

Issues and ideas are welcome. Pull requests are merged after you accept the [CLA](CLA.md).
Start with [CONTRIBUTING.md](CONTRIBUTING.md).

## Free forever

Official MacGlanz releases are free and will stay free, including the App Store edition: no paid features, no subscriptions, no ads, no affiliate links, no data collection. Donations are welcome and unlock nothing.

<a href="https://buymeacoffee.com/stirling"><img src="https://img.buymeacoffee.com/button-api/?text=Buy%20me%20a%20coffee&emoji=%E2%98%95&slug=stirling&button_colour=FFDD00&font_colour=000000&font_family=Cookie&outline_colour=000000&coffee_colour=ffffff" alt="Buy Me a Coffee" height="20"></a>

## Project status

MacGlanz is a non-commercial project maintained in spare time. Issues are read, but there is no promised response time. Security reports come first: see [SECURITY.md](SECURITY.md).

## Support

Write to support@macglanz.com or see [SUPPORT.md](SUPPORT.md).

## License, privacy, trademarks

- **License:** [GPL-3.0-only](LICENSE) for this repository and the direct downloads, with
  [no warranty](TERMS.md). The App Store edition is under
  [Apple's Standard EULA](https://www.apple.com/legal/internet-services/itunes/dev/stdeula/). See [NOTICE](NOTICE).
- **Privacy:** MacGlanz collects nothing. See the [Privacy Policy](PRIVACY.md).
- **Trademarks:** forks need their own name and icon. See [TRADEMARKS.md](TRADEMARKS.md).
