import CleanerCore
import SwiftUI

struct OverviewPage: View {
    @Environment(CleanerModel.self) private var model
    @Binding var page: Page?

    var body: some View {
        List {
            HStack(spacing: 48) {
                figure("Can be freed", model.totalSize)
                figure("Free on disk", model.freeSpace)
                Spacer()
                if model.isSearching {
                    ProgressView().controlSize(.small)
                    Text("Searching…").foregroundStyle(.secondary)
                }
            }
            .padding(.vertical, 12)
            .listRowSeparator(.hidden)

            if model.home != nil, model.roots.isEmpty {
                HStack {
                    Label("No project folder: builds are not searched.", systemImage: "folder.badge.questionmark")
                    Spacer()
                    SettingsLink { Text("Choose…") }
                }
            }
            ForEach(categories) { category in
                CategoryRow(category: category) { page = .category(category) }
            }
            if categories.isEmpty, !model.isSearching {
                Text("Nothing found").foregroundStyle(.secondary)
            }
        }
        .navigationTitle("Overview")
    }

    /// Categories with something in them, the largest first.
    private var categories: [CleanCategory] {
        CleanCategory.allCases
            .filter { model.findings[$0].map { !$0.items.isEmpty || !$0.notices.isEmpty } ?? false }
            .sorted { (model.findings[$0]?.size ?? 0) > (model.findings[$1]?.size ?? 0) }
    }

    private func figure(_ title: LocalizedStringKey, _ size: Int64) -> some View {
        VStack(alignment: .leading) {
            Text(title).foregroundStyle(.secondary)
            Text(size.asSize).font(.largeTitle).monospacedDigit()
        }
    }
}

private struct CategoryRow: View {
    @Environment(CleanerModel.self) private var model
    let category: CleanCategory
    let open: () -> Void

    var body: some View {
        let items = model.findings[category]?.items ?? []
        HStack {
            if category.isMarkedOneByOne || items.isEmpty {
                Toggle("Select all", isOn: .constant(false)).labelsHidden().disabled(true)
                    .help(category.isMarkedOneByOne ? Text("Select these one by one") : Text("Nothing found"))
            } else {
                MarkAllToggle(items: items)
            }
            Button(action: open) {
                HStack {
                    Image(systemName: category.symbol).frame(width: 24).foregroundStyle(.tint)
                    VStack(alignment: .leading) {
                        Text(category.title)
                        Text(category.details).font(.callout).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Text((model.findings[category]?.size ?? 0).asSize).monospacedDigit()
                    Image(systemName: "chevron.right").foregroundStyle(.tertiary)
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
        }
        .padding(.vertical, 4)
    }
}

/// A checkbox for all items; shows a dash when only some are marked.
struct MarkAllToggle: View {
    @Environment(CleanerModel.self) private var model
    let items: [CleanItem]

    var body: some View {
        Toggle(sources: items.map(mark), isOn: \.self) { Text("Select all") }
            .toggleStyle(.checkbox)
            .labelsHidden()
    }

    private func mark(_ item: CleanItem) -> Binding<Bool> {
        Binding(get: { model.isMarked(item) }, set: { model.mark(item, $0) })
    }
}
