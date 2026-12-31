import Foundation

/// Rich text taken apart into its groups, so whole notes, comments and boxes can be lifted out of it and read one by one.
/// The letters themselves are left to macOS, which knows every old way of writing them down.
indirect enum RichPiece {
    case group([RichPiece])
    /// `\name5`
    case word(String, Int?)
    /// `\~`, `\{` and the like.
    case sign(UInt8)
    /// `\'e4`
    case byte([UInt8])
    case text(ArraySlice<UInt8>)
    case binary(ArraySlice<UInt8>)

    /// Nil if it isn't rich text at all, or is nested without end. What is missing at the end is closed.
    static func read(_ data: Data) -> [RichPiece]? {
        let bytes = [UInt8](data)
        guard bytes.starts(with: Array("{\\rtf".utf8)) else { return nil }
        var open: [[RichPiece]] = []
        var position = 0
        while position < bytes.count {
            switch bytes[position] {
            case 0x7B: // {
                guard open.count < 250 else { return nil }
                open.append([])
                position += 1
            case 0x7D: // }
                position += 1
                guard open.count > 1, let done = open.popLast() else { return open.first }
                open[open.count - 1].append(.group(done))
            case 0x5C: // \
                open[open.count - 1].append(control(bytes, &position))
            case 0x0A, 0x0D, 0x00:
                position += 1
            default:
                let start = position
                while position < bytes.count, ![0x7B, 0x7D, 0x5C, 0x0A, 0x0D, 0x00].contains(bytes[position]) { position += 1 }
                open[open.count - 1].append(.text(bytes[start..<position]))
            }
        }
        while open.count > 1, let done = open.popLast() { open[open.count - 1].append(.group(done)) }
        return open.first
    }

    private static func control(_ bytes: [UInt8], _ position: inout Int) -> RichPiece {
        position += 1
        guard position < bytes.count else { return .text([]) }
        func isLetter(_ byte: UInt8) -> Bool { (0x41...0x5A).contains(byte) || (0x61...0x7A).contains(byte) }
        func isDigit(_ byte: UInt8) -> Bool { (0x30...0x39).contains(byte) }
        let first = bytes[position]
        guard isLetter(first) else {
            position += 1
            guard first == 0x27 else { return .sign(first) }
            let end = min(position + 2, bytes.count), digits = Array(bytes[position..<end])
            position = end
            return .byte(digits)
        }
        let start = position
        while position < bytes.count, isLetter(bytes[position]) { position += 1 }
        let name = String(decoding: bytes[start..<position], as: UTF8.self)
        var number: Int?
        let digits = position
        if position + 1 < bytes.count, bytes[position] == 0x2D, isDigit(bytes[position + 1]) { position += 1 }
        while position < bytes.count, isDigit(bytes[position]) { position += 1 }
        if position > digits { number = Int(String(decoding: bytes[digits..<position], as: UTF8.self)) }
        if position < bytes.count, bytes[position] == 0x20 { position += 1 }
        guard name == "bin", let number, number > 0 else { return .word(name, number) }
        let end = min(bytes.count, position + min(number, bytes.count))
        defer { position = end }
        return .binary(bytes[position..<end])
    }

    func write(to bytes: inout [UInt8]) {
        switch self {
        case .group(let pieces):
            bytes.append(0x7B)
            for piece in pieces { piece.write(to: &bytes) }
            bytes.append(0x7D)
        case .word(let name, let number): bytes += Array("\\\(name)\(number.map(String.init) ?? "") ".utf8)
        case .sign(let sign): bytes += [0x5C, sign]
        case .byte(let digits): bytes += [0x5C, 0x27] + digits
        case .text(let text): bytes += text
        case .binary(let data): bytes += Array("\\bin\(data.count) ".utf8) + data
        }
    }

    /// What a group is for: its first word, and whether readers that don't know it are told to skip it.
    static func purpose(_ pieces: [RichPiece]) -> (name: String, canBeSkipped: Bool, rest: ArraySlice<RichPiece>) {
        var rest = pieces[...], canBeSkipped = false
        if case .sign(0x2A)? = rest.first {
            canBeSkipped = true
            rest = rest.dropFirst()
        }
        guard case .word(let name, _)? = rest.first else { return ("", canBeSkipped, rest) }
        return (name, canBeSkipped, rest.dropFirst())
    }

    /// The groups with this purpose, at any depth, without what is around them.
    static func groups(_ name: String, in pieces: some Sequence<RichPiece>) -> [ArraySlice<RichPiece>] {
        pieces.flatMap { piece -> [ArraySlice<RichPiece>] in
            guard case .group(let inside) = piece else { return [] }
            let purpose = purpose(inside)
            return purpose.name == name ? [purpose.rest] : groups(name, in: inside)
        }
    }

    static func number(_ name: String, in pieces: some Sequence<RichPiece>) -> Int? {
        for piece in pieces {
            if case .word(name, let number) = piece { return number }
            if case .group(let inside) = piece, let number = number(name, in: inside) { return number }
        }
        return nil
    }
}
