# Pages

How a project becomes pages for paper, a PDF and the screen, and how it becomes an e-book. The code is in `Packages/PrintedPages`. Reading them on the screen is in `Packages/ReadingPages`, see [APP.md](APP.md#reading-as-pages). `PrintedPages` has no interface and needs nothing beyond what macOS brings. How pages look was decided in [DESIGN.md](DESIGN.md#pages-on-paper). Rules for the app are marked **App**.

## One layout

`PageMaker.shared` makes the pages of a project and writes them as a PDF, `PageDrawing` draws one, and `BookPrinting` prints them. Paper, PDF and screen draw the same pages, so what is seen is what is printed.

- **A design is data:** size, margins, font, first lines set in or gaps, even or ragged edges, signs between scenes. `PageDesign.manuscript` and `.book` are the two for prose, `.screenplay` and `.stagePlay` those for scripts. How script pages look is in [SCRIPTS.md](SCRIPTS.md#pages).
- **What goes on a page follows Word files:** the same order, the same scenes left out because nothing is written in them, the same marks around quotes. Nothing from Not placed or the pinboard, no notes, labels or scene titles (`OnlyTheBookTests`, see [WORD.md](WORD.md#making-one)).
- **Every line knows its paragraph and the place in it,** so a click on a page can lead to the text. `BookPlace.swift` has the way there and back: the page of a place in the text, and the word at a point of a page. `BookSource` is everything that decides what pages show, for whoever keeps some and asks whether they are still right.
- **`PageMaker` works on a thread of its own, one book after the other.** Asking for a font can wait for another program of macOS. With several books at once on the threads Swift shares between tasks, all of them waited and nothing went on, which the first tests ran into. Both kinds of work stop when their task is cancelled. A PDF is only there once it is complete.
- **App:** `report` has a sentence for everything the pages don't show. `losses` has only what is missing; the print window says it above the button, before any paper is used.
- **The line above a title** comes from `SectionRole.lineAboveTitle`, for paper and for the writing page. Footnotes are counted through the whole book in both.

## The choice, and printing

`PageChoice` is all the author can choose: manuscript or book pages, and the size. In a script the form decides the kind of page, so only the paper is left to choose. It is kept in the project (`pages`, see [FORMAT.md](FORMAT.md#pages)). `PageChoiceView` asks for it, in the window that saves a PDF and in the one that prints.

- **When printing, a manuscript fills the paper chosen in macOS's part of the window,** so there is no question about its size. The row for it comes last and keeps its room, so nothing moves when the choice changes. A book page keeps its size and stands in the middle of the sheet.
- **The preview follows the choice** once the new pages are laid out in the background. If Print is pressed before that, they are laid out first: what is printed is what was chosen.
- **`File > Print…` (⌘P) and `File > Export > PDF…`** are in `PageCommands.swift`. The question about holes comes before both. What was chosen is kept in the project, as a change that can be undone, and only if it is another choice than before.
- **The author can write on.** Pages are laid out and written by `PageMaker`. For paper, macOS asks for them on a thread of its own (`canSpawnSeparateThread`), so `SheetsView` can't need the main one. After a second the bar above the page says what is going on, with Cancel, and the File menu has "Stop printing" for as long. If something is missing or went wrong, the bar says so, and no window comes over the page.
- **A PDF is made in a folder of the app** and put in place in one piece, the way a Word file is. Until then, and if it fails or is stopped, a file that was there before stays.
- **Rehearsals print into a file.** `BookPrinting.print(on:into:)` shows no window then, so no test can reach a printer.
- The app has the right to print (`com.apple.security.print`), which every sandboxed app has to ask for.

## E-books

`File > Export > EPUB…` saves the project as an e-book (EPUB 3). The code is the target `EBook`.

- **One source of rules.** `BookContents` says what is in a book, in which order, and what stands above each title. `ParagraphRules` says whether a first line is set in and how much room is above it. Pages and e-books both ask them, and `EBookStyle` works out its style sheet from `PageDesign.book`.
- **The reader decides** about the font, the size, the edges and the colours, so the style sheet names none of them. Lengths go with the letters or the width.
- **Footnotes** are links there and back, marked so that a reader can open them in place. One inside another works too.
- **Contents** come in the form of version 3 and once more in that of version 2. Something without a name, such as a dedication, isn't listed.
- **The identifier** is that of the project, so every edition is known as the same book. The format demands to know when a book was last changed and gets the day. Nothing else in the file is about the author's Mac.
- **Pictures** are drawn anew, upright, on white and at most 2400 dots long, as JPEG or PNG.
- **Links** to plain web and mail addresses work. Others are only words, and `report` says so.
- **Checked twice:** the tests open the file and compare every word, and on GitHub the W3C's `epubcheck` reads some 60 invented books (`packages.yml`).
- **There is no cover.** The project has no place for one. It would need a picture in the format that is marked as the cover, a way to choose it, and two lines in the e-book.

## Pictures

- `PictureReader` reads one from the project, once for its size when pages are laid out and again for each page that is drawn. A long book never has all of them in memory.
- **In the text** a picture stands between its paragraphs, as large as it says it is (144 dots to an inch if it says nothing), and at most as wide as the text and three quarters as high. Its caption is always on the same page. One right under a title is made to fit there.
- **An ornament** stays small. **With a page to itself** a picture fills the text area of the page after the one it belongs to, and the text goes on without a gap. The app has no way to choose that yet, only the format.
- Drawn with 360 dots to an inch at most. A photo is packed anew, so a PDF doesn't say where or when it was taken.
- A PDF knows what is a title, a paragraph, a footnote or a picture, with the author's description of it, for whoever has it read aloud.
- Not shown, and said: a picture whose file is missing, damaged or removed, and one inside a footnote.
- **A note, a caption and whatever is inside them** speak the language of what is right around them, unless they name their own. Hyphens, capitals and quotation marks follow it, as in Word files and e-books.

## Front and back matter

- **A title page, a dedication, a motto and the name of a part without text** have only their few words on them, a third of the way down. In a book nothing else is on such a page, no number either, and its back stays empty. So does the page before the first chapter, if that would begin on the left.
- **The source of a motto stands apart where the project knows it:** half a line below, at the other edge. That is an ordinary paragraph below words that were made a motto, a quote or a verse, which is what Return gives after a motto. If every line is ordinary text, nobody knows which one is the source, and all are set alike. `ParagraphRules` decides, for pages and e-books.
- Everything else, such as a foreword or thanks, looks like a chapter, with the line above its title as on the writing page.
- A manuscript leaves no sheet empty and numbers every one but the title page.

## Lines and pages

A paragraph is broken as a whole: each possible set of lines has a cost, and the lowest wins. Loose or tight spaces cost most, then words broken in two lines running, a last line of one short word, a broken word before the last line, and broken names. A lone last word stays where the only cure is wide spaces.

Words are broken by the rules of their own language, where macOS has them. Japanese, Chinese and Turkish have none there.

**A speech in a script** is a name and what belongs to it. `Composer` prepares the lines that would stand at the foot and the head of a page if it broke there, and `Paginator` uses them only where it does.

No page begins with the last line of a paragraph or ends with the first one of the next. A heading stays with its text. A footnote begins on the page of its number, and a long one goes on over the next pages.

## The same on every Mac

- The same project and design give the same pages each time. Tests pin lines and pages, with the font and its version named.
- `font` says which font and version the pages were set in.
- **If a font is missing,** the next one of the design stands in, and the report says so: pages may end elsewhere. Letters the font lacks, such as Japanese ones, come from named fonts and not from what the Mac's languages suggest.
- **What this can't promise:** the fonts and the rules for breaking words belong to macOS. A new version of either can move a line. Only a font inside the app would rule out the first.

## Not yet

Scene numbers of scripts, printed contents, the cover of an e-book.
