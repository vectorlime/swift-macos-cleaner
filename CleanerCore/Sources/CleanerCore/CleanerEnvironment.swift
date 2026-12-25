import Darwin
import Foundation

/// The home directory being cleaned and where programs are searched for.
public struct CleanerEnvironment: Sendable {
    public let home: String
    let searchPath: [String]

    /// Fails when the home directory does not exist.
    public init?(home: String, searchPath: [String]) {
        guard let home = Files.realDirectory(home) else { return nil }
        self.home = home
        self.searchPath = searchPath.filter { $0.hasPrefix("/") }.uniqued()
    }

    /// The environment of the current user.
    public static func current() async -> CleanerEnvironment? {
        let variables = ProcessInfo.processInfo.environment
        let home = variables["HOME"] ?? NSHomeDirectory()
        let shell = variables["SHELL"] ?? "/bin/zsh"
        let shellPath = await Blocking.run { _ in shellSearchPath(shell: shell) }
        return CleanerEnvironment(
            home: home,
            searchPath: shellPath + usualDirectories(home: home)
                + (variables["PATH"] ?? "").split(separator: ":").map(String.init)
                + ["/usr/bin", "/bin", "/usr/sbin", "/sbin"]
        )
    }

    func inHome(_ relative: String) -> String { home.appending(component: relative) }

    func tidy(_ path: String) -> String {
        path.isInside(home) ? "~" + path.dropFirst(home.count) : path
    }

    func locate(_ program: String) -> String? {
        if program.hasPrefix("/") { return program }
        return searchPath.lazy.map { $0.appending(component: program) }
            .first { access($0, X_OK) == 0 && !Files.isDirectory($0) }
    }

    /// Applications do not get PATH from the shell settings, so the shell is asked for it.
    private static func shellSearchPath(shell: String) -> [String] {
        let output = FileManager.default.temporaryDirectory.appending(
            path: "path-\(UUID().uuidString)")
        guard FileManager.default.createFile(atPath: output.path, contents: nil) else { return [] }
        defer { unlink(output.path) }
        guard let handle = try? FileHandle(forWritingTo: output) else { return [] }
        defer { try? handle.close() }

        let process = Process()
        process.executableURL = URL(filePath: shell)
        process.arguments = ["-ilc", "/usr/bin/env"]
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = handle
        process.standardError = FileHandle.nullDevice
        let finished = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in finished.signal() }
        guard (try? process.run()) != nil else { return [] }
        if finished.wait(timeout: .now() + 10) == .timedOut {
            kill(process.processIdentifier, SIGKILL)
        }
        let prefix = "PATH="
        let line = Files.text(output.path).split(separator: "\n").last { $0.hasPrefix(prefix) }
        return line?.dropFirst(prefix.count).split(separator: ":").map(String.init) ?? []
    }

    private static func usualDirectories(home: String) -> [String] {
        [
            "/opt/homebrew/bin", "/usr/local/bin", "/opt/local/bin", "/opt/podman/bin",
            "/Applications/Docker.app/Contents/Resources/bin",
            "/Applications/Ollama.app/Contents/Resources",
        ] + [".cargo/bin", ".docker/bin", ".orbstack/bin"].map { home.appending(component: $0) }
    }
}
