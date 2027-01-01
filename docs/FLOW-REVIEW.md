# Flow review before building

Status: recommendations. The five author decisions are still open.

I read the brief, the project rules, Draftline's documents and parts of its code. Nothing was run. "Traced" means I read it in Draftline's code or documents. "Inferred" means I reasoned it out.

## The short version

1. **Seven views become two groups.** The book has three ways to look at it: Write, Scenes, Pages. The story record has four rows: People and places, Board, Timeline, Loose ends.
2. **Scenes, people and places need permanent identities in the file from day one.** Draftline doesn't give scenes one, and remembers corrections to people by name. Settle this first; almost everything else rests on it.
3. **Draftline's Word import silently loses text.** Fix it before anyone brings in a real novel.
4. **Start with a very good place to write.** The story record is built from the text, so chapters written before it exists can be read later. Waiting costs the author nothing.

## Recommended structure

**One window per book. It reopens at the exact line where the author stopped.**

| Part | What is there | Why |
|---|---|---|
| **Sidebar, top** | Front matter, parts, chapters, scenes, back matter, then "Not placed" | This is the book. "Not placed" holds scenes with no home yet, and cut ones. |
| **Sidebar, pinned at the bottom** | People and places, Board, Timeline, Loose ends | Always one click away, however long the book gets. |
| **Toolbar, middle** | Write, Scenes, Pages | The same book seen three ways. Switching keeps your place. |
| **Toolbar, right** | Section, On the page, Picture, search, inspector button | Named by where the new thing goes. |
| **Inspector, closed at first** | Follows what is selected: scene, person, place, picture, or book design in Pages | One panel, no tabs. |

**The navigation rule:** clicking a name in the text brings its card to the inspector. Clicking a Story row takes you there, and Back returns you to the same line.

**Merged or cut from the brief**
- People and Places are one list with a filter.
- "Plan" is now Scenes. A card *is* the scene, not a separate thing to keep up to date.
- "Structure" and "Front and back" are one button, Section. Both add a row to the sidebar.
- Drop caps move to book design in Pages. They are a choice for the whole book.
- Full page, ornament, map and sketch become one picture with a "Show as" choice.

*Later decision: word goals, templates and help with wording are wanted after all, in another shape. See [PRODUCT.md](PRODUCT.md).*

**Leave behind from Draftline:** rewriting tools, style sliders, AI-writing detection, readability scores, word goals and streaks, beat templates, the new-book wizard, and the edition and ISBN records. Rewriting breaks a promise to the author. The rest doesn't serve a listed job.

**Two review patterns, used everywhere**
- **Preview and apply**, for changes the app can make itself, such as a rename.
- **A slim bar above the real page**, for changes only the author can write: "Passage 2 of 7 · Still fits · Next".

Both can be left and resumed. An unfinished one waits in Loose ends.

## Settle before building, most harmful first

1. **Scenes have no permanent identity (traced).** Draftline links a card to a chapter plus a scene *number* (`PlannerLink`, `internal/types/book.go`). Add a scene above and the link can point to the wrong one. Notes, dates and board positions would all inherit this. *Changes stored data.*
2. **Word import loses text without saying so (traced).** `parseDOCXDocument` in `import.go` reads only plain runs of text.
   - It misses unaccepted tracked insertions, link text, tables, footnotes and pictures.
   - It drops blank lines, which many writers use between scenes, and chapters that have a title but no text yet.
   - It returns no warnings.
   - Chapters are found by English style names, so a file from Word in another language may arrive as one long chapter (inferred).
3. **Corrections are remembered by name (traced).** They are re-applied only when the name fits one person. A father and son with the same name would defeat that. Some dismissals are stored outside the book file, so they would not follow it to another Mac. *Changes stored data.*
4. **Several expected pieces don't exist in the engine (traced).**
   - Pictures in the text, and footnotes, in both storage and export.
   - Renaming across the whole book. Find and replace works one chapter at a time.
   - Working out dates. The timeline keeps the book's order and only labels phrases such as "two days later".
   - Apple's on-device model. I found no trace of it.
   - Spelling in any language but English.
5. **"One restorable version" needs grouping (traced, consequence inferred).** History is kept per chapter, up to 1,000 versions per book. A rename across 40 chapters saves about 80, so a dozen renames could push out older history. Save one whole-book version per change.

## The ten journeys

### 1. First launch and import
1. The app opens on an untitled book with the cursor in Chapter 1.
2. One faint line says "Start writing, or open a Word document." It fades at the first letter.
3. Saving starts at once. The name and place are asked for on closing, or when the title is clicked.

