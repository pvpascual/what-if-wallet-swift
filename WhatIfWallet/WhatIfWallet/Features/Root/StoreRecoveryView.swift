import SwiftUI
import UniformTypeIdentifiers

/// Shown when the store can't be opened (corrupt file or failed migration) — TRD Section 5.4.
struct StoreRecoveryView: View {
    var message: String
    var store: StoreController

    @State private var isImporting = false
    @State private var isConfirmingReset = false
    @State private var isWorking = false
    @State private var errorMessage: String?
    @State private var pendingBackup: BackupFile?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 24) {
                    ContentUnavailableView {
                        Label("Your data couldn't be opened", systemImage: AppIcon.error.rawValue)
                    } description: {
                        Text("WhatIfWallet couldn't open its saved data. You can restore from a backup file, or reset and start fresh.")
                    }

                    VStack(spacing: 12) {
                        Button {
                            isImporting = true
                        } label: {
                            Label("Restore from Backup", systemImage: AppIcon.restore.rawValue)
                                .frame(maxWidth: .infinity)
                        }
                        .primaryActionStyle()
                        .controlSize(.large)

                        Button("Try Again") { store.retry() }
                            .secondaryActionStyle()
                            .controlSize(.large)

                        Button("Reset All Data", role: .destructive) { isConfirmingReset = true }
                            .controlSize(.large)
                    }
                    .disabled(isWorking)
                    .padding(.horizontal)

                    DisclosureGroup("Technical details") {
                        Text(message)
                            .font(.caption.monospaced())
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .padding(.horizontal)
                }
                .padding(.vertical, 32)
            }
            .overlay { if isWorking { ProgressView() } }
        }
        .fileImporter(isPresented: $isImporting, allowedContentTypes: [.json]) { result in
            loadBackup(result)
        }
        .confirmationDialog("Restore this backup?", isPresented: Binding(presenting: $pendingBackup),
                            titleVisibility: .visible, presenting: pendingBackup) { file in
            Button("Reset and Restore", role: .destructive) { restore(file) }
            Button("Cancel", role: .cancel) { pendingBackup = nil }
        } message: { file in
            Text("\(file.summary) Your current unreadable data will be replaced.")
        }
        .confirmationDialog("Reset all data?", isPresented: $isConfirmingReset, titleVisibility: .visible) {
            Button("Reset All Data", role: .destructive) { reset() }
        } message: {
            Text("This permanently deletes saved scenarios and your watchlist. This can't be undone.")
        }
        .alert("Something went wrong", isPresented: Binding(presenting: $errorMessage)) {
            Button("OK") { errorMessage = nil }
        } message: {
            Text(errorMessage ?? "")
        }
    }

    private func loadBackup(_ result: Result<URL, any Error>) {
        do {
            pendingBackup = try BackupFile.decode(try Self.readSecurityScoped(try result.get()))
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func restore(_ file: BackupFile) {
        pendingBackup = nil
        isWorking = true
        Task {
            defer { isWorking = false }
            do {
                _ = try await store.resetAndRestore(file)
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }

    private func reset() {
        do {
            try store.resetStore()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    /// Reads a file picked with `.fileImporter`, which grants security-scoped access.
    static func readSecurityScoped(_ url: URL) throws -> Data {
        let didAccess = url.startAccessingSecurityScopedResource()
        defer { if didAccess { url.stopAccessingSecurityScopedResource() } }
        return try Data(contentsOf: url)
    }
}
