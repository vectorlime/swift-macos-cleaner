import Foundation

struct CommandResult: Sendable {
    let lines: [String]
    let code: Int32

    var succeeded: Bool { code == 0 }
}

extension CleanerEnvironment {
    /// Runs a program to its end. A program that cannot be started gives code 127.
    func run(
        _ program: String, _ arguments: [String], mergeErrors: Bool = false
    ) async -> CommandResult {
        guard let executable = locate(program) else {
            return CommandResult(lines: ["\(program): command not found"], code: 127)
        }
        return await Blocking.run { cancellation in
            let process = Process()
            let output = Pipe()
            process.executableURL = URL(filePath: executable)
            process.arguments = arguments
            process.environment = processVariables
            process.standardInput = FileHandle.nullDevice
            process.standardOutput = output
            process.standardError = mergeErrors ? output : FileHandle.nullDevice
            do {
                try process.run()
                cancellation.onCancel { process.terminate() }
                let data = try output.fileHandleForReading.readToEnd() ?? Data()
                process.waitUntilExit()
                cancellation.onCancel(nil)
                let text = String(decoding: data, as: UTF8.self)
                return CommandResult(
                    lines: text.split(separator: "\n").map(String.init),
                    code: process.terminationStatus
                )
            } catch {
                return CommandResult(lines: [error.localizedDescription], code: 127)
            }
        }
    }

    func isInstalled(_ program: String) -> Bool { locate(program) != nil }

    private var processVariables: [String: String] {
        ProcessInfo.processInfo.environment.merging([
            "HOME": home,
            "PATH": searchPath.joined(separator: ":"),
            // Output is parsed, and grep is several times faster on bytes.
            "LC_ALL": "C",
        ]) { _, new in new }
    }
}
