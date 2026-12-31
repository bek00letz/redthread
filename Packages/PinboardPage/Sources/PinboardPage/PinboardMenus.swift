import AppKit
import BoardSurface
import ProjectEditor
import ProjectModel
import ProjectSession
import Quartz
import UniformTypeIdentifiers

// The menus of the pinboard, and the small panels they open.
extension PinboardController {
    public func board(_ board: BoardView, menuFor picked: Set<BoardID>, at place: CGPoint) -> NSMenu? {
        let menu = NSMenu()
        menuPlace = place
        if picked.isEmpty { menu.items = groundItems(place) } else if picked.count == 1, let thread = picked.first.flatMap(thread) { menu.items = items(for: thread) } else {
            menu.items = items(for: desk.pins.filter { picked.contains(name($0.id)) }, picked)
        }
        return menu.items.isEmpty ? nil : menu
    }

    func groundItems(_ place: CGPoint) -> [NSMenuItem] {
        var items: [NSMenuItem] = []
        if desk.session.isEditable {
            let paste = NSMenuItem.doing("Paste") { [weak self] in self?.take(.general, at: place) }
            if !desk.reader.canRead(.general) { paste.action = nil }
            // AppKit puts the author's devices in the place of this one.
            let device = NSMenuItem(title: "Import from iPhone or iPad", action: nil, keyEquivalent: "")
            device.identifier = NSMenuItem.importFromDeviceIdentifier
            items = [
                .doing("New note") { [weak self] in self?.beginNote(at: place) }, paste,
                .doing("Choose a file…") { [weak self] in self?.chooseFile(at: place) }, device,
            ]
        }
        guard desk.hasPins else { return items }
        if !items.isEmpty { items.append(.separator()) }
        return items + [
            .doing("Show everything") { [weak self] in self?.board.zoomToFit(nil) }, .doing("Actual size") { [weak self] in self?.board.zoomToActualSize(nil) },
        ]
    }

    func items(for thread: PinThread) -> [NSMenuItem] {
        guard desk.session.isEditable else { return [] }
        return [
            .doing(thread.label.isEmpty ? "Add a few words…" : "Change the words…") { [weak self] in self?.changeWords(of: thread) }, .separator(),
            .doing("Remove thread") { [weak self] in self?.attempt { try self?.desk.session.takeOffBoard([], threads: [thread.id]) } },
        ]
    }

    func items(for pins: [Pin], _ picked: Set<BoardID>) -> [NSMenuItem] {
        guard let first = pins.first else { return [] }
        let ids = Set(pins.map(\.id)), isEditable = desk.session.isEditable
        var items: [NSMenuItem] = []
        if pins.count == 1, let title = openTitle(first) { items.append(.doing(title) { [weak self] in self?.open(first) }) }
        guard isEditable else { return items }
        // A card is somebody. It belongs to nobody.
        if !pins.contains(where: { if case .card = $0.shows { true } else { false } }) {
            items.append(.doing("Belongs to…") { [weak self] in self?.chooseOwner(of: ids) })
        }
        if pins.count == 1 {
            let session = desk.session
            switch first.shows {
            case .pdf(let asset, let page, let name):
                let count = pictures.pages(asset) ?? page
                func turn(_ title: String, _ to: Int) -> NSMenuItem {
                    let item = NSMenuItem.doing(title) { [weak self] in self?.attempt { try session.updatePin(first.id) { $0.shows = .pdf(asset, page: to, name: name) } } }
                    if to < 1 || to > count { item.action = nil }
                    return item
                }
                if count > 1 { items += [.separator(), turn("Next page", page + 1), turn("Previous page", page - 1)] }
                items.append(.doing("Name…") { [weak self] in self?.changeName(of: first) })
            case .picture, .link: items.append(.doing("Name…") { [weak self] in self?.changeName(of: first) })
            case .clipping: items.append(.doing("Where it is from…") { [weak self] in self?.changeName(of: first) })
            case .note, .card, .unknown: break
            }
            if face(of: first).sizing != nil {
                func size(_ title: String, _ key: String, larger: Bool) -> NSMenuItem {
                    let item = NSMenuItem.doing(title) { [weak self] in self?.board.resizePicked(larger: larger) }
                    item.keyEquivalent = key
                    item.keyEquivalentModifierMask = []
                    return item
                }
                items += [.separator(), size("Make larger", "+", larger: true), size("Make smaller", "-", larger: false), .separator()]
            }
            if board(board, mayTie: name(first.id), to: nil), desk.pins.count > 1 {
                let tie = NSMenuItem.doing("Tie a thread") { [weak self] in self?.board.startThread(nil) }
                tie.keyEquivalent = "t"
                tie.keyEquivalentModifierMask = []
                items.append(tie)
            }
        }
        if ids != Set(desk.pins.suffix(ids.count).map(\.id)) {
            items.append(.doing("Bring to front") { [weak self] in self?.attempt { try self?.desk.session.bringPinsToFront(ids) } })
        }
        if !items.isEmpty { items.append(.separator()) }
        return items + [.doing("Take off the pinboard") { [weak self] in self.map { $0.board($0.board, asksToRemove: picked) } }]
    }

