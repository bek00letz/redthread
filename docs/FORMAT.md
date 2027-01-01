# The project file

Status: format 1.3. A book with neither a pinboard nor chosen pages is still written as 1.2. The code and its tests are in `Packages/ProjectCore`. Rules for the app itself are marked **App**: nothing here can enforce them yet.

A project is a folder that the Finder shows as one document. Inside are plain text files (JSON) and the pictures exactly as they were added. The author's words can be read with any text editor, without this app.

## What is inside

| File | Holds |
|---|---|
| `manifest.json` | The format version, the project's identity, and the size and fingerprint of every other file. Written last. |
| `project.json` | Title, author, language, form, word targets, outline, story worlds, kinds, labels and their colours |
| `sections/<identity>.json` | One chapter, story, essay, poem or act: its words and everything in them |
| `story.json` | People, places, questions and other items: their identity and what the author said about them |
| `decisions.json` | The author's decisions, including the kind they gave a card and what they said about people, facts and dates |
| `board.json` | The pinboard. Only in a book in which something was pinned |
| `history/<year>.json` | How many words were written on which day, in which section |
| `assets/<fingerprint>.<type>` | Pictures, and PDFs from the pinboard, never recompressed. The same file is stored once. |
| `versions/` | Named versions of the whole project. Chapters that did not change between versions share one copy. |
| `damaged/` | Files that could not be read, set aside when the project needed their name |

**Not inside:** anything the app can work out again by reading the text. Found facts belong in a cache on each Mac. The yes to an online service, for this book, also stays on the Mac.

## How text is stored

- **The outline** has four lists: front, body, back and unplaced. A part holds its chapters.
- **A section** has an *opening* and then *scenes*. Text before the first scene belongs to the section. An essay or poem is all opening, so nothing pretends to be a scene.
- **A scene** has an identity, a title, a note and at least one paragraph. A planned scene is one empty paragraph and a note.
- **A block** is a paragraph, heading, verse line, scene heading, cue, dialogue and so on. The list of kinds is open.
- **A block's content** is a list of pieces: text with marks, footnotes and pictures. A footnote holds its own paragraphs, so it always travels with the text around it.
- **Language** is set on the project. A section, block or run of text names its own only where it differs. Text moved into a place with another language is marked with its own.
- **Text is compared byte by byte.** "é" typed as one character and "é" typed as "e" plus an accent look the same and are kept as they were typed.
- **A form** (novel, essays, screenplay) is a name. What it offers is a table in the app. Changing it never touches the text.
- **A hole** is nothing but the author's brackets, so nothing is stored about it. `Hole` finds them. Brackets the author said are ordinary have the style `not-a-hole` on the opening one. Reading a paragraph takes that style off every other character, so it can't spread, also when an older program continued it while somebody typed. An older program carries it along like any style it does not know, checked with the build of 64aef1e9: every letter and every mark came back.
- **A world** is the scope of the memory. A section uses its own world, or its part's, or the project's first. Collections, essays and verse start a new world for each piece.

## Identities

Every section, scene, block, footnote, picture, item, kind, label, world, decision and version has a permanent identity. No two things in a project ever share one.

**One rule decides what happens in an edit: the identity stays with the first piece that still has content.**

| Edit | What happens |
|---|---|
| **Split a paragraph** | The first piece with text keeps the identity. Return at the start of a paragraph makes a new empty one above, and the text stays itself. |
| **Join paragraphs** | The first with text keeps it. |
| **Split a scene or section** | The same rule. Title, note, label and target stay with that part; the new part has none. |
| **Join scenes** | The first scene remains. The other's identity, title, note and label are kept inside it, so links still lead somewhere and no note is lost. |
| **Delete text across a scene break** | The same as joining. If all of the first scene's text was deleted, the later scene is the one that remains. Deleting text never deletes a scene's note. |
| **Join sections** | The same as joining scenes. Scenes move over as they are. Sections in different worlds are not joined. |
| **Cut and paste** | Moves. Whole paragraphs and whole scenes come back with their identities, titles, notes, labels and decisions. |
| **Paste again, copy, duplicate** | New identities, all the way down into footnotes and captions. Whole scenes bring title, note and label. |
| **Paste from another project** | Always new identities. A label becomes the one with the same name, or is added to the list. |
| **Rename a person or place** | The words the author agreed to change together, wherever they are: text, footnotes, captions, titles, notes, card names and answers. They keep their marks, and the quotes of passages that held them follow. If any of those texts reads otherwise by then, nothing changes. |
| **Delete a scene or section by name** | It goes, with its note. Undo and versions bring it back. Sections inside a deleted part move up. |
| **Undo and redo** | The project goes back to exactly what it was, identities included. |
| **Say two items are the same** | The first remains and keeps all the other held. Links to either lead to it. |

A selection inside one scene is text. Scene breaks *inside* the selection are copied; the one before it is not. Moving entire scenes is its own command.

An item can also be added under an identity the caller already uses for it, such as someone the memory found. That is refused if anything in the project has it.

**Decisions about a passage** name a block, a range and the words as they were. The place follows its words through edits. If the words go, the decision stays, and the app can tell that the words changed. A passage can also be in a footnote or caption. It moves with its paragraph, but does not yet follow edits inside it.

**Words that are cut take their passages along,** also a sentence from the middle of a paragraph, and pasting puts the passages back on them. A second paste is a copy and takes nothing.

## Kinds and colours

