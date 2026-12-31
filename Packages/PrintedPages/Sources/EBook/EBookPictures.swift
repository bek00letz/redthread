import CoreGraphics
import Foundation
import ImageIO
import PrintedPages
import ProjectModel

/// The pictures of an e-book. Each is drawn anew, so where and when a photo was taken stays behind, and so does the name
/// of the screen it was made on.
struct EBookPictures {
    struct Made { var path: String, type: String, data: Data }

    /// More dots than any reader shows.
    private static let longest = 2400
    private let reader: PictureReader
    private var sizes: PictureSizes
    private var paths: [AssetName: String] = [:]
    private var new: [Made] = []
    private(set) var areDescribed = true

    init(_ reader: @escaping PictureReader) { (self.reader, sizes) = (reader, PictureSizes(reader)) }

    mutating func find(_ name: AssetName) -> PictureSizes.Found { sizes.find(name) }

    /// Where the picture is in the e-book, seen from a page.
    mutating func place(_ picture: Picture) throws -> String {
        if picture.alternativeText.string.allSatisfy(\.isWhitespace) { areDescribed = false }
        if let known = paths[picture.asset] { return "../\(known)" }
        let made = try autoreleasepool { try make(picture.asset, number: paths.count + 1) }
        paths[picture.asset] = made.path
        new.append(made)
        return "../\(made.path)"
    }

    /// Those that came with the last page.
    mutating func takeNew() -> [Made] {
        defer { new = [] }
        return new
    }

    private func make(_ name: AssetName, number: Int) throws -> Made {
        // It was there when its size was asked for. Nobody should find out later that it is missing.
        guard let drawn = DrawnPicture(try reader(name), longest: Self.longest), let image = Self.onPaper(drawn.image) else { throw CocoaError(.fileReadCorruptFile) }
        let data = drawn.isPhoto ? DrawnPicture.packed(image, "public.jpeg", [kCGImageDestinationLossyCompressionQuality: 0.85]) : DrawnPicture.packed(image, "public.png")
        guard let data else { throw CocoaError(.fileWriteUnknown) }
        return Made(path: "pictures/\(number).\(drawn.isPhoto ? "jpg" : "png")", type: drawn.isPhoto ? "image/jpeg" : "image/png", data: data)
    }

    /// On white, as in a printed book: black ink on nothing can't be seen on a dark page. And in the colours every reader knows.
    private static func onPaper(_ image: CGImage) -> CGImage? {
        guard let colours = CGColorSpace(name: CGColorSpace.sRGB), let context = CGContext(
            data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: 0, space: colours,
            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        ) else { return nil }
        let all = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        context.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1))
        context.fill(all)
        context.draw(image, in: all)
        return context.makeImage()
    }
}
