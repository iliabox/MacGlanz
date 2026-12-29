# Adding cleaning rules

Cleaning targets are defined as public, versioned JSON rules in this directory. The UI shows
which rule found each file, and the community can add rules by PR. This document is the
practical how-to and the authoritative schema reference.

## File layout

- One JSON file per domain: `system.json`, `browsers.json`, `xcode.json`, `packages.json`, …
- `packages.json` holds package manager caches. Its `safe` rules carry `minAgeDays` 30, and the
  review list leaves the category unchecked.
- A file is a JSON object `{"rules": [...]}` (a bare array is also accepted).
- Every `rules/*.json` is validated in CI (`.github/workflows/ci.yml`) and covered by
  `BundledRulesTests`, so a malformed file fails the build loudly — never silently ignored.

## Rule schema

```json
{
  "rules": [
    {
      "id": "xcode.derived-data",
      "summary": "Xcode build cache (DerivedData)",
      "safety": "safe",
      "rootPath": "~/Library/Developer/Xcode/DerivedData",
      "pattern": "**"
    }
  ]
}
```

| Field | Required | Meaning |
|---|---|---|
| `id` | yes | Unique, dot-namespaced identifier, e.g. `browsers.chrome.cache`. Duplicate ids across files are a load error. |
| `summary` | yes | Human-readable text shown in the review UI next to every found item. |
| `safety` | yes | `safe` \| `caution` \| `neverAuto` (see below). |
| `rootPath` | yes | Absolute path; `~` expands to the user's home. A rule matches only paths under its root. A missing root yields zero items, not an error. |
| `pattern` | yes | Glob matched against the path **relative to `rootPath`**. `*` = any chars except `/`; `**` = any chars including `/`; `?` = one char except `/`. Regex metacharacters in paths are escaped before glob translation. |
| `skipWhileRunning` | no | Bundle ids, e.g. `["com.apple.Safari"]`. While one of these apps runs, or when that cannot be told, an automatic clean only reports the rule's items. |
| `skipWhileProcess` | no | The same by process name, for tools that are not apps, e.g. `["xcodebuild"]`. |
| `minAgeDays` | no | An automatic clean takes an item only when nothing in it changed for this many days (a folder counts by its newest file). An age that cannot be told means the item is only reported. Used for logs. |

The optional fields concern automatic cleaning only (the schedule and agent policies). A clean you
start yourself is not changed by them.

Rules from a `rules.d` folder (plugins) are never cleaned automatically, whatever their `safety`:
the schedule and agent policies only report what they find.

## Safety levels

| Level | Behavior |
|---|---|
| `safe` | Included in Smart Scan; cleaned on explicit user confirmation. |
| `caution` | Included in Smart Scan, but flagged as caution in the UI. |
| `neverAuto` | Excluded from Smart Scan by default; requires an explicit per-rule opt-in. Use for risky targets. |

Never add a rule whose root is a protected path (`/System`,
`/usr`, `/bin`, `/sbin`, `/private/etc`, `/Library/Apple`, `/dev`, `~/Library/Keychains`,
`~/Library/Mobile Documents`, `~/Library/Mail`, `~/Library/Messages`,
`~/Library/Calendars`, `~/Library/Application Support/AddressBook`, `~/.ssh`, `~/.gnupg`, or an
Apple container in `~/Library/Containers` or `~/Library/Group Containers`). Protected paths are read-only for all write operations and are skipped at clean time regardless of rules.

## How to add a rule

1. Create a branch and add your rule to the matching domain file (or create a new one,
   e.g. `rules/adobe.json`).
2. Prefer the narrowest `rootPath` that covers the target — broad roots make scans slower and
   reviews noisier.
3. Pick the strictest sensible `safety` level. If unsure, use `caution`; use `neverAuto` for
   anything that could hold user data.
4. Copy the changed file into `macos/Sources/MacGlanzScan/Resources/rules/`. The bundled copy
   must stay identical (a test enforces this).
5. Validate locally:
   ```bash
   python3 -m json.tool rules/your-file.json > /dev/null
   cd macos
   swift test --filter RuleSetTests
   swift test --filter BundledRulesTests
   ```
6. Open a PR. CI validates the JSON and the rule engine tests must stay green.

## Example: adding a cache rule

```json
{
  "id": "browsers.edge.cache",
  "summary": "Microsoft Edge cache",
  "safety": "safe",
  "rootPath": "~/Library/Caches/Microsoft Edge",
  "pattern": "**"
}
```

Add it to `rules/browsers.json`. Note: browser caches are optional in the UI and off by
default — a new browser rule inherits that behavior unless the toggle logic is
extended deliberately.

## Edge cases to know

- Zero-byte files are never reported (size > 0 only).
- Items under the user's ignore list (paths, rule ids, categories) are excluded by every
  scanner and by the Cleaner.
- Files deleted between scan and clean get status `skipped`, not an error.
- Symlink loops are guarded by a visited-set during indexing.
