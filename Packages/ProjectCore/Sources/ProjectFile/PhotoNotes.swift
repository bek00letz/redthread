import Foundation

/// The notes a camera leaves in a photo (Exif), which are built like a TIFF file. Four of them are needed to show it as it
/// is meant: how the camera was held, how large it is on paper, and which colours it is in if no profile says so.
struct PhotoNotes {
    struct Entry { let tag: Int, type: Int, count: Int, value: Range<Int>, place: Int }
    struct List { let start: Int, entries: [Entry], next: Int }

    let bytes: [UInt8], isLittle: Bool, first: Int

    init?(_ bytes: [UInt8]) {
        guard bytes.count >= 8 else { return nil }
        if bytes.starts(with: [0x49, 0x49, 0x2A, 0]) { isLittle = true } else if bytes.starts(with: [0x4D, 0x4D, 0, 0x2A]) { isLittle = false } else { return nil }
        self.bytes = bytes
        first = bytes.number(4, 4, isLittle: isLittle)
    }

    func number(_ position: Int, _ count: Int) -> Int? {
        position >= 0 && position + count <= bytes.count ? bytes.number(position, count, isLittle: isLittle) : nil
    }

    private static let widths = [1: 1, 2: 1, 3: 2, 4: 4, 5: 8, 6: 1, 7: 1, 8: 2, 9: 4, 10: 8, 11: 4, 12: 8, 13: 4]

    /// Nil if it reaches beyond the file.
    func list(at start: Int) -> List? {
        guard start >= 8, let count = number(start, 2), let next = number(start + 2 + count * 12, 4) else { return nil }
        var entries: [Entry] = []
        for index in 0..<count {
            let place = start + 2 + index * 12
            guard let tag = number(place, 2), let type = number(place + 2, 2), let many = number(place + 4, 4) else { return nil }
            // One of a type nobody knows can't be taken along.
            guard let width = Self.widths[type] else { continue }
            let size = width * many, from = size <= 4 ? place + 8 : number(place + 8, 4) ?? bytes.count
            guard from + size <= bytes.count else { return nil }
            entries.append(Entry(tag: tag, type: type, count: many, value: from..<(from + size), place: place))
        }
        return List(start: start, entries: entries, next: next)
    }

    /// The numbers of an entry that counts in whole ones.
    func numbers(_ entry: Entry) -> [Int]? {
        guard let width = [1: 1, 3: 2, 4: 4, 13: 4][entry.type] else { return nil }
        return (0..<entry.count).map { bytes.number(entry.value.lowerBound + $0 * width, width, isLittle: isLittle) }
    }

    // MARK: New ones

    /// New notes with only what is needed, or nil if nothing is.
    /// - Parameter turn: how it was held, if this Mac knows. That can also be written somewhere else.
    static func shown(_ old: [UInt8]?, _ turn: UInt16?, onlyTurn: Bool = false) -> [UInt8]? {
        let notes = old.flatMap(PhotoNotes.init), main = notes.flatMap { $0.list(at: $0.first) }
        func entry(_ tag: Int, in list: List?) -> Entry? { list?.entries.first { $0.tag == tag } }
        func number(_ tag: Int, in list: List?) -> Int? { entry(tag, in: list).flatMap { notes?.numbers($0)?.first } }
        func inside(_ tag: Int, of list: List?) -> List? { number(tag, in: list).flatMap { notes?.list(at: $0) } }
        /// Two whole numbers, one over the other.
        func fraction(_ tag: Int) -> [UInt8]? {
            guard let notes, let entry = entry(tag, in: main), entry.type == 5, entry.count == 1 else { return nil }
            return [0, 4].flatMap { UInt32(notes.bytes.number(entry.value.lowerBound + $0, 4, isLittle: notes.isLittle)).bytes }
        }

        var entries: [(tag: UInt16, type: UInt16, count: UInt32, value: [UInt8])] = []
        let held = turn ?? number(0x0112, in: main).flatMap { (2...8).contains($0) ? UInt16($0) : nil }
        if let held { entries.append((0x0112, 3, 1, held.bytes)) }
        if !onlyTurn, let across = fraction(0x011A), let down = fraction(0x011B) {
            entries += [(0x011A, 5, 1, across), (0x011B, 5, 1, down), (0x0128, 3, 1, UInt16(clamping: number(0x0128, in: main) ?? 2).bytes)]
        }
        // A camera set to Adobe RGB may say so only here, in two places.
        let camera = inside(0x8769, of: main), exchange = inside(0xA005, of: camera)
        let isAdobe = !onlyTurn && entry(1, in: exchange).map { notes?.bytes[$0.value].starts(with: Array("R03".utf8)) == true } == true
        if entries.isEmpty, !isAdobe { return nil }

        /// - Parameter start: where the list begins. Values that don't fit into an entry follow it.
        func list(_ entries: [(tag: UInt16, type: UInt16, count: UInt32, value: [UInt8])], at start: Int) -> [UInt8] {
            var result = UInt16(entries.count).bytes, values: [UInt8] = []
            for entry in entries {
                result += entry.tag.bytes + entry.type.bytes + entry.count.bytes
                if entry.value.count <= 4 { result += entry.value + [UInt8](repeating: 0, count: 4 - entry.value.count) } else {
                    result += UInt32(start + 6 + entries.count * 12 + values.count).bytes
                    values += entry.value
                }
            }
            return result + [0, 0, 0, 0] + values
        }
        var result: [UInt8] = [0x4D, 0x4D, 0, 0x2A, 0, 0, 0, 8]
        guard isAdobe else { return result + list(entries, at: 8) }
        let size = list(entries + [(0x8769, 4, 1, UInt32(0).bytes)], at: 8).count, second = 8 + size, third = second + 2 + 2 * 12 + 4
        result += list(entries + [(0x8769, 4, 1, UInt32(second).bytes)], at: 8)
        result += list([(0xA001, 3, 1, UInt16(0xFFFF).bytes), (0xA005, 4, 1, UInt32(third).bytes)], at: second)
        return result + list([(1, 2, 4, Array("R03".utf8) + [0])], at: third)
    }
}

