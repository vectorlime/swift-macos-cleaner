import Foundation

/// What piles up on any Mac: application caches, the Trash, installers, backups.
extension Finder {
    static let smallestCache: Int64 = 10 * 1024 * 1024
    private static let oldInstallerDays = 30

    /// In Library/Caches. History, passwords and cookies are stored elsewhere.
    private static let browsers = [
        "Google/Chrome", "Google/Chrome Beta", "Chromium", "BraveSoftware/Brave-Browser",
        "Firefox", "Microsoft Edge", "Arc", "company.thebrowser.Browser",
        "com.operasoftware.Opera", "Vivaldi", "Yandex/YandexBrowser",
    ].map { "Library/Caches/\($0)" }

    /// Everything in the directory; adds a notice when macOS denies access.
    private func children(_ path: String, _ notices: inout [Notice]) -> [String] {
        guard Files.isDirectory(path) else { return [] }
        do {
            return try Files.children(path)
        } catch {
            notices.append(.noAccess(path: environment.tidy(path)))
            return []
        }
    }

    func browserCaches() -> Findings {
        Findings(
            items: Self.browsers.map(environment.inHome).filter(Files.isDirectory)
                .map { item($0, usage: .openFiles) })
    }

    /// The paths without known ones; a directory with a known one inside gives its other children.
    private func without(
        _ known: [String], _ paths: [String], _ notices: inout [Notice]
    ) -> [String] {
        var result: [String] = []
        for path in paths where !known.contains(path) {
            if known.contains(where: { $0.isInside(path) }) {
                result += without(known, children(path, &notices), &notices)
            } else {
                result.append(path)
            }
        }
        return result
    }

    /// Caches and logs of applications, except Apple's and those in other categories.
    func applicationCaches() -> Findings {
        var notices: [Notice] = []
        let known = (Self.packageCaches.map(\.path) + Self.browsers).map(environment.inHome)
        let paths = ["Library/Caches", "Library/Logs"].flatMap {
            children(environment.inHome($0), &notices)
        }
        let items = without(known, paths, &notices)
            .filter { !$0.baseName.hasPrefix("com.apple.") }
            .map { item($0, usage: .openFiles) }
        return Findings(items: items, notices: notices)
    }

    func trash() -> Findings {
        var notices: [Notice] = []
        let items = children(environment.inHome(".Trash"), &notices).map { item($0) }
        return Findings(items: items, notices: notices)
    }

    func personalFiles() async -> Findings {
        var notices: [Notice] = []
        let installers = await children(environment.inHome("Downloads"), &notices)
            .filter { path in
                Files.kind(path) == .file
                    && [".dmg", ".pkg", ".iso", ".xip"].contains(where: path.lowercased().hasSuffix)
            }
            .concurrentFilter { path in
                await Blocking.run { Files.ageInDays(path, $0) } >= days ?? Self.oldInstallerDays
            }
        let itunes = environment.inHome("Library/iTunes")
        let firmware = await Blocking.run { cancellation in
            Files.find(in: itunes, cancellation) { $0.isFile && $0.name.hasSuffix(".ipsw") }
        }
        let backups = children(
            environment.inHome("Library/Application Support/MobileSync/Backup"), &notices
        ).filter(Files.isDirectory)
        return Findings(
            items: (installers + firmware).map { item($0) }
                + backups.map { item($0, label: .deviceBackup($0.baseName)) },
            notices: notices)
    }
}
