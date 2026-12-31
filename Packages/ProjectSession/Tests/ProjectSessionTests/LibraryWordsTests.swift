import Foundation
import InventedText
import ProjectModel
import Testing
@testable import ProjectSession

@Suite("What the library says")
struct LibraryWordsTests {
    private func words(_ item: LibraryProject) -> LibraryProject.Words { item.words(app: "App") }

    @Test("Every state but the ordinary one says something, and no two say the same")
    func everyState() {
        let all = InventedText.everyLibraryState().filter { $0.movedFrom == nil && !$0.hasTwin }
        let silent = all.filter { words($0).notes.isEmpty }.map(\.state)
        #expect(silent == [.here, .notCheckedYet])
        let said = all.filter { $0.unsaved == nil }.flatMap { words($0).notes.map(\.text) }
        #expect(Set(said).count == said.count)
        for item in all {
            #expect((words(item).remedy == .find) == (item.isMissing && !item.opensCopy), "\(item.state)")
            #expect(!words(item).title.isEmpty && !words(item).facts.isEmpty)
        }
        #expect(words(all.first { $0.state == .missing(.driveIsAway) }!).notes[0].text.contains("“Harbour”"))
    }

    @Test("Writing that waits says so beside what became of its file, and offers a copy")
    func unsaved() throws {
        let row = try #require(InventedText.everyLibraryState().first { $0.unsaved != nil }), words = words(row)
        #expect(words.notes.map(\.text) == [
            "It’s on “Harbour”, which isn’t connected.", "This Mac has unsaved writing for it. You can open that as a copy.",
        ])
        #expect(words.remedy == .openCopy)
    }

    @Test("A moved file, a renamed one and a second copy say where they are")
    func places() throws {
        let all = InventedText.everyLibraryState()
        let moved = all.filter { $0.movedFrom != nil }.map { words($0).notes.map(\.text) }
        #expect(moved == [["Its file moved from “Desk” to “Books”."], ["Its file was called “Tide Tables” before."]])
        let twin = try #require(all.first { $0.hasTwin })
        #expect(words(twin).notes.map(\.text) == ["There are two files of this project. This one is “The Auction copy”, in “Books”."])
    }

    @Test("A project without a title goes by its file, and names from right to left keep to themselves")
    func titles() {
        let all = InventedText.unusualLibraryTitles().map(words)
        #expect(all.last?.title == "Only a file name" && all.last?.facts.hasPrefix("No words yet") == true)
        #expect(all[1].place == "You were in “\u{2068}החצייה\u{2069}”")
        #expect(all[3].place == nil)
    }

    @Test("Every refusal has words of its own and says what to do")
    func failures() {
        let all: [LibraryFailure] = [
            .notInTheList, .hasNoName, .isOpen, .isElsewhere(URL(filePath: "/Books/One.project")), .missing(.gone), .notAProject, .notReadable,
            .cannotTrash("x"), .isAnother("Two"), .cannotDownload("x"),
        ]
        let said = all.map { $0.words(about: "One", app: "App") }
        #expect(Set(said).count == all.count)
        #expect(said.allSatisfy { !$0.advice.isEmpty && !$0.advice.contains("x)") })
    }
}