// MARK: - Files that say where in them everything is

/// These can't be made shorter without moving everything. So they keep their length, and what isn't needed is empty.
extension OutgoingPicture {
    /// What a page of a TIFF needs to be shown, and where its dots are. None of it is text.
    private static let ofTIFF: Set<Int> = Set([
        254, 255, 256, 257, 258, 259, 262, 263, 264, 265, 266, 273, 274, 277, 278, 279, 280, 281, 282, 283, 284, 286, 287, 290, 291, 292, 293, 296, 297,
        301, 317, 318, 319, 320, 321, 322, 323, 324, 325, 332, 334, 336, 338, 339, 340, 341, 342, 347, 512, 513, 514, 515, 517, 518, 519, 520, 521,
        529, 530, 531, 532, 34675,
    ])

    static func tiff(_ bytes: [UInt8]) -> [UInt8]? {
        guard let file = PhotoNotes(bytes) else { return nil }
        var result = [UInt8](repeating: 0, count: bytes.count), at = file.first, known: Set<Int> = []
        func keep(_ range: Range<Int>) -> Bool {
            guard range.lowerBound >= 0, range.upperBound <= bytes.count else { return false }
            result.replaceSubrange(range, with: bytes[range])
            return true
        }
        guard keep(0..<8) else { return nil }
        while at != 0 {
            guard known.insert(at).inserted, let page = file.list(at: at) else { return nil }
            var place = at + 2
            let kept = page.entries.filter { ofTIFF.contains($0.tag) && $0.type != 2 }
            for entry in kept {
                result.replaceSubrange(place..<(place + 12), with: bytes[entry.place..<(entry.place + 12)])
                place += 12
                if entry.value.count > 4, !keep(entry.value) { return nil }
            }
            let count = UInt16(kept.count).bytes, next = UInt32(page.next).bytes
            result.replaceSubrange(at..<(at + 2), with: file.isLittle ? count.reversed() : count)
            result.replaceSubrange(place..<(place + 4), with: file.isLittle ? next.reversed() : next)
            // The dots, in strips or tiles, or as one JPEG in very old files.
            func all(_ tag: Int) -> [Int]? { kept.first { $0.tag == tag }.flatMap(file.numbers) }
            var hasDots = false
            for (places, sizes) in [(273, 279), (324, 325), (513, 514)] {
                guard let places = all(places), let sizes = all(sizes) else { continue }
                guard places.count == sizes.count else { return nil }
                for (start, size) in zip(places, sizes) where !keep(start..<(start + size)) { return nil }
                hasDots = true
            }
            guard hasDots else { return nil }
            at = page.next
        }
        return known.isEmpty ? nil : result
    }

