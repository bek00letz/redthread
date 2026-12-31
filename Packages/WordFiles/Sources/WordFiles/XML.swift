import Foundation

/// One element. Names are always spelled with Word's usual prefixes, whatever the file calls them,
/// so files in the strict variant of the format and files with unusual prefixes read the same.
final class XMLNode {
    let name: String
    let attributes: [String: String]
    fileprivate(set) var children: [XMLNode] = []
    /// The words as the file has them.
    fileprivate var written = ""
    /// Somebody asked for the words. What nobody asked for ends up in the report, see `Leftovers`.
    private(set) var isRead = false

    var text: String {
        isRead = true
        return written
    }

    /// The words, without counting as having read them.
    var peeked: String { written }

    init(name: String, attributes: [String: String]) {
        self.name = name
        self.attributes = attributes
    }

    subscript(attribute: String) -> String? { attributes[attribute] }

    func first(_ name: String) -> XMLNode? { children.first { $0.name == name } }

    /// Whether a yes-or-no property such as `<w:b/>` is on.
    var isOn: Bool {
        switch self["w:val"] {
        case "0", "false", "off", "none": false
        default: true
        }
    }

    /// Every element with this name below this one, in reading order, not looking inside those named in `except`.
    func all(_ name: String, except: Set<String> = []) -> [XMLNode] {
        var found: [XMLNode] = []
        for child in children where !except.contains(child.name) {
            if child.name == name { found.append(child) }
            found += child.all(name, except: except)
        }
        return found
    }

    /// The same without those that are inside another one.
    func outermost(_ name: String, except: Set<String> = []) -> [XMLNode] {
        children.filter { !except.contains($0.name) }.flatMap { $0.name == name ? [$0] : $0.outermost(name, except: except) }
    }

    /// A plain paragraph, for words the file keeps somewhere else.
    static func paragraph(_ words: String) -> XMLNode {
        let text = XMLNode(name: "w:t", attributes: [:]), run = XMLNode(name: "w:r", attributes: [:]), all = XMLNode(name: "w:p", attributes: [:])
        text.written = words
        run.children = [text]
        all.children = [run]
        return all
    }
}

/// Reads XML with the reader in macOS. Outside files are never fetched and declarations that could
/// multiply text are refused, because no Word file has them.
final class XMLReader: NSObject, XMLParserDelegate {
    private let limits: ReadingLimits
    private let streamed: String?
    private let onChild: ((XMLNode) throws -> Void)?
    private var open: [XMLNode] = []
    private var root: XMLNode?
    private var failure: (any Error)?
    private var elements = 0
    private var scopes = Scopes()
    private var streamDepth: Int?

    private init(limits: ReadingLimits, streamed: String?, onChild: ((XMLNode) throws -> Void)?) {
        self.limits = limits
        self.streamed = streamed
        self.onChild = onChild
    }

    /// Reads a whole part. With `streaming`, every child of that element is handed over as soon as it is
    /// complete and then forgotten, so a long book is never in memory as XML all at once.
    static func read(
        _ data: Data, limits: ReadingLimits, streaming name: String? = nil, onChild: ((XMLNode) throws -> Void)? = nil
    ) throws -> XMLNode {
        let reader = XMLReader(limits: limits, streamed: name, onChild: onChild)
        // A part can lead to another one while it is being read, and macOS reads only one at a time on a thread.
        if Thread.current.threadDictionary[isReadingKey] == nil {
            Thread.current.threadDictionary[isReadingKey] = true
            defer { Thread.current.threadDictionary[isReadingKey] = nil }
            return try reader.parse(data)
        }
        return try onThreadOfItsOwn {
            Thread.current.threadDictionary[isReadingKey] = true
            return try reader.parse(data)
        }
    }

    private static let isReadingKey = "WordFiles.isReading"

    private func parse(_ data: Data) throws -> XMLNode {
        let reader = self
        let parser = XMLParser(data: data)
        parser.shouldProcessNamespaces = false
        parser.shouldResolveExternalEntities = false
        parser.externalEntityResolvingPolicy = .never
        parser.delegate = reader
        let finished = parser.parse()
        if let failure = reader.failure { throw failure }
        guard finished, let root = reader.root else { throw WordFileError.damaged }
        return root
    }

    private func stop(_ parser: XMLParser, _ error: any Error) {
        if failure == nil { failure = error }
        parser.abortParsing()
    }

