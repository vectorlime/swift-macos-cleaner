import CleanerCore
import SwiftUI

enum Page: Hashable {
    case overview
    case category(CleanCategory)
}

struct ContentView: View {
    @Environment(CleanerModel.self) private var model
    @State private var page: Page? = .overview

    var body: some View {
        NavigationSplitView {
            Sidebar(page: $page)
                .navigationSplitViewColumnWidth(min: 250, ideal: 290)
        } detail: {
            VStack(spacing: 0) {
                switch page ?? .overview {
                case .overview: OverviewPage(page: $page)
                case .category(let category): CategoryPage(category: category).id(category)
                }
                Divider()
                RemovalBar()
            }
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                if model.isSearching {
                    Button("Stop", systemImage: "stop.fill") { model.stopSearch() }
                } else {
                    Button("Search Again", systemImage: "arrow.clockwise") { model.search() }
                }
            }
        }
        .sheet(isPresented: isRemovalShown) {
            RemovalSheet().interactiveDismissDisabled()
        }
        .task { model.search() }
        .onChange(of: model.preferences.roots) { model.search() }
        .onChange(of: model.preferences.days) { model.search() }
    }

    private var isRemovalShown: Binding<Bool> {
        Binding(get: { model.removal != nil }, set: { _ in })
    }
}

private struct Sidebar: View {
    @Environment(CleanerModel.self) private var model
    @Binding var page: Page?

    var body: some View {
        List(selection: $page) {
            Label("Overview", systemImage: "internaldrive").tag(Page.overview)
            ForEach(CategoryGroup.allCases) { group in
                Section {
                    ForEach(group.categories) { category in
                        row(category).tag(Page.category(category))
                    }
                } header: {
                    Text(group.title)
                }
            }
        }
    }

    private func row(_ category: CleanCategory) -> some View {
        HStack {
            Label {
                Text(category.title).lineLimit(1)
            } icon: {
                Image(systemName: category.symbol)
            }
            Spacer()
            if model.pending.contains(category) {
                ProgressView().controlSize(.mini)
            } else if let findings = model.findings[category], !findings.items.isEmpty {
                Text(findings.size.asSize).foregroundStyle(.secondary).monospacedDigit()
            }
        }
        .foregroundStyle(isEmpty(category) ? .secondary : .primary)
    }

    private func isEmpty(_ category: CleanCategory) -> Bool {
        model.findings[category].map { $0.items.isEmpty && $0.notices.isEmpty } ?? false
    }
}

/// What is marked and the button that removes it.
private struct RemovalBar: View {
    @Environment(CleanerModel.self) private var model

    var body: some View {
        let entries = model.markedEntries
        HStack {
            if entries.isEmpty {
                Text("Nothing is selected").foregroundStyle(.secondary)
            } else {
                Text(
                    "Selected: \(entries.count), \(entries.reduce(0) { $0 + $1.item.size }.asSize)"
                ).monospacedDigit()
            }
            Spacer()
            Button("Delete…", role: .destructive) { model.askToRemove() }
                .buttonStyle(.borderedProminent)
                .tint(.red)
                .disabled(entries.isEmpty || model.isSearching)
        }
        .padding(12)
    }
}
