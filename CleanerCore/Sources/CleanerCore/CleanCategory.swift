public enum CleanCategory: String, CaseIterable, Identifiable, Sendable {
    case rust, flutter, node, java, cpp, zig, nim, python
    case containers, models, caches, sdk, xcode, android
    case apps, browsers, trash, files

    public var id: Self { self }

    /// Things that cannot be downloaded or built again as a matter of course.
    public var isMarkedOneByOne: Bool { self == .models || self == .files }

    /// Items depend on what the projects need.
    public var dependsOnProjects: Bool { self == .sdk || self == .android }
}
