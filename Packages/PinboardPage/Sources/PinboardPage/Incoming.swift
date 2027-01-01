import AppKit
import ProjectFile
import ProjectModel
import UniformTypeIdentifiers
import ProjectEditor
import WordFiles

/// Something that comes in from outside to be pinned, or somebody from the book who is brought here.
public enum Incoming: Equatable {
    /// - Parameter file: the bytes of a picture or a PDF.
    case pin(Pin.Content, size: PinSize? = nil, file: Data? = nil)
    case subject(Subject)

    static func note(_ words: String) -> Incoming { .pin(.note(ExactString(words))) }

    /// Nil for what this Mac can't read as a picture.
    static func picture(_ data: Data, name: String = "") -> Incoming? {
        guard let read = PastedText.picture(data), let (asset, file) = read.pictures.first, let image = Shelf<AssetName>.picture(file, longestEdge: 16) else { return nil }
        // Upright pictures aren't as wide, so both kinds take about the same room.
        let width: CGFloat = image.size.width >= image.size.height ? 270 : 200, height = width * image.size.height / max(image.size.width, 1)
        return .pin(.picture(asset, name: ExactString(name)), size: PinSize(width: width, height: min(max(height.rounded(), 44), 600)), file: file)
    }

    static func pdf(_ data: Data, name: String = "") -> Incoming? {
        guard let pages = PDFPages(data), let asset = AssetName(data: data, fileExtension: "pdf") else { return nil }
        let page = pages.size(of: 1), width: CGFloat = page.width > page.height ? 240 : 170
        guard page.width > 0 else { return nil }
        return .pin(.pdf(asset, page: 1, name: ExactString(name)), size: PinSize(width: width, height: min(max((width * page.height / page.width).rounded(), 44), 600)), file: data)
    }

    static func link(_ url: URL, title: String = "") -> Incoming? {
        guard ["http", "https"].contains(url.scheme?.lowercased()), url.host() != nil else { return nil }
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        return .pin(.link(address: ExactString(url.absoluteString), title: ExactString(title == url.absoluteString ? "" : title)))
    }

    /// Words from somewhere else. An address by itself is a link.
    static func words(_ words: String, source: String = "") -> Incoming? {
        let words = words.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        if words.isEmpty { return nil }
        if !words.contains(where: \.isWhitespace), let url = URL(string: words), let link = link(url) { return link }
        return .pin(.clipping(ExactString(words), source: ExactString(source)))
    }
}

/// Reads what is dropped or pasted. Nothing is ever fetched from the internet: what doesn't come along stays where it is.
@MainActor
public struct IncomingReader {
    /// For somebody or something of the book that is dragged from a list of the app.
    public let subjectType: NSPasteboard.PasteboardType
    /// The author's own words from a note, so that they are a note again and no clipping.
    private let noteType: NSPasteboard.PasteboardType
    /// Somebody from another book is a stranger here, whatever their identity says.
    private let book: ProjectID

    /// - Parameter type: the app's own, as on its clipboard.
    public init(type: String, book: ProjectID) {
        self.book = book
        subjectType = NSPasteboard.PasteboardType(type + ".subject")
        noteType = NSPasteboard.PasteboardType(type + ".note")
    }

    private static let site = NSPasteboard.PasteboardType("public.url-name"), chromiumSource = NSPasteboard.PasteboardType("org.chromium.source-url")
    private static let pictures = [NSPasteboard.PasteboardType.png, .init("public.jpeg"), .init("public.heic"), .init("com.compuserve.gif"), .init("org.webmproject.webp"), .tiff]
    private static let link = UTType("com.apple.web-internet-location")
    private static var promises: [NSPasteboard.PasteboardType] { NSFilePromiseReceiver.readableDraggedTypes.map { NSPasteboard.PasteboardType($0) } }

