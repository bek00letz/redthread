import Foundation
import InventedText
import ProjectModel
import Testing
@testable import ProjectSession

/// The one mechanism that knows whether the author is writing or has turned to the app.
@Suite("Writing, or looking at the app") @MainActor
struct WritingAttentionTests {
    /// Somebody at the keyboard, with a clock that the test moves.
    @MainActor
    final class Hands {
        private(set) var now: TimeInterval = 1000
        private(set) var waits: [(at: TimeInterval, body: @MainActor () -> Void)] = []
        private(set) var heard: [WritingAttention.Event] = []
        /// The most looks at the clock that were ever on their way at once, and how many there were in all.
        private(set) var most = 0, looks = 0
        private(set) lazy var attention = WritingAttention(time: { [unowned self] in now }, wait: { [unowned self] seconds, body in
            waits.append((now + seconds, body))
            most = max(most, waits.count)
            looks += 1
        })

        init() { attention.observe(self) { [unowned self] in heard.append($0) } }

        func pass(_ seconds: TimeInterval) {
            let end = now + seconds
            while let next = waits.enumerated().min(by: { $0.element.at < $1.element.at }), next.element.at <= end {
                now = next.element.at
                waits.remove(at: next.offset).body()
            }
            now = end
        }

        func type(for seconds: TimeInterval, every gap: TimeInterval = 0.25) {
            let end = now + seconds
            while now < end {
                attention.wrote()
                pass(gap)
            }
        }

        func said() -> [WritingAttention.Event] {
            defer { heard = [] }
            return heard
        }
    }

    private let hands = Hands()
    private var attention: WritingAttention { hands.attention }

    @Test("The first letter is heard at once, steady typing a few seconds later, and a rest five seconds after the last letter")
    func oneSitting() {
        #expect(attention.state == .onApp)
        attention.wrote()
        #expect(hands.said() == [.began])
        hands.type(for: 3.5)
        #expect(hands.said() == [])
        hands.type(for: 1)
        #expect(hands.said() == [.settled])
        hands.type(for: 60)
        #expect(hands.said() == [])
        hands.pass(4.5)
        #expect(attention.state == .writing)
        hands.pass(1)
        #expect(attention.state == .resting && attention.isSettled)
        #expect(hands.said() == [.rested])
        // A pause is no reason for anything to come back, and the next letter none to say again that they settled.
        hands.type(for: 10)
        #expect(hands.said() == [.began] && attention.isSettled)
    }

    @Test("A letter now and then is writing, and never settles")
    func hesitating() {
        hands.type(for: 30, every: 3)
        #expect(hands.said() == [.began])
        #expect(attention.state == .writing && !attention.isSettled)
    }

    @Test("Turning to the app ends it at once, and the seconds begin anew")
    func turning() {
        attention.turned()
        #expect(hands.said() == [], "There was nothing to turn from")
        hands.type(for: 5)
        attention.turned()
        attention.turned()
        #expect(hands.said() == [.began, .settled, .turned])
        #expect(attention.state == .onApp && !attention.isSettled)
        hands.type(for: 3)
        #expect(hands.said() == [.began])
        hands.type(for: 2)
        #expect(hands.said() == [.settled])
        hands.pass(20)
        attention.turned()
        #expect(hands.said() == [.rested, .turned], "Also after a rest")
    }

    @Test("A pointer has to move for real")
    func pointer() {
        hands.type(for: 5)
        _ = hands.said()
        // A hand on the desk, for a long time.
        for step in 0..<200 {
            attention.pointerMoved(to: CGPoint(x: 100 + step % 2 * 2, y: 50))
            hands.pass(0.05)
        }
        #expect(!hands.said().contains(.turned))
        // One shake after the other never adds up either.
        for step in 0..<20 {
            hands.pass(2)
            attention.pointerMoved(to: CGPoint(x: 100 + step * 3, y: 50))
        }
        #expect(!hands.said().contains(.turned))
        attention.pointerMoved(to: CGPoint(x: 160, y: 55))
        attention.pointerMoved(to: CGPoint(x: 166, y: 61))
        #expect(hands.said() == [.turned])
        attention.pointerMoved(to: CGPoint(x: 400, y: 400))
        #expect(hands.said() == [])
    }

    @Test("One jump of the pointer is a movement too, however long it lay still")
    func pointerJumps() {
        attention.pointerRests(at: CGPoint(x: 100, y: 50))
        hands.type(for: 5)
        attention.pointerMoved(to: CGPoint(x: 103, y: 50))
        #expect(!hands.said().contains(.turned))
        hands.pass(3)
        attention.pointerMoved(to: CGPoint(x: 600, y: 400))
        #expect(hands.said() == [.turned])
    }

    @Test("What has to stay in sight keeps it from settling, for as long as it is there")
    func appIsNeeded() {
        var isNeeded = true
        attention.needsApp = { isNeeded }
        hands.type(for: 20)
        #expect(hands.said() == [.began])
        isNeeded = false
        hands.type(for: 1)
        #expect(hands.said() == [.settled])
    }

    @Test("What may show itself when")
    func moments() {
        func allowed() -> [WritingAttention.Moment] { [.now, .pause, .onApp].filter(attention.allows) }
        #expect(allowed() == [.now, .pause, .onApp])
        attention.wrote()
        #expect(allowed() == [.now])
        hands.pass(6)
        #expect(allowed() == [.now, .pause])
        attention.turned()
        #expect(allowed() == [.now, .pause, .onApp])
    }

    @Test("Nothing ticks: one look at the clock at a time, few of them, and none once the hands are still")
    func noTicking() {
        hands.type(for: 600)
        #expect(hands.most == 1)
        #expect(hands.looks <= 600 / 4)
        hands.pass(10)
        let looks = hands.looks
        hands.pass(3600)
        #expect(hands.waits.isEmpty && hands.looks == looks)
    }

    @Test("Every letter is writing, wherever it is typed. Nothing else is")
    func whatCounts() throws {
        let desk = try Desk(), hands = Hands()
        let url = try desk.save(try InventedText.novel(), as: "Book")
        let session = ProjectSession(try OpenedProject.open(url, folders: desk.folders), attention: hands.attention)
        let id = try #require(session.project.sections.values.first { $0.title == "The crossing" }).id
        func isWriting(_ body: () throws -> Void) rethrows -> Bool {
            hands.attention.turned()
            try body()
            return hands.attention.state == .writing
        }
        #expect(try isWriting { try session.type("a", in: id) })
        #expect(try isWriting { try session.change("Title", run: .init(.titling, in: id, from: 0, to: 0)) { project, _ in
            try project.updateSection(id) { $0.title = "The long crossing" }
            return nil
        } })
        let scene = NoteOwner.scene(try #require(session.project.sections[id]?.scenes.first).id)
        #expect(try isWriting { try session.setNote("She is lying", of: scene, typed: (0, 12), at: nil) })
        #expect(!isWriting { session.undo() })
        #expect(try !isWriting { try session.setTarget(2000, for: .section(id)) })
        #expect(try !isWriting { try session.setLabel(session.project.labels[0].id, of: .section(id)) })
        #expect(try !isWriting { _ = try session.add(ProjectForm.named(.novel).usualSection, from: id) })
    }
}
