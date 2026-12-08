import SwiftData
import SwiftUI
import UniformTypeIdentifiers

/// Back Up Now, Restore from Backup, "Last backup" label and the 14-day nudge (TRD Section 7.2).
struct BackupSectionView: View {
    @Environment(\.modelContext) private var context
    @AppStorage(AppSettings.Key.lastBackupAt) private var lastBackupAt: Double?
    @AppStorage(AppSettings.Key.backupNudgeDismissedAt) private var nudgeDismissedAt: Double?
    @Query private var scenarios: [Scenario]

    @State private var isImporting = false
    @State private var pendingBackup: BackupFile?
    @State private var isRestoring = false
    @State private var resultMessage: String?
    @State private var restoreCount = 0

    private var showsNudge: Bool {
        AppSettings.shouldShowBackupNudge(scenarioCount: scenarios.count, lastBackupAt: lastBackupAt,
                                          dismissedAt: nudgeDismissedAt)
    }

    var body: some View {
        Section {
            ShareLink(item: BackupDocument(container: context.container),
                      preview: SharePreview("WhatIfWallet backup (JSON)")) {
                Label("Back Up Now", systemImage: AppIcon.backup.rawValue)
            }

            Button {
                isImporting = true
            } label: {
                HStack {
                    Label("Restore from Backup", systemImage: AppIcon.restore.rawValue)
                    if isRestoring {
                        Spacer()
                        ProgressView()
                    }
                }
            }
            .disabled(isRestoring)

            LabeledContent("Last backup") {
                if let lastBackupAt {
                    Text(Date(timeIntervalSince1970: lastBackupAt), format: .dateTime.year().month().day().hour().minute())
                } else {
                    Text("Never")
                }
            }
        } header: {
            Text("Backup")
        } footer: {
            VStack(alignment: .leading, spacing: 8) {
                Text("Your data is stored only on this device. Save a backup to Files or iCloud Drive before reinstalling.")
                if showsNudge {
                    // Passive reminder only — never a blocking alert (TRD Section 7.2.5).
                    HStack {
                        Text("It's been a while since your last backup.")
                            .foregroundStyle(AppColor.accentGold)
                        Spacer()
                        Button("Dismiss") { nudgeDismissedAt = Date.now.timeIntervalSince1970 }
                            .font(.footnote.weight(.semibold))
                    }
                }
            }
        }
        .fileImporter(isPresented: $isImporting, allowedContentTypes: [.json]) { result in
            do {
                pendingBackup = try BackupFile.decode(StoreRecoveryView.readSecurityScoped(try result.get()))
            } catch {
                resultMessage = error.localizedDescription
            }
        }
        .confirmationDialog("Restore Backup", isPresented: Binding(presenting: $pendingBackup),
                            titleVisibility: .visible, presenting: pendingBackup) { file in
            Button("Replace All", role: .destructive) { restore(file, strategy: .replaceAll) }
            Button("Merge (Keep Both)") { restore(file, strategy: .merge) }
            Button("Cancel", role: .cancel) {}
        } message: { file in
            Text("\(file.summary)\n\nReplace All swaps your current scenarios and watchlist for the backup's. Merge adds the backup alongside what you have.")
        }
        .alert("Restore", isPresented: Binding(presenting: $resultMessage)) {
            Button("OK") { resultMessage = nil }
        } message: {
            Text(resultMessage ?? "")
        }
        .sensoryFeedback(.success, trigger: restoreCount)
    }

    private func restore(_ file: BackupFile, strategy: BackupService.RestoreStrategy) {
        let container = context.container
        isRestoring = true
        Task {
            defer { isRestoring = false }
            do {
                let summary = try await BackupService(modelContainer: container).restore(file, strategy: strategy)
                AppSettings.apply(file.data.settings)
                resultMessage = summary.message
                restoreCount += 1
            } catch {
                resultMessage = "The backup couldn't be restored, and nothing was changed. \(error.localizedDescription)"
            }
        }
    }
}
