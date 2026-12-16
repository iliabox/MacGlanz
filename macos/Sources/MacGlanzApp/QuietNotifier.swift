// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import MacGlanzCore
@preconcurrency import UserNotifications

/// One local notification without sound (SPEC-013 REQ-AUT-07, owner decision 5A). macOS asks the
/// person once for permission; if they decline, nothing is shown.
struct QuietNotifier: RunNotifying {
    func notify(title: String, body: String) {
        let center = UNUserNotificationCenter.current()
        center.requestAuthorization(options: [.alert]) { granted, _ in
            guard granted else { return }
            let content = UNMutableNotificationContent()
            content.title = title
            content.body = body
            content.sound = nil
            center.add(UNNotificationRequest(identifier: "dev.aistra.macglanz.schedule", content: content, trigger: nil))
        }
    }
}
