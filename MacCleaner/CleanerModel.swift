import CleanerCore
import Foundation
import Observation

@Observable
final class CleanerModel {
    struct Entry: Identifiable {
        let category: CleanCategory
        let item: CleanItem

        var id: String { item.id }
    }

    /// Removal from the confirmation to the report.
    struct Removal {
        enum Stage { case confirmation, running, finished }

        let entries: [Entry]
        var stage = Stage.confirmation
        var outcomes: [String: RemovalOutcome] = [:]
        var freeBefore: Int64 = 0
        var freeAfter: Int64 = 0

        var size: Int64 { entries.reduce(0) { $0 + $1.item.size } }
        var problems: [Entry] { entries.filter { (outcomes[$0.id] ?? .removed) != .removed } }
    }

    let preferences = Preferences()
    private(set) var findings: [CleanCategory: Findings] = [:]
    private(set) var pending: Set<CleanCategory> = []
    private(set) var freeSpace: Int64 = 0
    private(set) var home: String?
    var removal: Removal?
    private var marked: Set<String> = []
    private var cleaner: DiskCleaner?
    private var searchTask: Task<Void, Never>?

    // MARK: Search

    var isSearching: Bool { !pending.isEmpty }

    /// Folders with projects: chosen by the user, or ~/Projects when it exists.
    var roots: [String] {
        if let roots = preferences.roots { return roots }
        guard let usual = home.map({ $0 + "/Projects" }),
            FileManager.default.fileExists(atPath: usual)
        else { return [] }
        return [usual]
    }

    private var options: SearchOptions { SearchOptions(roots: roots, days: preferences.days) }

    var totalSize: Int64 { findings.values.reduce(0) { $0 + $1.size } }

    func search() {
        guard removal == nil else { return }
        searchTask?.cancel()
        findings = [:]
        marked = []
        pending = Set(CleanCategory.allCases)
        searchTask = Task {
            guard let cleaner = await preparedCleaner(), !Task.isCancelled else { return }
            freeSpace = cleaner.freeSpace
            for await (category, found) in cleaner.search(options: options) {
                guard !Task.isCancelled else { return }
                findings[category] = found
                pending.remove(category)
            }
        }
    }

    func stopSearch() {
        searchTask?.cancel()
        pending = []
    }

    private func preparedCleaner() async -> DiskCleaner? {
        if let cleaner { return cleaner }
        guard let environment = await CleanerEnvironment.current() else {
            preconditionFailure("The home directory does not exist")
        }
        home = environment.home
        cleaner = DiskCleaner(environment: environment)
        return cleaner
    }

    // MARK: Marks

    func isMarked(_ item: CleanItem) -> Bool { marked.contains(item.id) }

    func mark(_ item: CleanItem, _ isMarked: Bool) {
        if isMarked { marked.insert(item.id) } else { marked.remove(item.id) }
    }

    /// Marked items; one found in two categories is given once.
    var markedEntries: [Entry] {
        var seen: Set<String> = []
        return CleanCategory.allCases.flatMap { category in
            (findings[category]?.items ?? [])
                .filter { marked.contains($0.id) && seen.insert($0.id).inserted }
                .map { Entry(category: category, item: $0) }
        }
    }

    // MARK: Removal

    func askToRemove() {
        let entries = markedEntries
        guard !entries.isEmpty, !isSearching else { return }
        removal = Removal(entries: entries)
    }

    func remove() {
        guard let cleaner, let entries = removal?.entries, removal?.stage == .confirmation
        else { return }
        removal?.stage = .running
        removal?.freeBefore = cleaner.freeSpace
        Task {
            await cleaner.remove(
                entries.map { ($0.category, $0.item) }, options: options
            ) { [weak self] item, outcome in
                await self?.record(outcome, for: item)
            }
            freeSpace = cleaner.freeSpace
            removal?.freeAfter = freeSpace
            removal?.stage = .finished
        }
    }

    private func record(_ outcome: RemovalOutcome, for item: CleanItem) {
        removal?.outcomes[item.id] = outcome
    }

    /// Leaves the report and takes what is gone off the lists.
    func finishRemoval() {
        guard let outcomes = removal?.outcomes else { return }
        let gone = outcomes.filter { $0.value == .removed || $0.value == .changed }.keys
        for category in findings.keys {
            findings[category]?.drop(Set(gone))
        }
        marked.subtract(gone)
        removal = nil
    }
}
