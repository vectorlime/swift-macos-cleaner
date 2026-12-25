import Foundation

/// Things downloaded from the network: models and packages.
extension Finder {
    // MARK: Models

    func models() async -> Findings {
        let hub = Files.subdirectories(environment.inHome(".cache/huggingface/hub"))
            .filter { $0.baseName.hasPrefix("models--") }
        let folder = environment.inHome("Models")
        let weights = await Blocking.run { cancellation in
            Files.find(in: folder, cancellation) { entry in
                entry.isFile && (entry.info?.st_size ?? 0) > 50 * 1024 * 1024
                    && [".gguf", ".safetensors", ".ckpt", ".onnx"].contains {
                        entry.name.hasSuffix($0)
                    }
            }
        }
        return Findings(items: await ollamaModels() + (hub + weights).map { item($0) })
    }

    private func ollamaModels() async -> [CleanItem] {
        let manifests = environment.inHome(".ollama/models/manifests")
        guard Files.exists(manifests), environment.isInstalled("ollama") else { return [] }
        return await Blocking.run { cancellation in
            Files.find(in: manifests, cancellation) { $0.isFile && !$0.name.hasPrefix(".") }
                .compactMap { path in
                    let relative = path.dropFirst(manifests.count + 1)
                    guard let name = Self.ollamaName(String(relative)) else { return nil }
                    return CleanItem(
                        label: .ollamaModel(name), size: Self.manifestSize(path),
                        age: Files.ageInDays(path, cancellation), command: ["ollama", "rm", name])
                }
        }
    }

    /// The name for "ollama rm" from the place of the manifest: host/owner/model/tag.
    static func ollamaName(_ relative: String) -> String? {
        let parts = relative.split(separator: "/").map(String.init)
        guard parts.count >= 4 else { return nil }
        let name = parts[2..<(parts.count - 1)].joined(separator: "/") + ":" + parts[parts.count - 1]
        if parts[0] != "registry.ollama.ai" { return "\(parts[0])/\(parts[1])/\(name)" }
        return parts[1] == "library" ? name : "\(parts[1])/\(name)"
    }

    private struct Manifest: Decodable {
        struct Layer: Decodable { let size: Int64 }
        let config: Layer?
        let layers: [Layer]
    }

    private static func manifestSize(_ path: String) -> Int64 {
        guard let manifest = try? JSONDecoder().decode(Manifest.self, from: Data(Files.text(path).utf8))
        else { return 0 }
        return manifest.layers.reduce(manifest.config?.size ?? 0) { $0 + $1.size }
    }

    // MARK: Packages

    private static let goModules = "go/pkg/mod"
    private static let mavenRepository = ".m2/repository"

    /// Directories in the home directory and what uses them.
    static let packageCaches: [(path: String, usage: CleanItem.Usage)] = [
        (".npm/_cacache", .process(["-f", "npm (install|ci|i|exec)"])),
        ("Library/Caches/Yarn", .process(["-f", "yarn"])),
        (".bun/install/cache", .process(["-x", "bun"])),
        ("Library/Caches/node-gyp", .process(["-f", "node-gyp"])),
        (".cache/puppeteer", .process(["-f", "\\.cache/puppeteer/"])),
        (".cache/uv", .process(["-x", "uv"])),
        ("Library/Caches/pip", .process(["-f", "pip.* (install|download|wheel)"])),
        (".gradle/caches", javaUsage),
        (mavenRepository, javaUsage),
        (".cargo/registry/cache", cargoUsage),
        (".cargo/registry/src", cargoUsage),
        (".pub-cache/hosted", flutterUsage),
        ("Library/Caches/go-build", .process(["-x", "go|gopls"])),
        (goModules, .process(["-x", "go|gopls"])),
        (".cache/zig", .process(["-x", "zig"])),
        (".cache/nim", .process(["-x", "nim|nimble"])),
        ("Library/Caches/ccache", .process(["-x", "ccache"])),
        (".cache/ccache", .process(["-x", "ccache"])),
        ("Library/Caches/Homebrew", .process(["-f", "Homebrew/brew.rb"])),
        ("Library/Developer/Xcode/DerivedData", .process(["-x", "Xcode|xcodebuild"])),
    ]

    func downloadedCaches() async -> Findings {
        var items: [CleanItem] = []
        for cache in Self.packageCaches {
            let path = environment.inHome(cache.path)
            guard Files.isDirectory(path) else { continue }
            var item = item(path, usage: cache.usage)
            if cache.path == Self.goModules {
                // Go makes its modules read-only, which stops a plain rm.
                item.command = [
                    "/bin/sh", "-c", "chmod -R u+w \"$1\" && rm -rf -- \"$1\"", "sh", path,
                ]
            }
            if cache.path == Self.mavenRepository {
                guard await !hasLocalArtifacts(path) else { continue }
                item.isValid = { await !hasLocalArtifacts(path) }
            }
            items.append(item)
        }
        return Findings(items: items)
    }

    /// True for a Maven repository with artifacts that were built on this machine.
    private func hasLocalArtifacts(_ repository: String) async -> Bool {
        await Blocking.run { cancellation in
            var found = false
            Files.walk(repository, cancellation) { entry in
                found = entry.name == "maven-metadata-local.xml"
                return found ? .stop : .enter
            }
            return found
        }
    }
}
