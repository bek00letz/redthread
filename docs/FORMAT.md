# The project file

Status: format 1.0. The code and its tests are in `Packages/ProjectCore`. Rules for the app itself are marked **App**: nothing here can enforce them yet.

A project is a folder that the Finder shows as one document. Inside are plain text files (JSON) and the pictures exactly as they were added. The author's words can be read with any text editor, without this app.

## What is inside

| File | Holds |
|---|---|
| `manifest.json` | The format version, the project's identity, and the size and fingerprint of every other file. Written last. |
| `project.json` | Title, author, language, form, outline, story worlds, kinds and their colours |
| `sections/<identity>.json` | One chapter, story, essay, poem or act: its words and everything in them |
| `story.json` | People, places, questions and other items: their identity and what the author said about them |
| `decisions.json` | The author's decisions, including the kind they gave a card |
| `assets/<fingerprint>.<type>` | Pictures, never recompressed. The same picture is stored once. |
| `versions/` | Named versions of the whole project. Chapters that did not change between versions share one copy. |
| `damaged/` | Files that could not be read, set aside when the project needed their name |

**Not inside:** anything the app can work out again by reading the text. Found facts belong in a cache on each Mac. Consent to use an online model also stays on the Mac.

## How text is stored

- **The outline** has four lists: front, body, back and unplaced. A part holds its chapters.
- **A section** has an *opening* and then *scenes*. Text before the first scene belongs to the section. An essay or poem is all opening, so nothing pretends to be a scene.
- **A scene** has an identity, a title, a note and at least one paragraph. A planned scene is one empty paragraph and a note.
- **A block** is a paragraph, heading, verse line, scene heading, cue, dialogue and so on. The list of kinds is open.
- **A block's content** is a list of pieces: text with marks, footnotes and pictures. A footnote holds its own paragraphs, so it always travels with the text around it.
- **Language** is set on the project. A section, block or run of text names its own only where it differs. Text moved into a place with another language is marked with its own.
- **Text is compared byte by byte.** "é" typed as one character and "é" typed as "e" plus an accent look the same and are kept as they were typed.
- **A form** (novel, essays, screenplay) is a name. What it offers is a table in the app. Changing it never touches the text.
- **A world** is the scope of the memory. A section uses its own world, or its part's, or the project's first. Collections, essays and verse start a new world for each piece.

## Identities

Every section, scene, block, footnote, picture, item, kind, world, decision and version has a permanent identity. No two things in a project ever share one.

**One rule decides what happens in an edit: the identity stays with the first piece that still has content.**

| Edit | What happens |
|---|---|
| **Split a paragraph** | The first piece with text keeps the identity. Return at the start of a paragraph makes a new empty one above, and the text stays itself. |
| **Join paragraphs** | The first with text keeps it. |
| **Split a scene or section** | The same rule. Title and note stay with that part; the new part has none. |
| **Join scenes** | The first scene remains. The other's identity, title and note are kept inside it, so links still lead somewhere and no note is lost. |
| **Delete text across a scene break** | The same as joining. If all of the first scene's text was deleted, the later scene is the one that remains. Deleting text never deletes a scene's note. |
| **Join sections** | The same as joining scenes. Scenes move over as they are. Sections in different worlds are not joined. |
| **Cut and paste** | Moves. Whole paragraphs and whole scenes come back with their identities, titles, notes and decisions. |
| **Paste again, copy, duplicate** | New identities, all the way down into footnotes and captions. Whole scenes bring title and note. |
| **Paste from another project** | Always new identities. |
| **Delete a scene or section by name** | It goes, with its note. Undo and versions bring it back. Sections inside a deleted part move up. |
| **Undo and redo** | The project goes back to exactly what it was, identities included. |
| **Say two items are the same** | The first remains and keeps all the other held. Links to either lead to it. |

A selection inside one scene is text. Scene breaks *inside* the selection are copied; the one before it is not. Moving entire scenes is its own command.

**Decisions about a passage** name a block, a range and the words as they were. The place follows its words through edits. If the words go, the decision stays, and the app can tell that the words changed.

## Kinds and colours