    public var types: [NSPasteboard.PasteboardType] { [subjectType, .fileURL, .string, .pdf, .URL] + Self.pictures + Self.promises }
    /// What an iPhone or a scanner may send.
    static let fromDevices: Set<NSPasteboard.PasteboardType> = Set(pictures + [.pdf])

    /// So that a row can be dragged here.
    public func write(_ subject: Subject, to item: NSPasteboardItem) {
        if case .string(let name) = subject.json { item.setString("\(book) \(name.string)", forType: subjectType) }
    }

    public func item(_ subject: Subject) -> NSPasteboardItem {
        let item = NSPasteboardItem()
        write(subject, to: item)
        return item
    }

    public func subject(on board: NSPasteboard) -> Subject? { subjects(on: board).first }

    /// Several rows can be dragged at once.
    private func subjects(on board: NSPasteboard) -> [Subject] {
        (board.pasteboardItems ?? []).compactMap { item in
            guard let words = item.string(forType: subjectType)?.split(separator: " ", maxSplits: 1), words.count == 2, words[0] == "\(book)" else { return nil }
            return try? Subject(json: .string(ExactString(String(words[1]))), place: "clipboard")
        }
    }

    /// Whether a file or a picture comes in, and not words, which a note could take for itself.
    public func bringsFile(_ board: NSPasteboard) -> Bool {
        if !files(on: board).isEmpty { return true }
        let pictures = Self.pictures + [.pdf] + Self.promises
        return board.availableType(from: [.string]) == nil && board.availableType(from: pictures) != nil
    }

    /// Whether there is something to pin, without reading it. Asked again and again while something is dragged.
    public func canRead(_ board: NSPasteboard) -> Bool {
        if subject(on: board) != nil { return true }
        let files = files(on: board)
        if !files.isEmpty { return files.contains(where: Self.canRead) }
        return board.availableType(from: types.filter { $0 != .fileURL && $0 != subjectType }) != nil
    }

    private func files(on board: NSPasteboard) -> [URL] {
        board.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
    }

    static func canRead(_ file: URL) -> Bool {
        guard let type = (try? file.resourceValues(forKeys: [.contentTypeKey]))?.contentType ?? UTType(filenameExtension: file.pathExtension) else { return false }
        return type.conforms(to: .image) || type.conforms(to: .pdf) || type.conforms(to: .plainText) || link.map(type.conforms) == true
    }

    public static var fileTypes: [UTType] { [.image, .pdf, .plainText] + [link].compactMap(\.self) }

