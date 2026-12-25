import Foundation
import Observation

/// Settings kept between launches.
@Observable
final class Preferences {
    private static let rootsKey = "projectFolders"
    private static let daysKey = "minimumAge"

    private let defaults = UserDefaults.standard

    /// Nil until the user changes the list.
    var roots: [String]? {
        didSet { defaults.set(roots, forKey: Self.rootsKey) }
    }

    /// Nil when things of any age are shown.
    var days: Int? {
        didSet { defaults.set(days, forKey: Self.daysKey) }
    }

    init() {
        roots = defaults.stringArray(forKey: Self.rootsKey)
        days = defaults.object(forKey: Self.daysKey) as? Int
    }
}
