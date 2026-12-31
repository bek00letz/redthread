import CoreGraphics
import Foundation
import ImageIO
import ProjectFile
import ProjectModel

/// Reads the bytes of a picture, from wherever the project keeps them. Called away from the main thread.
public typealias PictureReader = @Sendable (AssetName) throws -> Data

/// A picture where it stands on a page.
public struct SetPicture: Hashable, Sendable {
    public var asset: AssetName
    /// What it shows, for whoever can't see it.
    public var words: String
    /// From the left edge of the text, and from the top of the page down to the top of the picture.
    public var x = 0.0, y = 0.0
    public var width: Double, height: Double
    /// How many of the page's lines are read before it.
    public var linesBefore = 0
}

/// How large the pictures of a book are. Only that is kept while pages are laid out, and none of the pictures.
package struct PictureSizes {
    package enum Found {
        case size(CGSize)
        /// Taken out of the project by the author.
        case removed
        case unreadable
    }

    let reader: PictureReader
    private var known: [AssetName: Found] = [:]

    package init(_ reader: @escaping PictureReader) { self.reader = reader }

    package mutating func find(_ name: AssetName) -> Found {
        if let found = known[name] { return found }
        let found = autoreleasepool { read(name) }
        known[name] = found
        return found
    }

    private func read(_ name: AssetName) -> Found {
        do {
            guard let source = CGImageSourceCreateWithData(try reader(name) as CFData, nil),
                  let facts = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any], let size = PictureSize.onPaper(facts),
                  // A damaged file can still say how large it was.
                  Self.small(source) != nil
            else { return .unreadable }
            return .size(size)
        } catch PackageError.pictureWasRemoved {
            return .removed
        } catch {
            return .unreadable
        }
    }

    private static func small(_ source: CGImageSource) -> CGImage? {
        CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: 16,
        ] as CFDictionary)
    }
}

/// Pictures as they go onto paper: as sharp as a printer can show, and no sharper. Where and when a photo was taken stays
/// behind, because only the picture itself is drawn. Belongs to one drawing and one thread.
final class PictureInk {
    /// Dots to an inch. More can't be seen on paper, and makes a PDF many times as large.
    static let sharpest = 360.0
    private struct Key: Hashable { var name: AssetName, edge: Int }
    private let reader: PictureReader
    /// An ornament comes again and again. A photo hardly ever does, and takes a lot of room.
    private var small: [Key: CGImage] = [:]
    private static let smallEdge = 600
    private let dots: Double?

    /// - Parameter dots: to an inch, for a screen. Nil for paper.
    init(_ reader: @escaping PictureReader, dots: Double? = nil) { (self.reader, self.dots) = (reader, dots) }

    func image(_ picture: SetPicture) -> CGImage? {
        let key = Key(name: picture.asset, edge: max(1, Int((max(picture.width, picture.height) / 72 * (dots ?? Self.sharpest)).rounded(.up))))
        if let known = small[key] { return known }
        guard let made = make(key) else { return nil }
        if max(made.width, made.height) <= Self.smallEdge { small[key] = made }
        return made
    }

    private func make(_ key: Key) -> CGImage? {
        guard let data = try? reader(key.name), let drawn = DrawnPicture(data, longest: key.edge) else { return nil }
        // A photo stays packed as one. Every dot of it on its own would make a PDF ten times as large.
        guard dots == nil, drawn.isPhoto, let photo = drawn.photo(quality: 0.9), let provider = CGDataProvider(data: photo as CFData) else { return drawn.image }
        return CGImage(jpegDataProviderSource: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent) ?? drawn.image
    }
}

/// Only what a picture shows, upright. Everything else its file says is left behind.
package struct DrawnPicture {
    package let image: CGImage
    package let isPhoto: Bool

    /// - Parameter longest: the most dots along the longer side.
    package init?(_ data: Data, longest: Int) {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let facts = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = facts[kCGImagePropertyPixelWidth] as? Int, let height = facts[kCGImagePropertyPixelHeight] as? Int,
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                  kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
                  kCGImageSourceThumbnailMaxPixelSize: min(max(width, height), longest), kCGImageSourceShouldCacheImmediately: true,
              ] as CFDictionary)
        else { return nil }
        self.image = image
        isPhoto = ["public.jpeg", "public.heic", "public.heif"].contains(CGImageSourceGetType(source) as String?)
    }

    package func photo(quality: Double) -> Data? { Self.packed(image, "public.jpeg", [kCGImageDestinationLossyCompressionQuality: quality]) }

    package static func packed(_ image: CGImage, _ type: String, _ how: [CFString: Any] = [:]) -> Data? {
        let data = NSMutableData()
        guard let target = CGImageDestinationCreateWithData(data, type as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(target, image, how as CFDictionary)
        return CGImageDestinationFinalize(target) ? data as Data : nil
    }
}
