import CoreGraphics
import Foundation
import ImageIO
import ProjectFile
import ProjectModel
import UniformTypeIdentifiers

/// Pictures as Word files hold them, and what comes from there.
enum PictureFile {
    /// What the project calls a picture. Nil if it is none.
    static func name(of data: Data) -> AssetName? { PictureKind.of(data).flatMap { AssetName(data: data, fileExtension: $0) } }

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

    /// A picture ready to go into a Word file: a type Word can show, and without hidden details. One that this Mac can't read
    /// may still be one Word can, so it goes along if it is certain what is in it.
    static func prepared(_ original: Data) -> Prepared? {
        guard PictureKind.of(original) != nil, let clean = OutgoingPicture(original) else { return nil }
        let source = CGImageSourceCreateWithData(original as CFData, nil).flatMap { CGImageSourceGetCount($0) > 0 ? $0 : nil }
        let facts = source.flatMap { CGImageSourceCopyPropertiesAtIndex($0, 0, nil) as? [CFString: Any] } ?? [:]
        var result = Prepared(
            data: clean.data, type: clean.type, size: PictureSize.onPaper(facts) ?? CGSize(width: 216, height: 216),
            wasConverted: clean.wasConverted, lostDetails: clean.lostDetails
        )
        if shownByWord[clean.type] == nil {
            guard let png = source.flatMap(asPNG).flatMap(OutgoingPicture.init) else { return nil }
            (result.data, result.type, result.wasConverted) = (png.data, png.type, true)
        }
        return result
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