    /// HEIC, as iPhones make it: a table of contents, and one long stretch that holds the pieces.
    static func heif(_ bytes: [UInt8]) -> [UInt8]? {
        struct Box { let name: String, start: Int, content: Range<Int> }
        func boxes(in range: Range<Int>) -> [Box]? {
            var found: [Box] = [], position = range.lowerBound
            while position < range.upperBound {
                guard position + 8 <= range.upperBound else { return nil }
                var size = bytes.number(position, 4), head = 8
                if size == 0 { size = range.upperBound - position } else if size == 1 {
                    guard position + 16 <= range.upperBound, bytes[position + 8] == 0 else { return nil }
                    (size, head) = (bytes.number(position + 8, 8), 16)
                }
                guard size >= head, size <= range.upperBound - position else { return nil }
                found.append(Box(name: bytes.name(position + 4), start: position, content: (position + head)..<(position + size)))
                position += size
            }
            return found
        }
        var result = bytes
        func empty(_ range: Range<Int>) { result.replaceSubrange(range, with: repeatElement(0, count: range.count)) }
        /// It stays in its place, because others are counted from there, but says that there is nothing in it.
        func strike(_ box: Box) {
            result.replaceSubrange((box.start + 4)..<(box.start + 8), with: Array("free".utf8))
            empty(box.content)
        }

        guard let all = boxes(in: 0..<bytes.count), let meta = all.first(where: { $0.name == "meta" }), meta.content.count > 4,
              let parts = boxes(in: (meta.content.lowerBound + 4)..<meta.content.upperBound),
              let names = parts.first(where: { $0.name == "iinf" })?.content, let places = parts.first(where: { $0.name == "iloc" })?.content,
              // A film has more places for notes than a picture.
              !all.contains(where: { $0.name == "moov" }), all.count(where: { $0.name == "meta" }) == 1
        else { return nil }
        for box in all where !["ftyp", "meta", "mdat"].contains(box.name) { strike(box) }
        for box in parts where !["hdlr", "pitm", "iinf", "iloc", "iref", "iprp", "idat", "grpl", "dinf"].contains(box.name) { strike(box) }

        // What each piece is. A photo's notes are pieces of their own.
        guard names.count > 8 else { return nil }
        let isLong = bytes[names.lowerBound] > 0
        guard let entries = boxes(in: (names.lowerBound + (isLong ? 8 : 6))..<names.upperBound) else { return nil }
        var notes: [Int: String] = [:]
        for entry in entries where entry.name == "infe" {
            let start = entry.content.lowerBound, version = entry.content.isEmpty ? 0 : bytes[start], width = version == 3 ? 4 : 2
            guard version == 2 || version == 3, entry.content.count > 4 + width + 6 else { return nil }
            let kind = bytes.name(start + 4 + width + 2), name = start + 4 + width + 6
            // A piece can have a name.
            guard let end = bytes[name..<entry.content.upperBound].firstIndex(of: 0) else { return nil }
            result.replaceSubrange(name..<end, with: repeatElement(0x2D, count: end - name))
            if ["Exif", "mime", "uri "].contains(kind) { notes[bytes.number(start + 4, width)] = kind }
        }

        // What is said about a picture besides its size and colours.
        for box in parts where box.name == "iprp" {
            guard let inside = boxes(in: box.content) else { return nil }
            for list in inside where list.name == "ipco" {
                guard let facts = boxes(in: list.content) else { return nil }
                for fact in facts where ["udes", "uuid", "crtt", "mdft"].contains(fact.name) { strike(fact) }
            }
        }

        // Where the pieces are.
        guard places.count > 8 else { return nil }
        let version = bytes[places.lowerBound], sizes = bytes.number(places.lowerBound + 4, 2)
        let offsetSize = sizes >> 12, lengthSize = sizes >> 8 & 15, baseSize = sizes >> 4 & 15, indexSize = version == 0 ? 0 : sizes & 15
        guard version <= 2, [offsetSize, lengthSize, baseSize, indexSize].allSatisfy({ [0, 4, 8].contains($0) }), lengthSize > 0 else { return nil }
        var position = places.lowerBound + 6
        func next(_ size: Int) -> Int? {
            guard position + size <= places.upperBound, size < 8 || bytes[position] == 0 else { return nil }
            defer { position += size }
            return size == 0 ? 0 : bytes.number(position, size)
        }
        let idat = parts.first { $0.name == "idat" }?.content
        var kept: [Range<Int>] = [], dropped: [(Range<Int>, String)] = []
        guard let count = next(version == 2 ? 4 : 2) else { return nil }
        for _ in 0..<count {
            guard let id = next(version == 2 ? 4 : 2), let way = version == 0 ? 0 : next(2), next(2) != nil, let base = next(baseSize), let pieces = next(2),
                  way & 15 < 2 else { return nil }
            for _ in 0..<pieces {
                guard next(indexSize) != nil, let offset = next(offsetSize), let length = next(lengthSize) else { return nil }
                let area = way & 15 == 1 ? idat : 0..<bytes.count
                guard let area, length > 0, base + offset + length <= area.count else { return nil }
                let start = area.lowerBound + base + offset
                if let kind = notes[id] { dropped.append((start..<(start + length), kind)) } else { kept.append(start..<(start + length)) }
            }
        }
        // Also what nobody points at.
        for area in all.filter({ $0.name == "mdat" }).map(\.content) + [idat].compactMap(\.self) { empty(area) }
        for range in kept { result.replaceSubrange(range, with: bytes[range]) }
        for (range, kind) in dropped {
            // Still a note, with only what is needed in it. The notes begin behind a number that says how much comes before.
            var new: [UInt8] = []
            if kind == "Exif" {
                let start = range.count > 4 ? range.lowerBound + 4 + bytes.number(range.lowerBound, 4) : range.upperBound
                let old = start < range.upperBound ? Array(bytes[start..<range.upperBound]) : nil
                new = [0, 0, 0, 0] + (PhotoNotes.shown(old, nil) ?? [0x4D, 0x4D, 0, 0x2A, 0, 0, 0, 8, 0, 0, 0, 0, 0, 0])
                if new.count > range.count { new = [] }
            }
            result.replaceSubrange(range, with: new + repeatElement(kind == "Exif" ? 0 : 0x20, count: range.count - new.count))
        }
        return result
    }
}
