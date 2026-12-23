// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import MacGlanzCore

/// A ready-made instruction the client can ask for, announced and served from one declaration.
struct MCPPrompt: Sendable {
    let name: String
    let description: String
    let text: String

    static let all: [MCPPrompt] = [
        MCPPrompt(
            name: "safe-cleanup",
            description: "scan → plan_clean → human approves → clean → undo available",
            text: "Scan with the scan tool, propose the plan with plan_clean, show the plan to the human, "
            + "and only when the human approves in the MacGlanz app and gives you the code shown there call "
            + "clean with the confirmToken and that code as humanCode. Undo stays available via the undo tool."
        ),
        MCPPrompt(
            name: "weekly-maintenance",
            description: "health + scan report, no destructive action",
            text: "Read macglanz://health, run a scan, and report what would be cleaned; destructive "
            + "actions still need plan_clean + human approval or a pre-authorized policy."
        )
    ]
}
