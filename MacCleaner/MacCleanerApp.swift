import SwiftUI

@main
struct MacCleanerApp: App {
    @State private var model = CleanerModel()

    var body: some Scene {
        Window("Mac Cleaner", id: "main") {
            ContentView()
                .environment(model)
                .frame(minWidth: 760, minHeight: 480)
        }
        .defaultSize(width: 980, height: 660)
        .commands {
            CommandGroup(after: .toolbar) {
                Button("Search Again") { model.search() }
                    .keyboardShortcut("r")
                    .disabled(model.isSearching || model.removal != nil)
            }
        }

        Settings {
            SettingsView().environment(model)
        }
    }
}
