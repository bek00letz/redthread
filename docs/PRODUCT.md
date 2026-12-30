# Product brief

Status: draft for flow review. Nothing is built.

## Who it is for

Someone writing a novel who thinks in scenes, almost like watching a film. They write in bursts, sometimes months apart, and lose track of what they have already said. They want to write, not maintain a database.

## What it is

A book-making app, not a text editor with extras. Think of the script supervisor on a film set: it remembers everything, and speaks when asked.

## Jobs, most important first

1. Open the app and carry on writing where I stopped.
2. Shape a book: parts, chapters, scenes, front and back matter.
3. Rename a person or place everywhere, including possessives, nicknames and other spellings, with the uncertain cases put to me.
4. Move a date and see what follows. One date is the anchor, the others are distances from it, and real history stays fixed.
5. Change a fact about a person or place and see which passages no longer fit.
6. Look up a person or a place and find a card that wrote itself, each fact linked to its sentence.
7. See the whole book as scene cards, and restructure it by dragging.
8. See people, places, clues and questions on a board that draws itself. What I arrange stays where I put it.
9. Jot down what I picture for a scene, and see what never reached the page.
10. Add artwork, maps, ornaments and sketches, and see the result as printed pages.
11. Bring in a Word document. Export Word, EPUB and print.

## Ideas that shape the design

- **Three kinds of gaps.** Hidden on purpose (I know, the reader does not yet). Not decided yet. Slipped through (I thought I wrote it). Only the author can tell them apart, so this is a quiet list opened on demand. It never interrupts a draft.
- **Places are sets.** They nest: country, town, building, room. A card shows look, light, sound, smell, who is there, and what has not been described.
- **In my head / on the page.** Optional rough notes beside what the text establishes.
- **Facts belong to a point in the story.** People change, so a difference is not always a mistake.
- **Found versus mine.** Anything the app inferred looks different from anything the author added, and can be traced, corrected or dismissed for good.
- **More than one language.** Names and lines may appear in another language or alphabet.

## Proposed structure (to be challenged)

- Sidebar: the book's own structure.
- Views: Write, Plan, Board, People, Places, Timeline, Pages.
- Toolbar: Structure (part, chapter, scene break, prologue, epilogue), Front and back (title page, dedication, epigraph, contents, acknowledgements), On the page (drop cap, letter, footnote, another language), Pictures (full page, ornament, map, sketch).

## Models

- Apple's on-device model by default. It may be unavailable, switched off, still downloading, or unable to read the book's language. The app must stay useful without it.
- Optional: an online provider with the author's own key, or a model running locally.
- Online means the text leaves the Mac. Say so plainly and ask for each book.

## Limits

- One author, no collaboration. Mac first. A later iPad version should stay possible.
- The interface is new and native. The engine for analysis, spelling, book files and export comes from Draftline.

## Forms: not everything is a novel

Novels come first, but nothing in the foundations may assume one. Settled before the document format is built:

- **A project has a form.** Prose: novel, novella, short story, story collection, memoir, essays, narrative nonfiction, children's book. Verse. Scripts: screenplay, stage play. The list stays open. The form decides which sections, text elements, toolbar items, page layout and exports are offered. It is data, not separate code paths.
- **A form is a starting point, not a cage.** It can be changed later without losing text, and nothing is forbidden: a novel can hold a poem, a letter or a page of script.
- **Structure is free.** Chapters are optional. A short story may be one unbroken piece, a collection holds separate pieces, an essay has headings rather than scenes.
- **The memory has a scope.** Pieces in a collection may share a world or not. Two people called Anna in two unrelated stories are not one person and not a contradiction.
- **Real or invented.** In memoir and nonfiction, people, places and dates are real. The anchor date cannot be moved freely there, and facts may need a source.
- **Text elements are typed:** paragraph, quote, letter, verse line, footnote, heading, scene heading, action, character cue, dialogue, parenthetical, transition, stage direction.
- **Scripts state what prose implies.** A scene heading names the place and time, and a cue names the speaker. Those facts are read from the elements, with no guessing and no model.
- **Page layout, import and export belong to the form.** Script pages follow strict conventions. Fountain and Final Draft files matter for screenplays. A picture book is laid out by the spread.
- In code, say "project", "section" and "scene" rather than "book" and "chapter" for anything shared.

The first version is tuned for long prose. Tests for the document format include small invented examples of a novel, a collection with separate worlds, an essay without scenes, verse, a screenplay and a stage play, so the others are proven to fit before they are offered.