- A project holds its own list of kinds. It starts with person, place and open question. These are ordinary entries: they can be renamed, recoloured and removed like any other.
- A kind has a permanent identity, a name, an icon and a colour. **Colour is stored on the kind, never on a card.**
- A colour is one choice: `{"palette": "lavender"}` or `{"custom": "#CDC2F2"}` (sRGB). Light and dark variants are worked out when shown.
- `findingRules` says which kind each finding gets by itself, for example `person`. This is data too.
- **An author's choice of kind is in `decisions.json`** and always wins. An item in `story.json` only remembers what the reading last found, as a starting point.
- **Removing a kind needs a replacement.** Every card and rule that used it moves over. The replacement remembers the removed identity, so anything that still names it leads to the right place.
- When two items become one, the remaining item's own kind wins. If it had none, it takes the other's.
- An unknown icon, colour, kind or subject is kept and written back. If a kind is missing from a damaged file, a blank one takes its place and the author is told.

## A scene without a chapter

Under Not placed a scene can stand alone. The outline holds sections, so it has a section with the role `loose` around it, which is only its holder.

- **What is said about the holder is said about the scene.** Title, note, label, target and the records of joined scenes and sections go into the chapter with it.
- The holder keeps the language and the world of the chapter the scene came from, so nothing changes by setting it aside.
- A holder with fields this version does not know, or with a title or note that differs from the scene's own, is a section in its own right.

## Labels

- A project holds its own list of labels, in the author's order. It starts with "Needs work" and "Done". They can be renamed, recoloured, moved and removed, and the list may be empty.
- A label has a permanent identity, a name and a colour, chosen as for a kind.
- **A scene or section has one label or none, and any number of storylines beside it.** The file holds a list (`labels`). The mark in front of a name shows the first one the project knows.
- **A storyline is a label** with `"storyline": true`. `false` is the author saying that it isn't one. Without the field nobody said anything, and a label in use is shown as one, except those a project starts with.
- `comesOut` on a label is the scene or section where that storyline comes out, written like the subject of a decision (`scene:…`). If it isn't in the project, the storyline is open. What was said is kept, so the scene coming back brings it back.
- A storyline on a chapter or part counts for everything in it. Nothing about how storylines are drawn is saved.
- Versions from before storylines keep both fields and the whole list, in everything they do. Only choosing another label for a scene there replaces all of its labels. That is why these fields need no new format number.
- **Removing a label** takes it off everything, in the same undo.
- A label the project does not know, from a half-synced file, is kept and not shown.
- A file without a list of labels is from before 1.1 and gets the starting ones. They have the same identities every time, so opening the file changes nothing.

## Word targets

`wordTarget` is on the project, on a section and on a scene, `dayTarget` on the project. A missing target is no target, and so is nought. How far along the author is comes from the text and the writing history, and is never stored.

**Words** are counted in the text, footnotes and captions, not in titles or notes. The system decides where a word begins, so languages without spaces work too. A hyphen inside a word does not make two.

## Pages

`pages` in `project.json` is how the project is printed, if the author chose something: `{"design": "book", "size": "a5"}`.

- `design` is `manuscript` or `book`, `size` is `a4`, `letter`, `a5` or `digest` (5.5 × 8.5 inches). Each may be missing.
- **Nothing here means the usual:** a manuscript, on the paper of the region the Mac is set to. The same goes for a name this version doesn't know, and for a size that isn't one of the design's.
- What isn't known is kept and written back, whatever it is. It never makes the project a damaged part. Choosing again changes the two names and leaves the rest.
- It is only a choice. Margins, fonts and everything else about a design are in the app ([PAGES.md](PAGES.md)).

## What it was before

`formerForm` in `project.json` is there when a project was made something else, such as a screenplay, and the rules alone wouldn't make it what it was: `{"form": "novel", "now": "screenplay", "sections": [], "lines": [], "scenes": []}`. Most projects never have it.

- **`sections` and `lines`** are lists of `{"was": "stage-direction", "now": "action", "ids": [...]}`: the role of a section, or the kind of a paragraph. It goes back only if it is still what `now` says.
- **`scenes`** are those that begin only because the project became a script, under the `scene` they were part of, or the section whose `opening` they were.
- It goes when the project is again what it was. If `now` isn't the project's form, an older program changed that, and nothing in it counts.
- It came to 1.2 later, without a new number. An older program carries it along, and what can't be read stays as it is. Identities that are gone do no harm.

## Writing history

For the author only: a day, a section, the words added and removed, and the words brought in. No times, and nothing about the Mac.

**`added` and `removed` are typing, dictating and deleting in the text.** They are what the daily target goes by. These don't count:

- Pasting, cutting, dragging, importing and duplicating.
- Moving, splitting, joining or deleting whole scenes and sections.
- Going back to a version, find and replace, renaming, and wording the app or an assistant suggested.
- A hole. The words that fill it count, and nothing is taken off for the hole itself. If its opening bracket and its words were typed in one undo step and the closing one in another, the words are in the day as added and as removed, and the net is right.

**`brought` is the words that came from outside the book that day:** pasted, dropped, or from a Word or Pages file. They were written some other day, which the app can't know, so they are never part of `added`.

- What was in this book already is not brought in, whichever way it is pasted. The app's own clipboard type says which book its words are from.
- What a paste replaces is not counted.
- The field is only there if there were any. A day from before it existed has none, and nothing can be said about it. It came with 1.2. An older build carries it along like any field it does not know.

**How it is counted:**

- One undo step is counted as a whole, from before it to after it, so a slip corrected at once never shows. A word counts where it begins: finishing or mending one is not a new word. Added less removed is always exactly the change in the number of words.
- **Undo takes the step off the day it was counted on. Redo puts it back.** Nothing else in the history changes with undo.
- **A day is the date on the author's calendar while writing.** It is stored as a plain date and never worked out again, so changing time zone moves nothing.
- **Two Macs** each add to what the file says. Totals are never compared, so words that arrive from the other Mac are not counted twice. If both wrote at once, the two files are kept apart, each with its own history.
- A joined section's history leads to the one that remains. A deleted section's history stays.

