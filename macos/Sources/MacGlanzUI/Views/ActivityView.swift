// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import MacGlanzCore
import SwiftUI
import UniformTypeIdentifiers

/// Activity (SPEC-014 REQ-AUD-04, owner decisions 7A and 9A): the audit log newest first, with a
/// type filter, search, Verify Log and Export as JSON.
struct ActivityView: View {
    @Environment(AppModel.self) private var model
    @State private var isExporting = false
    @State private var isExportingPDF = false

    var body: some View {
        @Bindable var activityLog = model.activityLog
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Picker(loc("Event"), selection: $activityLog.activityFilter) {
                    Text(loc("All Events")).tag(AuditEventType?.none)
                    ForEach(AuditEventType.allCases, id: \.self) { type in
                        Text(ActivityText.title(type)).tag(AuditEventType?.some(type))
                    }
                }
                .fixedSize()
                TextField(loc("Search"), text: $activityLog.activitySearch)
                    .textFieldStyle(.roundedBorder)
                    .frame(maxWidth: 240)
                Spacer()
                Button(loc("Verify Log"), systemImage: "checkmark.shield") { model.activityLog.verifyActivityLog() }
                    .buttonStyle(.glass)
                Button(loc("Export…"), systemImage: "square.and.arrow.up") { isExporting = true }
                    .buttonStyle(.glass)
                    .disabled(model.activityLog.visibleActivity.isEmpty)
                Button(loc("Export PDF…"), systemImage: "doc.richtext") { isExportingPDF = true }
                    .buttonStyle(.glass)
                    .disabled(model.activityLog.visibleActivity.isEmpty || model.activityLog.activityPDFExport().isEmpty)
            }
            if let verification = model.activityLog.activityVerification {
                verificationLabel(verification)
            }
            if model.activityLog.visibleActivity.isEmpty {
                ContentUnavailableView(loc("No activity yet"), systemImage: "list.bullet.rectangle")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List(Array(model.activityLog.visibleActivity.enumerated()), id: \.offset) { _, event in
                    ActivityRow(event: event)
                }
                .listStyle(.inset)
                .scrollContentBackground(.hidden)
                .card(padding: 6)
            }
        }
        .task { await model.activityLog.loadActivity() }
        .fileExporter(
            isPresented: $isExporting, document: JSONExport(data: model.activityLog.activityExport()),
            contentType: .json, defaultFilename: "MacGlanz Activity"
        ) { _ in }
        .fileExporter(
            isPresented: $isExportingPDF, document: PDFExport(data: model.activityLog.activityPDFExport()),
            contentType: .pdf, defaultFilename: "MacGlanz Audit Report"
        ) { _ in }
    }

    @ViewBuilder
    private func verificationLabel(_ verification: AuditVerification) -> some View {
        switch verification {
        case .valid(let lines):
            Label(loc("The log is intact: \(lines) entries checked."), systemImage: "checkmark.shield.fill")
                .foregroundStyle(.green)
                .font(.callout)
        case .broken(let line):
            Label(loc("The log was changed outside MacGlanz at entry \(line)."), systemImage: "exclamationmark.shield.fill")
                .foregroundStyle(.red)
                .font(.callout)
        }
    }
}

private struct ActivityRow: View {
    let event: AuditEvent

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(ActivityText.title(event.type))
                if event.actor == .schedule {
                    Text(loc("Scheduled"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Text(event.time, format: .dateTime)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if !event.details.isEmpty {
                Text(verbatim: event.details.sorted { $0.key < $1.key }.map { "\($0.key): \($0.value)" }.joined(separator: " · "))
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .truncationMode(.middle)
                    .textSelection(.enabled)
            }
        }
        .padding(.vertical, 2)
    }
}

/// Names of the event types.
enum ActivityText {
    static func title(_ type: AuditEventType) -> String {
        titles[type] ?? type.rawValue
    }

    private static var titles: [AuditEventType: String] {
        [
            .scanStarted: loc("Scan started"), .scanFinished: loc("Scan finished"), .ruleLoaded: loc("Rules loaded"),
            .cleanStarted: loc("Clean started"), .itemMovedToTrash: loc("Moved to Trash"), .itemSkipped: loc("Skipped"),
            .cleanFinished: loc("Clean finished"), .undo: loc("Undo"), .scheduleRun: loc("Scheduled run"),
            .settingsChanged: loc("Setting changed"), .logRotated: loc("Old entries removed"), .itemShredded: loc("Shredded"),
            .appQuit: loc("App quit"), .snapshotSaved: loc("Snapshot saved"),
            .snapshotStoreCorrupt: loc("Snapshot store unreadable"),
            .cloudItemEvicted: loc("Cloud download evicted")
        ]
    }
}

/// The JSON export as a file document.
struct JSONExport: FileDocument {
    static let readableContentTypes: [UTType] = [.json]
    let data: Data

    init(data: Data) {
        self.data = data
    }

    init(configuration: ReadConfiguration) throws {
        data = configuration.file.regularFileContents ?? Data()
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

/// The PDF report export (REQ-AUD-05) as a file document.
struct PDFExport: FileDocument {
    static let readableContentTypes: [UTType] = [.pdf]
    let data: Data

    init(data: Data) {
        self.data = data
    }

    init(configuration: ReadConfiguration) throws {
        data = configuration.file.regularFileContents ?? Data()
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}
