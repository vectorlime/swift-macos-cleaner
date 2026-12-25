import Foundation
import Testing

@testable import CleanerCore

/// A throwaway home directory with fake tools; the real one is never touched.
final class Sandbox: Sendable {
    let root: String
    let home: String
    let cleaner: DiskCleaner

    var projects: String { home + "/Projects" }

    init(tools: [String: String] = [:]) throws {
        let directory = FileManager.default.temporaryDirectory
            .appending(path: "cleaner-\(UUID().uuidString)").path
        try FileManager.default.createDirectory(
            atPath: directory + "/home/Projects", withIntermediateDirectories: true)
        root = try #require(Files.realDirectory(directory))
        home = root + "/home"
        // pgrep finds a running program only when the file "busy" exists. The
        // others keep the searches away from the tools installed on this Mac.
        let harmless = [
            "pgrep": "[ -e '\(root)/busy' ]",
            "xcode-select": "exit 1",
            "flutter": "", "rustup": "", "podman": "", "docker": "", "ollama": "",
        ]
        let log = root + "/log"
        for (name, script) in harmless.merging(tools, uniquingKeysWith: { _, new in new }) {
            let path = root + "/bin/" + name
            try Self.write("#!/bin/bash\nlog() { echo \"$*\" >> '\(log)'; }\n\(script)\n", to: path)
            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: path)
        }
        cleaner = DiskCleaner(
            environment: try #require(
                CleanerEnvironment(
                    home: home,
                    searchPath: [root + "/bin", "/usr/bin", "/bin", "/usr/sbin", "/sbin"])))
    }

    deinit {
        _ = try? run("/bin/chmod", "-R", "u+rwX", root)
        try? FileManager.default.removeItem(atPath: root)
    }

    private static func write(_ text: String, to path: String) throws {
        try FileManager.default.createDirectory(
            atPath: path.parentPath, withIntermediateDirectories: true)
        try Data(text.utf8).write(to: URL(filePath: path))
    }

    // MARK: Files, relative to home

    func file(_ relative: String, _ text: String = "") throws {
        try Self.write(text, to: home + "/" + relative)
    }

    func files(_ relatives: String...) throws {
        for relative in relatives { try file(relative) }
    }

    func directories(_ relatives: String...) throws {
        for relative in relatives {
            try FileManager.default.createDirectory(
                atPath: home + "/" + relative, withIntermediateDirectories: true)
        }
    }

    /// A file that takes real disk space.
    func data(_ relative: String, megabytes: Int) throws {
        try file(relative)
        try Data(repeating: 1, count: megabytes << 20)
            .write(to: URL(filePath: home + "/" + relative))
    }

    func makeOld(_ relative: String) throws {
        let path = home + "/" + relative
        let date = Date(timeIntervalSince1970: 1_577_836_800)
        let contents = FileManager.default.enumerator(atPath: path)?.compactMap { $0 as? String }
        for name in (contents ?? []).map({ path + "/" + $0 }) + [path] {
            try FileManager.default.setAttributes([.modificationDate: date], ofItemAtPath: name)
        }
    }

    func exists(_ relative: String) -> Bool { Files.exists(home + "/" + relative) }

    func setBusy() throws { try Self.write("", to: root + "/busy") }

    @discardableResult
    func run(_ program: String, _ arguments: String...) throws -> Int32 {
        let process = Process()
        process.executableURL = URL(filePath: program)
        process.arguments = arguments
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
        return process.terminationStatus
    }

    // MARK: Cleaning

    func options(days: Int? = nil) -> SearchOptions {
        SearchOptions(roots: [projects], days: days)
    }

    func search(_ category: CleanCategory, options: SearchOptions? = nil) async -> Findings {
        for await (_, findings) in cleaner.search([category], options: options ?? self.options()) {
            return findings
        }
        return Findings()
    }

    func remove(
        _ findings: Findings, _ category: CleanCategory, options: SearchOptions? = nil
    ) async -> [RemovalOutcome] {
        let outcomes = Outcomes()
        await cleaner.remove(
            findings.items.map { (category, $0) }, options: options ?? self.options()
        ) { _, outcome in await outcomes.append(outcome) }
        return await outcomes.all
    }

    /// Removes everything that the search gives.
    @discardableResult
    func clean(
        _ category: CleanCategory, options: SearchOptions? = nil
    ) async -> [RemovalOutcome] {
        await remove(await search(category, options: options), category, options: options)
    }

    /// Commands that fake tools have been given.
    var log: Set<String> {
        Set(Files.text(root + "/log").split(separator: "\n").map(String.init))
    }
}

private actor Outcomes {
    private(set) var all: [RemovalOutcome] = []
    func append(_ outcome: RemovalOutcome) { all.append(outcome) }
}

extension Findings {
    var labels: Set<CleanItem.Label> { Set(items.map(\.label)) }
}
