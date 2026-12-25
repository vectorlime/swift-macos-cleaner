import AppKit
import CleanerCore
import SwiftUI

struct CategoryPage: View {
    @Environment(CleanerModel.self) private var model
    let category: CleanCategory

    var body: some View {
        let findings = model.findings[category]
        List {
            Text(category.details).foregroundStyle(.secondary).listRowSeparator(.hidden)
            ForEach(findings?.notices ?? [], id: \.self) { NoticeRow(notice: $0) }
            if let items = findings?.items, !items.isEmpty {
                if !category.isMarkedOneByOne {
                    HStack {
                        MarkAllToggle(items: items)
                        Text("Select all")
                        Spacer()
                        Text(findings?.size.asSize ?? "").monospacedDigit()
                    }
                    .fontWeight(.semibold)
                }
                ForEach(items) { ItemRow(item: $0) }
            }
        }
        .overlay {
            if model.pending.contains(category) {
                ProgressView("Searching…")
            } else if findings.map({ $0.items.isEmpty && $0.notices.isEmpty }) ?? true {
                ContentUnavailableView("Nothing found", systemImage: "checkmark.circle")
            }
        }
        .navigationTitle(Text(category.title))
    }
}

private struct ItemRow: View {
    @Environment(CleanerModel.self) private var model
    let item: CleanItem

    var body: some View {
        Toggle(isOn: Binding(get: { model.isMarked(item) }, set: { model.mark(item, $0) })) {
            HStack {
                Text(item.label.text).lineLimit(1).truncationMode(.middle).help(item.label.text)
                Spacer()
                if let age = item.age {
                    Text("\(age) d").foregroundStyle(.secondary).help("Days since the last change")
                }
                Text(item.size > 0 ? item.size.asSize : "—")
                    .frame(width: 90, alignment: .trailing)
            }
            .monospacedDigit()
            .contentShape(.rect)
        }
        .toggleStyle(.checkbox)
        .contextMenu {
            if let path = item.path {
                Button("Show in Finder") {
                    NSWorkspace.shared.activateFileViewerSelecting([URL(filePath: path)])
                }
            }
        }
    }
}

private struct NoticeRow: View {
    @Environment(\.openURL) private var openURL
    let notice: Notice

    var body: some View {
        HStack {
            Label {
                Text(notice.text)
            } icon: {
                Image(systemName: "exclamationmark.triangle").foregroundStyle(.orange)
            }
            Spacer()
            switch notice {
            case .noAccess: Button("Open Settings", action: openPrivacySettings)
            case .projectsNotChecked: SettingsLink { Text("Choose…") }
            case .engineDown, .sharedLayers: EmptyView()
            }
        }
    }

    private func openPrivacySettings() {
        let page = "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension"
        guard let url = URL(string: page + "?Privacy_AllFiles") else { return }
        openURL(url)
    }
}
