import Foundation
import Testing

@testable import CleanerCore

struct BuildTests {
    private func rustProject(_ sandbox: Sandbox, _ name: String) throws {
        try sandbox.files(
            "Projects/\(name)/Cargo.toml", "Projects/\(name)/src/main.rs",
            "Projects/\(name)/target/.rustc_info.json")
    }

    @Test func rustRemovesOnlyCargoOutput() async throws {
        let sandbox = try Sandbox()
        try rustProject(sandbox, "app")
        try rustProject(sandbox, "with space")
        try rustProject(sandbox, "проект")
        try rustProject(sandbox, "tracked")
        let tracked = sandbox.projects + "/tracked"
        try sandbox.run("/usr/bin/git", "-C", tracked, "init", "-q")
        try sandbox.run("/usr/bin/git", "-C", tracked, "add", "-f", "target/.rustc_info.json")
        try sandbox.directories("Projects/not-cargo/target", "Projects/unmarked/target")
        try sandbox.files(
            "Projects/unmarked/Cargo.toml", "Projects/linked/Cargo.toml",
            "outside/.rustc_info.json", ".cache/moved-build/.rustc_info.json", ".cache/other/file")
        try FileManager.default.createSymbolicLink(
            atPath: sandbox.projects + "/linked/target",
            withDestinationPath: sandbox.home + "/outside")

        let findings = await sandbox.search(.rust)
        #expect(
            findings.labels == [
                .path("~/Projects/app/target"), .path("~/Projects/with space/target"),
                .path("~/Projects/проект/target"), .path("~/.cache/moved-build"),
            ])
        #expect(sandbox.exists("Projects/app/target"))

