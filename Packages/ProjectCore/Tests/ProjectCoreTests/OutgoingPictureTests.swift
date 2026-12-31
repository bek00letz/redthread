import CoreGraphics
import Foundation
import ImageIO
import ProjectFile
import Testing

/// A picture that leaves the app shows the same and says nothing about where, when, by whom and with what it was taken.
@Suite struct OutgoingPictureTests {
    /// Every word of it is invented, and so is the place.
    private static var secrets: [CFString: Any] { [
        kCGImagePropertyGPSDictionary: [
            kCGImagePropertyGPSLatitude: 12.5, kCGImagePropertyGPSLatitudeRef: "N", kCGImagePropertyGPSLongitude: 3.25, kCGImagePropertyGPSLongitudeRef: "E",
            kCGImagePropertyGPSAreaInformation: "SECRETAREA",
        ] as [CFString: Any],
        kCGImagePropertyExifDictionary: [
            kCGImagePropertyExifUserComment: "SECRETCOMMENT", kCGImagePropertyExifCameraOwnerName: "SECRETOWNER",
            kCGImagePropertyExifBodySerialNumber: "SECRETSERIAL", kCGImagePropertyExifDateTimeOriginal: "2031:02:03 04:05:06",
        ] as [CFString: Any],
        kCGImagePropertyTIFFDictionary: [
            kCGImagePropertyTIFFArtist: "SECRETARTIST", kCGImagePropertyTIFFCopyright: "SECRETCOPY", kCGImagePropertyTIFFImageDescription: "SECRETWORDS",
            kCGImagePropertyTIFFMake: "SECRETMAKE",
        ] as [CFString: Any],
        kCGImagePropertyIPTCDictionary: [kCGImagePropertyIPTCCity: "SECRETCITY", kCGImagePropertyIPTCByline: ["SECRETBYLINE"]] as [CFString: Any],
        kCGImagePropertyPNGDictionary: [kCGImagePropertyPNGAuthor: "SECRETAUTHOR"] as [CFString: Any],
        kCGImagePropertyOrientation: 6, kCGImagePropertyDPIWidth: 200, kCGImagePropertyDPIHeight: 200,
    ] }