    private func openTitle(_ pin: Pin) -> String? {
        switch pin.shows {
        case .note: desk.session.isEditable ? "Write" : nil
        case .clipping: "Read"
        case .link: "Open in the browser"
        case .picture, .pdf: "Show large"
        case .card:
            switch subject(of: pin)?.form {
            case .item?: "Open the card"
            case .scene?: "Go to the scene"
            case .section?: "Go to the chapter"
            default: nil
            }
        case .unknown: nil
        }
    }

    // MARK: Files

    private func chooseFile(at place: CGPoint) {
        guard let window = view.window else { return }
        let choose = NSOpenPanel()
        choose.allowedContentTypes = IncomingReader.fileTypes
        choose.allowsMultipleSelection = true
        choose.prompt = "Pin"
        choose.beginSheetModal(for: window) { [weak self] answer in
            guard answer == .OK else { return }
            self?.pin(choose.urls.compactMap(IncomingReader.read), at: place)
        }
    }

    func showLarge(_ pin: Pin) {
        guard let asset = pin.shows.asset, let data = try? desk.session.packageOfPictures.picture(asset) else { return NSSound.beep() }
        large.show(data, named: PinFace.label(pin.shows), asset) { [weak self] in
            guard let self, let window = view.window, let rect = board.place(of: name(pin.id)) else { return .zero }
            return window.convertToScreen(board.convert(rect, to: nil))
        }
    }

    // AppKit asks for this on the main thread, and only doesn't say so.
    public override func acceptsPreviewPanelControl(_ panel: QLPreviewPanel!) -> Bool { MainActor.assumeIsolated { large.hasSomething } }
    public override func beginPreviewPanelControl(_ panel: QLPreviewPanel!) { MainActor.assumeIsolated { large.begin(panel) } }
    public override func endPreviewPanelControl(_ panel: QLPreviewPanel!) { MainActor.assumeIsolated { large.end(panel) } }

    // MARK: Small panels

    /// It hangs from what it is about. When it closes, `KeyboardDesk` gives the keyboard back to the board. Nobody does it
    /// here: a field also ends when the author clicks elsewhere, and by then they may be typing there.
    private func open(_ content: NSViewController, from id: BoardID) {
        guard let rect = board.place(of: id)?.intersection(board.bounds), !rect.isNull else { return }
        panel.open(content, .beside(rect, of: board, .maxY))
    }

    func changeWords(of thread: PinThread) {
        guard desk.session.isEditable else { return }
        let session = desk.session
        open(WordsField("A few words", thread.label.string, hint: "Such as “paid for it”") { [weak self] words in
            self?.panel.close()
            if let words, words != thread.label.string { self?.attempt { try session.labelThread(thread.id, words) } }
        }, from: BoardID(thread.id.uuid))
    }

    /// What a pin is called, or where its words are from.
    func changeName(of pin: Pin) {
        let session = desk.session, (title, hint, old): (String, String, ExactString)
        switch pin.shows {
        case .picture(_, let name), .pdf(_, _, let name): (title, hint, old) = ("Name", "What can be seen on it", name)
        case .link(_, let name): (title, hint, old) = ("Name", "What it leads to", name)
        case .clipping(_, let source): (title, hint, old) = ("Where it is from", "Such as a book or a website", source)
        case .note, .card, .unknown: return
        }
        open(WordsField(title, old.string, hint: hint) { [weak self] words in
            self?.panel.close()
            if let words, words != old.string {
                self?.attempt {
                    try session.updatePin(pin.id) { pin in
                        let new = ExactString(words)
                        switch pin.shows {
                        case .picture(let asset, _): pin.shows = .picture(asset, name: new)
                        case .pdf(let asset, let page, _): pin.shows = .pdf(asset, page: page, name: new)
                        case .link(let address, _): pin.shows = .link(address: address, title: new)
                        case .clipping(let text, _): pin.shows = .clipping(text, source: new)
                        case .note, .card, .unknown: break
                        }
                    }
                }
            }
        }, from: name(pin.id))
    }

    func readClipping(_ pin: Pin) {
        guard case .clipping(let words, let source) = pin.shows else { return NSSound.beep() }
        open(ReadingPage(words.string, source.string), from: name(pin.id))
    }

    func chooseOwner(of ids: Set<PinID>) {
        guard let first = desk.pins.last(where: { ids.contains($0.id) }), let guide = desk.guide else { return }
        let owners = desk.owners(of: ids)
        let page = OwnerPage(guide.choices, chosen: owners) { [weak self] subject in
            self?.panel.close()
            if let subject { self?.attempt { owners.contains(subject) ? try self?.desk.take(ids, from: subject) : try self?.desk.give(ids, to: subject) } }
        }
        open(page, from: name(first.id))
    }
}
