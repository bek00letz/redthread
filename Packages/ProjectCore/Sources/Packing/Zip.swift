import Foundation
import zlib

// Word files and e-books are ZIP archives. macOS has no public way to read one in memory, and shelling out to a tool
// would write untrusted files to disk. This reads parts by name, straight from memory, with fixed limits.
// Unpacking and checksums are done by the zlib that comes with macOS.

/// Why an archive can't be read or made.
public enum ZipError: Error, Hashable, Sendable { case cutOff, damaged, tooLarge, passwordProtected }

public struct ZipReader {
    public struct Entry: Sendable {
        public fileprivate(set) var name: String
        public fileprivate(set) var method: Int
        fileprivate var isEncrypted: Bool
        fileprivate var checksum: UInt32
        fileprivate var packedSize: Int
        fileprivate var size: Int
        /// Where it begins in the file.
        public fileprivate(set) var offset: Int
    }

    private let data: Data
    /// By lower-case name: names inside a Word file ignore case.
    public private(set) var entries: [String: Entry] = [:]

    /// - Parameter parts: the most there may be.
    public init(_ source: Data, parts most: Int) throws {
        data = source.startIndex == 0 ? source : Data(source)
        guard let end = findEnd() else { throw ZipError.cutOff }
        var count = try number(end + 10, 2), size = try number(end + 12, 4), start = try number(end + 16, 4)
        if count == 0xFFFF || size == 0xFFFF_FFFF || start == 0xFFFF_FFFF {
            guard end >= 20, try number(end - 20, 4) == 0x0706_4B50 else { throw ZipError.damaged }
            let wide = try number(end - 12, 8)
            guard try number(wide, 4) == 0x0606_4B50 else { throw ZipError.damaged }
            count = try number(wide + 32, 8)
            size = try number(wide + 40, 8)
            start = try number(wide + 48, 8)
        }
        guard count <= most else { throw ZipError.tooLarge }
        guard start <= data.count, size <= data.count - start else { throw ZipError.cutOff }
        var position = start
        for _ in 0..<count {
            guard try number(position, 4) == 0x0201_4B50 else { throw ZipError.damaged }
            let nameLength = try number(position + 28, 2), extraLength = try number(position + 30, 2)
            let commentLength = try number(position + 32, 2)
            var entry = Entry(
                name: try text(position + 46, nameLength),
                method: try number(position + 10, 2),
                isEncrypted: try number(position + 8, 2) & 1 == 1,
                checksum: UInt32(try number(position + 16, 4)),
                packedSize: try number(position + 20, 4),
                size: try number(position + 24, 4),
                offset: try number(position + 42, 4)
            )
            try widen(&entry, extraAt: position + 46 + nameLength, length: extraLength)
            position += 46 + nameLength + extraLength + commentLength
            if entry.name.hasSuffix("/") { continue }
            let key = ZipReader.key(entry.name)
            // Two parts with one name: which is meant cannot be known, and different programs would differ.
            guard entries.updateValue(entry, forKey: key) == nil else { throw ZipError.damaged }
        }
    }

    public static func key(_ name: String) -> String {
        name.replacingOccurrences(of: "\\", with: "/").lowercased()
    }

    /// The content of a part, or nil if there is none with this name.
    public func read(_ name: String, limit: Int) throws -> Data? {
        guard let entry = entries[ZipReader.key(name)] else { return nil }
        if entry.isEncrypted { throw ZipError.passwordProtected }
        guard entry.size <= limit else { throw ZipError.tooLarge }
        guard try number(entry.offset, 4) == 0x0403_4B50 else { throw ZipError.damaged }
        let start = entry.offset + 30 + (try number(entry.offset + 26, 2)) + (try number(entry.offset + 28, 2))
        guard start <= data.count, entry.packedSize <= data.count - start else { throw ZipError.cutOff }
        let packed = data[start..<(start + entry.packedSize)]
        let content: Data
        switch entry.method {
        case 0: content = Data(packed)
        case 8: content = try Deflate.unpack(packed, size: entry.size)
        default: throw ZipError.damaged
        }
        guard content.count == entry.size, Deflate.checksum(content) == entry.checksum else {
            throw ZipError.damaged
        }
        return content
    }

    /// The end record is within the last 64 KB, behind an optional comment.
    private func findEnd() -> Int? {
        guard data.count >= 22 else { return nil }
        var position = data.count - 22
        let last = max(0, data.count - 22 - 0xFFFF)
        while position >= last {
            if data[position] == 0x50, (try? number(position, 4)) == 0x0605_4B50 { return position }
            position -= 1
        }
        return nil
    }

    /// Large archives keep the real sizes in an extra field.
    private func widen(_ entry: inout Entry, extraAt start: Int, length: Int) throws {
        guard entry.size == 0xFFFF_FFFF || entry.packedSize == 0xFFFF_FFFF || entry.offset == 0xFFFF_FFFF else { return }
        var position = start
        while position + 4 <= start + length {
            let tag = try number(position, 2), size = try number(position + 2, 2)
            if tag == 1 {
                var field = position + 4
                if entry.size == 0xFFFF_FFFF { entry.size = try number(field, 8); field += 8 }
                if entry.packedSize == 0xFFFF_FFFF { entry.packedSize = try number(field, 8); field += 8 }
                if entry.offset == 0xFFFF_FFFF { entry.offset = try number(field, 8) }
                return
            }
            position += 4 + size
        }
        throw ZipError.damaged
    }

