/// Something that can be removed.
public struct CleanItem: Identifiable, Sendable {
    public enum Label: Hashable, Sendable {
        case path(String)
        case container(engine: String, name: String, image: String)
        case image(engine: String, reference: String)
        case buildCache(engine: String)
        case ollamaModel(String)
        case simulatorSystem(platform: String, version: String)
        case simulator(String)
        case emulator(String)
        case deviceBackup(String)
    }

    enum Usage: Sendable {
        /// pgrep arguments that match programs using the item.
        case process([String])
        /// Any program that has files of the item open.
        case openFiles
    }

    public let label: Label
    /// Nil when it is not a file or directory.
    public let path: String?
    public internal(set) var size: Int64 = 0
    /// Days since the last change, nil when unknown.
    public internal(set) var age: Int?
    var usage: Usage?
    /// Removal command instead of rm.
    var command: [String]?
    /// Checked again right before removal.
    var isValid: @Sendable () async -> Bool = { true }

    public var id: String { path ?? command?.joined(separator: " ") ?? "\(label)" }

    /// The program that removes the item, when it is not removed as a file.
    public var tool: String? { path == nil ? command?.first : nil }

    init(
        label: Label, path: String? = nil, size: Int64 = 0, age: Int? = nil,
        usage: Usage? = nil, command: [String]? = nil
    ) {
        self.label = label
        self.path = path
        self.size = size
        self.age = age
        self.usage = usage
        self.command = command
    }
}

/// What the user should know about a search besides the items.
public enum Notice: Hashable, Sendable {
    case noAccess(path: String)
    case engineDown(engine: String, message: String)
    /// Images share layers, so less space than shown will be freed.
    case sharedLayers
    /// It is unknown which versions the projects need.
    case projectsNotChecked
}

public struct Findings: Sendable {
    public internal(set) var items: [CleanItem] = []
    public internal(set) var notices: [Notice] = []

    public var size: Int64 { items.reduce(0) { $0 + $1.size } }

    static func + (left: Findings, right: Findings) -> Findings {
        Findings(items: left.items + right.items, notices: left.notices + right.notices)
    }
}

extension Findings {
    public mutating func drop(_ ids: Set<CleanItem.ID>) {
        items.removeAll { ids.contains($0.id) }
    }
}
