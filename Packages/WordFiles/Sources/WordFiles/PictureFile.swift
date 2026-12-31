import CoreGraphics
import Foundation
import ImageIO
import ProjectFile
import ProjectModel
import UniformTypeIdentifiers

/// What a picture file is, judged by its content. Names lie.
enum PictureFile {
    static func kind(of data: Data) -> String? {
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

    /// What the project calls a picture. Nil if it is none.
    static func name(of data: Data) -> AssetName? { kind(of: data).flatMap { AssetName(data: data, fileExtension: $0) } }

    /// Types every version of Word can show, with the names Word files use for them.
    static let shownByWord: [String: String] = [
        "png": "image/png", "jpg": "image/jpeg", "gif": "image/gif", "tiff": "image/tiff", "bmp": "image/bmp",
    ]

    struct Prepared {
        var data: Data
        var type: String
        /// Size on the page in points, as the picture itself states it.
        var size: CGSize
        var wasConverted = false
        var lostDetails = false
    }

    /// A picture ready to go into a Word file: a type Word can show, and without hidden details.
    static func prepared(_ original: Data) -> Prepared? {
        guard let type = kind(of: original) else { return nil }
        guard let source = CGImageSourceCreateWithData(original as CFData, nil), CGImageSourceGetCount(source) > 0 else {
            // Passed on as it is. A picture this Mac cannot read may still be one Word can.
            return shownByWord[type] == nil ? nil : Prepared(data: original, type: type, size: CGSize(width: 216, height: 216))
        }
        let facts = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] ?? [:]
        var result = Prepared(data: original, type: type, size: size(facts))
        if shownByWord[type] == nil || (type == "tiff" && holdsDetails(facts)) {
            guard let png = asPNG(source) else { return nil }
            result.data = png
            result.type = "png"
            result.wasConverted = true
        } else if type == "jpg", let clean = PictureDetails.removed(fromJPEG: original) {
            result.data = clean
            result.lostDetails = true
        } else if type == "png", let clean = PictureDetails.removed(fromPNG: original) {
            result.data = clean
            result.lostDetails = true
        }
        return result
    }

    private static func size(_ facts: [CFString: Any]) -> CGSize {
        var width = facts[kCGImagePropertyPixelWidth] as? Double ?? 0
        var height = facts[kCGImagePropertyPixelHeight] as? Double ?? 0
        guard width > 0, height > 0 else { return CGSize(width: 216, height: 216) }
        // Values from 5 on mean the camera was held upright.
        if (facts[kCGImagePropertyOrientation] as? Int ?? 1) >= 5 { swap(&width, &height) }
        let stated = facts[kCGImagePropertyDPIWidth] as? Double ?? 0
        let density = (36...2400).contains(stated) ? stated : 144
        return CGSize(width: width * 72 / density, height: height * 72 / density)
    }

    private static func holdsDetails(_ facts: [CFString: Any]) -> Bool {
        facts[kCGImagePropertyGPSDictionary] != nil || facts[kCGImagePropertyExifDictionary] != nil
            || facts[kCGImagePropertyIPTCDictionary] != nil
    }

    /// The same picture in a type that takes less room. Nil if this Mac can't read it.
    static func smaller(_ data: Data) -> Data? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let facts = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              // A larger one would lose some of its detail on the way.
              max(facts[kCGImagePropertyPixelWidth] as? Int ?? .max, facts[kCGImagePropertyPixelHeight] as? Int ?? .max) <= largest
        else { return nil }
        return asPNG(source)
    }

    private static let largest = 6000

    private static func asPNG(_ source: CGImageSource) -> Data? {
        // Drawn upright, because the new file says nothing about how it was held.
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: largest,
        ]
        let output = NSMutableData()
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary),
              let target = CGImageDestinationCreateWithData(output, UTType.png.identifier as CFString, 1, nil)
        else { return nil }
        CGImageDestinationAddImage(target, image, nil)
        return CGImageDestinationFinalize(target) ? output as Data : nil
    }
}

/// Photos carry where and when they were taken, and with what. That is taken out without touching the picture
/// itself: only the pieces of the file that hold such details are left behind.
enum PictureDetails {
    /// Nil when there was nothing to remove.
    static func removed(fromJPEG data: Data) -> Data? {
        let bytes = [UInt8](data)
        var result: [UInt8] = [0xFF, 0xD8]
        var position = 2
        var found = false
        while position + 4 <= bytes.count, bytes[position] == 0xFF {
            let marker = bytes[position + 1]
            // From here on it is the picture itself.
            if marker == 0xDA || marker == 0xD9 { break }
            if marker == 0xFF { position += 1; continue }
            let length = Int(bytes[position + 2]) << 8 | Int(bytes[position + 3])
            let end = position + 2 + length
            guard length >= 2, end <= bytes.count else { return nil }
            // 1 holds camera details and place, 13 holds captions and names, FE holds comments.
            if marker == 0xE1 || marker == 0xED || marker == 0xFE {
                found = true
                if marker == 0xE1, let turn = orientation(bytes[(position + 4)..<end]), turn != 1 {
                    result += onlyOrientation(turn)
                }
            } else {
                result += bytes[position..<end]
            }
            position = end
        }
        guard found else { return nil }
        result += bytes[position...]
        // Nothing but the orientation was in there, as after an earlier export.
        return result == bytes ? nil : Data(result)
    }

    static func removed(fromPNG data: Data) -> Data? {
        let bytes = [UInt8](data)
        guard bytes.count > 8 else { return nil }
        var result = Array(bytes[0..<8])
        var position = 8
        var found = false
        while position + 12 <= bytes.count {
            let length = bytes[position..<(position + 4)].reduce(0) { $0 << 8 | Int($1) }
            let end = position + 12 + length
            guard end <= bytes.count else { return nil }
            let kind = String(decoding: bytes[(position + 4)..<(position + 8)], as: UTF8.self)
            if ["eXIf", "tEXt", "zTXt", "iTXt", "tIME"].contains(kind) { found = true } else { result += bytes[position..<end] }
            position = end
        }
        return found ? Data(result) : nil
    }

    /// Reads the one detail that matters for showing a photo: how the camera was held.
    private static func orientation(_ segment: ArraySlice<UInt8>) -> UInt8? {
        let bytes = Array(segment)
        guard bytes.count >= 14, bytes.starts(with: Array("Exif".utf8) + [0, 0]) else { return nil }
        let tiff = Array(bytes[6...])
        let isLittle = tiff[0] == 0x49
        func number(_ offset: Int, _ count: Int) -> Int? {
            guard offset >= 0, offset + count <= tiff.count else { return nil }
            let part = tiff[offset..<(offset + count)]
            return (isLittle ? Array(part.reversed()) : Array(part)).reduce(0) { $0 << 8 | Int($1) }
        }
        guard let start = number(4, 4), let count = number(start, 2) else { return nil }
        for index in 0..<min(count, 200) {
            let entry = start + 2 + index * 12
            if number(entry, 2) == 0x0112, let value = number(entry + 8, 2), (1...8).contains(value) { return UInt8(value) }
        }
        return nil
    }

    private static func onlyOrientation(_ value: UInt8) -> [UInt8] {
        var segment: [UInt8] = [0xFF, 0xE1, 0x00, 0x22]
        segment += Array("Exif".utf8)
        segment += [0, 0, 0x4D, 0x4D, 0x00, 0x2A, 0, 0, 0, 8, 0, 1, 0x01, 0x12, 0, 3, 0, 0, 0, 1, 0, value, 0, 0, 0, 0, 0, 0]
        return segment
    }
}
