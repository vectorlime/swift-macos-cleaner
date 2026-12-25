import Foundation

public enum RemovalOutcome: Hashable, Sendable {
    case removed
    /// A program that uses the item is running.
    case inUse
    /// The item is gone or must not be removed any more.
    case changed
    case failed(message: String)
}

/// Finds and removes what takes disk space for nothing.
public struct DiskCleaner: Sendable {
    public let environment: CleanerEnvironment

    public init(environment: CleanerEnvironment) { self.environment = environment }

    public var freeSpace: Int64 { Files.freeSpace(at: environment.home) }

    /// Searches all categories at once and gives each as soon as it is ready.
    public func search(
        _ categories: [CleanCategory] = CleanCategory.allCases, options: SearchOptions
    ) -> AsyncStream<(CleanCategory, Findings)> {
        let finder = Finder(environment: environment, options: options)
        return AsyncStream { continuation in
            let task = Task {
                await withTaskGroup { group in
                    for category in categories {
                        group.addTask {
                            let findings = await finder.measured(category)
                            // Interrupted searches give incomplete results.
                            if !Task.isCancelled { continuation.yield((category, findings)) }
                        }
                    }
                }
                continuation.finish()
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    /// Removes items one after another. They are searched for again first, because
    /// a lot may have changed while the results were on the screen.
    public func remove(
        _ items: [(category: CleanCategory, item: CleanItem)], options: SearchOptions,
        progress: @Sendable (CleanItem, RemovalOutcome) async -> Void
    ) async {
        let finder = Finder(environment: environment, options: options)
        let categories = items.map(\.category).uniqued()
        let current = await categories.concurrentMap { await finder.find($0).items }
            .flatMap(\.self)
            .reduce(into: [String: CleanItem]()) { $0[$1.id] = $1 }
        for (_, item) in items {
            guard let found = current[item.id] else {
                await progress(item, .changed)
                continue
            }
            await progress(item, await remove(found, finder))
        }
    }

    private func remove(_ item: CleanItem, _ finder: Finder) async -> RemovalOutcome {
        if await isInUse(item) { return .inUse }
        if let path = item.path {
            guard isRemovable(path, roots: finder.roots) else { return .changed }
            var aged = item
            aged.age = await Blocking.run { Files.ageInDays(path, $0) }
            guard finder.isOldEnough(aged) else { return .changed }
        }
        guard await item.isValid() else { return .changed }
        let command = item.command ?? item.path.map { ["/bin/rm", "-rf", "--", $0] }
        guard let command, let program = command.first else { return .changed }
        let result = await environment.run(program, Array(command.dropFirst()), mergeErrors: true)
        return result.succeeded ? .removed : .failed(message: result.lines.first ?? "")
    }

    /// Only real files and directories at least two levels below home or below a root.
    func isRemovable(_ path: String, roots: [String]) -> Bool {
        guard let kind = Files.kind(path), kind != .other, path.hasPrefix("/") else { return false }
        let parts = path.split(separator: "/", omittingEmptySubsequences: false).dropFirst()
        guard !parts.contains(where: { ["", ".", ".."].contains($0) }) else { return false }
        if path.isInside(anyOf: roots) { return true }
        return path.isInside(environment.home)
            && path.dropFirst(environment.home.count + 1).contains("/")
    }

    /// True when a program using the item is running, or when pgrep cannot tell.
    private func isInUse(_ item: CleanItem) async -> Bool {
        switch item.usage {
        case nil: return false
        case .process(let arguments):
            return await environment.run("pgrep", arguments).code != 1
        case .openFiles:
            guard let path = item.path else { return false }
            return await !environment.run("lsof", ["-t", "+D", path]).lines.isEmpty
        }
    }
}