    func parser(
        _ parser: XMLParser, didStartElement element: String, namespaceURI: String?,
        qualifiedName: String?, attributes: [String: String]
    ) {
        guard failure == nil else { return }
        elements += 1
        guard elements <= limits.elements, open.count < limits.depth else { return stop(parser, WordFileError.tooLarge) }
        scopes.enter(attributes)
        let node = XMLNode(name: scopes.name(element), attributes: scopes.attributes(attributes))
        if open.isEmpty { root = node }
        open.append(node)
        if streamDepth == nil, node.name == streamed { streamDepth = open.count }
    }

    func parser(_ parser: XMLParser, didEndElement element: String, namespaceURI: String?, qualifiedName: String?) {
        guard failure == nil, let node = open.popLast() else { return }
        scopes.leave()
        guard let parent = open.last else { return }
        if open.count == streamDepth, let onChild {
            do {
                try stopIfCancelled()
                try autoreleasepool { try onChild(node) }
            } catch {
                stop(parser, error)
            }
        } else {
            parent.children.append(node)
        }
        if let depth = streamDepth, open.count < depth { streamDepth = nil }
    }

    private static let holdsText: Set<String> = ["w:t", "w:delText", "w:instrText", "w:delInstrText", "m:t"]

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        guard failure == nil, let node = open.last else { return }
        // Between elements there is only layout of the file itself.
        if !XMLReader.holdsText.contains(node.name), node.written.isEmpty, string.allSatisfy(\.isWhitespace) { return }
        node.written += string
    }

    func parser(_ parser: XMLParser, foundCDATA block: Data) {
        self.parser(parser, foundCharacters: String(decoding: block, as: UTF8.self))
    }

    // Any declaration means the file was not made by a word processor.
    func parser(_ parser: XMLParser, foundInternalEntityDeclarationWithName name: String, value: String?) {
        stop(parser, WordFileError.damaged)
    }
    func parser(
        _ parser: XMLParser, foundExternalEntityDeclarationWithName name: String, publicID: String?, systemID: String?
    ) {
        stop(parser, WordFileError.damaged)
    }
    func parser(_ parser: XMLParser, foundElementDeclarationWithName name: String, model: String) {
        stop(parser, WordFileError.damaged)
    }
    func parser(_ parser: XMLParser, resolveExternalEntityName name: String, systemID: String?) -> Data? { Data() }
}

/// Which prefix means what at this point of the file.
private struct Scopes {
    private var levels: [[String: String]?] = []
    private var current: [String: String] = ["xml": "xml"]
    private var names: [String: String] = [:]

    mutating func enter(_ attributes: [String: String]) {
        guard attributes.keys.contains(where: { $0 == "xmlns" || $0.hasPrefix("xmlns:") }) else {
            levels.append(nil)
            return
        }
        levels.append(current)
        for (key, value) in attributes {
            if key == "xmlns" {
                current[""] = Scopes.usual[value] ?? "other"
            } else if key.hasPrefix("xmlns:") {
                current[String(key.dropFirst(6))] = Scopes.usual[value] ?? "other"
            }
        }
        names.removeAll(keepingCapacity: true)
    }

    mutating func leave() {
        guard let previous = levels.popLast() ?? nil else { return }
        current = previous
        names.removeAll(keepingCapacity: true)
    }

    mutating func name(_ raw: String) -> String {
        if let known = names[raw] { return known }
        let result = spelled(raw, usesDefault: true)
        names[raw] = result
        return result
    }

    func attributes(_ raw: [String: String]) -> [String: String] {
        if raw.isEmpty { return raw }
        // Nearly every file uses the usual prefixes already.
        if raw.keys.allSatisfy({ spelled($0, usesDefault: false) == $0 }) { return raw }
        return Dictionary(raw.map { (spelled($0.key, usesDefault: false), $0.value) }, uniquingKeysWith: { first, _ in first })
    }

    private func spelled(_ raw: String, usesDefault: Bool) -> String {
        guard let colon = raw.firstIndex(of: ":") else {
            guard usesDefault, let prefix = current[""] else { return raw }
            return "\(prefix):\(raw)"
        }
        let prefix = String(raw[..<colon])
        guard let usual = current[prefix], usual != prefix else { return raw }
        return usual + raw[colon...]
    }

