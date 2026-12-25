import Foundation

public struct SearchOptions: Sendable, Equatable {
    /// Directories with projects.
    public var roots: [String]
    /// Only what has not changed for this many days.
    public var days: Int?

    public init(roots: [String], days: Int? = nil) {
        self.roots = roots
        self.days = days
    }
}

/// One search for removable items. The projects are read from disk once.
struct Finder: Sendable {
    let environment: CleanerEnvironment
    let days: Int?
    let roots: [String]
    /// False when there are no directories with projects or some are missing.
    let projectsAreChecked: Bool
    private let markers: MarkerIndex

    init(environment: CleanerEnvironment, options: SearchOptions) {
        self.environment = environment
        days = options.days
        roots = options.roots.compactMap(Files.realDirectory).uniqued()
        projectsAreChecked =
            !options.roots.isEmpty
            && options.roots.allSatisfy { Files.realDirectory($0) != nil }
        markers = MarkerIndex(roots: roots)
    }

    func find(_ category: CleanCategory) async -> Findings {
        switch category {
        case .rust: await rustBuilds()
        case .flutter: await flutterBuilds()
        case .node: await nodeModules()
        case .java: await javaBuilds()
        case .cpp: await cppBuilds()
        case .zig: await zigBuilds()
        case .nim: await nimBuilds()
        case .python: await pythonCaches()
        case .containers: await containers()
        case .models: await models()
        case .caches: await downloadedCaches()
        case .sdk: await toolchains()
        case .xcode: await xcodeParts()
        case .android: await androidParts()
        case .apps: applicationCaches()
        case .browsers: browserCaches()
        case .trash: trash()
        case .files: await personalFiles()
        }
    }

    /// Finds items with their size and age, the largest first.
    func measured(_ category: CleanCategory) async -> Findings {
        var findings = await find(category)
        let minimumSize = category == .apps ? Self.smallestCache : 0
        findings.items = await findings.items.concurrentMap(measure)
            .filter { $0.size >= minimumSize && isOldEnough($0) }
            .sorted { $0.size > $1.size }
        if !findings.items.isEmpty {
            if category == .containers { findings.notices.append(.sharedLayers) }
            if category.dependsOnProjects, !projectsAreChecked {
                findings.notices.append(.projectsNotChecked)
            }
        }
        return findings
    }

    func isOldEnough(_ item: CleanItem) -> Bool {
        guard let days, let age = item.age else { return true }
        return age >= days
    }

    private func measure(_ item: CleanItem) async -> CleanItem {
        guard let path = item.path else { return item }
        return await Blocking.run { cancellation in
            var item = item
            item.size = Files.diskSize(path, cancellation)
            item.age = Files.ageInDays(path, cancellation)
            return item
        }
    }

    // MARK: Projects

    /// Paths in the projects whose last part is one of the names.
    func markerPaths(_ names: String...) async -> [String] { await markerPaths(names) }

    private func markerPaths(_ names: [String]) async -> [String] {
        await markers.paths().filter { names.contains($0.baseName) }
    }

    /// Directories in the projects that contain any of the files.
    func projects(with manifests: String...) async -> [String] {
        await markerPaths(manifests).map(\.parentPath).uniqued()
    }

    /// True when git tracks files in the path, or when git cannot tell.
    func isTrackedByGit(_ path: String) async -> Bool {
        let result = await environment.run(
            "git", ["-C", path.parentPath, "ls-files", "--", path.baseName], mergeErrors: true)
        return result.succeeded
            ? !result.lines.isEmpty
            : !result.lines.contains { $0.contains("not a git repository") }
    }

    /// True when the pattern matches in build files of the projects or Flutter,
    /// or when that cannot be checked.
    func isMentioned(_ pattern: String, in files: [String]) async -> Bool {
        let paths = roots + flutterGradleDirectories()
        guard !paths.isEmpty else { return false }
        let result = await environment.run(
            "/usr/bin/grep",
            ["-rqsiE"] + files.map { "--include=\($0)" }
                + (MarkerIndex.skippedDirectories + ["build"]).map { "--exclude-dir=\($0)" }
                + ["-e", pattern, "--"] + paths)
        return result.code != 1
    }

    // MARK: Items

    func item(
        _ path: String, label: CleanItem.Label? = nil, usage: CleanItem.Usage? = nil,
        command: [String]? = nil
    ) -> CleanItem {
        CleanItem(
            label: label ?? .path(environment.tidy(path)), path: path, usage: usage,
            command: command)
    }
}

/// Files and directories that tell what the projects contain.
private actor MarkerIndex {
    static let skippedDirectories = [
        "node_modules", ".git", "target", ".dart_tool", "Pods", ".venv", "venv", ".cxx",
    ]

    private static let names: Set<String> = [
        "Cargo.toml", "pubspec.yaml", "package.json", "pom.xml",
        "build.gradle", "build.gradle.kts", "settings.gradle", "settings.gradle.kts",
        "CMakeCache.txt", "meson-private", "build.zig", "nimcache",
        "__pycache__", ".pytest_cache", ".mypy_cache", ".ruff_cache",
        ".fvmrc", "fvm_config.json", ".nvmrc", ".node-version",
    ]

    private let roots: [String]
    private var search: Task<[String], Never>?

    init(roots: [String]) { self.roots = roots }

    func paths() async -> [String] {
        let search = self.search ?? Task { [roots] in await Self.search(roots) }
        self.search = search
        return await withTaskCancellationHandler {
            await search.value
        } onCancel: {
            search.cancel()
        }
    }

    private static func search(_ roots: [String]) async -> [String] {
        let skipped = Set(skippedDirectories)
        return await roots.concurrentMap { root in
            await Blocking.run { cancellation in
                var paths: [String] = []
                Files.walk(root, cancellation) { entry in
                    let name = entry.name
                    if entry.depth > 0, entry.isDirectory, skipped.contains(name) {
                        return .skipContents
                    }
                    if names.contains(name) { paths.append(entry.path) }
                    return .enter
                }
                return paths
            }
        }
        .flatMap(\.self).uniqued()
    }
}
