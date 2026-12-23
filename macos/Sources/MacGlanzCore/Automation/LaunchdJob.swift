// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation

/// A per-user launchd job that runs a fixed program on an interval (SPEC-013 REQ-AUT-02).
/// The plist content is pure and fully tested; loading it goes through `LaunchdControlling`.
public struct LaunchdJob: Sendable, Equatable {
    public let label: String
    public let programArguments: [String]
    /// Seconds between runs.
    public let startInterval: Int

    public init(label: String, programArguments: [String], startInterval: Int) {
        self.label = label
        self.programArguments = programArguments
        self.startInterval = startInterval
    }

    /// The plist written to `~/Library/LaunchAgents/<label>.plist`.
    public func plistXML() -> String {
        var lines = [
            "<?xml version=\"1.0\" encoding=\"UTF-8\"?>",
            "<!DOCTYPE plist PUBLIC \"-//Apple//DTD PLIST 1.0//EN\" \"http://www.apple.com/DTDs/PropertyList-1.0.dtd\">",
            "<plist version=\"1.0\">", "<dict>",
            "  <key>Label</key><string>\(Self.escape(label))</string>",
            "  <key>ProgramArguments</key>", "  <array>"
        ]
        for argument in programArguments {
            lines.append("    <string>\(Self.escape(argument))</string>")
        }
        lines += [
            "  </array>",
            "  <key>StartInterval</key><integer>\(startInterval)</integer>",
            "  <key>RunAtLoad</key><false/>",
            "</dict>", "</plist>"
        ]
        return lines.joined(separator: "\n") + "\n"
    }

    private static func escape(_ text: String) -> String {
        text.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
    }
}

/// Activates launchd jobs. Production runs `launchctl`; tests use a fake.
public protocol LaunchdControlling: Sendable {
    func load(jobAt url: URL, label: String) throws
    func unload(jobAt url: URL, label: String) throws
    /// Whether launchd currently has `label` loaded.
    func isLoaded(label: String) -> Bool
}

public struct LaunchdJobStatus: Sendable, Equatable {
    /// The plist file exists in the user's LaunchAgents folder.
    public let installed: Bool
    /// launchd has the job loaded right now.
    public let loaded: Bool

    public init(installed: Bool, loaded: Bool) {
        self.installed = installed
        self.loaded = loaded
    }
}

public enum LaunchdJobError: Error, Equatable, LocalizedError {
    /// launchd accepted the call, but the job is not there.
    case notLoaded(label: String)

    public var errorDescription: String? {
        switch self {
        case let .notLoaded(label): "launchd did not load \(label)."
        }
    }
}

/// What the CLI and the app need from the launchd layer (REQ-AUT-02).
public protocol LaunchdJobManaging: Sendable {
    func install(_ job: LaunchdJob) throws
    func remove(label: String) throws
    func status(label: String) -> LaunchdJobStatus
}

/// Installs and removes per-user launchd jobs (REQ-AUT-02): write the plist, then activate it
/// through the port; removal unloads first and always deletes the file.
public struct LaunchdJobManager: LaunchdJobManaging {
    private let store: any FileWriting
    private let controller: any LaunchdControlling
    private let agentsDirectory: URL

    public init(store: any FileWriting, controller: any LaunchdControlling, agentsDirectory: URL) {
        self.store = store
        self.controller = controller
        self.agentsDirectory = agentsDirectory
    }

    /// `~/Library/LaunchAgents` of the user.
    public static func defaultAgentsDirectory(home: URL) -> URL {
        home.appending(component: "Library", directoryHint: .isDirectory)
            .appending(component: "LaunchAgents", directoryHint: .isDirectory)
    }

    public func plistURL(label: String) -> URL {
        agentsDirectory.appending(component: "\(label).plist", directoryHint: .notDirectory)
    }

    /// Replaces a job that is already loaded: launchd keeps the old interval until it is unloaded.
    /// When launchd does not take the job, the plist goes too, or it would start at the next login.
    public func install(_ job: LaunchdJob) throws {
        let url = plistURL(label: job.label)
        try store.createDirectory(at: agentsDirectory)
        if controller.isLoaded(label: job.label) { try controller.unload(jobAt: url, label: job.label) }
        try store.write(Data(job.plistXML().utf8), to: url)
        do {
            try controller.load(jobAt: url, label: job.label)
            // `launchctl load` can exit with 0 without loading anything.
            guard controller.isLoaded(label: job.label) else { throw LaunchdJobError.notLoaded(label: job.label) }
        } catch {
            try? store.removeItem(at: url)
            throw error
        }
    }

    public func remove(label: String) throws {
        let url = plistURL(label: label)
        try? controller.unload(jobAt: url, label: label)
        try? store.removeItem(at: url)
    }

    public func status(label: String) -> LaunchdJobStatus {
        LaunchdJobStatus(installed: store.exists(plistURL(label: label)), loaded: controller.isLoaded(label: label))
    }
}
