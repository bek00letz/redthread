import AppKit
import BoardSurface
import InventedText
import ProjectModel
import Testing
@testable import PinboardPage

@Suite("What comes in from outside") @MainActor
struct ComingInTests {
    let table: Table
    init() throws { table = try Table() }

    private func read(_ fill: (NSPasteboard) -> Void) -> [Incoming] {
        let board = table.clipboard(fill)
        #expect(table.desk.reader.canRead(board))
        return table.desk.reader.read(board)
    }

    static func pdf(pages: Int) -> Data {
        let data = NSMutableData()
        var box = CGRect(x: 0, y: 0, width: 300, height: 420)
        guard let target = CGDataConsumer(data: data), let context = CGContext(consumer: target, mediaBox: &box, nil) else { return Data() }
        for page in 0..<pages {
            context.beginPDFPage(nil)
            context.setFillColor(gray: 0.75, alpha: 1)
            for row in 0..<14 { context.fill(CGRect(x: 30, y: 60 + CGFloat(row) * 22, width: page == 0 ? 240 : 160, height: 9)) }
            context.endPDFPage()
        }
        context.closePDF()
        return data as Data
    }

    @Test("Words are a clipping, an address is a link, and the author's own note is a note again")
    func words() {
        #expect(read { $0.setString("  Paid in oil.\r\nEvery spring. ", forType: .string) } == [.pin(.clipping("Paid in oil.\nEvery spring."))])
        #expect(read { $0.setString("https://lights.example/lens", forType: .string) } == [.pin(.link(address: "https://lights.example/lens"))])
        #expect(read {
            $0.setString("https://lights.example/lens", forType: .URL)
            $0.setString("How a lens is cleaned", forType: .init("public.url-name"))
        } == [.pin(.link(address: "https://lights.example/lens", title: "How a lens is cleaned"))])
        let note = table.desk.reader.item(.note("Ask Tobin"), picture: { _ in nil })
        #expect(read { $0.writeObjects([note].compactMap(\.self)) } == [.note("Ask Tobin")])
        // What only this Mac could open is no link, only words.
        #expect(read { $0.setString("file:///etc/hosts", forType: .string) } == [.pin(.clipping("file:///etc/hosts"))])
        #expect(read { $0.setString(" \n", forType: .string) } == [])
    }

    @Test("A picture and a PDF bring their file and know their shape. Words come before a picture of them")
    func files() throws {
        let drawing = InventedText.drawing(width: 300, height: 200), pdf = Self.pdf(pages: 3)
        guard case .pin(.picture(let asset, _), let size, let file)? = read({ $0.setData(drawing, forType: .png) }).first else { return #expect(Bool(false)) }
        #expect(asset == AssetName(data: drawing, fileExtension: "png") && file == drawing && size == PinSize(width: 270, height: 180))
        guard case .pin(.pdf(_, 1, _), let page, let bytes)? = read({ $0.setData(pdf, forType: .pdf) }).first else { return #expect(Bool(false)) }
        #expect(bytes == pdf && page == PinSize(width: 170, height: 238))
        #expect(read {
            $0.setString("A table of tides", forType: .string)
            $0.setData(drawing, forType: .png)
            $0.setData(pdf, forType: .pdf)
        } == [.pin(.clipping("A table of tides"))])
        #expect(Incoming.picture(Data("no picture".utf8)) == nil && Incoming.pdf(Data("%PDF-1.7 broken".utf8)) == nil)
    }

    @Test("Files are read by what is in them, several at once, and what can't be pinned is left out")
    func fromTheFinder() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "in-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let files = [
            ("Boat.png", InventedText.drawing(width: 60, height: 90)), ("Tides.pdf", Self.pdf(pages: 1)), ("Oil.txt", Data("Paid in oil.".utf8)),
            ("Song.mp3", Data([1, 2, 3])), ("Lens.webloc", try PropertyListSerialization.data(fromPropertyList: ["URL": "https://lights.example"], format: .xml, options: 0)),
        ].map { name, data in (folder.appending(path: name), data) }
        for (url, data) in files { try data.write(to: url) }
        let found = read { $0.writeObjects(files.map { $0.0 as NSURL }) }
        let shown: [String] = found.map { if case .pin(let content, _, _) = $0 { "\(PinFace.kind(content)) \(PinFace.label(content))" } else { "" } }
        #expect(shown == ["Picture Boat", "PDF Tides", "Clipping Paid in oil.", "Link Lens"])
        #expect(!table.desk.reader.canRead(table.clipboard { $0.writeObjects([files[3].0 as NSURL]) }))
    }

    /// An app that promises files, and writes them on the queue it is given, as the system has it done.
    private final class Promise: NSFilePromiseReceiver {
        var files: [(name: String, data: Data)] = []
        override var fileNames: [String] { files.map(\.name) }
        override func receivePromisedFiles(atDestination folder: URL, options: [AnyHashable: Any] = [:], operationQueue: OperationQueue, reader: @escaping (URL, (any Error)?) -> Void) {
            nonisolated(unsafe) let files = files, reader = reader
            operationQueue.addOperation {
                for file in files {
                    let place = folder.appending(path: file.name)
                    do { try file.data.write(to: place); reader(place, nil) } catch { reader(place, error) }
                }
            }
        }
    }

    @Test("A file that is only promised, as Photos does it, comes a moment later and from another thread", .timeLimit(.minutes(1)))
    func promised() async {
        let first = Promise(), second = Promise()
        first.files = [("1 Boat.png", InventedText.drawing(width: 60, height: 90)), ("2 Oil.txt", Data("Paid in oil.".utf8))]
        second.files = [("3 Tides.pdf", Self.pdf(pages: 1))]
        var found: [Incoming] = []
        await withCheckedContinuation { done in
            let comes = table.desk.reader.receive([first, second]) {
                found = $0
                done.resume()
            }
            if !comes { done.resume() }
        }
        #expect(found.map { if case .pin(let content, _, _) = $0 { PinFace.kind(content) } else { "" } } == ["Picture", "Clipping", "PDF"])
        #expect(!table.desk.reader.receive([]) { _ in })
    }

    @Test("Somebody dragged from a list is a card here, and a stranger in every other book")
    func strangers() throws {
        let board = table.clipboard { $0.writeObjects([table.desk.reader.item(table.ilse)]) }
        #expect(table.desk.reader.read(board) == [.subject(table.ilse)] && table.desk.reader.canRead(board))
        let other = IncomingReader(type: "test.fragment", book: ProjectID(UUID()))
        #expect(!other.canRead(board) && other.read(board).isEmpty && other.subject(on: board) == nil)
        // Several rows of a list come as several cards, with one undo.
        let several = table.clipboard { $0.writeObjects([table.ilse, table.scene].map(table.desk.reader.item)) }
        #expect(table.desk.reader.read(several) == [.subject(table.ilse), .subject(table.scene)] && other.read(several).isEmpty)
        #expect(try table.desk.show([table.ilse, table.scene]).count == 2 && table.pins.count == 2)
        #expect(table.session.undo() && table.pins.isEmpty)
        // And whoever is not in the book is not pinned.
        #expect(throws: EditError.self) { try table.desk.show(Subject(form: .item, uuid: UUID())) }
        #expect(table.pins.isEmpty && table.undos.isEmpty)
    }

    @Test("A file is no words for a note, and words are")
    func filesAndWords() {
        let reader = table.desk.reader
        #expect(reader.bringsFile(table.clipboard { $0.writeObjects([URL(filePath: "/invented/Boat.png") as NSURL]) }))
        #expect(reader.bringsFile(table.clipboard { $0.setData(Data([1]), forType: .png) }))
        #expect(!reader.bringsFile(table.clipboard { $0.setString("Oil", forType: .string) }))
    }

    @Test("Something new finds a free spot near where it was wanted, in sight if there is one")
    func freeSpot() {
        let size = CGSize(width: 100, height: 60), sight = CGRect(x: 0, y: 0, width: 600, height: 400), middle = CGPoint(x: 300, y: 200)
        #expect(FreeSpot.corner(for: size, near: middle, among: [], in: sight) == CGPoint(x: 250, y: 170))
        var taken: [CGRect] = []
        for _ in 0..<14 {
            let new = CGRect(origin: FreeSpot.corner(for: size, near: middle, among: taken, in: sight), size: size)
            #expect(sight.contains(new) && !taken.contains { $0.insetBy(dx: -15, dy: -15).intersects(new) })
            taken.append(new)
        }
        // With no room left in sight it goes beyond, and never onto something else.
        let full = [sight.insetBy(dx: -10, dy: -10)], beyond = CGRect(origin: FreeSpot.corner(for: size, near: middle, among: full, in: sight), size: size)
        #expect(!beyond.intersects(full[0]))
    }
}
