import Foundation

/// Numbers of a version: "android-37.0" gives 37 and 0.
struct Version: Sendable {
    let numbers: [Int]

    init(_ text: some StringProtocol) {
        numbers = text.split { !$0.isASCII || !$0.isNumber }.compactMap { Int($0) }
    }

    func isOlder(than other: Version) -> Bool {
        numbers.lexicographicallyPrecedes(other.numbers)
    }

    func hasPrefix(_ prefix: Version) -> Bool { numbers.starts(with: prefix.numbers) }
}

extension Array {
    /// Elements older than the newest one.
    func outdated(by version: (Element) -> Version) -> [Element] {
        filter { element in
            contains { version(element).isOlder(than: version($0)) }
        }
    }
}

/// Days since a date such as "2026-12-09 21:29:30 +0000 UTC".
func daysSince(_ text: String) -> Int? {
    guard let date = try? Date(String(text.prefix(10)), strategy: .iso8601.year().month().day())
    else { return nil }
    return Int(Date.now.timeIntervalSince(date) / 86400)
}

/// Bytes from decimal notation, such as "69.1 MB" or "1GB (50%)".
func parseSize(_ text: String) -> Int64? {
    guard let match = text.firstMatch(of: /([0-9.]+) *([A-Za-z])/), let number = Double(match.1)
    else { return nil }
    let factors: [String: Double] = ["B": 1, "K": 1e3, "M": 1e6, "G": 1e9, "T": 1e12]
    guard let factor = factors[match.2.uppercased()] else { return nil }
    return Int64((number * factor).rounded())
}
