# Word files

The code is in `Packages/WordFiles`: `WordFiles` reads and writes the files, Fountain files among them ([SCRIPTS.md](SCRIPTS.md#fountain-and-final-draft)), `WordOpening` has everything about opening one that needs no window. The screens are described in [APP.md](APP.md#word-files). Rules for the app are marked **App**.

## Bringing one in

Three steps, so nothing exists before the author has seen it:

1. **Read** the file. It is only ever read, never changed.
2. **Structure:** where chapters and scenes seem to begin, each place with its reasons. The author can change any of them.
3. **Make the project** the author agreed to, with a report.

### The report

One line for each kind of thing: left out, changed or kept. Each has a count, a sentence the app can show as it is, and where each one was. Words that could not come along are in the report.

**App:** the words in the report exist nowhere else in the project. Let the author read and copy them, and keep the report until they are done with it. `Arrival` keeps it on this Mac, beside the project and not in its file.

| Left out, with its words | Changed | Kept |
|---|---|---|
| Tables, text boxes, equations | Tracked changes are accepted, with counts | Paragraphs, headings, line breaks |
| Comments, deleted text, hidden text | Endnotes become footnotes | Bold, italic, underline, strikethrough, small capitals, raised and lowered text |
| Page headers and footers, table of contents | Links inside the document and automatic fields become plain text | Quotes, and verse, letters and epigraphs from our own exports |
| Notes nothing points to | List bullets and automatic numbers go, their text stays | Footnotes, web links, languages |
| Linked pictures, which are never fetched | Highlights, colours, alignment, fonts and sizes | Pictures byte for byte, descriptions, captions |
| Drawings, charts, lettering, objects from other apps, macros (never run) | Cropped pictures come in whole | |
| The other choices of a drop-down list | A file inserted into the document becomes part of the text | The choice a drop-down list shows |
| Subject, keywords and comments of the file | | |

**The rule behind the table:** every part of the file that holds words and isn't brought over is in the report. It doesn't rest on a list of things to look for. The reader marks what it read, and `Leftovers` goes through everything else at the end: elements and attributes in the text, and every other part of the file. What it finds is "not recognised", with its words. What is only wiring has a list there, so a new kind of thing is reported until someone says otherwise.

**Left out on purpose without a line:** names of styles, fonts, bookmarks and of the people who commented, and settings.

**A file inside the document** (`w:altChunk`) is read as what it is: a Word file, rich text, a web page or plain text, three deep at most. A saved web archive is only named.

### How chapters and scenes are found

- **Heading styles** by what they are: Word's built-in name, which is English inside every file, then the outline level, then the style they are based on. Translated names from other programs come last.
- **What most of a book is written in is its text, and no title,** also when the file gives it a level of the outline. A copy made by Pages can say that of "Body", and then every paragraph was a chapter. Only a style that is called a heading is always one, and a plan of nothing but titles keeps them (`TextLevels`). The file is then read a second time without that level.
- **Words** such as "Chapter 4" or "Глава 4" when no heading styles were used, then new pages.
- **Scenes** at `***`, `#`, a drawn line and the like. If there are none, at rare blank lines. When blank lines are everywhere they are only space, and larger gaps separate scenes.
- `asksAboutBlankLines` says when the question "Do blank lines separate scenes?" is worth asking.

### Lines, empty lines and italics

- **⇧Return stays a line in its paragraph and Return makes a new paragraph, also where both look the same, because whoever writes uses the two on purpose.** That holds for Word files, Pages documents, rich text and web pages, for typing in the app, and on the way out to Word, PDF, EPUB and the clipboard.
- **An empty line is an empty line,** whether it was made with Return, with ⇧Return at the end of a paragraph or twice in a row, or holds only spaces and signs nobody can see. So two ⇧Returns in a row end the paragraph, and the empty line between counts as a blank line above (`DraftParagraph.withEmptyLinesApart`). Titles, quotes, verse, lists and footnotes keep empty lines in their middle. Plain text and files made here stay as they are.
- **Italics and bold** count however they are said: on the words, by a character style, or only by the font, such as "Helvetica Neue Light Italic" (`Typeface`). Some programs say nothing but the font. Its name is enough, so the font need not be on this Mac.

### Files that cannot be read

Each has a sentence saying what is wrong and one saying what to do: a password, a missing end, damage, another kind of file, or far too large. Limits are in `ReadingLimits`. Nothing is written to disk while reading, and nothing is ever fetched.

## Fountain files

A script as plain text becomes the same `WordManuscript` as a Word file, so everything after reading is the same. Its structure is stated by the file and never guessed. What is special about it is in [SCRIPTS.md](SCRIPTS.md#fountain-and-final-draft).

## Pages documents

What is inside a `.pages` file is Apple's own, described nowhere, and changes with Pages. Reading it ourselves could lose words without anyone noticing. So **Pages makes a Word copy, and that goes through the same reader.** `PagesDesk` in `WordOpening` has the procedure, `PagesLink` asks the real Pages with Apple events, and tests have a stand-in.

1. The document is copied to a folder of our own, from iCloud first if it is there. **Pages only ever opens that copy,** so the document can't be changed, and one the author has open is not disturbed. A password shows in the file, and is told before Pages is started.
2. Pages is started hidden if it isn't running. macOS asks the author once.
3. Pages says which words are in the text, in boxes and in shapes. Then it makes the Word copy, closes ours without saving, and is quit if it was started for this and holds nothing else.
4. **What Pages says is in the document is compared with the copy** (`WordManuscript.check`), letters and digits only. A passage that is missing goes into the report with its words.

- **There are two apps called Pages:** `com.apple.Pages`, from 2026 on, and `com.apple.iWork.Pages` before. The newest one on the Mac is asked. `InstalledPages.identifiers` and the app's entitlements have to agree, and a test compares them.
- **Pages tells no other app about comments and tracked changes.** Whether they are in the copy can't be known, and the note below the report says so. Movies and sounds are counted.
- **Every failure has its words in `PagesFailure`,** and a way out by hand where there is one.
- **Pages' dictionary names no access groups for opening and exporting,** so the sandbox needs the temporary exception, limited to these two apps. The Mac App Store often refuses it.

`App/Checks/pages-trial.sh` tries all of it with the real Pages and an invented document. It takes over the screen for a moment, so run it only when nobody minds.

**Tried with the real Pages 14.5 on 31 December 2026,** with a short document of two chapters, once with Pages closed and once with that same document open in it:

- Every sentence came across, and the document was unchanged.
- Pages may write its copy where we ask for it. No copy was left behind.
- macOS asked one question, whether the app may control Pages.
- Pages never became the app in front. It was gone again where it had been closed, and kept its document where it had been open.

**Accepted:** a window of Pages may be seen for a moment while it makes the copy.

**A version for the Mac App Store would leave Pages out:** the two Apple event rights in `App.entitlements` and in the check in `app.yml`, the document type "Pages document" and `NSAppleEventsUsageDescription` in `Info.plist`, and `PagesLink` with the way to it in `WordOpener`.

**Still open:**

- **Text boxes.** Pages wouldn't make one from a script. Someone has to make the document by hand and give it to the script.
- **Comments and tracked changes,** for the same reason.
- **A whole book:** how long it takes, and whether headings and footnotes come along.
- **Pages from 2026 on** (`com.apple.Pages`).
- **A document that is still in iCloud,** one with a password, and one from an old version.

## Pasting

`PastedText` is what arrives by pasting or dropping: the text, the files of its pictures and what stayed behind. The editor asks for it, and [APP.md](APP.md#copying-and-pasting) says what it does with it.

- **A piece of a Word file goes through the same reader** as a whole one. Nobody sees a report there, so tables, text boxes, lettering and equations come along as ordinary paragraphs, and only what is left is named.
- **Rich text** (`RichText`): macOS reads the letters. Notes, comments, boxes and pictures, which it passes over without a word, are lifted out of the file first and read one by one.
- **Web pages** (`WebPage`): read by the libxml2 that comes with macOS. Nothing is ever fetched. A picture that is only linked is named.
- **From rich text and web pages only bold and italic are kept.** The rest is how that app or page happens to look.

## Making one

Real heading styles, scene breaks, footnotes, pictures, title and author. The file names no person but the project's author, no time, no Mac and no app. The same project always gives the same bytes.

- **Never without asking:** notes, decisions and scene titles. Each has its own option, off by default.
- **Never at all:** Not placed, the pinboard and the story record, and no picture that is only there. `OnlyTheBookTests` in PrintedPages puts a word of its own into every such place and looks for it in every kind of file: paper, PDF, e-book, Word and Fountain. A new place to write something belongs in it.
- **Photos** lose hidden details such as where they were taken and whose camera it was. The picture itself is not touched ([APP.md](APP.md#copying-and-pasting)).
- Invisible bookmarks mark where sections and scenes begin. They hold no words.
- **Quotes** go out with their quotation marks as real characters, by the same rule as on the page. They have a character style of their own, "Quotation Mark", so bringing the file back in leaves them out again. Words typed beside them in Word stay. If the paragraph is no longer a quote, the marks stay too.

- **Scripts** have a style for each kind of line. A name's capitals belong to its style, so the words in the file are those that were typed. The brackets around an aside go out and come back like quotation marks. A scene that begins with its heading has no sign before it ([SCRIPTS.md](SCRIPTS.md)).

## Out and in again

Text comes back exactly, byte by byte. So do titles, parts, chapters, scenes, kinds of text, marks, links, footnotes, pictures, descriptions and captions. These do not:

- Identities, story worlds, people and places, decisions, kinds and colours, joined scenes, extra data, and the form. A Word file has no place for them.
- Scenes without text, sections with neither title nor text, and a lone empty paragraph before the first scene.
- A language is kept for all text, but it may be named on the section, the paragraph or the words. "en-US" comes back as "en", which means the same. Languages of titles are not kept.
- A heading without a level comes back at level 1, and none can be deeper than Word's nine.
- Paragraphs in captions become ordinary ones. A footnote inside a footnote joins the outer one.
- Text both raised and lowered is raised. Marks and elements this version does not know are left out, and reported.
- Holes go out in their brackets and come back as holes. That some brackets are none is not written, so they come back as holes too.
- Invisible control characters, which Word files cannot hold. Paragraph breaks in a title become line breaks.
- Picture types Word cannot show (WebP, HEIC) become PNG. Photos lose their hidden details.

If a file goes through another program in between, its bookmarks and styles may be gone. Then chapters and scenes are found as in any other file.

## How this is checked

- **Our own reader:** 2,000 random projects go out and come back in every run. The list above is also code, in `RoundTripTests`: anything else that differs is a failure. The seed is printed.
- **Nothing lost in silence:** 2,400 tangled files in which every word is different. Each word must turn up in the project or in the report. Another 1,000 files (`LeftoverTests`) are full of invented elements, attributes and parts that no program knows, for opening and for pasting.
- **Other readers:** 61 exported files are opened by Microsoft's validator for the format, by LibreOffice and by the reader in macOS. The last two must find every paragraph in order.
- **Hostile files:** cut off, locked, changed at random, over-compressed, nested without end, or pointing at the network or outside the archive.

**Really made by another program:** one file that LibreOffice saved, and files that macOS writes from TextEdit, a web page and rich text while the tests run.

**Not checked yet:** no exported file was opened in Word itself, no file made by Word or Google Docs was read, and Pages has only been tried [with one small document](#pages-documents). Try both with real ones before the first release.

macOS leaves the address of a link out of the Word files it writes, for example from TextEdit. There is nothing to bring in then, and nothing in the file to report it by.
