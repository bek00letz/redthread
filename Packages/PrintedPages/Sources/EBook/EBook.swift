import Foundation
import Packing
import PrintedPages
import ProjectModel

/// A project as an e-book in the EPUB format, version 3.3.
///
/// What is in it, the names of its chapters and how paragraphs follow each other come from the same place as for paper.
/// Letters, their size and all colours are left to the program it is read with.
package struct EBook {
    package let data: Data
    /// What the e-book doesn't show.
    package let report: PageReport

    /// - Parameter day: the format wants to know when a book was last changed. It is told the day and no more.
    package init(_ project: Project, on day: Date = .now, pictures: @escaping PictureReader) throws {
        let design = PageDesign.book(.a5)
        var report = PageReport(.eBook)
        if [.screenplayPages, .stagePlayPages].contains(ProjectForm.named(project.form).pageLayout) { report.add(.scripts) }
        let contents = BookContents(project, report: &report)

        var zip = ZipWriter()
        // First and not packed, so that a program knows what the file is from its first bytes.
        try zip.add("mimetype", Data("application/epub+zip".utf8), packed: false)
        try zip.add("META-INF/container.xml", Data(EBookPackage.container.utf8))

        var package = EBookPackage(id: project.id, title: contents.title, author: contents.author, language: project.language, day: day)
        var shared = SectionPage.Shared(report: report, pictures: EBookPictures(pictures))
        func add(_ page: String, _ entry: (name: String, depth: Int)?, _ zone: OutlineZone) throws {
            try zip.add("\(EBookPackage.folder)/\(package.add(entry, zone))", Data(page.utf8))
        }
        if contents.needsTitlePage {
            try add(SectionPage.titles(contents.title, contents.author, project.language), nil, .front)
        }
        for section in contents.sections {
            try Task.checkCancellation()
            var page = SectionPage(section, of: contents.title, design, shared)
            try page.write()
            shared = page.shared
            try add(page.document, (section.nameInContents, section.depth), section.zone)
            // One after the other, so that a book never has all of its pictures in memory twice.
            for picture in shared.pictures.takeNew() {
                try Task.checkCancellation()
                try zip.add("\(EBookPackage.folder)/\(picture.path)", picture.data, packed: false)
                package.pictures.append((picture.path, picture.type))
            }
        }
        // A project without a word is one empty page.
        if package.isEmpty { try add(SectionPage.empty(contents.title, project.language), nil, .body) }

        package.describesPictures = shared.pictures.areDescribed
        try zip.add("\(EBookPackage.folder)/book.css", Data(EBookStyle(design).sheet.utf8))
        try zip.add("\(EBookPackage.folder)/contents.xhtml", Data(package.contents.utf8))
        try zip.add("\(EBookPackage.folder)/contents.ncx", Data(package.olderContents.utf8))
        try zip.add("\(EBookPackage.folder)/book.opf", Data(package.document.utf8))
        try Task.checkCancellation()
        data = zip.finished()
        self.report = shared.report
    }
}

extension PageMaker {
    /// Saves a project as an e-book. The file is there only when it is complete, and one that was there before stays until
    /// then. Stops when the task that asked is cancelled.
    /// - Returns: what the e-book doesn't show.
    public func writeEBook(of project: Project, pictures: @escaping PictureReader, to url: URL) throws -> PageReport {
        let book = try EBook(project, pictures: pictures)
        try book.data.write(to: url, options: .atomic)
        return book.report
    }
}
