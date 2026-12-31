import AppKit
@testable import EBook
import ImageIO
import Packing
import ProjectFile
import ProjectModel
import Testing
import WordFiles
@testable import PagePrinting
@testable import PinboardPage
@testable import PrintedPages
@testable import ProjectEditor

/// One rule: a picture that leaves the app says nothing about where it was taken or whose camera it was. A new way out
/// belongs into `waysOut`.
@Suite("Every way out") @MainActor
struct WaysOutTests {
    /// Photos that say where they were taken. The place and the names are invented.
    private static func photo(_ type: String, by artist: String = "SECRETARTIST") -> Data {
        let context = CGContext(
            data: nil, width: 120, height: 80, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.displayP3)!,
            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        )!
        context.setFillColor(CGColor(red: 0.8, green: 0.4, blue: 0.2, alpha: 1))
        context.fill(CGRect(x: 10, y: 10, width: 60, height: 40))
        let details: [CFString: Any] = [
            kCGImagePropertyGPSDictionary: [
                kCGImagePropertyGPSLatitude: 12.5, kCGImagePropertyGPSLatitudeRef: "N", kCGImagePropertyGPSLongitude: 3.25, kCGImagePropertyGPSLongitudeRef: "E",
            ] as [CFString: Any],
            kCGImagePropertyExifDictionary: [kCGImagePropertyExifCameraOwnerName: "SECRETOWNER", kCGImagePropertyExifUserComment: "SECRETPLACE"] as [CFString: Any],
            kCGImagePropertyTIFFDictionary: [kCGImagePropertyTIFFArtist: artist] as [CFString: Any],
            kCGImagePropertyIPTCDictionary: [kCGImagePropertyIPTCCity: "SECRETCITY"] as [CFString: Any],
            kCGImagePropertyOrientation: 6,
        ]
        let result = NSMutableData(), target = CGImageDestinationCreateWithData(result, type as CFString, 1, nil)!
        CGImageDestinationAddImage(target, context.makeImage()!, details as CFDictionary)
        precondition(CGImageDestinationFinalize(target))
        return result as Data
    }

    private static func facts(_ data: Data) -> [CFString: Any]? {
        CGImageSourceCreateWithData(data as CFData, nil).flatMap { CGImageSourceCopyPropertiesAtIndex($0, 0, nil) as? [CFString: Any] }
    }

    private static func tells(_ data: Data) -> Bool {
        data.range(of: Data("SECRET".utf8)) != nil || facts(data)?[kCGImagePropertyGPSDictionary] != nil
    }

    let table: Table, photos: [AssetName: Data], section: SectionID

    init() throws {
        table = try Table()
        let photos = Dictionary(uniqueKeysWithValues: ["public.jpeg": "jpg", "public.png": "png", "public.tiff": "tiff", "public.heic": "heic", "com.compuserve.gif": "gif"].map { type, ending in
            let data = Self.photo(type)
            return (AssetName(data: data, fileExtension: ending)!, data)
        })
        self.photos = photos
        let section = table.session.project.outline.all[0]
        self.section = section
        // In the text, in a footnote, and on the pinboard.
        try table.session.change("Pictures", bringing: photos) { project, ids in
            for (index, name) in photos.keys.enumerated() {
                let picture = Inline.picture(Picture(id: ids.make(), asset: name))
                let note = Inline.footnote(Footnote(id: ids.make(), content: [TextBlock(header: BlockHeader(id: ids.make()), inlines: [picture])]))
                let new = Inline.picture(Picture(id: ids.make(), asset: name))
                try project.paste(Fragment(lines: [.init(inlines: [new, note])]), replacing: 0..<0, in: section, ids: &ids)
                project.addPin(.picture(name), at: PinPlace(x: Double(index) * 200, y: 0), ids: &ids)
            }
            return nil
        }
    }

    private func original(_ name: AssetName) throws -> Data { try table.session.packageOfPictures.picture(name) }

    private func everything(on board: NSPasteboard) -> [Data] {
        (board.pasteboardItems ?? []).flatMap { item in item.types.compactMap { item.data(forType: $0) } }
    }

    private final class Found {
        var data: [Data]
        init(_ data: Data) { self.data = [data] }
    }

    /// The pictures in a file made for others, and the whole of it.
    private func pieces(of file: Data) throws -> [Data] {
        if let pdf = CGDataProvider(data: file as CFData).flatMap(CGPDFDocument.init) {
            let found = Found(file)
            for page in 1...pdf.numberOfPages {
                var resources: CGPDFDictionaryRef?, objects: CGPDFDictionaryRef?
                guard let page = pdf.page(at: page)?.dictionary, CGPDFDictionaryGetDictionary(page, "Resources", &resources), let resources,
                      CGPDFDictionaryGetDictionary(resources, "XObject", &objects), let objects else { continue }
                CGPDFDictionaryApplyBlock(objects, { _, object, info in
                    var stream: CGPDFStreamRef?, format = CGPDFDataFormat.raw
                    if CGPDFObjectGetValue(object, .stream, &stream), let stream, let data = CGPDFStreamCopyData(stream, &format) {
                        Unmanaged<Found>.fromOpaque(info!).takeUnretainedValue().data.append(data as Data)
                    }
                    return true
                }, Unmanaged.passUnretained(found).toOpaque())
            }
            return found.data
        }
        let zip = try ZipReader(file, parts: 1000)
        return try zip.entries.values.map { try zip.read($0.name, limit: 50_000_000) ?? Data() }
    }

    /// Everything that gets out, by the way it goes.
    private func waysOut() async throws -> [(way: String, data: [Data])] {
        let session = table.session, project = session.project, pictures = photos
        var ways: [(way: String, data: [Data])] = []

        // Copying, cutting and dragging words with pictures all write this.
        let clipboard = Clipboard(type: "test.fragment"), words = try project.copy(0..<(project.sections[section]!.length - 1), in: section)
        #expect(words.assets.isSuperset(of: photos.keys))
        let board = table.clipboard { board in
            for type in clipboard.written { #expect(clipboard.write(words, of: project.id, as: type, to: board, pictures: original)) }
        }
        ways.append(("The page, copied or dragged", everything(on: board)))

        let pins = table.clipboard { board in board.writeObjects(table.pins.compactMap { table.desk.reader.item($0.shows) { try? original($0) } }) }
        #expect(pins.pasteboardItems?.count == photos.count)
        ways.append(("The pinboard, copied", everything(on: pins)))
        ways.append(("The pinboard, large, from where it can be shared", try photos.map { try #require(LargePicture.shared($1, $0)).data }))

        ways.append(("Word", try pieces(of: WordExport.make(from: project, picture: original).data)))
        let reader: PictureReader = { name in
            guard let data = pictures[name] else { throw CocoaError(.fileNoSuchFile) }
            return data
        }
        ways.append(("EPUB", try pieces(of: EBook(project, pictures: reader).data)))
        let folder = FileManager.default.temporaryDirectory.appending(path: "WaysOut-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let pdf = folder.appending(path: "Book.pdf"), paper = folder.appending(path: "Paper.pdf")
        try await PageMaker.shared.write(try await PageMaker.shared.pages(of: project, design: PageChoice(.book, .a5).design, pictures: reader), to: pdf)
        ways.append(("PDF", try pieces(of: Data(contentsOf: pdf))))
        let info = NSPrintInfo(dictionary: [.jobDisposition: NSPrintInfo.JobDisposition.save, .jobSavingURL: paper])
        let operation = try await BookPrinting(project, pictures: reader, settings: info).operation()
        (operation.showsPrintPanel, operation.showsProgressPanel, operation.canSpawnSeparateThread) = (false, false, false)
        #expect(operation.run())
        ways.append(("Print", try pieces(of: Data(contentsOf: paper))))
        return ways
    }

    @Test("No picture says where it was taken or whose it is, whichever way it leaves, and the book keeps it as it was")
    func nothingIsTold() async throws {
        #expect(photos.values.allSatisfy(Self.tells))
        for (way, data) in try await waysOut() {
            #expect(data.count >= 2, "\(way) has no pictures")
            #expect(!data.contains(where: Self.tells), "\(way)")
        }
        // Also inside our own type, where each picture is a file in a list.
        let words = try table.session.project.copy(0..<(table.session.project.sections[section]!.length - 1), in: section), clipboard = Clipboard(type: "test.fragment")
        let board = table.clipboard { #expect(clipboard.write(words, of: table.session.project.id, as: clipboard.type, to: $0, pictures: original)) }
        CopiedPictures.shared.forget()
        let files = try #require(clipboard.read(from: board)?.arriving { _ in false }.pictures)
        #expect(files.count == photos.count && !files.values.contains(where: Self.tells))
        #expect(files.values.allSatisfy { Self.facts($0)?[kCGImagePropertyOrientation] as? Int == 6 || PictureKind.of($0) == "gif" })
        for (name, data) in photos { #expect(try original(name) == data) }
    }

    @Test("Inside the app a picture stays as it was added, from book to book too")
    func inside() throws {
        let project = table.session.project, clipboard = Clipboard(type: "test.fragment")
        let words = try project.copy(0..<(project.sections[section]!.length - 1), in: section)
        let board = table.clipboard { #expect(clipboard.write(words, of: project.id, as: clipboard.type, to: $0, pictures: original)) }
        // Another book gets the files as they were.
        let there = try #require(clipboard.read(from: board)).arriving { _ in false }
        #expect(there.fragment == words && photos.allSatisfy { there.pictures[$0] == $1 })

        // The app was opened again since: a picture arrives without its details, in every place that shows it.
        CopiedPictures.shared.forget()
        let later = try #require(clipboard.read(from: board)).arriving { _ in false }
        #expect(later.fragment.assets.isSubset(of: later.pictures.keys) && later.fragment.assets.isDisjoint(with: photos.keys) && later.report.leftBehind == nil)
        #expect(later.fragment.assets.count == words.assets.count && later.fragment.lines.count == words.lines.count)
        // This book still has its own, and keeps showing them.
        let here = try #require(clipboard.read(from: board)).arriving(where: photos.keys.contains)
        #expect(here.fragment == words && here.pictures.isEmpty)

        // Two that differ in nothing but their details are one without them.
        let twins = [Self.photo("public.jpeg"), Self.photo("public.jpeg", by: "SECRETTWIN")], names = twins.map { AssetName(data: $0, fileExtension: "jpg")! }
        var ids = IdentityMaker()
        let both = Fragment(lines: [.init(inlines: names.map { .picture(Picture(id: ids.make(), asset: $0)) })])
        let pair = table.clipboard { #expect(clipboard.write(both, of: project.id, as: clipboard.type, to: $0) { twins[names.firstIndex(of: $0)!] }) }
        for has in [[], [names[0]], [names[1]], names] {
            let text = try #require(clipboard.read(from: pair)).arriving(where: has.contains)
            #expect(text.fragment.assets.allSatisfy { has.contains($0) || text.pictures[$0] != nil } && text.report.leftBehind == nil)
        }

        // A pin that is copied and pinned again is the same picture.
        CopiedPictures.shared.forget()
        for (name, data) in photos where name.fileExtension != "tiff" {
            let pin = table.clipboard { board in board.writeObjects([table.desk.reader.item(.picture(name)) { _ in data }].compactMap(\.self)) }
            guard case .pin(.picture(let asset, _), _, let file)? = table.desk.reader.read(pin).first else { return #expect(Bool(false)) }
            #expect(asset == name && file == data)
        }
    }
}