        let outcomes = await sandbox.remove(findings, .rust)
        #expect(outcomes == Array(repeating: .removed, count: 4))
        for path in [
            "Projects/app/target", "Projects/with space/target", "Projects/проект/target",
            ".cache/moved-build",
        ] { #expect(!sandbox.exists(path)) }
        for path in [
            "Projects/app/src/main.rs", "Projects/tracked/target", "Projects/not-cargo/target",
            "Projects/unmarked/target", "outside/.rustc_info.json", ".cache/other",
        ] { #expect(sandbox.exists(path)) }
    }

    @Test func runningProgramBlocksRemoval() async throws {
        let sandbox = try Sandbox()
        try rustProject(sandbox, "app")
        try sandbox.setBusy()
        #expect(await sandbox.clean(.rust) == [.inUse])
        #expect(sandbox.exists("Projects/app/target"))
    }

    @Test func daysKeepFreshOutput() async throws {
        let sandbox = try Sandbox()
        try rustProject(sandbox, "app")
        try rustProject(sandbox, "old")
        try sandbox.makeOld("Projects/old/target")
        #expect(await sandbox.clean(.rust, options: sandbox.options(days: 30)) == [.removed])
        #expect(!sandbox.exists("Projects/old/target"))
        #expect(sandbox.exists("Projects/app/target"))
    }

    @Test func changesAfterTheSearchAreNoticed() async throws {
        let sandbox = try Sandbox()
        for name in ["fresh", "gone", "tracked"] {
            try rustProject(sandbox, name)
            try sandbox.makeOld("Projects/\(name)/target")
        }
        let options = sandbox.options(days: 30)
        let findings = await sandbox.search(.rust, options: options)
        #expect(findings.items.count == 3)

        try sandbox.file("Projects/fresh/target/new")
        try FileManager.default.removeItem(atPath: sandbox.projects + "/gone/target")
        let tracked = sandbox.projects + "/tracked"
        try sandbox.run("/usr/bin/git", "-C", tracked, "init", "-q")
        try sandbox.run("/usr/bin/git", "-C", tracked, "add", "-f", "target/.rustc_info.json")

        let outcomes = await sandbox.remove(findings, .rust, options: options)
        #expect(outcomes == [.changed, .changed, .changed])
        #expect(sandbox.exists("Projects/fresh/target/new"))
        #expect(sandbox.exists("Projects/tracked/target"))
    }

    @Test func otherLanguages() async throws {
        let sandbox = try Sandbox()
        try sandbox.directories(
            "Projects/mobile/build", "Projects/mobile/.dart_tool", "Projects/mobile/lib",
            "Projects/web/build", "Projects/js/node_modules/dep/node_modules",
            "Projects/gradle/app/build", "Projects/gradle/.gradle", "Projects/maven/target",
            "Projects/cmake/out/_deps/sub", "Projects/meson/out/meson-private",
            "Projects/z/.zig-cache", "Projects/z/zig-out", "Projects/n/nimcache",
            "Projects/py/__pycache__", "Projects/py/.pytest_cache",
            "Projects/py/.venv/lib/__pycache__", "Projects/mobile/ios/Pods",
            "Projects/mobile/android/.gradle", "Projects/mobile/android/app/build",
            "Projects/nojs/node_modules")
        try sandbox.files(
            "Projects/mobile/pubspec.yaml", "Projects/js/package.json",
            "Projects/js/node_modules/dep/package.json", "Projects/gradle/settings.gradle",
            "Projects/gradle/app/build.gradle.kts", "Projects/maven/pom.xml",
            "Projects/cmake/CMakeLists.txt", "Projects/cmake/out/CMakeCache.txt",
            "Projects/cmake/out/_deps/sub/CMakeCache.txt", "Projects/insource/CMakeCache.txt",
            "Projects/insource/CMakeLists.txt", "Projects/z/build.zig",
            "Projects/mobile/android/settings.gradle",
            "Projects/mobile/android/app/build.gradle")

        #expect(
            await sandbox.search(.cpp).labels == [
                .path("~/Projects/cmake/out"), .path("~/Projects/meson/out"),
            ])
        await sandbox.clean(.java)
        #expect(!sandbox.exists("Projects/gradle/app/build"))
        #expect(!sandbox.exists("Projects/gradle/.gradle"))
        #expect(!sandbox.exists("Projects/maven/target"))
        #expect(sandbox.exists("Projects/mobile/android/.gradle"))

        for category in [CleanCategory.flutter, .node, .cpp, .zig, .nim, .python] {
            let outcomes = await sandbox.clean(category)
            #expect(!outcomes.isEmpty && outcomes.allSatisfy { $0 == .removed })
        }
        for path in [
            "mobile/build", "mobile/.dart_tool", "mobile/ios/Pods", "mobile/android/.gradle",
            "js/node_modules", "cmake/out", "meson/out", "z/zig-out", "z/.zig-cache",
            "n/nimcache", "py/__pycache__", "py/.pytest_cache",
        ] { #expect(!sandbox.exists("Projects/" + path), "\(path)") }
        for path in [
            "mobile/lib", "web/build", "nojs/node_modules", "cmake/CMakeLists.txt",
            "insource/CMakeCache.txt", "py/.venv/lib/__pycache__",
        ] { #expect(sandbox.exists("Projects/" + path), "\(path)") }
    }

    @Test func removalIsLimitedToHomeAndProjects() throws {
        let sandbox = try Sandbox()
        try sandbox.directories("a/b")
        try FileManager.default.createDirectory(
            atPath: sandbox.root + "/other/a", withIntermediateDirectories: true)
        let isRemovable = { sandbox.cleaner.isRemovable($0, roots: [sandbox.projects]) }
        #expect(isRemovable(sandbox.home + "/a/b"))
        #expect(!isRemovable(sandbox.home))
        #expect(!isRemovable(sandbox.home + "/a"))
        #expect(!isRemovable(sandbox.home + "/a/"))
        #expect(!isRemovable(sandbox.home + "/a/../a"))
        #expect(!isRemovable(sandbox.home + "/a/missing"))
        #expect(!isRemovable(sandbox.projects))
        #expect(!isRemovable(sandbox.root + "/other/a"))
    }
}