**It is beside the project, not in it.** Versions do not hold it, and a change to it alone is no reason to save or to write to the journal. It goes along with the next change.

One file a year, so a day's writing touches one small file: at most about 50 KB for writing in two sections every day of the year.

**App:** after a change that is writing, call `ProjectHistory.countLatest(in:now:on:)` with `ProjectPackage.writing`, also when the change joined the last undo step. For words that were brought in, make `WrittenWords(…, broughtIn: true)` and call `countLatest(_:in:)`. Use the `undo` and `redo` that take the history.

## What the author told the memory

Every answer is a decision in `decisions.json`, so it follows its passage, is undone, and is kept in versions like any other. `names` holds the words and `world` the story world they are meant in.

| Kind | Holds |
|---|---|
| `same-thing`, `different-things` | Two names. With the `answer` `first`, the first name is the heading, because the author put the other one on it. Without it, the order of the story decides |
| `only-one`, `not-a-name` | One name |
| `is-a` | One name, and `answer`: `person` or `place` |
| `mention` | One passage, and the item it means as subject. The item may not be in the project yet. |
| `inside`, `not-inside` | The inner place, then the outer |
| `related`, `not-related` | Two people, and what they are or were taken for in `answer`. Also who they are as subjects, and the passages that say it |
| `told-by` | The sections and scenes somebody tells by "I", and that person as the last subject. What they are called in `names` |
| `told-apart` | The sections and scenes that somebody else tells |
| `died` | One person who has died, by the author's word. Nothing in `answer` |
| `stands-at` | One person, and where the author put them on a board, in `answer`: the board, two numbers, and the word for somebody without a name, such as `people 120.5 64 mother` |
| `spelled-right` | One word the spelling check ignores, wherever it stands. No world and nothing in `answer` |

- A later answer to the same question replaces the earlier one. The order of the list is the order they were given.
- **`related` and `not-related` came to 1.2 later,** without a new number. A program that doesn't know them carries them along and reads them as nothing. `OlderBuildTests` lets the builds people have show it, also for a kind that nobody writes yet.
- **So did `died` and `stands-at`.** Neither changes what is read. Only whom the author moved has a place here. Where the app put everybody else is remembered on the Mac and is no part of the book.
- **And so did `spelled-right`.** It is about the book and not about the story, so nothing is read again for it, and it stays when the author goes back to a version without the word. One word for each decision, without what an apostrophe adds to it. `OwnWords` says which forms of it are right, the same as for a name. An older program carries it along and marks the word.
- **`told-by` and `told-apart` came to 1.2 later as well,** in the same way, and an older program reads them as nothing. They hang on sections and scenes and not on words, so they hold however the text is rewritten.
  - `told-by` says who tells its places, and with them whatever else the same one tells. `told-apart` says only that its places have a narrator of their own. Without it a chapter told by "I" belongs to the book's narrator, unless the book itself speaks against it.
  - **Said of a chapter alone, they come together:** a `told-apart` and a `told-by` with the same places. Several chapters chosen at once share the two. `told-by` by itself is what the narrator's card keeps, for all that narrator tells.
  - A place may have no text yet, or nobody who says "I" in it. What was said of it waits there.
  - Whoever is named may be an item that is nowhere in the text yet.
  - What was said of a scene counts more than what was said of its section. The app only offers sections so far.
  - Split, both halves are among the subjects. Of two sections that are joined, each scene keeps what was said of it, and for that becomes a subject itself. A scene that became part of another has no place any more, so what was said of it stands in a decision of its own, and is shown as lost.
  - When the last place of a `told-by` is deleted, the next section the same one tells is added, in the same undo, whether or not it was said together with this one. Only if there is none is it lost. Places that are gone stay among the subjects, because they may come back with an older version.
  - Going back to an older version keeps both, also where that version has neither the person nor the place. The app then shows them as lost.
  - An older program that splits a chapter doesn't add the new half. That one then belongs to the book's narrator.
  - "I" is never a name. No decision and no item holds it, so no rename can find it.
- **`answer` of `related` is a word,** and what it says is said of the first of the two.
  - From both ends the same: `married`, `engaged`, `siblings`, `family`, `friends`, `enemies`.
  - The first is that to the second: `parent`, `works-for`, a word for other family such as `uncle`, or any word of the author's own such as `godfather`.
  - An answer without subjects and passages goes by the names alone. The first ones were kept like that.
- **Names are words in the text,** not links to a card. Renaming only the card changes no answer. Renaming everywhere goes through `Project.rename`, which changes both. [RENAMING.md](RENAMING.md) says how the places are found.
- `Packages/StoryMemory` turns these into its own type and back, in one file. `ProjectCore` knows nothing about the memory.

## What the author said about facts, dates and questions

New in 1.2. The same rules hold: each is a decision, follows its words, is one undo, and is kept in versions. An older program carries them along.

