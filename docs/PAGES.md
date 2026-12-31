# Pages

How a project becomes pages for paper, a PDF and later the Pages view. The code is in `Packages/PrintedPages`. It has no interface and needs nothing beyond what macOS brings. How pages look was decided in [DESIGN.md](DESIGN.md#pages-on-paper). Rules for the app are marked **App**.

## One layout

`PageMaker.shared` makes the pages of a project and writes them as a PDF, `PageDrawing` draws one, and `BookPrinting` prints them. Paper, PDF and screen draw the same pages, so what is seen is what is printed.

- **A design is data:** size, margins, font, first lines set in or gaps, even or ragged edges, signs between scenes. `PageDesign.manuscript` and `.book` are the two there are.
- **What goes on a page follows Word files:** the same order, the same scenes left out because nothing is written in them, the same marks around quotes. Nothing from Not placed, no notes, labels or scene titles.
- **Every line knows its paragraph and the place in it,** so a click on a page can lead to the text.
- **`PageMaker` works on a thread of its own, one book after the other.** Asking for a font can wait for another program of macOS. With several books at once on the threads Swift shares between tasks, all of them waited and nothing went on, which the first tests ran into. Both kinds of work stop when their task is cancelled. A PDF is only there once it is complete.
- **App:** `report` has a sentence for everything the pages don't show. `losses` has only what is missing; the print window says it above the button, before any paper is used.
- **The line above a title** comes from `SectionRole.lineAboveTitle`, for paper and for the writing page. Footnotes are counted through the whole book in both.

## The choice, and printing

`PageChoice` is all the author can choose: manuscript or book pages, and the size. It is kept in the project (`pages`, see [FORMAT.md](FORMAT.md#pages)). `PageChoiceView` asks for it, in the window that saves a PDF and in the one that prints.

- **When printing, a manuscript fills the paper chosen in macOS's part of the window.** Asking for its size a second time would only raise the question which of the two counts. A book page keeps its size and stands in the middle of the sheet.
- **The preview follows the choice** once the new pages are laid out in the background. If Print is pressed before that, they are laid out first: what is printed is what was chosen.
- **App:** not connected yet. `File > Print…` runs `BookPrinting.operation()` on the window, `File > Export > PDF…` puts a `PageChoiceView` into the save panel. Both go through `afterHoles`, and `PageChoice.save` keeps what was chosen, as a change that can be undone.

## Lines and pages

A paragraph is broken as a whole: each possible set of lines has a cost, and the lowest wins. Loose or tight spaces cost most, then words broken in two lines running, a last line of one short word, a broken word before the last line, and broken names. A lone last word stays where the only cure is wide spaces.

Words are broken by the rules of their own language, where macOS has them. Japanese, Chinese and Turkish have none there.

No page begins with the last line of a paragraph or ends with the first one of the next. A heading stays with its text. A footnote begins on the page of its number, and a long one goes on over the next pages.

## The same on every Mac

- The same project and design give the same pages each time. Tests pin lines and pages, with the font and its version named.
- `font` says which font and version the pages were set in.
- **If a font is missing,** the next one of the design stands in, and the report says so: pages may end elsewhere. Letters the font lacks, such as Japanese ones, come from named fonts and not from what the Mac's languages suggest.
- **What this can't promise:** the fonts and the rules for breaking words belong to macOS. A new version of either can move a line. Only a font inside the app would rule out the first.

## Not yet

Pictures (reported, their captions are there), the page layout of scripts (reported), printed contents, EPUB.
