/// Build output inside projects.
extension Finder {
    static let cargoUsage = CleanItem.Usage.process(["-x", "cargo|rustc"])
    static let flutterUsage = CleanItem.Usage.process(
        ["-f", "flutter_tools.snapshot.* (run|build|test|pub)"])
    static let javaUsage = CleanItem.Usage.process(
        ["-f", "GradleDaemon|GradleWrapperMain|plexus.classworlds"])

    /// Items for those paths that are directories without files under git and pass the test.
    private func directories(
        _ paths: [String], usage: @Sendable (String) -> CleanItem.Usage?,
        where test: @escaping @Sendable (String) -> Bool = { _ in true }
    ) async -> Findings {
        let isValid: @Sendable (String) async -> Bool = { path in
            guard Files.isDirectory(path), test(path) else { return false }
            return await !isTrackedByGit(path)
        }
        let items = await paths.concurrentFilter(isValid).map { path in
            var item = item(path, usage: usage(path))
            item.isValid = { await isValid(path) }
            return item
        }
        return Findings(items: items)
    }

    private func output(_ names: [String], of projects: [String]) -> [String] {
        projects.flatMap { project in names.map { project.appending(component: $0) } }
    }

    private static func isCargoOutput(_ path: String) -> Bool {
        Files.exists(path.appending(component: ".rustc_info.json"))
            || Files.exists(path.appending(component: "CACHEDIR.TAG"))
    }

    func rustBuilds() async -> Findings {
        // Build directories moved out of the project with CARGO_TARGET_DIR.
        let moved = Files.subdirectories(environment.inHome(".cache")).filter {
            Files.exists($0.appending(component: ".rustc_info.json"))
        }
        let targets = output(["target"], of: await projects(with: "Cargo.toml"))
        return await directories(
            (targets + moved).uniqued(), usage: { _ in Self.cargoUsage },
            where: Self.isCargoOutput)
    }

    func flutterBuilds() async -> Findings {
        await directories(
            output(
                [
                    "build", ".dart_tool", "ios/Pods", "macos/Pods", "android/.gradle",
                    "android/app/.cxx",
                ],
                of: await projects(with: "pubspec.yaml")),
            usage: { _ in Self.flutterUsage })
    }

    func nodeModules() async -> Findings {
        await directories(
            output(["node_modules"], of: await projects(with: "package.json")),
            // Development servers run from inside node_modules.
            usage: { .process(["-f", "\($0.regexQuoted)/|npm (install|ci)"]) })
    }

    func javaBuilds() async -> Findings {
        let gradle = await projects(
            with: "build.gradle", "build.gradle.kts", "settings.gradle", "settings.gradle.kts"
        ).filter { !isFlutterAndroid($0) }
        let maven = await projects(with: "pom.xml")
        return await directories(
            output(["build", ".gradle", ".kotlin", ".cxx"], of: gradle)
                + output(["target"], of: maven),
            usage: { _ in Self.javaUsage },
            // A project may have both pom.xml and Cargo.toml.
            where: { !Self.isCargoOutput($0) })
    }

    /// True for the android directory of a Flutter project and its modules.
    private func isFlutterAndroid(_ project: String) -> Bool {
        [project.parentPath, project.parentPath.parentPath].contains {
            Files.exists($0.appending(component: "pubspec.yaml"))
        }
    }

    /// CMake and Meson build directories, whatever their names are.
    func cppBuilds() async -> Findings {
        let paths = await projects(with: "CMakeCache.txt", "meson-private")
        return await directories(
            paths.filter { !$0.isInside(anyOf: paths) },
            usage: { _ in .process(["-x", "cmake|ninja|make|clang|meson"]) },
            // A build made right in the source directory cannot be removed as a whole.
            where: { path in
                let has = { Files.exists(path.appending(component: $0)) }
                return (has("CMakeCache.txt") || has("meson-private"))
                    && !has("CMakeLists.txt") && !has("meson.build")
            })
    }

    func zigBuilds() async -> Findings {
        await directories(
            output([".zig-cache", "zig-cache", "zig-out"], of: await projects(with: "build.zig")),
            usage: { _ in .process(["-x", "zig"]) })
    }

    func nimBuilds() async -> Findings {
        await directories(
            await markerPaths("nimcache"), usage: { _ in .process(["-x", "nim|nimble"]) })
    }

    /// Caches of Python and its tools; virtual environments are left alone.
    func pythonCaches() async -> Findings {
        await directories(
            await markerPaths("__pycache__", ".pytest_cache", ".mypy_cache", ".ruff_cache"),
            usage: { _ in nil },
            where: { !$0.contains("/site-packages/") })
    }
}
