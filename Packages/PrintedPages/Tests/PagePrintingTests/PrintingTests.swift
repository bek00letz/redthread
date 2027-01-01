import AppKit
import Foundation
import PDFKit
import PrintedPages
import ProjectModel
import Testing
@testable import PagePrinting

/// Nothing here opens a window or reaches a printer: the sheets go into a file.
@MainActor @Suite struct PrintingTests {
    private func book(_ chapters: Int = 3) throws -> Project {
        var ids = IdentityMaker(), project = Project(id: ids.make(), title: "The salt road", author: "A. Writer")
        for number in 1...chapters {
            let id = try project.addSection(role: .chapter, title: ExactString("Night \(number)"), ids: &ids)
            try project.type(String(repeating: "Nobody was waiting at the other end. ", count: 80), replacing: 0..<0, in: id, ids: &ids)
        }
        return project
    }

    private let none: PictureReader = { _ in throw CocoaError(.fileNoSuchFile) }

    private func settings(_ url: URL) -> NSPrintInfo {
        let info = NSPrintInfo(dictionary: [.jobDisposition: NSPrintInfo.JobDisposition.save, .jobSavingURL: url])
        info.paperSize = NSSize(width: 595.28, height: 841.89)
        return info
    }

    private func printed(_ printing: BookPrinting, _ url: URL) throws -> PDFDocument {
        let operation = printing.operation()
        (operation.showsPrintPanel, operation.showsProgressPanel, operation.canSpawnSeparateThread) = (false, false, false)
        #expect(operation.run())
        return try #require(PDFDocument(url: url))
    }

    // MARK: The choice

    @Test func theUsualFollowsTheRegion() throws {
        let project = try book(), german = Locale(identifier: "de_DE"), american = Locale(identifier: "en_US")
        #expect(PageChoice(project, in: german) == PageChoice(.manuscript, .a4) && PageChoice(project, in: american) == PageChoice(.manuscript, .letter))
        #expect(PageChoice(.book, in: german).size == .a5 && PageChoice(.book, in: american).size == .digest)
        // A size of the other kind and what nobody knows are no choice.
        #expect(PageChoice(.book, .a4, in: german).size == .a5 && PageChoice("scroll", "b7", in: american) == PageChoice(.manuscript, .letter))
    }

    @Test func aChoiceIsKeptInTheProject() throws {
        var project = try book()
        PageChoice(.book, .digest).save(in: &project)
        #expect(PageChoice(project, in: Locale(identifier: "de_DE")) == PageChoice(.book, .digest))
        PageChoice(.manuscript, .a4).save(in: &project)
        #expect(PageChoice(project, in: Locale(identifier: "en_US")) == PageChoice(.manuscript, .a4))
    }

    @Test func theFormAsksForNothingElse() {
        let german = Locale(identifier: "de_DE"), form = PageChoiceView(PageChoice(.manuscript, .letter), .saving, in: german)
        var told: [PageChoice] = []
        form.onChange = { told.append($0) }
        #expect(form.shown == ["Manuscript", "Double spaced, with author, title and number on every page.", "US Letter"])
        let size = form.fittingSize
        form.pick("Book pages")
        form.pick("5.5 × 8.5 in")
        form.pick("Manuscript")
        #expect(form.choice == PageChoice(.manuscript, .letter), "What was chosen before comes back")
        form.pick("Book pages")
        #expect(form.choice == PageChoice(.book, .digest))
        #expect(told.count == 4)
        #expect(form.fittingSize == size, "Nothing moves in the window around it")

        // The usual size of the region isn't another choice.
        let american = PageChoiceView(PageChoice(.manuscript, .letter), .saving, in: Locale(identifier: "en_US"))
        american.pick("Book pages")
        #expect(american.choice == PageChoice(.book, .digest))

        let printing = PageChoiceView(PageChoice(.manuscript, .a4), .printing, in: german)
        #expect(printing.shown.count == 2, "The paper is chosen above")
        let room = printing.fittingSize
        printing.pick("Book pages")
        #expect(printing.shown.count == 3 && printing.fittingSize == room)
        printing.missing = "One picture isn’t shown."
        #expect(printing.shown[1].hasSuffix("\nOne picture isn’t shown."))
        #expect(printing.frame.size == printing.fittingSize && printing.frame.height > form.frame.height)
    }

