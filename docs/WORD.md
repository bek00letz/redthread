# Word files

The code is in `Packages/WordFiles`: `WordFiles` reads and writes the files, `WordOpening` has everything about opening one that needs no window. The screens are described in [APP.md](APP.md#word-files). Rules for the app are marked **App**.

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
| Drawings, charts, objects from other apps, macros (never run) | Cropped pictures come in whole | |

Anything the reader does not recognise is reported too, with any words in it.

### How chapters and scenes are found

- **Heading styles** by what they are: Word's built-in name, which is English inside every file, then the outline level, then the style they are based on. Translated names from other programs come last.
- **Words** such as "Chapter 4" or "Глава 4" when no heading styles were used, then new pages.
- **Scenes** at `***`, `#`, a drawn line and the like. If there are none, at rare blank lines. When blank lines are everywhere they are only space, and larger gaps separate scenes.
- `asksAboutBlankLines` says when the question "Do blank lines separate scenes?" is worth asking.

### Files that cannot be read

Each has a sentence saying what is wrong and one saying what to do: a password, a missing end, damage, another kind of file, or far too large. Limits are in `ReadingLimits`. Nothing is written to disk while reading, and nothing is ever fetched.

## Making one

Real heading styles, scene breaks, footnotes, pictures, title and author. The file names no person but the project's author, no time, no Mac and no app. The same project always gives the same bytes.

- **Never without asking:** notes, decisions and scene titles. Each has its own option, off by default.
- **Never at all:** Not placed, and the story record.
- **Photos** lose hidden details such as where they were taken. The picture itself is not touched.
- Invisible bookmarks mark where sections and scenes begin. They hold no words.
- **Quotes** go out with their quotation marks as real characters, by the same rule as on the page. They have a character style of their own, "Quotation Mark", so bringing the file back in leaves them out again. Words typed beside them in Word stay. If the paragraph is no longer a quote, the marks stay too.

## Out and in again

Text comes back exactly, byte by byte. So do titles, parts, chapters, scenes, kinds of text, marks, links, footnotes, pictures, descriptions and captions. These do not:

- Identities, story worlds, people and places, decisions, kinds and colours, joined scenes, extra data, and the form. A Word file has no place for them.
- Scenes without text, sections with neither title nor text, and a lone empty paragraph before the first scene.
- A language is kept for all text, but it may be named on the section, the paragraph or the words. "en-US" comes back as "en", which means the same. Languages of titles are not kept.
- A heading without a level comes back at level 1, and none can be deeper than Word's nine.
- Paragraphs in captions become ordinary ones. A footnote inside a footnote joins the outer one.
- Text both raised and lowered is raised. Marks and elements this version does not know are left out, and reported.
- Invisible control characters, which Word files cannot hold. Paragraph breaks in a title become line breaks.
- Picture types Word cannot show (WebP, HEIC) become PNG. Photos lose their hidden details.

If a file goes through another program in between, its bookmarks and styles may be gone. Then chapters and scenes are found as in any other file.

## How this is checked

- **Our own reader:** 2,000 random projects go out and come back in every run. The list above is also code, in `RoundTripTests`: anything else that differs is a failure. The seed is printed.
- **Nothing lost in silence:** 2,400 tangled files in which every word is different. Each word must turn up in the project or in the report.
- **Other readers:** 61 exported files are opened by Microsoft's validator for the format, by LibreOffice and by the reader in macOS. The last two must find every paragraph in order.
- **Hostile files:** cut off, locked, changed at random, over-compressed, nested without end, or pointing at the network or outside the archive.

**Really made by another program:** one file that LibreOffice saved, and files that macOS writes from TextEdit, a web page and rich text while the tests run.

**Not checked yet:** no exported file was opened in Word itself, and no file made by Word, Pages or Google Docs was read. Try both with real ones before the first release.

macOS leaves the address of a link out of the Word files it writes, for example from TextEdit. There is nothing to bring in then, and nothing in the file to report it by.