    private func number(_ offset: Int, _ bytes: Int) throws -> Int {
        guard offset >= 0, offset <= data.count - bytes else { throw ZipError.cutOff }
        var value: UInt64 = 0
        for index in (0..<bytes).reversed() { value = value << 8 | UInt64(data[offset + index]) }
        // Anything beyond this is nonsense, and would overflow the sums made with it.
        guard value <= 1 << 48 else { throw ZipError.damaged }
        return Int(value)
    }

    private func text(_ offset: Int, _ length: Int) throws -> String {
        guard offset <= data.count - length else { throw ZipError.cutOff }
        return String(decoding: data[offset..<(offset + length)], as: UTF8.self)
    }
}

public struct ZipWriter {
    private var body = Data()
    private var directory = Data()
    private var count = 0

    public init() {}

    /// Every date is the earliest a ZIP can hold: when a file was made is nobody else's business,
    /// and the same project always gives the same bytes.
    public mutating func add(_ name: String, _ content: Data, packed: Bool = true) throws {
        let small = packed ? try Deflate.pack(content) : content
        let isSmaller = packed && small.count < content.count
        let stored = isSmaller ? small : content
        guard body.count + stored.count < 0xFFFF_0000, count < 0xFFFF else { throw ZipError.tooLarge }
        var shared = Data()
        shared.append(20, bytes: 2)
        shared.append(0, bytes: 2)
        shared.append(isSmaller ? 8 : 0, bytes: 2)
        shared.append(0, bytes: 2)
        shared.append(0x0021, bytes: 2)
        shared.append(Int(Deflate.checksum(content)), bytes: 4)
        shared.append(stored.count, bytes: 4)
        shared.append(content.count, bytes: 4)
        shared.append(name.utf8.count, bytes: 2)
        shared.append(0, bytes: 2)

        directory.append(0x0201_4B50, bytes: 4)
        directory.append(20, bytes: 2)
        directory.append(shared)
        directory.append(0, bytes: 2)
        directory.append(0, bytes: 2)
        directory.append(0, bytes: 2)
        directory.append(0, bytes: 4)
        directory.append(body.count, bytes: 4)
        directory.append(Data(name.utf8))

        body.append(0x0403_4B50, bytes: 4)
        body.append(shared)
        body.append(Data(name.utf8))
        body.append(stored)
        count += 1
    }

    public func finished() -> Data {
        var result = body
        result.append(directory)
        result.append(0x0605_4B50, bytes: 4)
        result.append(0, bytes: 4)
        result.append(count, bytes: 2)
        result.append(count, bytes: 2)
        result.append(directory.count, bytes: 4)
        result.append(body.count, bytes: 4)
        result.append(0, bytes: 2)
        return result
    }
}

extension Data {
    fileprivate mutating func append(_ value: Int, bytes: Int) {
        for index in 0..<bytes { append(UInt8(truncatingIfNeeded: value >> (8 * index))) }
    }
}

enum Deflate {
    static func checksum(_ data: Data) -> UInt32 {
        data.withUnsafeBytes { buffer in
            guard let base = buffer.bindMemory(to: UInt8.self).baseAddress else { return 0 }
            return UInt32(truncatingIfNeeded: crc32(0, base, uInt(buffer.count)))
        }
    }

    /// Stops as soon as more comes out than was announced, so a tiny file cannot grow without end.
    static func unpack(_ packed: Data, size: Int) throws -> Data {
        var stream = z_stream()
        guard inflateInit2_(&stream, -MAX_WBITS, ZLIB_VERSION, Int32(MemoryLayout<z_stream>.size)) == Z_OK else {
            throw ZipError.damaged
        }
        defer { inflateEnd(&stream) }
        var output = Data()
        output.reserveCapacity(min(size, 1 << 24))
        var chunk = [UInt8](repeating: 0, count: 1 << 18)
        let room = chunk.count
        try packed.withUnsafeBytes { input in
            stream.next_in = UnsafeMutablePointer(mutating: input.bindMemory(to: UInt8.self).baseAddress)
            stream.avail_in = uInt(input.count)
            while true {
                let (status, written) = chunk.withUnsafeMutableBufferPointer { buffer in
                    stream.next_out = buffer.baseAddress
                    stream.avail_out = uInt(room)
                    let status = inflate(&stream, Z_NO_FLUSH)
                    return (status, room - Int(stream.avail_out))
                }
                output.append(contentsOf: chunk[0..<written])
                guard output.count <= size else { throw ZipError.damaged }
                if status == Z_STREAM_END { return }
                guard status == Z_OK, written > 0 else { throw ZipError.damaged }
            }
        }
        return output
    }

    static func pack(_ content: Data) throws -> Data {
        var stream = z_stream()
        guard deflateInit2_(
            &stream, Z_DEFAULT_COMPRESSION, Z_DEFLATED, -MAX_WBITS, 8, Z_DEFAULT_STRATEGY,
            ZLIB_VERSION, Int32(MemoryLayout<z_stream>.size)
        ) == Z_OK else { throw ZipError.tooLarge }
        defer { deflateEnd(&stream) }
        guard content.count < 0xFFFF_0000 else { throw ZipError.tooLarge }
        let bound = Int(deflateBound(&stream, uLong(content.count)))
        var output = Data(count: bound)
        let status = output.withUnsafeMutableBytes { target in
            content.withUnsafeBytes { source in
                stream.next_in = UnsafeMutablePointer(mutating: source.bindMemory(to: UInt8.self).baseAddress)
                stream.avail_in = uInt(source.count)
                stream.next_out = target.bindMemory(to: UInt8.self).baseAddress
                stream.avail_out = uInt(bound)
                return deflate(&stream, Z_FINISH)
            }
        }
        guard status == Z_STREAM_END else { throw ZipError.tooLarge }
        output.removeLast(bound - Int(stream.total_out))
        return output
    }
}
