import CoreGraphics
import Foundation
import ImageIO

/// A picture on its way out of the app: into a Word file, to another app, to whoever it is shared with. It shows the same
/// and says nothing else: not where it was taken, when, by whom or with what. In the book the file stays as it was added.
///
/// Every way out goes through here, or draws the picture anew, as paper, PDF and e-books do.
///
/// The dots are never packed again. Only the pieces that are needed to show a picture are taken over, by a list of those, so
/// that whatever a camera or an app comes to write one day stays behind as well. A file nobody here can take apart is drawn
/// anew, without loss.
public struct OutgoingPicture: Sendable {
    public let data: Data
    /// What its name ends in.
    public let type: String
    /// Something was left behind.
    public let lostDetails: Bool
    /// It is of another type now, because it had to be drawn anew.
    public let wasConverted: Bool

    /// Nil for what neither can be taken apart nor read by this Mac. Then nobody knows what is in it, and it stays here.
    public init?(_ original: Data) {
        let bytes = [UInt8](original), seen = Seen(original), kind = PictureKind.of(original)
        if let kind, let shown = Self.shown(bytes, kind, seen?.turn), seen.map({ $0 == Seen(Data(shown)) }) ?? true {
            (data, type, lostDetails, wasConverted) = (Data(shown), kind, shown != bytes, false)
        } else if let drawn = Self.drawn(original) {
            (data, type, lostDetails, wasConverted) = (drawn, "png", true, kind != "png")
        } else { return nil }
    }

    /// Only what is needed to show it. Nil if the file isn't built as it should be.
    private static func shown(_ bytes: [UInt8], _ kind: String, _ turn: UInt16?) -> [UInt8]? {
        switch kind {
        case "jpg": jpeg(bytes, turn)
        case "png": png(bytes, turn)
        case "gif": gif(bytes)
        case "webp": webP(bytes, turn)
        case "tiff": tiff(bytes)
        case "heic": heif(bytes)
        // It has no place for anything else.
        case "bmp": bytes
        default: nil
        }
    }

    /// What this Mac sees of it. That may not change. A size on paper that is stated in an odd place may get lost, which is
    /// better than packing a photo anew.
    private struct Seen: Equatable {
        let width: Int, height: Int, turn: UInt16?, colours: String?

        init?(_ data: Data) {
            guard let source = CGImageSourceCreateWithData(data as CFData, nil), CGImageSourceGetCount(source) > 0,
                  let facts = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
                  let width = facts[kCGImagePropertyPixelWidth] as? Int, let height = facts[kCGImagePropertyPixelHeight] as? Int else { return nil }
            (self.width, self.height) = (width, height)
            turn = (facts[kCGImagePropertyOrientation] as? Int).flatMap { (2...8).contains($0) ? UInt16($0) : nil }
            colours = facts[kCGImagePropertyProfileName] as? String
        }
    }

