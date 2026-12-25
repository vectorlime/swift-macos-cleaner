import Foundation
import Testing

@testable import CleanerCore

struct DownloadTests {
    @Test func models() async throws {
        let sandbox = try Sandbox(tools: ["ollama": #"log "ollama $*""#])
        let manifests = ".ollama/models/manifests/registry.ollama.ai"
        try sandbox.file(
            manifests + "/library/qwen/7b", #"{"layers":[{"size":1048576},{"size":1048576}]}"#)
        try sandbox.file(manifests + "/someone/tiny/latest", #"{"layers":[{"size":10}]}"#)
        try sandbox.file("Models/a.gguf")
        try #require(truncate(sandbox.home + "/Models/a.gguf", 60 << 20) == 0)
        try sandbox.files("Models/small.gguf", "Models/notes.txt")
        try sandbox.directories(".cache/huggingface/hub/models--a", ".cache/huggingface/hub/other")

        let findings = await sandbox.search(.models)
        #expect(
            findings.labels == [
                .ollamaModel("qwen:7b"), .ollamaModel("someone/tiny:latest"),
                .path("~/Models/a.gguf"), .path("~/.cache/huggingface/hub/models--a"),
            ])
        #expect(findings.items.first { $0.label == .ollamaModel("qwen:7b") }?.size == 2 << 20)
        await sandbox.remove(findings, .models).forEach { #expect($0 == .removed) }
        #expect(sandbox.log == ["ollama rm qwen:7b", "ollama rm someone/tiny:latest"])
        #expect(!sandbox.exists("Models/a.gguf"))
        #expect(sandbox.exists("Models/small.gguf"))
    }

    @Test func packageCaches() async throws {
        let sandbox = try Sandbox()
        try sandbox.files(
            ".npm/_cacache/a", ".npm/keep", "go/pkg/mod/lib@v1/a.go",
            ".m2/repository/mine/maven-metadata-local.xml")
        try sandbox.run("/bin/chmod", "-R", "a-w", sandbox.home + "/go/pkg/mod/lib@v1")
        #expect(await sandbox.clean(.caches) == [.removed, .removed])
        #expect(!sandbox.exists("go/pkg/mod"))
        #expect(!sandbox.exists(".npm/_cacache"))
        #expect(sandbox.exists(".npm/keep"))
        #expect(sandbox.exists(".m2/repository/mine"))
    }

    @Test func applicationsAndBrowsers() async throws {
        let sandbox = try Sandbox()
        for name in [
            "Caches/big.app", "Caches/com.apple.x", "Caches/open.app", "Caches/Homebrew",
            "Caches/Google/Chrome", "Caches/Google/Studio", "Logs/app",
        ] { try sandbox.data("Library/\(name)/data", megabytes: 11) }
        let history = "Library/Application Support/Google/Chrome/Default/History"
        try sandbox.files("Library/Caches/small.app/data", history)

        let findings = await sandbox.search(.apps)
        #expect(
            findings.labels == [
                .path("~/Library/Caches/big.app"), .path("~/Library/Caches/open.app"),
                .path("~/Library/Caches/Google/Studio"), .path("~/Library/Logs/app"),
            ])
        let open = try FileHandle(
            forReadingFrom: URL(filePath: sandbox.home + "/Library/Caches/open.app/data"))
        let outcomes = await sandbox.remove(findings, .apps)
        try open.close()
        #expect(outcomes.filter { $0 == .removed }.count == 3)
        #expect(outcomes.filter { $0 == .inUse }.count == 1)
        #expect(sandbox.exists("Library/Caches/open.app"))

        #expect(await sandbox.clean(.browsers) == [.removed])
        #expect(!sandbox.exists("Library/Caches/Google/Chrome"))
        #expect(sandbox.exists(history))
    }

    @Test func trashAndPersonalFiles() async throws {
        let sandbox = try Sandbox()
        let backup = "Library/Application Support/MobileSync/Backup/0001"
        try sandbox.directories(".Trash/folder", backup)
        try sandbox.files(
            ".Trash/a file", ".Trash/.DS_Store", "Downloads/new.dmg", "Downloads/old.DMG",
            "Downloads/old.txt")
        try sandbox.makeOld("Downloads/old.DMG")
        try sandbox.makeOld("Downloads/old.txt")
        #expect(await sandbox.clean(.trash) == [.removed, .removed])
        #expect(!sandbox.exists(".Trash/a file"))
        #expect(await sandbox.clean(.files) == [.removed, .removed])
        #expect(!sandbox.exists("Downloads/old.DMG"))
        #expect(!sandbox.exists(backup))
        #expect(sandbox.exists("Downloads/new.dmg"))
        #expect(sandbox.exists("Downloads/old.txt"))
    }

    @Test func deniedAccessIsReported() async throws {
        let sandbox = try Sandbox()
        try sandbox.directories(".Trash")
        try sandbox.run("/bin/chmod", "000", sandbox.home + "/.Trash")
        #expect(await sandbox.search(.trash).notices == [.noAccess(path: "~/.Trash")])
    }
}