    static let usual: [String: String] = {
        let transitional = "http://schemas.openxmlformats.org/", strict = "http://purl.oclc.org/ooxml/"
        var table: [String: String] = [
            "http://schemas.openxmlformats.org/markup-compatibility/2006": "mc",
            "http://schemas.openxmlformats.org/package/2006/relationships": "rel",
            "http://schemas.openxmlformats.org/package/2006/content-types": "ct",
            "http://schemas.openxmlformats.org/package/2006/metadata/core-properties": "cp",
            "http://purl.org/dc/elements/1.1/": "dc",
            "urn:schemas-microsoft-com:vml": "v",
            "urn:schemas-microsoft-com:office:office": "o",
            "http://schemas.microsoft.com/office/word/2010/wordml": "w14",
            "http://schemas.microsoft.com/office/word/2010/wordprocessingShape": "wps",
            "http://schemas.microsoft.com/office/word/2010/wordprocessingGroup": "wpg",
        ]
        for (path, plain, prefix) in [
            ("wordprocessingml/2006/main", "wordprocessingml/main", "w"),
            ("officeDocument/2006/relationships", "officeDocument/relationships", "r"),
            ("officeDocument/2006/math", "officeDocument/math", "m"),
            ("drawingml/2006/main", "drawingml/main", "a"),
            ("drawingml/2006/picture", "drawingml/picture", "pic"),
            ("drawingml/2006/wordprocessingDrawing", "drawingml/wordprocessingDrawing", "wp"),
        ] {
            table[transitional + path] = prefix
            table[strict + plain] = prefix
        }
        return table
    }()
}

/// Writing. Characters XML cannot hold are left out and counted by the caller.
enum XMLText {
    static func isAllowed(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.value {
        case 0x09, 0x0A, 0x0D, 0x20...0xD7FF, 0xE000...0xFFFD, 0x10000...0x10FFFF: true
        default: false
        }
    }

    static func escaped(_ text: String) -> String {
        var result = String.UnicodeScalarView()
        for scalar in text.unicodeScalars where isAllowed(scalar) {
            switch scalar {
            case "&": result.append(contentsOf: "&amp;".unicodeScalars)
            case "<": result.append(contentsOf: "&lt;".unicodeScalars)
            case ">": result.append(contentsOf: "&gt;".unicodeScalars)
            case "\"": result.append(contentsOf: "&quot;".unicodeScalars)
            // Written as numbers, because a reader may turn the characters themselves into spaces.
            case "\t", "\n", "\r": result.append(contentsOf: "&#\(scalar.value);".unicodeScalars)
            default: result.append(scalar)
            }
        }
        return String(result)
    }
}

/// Does something on a thread that has as much room as the main one, and waits for it. Deep files are read by functions
/// that call themselves, and the threads work is usually done on have only a sixteenth of that.
func onThreadOfItsOwn<Result>(_ body: () throws -> Result) throws -> Result {
    let work = Work<Result>(), done = DispatchSemaphore(value: 0)
    // Whoever waits here can still be told to stop.
    let isStopped = Thread.current.threadDictionary[isStoppedKey] as? IsStopped
    withUnsafeCurrentTask { task in
        nonisolated(unsafe) let task = task
        let asked = isStopped ?? IsStopped { task?.isCancelled ?? false }
        withoutActuallyEscaping(body) { body in
            work.body = body
            let thread = Thread {
                Thread.current.threadDictionary[isStoppedKey] = asked
                work.result = work.body.map { body in Swift.Result { try body() } }
                work.body = nil
                done.signal()
            }
            thread.stackSize = 8 << 20
            thread.qualityOfService = Thread.current.qualityOfService
            thread.start()
            done.wait()
        }
    }
    guard let result = work.result else { throw WordFileError.damaged }
    return try result.get()
}

/// `Task.checkCancellation()`, also on a thread of its own.
func stopIfCancelled() throws {
    try Task.checkCancellation()
    if (Thread.current.threadDictionary[isStoppedKey] as? IsStopped)?.ask() == true { throw CancellationError() }
}

private let isStoppedKey = "WordFiles.isStopped"

private final class IsStopped: Sendable {
    let ask: @Sendable () -> Bool
    init(_ ask: @escaping @Sendable () -> Bool) { self.ask = ask }
}

/// The thread may outlive the wait for a moment, so it hands the work back before it says that it is done.
private final class Work<Result>: @unchecked Sendable {
    var body: (() throws -> Result)?
    var result: Swift.Result<Result, any Error>?
}
