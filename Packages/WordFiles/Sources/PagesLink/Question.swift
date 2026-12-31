import Foundation

/// Everything Pages is ever asked, in the words of its scripting dictionary (Pages.sdef, version 14.5). Documents go by
/// their name, because each copy has one that no other document has.
enum Question: Hashable, Sendable {
    /// The names of all documents.
    case names
    /// Where a document is on the disk.
    case place(String)
    case open(URL)
    case text(String)
    /// The text of every box, or of every shape.
    case boxes(String, Box)
    case count(String, Media)
    case export(String, URL)
    /// Without saving.
    case close(String)
    case quit

    enum Box: String, Hashable, Sendable, CaseIterable { case textItem = "shtx", shape = "sshp" }
    enum Media: String, Hashable, Sendable, CaseIterable { case movie = "shmv", audio = "shau" }

    /// How long Pages may take. Opening a document from an older version and making the copy of a long book are real work, and
    /// the author can stop waiting at any time.
    var patience: TimeInterval {
        switch self {
        case .open: 300
        case .export: 900
        case .text: 120
        case .names, .place, .boxes, .count: 30
        case .close, .quit: 15
        }
    }

    func event(to app: NSAppleEventDescriptor?) -> NSAppleEventDescriptor {
        func make(_ suite: String, _ name: String, _ object: NSAppleEventDescriptor?) -> NSAppleEventDescriptor {
            let event = NSAppleEventDescriptor(
                eventClass: code(suite), eventID: code(name), targetDescriptor: app,
                returnID: AEReturnID(kAutoGenerateReturnID), transactionID: AETransactionID(kAnyTransactionID)
            )
            if let object { event.setParam(object, forKeyword: code("----")) }
            return event
        }
        func document(_ name: String) -> NSAppleEventDescriptor { .object("docu", named: name) }
        switch self {
        case .names: return make("core", "getd", .property("pnam", of: .every("docu")))
        case .place(let name): return make("core", "getd", .property("file", of: document(name)))
        case .open(let file): return make("aevt", "odoc", NSAppleEventDescriptor(fileURL: file))
        case .text(let name): return make("core", "getd", .property("pTxt", of: document(name)))
        case .boxes(let name, let box): return make("core", "getd", .property("pDTx", of: .every(box.rawValue, in: document(name))))
        case .count(let name, let media):
            let event = make("core", "cnte", document(name))
            event.setParam(NSAppleEventDescriptor(typeCode: code(media.rawValue)), forKeyword: code("kocl"))
            return event
        case .export(let name, let file):
            let event = make("Pgst", "expo", document(name))
            event.setParam(NSAppleEventDescriptor(fileURL: file), forKeyword: code("pfil"))
            event.setParam(NSAppleEventDescriptor(enumCode: code("Pwrd")), forKeyword: code("exft"))
            return event
        case .close(let name):
            let event = make("core", "clos", document(name))
            event.setParam(NSAppleEventDescriptor(enumCode: code("no  ")), forKeyword: code("savo"))
            return event
        case .quit: return make("aevt", "quit", nil)
        }
    }
}

/// Four letters, as Apple events name everything.
func code(_ letters: String) -> FourCharCode { letters.utf8.reduce(0) { $0 << 8 | FourCharCode($1) } }

extension NSAppleEventDescriptor {
    fileprivate static func specifier(_ kind: String, _ form: String, _ which: NSAppleEventDescriptor, in container: NSAppleEventDescriptor) -> NSAppleEventDescriptor {
        let record = NSAppleEventDescriptor.record()
        record.setDescriptor(NSAppleEventDescriptor(typeCode: code(kind)), forKeyword: code("want"))
        record.setDescriptor(NSAppleEventDescriptor(enumCode: code(form)), forKeyword: code("form"))
        record.setDescriptor(which, forKeyword: code("seld"))
        record.setDescriptor(container, forKeyword: code("from"))
        return record.coerce(toDescriptorType: code("obj ")) ?? record
    }

    fileprivate static func object(_ kind: String, named name: String) -> NSAppleEventDescriptor {
        specifier(kind, "name", NSAppleEventDescriptor(string: name), in: .null())
    }

    fileprivate static func every(_ kind: String, in container: NSAppleEventDescriptor = .null()) -> NSAppleEventDescriptor {
        var all = code("all ")
        let which = NSAppleEventDescriptor(descriptorType: code("abso"), bytes: &all, length: MemoryLayout.size(ofValue: all))
        return specifier(kind, "indx", which ?? .null(), in: container)
    }

    fileprivate static func property(_ name: String, of object: NSAppleEventDescriptor) -> NSAppleEventDescriptor {
        specifier("prop", "prop", NSAppleEventDescriptor(typeCode: code(name)), in: object)
    }

    /// One text, or a list of them.
    var texts: [String] {
        // "missing value" is a type, and would read as a word.
        if [code("type"), code("null")].contains(descriptorType) { return [] }
        guard descriptorType == code("list") else { return stringValue.map { [$0] } ?? [] }
        return numberOfItems == 0 ? [] : (1...numberOfItems).flatMap { atIndex($0)?.texts ?? [] }
    }
}