    private static func drawn(_ data: Data) -> Data? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let facts = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = facts[kCGImagePropertyPixelWidth] as? Int, let height = facts[kCGImagePropertyPixelHeight] as? Int,
              // Upright, because the new file says nothing about how it was held.
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                  kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
                  kCGImageSourceThumbnailMaxPixelSize: max(width, height),
              ] as CFDictionary)
        else { return nil }
        let result = NSMutableData()
        guard let target = CGImageDestinationCreateWithData(result, "public.png" as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(target, image, nil)
        guard CGImageDestinationFinalize(target) else { return nil }
        // What ImageIO adds by itself.
        return png([UInt8](result as Data), nil).map { Data($0) }
    }

    // MARK: JPEG

    private static func jpeg(_ bytes: [UInt8], _ turn: UInt16?) -> [UInt8]? {
        guard bytes.starts(with: [0xFF, 0xD8]) else { return nil }
        var head: [UInt8] = [0xFF, 0xD8], rest: [UInt8] = [], notes: [UInt8]?, position = 2, hasPicture = false
        rest.reserveCapacity(bytes.count)
        while position + 2 <= bytes.count {
            guard bytes[position] == 0xFF else { return nil }
            let marker = bytes[position + 1]
            if marker == 0xFF { position += 1; continue }
            // The end. Some cameras put more pictures behind it, with notes of their own.
            if marker == 0xD9 {
                rest += [0xFF, 0xD9]
                break
            }
            guard position + 4 <= bytes.count else { return nil }
            var end = position + 2 + (Int(bytes[position + 2]) << 8 | Int(bytes[position + 3]))
            guard end >= position + 4, end <= bytes.count else { return nil }
            let content = bytes[(position + 4)..<end]
            func begins(_ name: String) -> Bool { content.starts(with: Array(name.utf8) + [0]) }
            switch marker {
            case 0xC0...0xCF, 0xDB...0xDF: rest += bytes[position..<end]
            case 0xDA:
                // The dots themselves, up to the next marker.
                hasPicture = true
                while end + 1 < bytes.count, bytes[end] != 0xFF || bytes[end + 1] == 0 || (0xD0...0xD7).contains(bytes[end + 1]) || bytes[end + 1] == 0xFF { end += 1 }
                if end + 1 >= bytes.count { end = bytes.count }
                rest += bytes[position..<end]
            case 0xE0 where begins("JFIF") && head.count == 2: head += bytes[position..<end]
            case 0xE1 where notes == nil && begins("Exif"): notes = Array(content.dropFirst(6))
            // The colours it is in.
            case 0xE2 where begins("ICC_PROFILE"): rest += bytes[position..<end]
            case 0xEE where content.starts(with: Array("Adobe".utf8)): rest += bytes[position..<end]
            default: break
            }
            position = end
        }
        guard hasPicture else { return nil }
        if let kept = PhotoNotes.shown(notes, turn) {
            let length = kept.count + 8
            head += [0xFF, 0xE1, UInt8(length >> 8), UInt8(length & 0xFF)] + Array("Exif".utf8) + [0, 0] + kept
        }
        return head + rest
    }

    // MARK: PNG

    private static let ofPNG: Set<String> = [
        "IHDR", "PLTE", "IDAT", "IEND", "tRNS", "gAMA", "cHRM", "sRGB", "iCCP", "cICP", "mDCV", "mDCv", "cLLI", "cLLi", "sBIT", "bKGD", "pHYs", "hIST", "sPLT",
        "acTL", "fcTL", "fdAT",
    ]

    private static func png(_ bytes: [UInt8], _ turn: UInt16?) -> [UInt8]? {
        var result = Array(bytes.prefix(8)), notes: [UInt8]?, position = 8, picture: Int?
        while position + 12 <= bytes.count {
            let length = bytes.number(position, 4), end = position + 12 + length
            guard end <= bytes.count else { return nil }
            let name = bytes.name(position + 4)
            if name == "IDAT", picture == nil { picture = result.count }
            if ofPNG.contains(name) { result += bytes[position..<end] } else if name == "eXIf" { notes = Array(bytes[(position + 8)..<(end - 4)]) }
            position = end
            if name == "IEND" { break }
        }
        guard let picture else { return nil }
        // Its size on paper has a piece of its own.
        if let kept = PhotoNotes.shown(notes, turn, onlyTurn: true) {
            let piece = Array("eXIf".utf8) + kept
            result.insert(contentsOf: UInt32(kept.count).bytes + piece + crc(piece).bytes, at: picture)
        }
        return result
    }

    private static func crc(_ bytes: [UInt8]) -> UInt32 {
        ~bytes.reduce(UInt32.max) { sum, byte in (0..<8).reduce(sum ^ UInt32(byte)) { sum, _ in sum & 1 == 1 ? sum >> 1 ^ 0xEDB8_8320 : sum >> 1 } }
    }

    // MARK: GIF

    private static func gif(_ bytes: [UInt8]) -> [UInt8]? {
        guard bytes.count > 13 else { return nil }
        func table(_ flags: UInt8) -> Int { flags & 0x80 == 0 ? 0 : 3 << (Int(flags & 7) + 1) }
        /// Behind the blocks that begin here.
        func behind(_ start: Int) -> Int? {
            var position = start
            while position < bytes.count {
                if bytes[position] == 0 { return position + 1 }
                position += Int(bytes[position]) + 1
            }
            return nil
        }
        var position = 13 + table(bytes[10])
        guard position < bytes.count else { return nil }
        var result = Array(bytes[..<position])
        while position < bytes.count {
            switch bytes[position] {
            case 0x3B: return result + [0x3B]
            case 0x2C:
                guard position + 10 < bytes.count, let end = behind(position + 11 + table(bytes[position + 9])) else { return nil }
                result += bytes[position..<end]
                position = end
            case 0x21:
                guard position + 2 < bytes.count, let end = behind(position + 2) else { return nil }
                let isKept = switch bytes[position + 1] {
                case 0x01, 0xF9: true
                // How often it plays, and its colours.
                case 0xFF: ["NETSCAPE2.0", "ANIMEXTS1.0", "ICCRGBG1012"].contains(String(decoding: bytes[(position + 3)..<min(position + 14, end)], as: UTF8.self))
                default: false
                }
                if isKept { result += bytes[position..<end] }
                position = end
            default: return nil
            }
        }
        return nil
    }

    // MARK: WebP

    private static func webP(_ bytes: [UInt8], _ turn: UInt16?) -> [UInt8]? {
        var result = Array(bytes.prefix(12)), notes: [UInt8]?, position = 12, flags: Int?
        while position + 8 <= bytes.count {
            let name = bytes.name(position), length = bytes.number(position + 4, 4, isLittle: true), end = position + 8 + length
            guard end <= bytes.count else { return nil }
            if ["VP8 ", "VP8L", "VP8X", "ALPH", "ANIM", "ANMF", "ICCP"].contains(name) {
                if name == "VP8X" { flags = result.count + 8 }
                result += bytes[position..<end] + (length % 2 == 1 ? [0] : [])
            } else if name == "EXIF" {
                notes = Array(bytes[(position + 8)..<end])
                if notes?.starts(with: Array("Exif".utf8)) == true { notes?.removeFirst(6) }
            }
            position = end + length % 2
        }
        guard result.count > 12 else { return nil }
        if let flags {
            guard flags < result.count else { return nil }
            result[flags] &= ~0x0C
            if let kept = PhotoNotes.shown(notes, turn) {
                result[flags] |= 0x08
                result += Array("EXIF".utf8) + UInt32(kept.count).bytes.reversed() + kept + (kept.count % 2 == 1 ? [0] : [])
            }
        }
        result.replaceSubrange(4..<8, with: UInt32(result.count - 8).bytes.reversed())
        return result
    }
}

