import SwiftData
import SwiftUI

/// Saved scenarios, newest first, with filter, search, swipe actions and CSV export (TRD Section 9.4).
struct HistoryView: View {
    @Query(sort: \Scenario.createdAt, order: .reverse) private var scenarios: [Scenario]
    @Environment(\.modelContext) private var context
    @Environment(AppRouter.self) private var router
    @Namespace private var transition

    @State private var filter: ScenarioFilter = .all
    @State private var search = ""
    @State private var errorMessage: String?

    private var filtered: [Scenario] {
        scenarios.filter { filter.matches($0, search: search) }
    }

    var body: some View {
        Group {
            if scenarios.isEmpty {
                emptyState
            } else {
                List {
                    ForEach(filtered) { scenario in
                        NavigationLink(value: scenario) {
                            ScenarioRow(scenario: scenario)
                        }
                        .matchedTransitionSource(id: scenario.id, in: transition)
                        .swipeActions(edge: .leading) {
                            Button {
                                perform { try ScenarioRepository(context: context).toggleFavorite(scenario) }
                            } label: {
                                Label(scenario.isFavorite ? "Unfavorite" : "Favorite",
                                      systemImage: (scenario.isFavorite ? AppIcon.favorite : AppIcon.favoriteActive).rawValue)
                            }
                            .tint(AppColor.lossCoral)
                        }
                        .swipeActions(edge: .trailing) {
                            Button(role: .destructive) {
                                perform { try ScenarioRepository(context: context).delete(scenario) }
                            } label: {
                                Label("Delete", systemImage: AppIcon.trash.rawValue)
                            }
                        }
                        .contextMenu {
                            Button {
                                perform { try ScenarioRepository(context: context).toggleFavorite(scenario) }
                            } label: {
                                Label(scenario.isFavorite ? "Unfavorite" : "Favorite", systemImage: AppIcon.favorite.rawValue)
                            }
                            Button(role: .destructive) {
                                perform { try ScenarioRepository(context: context).delete(scenario) }
                            } label: {
                                Label("Delete", systemImage: AppIcon.trash.rawValue)
                            }
                        }
                    }
                }
                .overlay {
                    if filtered.isEmpty {
                        if search.isEmpty {
                            ContentUnavailableView("No \(filter.title.lowercased()) scenarios",
                                                   systemImage: AppIcon.history.rawValue)
                        } else {
                            ContentUnavailableView.search(text: search)
                        }
                    }
                }
                .searchable(text: $search, prompt: "Symbol or name")
            }
        }
        .navigationTitle("History")
        .navigationDestination(for: Scenario.self) { scenario in
            ScenarioDetailView(scenario: scenario)
                .navigationTransition(.zoom(sourceID: scenario.id, in: transition))
        }
        .toolbar {
            if !scenarios.isEmpty {
                ToolbarItem(placement: .topBarLeading) {
                    Menu {
                        Picker("Filter", selection: $filter) {
                            ForEach(ScenarioFilter.allCases) { Text($0.title).tag($0) }
                        }
                    } label: {
                        Label("Filter", systemImage: filter == .all
                              ? "line.3.horizontal.decrease.circle"
                              : "line.3.horizontal.decrease.circle.fill")
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    ShareLink(item: CSVDocument(container: context.container, filter: filter, search: search),
                              preview: SharePreview("WhatIfWallet scenarios (CSV)")) {
                        Label("Export CSV", systemImage: AppIcon.export.rawValue)
                    }
                }
            }
        }
        .alert("Something went wrong", isPresented: Binding(presenting: $errorMessage)) {
            Button("OK") { errorMessage = nil }
        } message: {
            Text(errorMessage ?? "")
        }
    }

    private var emptyState: some View {
        ContentUnavailableView {
            // Placeholder illustration (ASSET_MANIFEST.md: empty-states/history-empty).
            Label("No saved scenarios yet", systemImage: AppIcon.emptyHistory.rawValue)
        } description: {
            Text("Run a \"what if\" and tap Save Scenario to keep it here.")
        } actions: {
            Button("Try a scenario") { router.selectedTab = .home }
                .primaryActionStyle()
        }
    }

    private func perform(_ action: () throws -> Void) {
        do {
            try withAnimation { try action() }
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
