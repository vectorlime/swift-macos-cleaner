import CleanerCore
import Foundation

extension CleanCategory {
    var title: LocalizedStringResource {
        switch self {
        case .rust: "Rust builds"
        case .flutter: "Flutter builds"
        case .node: "Node.js packages"
        case .java: "Java and Kotlin builds"
        case .cpp: "C and C++ builds"
        case .zig: "Zig builds"
        case .nim: "Nim builds"
        case .python: "Python caches"
        case .containers: "Containers"
        case .models: "AI models"
        case .caches: "Package caches"
        case .sdk: "Flutter, Rust, Node.js versions"
        case .xcode: "Xcode"
        case .android: "Android"
        case .apps: "Application caches and logs"
        case .browsers: "Browser caches"
        case .trash: "Trash"
        case .files: "Installers and iPhone backups"
        }
    }

    var details: LocalizedStringResource {
        switch self {
        case .rust: "target folders. The next build will take longer."
        case .flutter: "build, .dart_tool, Pods. Run flutter pub get afterwards."
        case .node: "node_modules folders. Run npm install afterwards."
        case .java: "Gradle and Maven output. The next build will take longer."
        case .cpp: "CMake and Meson build folders."
        case .zig: "zig-cache and zig-out folders."
        case .nim: "nimcache folders."
        case .python: "__pycache__ and caches of pytest, mypy, ruff."
        case .containers: "Stopped containers and old images of podman and docker. Volumes are kept."
        case .models: "ollama and Hugging Face models, weight files in ~/Models."
        case .caches: "Downloaded again when needed."
        case .sdk: "Versions that no project needs."
        case .xcode: "Old simulators and debug files of past iOS versions."
        case .android: "Emulators not started for a month, old SDK and NDK versions."
        case .apps: "From 10 MB, except macOS itself."
        case .browsers: "History, passwords and logins are kept."
        case .trash: "Everything in the Trash."
        case .files: "Old installers in Downloads, iPhone firmware and backups."
        }
    }

    var symbol: String {
        switch self {
        case .rust: "gearshape.2"
        case .flutter: "iphone"
        case .node: "shippingbox"
        case .java: "cup.and.saucer"
        case .cpp: "hammer"
        case .zig: "bolt"
        case .nim: "crown"
        case .python: "chevron.left.forwardslash.chevron.right"
        case .containers: "square.stack.3d.up"
        case .models: "brain"
        case .caches: "arrow.down.circle"
        case .sdk: "wrench.and.screwdriver"
        case .xcode: "macbook.and.iphone"
        case .android: "candybarphone"
        case .apps: "app.dashed"
        case .browsers: "globe"
        case .trash: "trash"
        case .files: "externaldrive"
        }
    }
}

/// Categories as they are grouped in the sidebar.
enum CategoryGroup: CaseIterable, Identifiable {
    case mac, projects, tools

    var id: Self { self }

    var title: LocalizedStringResource {
        switch self {
        case .mac: "Mac"
        case .projects: "Projects"
        case .tools: "Developer Tools"
        }
    }

    var categories: [CleanCategory] {
        switch self {
        case .mac: [.apps, .browsers, .trash, .files]
        case .projects: [.rust, .flutter, .node, .java, .cpp, .zig, .nim, .python]
        case .tools: [.caches, .containers, .models, .sdk, .xcode, .android]
        }
    }
}

extension CleanItem.Label {
    var text: String {
        switch self {
        case .path(let path): path
        case .container(let engine, let name, let image):
            String(localized: "\(engine): container \(name) (\(image))")
        case .image(let engine, let reference):
            String(localized: "\(engine): image \(reference)")
        case .buildCache(let engine): String(localized: "\(engine): build cache")
        case .ollamaModel(let name): "ollama \(name)"
        case .simulatorSystem(let platform, let version):
            String(localized: "Simulator system \(platform) \(version)")
        case .simulator(let name):
            String(localized: "Simulator \(name), its system is removed")
        case .emulator(let name): String(localized: "Emulator \(name)")
        case .deviceBackup(let name): String(localized: "iPhone or iPad backup \(name)")
        }
    }
}

extension Notice {
    var text: LocalizedStringResource {
        switch self {
        case .noAccess(let path): "No access to \(path). Allow Full Disk Access."
        case .engineDown(let engine, let message): "\(engine) does not respond: \(message)"
        case .sharedLayers: "Images share layers, so less space will be freed."
        case .projectsNotChecked:
            "Projects were not checked: some of these versions may be needed."
        }
    }
}

extension RemovalOutcome {
    var text: String {
        switch self {
        case .removed: String(localized: "Deleted")
        case .inUse: String(localized: "Skipped: in use right now")
        case .changed: String(localized: "Skipped: changed since the search")
        case .failed(let message): String(localized: "Failed: \(message)")
        }
    }
}

extension Int64 {
    var asSize: String { formatted(.byteCount(style: .file)) }
}