- A project holds its own list of kinds. It starts with person, place and open question. These are ordinary entries: they can be renamed, recoloured and removed like any other.
- A kind has a permanent identity, a name, an icon and a colour. **Colour is stored on the kind, never on a card.**
- A colour is one choice: `{"palette": "lavender"}` or `{"custom": "#CDC2F2"}` (sRGB). Light and dark variants are worked out when shown.
- `findingRules` says which kind each finding gets by itself, for example `person`. This is data too.
- **An author's choice of kind is in `decisions.json`** and always wins. An item in `story.json` only remembers what the reading last found, as a starting point.
- **Removing a kind needs a replacement.** Every card and rule that used it moves over. The replacement remembers the removed identity, so anything that still names it leads to the right place.
- When two items become one, the remaining item's own kind wins. If it had none, it takes the other's.
- An unknown icon, colour, kind or subject is kept and written back. If a kind is missing from a damaged file, a blank one takes its place and the author is told.

## Opening

- **Unknown data** is kept and written back unchanged: extra fields, extra files, new kinds of element, exact numbers and their order.
- **A newer major version** opens for reading only. A newer minor version can be edited and keeps its number.
- **No readable manifest or `project.json`:** reading only, because the version or the order is not known. The sections can still be read.
- **Any other unreadable file** is reported and its bytes are kept. The rest can be edited.
- **A damaged picture** is reported and never stops the rest from being saved. Adding the same picture again mends it, and the damaged file is set aside. Opening checks only the size of pictures; a slower check reads them in full.
- **Missing files** are reported each time, until they return or the author removes the entry.
- **Text the outline does not mention** appears under Not placed. It is never hidden.
- **Repeated identities**, from files mixed by a sync service, are repaired the same way every time and reported.

## Saving

1. Check that the file is still the one that was opened. If not, stop.
2. Write a complete new package in a replacement folder macOS provides on the same drive, waiting for each file to reach the disk.
3. Open that package as if for the first time and compare it with the project.
4. Check the old file once more, then exchange the two in one step.

In the same moment as the exchange, the file that was replaced is checked again. If another Mac or app saved it a moment earlier, it goes back and nothing is lost.

If anything fails before step 4, the old file has not been touched. On drives that cannot exchange two folders, the old one waits beside the new under a hidden name, and opening puts it back if the save never finished.

**In a sandbox** the app may write inside the project it was given, but not beside it:

- The exchange itself is allowed.
- The folder around the project can't be told to reach the disk. The project is flushed instead, down to the drive.
- On drives that cannot exchange, nothing may wait beside the project. The finished new package first gets a second copy in the app's own folder, which the app looks for if the project is not at its address.

Before a change that touches much of the project, a named version is saved first. If that fails, the change does not happen.

**A version is saved when it can be read back from the project's own file.** Nothing less counts:

- **No name yet:** the file is the one among the app's own (`Drafts`). Giving the project a name takes its versions along.
- **The drive is away, full or locked, or the file changed elsewhere:** there is no version, so the large change is refused, with the reason. Ordinary writing goes on in the journal.
- The journal holds no versions, so it never stands in for one.

**The journal** is a separate folder on this Mac, outside the project. Its first record holds the whole project; every later one holds the full text of what changed. A record cut short by a crash is ignored, and the ones before it count. It can bring the project back even if the file is gone.

After a crash, the writing in the journal is put back. The window says so and offers the last save, which is an undo. A file that matches an earlier state in the journal was saved from here, so it is not a conflict. If the file changed on another Mac meanwhile, the journal's side becomes a separate project with its pictures. The two are never mixed.

**App:** open the journal, recover, reset, then record as they write. `ProjectSession` does all of this, and the journal is written before every save.

## Rules for changing this format

- **Minor version:** may add fields, files, kinds of block, marks and elements. Must not change the meaning or type of an existing field, or put sections anywhere but the four outline lists. Per-file entries in the manifest are rebuilt on every save, so nothing may be added there.
- **Major version:** anything else.
- A new element inside text must have its own identity in `id`, so copying can replace it.

## The view in the editor

`ProjectText` turns a section into AppKit attributed text and back. The model is the truth; the text on screen is a view of it.

- Every paragraph ends in one line break, the last one too. That character holds the paragraph's identity even when the paragraph is empty. **App:** the caret must not go past the last one.
- Three attributes carry the data: `project.paragraph`, `project.marks` and `project.element`. Fonts and colours are for show and are never read back.
- Edits go through the model, as a range and a replacement. Reading the whole view back is the fallback. It cannot always tell where a deleted scene break was, so when in doubt it keeps the break.
- **App:** undo belongs to the model. The text view's own undo must be off.
