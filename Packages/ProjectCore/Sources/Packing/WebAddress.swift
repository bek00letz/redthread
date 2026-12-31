import Foundation

public enum WebAddress {
    /// A plain web or mail address, which every program can read. A Word file or an e-book with another one in its list
    /// of links may be refused as a whole.
    public static func isPlain(_ link: String) -> Bool {
        let lower = link.lowercased()
        guard let start = ["https://", "http://", "mailto:"].first(where: { lower.hasPrefix($0) }) else { return false }
        let rest = Array(link.utf8.dropFirst(start.utf8.count))
        let signs = Set("-._~/?#&=+,;:@!$'()*%".utf8)
        func isLetterOrDigit(_ byte: UInt8) -> Bool {
            (0x30...0x39).contains(byte) || (0x41...0x5A).contains(byte) || (0x61...0x7A).contains(byte)
        }
        guard let first = rest.first, isLetterOrDigit(first), rest.allSatisfy({ isLetterOrDigit($0) || signs.contains($0) }),
              rest.count(where: { $0 == UInt8(ascii: "#") }) <= 1 else { return false }
        if start != "mailto:" {
            // Between the slashes only a name, without a port or a user.
            let host = rest.prefix { !"/?#".utf8.contains($0) }
            let name = String(decoding: host, as: UTF8.self)
            guard host.allSatisfy({ isLetterOrDigit($0) || $0 == 0x2D || $0 == 0x2E }), !name.contains(".."), !name.hasSuffix("-"),
                  !name.contains(".-"), !name.contains("-.") else { return false }
        }
        for index in rest.indices where rest[index] == UInt8(ascii: "%") {
            guard index + 2 < rest.count, rest[(index + 1)...(index + 2)].allSatisfy({ Character(UnicodeScalar($0)).isHexDigit })
            else { return false }
        }
        return true
    }
}
