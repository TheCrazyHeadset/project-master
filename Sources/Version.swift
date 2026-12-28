import Foundation

/// A release number such as 1.4 or v1.4.2. Anything else is refused, so nothing odd from a web page gets shown or opened.
struct Version: Comparable, CustomStringConvertible {
    let parts: [Int]

    init?(_ s: String) {
        let bare = s.hasPrefix("v") ? s.dropFirst() : s[...]
        let bits = bare.split(separator: ".", omittingEmptySubsequences: false)
        guard (1...4).contains(bits.count),
              bits.allSatisfy({ (1...6).contains($0.count) && $0.allSatisfy { ("0"..."9").contains($0) } }) else { return nil }
        parts = bits.map { Int($0)! }
    }

    var description: String { parts.map(String.init).joined(separator: ".") }

    private static func padded(_ v: Version) -> [Int] { v.parts + Array(repeating: 0, count: 4 - v.parts.count) }
    static func == (a: Version, b: Version) -> Bool { padded(a) == padded(b) }
    static func < (a: Version, b: Version) -> Bool { padded(a).lexicographicallyPrecedes(padded(b)) }
}