    @Test func aScriptAsksOnlyForItsPaper() {
        let form = PageChoiceView(PageChoice(.manuscript, .a4, script: .screenplayPages), .saving)
        #expect(form.shown == ["The usual pages of a screenplay, about a minute each.", "A4"])
        form.pick("US Letter")
        #expect(form.choice == PageChoice(.manuscript, .letter, script: .screenplayPages))
        #expect(PageChoiceView(form.choice, .printing).shown.count == 1, "The paper is chosen above")
    }

    /// Paper that is no paper for a script takes the whole page, a little smaller.
    @Test func aScriptIsPrintedOnAnyPaper() async throws {
        var project = try book(1)
        project.form = .screenplay
        for (paper, isFilled) in [(PageDesign.Size.a4, true), (.letter, true), (.a5, false)] {
            let info = NSPrintInfo()
            info.paperSize = NSSize(width: paper.width, height: paper.height)
            let design = PageChoice(project, in: Locale(identifier: "en_GB")).design(on: info.paper)
            #expect(design.size == (isFilled ? info.paper : .a4) && design.textWidth == 432)
        }
        let url = FileManager.default.temporaryDirectory.appending(path: "script-\(UUID().uuidString).pdf")
        let printing = try await BookPrinting(project, pictures: none, settings: settings(url), in: Locale(identifier: "en_GB"))
        let sheets = try printed(printing, url)
        #expect(sheets.pageCount > 1 && sheets.string?.contains("2.") == true)
    }

    // MARK: Sheets

