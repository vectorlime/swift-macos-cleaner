import SwiftUI

struct SettingsView: View {
    @Environment(CleanerModel.self) private var model
    @State private var isChoosingFolder = false

    var body: some View {
        @Bindable var preferences = model.preferences
        Form {
            Section("Project Folders") {
                ForEach(model.roots, id: \.self) { root in
                    HStack {
                        Text(root).lineLimit(1).truncationMode(.middle)
                        Spacer()
                        if !FileManager.default.fileExists(atPath: root) {
                            Text("Not found").foregroundStyle(.red)
                        }
                        Button("Remove", systemImage: "minus.circle") {
                            preferences.roots = model.roots.filter { $0 != root }
                        }
                        .labelStyle(.iconOnly)
                        .buttonStyle(.borderless)
                    }
                }
                Button("Add…") { isChoosingFolder = true }
            }
            Picker("Show", selection: $preferences.days) {
                Text("Everything").tag(Int?.none)
                ForEach([7, 14, 30, 90, 180], id: \.self) { days in
                    Text("Not changed for \(days) days").tag(Int?.some(days))
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 480, height: 320)
        .disabled(model.removal != nil)
        .fileImporter(
            isPresented: $isChoosingFolder, allowedContentTypes: [.folder],
            allowsMultipleSelection: true
        ) { result in
            guard case .success(let folders) = result else { return }
            let added = folders.map { $0.path(percentEncoded: false) }
                .map { $0.count > 1 && $0.hasSuffix("/") ? String($0.dropLast()) : $0 }
                .filter { !model.roots.contains($0) }
            if !added.isEmpty { preferences.roots = model.roots + added }
        }
    }
}
