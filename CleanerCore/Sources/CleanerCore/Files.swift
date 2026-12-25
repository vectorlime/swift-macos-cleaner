import Darwin
import Foundation

enum FileKind { case directory, file, other }

/// File system access that never follows symlinks.
enum Files {
    static func kind(_ path: String) -> FileKind? {
        var info = stat()
        guard lstat(path, &info) == 0 else { return nil }
        return switch info.st_mode & S_IFMT {
        case S_IFDIR: .directory
        case S_IFREG: .file
        default: .other
        }
    }

    static func exists(_ path: String) -> Bool { kind(path) != nil }

    static func isDirectory(_ path: String) -> Bool { kind(path) == .directory }

    /// Canonical name of a directory, or nil when there is no such directory.
    static func realDirectory(_ path: String) -> String? {
        guard let resolved = realpath(path, nil) else { return nil }
        defer { free(resolved) }
        let result = String(cString: resolved)
        return isDirectory(result) ? result : nil
    }

    /// Everything directly in a directory; throws when macOS denies access.
    static func children(_ path: String) throws -> [String] {
        try FileManager.default.contentsOfDirectory(atPath: path)
            .filter { $0 != ".DS_Store" }
            .map { path.appending(component: $0) }
    }

    static func subdirectories(_ path: String) -> [String] {
        guard let children = try? children(path) else { return [] }
        return children.filter(isDirectory)
    }

    static func text(_ path: String) -> String {
        guard let data = FileManager.default.contents(atPath: path) else { return "" }
        return String(decoding: data, as: UTF8.self)
    }

    static func freeSpace(at path: String) -> Int64 {
        var info = statfs()
        guard statfs(path, &info) == 0 else { return 0 }
        return Int64(info.f_bavail) * Int64(info.f_bsize)
    }

    // MARK: Walking a tree

    struct Entry {
        fileprivate let pointer: UnsafeMutablePointer<FTSENT>

        var depth: Int { Int(pointer.pointee.fts_level) }
        var isDirectory: Bool { Int32(pointer.pointee.fts_info) == FTS_D }
        var isFile: Bool { Int32(pointer.pointee.fts_info) == FTS_F }
        var info: stat? { pointer.pointee.fts_statp?.pointee }
        var path: String { String(cString: pointer.pointee.fts_path) }
        var name: String {
            let entry = pointer.pointee
            return String(cString: entry.fts_path + Int(entry.fts_pathlen) - Int(entry.fts_namelen))
        }
    }

    enum Step { case enter, skipContents, stop }

    /// Visits everything in a tree, directories before their contents.
    static func walk(_ root: String, _ cancellation: Cancellation, visit: (Entry) -> Step) {
        guard let start = strdup(root) else { return }
        defer { free(start) }
        var arguments: [UnsafeMutablePointer<CChar>?] = [start, nil]
        guard let stream = fts_open(&arguments, FTS_PHYSICAL | FTS_NOCHDIR, nil) else { return }
        defer { fts_close(stream) }
        while !cancellation.isCancelled, let pointer = fts_read(stream) {
            if Int32(pointer.pointee.fts_info) == FTS_DP { continue }
            switch visit(Entry(pointer: pointer)) {
            case .enter: break
            case .skipContents: fts_set(stream, pointer, FTS_SKIP)
            case .stop: return
            }
        }
    }

    static func find(
        in root: String, _ cancellation: Cancellation, where isIncluded: (Entry) -> Bool
    ) -> [String] {
        var paths: [String] = []
        walk(root, cancellation) { entry in
            if isIncluded(entry) { paths.append(entry.path) }
            return .enter
        }
        return paths
    }

    /// Space taken on disk; files with several hard links are counted once.
    static func diskSize(_ path: String, _ cancellation: Cancellation) -> Int64 {
        var total: Int64 = 0
        var seen: Set<FileIdentity> = []
        walk(path, cancellation) { entry in
            guard let info = entry.info else { return .enter }
            if !entry.isDirectory, info.st_nlink > 1,
                !seen.insert(FileIdentity(device: info.st_dev, inode: info.st_ino)).inserted
            {
                return .enter
            }
            total += Int64(info.st_blocks) * 512
            return .enter
        }
        return total
    }

    private struct FileIdentity: Hashable {
        let device: dev_t
        let inode: ino_t
    }

    /// Days since the last change in the top levels of a tree.
    static func ageInDays(_ path: String, _ cancellation: Cancellation) -> Int {
        var latest: Int?
        walk(path, cancellation) { entry in
            if let info = entry.info {
                latest = max(latest ?? .min, info.st_mtimespec.tv_sec)
            }
            return entry.depth < 2 ? .enter : .skipContents
        }
        guard let latest else { return 0 }
        return max(0, (Int(Date.now.timeIntervalSince1970) - latest) / 86400)
    }
}

// MARK: - Paths as text

extension String {
    func appending(component: String) -> String { self + "/" + component }

    var parentPath: String { String(self[..<(lastIndex(of: "/") ?? startIndex)]) }

    var baseName: String {
        guard let slash = lastIndex(of: "/") else { return self }
        return String(self[index(after: slash)...])
    }

    func isInside(_ directory: String) -> Bool { hasPrefix(directory + "/") }

    func isInside(anyOf directories: [String]) -> Bool { directories.contains(where: isInside) }

    /// The text as a regular expression that matches only itself.
    var regexQuoted: String {
        reduce(into: "") { result, character in
            if ".[]()*+?{}|^$\\".contains(character) { result.append("\\") }
            result.append(character)
        }
    }
}

extension Sequence where Element: Hashable {
    func uniqued() -> [Element] {
        var seen: Set<Element> = []
        return filter { seen.insert($0).inserted }
    }
}