    @Test func aManuscriptFillsThePaper() async throws {
        let url = FileManager.default.temporaryDirectory.appending(path: "\(UUID()).pdf")
        defer { try? FileManager.default.removeItem(at: url) }
        let project = try book(), printing = try await BookPrinting(project, pictures: none, settings: settings(url), in: Locale(identifier: "de_DE"))
        let file = try printed(printing, url), pages = try await PageMaker.shared.pages(of: project, design: PageChoice(.manuscript, .a4).design, pictures: none)
        #expect(file.pageCount == pages.pages.count && file.pageCount > 4)
        for (index, page) in pages.pages.enumerated() {
            let sheet = try #require(file.page(at: index)), box = sheet.bounds(for: .mediaBox)
            #expect(abs(box.width - 595.28) < 1 && abs(box.height - 841.89) < 1)
            let words = (sheet.string ?? "").filter { !$0.isWhitespace }
            for line in pages.words(on: page).split(separator: "\n") { #expect(words.contains(line.filter { !$0.isWhitespace }), "page \(index + 1)") }
        }
    }

    /// Every page is where it is in the PDF, in the middle of its sheet, left and right ones alike. No printer prints to the
    /// edge of its paper, and the strip it leaves differs from one to the next: that must not move anything.
    @Test(arguments: [PageChoice(.manuscript, .a4), PageChoice(.book, .a5), PageChoice(.book, .digest)])
    func aPageStandsInTheMiddleOfItsSheet(_ choice: PageChoice) async throws {
        let url = FileManager.default.temporaryDirectory.appending(path: "\(UUID()).pdf"), alone = url.appendingPathExtension("pdf")
        defer { for made in [url, alone] { try? FileManager.default.removeItem(at: made) } }
        var project = try book()
        choice.save(in: &project)
        try await PageMaker.shared.write(PageMaker.shared.pages(of: project, design: choice.design, pictures: none), to: alone)
        let file = try printed(try await BookPrinting(project, pictures: none, settings: settings(url)), url), pages = try #require(PDFDocument(url: alone))
        #expect(file.pageCount == pages.pageCount && file.pageCount > 4)
        func words(_ page: PDFPage) throws -> NSRect { try #require(page.selection(for: page.bounds(for: .mediaBox))).bounds(for: page) }
        for index in 0..<file.pageCount {
            let sheet = try #require(file.page(at: index)), page = try #require(pages.page(at: index)), size = choice.design.size
            #expect(abs(sheet.bounds(for: .mediaBox).width - 595.28) < 1)
            // The page behind the title is empty.
            if (page.string ?? "").isEmpty, (sheet.string ?? "").isEmpty { continue }
            let there = try words(page).offsetBy(dx: (595.28 - size.width) / 2, dy: (841.89 - size.height) / 2), here = try words(sheet)
            #expect(abs(here.minX - there.minX) < 0.5 && abs(here.minY - there.minY) < 0.5 && abs(here.maxX - there.maxX) < 0.5 && abs(here.maxY - there.maxY) < 0.5, "page \(index + 1): \(here), not \(there)")
        }
    }

    /// Whoever chooses something and presses Print at once gets what they chose.
    @Test func whatIsPrintedIsWhatWasChosen() async throws {
        let url = FileManager.default.temporaryDirectory.appending(path: "\(UUID()).pdf")
        defer { try? FileManager.default.removeItem(at: url) }
        let project = try book(), printing = try await BookPrinting(project, pictures: none, settings: settings(url), in: Locale(identifier: "de_DE"))
        #expect(printing.choices.localizedSummaryItems().count == 1)
        printing.choices.form.pick("Book pages")
        let file = try printed(printing, url), pages = try await PageMaker.shared.pages(of: project, design: PageChoice(.book, .a5).design, pictures: none)
        #expect(file.pageCount == pages.pages.count && printing.choice == PageChoice(.book, .a5))
        #expect(printing.choices.localizedSummaryItems().count == 2)
    }

    @Test func thePreviewFollowsTheChoice() async throws {
        let url = FileManager.default.temporaryDirectory.appending(path: "\(UUID()).pdf")
        let printing = try await BookPrinting(book(), pictures: none, settings: settings(url), in: Locale(identifier: "de_DE"))
        #expect(printing.choices.keyPathsForValuesAffectingPreview() == ["preview"] && printing.choices.preview == 0)
        printing.choices.form.pick("Book pages")
        for _ in 0..<500 where printing.choices.preview == 0 { try await Task.sleep(for: .milliseconds(10)) }
        #expect(printing.choices.preview == 1)
    }

    /// Nothing is left behind that looks like a whole book.
    @Test func printingCanBeStopped() async throws {
        let url = FileManager.default.temporaryDirectory.appending(path: "\(UUID()).pdf")
        let printing = try await BookPrinting(book(), pictures: none, settings: settings(url)), operation = printing.operation()
        (operation.showsPrintPanel, operation.canSpawnSeparateThread) = (false, false)
        printing.stop()
        #expect(!operation.run())
        #expect(!FileManager.default.fileExists(atPath: url.path))
    }

    /// Without a window, because that is all these tests may do: AppKit draws on a thread of its own only for one.
    @Test func pagesCanBeDrawnAwayFromTheMainThread() async throws {
        let url = FileManager.default.temporaryDirectory.appending(path: "\(UUID()).pdf")
        defer { try? FileManager.default.removeItem(at: url) }
        let printing = try await BookPrinting(book(), pictures: none, settings: settings(url)), operation = printing.operation()
        operation.showsPrintPanel = false
        nonisolated(unsafe) let view = operation.view!, sheet = view.rectForPage(1)
        let hasInk = await Task.detached {
            var pixels = [UInt8](repeating: 255, count: 595 * 842 * 4)
            pixels.withUnsafeMutableBytes { bytes in
                let context = CGContext(
                    data: bytes.baseAddress, width: 595, height: 842, bitsPerComponent: 8, bytesPerRow: 595 * 4,
                    space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
                )!
                context.translateBy(x: 0, y: -sheet.minY)
                NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
                (view as? SheetsView)?.draw(sheet)
                NSGraphicsContext.current = nil
            }
            return pixels.contains { $0 < 100 }
        }.value
        #expect(hasInk)
    }

    @Test func theAuthorsOwnSettingsStayAsTheyAre() async throws {
        let url = FileManager.default.temporaryDirectory.appending(path: "\(UUID()).pdf"), mine = settings(url)
        mine.leftMargin = 30
        _ = try await BookPrinting(book(), pictures: none, settings: mine)
        #expect(mine.leftMargin == 30)
    }
}