/// What a picture file is, judged by its content. Names lie.
public enum PictureKind {
    /// What the name of such a file ends in, or nil if it is no picture.
    public static func of(_ data: Data) -> String? {
        let start = [UInt8](data.prefix(16))
        guard start.count == 16 else { return nil }
        if start.starts(with: [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]) { return "png" }
        if start.starts(with: [0xFF, 0xD8, 0xFF]) { return "jpg" }
        if start.starts(with: Array("GIF8".utf8)) { return "gif" }
        if start.starts(with: [0x49, 0x49, 0x2A, 0x00]) || start.starts(with: [0x4D, 0x4D, 0x00, 0x2A]) { return "tiff" }
        if start.starts(with: Array("RIFF".utf8)), Array(start[8..<12]) == Array("WEBP".utf8) { return "webp" }
        if start.starts(with: Array("BM".utf8)) { return "bmp" }
        if Array(start[4..<8]) == Array("ftyp".utf8) {
            let brand = String(decoding: start[8..<12], as: UTF8.self)
            return ["heic", "heix", "mif1", "msf1", "hevc"].contains(brand) ? "heic" : nil
        }
        return nil
    }
}

extension [UInt8] {
    /// Whoever calls has made sure that it is there.
    func number(_ position: Int, _ count: Int, isLittle: Bool = false) -> Int {
        let part = self[position..<(position + count)]
        return isLittle ? part.reversed().reduce(0) { $0 << 8 | Int($1) } : part.reduce(0) { $0 << 8 | Int($1) }
    }
    func name(_ position: Int) -> String { String(decoding: self[position..<(position + 4)], as: UTF8.self) }
}

extension FixedWidthInteger {
    /// The highest first.
    var bytes: [UInt8] { withUnsafeBytes(of: bigEndian) { Array($0) } }
}
