import Foundation
import Testing
import WordOpening
@testable import PagesLink

/// What would be sent. Nothing is, so Pages is neither started nor asked.
@Suite("Questions for Pages")
struct QuestionTests {
    private func param(_ event: NSAppleEventDescriptor, _ name: String) -> NSAppleEventDescriptor? { event.paramDescriptor(forKeyword: code(name)) }
    private func part(_ object: NSAppleEventDescriptor?, _ name: String) -> NSAppleEventDescriptor? { object?.forKeyword(code(name)) }

    @Test("The copy is made as Word, of the document with this name, into our file")
    func export() throws {
        let file = URL(filePath: "/tmp/a folder/Copy.docx"), event = Question.export("The Late Boat (for App).pages", file).event(to: nil)
        #expect(event.eventClass == code("Pgst") && event.eventID == code("expo"))
        #expect(param(event, "exft")?.enumCodeValue == code("Pwrd") && param(event, "pfil")?.fileURLValue?.path == file.path)
        let document = param(event, "----")
        #expect(document?.descriptorType == code("obj ") && part(document, "want")?.typeCodeValue == code("docu"))
        #expect(part(document, "form")?.enumCodeValue == code("name") && part(document, "seld")?.stringValue == "The Late Boat (for App).pages")
        #expect(part(document, "from")?.descriptorType == code("null"))
    }

    @Test("Closing never saves, and names one document")
    func close() throws {
        let event = Question.close("A").event(to: nil)
        #expect(event.eventClass == code("core") && event.eventID == code("clos") && param(event, "savo")?.enumCodeValue == code("no  "))
        #expect(part(param(event, "----"), "form")?.enumCodeValue == code("name"))
    }

    @Test("What is asked about is a part of the document, or of all of them")
    func asking() throws {
        let boxes = param(Question.boxes("A", .shape).event(to: nil), "----"), every = part(boxes, "from")
        #expect(part(boxes, "seld")?.typeCodeValue == code("pDTx") && part(every, "want")?.typeCodeValue == code("sshp"))
        #expect(part(every, "seld")?.descriptorType == code("abso") && part(part(every, "from"), "seld")?.stringValue == "A")
        var all = FourCharCode(0)
        _ = withUnsafeMutableBytes(of: &all) { part(every, "seld")?.data.copyBytes(to: $0) }
        #expect(all == code("all "))
        let count = Question.count("A", .movie).event(to: nil)
        #expect(count.eventID == code("cnte") && param(count, "kocl")?.typeCodeValue == code("shmv"))
        #expect(Question.open(URL(filePath: "/tmp/x.pages")).event(to: nil).eventID == code("odoc"))
    }

    @Test("Answers are read as one text or as many")
    func answers() {
        let list = NSAppleEventDescriptor.list()
        #expect(list.texts.isEmpty)
        list.insert(NSAppleEventDescriptor(string: "one"), at: 0)
        list.insert(NSAppleEventDescriptor(string: "two"), at: 0)
        #expect(list.texts == ["one", "two"] && NSAppleEventDescriptor(string: "three").texts == ["three"] && NSAppleEventDescriptor.null().texts.isEmpty)
        #expect(NSAppleEventDescriptor(typeCode: code("msng")).texts.isEmpty)
    }

    @Test("Only a document in the folder of our copy is ours")
    func mine() {
        let copy = URL(filePath: "/var/x/ABC/Boat (for App).pages")
        #expect(InstalledPages.isSame(URL(filePath: "/private/var/x/ABC/Boat (for App).pages"), copy))
        #expect(!InstalledPages.isSame(URL(filePath: "/Volumes/Books/Boat (for App).pages"), copy))
    }

    @Test("What went wrong is told apart")
    func failures() {
        #expect(InstalledPages.failure(-1743) == .notAllowed && InstalledPages.failure(-1712) == .noAnswer)
        #expect(InstalledPages.failure(-600) == .closed && InstalledPages.failure(-609) == .closed && InstalledPages.failure(6) == nil)
    }

    /// The sandbox lets the app ask nobody else, and a new Pages would need a line there too.
    @Test("The app may ask exactly the apps this looks for")
    func rights() throws {
        let file = URL(filePath: #filePath).appending(path: "../../../../../App/Support/App.entitlements").standardizedFileURL
        let rights = try #require(PropertyListSerialization.propertyList(from: Data(contentsOf: file), format: nil) as? [String: Any])
        #expect(rights["com.apple.security.temporary-exception.apple-events"] as? [String] == InstalledPages.identifiers)
    }
}
