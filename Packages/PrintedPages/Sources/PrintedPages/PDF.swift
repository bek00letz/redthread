import CoreGraphics
import Foundation

extension PrintedPages {
    /// Writes the pages as a PDF. The file is there only when it is complete. Stops when its task is cancelled.
    package func writePDF(to url: URL) throws {
        let files = FileManager.default
        let folder = try files.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: url, create: true)
        defer { try? files.removeItem(at: folder) }
        let draft = folder.appending(path: "pages.pdf")
        try write(to: draft)
        // Core Graphics doesn't say when a disk is full.
        guard let made = CGPDFDocument(draft as CFURL), made.numberOfPages == max(1, pages.count) else { throw CocoaError(.fileWriteOutOfSpace) }
        if files.fileExists(atPath: url.path) { _ = try files.replaceItemAt(url, withItemAt: draft) } else { try files.moveItem(at: draft, to: url) }
    }

    private func write(to url: URL) throws {
        var box = CGRect(x: 0, y: 0, width: design.size.width, height: design.size.height), about: [CFString: Any] = [:]
        if !title.isEmpty { about[kCGPDFContextTitle] = title }
        if !author.isEmpty { about[kCGPDFContextAuthor] = author }
        guard let context = CGContext(url as CFURL, mediaBox: &box, about as CFDictionary) else { throw CocoaError(.fileWriteUnknown) }
        defer { context.closePDF() }
        let drawing = PageDrawing(self)
        for page in pages {
            try Task.checkCancellation()
            autoreleasepool {
                context.beginPDFPage(nil)
                drawing.draw(page, in: context)
                context.endPDFPage()
            }
        }
        if pages.isEmpty {
            // A project without a word is one empty sheet.
            context.beginPDFPage(nil)
            context.endPDFPage()
        }
        let entries = Self.contents(chapters[...])
        if entries.count > 1 { CGPDFContextSetOutline(context, [kCGPDFOutlineChildren: entries] as CFDictionary) }
    }

    /// The chapters, for the side of the window that shows a PDF.
    private static func contents(_ chapters: ArraySlice<Chapter>) -> [[CFString: Any]] {
        var result: [[CFString: Any]] = [], rest = chapters
        while let first = rest.popFirst() {
            let inside = rest.prefix { $0.depth > first.depth }
            rest = rest.dropFirst(inside.count)
            var entry: [CFString: Any] = [kCGPDFOutlineTitle: first.name.isEmpty ? "–" : first.name, kCGPDFOutlineDestination: first.page + 1]
            if !inside.isEmpty { entry[kCGPDFOutlineChildren] = contents(inside) }
            result.append(entry)
        }
        return result
    }
}