**Importing**
1. Drop in the file. It opens as a new book, and the original is untouched.
2. A summary shows the chapters and scenes found, with one question if needed: "Do blank lines separate scenes?"
3. "What didn't come across" lists each loss and where it was.
4. Open the book. The story record fills in later, with no questionnaire.

- **If it fails:** say why, such as a password-protected file, and what to do.
- **Avoids:** a setup wizard, and finding a hole in the novel months later.

### 2. Back after three months
1. The book opens at the same line, ready to type.
2. After more than a week away, one line above the page says "Last here 28 September. Where was I?"
3. Clicking it opens the inspector: the last scenes touched, who, where and when, the author's own last sentences, and their note for the scene.
4. Typing dismisses it.

- It uses the author's words, not a written summary, so it needs no model.
- **If the file moved or is open on another Mac:** say so and offer to find it or open a copy.
- **Avoids:** a dashboard in the way, or rereading the whole book.

### 3. Shaping the book
1. **Part:** Section, then Part. It starts at the current chapter, and its name is ready to type.
2. **Dedication:** Section, then Dedication. It goes to its proper place with the cursor in it. If one exists, the button takes you there.
3. **Scene:** type `***` and Return, or use the shortcut. Titles are optional; the first words stand in.
4. **Picture:** drop it on the page, or use Picture, then set "Show as": in the text, full page, chapter opening, or scene ornament. Sketches can use the Mac's built-in "Insert from iPhone or iPad".
5. Dragging in the sidebar or in Scenes moves the text. One undo puts it back.

- Title page and contents fill themselves in.
- **Avoids:** asking the author where a dedication belongs, and four routes to one picture.

### 4. Renaming a character
Example: Ilse becomes Edda.
1. Choose "Rename everywhere" from the name in the text or on the card.
2. Type the new name. The app lists each *form* once. One question, "Is “Ilse” always Ilse Brandt?", covers every plain use of it.
3. "Sure" is folded up but can be opened. "To check" shows each sentence with Change and Keep.
4. Press "Change everywhere". One undo reverses it all.
5. Anything unanswered stays as it is, and the line above the button says how many.

- **If Edda already exists:** ask whether they are the same person before going on.
- **Puns:** the app can flag likely ones but can't promise to catch them all. Say so, and keep the full list readable.
- **Search everything,** including titles and front matter. Draftline's name finder skips those (traced).
- The old name stays on the card, so a stray "Ilse" typed later is noticed.

### 5. Moving a date, changing a fact
**Date**
1. In Timeline, drag the anchor or type a new date.
2. Preview: "12 scenes move three years later. 2 real events stay."
3. Apply. Only the timeline changes, never the wording.
4. "7 passages to look at" opens the review bar. Later is fine.

**Fact**
1. Edit it on the card.
2. Answer one question: "Was this always true, or does it change from a certain scene?"
3. Step through the passages: edit the sentence, or press "Still fits".

- One undo restores the record and withdraws the list.
- **Avoids:** the app rewriting sentences, and false alarms when a person simply changes.

### 6. The story record
1. The app reads after a pause in typing. Nothing moves or appears beside the page.
2. Cards fill themselves. Found facts carry a link to their sentence. The author's own carry a pencil mark. The difference never relies on color alone.
3. If the author edits a sentence, found facts follow it. The author's own facts never change by themselves; a clash goes to Loose ends.
4. "In my head" is one free note in the inspector for a scene, person or place. "On the page" sits under it. Comparing them happens only when asked.
5. Things noticed wait in **Loose ends** under "To sort". The author files each one:
   - **On purpose**, optionally with the scene where the reader finds out.
   - **Not decided.**
   - **Missed it**, which goes to the passage and clears once it is written.

- "Smell not described" stays on the place card. It would flood Loose ends.
- No badges. A number appears only for a review the author started.
- **Empty:** "People appear here as you write", with a way to add one by hand.

### 7. Scenes, Board and Timeline
Keep all three, because dragging means something different in each:

| Place | Order | Dragging changes |
|---|---|---|
| Scenes | As the reader meets it | The book |
| Timeline | As it happened | The story's dates |
| Board | None | Only the picture |

1. A planned scene is an empty scene with a note. It shows a hollow mark and is left out of exports.
2. Board opens on one person, place or chapter, not the whole cast.
3. New items wait at the edge of the Board. Nothing already placed moves.

- **Avoids:** Draftline's Planner, where every card is typed by hand and then linked. That means writing everything twice.

### 8. Correcting the app
**Two people merged**
1. On the card, choose "Somebody else is called … too".
2. Sentences appear in two suggested piles. Move the wrong ones.
3. Name the second person. The app remembers this through every later reading.