    private static func image(_ width: Int, _ space: CFString, clear: Bool = false) -> CGImage {
        let height = width * 2 / 3, colours = CGColorSpace(name: space)!
        let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: colours,
            bitmapInfo: (clear ? CGImageAlphaInfo.premultipliedLast : .noneSkipLast).rawValue
        )!
        for index in 0..<96 {
            let part = { (step: Int) in CGFloat(index * step % 96) / 96 }
            context.setFillColor(CGColor(colorSpace: colours, components: [part(1), part(7), part(13), clear ? part(5) : 1])!)
            context.fill(CGRect(x: index % 12 * width / 12, y: index / 12 * height / 8, width: width / 12 + 1, height: height / 8 + 1))
        }
        return context.makeImage()!
    }

    private static func file(_ type: String, _ image: CGImage, frames: Int = 1) -> Data {
        let result = NSMutableData(), target = CGImageDestinationCreateWithData(result, type as CFString, frames, nil)!
        for _ in 0..<frames { CGImageDestinationAddImage(target, image, secrets as CFDictionary) }
        precondition(CGImageDestinationFinalize(target))
        return result as Data
    }

    private static func holds(_ word: String, _ data: Data) -> Bool { data.range(of: Data(word.utf8)) != nil }

    /// What shows: every frame with its dots, its colours, how it was held and its size on paper.
    private struct Shown: Equatable {
        var dots: [Data] = [], colours: [Data?] = [], turns: [Int] = [], sizes: [CGSize?] = []

        init(_ data: Data) throws {
            let source = try #require(CGImageSourceCreateWithData(data as CFData, nil))
            for index in 0..<CGImageSourceGetCount(source) {
                let image = try #require(CGImageSourceCreateImageAtIndex(source, index, nil))
                let facts = try #require(CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any])
                dots.append(try #require(image.dataProvider?.data) as Data)
                colours.append(image.colorSpace?.copyICCData() as Data?)
                turns.append(facts[kCGImagePropertyOrientation] as? Int ?? 1)
                sizes.append(PictureSize.onPaper(facts).map { CGSize(width: $0.width.rounded(), height: $0.height.rounded()) })
            }
        }
    }

    private func check(_ original: Data, _ name: Comment, isConverted: Bool = false) throws {
        #expect(Self.holds("SECRET", original), name)
        let sent = try #require(OutgoingPicture(original), name)
        #expect(sent.lostDetails && sent.wasConverted == isConverted, name)
        #expect(!Self.holds("SECRET", sent.data) && !Self.holds("2031:02", sent.data), name)
        let source = try #require(CGImageSourceCreateWithData(sent.data as CFData, nil))
        for index in 0..<CGImageSourceGetCount(source) {
            let facts = try #require(CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any])
            #expect(facts[kCGImagePropertyGPSDictionary] == nil, name)
        }
        if !isConverted { #expect(try Shown(sent.data) == Shown(original), name) }
        // Once clean, it goes through as it is.
        let again = try #require(OutgoingPicture(sent.data), name)
        #expect(again.data == sent.data && !again.lostDetails, name)
    }

    @Test("Nothing but what it shows leaves the app, and that is the same to the last dot", arguments: [
        "public.jpeg", "public.png", "public.tiff", "public.heic", "com.compuserve.gif",
    ])
    func everyKind(_ type: String) throws {
        for space in [CGColorSpace.sRGB, CGColorSpace.displayP3, CGColorSpace.adobeRGB1998] {
            // A large one is in tiles in some kinds of files.
            for width in [96, 1500] { try check(Self.file(type, Self.image(width, space)), "\(type), \(space), \(width)") }
        }
        if type != "public.jpeg" { try check(Self.file(type, Self.image(96, CGColorSpace.sRGB, clear: true)), "\(type), clear") }
        if type != "public.jpeg", type != "public.png" { try check(Self.file(type, Self.image(96, CGColorSpace.sRGB), frames: 3), "\(type), three frames") }
    }

    @Test("What a camera puts behind a JPEG stays behind")
    func behind() throws {
        let one = Self.file("public.jpeg", Self.image(96, CGColorSpace.displayP3))
        try check(one + one, "Two in one")
        #expect(OutgoingPicture(one + one)?.data == OutgoingPicture(one)?.data)
    }

    @Test("A WebP picture leaves its notes behind")
    func webP() throws {
        let plain = Data(base64Encoded: "UklGRhoAAABXRUJQVlA4TA0AAAAvAAAAEAcQERGIiP4HAA==")!
        func piece(_ name: String, _ content: Data) -> Data {
            Data(name.utf8) + withUnsafeBytes(of: UInt32(content.count).littleEndian) { Data($0) } + content + Data(count: content.count % 2)
        }
        let pieces = piece("VP8X", Data([0x0C, 0, 0, 0, 0, 0, 0, 0, 0, 0])) + plain[12...] + piece("EXIF", Data("SECRETPLACE".utf8)) + piece("XMP ", Data("SECRETNAME".utf8))
        let whole = piece("RIFF", Data("WEBP".utf8) + pieces)
        try check(whole, "WebP")
        #expect(OutgoingPicture(plain)?.data == plain)
    }

    @Test("What can't be taken apart is drawn anew, and what nobody can read stays here")
    func others() throws {
        // A kind of file nothing here knows.
        try check(Self.file("com.adobe.photoshop-image", Self.image(96, CGColorSpace.sRGB)), "Photoshop", isConverted: true)
        #expect(OutgoingPicture(Data("SECRETPLACE and not a picture".utf8)) == nil)
        #expect(OutgoingPicture(Data([0xFF, 0xD8, 0xFF, 0xE1]) + Data("SECRETPLACE, and it breaks off".utf8)) == nil)
    }

    @Test("Damaged files never bring it down")
    func damaged() throws {
        var dice = RepeatableGenerator(seed: 41)
        for type in ["public.jpeg", "public.png", "public.tiff", "public.heic", "com.compuserve.gif"] {
            let whole = Self.file(type, Self.image(48, CGColorSpace.sRGB))
            for _ in 0..<150 {
                var data = whole
                for _ in 0..<3 { data[Int.random(in: 0..<min(data.count, 1500), using: &dice)] = .random(in: 0...255, using: &dice) }
                if Bool.random(using: &dice) { data = data.prefix(Int.random(in: 0..<data.count, using: &dice)) }
                if let sent = OutgoingPicture(Data(data)) { #expect(PictureKind.of(sent.data) == sent.type) }
            }
        }
    }
}
