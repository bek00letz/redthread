# Pages

How a project becomes pages for paper, a PDF and later the Pages view. The code is in `Packages/PrintedPages`. It has no interface and needs nothing beyond what macOS brings. How pages look was decided in [DESIGN.md](DESIGN.md#pages-on-paper). Rules for the app are marked **App**.

## One layout

`PrintedPages(project, design:)` makes the pages, `PageDrawing` draws one, and `writePDF(to:)` writes all of them. Paper, PDF and screen draw the same pages, so what is seen is what is printed.

- **A design is data:** size, margins, font, first lines set in or gaps, even or ragged edges, signs between scenes. `PageDesign.manuscript` and `.book` are the two there are.
- **What goes on a page follows Word files:** the same order, the same scenes left out because nothing is written in them, the same marks around quotes. Nothing from Not placed, no notes, labels or scene titles.
- **Every line knows its paragraph and the place in it,** so a click on a page can lead to the text.
- **App:** lay out and write away from the main thread. Both stop when their task is cancelled. A PDF is only there once it is complete.
- **App:** `report` has a sentence for everything the pages don't show. Ask before printing or saving if `hasLosses`.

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