**One person split in two:** choose "Same as" and pick the other card.

**False contradiction,** with both sentences shown:
1. "It changed" records from when.
2. "Someone in the story is wrong" covers lies and mistakes.
3. "The app misread" dismisses it.

- It stays dismissed unless one of the two details changes. A "Dismissed" filter allows second thoughts.

### 9. Choosing a model
1. Nothing is asked at first launch. Writing, structure, search, exact rename and export never need a model.
2. People and places shows one line: "Read by Apple's model on this Mac. Change."
3. If it is unavailable, that line gives the reason and next step:
   - Switched off: open System Settings.
   - Downloading: it will start by itself.
   - This Mac can't run it: choose another.
   - It can't read this language: choose another, or carry on with names only.
4. Adding an online key in Settings sends nothing.
5. Turning it on for a book asks: "Send this book's text to [provider]?" It says what goes, what doesn't, and that sent text can't be called back.
6. Online reading happens only on "Read 3 changed chapters", so cost and sending stay visible.
7. If a key is refused, credit runs out or the network drops, reading pauses, the record stays, and the message appears in Story only.

- **A trap:** Draftline's "local" option accepts any address. If it isn't this Mac, treat it as online and ask.
- Drop Draftline's Claude Code and Codex command-line options, so there is no second route around consent.
- Keep consent on this Mac, per book, not in the file. Copies don't inherit it.

### 10. Pages and exporting
1. Pages shows real spreads. The inspector holds page size, typeface, drop caps and ornaments, with good defaults.
2. Double-click a word to edit it in Write.
3. Export offers Word, EPUB or Print PDF.
4. A short check lists real problems, such as a blurry picture or a missing title. Loose ends never block an export.
5. The sheet says "Your notes and story record are not included." Afterwards it offers "Show in Finder".

- Pages must use the same page-maker as the PDF, or the two will disagree.

## Smallest first version

**Include**
- Opens at the last line, saves by itself, and has whole-book versions to restore.
- The sidebar with parts, chapters, scenes, front and back matter, "Not placed", and dragging.
- The Section button, scene breaks, italics, and marking text as another language.
- An "In my head" note for each scene, and "Where was I?"
- Word import with the honest summary, and Word export as a way out.
- Find and replace across the whole book, with preview. This becomes Rename later.
- Permanent identities for scenes, people and places in the file.

**Then, in order**
1. Scenes, People and places, corrections, full Rename, Loose ends, Apple's model.
2. Pictures, Pages, EPUB and print.
3. Timeline and changed facts, Board, other models.

Don't show buttons for parts that don't exist yet.

## Five decisions for the author

1. **What comes first?** (a) A complete place to write, with the story memory next. (b) The story memory first, beside another writing app. **I'd pick (a).** Changing later: cheap before work starts, wasteful halfway.
2. **Can you type in Pages?** (a) Look only, double-click to edit. (b) Write directly on printed pages, as in Apple's Pages. **I'd pick (a):** calmer, and far less to build. Changing later: expensive.
3. **How much text shows at once?** (a) One chapter, its scenes flowing together. (b) The whole book as one scroll. (c) One scene at a time. **I'd pick (a).** Changing later: moderate, because editing and undo are built around it.
4. **Where do books live?** (a) Ordinary files you can move and back up. (b) A library inside the app, like Notes. **I'd pick (a):** the book is plainly yours. Changing later: moderate to expensive.
5. **How visible are the book tools?** (a) Three toolbar buttons opening small pictured menus. (b) A palette that is always open. **I'd pick (a),** to keep the page quiet. Changing later: cheap.

## Three project rules to clarify

- **"Text stays on the Mac"** isn't literally true if the file is in iCloud Drive. Better: "The app never sends your text anywhere unless you turn on an online model for that book."
- **"Nothing changes the manuscript without a preview"** shouldn't cover dragging a chapter. Limit it to wording changes the author didn't type.
- **44-point targets** suit touch, but would make Mac sidebars and toolbars look oversized. Use standard Mac sizes with the whole row clickable, and 44 on iPad.

## Bug seen in passing

- `parseDOCXDocument` puts Word text into the page code without protecting `&` and `<`, so such text could be damaged. For `break-it`.

## What I couldn't check

- How any of this feels in use, since nothing exists yet.
- How well Draftline or Apple's model finds people, places and facts in real fiction, especially outside English. Test that before designing the cards in detail.
- Whether Draftline's PDF fonts cover other alphabets, and whether its page-maker is fast enough for a live Pages view.
- I read Draftline's documents and selected code, not all of it.