| Kind | Holds |
|---|---|
| `fact` | One passage that says something about the subject, a person or place, and what sort of fact in `answer`, such as `looks` |
| `not-about` | One passage that is not about the subject. Also for "her father", who is not him |
| `misread` | One passage that says nothing about anyone |
| `still-fits` | The passages that don't match and are both right: two facts, or one or two passages with dates or ages |
| `time-anchor` | One passage: the date the story hangs on |
| `real-history` | One passage: a date that stays when the story moves |
| `not-a-date` | One passage that is no date, age or distance in time |
| `counted-from` | Two passages: a distance in time, then what it is counted from |
| `same-time` | Two passages |
| `born` | The person as subject and the date in `answer`: `1902`, `1902-05` or `1902-05-01`. `real` is true if it stays when the story moves |
| `later` | A question put off, and in `comesBack` the first day it may be asked again. Still read, no longer written |
| `never-ask` | A question the author dismissed. About words, it holds while they stay the same |
| `concluded-fact`, `concluded-not-about`, `concluded-misread`, `concluded-still-fits` | The same as the four without `concluded-`, but about what was concluded from the words, which is in `conclusions` |

- **`conclusions` has one text for each passage,** in the same order, such as `["short"]`. It is empty where the words themselves are meant: `["short", ""]`. A `never-ask` about conclusions has it too.
- **These have kinds of their own, and not only the field.** A program without the field would read a `misread` as "these words say nothing at all", and take it back with the next answer about the same words. A kind it doesn't know, it carries along and leaves alone.
- They came to 1.2 later, without a new number. A 1.2 from before keeps them like any program that doesn't know them (`ConclusionTests`), so a number would change nothing but every file.
- An answer about a conclusion says nothing about the words, or about anything else concluded from them. An answer about the words means what it always did. If they say nothing about anyone, neither does what was concluded from those words alone.

- **`misread` and `still-fits` were names without a meaning in 1.1,** and nothing wrote them.
- **Somebody the project has no item for** is known by identity and by name. `names` holds what they are called and `world` where, for `fact`, `not-about`, `born` and `mention`. The name counts when the identity is gone, for example after a rename or on another Mac.
- **`later` and `never-ask` say what was asked:** `answer` is the kind of decision that would settle it, such as `same-thing` or `fact`. A question about names holds the names, one about words the passages. `tell-more` is no kind of its own: it says that the author doesn't want to be asked to say more about the subject, who may not be in the project yet. [READING.md](READING.md#never-asked-twice) says when it still counts.
- **`comesBack` is a plain day** like those in the writing history (`2031-04-02`), on the author's calendar when they answered. Changing time zone moves nothing.
- A day that can't be read stays in the file as it is, and the question stays away.
- `Packages/StoryReading` turns these into its own types and back, in one file.

## The pinboard

`board.json` holds what the author pinned: `pins` and `threads`. It comes with the first pin and stays from then on, also when the last pin is gone or Undo went back before the first. So an empty board and no board are two things: an empty one says there are no pins, none says nothing.

| A pin | |
|---|---|
| `id` | Its identity |
| `at` | `x` and `y` of its upper left corner, in points of the board, to a hundredth |
| `size` | `width` and `height` of what it shows, without the strip below it. A picture and a PDF get it when they are pinned, so that their room is known before the file has been read. Otherwise only if the author chose them |
| `shows` | `picture` (`asset`, `name`), `pdf` (`asset`, `page`, `name`), `note` (`text`), `clipping` (`text`, `source`), `link` (`address`, `title`) or `card` (`of`, `name`) |
| `belongsTo` | People, places, chapters and scenes, such as `item:<identity>` or `scene:<identity>` |

A later pin in the list lies above an earlier one. A thread has `id`, `from`, `to` and perhaps a `label`.

- **Nothing here is text of the book.** It isn't counted, exported, searched or read by the memory, and the app puts nothing here by itself. A rename offers the author's own notes and the words on threads as a group of their own. Clippings, links and PDFs are somebody else's words and never change.
- **A `card` is a person, place, chapter or scene of the book,** named in `of` by its identity, such as `item:<identity>`. It is the same one, so its name, kind and colour are looked up and not stored, and joining leads to the one that remains. `name` is what it was called last, for a card whose own is gone. It is written down when the board changes and when somebody goes, not with every new name: that is no change of the board.
- **Belonging, threads and cards are three things.** A thread to somebody's card doesn't make a pin belong to them.
- **A tie with a `type` is of a kind this version doesn't know.** It is kept, never shown as a thread, and goes only with one of its pins.
- **A note is stored in one place.** The author's one text about a scene, chapter, person or place is the `note` of that scene, section or item, as before. A note that was pinned is in its pin, and `belongsTo` says whose it is. "In your head" shows the first and then the pinned ones, and a change goes to where the note is stored. Neither is ever copied into the other.
- **Whom a pin belongs to is kept as the author said it,** and worked out when it is shown (`Belongings`). When two items become one, the pin belongs to the one that remains, and to its own again if that is undone. Telling people apart moves nothing: whoever had the card keeps the pins. A scene that is joined hands its pins to the one it is in, or to the chapter if it became part of the opening.
- **A person, place or scene that is deleted leaves the pin.** It belongs to nobody then, and to them again if Undo or a version brings them back.
- **A pin taken off the board takes its threads along.**
- **A pin of a kind this version doesn't know** stays with all its fields, as does an unknown owner or field.
- **A pin without an identity or a place, or with a number that isn't one,** makes the board a damaged part. The book opens without it, the file stays byte for byte, and it is set aside when something new is pinned.
- **For everything else it is a part like any other:** listed in the manifest, waited for when it is still to come, kept in versions, written in the journal. What a pin shows counts as used.

## Going back to an older version

**A version without a board leaves the current one alone.** It is from before the first pin, or a program made it that doesn't know boards. The same goes for one whose board can't be read.


**Everything is as it was, except what the author has said since.** They should not have to say it twice.