    public static func read(_ file: URL) -> Incoming? {
        guard canRead(file), let data = try? Data(contentsOf: file) else { return nil }
        let name = file.deletingPathExtension().lastPathComponent
        if let found = Incoming.pdf(data, name: name) ?? .picture(data, name: name) { return found }
        if let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any], let address = plist["URL"] as? String {
            return URL(string: address).flatMap { Incoming.link($0, title: name) }
        }
        var encoding = String.Encoding.utf8
        return (try? String(contentsOf: file, usedEncoding: &encoding)).flatMap { Incoming.words($0, source: name) }
    }

    /// The best of what is offered. Words come before a picture of the same words, which many apps offer beside them.
    public func read(_ board: NSPasteboard) -> [Incoming] {
        let subjects = subjects(on: board)
        if !subjects.isEmpty { return subjects.map(Incoming.subject) }
        let files = files(on: board)
        if !files.isEmpty { return files.compactMap(Self.read) }
        let notes = (board.pasteboardItems ?? []).compactMap { $0.string(forType: noteType) }
        if !notes.isEmpty { return notes.map(Incoming.note) }
        let links = (board.readObjects(forClasses: [NSURL.self]) as? [URL] ?? []).filter { !$0.isFileURL }
        let title = board.string(forType: Self.site) ?? ""
        if let words = board.string(forType: .string), let found = Incoming.words(words, source: board.string(forType: Self.chromiumSource).map(PinFace.site) ?? "") {
            // An address in words says less than the link it is offered with.
            if case .pin(.clipping, _, _) = found { if links.isEmpty || title.isEmpty || words != title { return [found] } } else if picture(on: board) == nil {
                return links.count > 1 ? links.compactMap { Incoming.link($0) } : [links.first.flatMap { Incoming.link($0, title: title) } ?? found]
            }
        }
        if let data = board.data(forType: .pdf), let found = Incoming.pdf(data) { return [found] }
        if let found = picture(on: board) { return [found] }
        return links.compactMap { Incoming.link($0, title: links.count == 1 ? title : "") }
    }

    private func picture(on board: NSPasteboard) -> Incoming? {
        for type in Self.pictures { if let found = board.data(forType: type).flatMap({ Incoming.picture(CopiedPictures.shared.original(of: $0) ?? $0) }) { return found } }
        return nil
    }

    /// What a pin gives to other apps, a picture without its hidden details. Nil for a card, which is somebody of this book.
    func item(_ content: Pin.Content, picture: (AssetName) -> Data?) -> NSPasteboardItem? {
        let item = NSPasteboardItem()
        switch content {
        case .note(let words):
            item.setString(words.string, forType: noteType)
            item.setString(words.string, forType: .string)
        case .clipping(let words, _): item.setString(words.string, forType: .string)
        case .link(let address, let title):
            item.setString(address.string, forType: .URL)
            item.setString(title.isEmpty ? address.string : title.string, forType: Self.site)
            item.setString(address.string, forType: .string)
        case .picture(let asset, _):
            guard let picture = picture(asset).flatMap(CopiedPictures.shared.leaving), let type = UTType(filenameExtension: picture.type) else { return nil }
            item.setData(picture.data, forType: NSPasteboard.PasteboardType(type.identifier))
        case .pdf(let asset, _, _):
            guard let data = picture(asset), let type = UTType(filenameExtension: asset.fileExtension) else { return nil }
            item.setData(data, forType: NSPasteboard.PasteboardType(type.identifier))
        case .card, .unknown: return nil
        }
        return item
    }

    /// For apps that only promise a file, such as Photos. It is written to a folder of its own, read, and gone again.
    /// - Returns: whether something is on its way.
    func receive(_ board: NSPasteboard, _ done: @escaping @MainActor ([Incoming]) -> Void) -> Bool {
        receive(board.readObjects(forClasses: [NSFilePromiseReceiver.self]) as? [NSFilePromiseReceiver] ?? [], done)
    }

    func receive(_ promises: [NSFilePromiseReceiver], _ done: @escaping @MainActor ([Incoming]) -> Void) -> Bool {
        guard !promises.isEmpty else { return false }
        let folder = FileManager.default.temporaryDirectory.appending(path: "Pinned-\(UUID().uuidString)", directoryHint: .isDirectory)
        guard (try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)) != nil else { return false }
        let all = DispatchGroup(), queue = OperationQueue()
        queue.maxConcurrentOperationCount = 1
        for promise in promises {
            // One promise can hold several files, and calls back for each.
            for _ in 0..<max(promise.fileNames.count, 1) { all.enter() }
            let left = Countdown(max(promise.fileNames.count, 1))
            // It calls on that queue. Without the word it would belong to the main actor, and end the app there.
            promise.receivePromisedFiles(atDestination: folder, options: [:], operationQueue: queue) { @Sendable _, _ in if left.next() { all.leave() } }
        }
        all.notify(queue: .main) { @Sendable in
            MainActor.assumeIsolated {
                let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
                let read = files.sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }.compactMap(Self.read)
                try? FileManager.default.removeItem(at: folder)
                done(read)
            }
        }
        return true
    }
}

/// How many files of a promise are still to come. Another app decides how often it calls, so it can't be trusted to be right.
private final class Countdown: @unchecked Sendable {
    private let lock = NSLock()
    private var left: Int
    init(_ count: Int) { left = count }
    func next() -> Bool { lock.withLock { left -= 1; return left >= 0 } }
}
