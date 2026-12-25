import Foundation

/// Versions of Flutter, Rust and Node.js that no project asks for.
extension Finder {
    func toolchains() async -> Findings {
        async let flutter = flutterVersions()
        async let rust = rustToolchains()
        async let node = nodeVersions()
        return Findings(items: await flutter + rust + node)
    }

    private func flutterVersions() async -> [CleanItem] {
        let versions = Files.subdirectories(environment.inHome("fvm/versions"))
        guard !versions.isEmpty else { return [] }
        let configs = await markerPaths(".fvmrc", "fvm_config.json").map(Files.text)
        return versions
            .filter { version in !configs.contains { $0.contains("\"\(version.baseName)\"") } }
            .map { item($0, usage: Self.flutterUsage) }
    }

    /// "nightly" from "nightly-aarch64-apple-darwin".
    static func rustChannel(_ toolchain: String) -> String {
        let host = toolchain.firstRange(of: "-aarch64-") ?? toolchain.firstRange(of: "-x86_64-")
        return String(toolchain[..<(host?.lowerBound ?? toolchain.endIndex)])
    }

    private func rustToolchains() async -> [CleanItem] {
        guard environment.isInstalled("rustup") else { return [] }
        let overrides = await environment.run("rustup", ["override", "list"]).lines
        // "(default)" and "(active)" follow the name of those in use. Linked
        // toolchains are symlinks and take no space here.
        let candidates = await environment.run("rustup", ["toolchain", "list"]).lines
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { name in
                !name.contains("(") && !overrides.contains { $0.contains(name) }
                    && Files.isDirectory(rustToolchainPath(name))
            }
        return await candidates.concurrentFilter { await !isRustChannelMentioned($0) }
            .map { name in
                item(
                    rustToolchainPath(name),
                    usage: .process(["-x", "cargo|rustc|rust-analyzer"]),
                    command: ["rustup", "toolchain", "uninstall", name])
            }
    }

    private func rustToolchainPath(_ name: String) -> String {
        environment.inHome(".rustup/toolchains/\(name)")
    }

    private func isRustChannelMentioned(_ toolchain: String) async -> Bool {
        let channel = Self.rustChannel(toolchain).regexQuoted
        if await isMentioned(
            "(channel *= *[\"']|^|[+])\(channel)([^a-z0-9.-]|$)",
            in: ["rust-toolchain", "rust-toolchain.toml"])
        {
            return true
        }
        return await isMentioned(
            "([+]|--toolchain[ =])\(channel)([^a-z0-9.-]|$)",
            in: [
                "*.sh", "*.md", "*.yml", "*.yaml", "*.toml", "package.json", "tasks.json",
                "launch.json", "Makefile", "justfile", "Dockerfile*",
            ])
    }

    private func nodeVersions() async -> [CleanItem] {
        let files =
            [environment.inHome(".nvm/alias/default")]
            + (await markerPaths(".nvmrc", ".node-version"))
        let requests = files.flatMap { Files.text($0).split(whereSeparator: \.isNewline) }
            .map { $0.trimmingCharacters(in: CharacterSet(charactersIn: " v")) }
            .filter { !$0.isEmpty }
        // Names such as "lts/*" cannot be matched to a version here, so everything is kept.
        guard requests.allSatisfy({ $0.first?.isNumber == true }) else { return [] }
        return await Files.subdirectories(environment.inHome(".nvm/versions/node"))
            .outdated { Version($0.baseName) }
            .filter { path in
                !requests.contains { Version(path.baseName).hasPrefix(Version($0)) }
            }
            .concurrentFilter { path in
                guard let major = Version(path.baseName).numbers.first else { return false }
                return await !isMentioned(
                    "\"node\" *: *\"([^\"]*[^0-9.\"])?\(major)[^0-9]", in: ["package.json"])
            }
            .map { item($0, usage: .process(["-f", "\($0.regexQuoted)/"])) }
    }
}