| Answer | After going back |
|---|---|
| In the old version, and still given now | Stays, with its names and passages as they were then |
| Given since, about words the old version has | Stays |
| Given since, about words it doesn't have | Goes, with the words |
| In the old version, but replaced or taken back since | Does not return |
| The same, but its words are not in the book now | Returns with the words. It may only have been taken back because they were gone |
| In a version with the reason `replaced`, and not in the book now | Returns. That version is no earlier state of this one: the two went on apart, so nobody took it back. Where both say something of the same, the version counts |

- "Has the words" means: every passage is in the same paragraph, at its place or as the only one like it, and all the words of every name are written in one paragraph or on one card, with whatever capitals and accents.
- What there was is saved as a version first, so nothing in this table is lost, and one undo takes it all back.
- Cards, kinds and labels are those of the old version. Bringing back a single chapter changes no answer.

## Opening

- **Unknown data** is kept and written back unchanged: extra fields, extra files, new kinds of element, exact numbers and their order.
- **A newer major version** opens for reading only. A newer minor version can be edited and keeps its number.
- **No readable manifest or `project.json`:** reading only, because the version or the order is not known. The sections can still be read.
- **Any other unreadable file** is reported and its bytes are kept. The rest can be edited.
- **A damaged picture** is reported and never stops the rest from being saved. Adding the same picture again mends it, and the damaged file is set aside. Opening checks only the size of pictures; a slower check reads them in full.
- **Missing files** are reported each time, until they return or the author removes the entry.
- **A picture that was removed for good** is not missing. The manifest says so (see [Pictures that leave the file](#pictures-that-leave-the-file)), and nothing is reported.
- **Text the outline does not mention** appears under Not placed. It is never hidden.
- **Repeated identities**, from files mixed by a sync service, are repaired the same way every time and reported.

## Saving

1. Compare every part on disk with what it was when it was last read or written:

   | On disk now | What the save does |
   |---|---|
   | As it was read | Replaces it, or removes it if the author deleted it |
   | Not as it was read | Stops, because someone else changed it |
   | Never read, and readable by now | Takes it into the project. It had only not arrived when the project was opened |
   | Never read, and still not readable | Carries it along untouched |
   | Announced in the list, and not there yet | Leaves its place as it is, empty or with the older one, and goes on announcing it |

2. Write a complete new package in a replacement folder macOS provides on the same drive, waiting for each file to reach the disk.
3. Open that package as if for the first time and compare it with the project.
4. Check the old file once more, then exchange the two in one step.

**A changed file whose parts arrive one by one.** Another Mac saved the project that is open here, and its files are not all there yet. Two things look alike and never are:

   | The new file… | What is open here |
   |---|---|
   | mentions a part, in its list or in the order of the project, and can't give it yet | stays, marked as standing in (`keepOpenParts`) |
   | has an older part than its list announces | gives way to the one in the file, which then stands in |
   | doesn't mention a part | goes. It was deleted on the other Mac |
   | has no readable list or order | stays altogether. Such a file can't say what was deleted |

   What stands in is no unsaved writing, so it is no reason to save and asks nothing. The journal has it until the file does. When the part arrives, it takes that place, with the next look at the file or the next save.

   **Whether something is still to come is one fact, read off the file:** the list announces a fingerprint, and what is there isn't that (`ProjectPackage.announced`). It makes no difference whether the part is missing, can't be read or is an older one, nor whether the project was opened, brought back after a crash, read again or saved meanwhile. The list and a part arrive in any order, so when they differ, either can be the later one. What this Mac last read of the part tells (`settle`):

   | This Mac last read | So |
   |---|---|
   | the announced one | Nothing unseen is to come. What is there now came later, and it is an ordinary part |
   | another one, or nobody knows | The announced one may still be to come. Neither of the two is written over |

   **A save in between leaves such a part alone.** The words on their way are newer than those standing in, and nobody here has read them. If the older ones were written there, a sync service could take them for the latest and drop the newer. So the save writes everything else, the list goes on naming the part with the fingerprint it announced, and the bar stays. Only words that have exactly that fingerprint are written. If the author wrote in the part or deleted it, there are two of it, and the save is refused as for any changed file. Their writing is in the journal, and a copy saved elsewhere has all of it. The same goes for the order, the story and the decisions, also in a project that was opened before they arrived. A part that is there and broken, of which nothing stands in, is set aside as before when a new one takes its place.

   **What this Mac knows outlasts closing.** It remembers the last state of the file of which it had read every part (`wholeState`, among what the window remembers). If the list is still that one when the book is opened, nothing unseen is to come, and a part that differs came later. So a chapter put back from a backup on a single Mac never makes anyone wait.

   **The author can stop waiting** ("Keep what is here", `keepWhatIsHere`). What is here of every such part becomes the ordinary one, all in one save, which also keeps it as a version. If the save fails, nothing has changed. This Mac remembers which ones were passed over. If one of them comes after all, it is shown, and a bar says so. If the book is open then, what is on the page is kept as a version first, the same way as when going back to the last save. A part of which nothing is here goes on waiting.

   **What is written in it afterwards can't go with the file either** (`KeptParts`). This Mac keeps its own copy of the part, with its pictures, in `Kept`, written before each save. The question is not whether the announced one came. It is whether something stands there now that this Mac neither wrote nor has seen: the announced one, a still newer one, or nothing because the part was deleted elsewhere. If what is here is then in no version, it becomes one, whether the book is open or closed. A closed book gets it when it is opened, and it is saved at once. If that can't be written, it goes with the next save, and the copy stays until one is done.

   After something has landed, the very same file can land once more. So the copy goes on for that part, and what is written on top of it is safe from that file as well. Once the author has nothing to wait for there, any other change from another Mac is made a version one last time, and then it is an ordinary change.

   The copy says what was in the file before the save it was written for, so a save that was cut off isn't taken for something that landed. This Mac also remembers what it wrote last. If the copy is older than that, because it couldn't be written, it is brought back all the same, and the bar doesn't say that everything is under Older versions. A file that is moved or renamed, also while the book is closed, keeps its copy and the decision. The copy goes when the author deletes the part, or with the project.

   The passed-over one may show a picture that nothing here does, and nobody has read it, so no picture goes by itself until it has come.

   **Bringing something back from a version is the same decision** (`keepWhatIsHere(broughtBackIn:)`). A chapter whose file is missing or empty, and that the author brings back, is an ordinary one with the next save, also after a crash in between. Undone before that save, the chapter is missing as before. If this Mac had read all of the file, nothing has to be decided, and no picture waits for anything.

   **A copy made by an ordinary tool while the book was being saved** can hold the list of one save and parts of another. If this Mac knows that list, the parts are ordinary ones. If not, as for most backups, a bar offers to keep what is here, and one press settles all of them.

   The writing history is left out of this. It only counts words. If the file of a year is late and words are written here, this Mac's count of that year is saved in its place.

**Saving at another place** needs nothing of the old file. It is the way out when that file is gone or was changed, so it takes along what is still there. If another state of the same project is at the new place, that state is kept as a version.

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

**The journal** is a separate folder on this Mac, outside the project. Its first record holds the whole project and the fingerprints of the files that were read; every later one holds the full text of what changed. It can bring the project back even if the file is gone.

- **`standIns`** in the first record names the parts that only stood in for one of the file, with their fingerprints. The file's own takes their place as soon as it can be read. A journal without that list has none.
- **A chapter the journal says nothing about had not arrived.** Only one it says was deleted is taken out.
- **A record cut short by a crash is ignored,** and the others count. Any other damage costs only the records it is in, and the whole journal is copied to `Set aside` before its place is used again, with the pictures beside it.
- **A journal that can't be read is not an empty one.** It is left where it is and tried again next time. Until then it follows its file through every save and rename, so no copy of the project is taken for it.
- **Each journal says which file it is for:** its address, and which file it is: the drive, the number the drive gave it, and when it was made. That stays when the file is moved. On drives that give the number of a deleted file to the next one, such as FAT32, it counts only while there still is something at the old address. A drive that got another name is still the same one, and the address goes along. Two copies of one project therefore keep their own writing. Journals from before the number and the fingerprints were written down are still read.
- **A journal in use is locked,** also for another running copy of the app. The lock ends with the app.

**What can still be other than expected.** Nothing here loses writing.

- A book moved to another drive while the app was gone goes on with its unsaved writing if it is opened before the app looks for writing without a file, or by opening it to start the app. Later, that writing is a project of its own.
- A copy opened from waiting writing has only the pictures that this Mac has. Beside the copy a note names the others (`missing pictures`). When a file that has them is opened, they are put into the copy, or the next time if the copy is open just then. Until that is done, no book lets go of a picture the note names. A copy that is given a name before that takes no note along: its picture is then reported as missing, and the book no longer keeps it for that copy.
- Something else can change a part and not the list, while the book is closed here. If this Mac had read all of that list, the part is an ordinary one, and a bar only says that the file was changed. If it had not, nobody can tell the part from one whose newer state is late. Then a bar offers to keep what is here.
- An older state of the whole book can be put in the place of the open one, with everything saved. The window then shows the older one, and the newer is only where that file went. The file doesn’t say which state it came from, so an older one looks like a newer one from another Mac. To tell them apart, the list would have to name the state before it, or this Mac would have to remember every state it ever read or wrote. Then the newer one could be kept as a version, as when going back to the last save.
- If the changed file has no readable list or order, the open book stays as it is, and it can't be saved there until the file is whole.

**What can still go wrong with two Macs.** The app can't prevent these alone, and nothing is done about them yet.

- Both Macs change the same part before they hear of each other, and the sync service puts one over the other instead of keeping both. Words that were already saved and closed on this Mac are then gone with the file. iCloud Drive usually keeps both and says so.
- The other Mac's list lands on top of a newer one from here. The parts saved here then differ from it, and look like ones whose newer state is still to come. Nothing is written over, and the author can keep what is here. If this Mac remembered every state it once read, it could tell.

**When the author removes a picture from the book, the file comes first and the open book follows.** So before such a save the journal says which parts that save makes others, with their fingerprints, and which pictures leave (`planned` and `leaving` in a record without parts). If the app is gone in between, the file is recognised as one saved from here. Its parts count, what was typed since is put on top, and no second project is made. If that record can't be written, or something was typed in one of these parts before it was, the journal's side becomes a project of its own, as below.

After a crash, the writing in the journal is put back. The window says so and offers the last save, which is an undo. This happens only if every file the journal knows is as it was in one of the journal's own states: as it was read, or as it was saved from here later. If anything else changed one of them, the journal's side becomes a separate project with its pictures. The two are never mixed.

### Whose unsaved writing it is

One rule, in `JournalClaims.claim`, and everything that finds a journal asks it. Every case ends in one of three ways: the writing goes into its file, it becomes a project of its own, or it waits where the author sees it. Nothing waits silently.

| The file it was written for | The file being opened | What becomes of the writing |
|---|---|---|
| is this one, or this one took its place | | Goes into it if it fits. Otherwise a project of its own |
| is in the Trash | stands where it was | The same |
| is certainly gone | is the only one of the project this Mac knows, so it was moved | The same |
| is certainly gone | is one of several | A project of its own |
| is certainly gone | none, at the next launch | A project of its own |
| is on a drive that is away | any of the same project, or none | Waits. This window and the library say so |
| is somewhere else, or nobody can say | stands where it was | Waits. This window and the library say so |
| is somewhere else, or nobody can say | another one | Waits. The library says so |

- **It fits** if every file the journal knows is as it was in one of the journal's own states, as above.
- **Writing that waits can be opened as a copy.** It stays for its file as well and comes back there.
- **A journal that has nothing new is no unsaved writing.** It counts only if its file is gone. If the file was gone when the project was closed, or another project stood in its place, the journal says so (`last copy`), and the next launch makes a project of it.
- **Journals from before these things were written down:** a file known only by its address is looked for in the library and in its folder. Whether anything is new in them follows from the fingerprint of the file's list: a list made of the journal's parts has it only if the file had all of them.

**App:** open the journal, recover, reset, then record as they write. `ProjectSession` does all of this, and the journal is written before every save.

## What may be removed, and when

Four rules, each in one place that everything goes through:

1. **Nothing is removed or replaced that was not read and understood.** For projects this is `ProjectPackage.save`, for journals `RecoveryJournal`.
2. **A save knows, part by part, what was on disk.** `ProjectPackage`, in the table above.
3. **Unsaved writing has one owner.** `JournalClaims` finds it, `OpenedProject` settles it. It goes only when it is in a file, in a project of its own, or in the Trash.
4. **Nothing counts as safe before it is.** `Departure` for quitting and closing, `ProjectSession.close` for what goes afterwards.

| What happens | What it may remove | What makes that safe |
|---|---|---|
| Open | A journal, once its writing is in the project or a project of its own | The new journal, or the other project, is on disk first. With no room for either, the old journal stays |
| Open, with a journal that can't be read or is damaged | Nothing | It stays, or is copied to `Set aside` first |
| Open for reading only | Nothing in the file | What the journal still has becomes a project of its own |
| Open a project without a name | An empty draft folder | Only if nothing was ever written |
| Open one whose file is gone | Nothing | The app looks for such writing at every launch |
| Open a copy of writing that waits | Nothing | The writing stays for its file |
| Throw away writing that waits | Its journal | It went to the Trash as a project first |
| Save, autosave | The file as it was read | Read back and compared before the exchange. Parts changed elsewhere stop it |
| Save as, "Save a copy…" | What is at the new place, if the author agreed | Another state of the same project there is kept as a version |
| Give a project a name | Its draft | The new file was read back and is the one in use. The draft says so first (`named`), so one that is left over is recognised |
| The file changed while the project is open | What is in the window | Only if nothing is unsaved. Otherwise the author chooses. A part the file has and can't give yet stays as it is in the window |
| Go back to the last save | What is in the window | It is kept as a version first. Without one nothing changes: until the author has the file in the window, no save from here goes over it |
| Bring back a version, replace everywhere | Text | A version first. What the version lists and has no words for stays as it is |
| Close a project with a name | Its journal | Everything is in the file, and the file is there. If it is gone, the project becomes one without a name first, also if everything had been saved |
| Close one without a name | Draft, journal, notes about its origin | The author chose "Delete", and it went to the Trash with its newest words. Or it was blank |
| Close without an answer, or if saving failed | Nothing | It is there again at the next launch |
| Quit | Journals of what is in a file | First every project is made safe, then all are closed. If one can't be, none is closed and the app stays |
| Throw one away in the library | As when closing one without a name | It asks first. A journal that can't be read goes to the Trash as it is |

## Pictures that leave the file

Deleting a picture from the text leaves its file alone: older versions, Undo and another Mac may still need it. Every other file a save finds is carried along. A picture is left out in only two cases, and one place decides both, while the new file is put together (`ProjectPackage.picturesToLeaveOut`). The save is an ordinary one, so whatever interrupts it leaves the old file or the new one, whole.

| | When | If there is any doubt |
|---|---|---|
| **The author chose it:** "Remove from all versions…" or "Free up space…" | With that save | The save is refused and nothing changes |
| **Nothing uses it any more** | After 30 days in which every save found it unused | It stays, and the 30 days begin again |

**What the book shows never goes,** also inside footnotes and captions. The copy that was read back is checked for it once more.

**What counts as a use:** the book; every version; any other file or element in the project that mentions its fingerprint, also one this version does not know; what was set aside; every journal of the project on this Mac, whichever copy it is for; a copy made from waiting writing that has not got its pictures yet; the steps of Undo and Redo. An author who chooses to remove a picture is not held up by their own undo steps: Undo then brings back its place and caption.

**What counts as doubt:** a part, a version or a stored part that can't be read, a newer format, two unsettled states of the file in iCloud, a journal that can't be read, or nobody to ask about Undo and journals.

**Something damaged that was set aside may have shown any picture,** because the part that named it can be the part that is lost. As long as it is there, in the file or on this Mac for this book, no picture goes by itself and no days are counted. What was set aside and can still be read whole only keeps the pictures it names. The author can still choose to remove one, unless what is left of it names that picture. "Free up space…" says why the others stay. Once the damaged thing is whole again or gone, the days begin to count with the next save.

**A picture that comes back into the book while the author's removal is under way,** with Undo or pasted again, stops it if they were only asked about older versions: none of the pictures goes. The save looks for that at the last moment before the exchange. An undo after that is one after the removal, and brings back the place and the caption.

**Whether something is still to come** is the same fact as for a save (`ProjectPackage.isToCome`, see [Saving](#saving)): the list announces a fingerprint, and what is there isn't that. It goes for versions as well as for parts, because either can show a picture that nothing else does. So a save goes on announcing a version that isn't there. As long as something is to come, or the author stopped waiting for it, no picture goes by itself. A copy saved elsewhere waits for nothing.

**The author can still remove a picture then.** Nobody can say whether a part will ever come, and in a backup on a single Mac it never does. "Free up space…" and "Remove from all versions…" say in one sentence, before anything is chosen, what a late part would show. If one comes, it says that the picture was removed. This Mac remembers such removals, so that holds also if the part brings a list of its own that doesn't know of them (`takeRemovals`). Only a picture shown in the very part that is waited for can't be removed until the author keeps what is here, because removing it writes in that part.

**Why 30 days:** another Mac can't be asked. It may have the book open with writing that shows the picture. A Mac that stays away longer finds the note in its place. The days are counted from save to save. A clock that went back begins them again, and no more than 7 days count between two saves, so a clock that jumped ahead takes nothing away.

New in 1.2: `manifest.json` has two lists for this. They are written in one step with the list of files, so they never disagree with it:

| Field | Each entry |
|---|---|
| `removedPictures` | `asset`, the name of the file, and `removed`, when. An older version of the book shows a note in its place. A picture with this fingerprint that is added again is a new one, and its entry goes. |
| `unusedPictures` | `asset`; `since`, from when the days count; `seen`, the last save that counted. An entry goes when something uses the picture again. |

- **A loss never looks like a decision.** Only `removedPictures` makes a picture that is not there quiet. Any other is reported as missing.
- **A program that doesn't know the lists keeps them** and opens the file without a word about it. Only after going back to a version whose picture was removed does it say that a part can't be read. It can still edit and save.
- **A copy saved somewhere else keeps every picture,** and begins to count anew.
- **A place pasted from a book that removed the picture** brings the entry along, so "removed" means the same in every book. It is in the file only while the book or a version shows such a place, so undoing the paste leaves nothing behind. A book that has the picture shows it and gets no entry, and neither does one that lost it. The journal names these pictures too, in `removedPictures`.
- **Writing that comes back from a journal with a picture in it** puts that picture back into the file.

## Rules for changing this format

- **Minor version:** may add fields, files, kinds of block, marks and elements. Must not change the meaning or type of an existing field, or put sections anywhere but the four outline lists. Per-file entries in the manifest are rebuilt on every save, so nothing may be added there.
- **Major version:** anything else.
- **What an older program does with a new field** when it edits: a field on a scene, section, item or decision stays with that record, and is copied when the scene or section is duplicated. A field on a paragraph is copied to both halves when the paragraph is split, so nothing that must be unique belongs there. Passages follow the words only in `decisions`.
- **A new field is written after all those that were there before,** where an older program writes what it doesn't know. So the file stays the same, byte for byte, whoever saves it.
- Anything a new version adds is tested both ways, as in `FormatChangeTests`: a real file from the older version, and the same edits made with and without knowing the new fields.
- **No book may become unreadable or read-only for a build that people have.** `Tools/OlderBuild/run.py` takes those builds' own code for files and for reading from git, lists them in `builds.txt`, and lets them take turns with this one on the same books.
- A new element inside text must have its own identity in `id`, so copying can replace it.

### What each version added

| Version | New |
|---|---|
| 1.1 | Labels, word targets, and `names` and `world` in decisions |
| 1.2 | `comesBack`, `real` and `conclusions` in decisions, with the kinds that go with them; `removedPictures` and `unusedPictures` in the manifest; `brought` in the writing history |
| 1.3 | `board.json`, the pinboard; `pages` in the project |

**A book says 1.3 only if it uses something of 1.3:** if it or one of its versions has a board, or chosen pages. Otherwise it is written as 1.2, byte for byte as before. A program that only knows 1.2 would keep `pages` without the number too. The book has it all the same, so that the number always says what can be inside.

**A program that only knows 1.2** opens and saves such a book and carries the board, its files and `pages` along byte for byte. It leaves the board out of the versions it makes, but not `pages`, and removes no picture from such a book. It doesn't announce a board that is still to come; when it arrives, it is there. Unsaved writing of a newer build that ended in a crash becomes a separate copy when the older one opens the book.

## Checked on paper for later

Nothing here is built. Each fits as a minor version, without changing what exists.

| Later | How it would fit | Take care |
|---|---|---|
| **Margin comments** on a passage | Decisions of a new kind, with the comment in `answer` and new fields for who made it, its sources and whether it was looked at. | A list of their own would not follow the words in an older program. |
| **Suggested wording** beside a passage | A decision of a new kind, with its passage and a new field for the wording. | It is not text of the book: not counted, exported or read by the memory. |
| **People and places shared in a series** | Each book keeps its own item, with a new field naming the shared identity, and the project names its series. Each book opens alone. Copying a person to another project gives a new item with the same shared identity. | The shared identity is a link, not the item's own. Facts kept once for all books need a file of their own beside them. |
| **Scripts with page conventions** | The kinds of paragraph exist. Page layout belongs to the form and is worked out. Scene numbers go on the scene, dual dialogue on the paragraph. | Locked pages need marks that follow the words, so they are passages in decisions. |

## The view in the editor

`ProjectText` turns a section into AppKit attributed text and back. The model is the truth; the text on screen is a view of it.

- Every paragraph ends in one line break, the last one too. That character holds the paragraph's identity even when the paragraph is empty. **App:** the caret must not go past the last one.
- Three attributes carry the data: `project.paragraph`, `project.marks` and `project.element`. Fonts and colours are for show and are never read back.
- Edits go through the model, as a range and a replacement. Reading the whole view back is the fallback. It cannot always tell where a deleted scene break was, so when in doubt it keeps the break.
- **App:** undo belongs to the model. The text view's own undo must be off.
