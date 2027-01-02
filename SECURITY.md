# Security Policy

## Supported versions

Security fixes go into the latest [release](https://github.com/iliabox/MacGlanz/releases).
Please update before you report a problem.

## Reporting a vulnerability

Please do not open a public issue. Report it privately:

- on GitHub: [Report a vulnerability](https://github.com/iliabox/MacGlanz/security/advisories/new), or
- by email: support@macglanz.com

Please include the MacGlanz and macOS versions, the steps to reproduce the problem and what an
attacker could do with it. Reports about files that MacGlanz removes although it should keep them
are welcome here too.

## AI assistants: what the approval protects

`macglanz-mcp` moves files to the Trash for an AI assistant only after you say yes in the MacGlanz
app: **Approve** on the request, then the code typed into the chat; or **Allow** on a policy created
with `macglanz-cli policy allow`. The yes is kept in the memory of the running app and passed to
`macglanz-mcp` over XPC, after it has checked that the app is signed by the same team. A file can
only say no: writing `mcp-decisions.json` or `agent-policies.json` approves nothing. If the app or
the menu bar agent cannot be reached, the answer is no. Allowed policies are forgotten when the app
quits.

This is meant for an assistant that works through MacGlanz's tools and can read and write your
files. It does **not** protect against:

- **An assistant that can run commands as you.** It does not need MacGlanz: it can delete files
  itself, or run `macglanz-cli clean --yes`.
- **An assistant that can control your screen** (computer use, Accessibility): it can press
  Approve and Allow as you would.
- **Builds without a team signature** (built from source, ad-hoc signed): only the app's signing
  identifier is checked, and any program can claim it.
- **A replaced `macglanz-mcp`.** The check is made by `macglanz-mcp` itself, so whoever can swap
  that program or your assistant's configuration can remove it.

In the Mac App Store variant, which has no menu bar agent, and whenever the app is not running,
assistants cannot clean at all. A `macglanz-mcp` you built yourself is accepted only when signed
with the identifier `dev.aistra.macglanz.mcp`.

## The activity log

MacGlanz records scans and cleans in an append-only, hash-chained log. The chain has no key: it
shows that a line in the middle was edited, not a change to the last line, lines cut off the end, or
a log rewritten as a whole. It is a record of what MacGlanz did, not proof against someone who can
write your files.
