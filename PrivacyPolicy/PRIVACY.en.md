# Privacy Policy

This policy covers MacGlanz, both the direct download and the Mac App Store edition, made by Ilia Bulychov.

## We collect nothing

MacGlanz has **no analytics, no telemetry, no accounts and no ads**, and it makes **no network calls**. Nothing about you or your files is sent to us or to anyone else. If you turned on sharing with app developers in macOS System Settings, Apple may give the developer crash reports; Apple collects them, not the app.

## What is kept on your Mac, and for how long

| What | File or folder | How long |
|---|---|---|
| History of cleans: paths, sizes and where each item went in the Trash, for Undo | `history.json` | 90 days; older cleans are removed at the next clean |
| Activity log: scans, cleans, Undo, settings changes and other actions, with file paths where they apply | `audit.jsonl` | 90 days; older entries are removed when the app starts |
| Disk snapshots, saved after a Smart Scan for the Changes screen: paths and sizes of up to 100,000 largest files | `snapshots/` | The two newest, the last of each day for 30 days, then one a week for 12 weeks |
| Ignored items: the paths you excluded | `ignore.json` | Until you remove them in Settings |
| Settings, such as language and schedule | preferences | Until you delete them |

## Mac App Store edition

Everything above is inside the app’s own container: `~/Library/Containers/dev.aistra.macglanz.mas/Data/Library/Application Support/dev.aistra.macglanz/`, settings in `~/Library/Containers/dev.aistra.macglanz.mas/Data/Library/Preferences/`.

The app reads only its container and the folders you choose. For each chosen folder it keeps the name and a security-scoped bookmark (`folder-grants.json`), so the choice survives a restart. Remove a folder in Settings → Folders, and the bookmark is deleted.

To delete everything: quit the app, move it to the Trash, then delete `~/Library/Containers/dev.aistra.macglanz.mas/` (in Finder: Go → Go to Folder).

## Direct download

The files above are in `~/Library/Application Support/dev.aistra.macglanz/`, settings in `~/Library/Preferences/dev.aistra.macglanz.plist`.

| What | File or folder | How long |
|---|---|---|
| Scan reports saved by `macglanz-cli` and `macglanz-mcp` | `reports/` | 90 days; older ones are removed when a new one is saved |
| AI assistant requests, your answers and allowed policies | `mcp-pending.json`, `mcp-decisions.json`, `agent-policies.json` | A request until it is answered or replaced; the last 100 answers; policies until you revoke them |

Full Disk Access is optional. It lets the app read caches and logs, and you can turn it off in System Settings → Privacy & Security → Full Disk Access. MacGlanz also reads browser data and the list of app permissions on your Mac to show them; this stays on your Mac.

### To delete everything

1. Turn off “Start the menu bar agent at login” in Settings. If you set a schedule with the command line tool, run `macglanz-cli schedule remove`.
2. Quit MacGlanz and move it to the Trash.
3. Delete the folder `~/Library/Application Support/dev.aistra.macglanz/` and the file `~/Library/Preferences/dev.aistra.macglanz.plist`.
4. Remove MacGlanz from Full Disk Access in System Settings.

## Outside the app

Files you move to the Trash stay there until the Trash is emptied. Reports you export stay where you saved them. Links to this policy, to GitHub and, in the direct download only, to Buy Me a Coffee open in your browser when you click them; those sites have their own privacy policies.

Questions: support@macglanz.com — [GitHub](https://github.com/iliabox/MacGlanz).

---

© 2026 Ilia Bulychov
