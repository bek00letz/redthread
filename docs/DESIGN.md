# Design

## While someone writes

Decided by the author: the worry is not how many things the app can do, but drowning people who just want to write in distractions. Every feature has to pass these, new or old.

1. **While someone types, nothing appears, moves, counts or changes colour outside their sentence.** The only exception is words at risk.
2. **What isn't urgent waits** for the next opening or until it is asked for, and leaves at the first letter.
3. **The app never opens a question, a card or a board by itself.**
4. **A feature is invisible until it is first used.**
5. **The writing window has five buttons and one line of text.** Something new replaces one of them, or lives in the side panel or in one separate room for the story. Another button isn't forbidden, but it has to be a good one: useful in most writing sessions, with no better home, and the author has seen it and said yes.

What follows from them:

- **There is no "Edited" under the title.** The app saves by itself. Only a save that fails is worth a word.
- **Spelling is marked in a pause,** never while the word or the sentence is being written. The names of the book are never marked, and a word the author ignores stays ignored in this book, until they take it back with a right click. What is switched off in the Edit menu stays off.
- **The word count and the names of untitled scenes** follow after five seconds of rest, or at once when the author turns to the app: a click, a menu, a shortcut. Moving the pointer is no reason. A row the author adds, moves or deletes is there at once, because they did that on purpose.
- **One bar above the page, and two kinds of message.** Words at risk come with the next pause and stay until it is solved. Only when words are being lost at that moment does a message come in the middle of a word. Everything else is news: it shows when the book is opened, or when the author turns to the app, and is gone for good at the first letter. The line being written stays where it is.

**"Show only the page while writing"** is an item in the View menu with a check mark, for the whole app and off until the author chooses it. Asked for by the author as an option.

- After a few seconds of steady typing the buttons, the title, the sidebar and the side panel fade out slowly. The page stays exactly where it is, and so does a second page with the line between them.
- They are back quickly at a click, with Escape, with a shortcut that doesn't edit the words, when a menu, a panel or a sheet opens, when the keyboard goes somewhere else, and when another window is in front.
- **A pause in typing, a pointer that moves and scrolling are no reason.** Decided by the author after trying it: they stopped, moved the mouse, nothing came back, and it was better that way.
- A click on something faded only brings it back. It never presses a button or opens a chapter nobody can see, and nothing faded shows a tip. A click on the page also puts the cursor there, as always.
- Words at risk are never faded, and bring everything back at once.
- Never with VoiceOver, Switch Control or Full Keyboard Access, and switching one of them on brings everything back. With Reduce Motion it is a short cross-fade.

## Colour

Chosen by the author from mockups.

| Role | Light | Dark |
|---|---|---|
| Accent fill: selection, main button | `#CDC2F2` | `#CDC2F2` |
| Text and icons on the accent | `#33265F` | `#33265F` |
| Accent as a line or caret on the page | `#7A68C4` | `#CDC2F2` |
| Sidebar tint | `#F6F4FC` | `#27252F` |
| Thread, on the Board only | `#C0392F` | `#E8695E` |

- **Lavender is the only accent.** White text never goes on it.
- Lavender itself is too pale to carry meaning on a white page. Use the deeper line colour there.
- **Red belongs to the Board,** for the thread and the X on someone who has died. The app icon is the one exception. Destructive actions use the system red, always with a word or icon, never colour alone.
- The accent is the app's own, but someone who picks another accent colour in System Settings gets theirs.

## The writing page

Decided by the author from pictures of the first window.

- **The book-style serif lettering stays.**
- **Paragraphs have a small gap between them while writing,** not a first-line indent. Paper is different, see below.

## Pages on paper

The author has seen pictures of the first pages and is happy with them. First lines were their decision.

- **First lines are set in, and there is no gap between paragraphs.** This is the rule for prose on every page, as a manuscript and as a book, and there is no setting for it. In a book the first paragraph of a chapter or scene starts at the edge. In a manuscript every one is set in, as editors expect.

The rest is a proposal the author can overrule:

- **Two kinds of pages,** and a script has its own ([SCRIPTS.md](SCRIPTS.md#pages)). Manuscript comes first: double spaced, on A4 or US Letter by region, with author, title and number on every sheet. Book pages are A5, or 5.5 × 8.5 inches in the United States. The size is the only other choice.
- **The letters of a book are STIX Two Text,** those of a manuscript Times New Roman.
- **The line above a title says "Chapter 3"** unless the title does. In other languages than English it is only the number, because the app has no words of its own there yet. The small line on the writing page follows the same rule. Neither says "Story 2" or "Dedication": a book doesn't. The sidebar still does.
- **A title page is made from title and author** if there is none, or if nothing is written on it yet. It has no number.
- **Between two scenes** a book has an empty line, and a sign only where that would fall on the edge of a page. A manuscript always has "* * *".
- **A dedication, a motto and the name of a part stand alone,** in a book always on the right, with an empty back. The first chapter begins on the right too.
- **A picture stands where it is in the text, with its caption.** If it doesn't fit below the last paragraph, it goes to the top of the next page and leaves the room empty, because the words before it may be about it.
- **An e-book looks like a book page as far as that goes,** and leaves the font, the size and the colours to whoever reads. There is nothing to choose. Between two scenes it always has a sign, because a page can end anywhere and an empty line there would be missed. Pictures stand on white, also on a dark page.
- **Printing and saving a PDF or an e-book never hold up writing.** Only what takes longer than a second is mentioned, in the bar above the page.

## Styles, moving and deleting

Decided by the author from pictures of the working app.

- **A quote has quotation marks,** besides being set in and slightly smaller. The app puts them there, in the style of the text's language. The author doesn't type them, and typing them anyway never doubles them. They are part of how a quote looks everywhere: on the page, printed and exported.
- **A letter** has a line down its side.
- **Moving is dragging.** There are no menu items for moving up, down or to Not placed, neither in the menu bar nor in the menu of a row. While something is dragged, Not placed is always there to drop it on, also when it is empty. ⌃⌘↑ and ⌃⌘↓ move what is selected in the sidebar up and down, from the sidebar and while writing. They were chosen because they mean nothing else in text. Past the end of the book the next step is Not placed, also when there is none yet, and one step up brings the row back. VoiceOver offers the same moves and "Move to Not placed" from anywhere, because not everyone can drag.
- **Deleting doesn't ask first.** Undo brings everything back.
- **Several rows selected with Command or Shift are one thing for every command.** `Rows` decides which rows are meant and what can be done with them, and the menus, the keys, dragging and VoiceOver all ask it. A command on one of the selected rows is about all of them, and one on any other row only about that row.
  - **All of them or none.** A command does the same to every selected row with one undo, or it is grey. Nothing is ever done to only some of them. Rename and "Open beside" make sense for one row only, so they are grey for several, and their keys do nothing.
  - **They move as one block** and stay in their order. They can go where every one of them can: chapters into a part, scenes into a chapter, a part and a chapter only side by side. A scene and a chapter share only Not placed. A scene that stands alone there can go along with either. If other rows are between them, the first step up starts from the first of them and the first step down from the last, and then they are together. Afterwards they are still selected.
  - **Everything can be deleted,** also the last chapter of a book. Only what can't be read stays, and then so does whatever is selected with it.
  - **What is inside a selected row counts with that row.** A part takes its chapters along when it moves, and a chapter its scenes, also when it is deleted. Deleting a part never deletes its chapters, so those that are selected with it go, and the others stay.
  - **Labels are for each row,** so every selected one gets it. A dash in the menu says that only some have it.
  - The menu bar and Undo say how many: "Delete 3 chapters".

## Holes

Chosen by the author, for writing on when something isn't known yet: a name, a smell, a whole argument. The details are a proposal they can overrule.

- **[what is missing] in the text is a hole.** The closing bracket makes it. It gets a pale lavender ground, its brackets go pale, and nothing moves. It can be as long as a paragraph. The brackets are the author's own characters and stay reachable for the cursor.
- **These are no holes:** empty brackets, a reference such as [12], brackets without their other half in the same paragraph, and a stage direction or an aside in brackets in a script. Within brackets in brackets, the outer pair is the hole.
- **The first click on a hole selects it,** so the next letter takes its place, and one undo brings it back. The second click goes into its own words. This is the only place where the app offers words for replacing, because the author made them for that. Everywhere else, looking is never a selection.
- **"Not a hole"** in the menu of a right click makes real brackets ordinary again.
- **The list "Holes" is the third page of the inspector,** and an item in the View menu. Neither exists before the first hole does, and both come only when the author turns to the app. Each row has the words and the chapter. A click goes there and offers the hole, the arrow keys only look. No number, no reminder.
- **Before exporting, one question** says that something is still open: export anyway, show it, or cancel. In the file a hole stands as on the page, brackets and all, so nothing is missing without a sign. Printing asks the same.
- **The app never fills one and never suggests how.** Holes are not counted as words, not spelled, and not read: "[his father's name]" is no fact.

## Loose scenes

- **Selected words can wait as a scene of their own** under Not placed: "Set as loose scene" in the menu of a right click and in the Section menu, or by dragging them anywhere onto the sidebar. A line or a ring shows that they go to Not placed. There is no "New loose scene".
- **What stays reads on.** Whole paragraphs leave no gap, half a paragraph leaves no double space, and the author stays on their page with the cursor where the words were.
- **Words out of several scenes become as many loose scenes,** because the author parted them. A whole scene keeps its title, note and label.
- From there it is dragged to its place like any scene.

## Buttons for writing

Asked for by the author: everything that can be typed as a sign, such as `***`, also has a button. Nobody needs to know the signs. The arrangement is the coordinator's proposal.

- **Aa** in the toolbar opens the text styles, each shown the way it looks on the page, with bold and italic on top. The style the cursor is in is marked. It offers what the project's form offers, from the same list as the Format menu. In a page of script inside a book there are a few rows more ([SCRIPTS.md](SCRIPTS.md#a-script-inside-a-novel)).
- **New scene** is a button of its own beside it, because it is used most.
- **+** adds parts of the book, and only that: no scene, which has its own button, and nothing the book has already. The Section menu has those.
- **The same panel opens at the cursor when called,** by a shortcut or from the right-click menu, and beside the selection if there is one. It adds "New scene". It is one panel opened in two places, never a second set of controls. It works with the arrow keys, Return and Escape, and leaves the cursor where it was.
- **It never opens by itself,** not even when text is selected. There is no "/" menu, because a slash is a character in a book.
- The shortcut is not decided. Until the author picks one it is ⌘/, defined in one place.
- The help with wording is called from here too, once it is switched on: "Another word", or "Another way to say this". It then stands beside the page ([MODELS.md](MODELS.md#help-with-wording)).
- Pointing at a button shows its name and shortcut. In a narrow window the buttons stay, and the title gives way.

## Small buttons and hints

- **No button opens a menu with a single entry.** It does that one thing itself, with its own sign and its words as the hint. "…" is for several, and is not there when there is nothing. `NSMenu.open` and `NSButton.stand(for:)` see to it, and a check in Tools/PackageChecks keeps every other way out.
- **A hint repeats words only where they are cut off.** `CutLabel` knows. A hint that says more than the row does always comes.

## In my head, and Where was I?

The coordinator's brief; the arrangement is a proposal the author can overrule.

- **The inspector is the panel at the right,** in the colour of the sidebar. ⌥⌘I or its button shows it. It has two pages, chosen at its top: "In my head", with the name of the scene below and one free text, and "People and places". A third, "Holes", is there while something is left open.
- **It can't be taken for the book.** The page is paper with the book's letters. The note is on the tint, in the letters of the Mac, a little smaller. Empty, it says "What you picture here. It stays out of the book."
- ⌥⌘→ goes into the note, as ⌥⌘← goes to the sidebar. Escape goes back to the page. Opening the panel leaves the cursor where it is.
- **The sidebar has no sign for a scene with a note.** A row already has a label and the sign for not written. One more on some rows would make the others look unfinished, and a note is not a task. It shows as soon as the author is in the scene.
- **After a week away, one line above the page** says when they last wrote, with the button "Where was I?". It says a date and not how long that is, and it never opens anything by itself. It slides away with the first letter or once its button is pressed, because the panel says the same from then on. The View menu brings the list back at any time. The words being read stay where they are.
- **"Where was I?" takes the place of the note** and lists three scenes at most: the name, the author's last sentences in the book's letters, and their note in the Mac's. A click goes there to write. The arrow keys only look, and Return goes there to write. "In my head" at the top, or Escape, leads back, also to where the author wrote.
- No summary, praise, counts or streaks.
- **Help with wording borrows the inspector's place,** and gives it back as it was. In a window without room for it, it stands below the page, which keeps its width.
- **In a narrow window** the sidebar and the inspector take turns, and the page keeps its room for as long as it can. At 380 points the panel takes half. The find bar then has the field on a line of its own and smaller buttons below it, without the arrows: Return and the Edit menu go on to the next one.

## Two pages side by side

The coordinator's brief; the details are proposals the author can overrule.

- **To read one chapter while writing another.** Both are real pages with one undo, and the same chapter can stand on both sides. Words written on one side show on the other at once, and the lines being read there stay where they are.
- **Opening:** "Open beside" in the menu of a row, a click on a row with Option, a row dropped on the right half of the page, or ⌃⌘P in the View menu, which brings back the last second page. In the list, ⌥Return. There is no button for it in the toolbar.
- **Dropping can't be taken for moving.** A chapter moves only inside the list, where a line shows its new place. Over the page, the half it would open in is tinted and says "Open beside". The left half does nothing.
- **Opening leaves the cursor where it is.** A click on the other page, or ⌥⌘P, goes there.
- **A thin line in the accent colour under the strip of a page says that it has the keyboard.** The strip names the chapter once its title is scrolled away. The other page has only a hairline there.
- **Each page has its own close button, always in the same place,** and it closes that page. If the author was in it, they go on in the other one, where they last were. ⌃⌘P closes the page without the keyboard, so whoever writes stays where they are.
- **Only where both have a comfortable width.** The sidebar and the inspector make room. If that isn't enough, one sentence says so, and the page is there as soon as the window is wide enough. In a narrower window ⌥⌘P changes from one to the other.
- **The line between them** can be dragged as far as both keep their width. A double-click makes them equal.

## Labels and word count

Decided by the author from drawings.

- **A label is a small upright coloured mark in front of the scene's name** in the sidebar. The name keeps its full width, and names line up whether or not a scene has a label.
- Colour is never the only sign: pointing at the mark shows the label's name, VoiceOver reads it, and the list can be filtered by it.
- Names and colours are the author's, chosen the same way as for board kinds.
- **A scene has one label and any number of storylines.** In the same menu, choosing another label replaces the one before, and choosing a storyline adds it. The mark shows the first. Pointing at it, VoiceOver, the ticks and the filter know all of them.
- **Until a label is used,** there is one item, "Label", in the menus, with everything inside. The filter and its rows in the View menu come with the first label.
- **The word count sits at the bottom of the sidebar,** small and grey: "1,240 words in this chapter", or "1,240 of 2,000" with a target. The whole line is the button, so it stays under the pointer when the words change. No progress bar and no celebration. It opens a small panel of plain numbers. A box for a target is there only where the author clicks to set one.

## The writing history

How much was written each day and where in the book. Off to the side, for the author only.

- **It is behind "Today" in the word count,** and "Writing history" in the View menu opens it directly. Both share one small panel: it is looked at for a moment and goes when the author writes on. A window of its own would have to be put away, and with two books open nobody would know whose it is. The price is that it can't stay open beside the page.
- **A list of days, newest first, by month.** Each day has two columns of numbers, added and deleted. A click opens the day to its chapters, and a click on a chapter goes there. What was deleted since is one line, "No longer in the book".
- **Added is everything that is new,** so a day with only pasting is not an empty day. If some of it was brought in, the open day begins with one quiet line: "312 written, 4,200 brought in". Without that there is nothing to tell apart, and no line.
- **The daily target counts only what the author writes.** The word count panel says so, but only once there is a daily target.
- **Nothing is judged.** The two numbers stand side by side in the same colour. There is no minus and no sum, so a day of revising is a day like any other. Days without writing are not there. No streaks, averages, charts, praise or missed targets.
- **The panel keeps its size while it is open,** as wide as the longest date in the author's language.
- An empty list says why in one sentence. In a book from a Word file it says that those words came from elsewhere. A book opened from one now has them on its first day.

## The library

Decided by the author from drawings: a list, read from top to bottom.

- **Each row** has a small cover, the title, where the author was ("You were in “The crossing”"), the word count and when it was last worked on. Latest first.
- The cover is a pastel until the author adds artwork.
- **The app still opens at the last line.** The library is for choosing another book.
- **A book only in iCloud** says so and downloads when opened.
- **A missing file keeps its row,** with "Find it…". It never disappears by itself.
- Taking a book off the list never touches its file.

## Opening a Word or Pages document

Decided by the author: it depends on the day. Someone in the mood to write wants to dive in, someone moving over from another app wants to look it over first. So the app asks.

- **A small dialog** says what was found ("12 chapters, 48,210 words") and offers **Start writing** and **Look it over first**, with "Don't ask again". Ticking it remembers the button that is then chosen.
- **Look it over first** shows the chapters and scenes that were found, to rename, join, split, move or leave out, and the list of what didn't come across. Then it makes the book.
- **Start writing** opens the book at once. A bar above the page says what was found and what didn't come across, with a button that opens the same view for looking it over. It shows only this first time and leaves at the first letter. "Look over chapters and scenes" in the File menu leads there at any time, so a quick choice is never a wrong one.
- **"Don't ask again" can be undone** in the app's settings.
- If the app can't tell whether blank lines are scene breaks, it asks that one question in the same dialog, with an example from the text. That question is asked whenever it matters, also after "Don't ask again".
- **A Pages document opens in the same way.** Pages has to be on the Mac: it makes a Word copy out of sight, and the author allows that once. Pages never comes to the front by itself, and one that was open stays as it was.
- **A Fountain file opens in the same way,** counted in scenes instead of chapters.
- The file itself is never changed. The list of what didn't come across can be read and copied.
- **At first only the marks in the file count:** headings, chapter names, new pages, signs such as `***`, rare blank lines. Nothing has read the story yet. Once the memory has, it can offer places that might begin a new scene, such as a jump in time or a change of place. It offers them only in the view for looking over, with the reason, and never splits anything itself.

**Two steps, and only the second is slow.** Opening the file gives the text, chapters and scenes. Then the memory reads the book for people, places and dates, which can take most of an hour for a long one.

- The author can write from the moment the text is there. The reading never blocks, slows typing or moves the page.
- **Nothing in the writing window shows it.** No sign beside the word count, no bar and no message when it is done. Whoever wants to know how far it is finds that where the people and places are, with a way to pause it.
- The chapter the author is in is read first, then its neighbours. What was found appears as it comes.
- It goes on where it left off after quitting. It waits on low battery, in Low Power Mode and when the Mac is hot.
- Opening the file itself shows progress only if it takes longer than about a second, with a way to cancel.

## Looking back at older versions

Decided by the author from drawings: one page with the changes marked in it, and the versions in a list beside it.

- **The list** starts with "Now", then the versions, newest first, each with its name, date and word count.
- **On the page,** words that were cut since are crossed out and words that were added are highlighted, each where it happened. Colour is never the only sign, and VoiceOver says "cut" and "added".
- **A chapter that was mostly rewritten** shows the old text clean, without marks, and says so. The marks can be turned on or off for any chapter.
- **"Bring back this chapter"** is on the page. Bringing back the whole book is a separate command.
- What is there now is saved as a version first, and bringing something back is one undo.
- Looking changes nothing. Leaving returns the author to the line they were on.
- In a narrow window the list becomes a menu above the page.

## Find and replace

- **In the chapter,** a slim bar above the page. **In the whole project,** a list in the sidebar's place, so the page stays in view beside it. Done leads back to the chapters.
- **The list** goes chapter by chapter in reading order. Each row is a sentence with the words heavy and underlined. A title, footnote or caption says that it is one.
- **On the page** every place has a thin frame and the current one a strong frame. A selection has no frame, words of an older version have a line, and spelling has dots, so nobody has to tell colours apart. A footnote's number stands for its text, and a picture for its caption.
- **Replacing is off until it is asked for,** in the same place. Every row then shows the sentence as it will be, with a mark to leave it out, and the button says how many.
- **An empty field decides nothing.** The sentences stay as they are and the button is off. “Remove the words”, under the field, takes them out instead: then the rows cross them out and the buttons say “Remove”. Typing new words ends that.
- **A capital stays a capital,** unless Match case is on. The bar says in one line what each spelling becomes.
- **Two options and no more:** Match case and Whole words, behind the magnifier and in Edit, Find.
- Return in the list's field goes to the next place and never replaces.
- **Undo while typing in a field is about the field.** Right after replacing it takes the replacement back, wherever the cursor is. The menu says which: “Undo typing”, “Undo replace 13”.
- "Looking…" comes only after half a second.

## Rename everywhere

- **It asks as little as it can.** A list that asks about everything is answered without reading. So one question stands for every plain place, and only what has a reason of its own is asked by itself, with the reason below it.
- **"To check" is open, "Sure" is closed** as long as there is something to check. Every row shows its sentence as it will be.
- **The button always says "Change everywhere".** While places are unanswered, the line above it says how many stay as they are.
- Y and N answer the chosen row, Space turns its answer round, and Return leads to the place.

## Board cards

Decided by the author: cards are coloured by kind, and both kinds and colours can be assigned.

- **Starting kinds:** person (lavender), place (pistachio), open question (butter). Everything the app finds gets a kind by itself.
- **The author can** rename a kind, change its colour or icon, add their own (a clue, an object, a theme), and give any card a different kind.
- **Colour belongs to the kind, not the card.** Changing a kind's colour changes every card of that kind, everywhere it appears.
- **An author's choice wins** over what the app inferred, and survives later readings.
- **Colours come from a set of pastels** that stay readable in light and dark, with a custom colour as well. A custom colour is adjusted for each mode so the text on it always reads clearly.
- Every kind has an icon and a name, so nothing depends on colour alone.
- Removing a kind asks which kind its cards should become. Cards are never deleted with it.
- Kinds are saved in the project, so they travel with the file.

## Character and place cards

Decided by the author from mockups.

- **What the author knows first, then the facts, then the scenes, then the names.** The first is what they came for, and it has the same place on every card, however much the book says. The whole card scrolls as one, and only a question stays at the foot.
- **Facts** are short and labelled, each with its chapter. Clicking one goes to its sentence.
- **What is only concluded says so.** "Short" stands in the letters of the app, not of the book, and below it "Concluded from" with the author's words. Everything else about the row is the same.
- **In your head** is a part of the same card, for what the author knows and has not written. Each note says whether it is on the page yet.
  - **There is always one more line,** "Write what you know about Mika…". A click, and they write right there on a yellow note that grows with the words. Escape or a click elsewhere ends it, and an empty one leaves nothing behind. It is one line, never a form.
  - A note that is there already is written in its place too. A long one is cut after eight lines and ends with "…", so nobody takes a part for the whole.
- **From the page to a card:** a right click on a name has "Show Mika’s card" on top, whichever of their names it is. ⌃⌘C with the cursor in a name does the same, and elsewhere opens the list. Where several have the name and nobody knows who is meant, both lead to where the author can say so.
- **Words of the page go on a card without opening it:** "Add to a card" in a right click, with whoever the paragraph is about first, and then what the words are about. The bar says where they went, and the page stays as it is. A card without facts says that this is how one comes there.
- **None of this shows itself on the page.** It is in the menu of a right click, and nowhere before.
- **Doubt is a question on the card,** such as "Is this about Ilse?", with Yes and No. It never interrupts writing. A question that asks who can also be answered with anybody it didn't think of, behind "Someone else…". If there is only one, the button says the name: "No, Tobin" (`CardChoices(besides:)`, `BookQuestion.canMean`).
- **A small × on every question** is for not wanting it, whatever the reason: it doesn't matter, it is about something else, or the app misread. It is not asked again unless those words change, and undo brings it back. It takes nothing off the card. Leaving the card without an answer is "not now", so that needs no button: the question is there the next time.
- **A contradiction shows both sentences.** Clicking the wrong one goes there to change it. "Both are right" and the × are the only buttons.
- **A wrong fact goes with its own "…",** as "not about" somebody or "misread". That ends every question built on it. The words in the book are never touched.
- A place card adds look, sound, smell and what has not been described, and shows what it is inside of and what it holds.
- **People and places change during the story.** The card shows them as they are at the point being worked on. What the chapters after that say is below, paler, under "Later". The order is that of the text. Something told as earlier stays above, wherever it is written. So do family and where somebody comes from: they were true all along.
- Later, with pictures: the author can put their own sketch, floor plan or photo on a place card.

What is there now. The notes in the author's head, rename and the boards are not.

- **People and places are the second page of the inspector,** next to the text. People come first, then places, then what could be either, each in the order of the story. A card opens in the place of the list. Escape goes back to the list, and from there to the page.
- **Clicking a fact shows its words on the page.** They flash as a found word does on the Mac and keep a frame while the author looks, but are never selected. The page moves only if they can't be seen. The keyboard stays in the card, so the arrow keys go from fact to fact. Escape leads back to where the author last wrote, with nothing selected. A sentence in a question that asks for a change is the exception: a click puts the caret at its end.
- **The question is at the foot of the card,** below the facts, so it moves none of them when it comes or goes. The one that is shown stays until it is answered or its words change. The list has no sign that there are questions, and no count.
- **One question each time a card is opened.** After an answer its place closes calmly, so nothing new arrives under the pointer. The next one waits until the card is opened again.
- **While the author writes, nothing here moves, changes or asks.** An open list or card stays as it is, also when the reading finds something. It comes up to date when they turn to the app.
- **People and places never opens by itself.** When a book opens, only the author's own note can be there again. The rest is opened by hand and begins with the list. The card is remembered until the book is closed.
- **"Later" is as readable as the lines below a fact,** at least 5.7 to 1. With more contrast switched on, its words are as dark as all others and only the heading sets them apart. VoiceOver says "Later" with each. What is later is decided when the author turns to the card, so nothing changes places under their pointer. Chapters without a place in the book are neither before nor after.
- **Dropping somebody on somebody else in the list makes them one.** The row they would join is framed and says what will happen: "Will also be called Mika". It keeps its name as the heading. Without a mouse, "This is the same person as…" is in the "…" of the card and in the menu of a right click, with everybody it can be, the likeliest first. Everything either of them had is on the one card, and what was in the author's head about both is one note. One undo takes it back, and later "“Mika” is somebody else" beside the name does. A person is never joined with a place, and somebody of unknown kind goes with either.
- **Whoever tells the book by "I" has a card like everybody else.** As long as nobody knows who it is, it is called "The narrator" and comes first under People, and its line says what they tell. "This is…" in the "…" says who it is, and so does dropping somebody on it. From then on it is that person's card, with all the narrator said of themselves. "I" is never shown as a name.
- **Who tells a chapter can be said of the chapter itself.** A right click on it in the sidebar has "Told by": whoever is likeliest, "Somebody else…" with everybody in the book and room for a new name, and "Let the app work it out". The first line says who it seems to be, or that the author said it. Nothing asks for it, and no button or mark is in sight.
  - It is about that chapter only, also before it has any text. On the narrator's card the same answer is about all they tell.
  - Several selected chapters, or a part, are set at once, with one undo. While several are selected the page stays.
  - The Section menu has the same beside Rename and Delete, so it can be found without a right click. It is grey where nobody says "I", such as in a dedication, for a scene, and until the book is read.
  - It is about who says "I". A chapter told by "she" that stays with one person is something else and has no command.
- **"In the book" leads through the scenes somebody is in,** below the facts. Each is a sentence of the book that says what they do there, word for word, and quietly below it the chapter, where they are and who is with them. It shows the last three up to the chapter the author is in, and "All 12 scenes" shows the rest. On the card of a place it is who was there, and when.
  - A click leads to the sentence. ⌘G and ⇧⌘G then go from scene to scene, not from word to word, also to those the card doesn't show.
  - If they stay away for long after a scene, a quiet line says so: "Away for 7 scenes". It is no warning. What is long depends on the length of the book.
  - Whoever is in a single scene has no such list, because where that is stands there already. Where the book isn't clear, the scene is left out: "he" alone brings nobody into one.
  - The card and the boards are made from the same scenes (SCENES.md), so they never say different things.
- **One name is no section of the card.** It is the heading already, so how often it is in the book and where first is the first line under "In the book". From two names on, "Names" is a section at the end.
- **The loupe beside a line shows it in the book.** For a name it opens the list of the whole project, with every place where it is written like that, and Escape leads back to the card. The number beside the name is the number in that list. It counts the name, not the person: nobody claims to have counted "he" or "her father". For a fact it goes to the sentence, and to the next one if the book says it several times. ⌘G and ⇧⌘G do the same.
- **The author has the last word on every line.** "…" on a fact puts it under another heading, takes it off this card, or says it was misread. "+" adds the words selected on the page, and is only there when some are. "…" beside the name says that this is a place, a person or neither.
- **Every line in "…" beside the name is something the author says or does,** and true for anybody as long as nobody chose it. What the app suspects is a question on the card, or stands on the page that opens: "Two people called Tom".
- **People with one name are told apart in the place of the card.** "…" beside the name has "Somebody else is called Tom too…", and so does the answer to "Is Tom one person or two?". Every place is filled in with whoever the book seems to mean, chapter by chapter, and a chapter is open only if something in it isn't clear. One word settles a chapter or a place, the places nearby follow, and what the author said themselves has "You said so" beside it. Nothing is kept before "Keep apart". Escape leaves everything as it was. What stays unclear is on no card. Every choice has one more, "Another Tom", because families use a name again and again. With more than two, the "…" joins any two of them, or all.
- **Each of them has something to be told apart by:** what the text calls them ("Old Tom"), or the first thing it says of one ("red hair"), or the chapter they come from. Never a number.
- **What the author said is never dropped in silence.** If the words they said it about are gone, the answer waits as quiet text at the end of the card under "No longer in the text". It has no button. A right click puts it on the words selected on the page, goes to where the old ones were, or lets it go. What has no card, such as a date or somebody who went with the words, waits at the end of the list. It asks for nothing and has no count. A chapter that can’t be opened says nothing about its words, so nothing is called gone because of it.
- **A list is as wide when it scrolls as when it doesn't,** also with scroll bars always shown. The bar is in the margin beside the rows.
- **Nothing jumps while the book is read.** The row the author is at stays where it is and the others make room. How far the reading is has its line under the heading, whose room is always kept.
- **It says what is missing, never as a warning.** No language model on this Mac, a language only partly understood, and chapters that can't be opened are each one quiet sentence below the list. Whoever chose another model for names, or none, doesn't hear about the Mac's. Facts whose paragraph is being read again are a little paler.

## Models

[MODELS.md](MODELS.md) says how it works and why.

- **Nobody is shown a choice they didn't look for.** Before a model is added there is a page in Settings with three sentences and a button, and nothing else anywhere.
- **Where the reading is, one quiet line says who reads,** with Change beside it. Below it is one thing at a time: a button that says how much it would read, or what stopped it and the one or two steps that help.
- **The question before a book is sent is one page:** what goes, what stays, how much, and what the service says about it. "Not now" is as easy as yes, and Return doesn't press yes.
- **A key is dots from the first letter on,** and is never shown again, only replaced. The app doesn't read or empty the clipboard.
- **A model's trouble is never over the page.** It has no colour of alarm, no badge and no sound.

## Four boards, not one

Decided by the author. One Board entry in the sidebar, with a switch at the top. Each board answers one question, so each picture stays simple.

- **People: who are they to each other?** A family tree, with a different line for ties that aren't family. Family lines always show; other ties show for the person who is picked. Someone implied but never named, such as a father, keeps an open place. Someone who has died is marked with a red X through the box and when it happened. The tree shows the point in the story being worked on, so the X appears only from that chapter. If the dead turn up later, their card has the question, for whenever the author opens it: it may be a flashback, a ghost, or a death the author knows is false. A cast without families is grouped by the scenes people share.
  - Built so far: families, open places, other ties for whoever is picked, and the X, which is the author's word for now and has no chapter. The switch at the top of the board has People, Scenes and Storylines. The map comes into it once it exists. A large cast opens at its beginning, large enough to read, and not all at once. Whoever has no tie stands apart, by how often they appear.
  - Cards say no "Person", because everybody here is one. A word on a line is never cut.
  - A tie is set right where it is seen: the sentence first, then "That’s not right". One the book never says is added by drawing a thread from one to the other and choosing from a short list, or with an own word. Then it is the author's word, as on the card.
- **Scenes: who is where, and with whom?** Like a subway map, with a line for each person and a stop for each scene, from left to right as the book tells it. Where lines meet, people are in the same scene. The red line is whoever is in most scenes. It says who is away for long and who stops before the book does, and never that this is wrong. Called Scenes by the author, because it isn't the plot. How it is found is in [SCENES.md](SCENES.md).
- **Storylines: the whole book as one picture.** The author said yes to it as something to try, and isn't certain yet that this is it. So the book keeps only what would survive another drawing: which scenes are in a storyline, its name, its colour and where it comes out. What it shows and why is in [STORYLINES.md](STORYLINES.md).
  - Chapters go down, as tall as their text is long. That is there without any work, also in a book without people, and the Board entry comes with the first words.
  - A storyline is a line with a dot at each of its scenes and a tick where it comes out. One that doesn't runs on to "Still open". It shows and never grades, and nothing else in the app asks for storylines.
  - A first click on a dot only picks its storyline, and the others step back. From then on there is a ring at every scene, and a click chooses. So nobody changes their book by looking at it.
  - The names of scenes go first where there is no room, because a novel has to be seen as a whole.
- **Map: where is everything?** Placed from what the sentences say about distance and direction. Two exact statements fix a place, vague ones only suggest an area, and the drawing shows which. Statements that can't all be true are shown together. The author can move anything by hand, and that wins. A sparse map may mean the setting isn't described yet, or that the reading missed it, so it never blames the author.

## The pinboard

Decided by the author. Their reason leads every later choice: "This is more like the research place, where stuff comes in from the outside. The people, plot and map are more like where stuff goes out from the inside."

- **The app does neither by itself:** it puts nothing on the pinboard, and takes nothing there for the story. By hand both are easy, such as bringing a character onto the pinboard to work on their backstory, or giving a photo of a lighthouse to the Lighthouse.
- **A person, place or scene on the pinboard is the same one, never a copy.** A new name, kind or colour shows there too. If they are deleted, a plain card with the last name stays.
- **A note that belongs to a person or place is the "In your head" note on their card.** It is written once and shown in both places, and it is known as the author's idea, never as something the book says.
- **A thread is a thread.** It may carry a few words. Tying never makes anything belong to anyone.
- **Belonging comes only from dropping on a card or from "Belongs to…".** A person's card on the pinboard takes a pin the same way as their card in the panel. Lying close or overlapping never counts: the card answers visibly first, as a folder does in the Finder, and the pin then goes back to where it lay.
- **It has its own entry in the sidebar, "Pinboard".** It is not a fourth board behind the switch in Board. The entry comes with the first pin. Until then the board is only in the View menu.
- **It opens in place of the page, and going back puts the cursor where it was.** Escape goes back once nothing is picked, and so does anything that leads to the page, such as a chapter in the sidebar. Leaving lets go of what was picked.
- **The strip that shows whom a pin belongs to is always there,** in the colour of that kind, not only while the pin is picked. A pin that belongs to nobody has none.
- **All notes are yellow, like post-its.** There is no colour to choose.
- **Photos and PDFs can be made larger and smaller,** by a corner or with + and -. Their proportions always stay, and nothing snaps.

## Ask me something

The author's idea, for an evening when they feel they should write and have nothing to write. They ask, and get one question from their own book. What they jot down goes on the pinboard, and never into the book. It takes the place of the page while it is open, because it needs the quiet of one.

- **Only when they ask.** One command in the View menu, below "Where was I?", without a shortcut. No button, no reminder, no count, no streaks, and never by itself.
- **One question at a time, and only a question.** It never suggests an answer and never says why it asks. The author's words are never rephrased: they only get a capital, and no question mark of ours. The sentence it comes from stands below it, with an empty gap where the hole is, and a click goes there. Where the hole is all there is, it is the sentence before it. Coming back finds the same question and the note as it was.
- **Two kinds for now:** an open hole, in the author's own words, and "Tell me more about Tobin" for a person who comes up often, or a place the story spends time in, while their card has next to nothing. Often is in more than one scene, so a guard who talks through a single one is left alone. So is a city that is only named, and anybody the reading is unsure about. What the book says about nobody certain counts for everybody it may be about.
- **What is jotted down is a yellow note** that belongs to that person or place, or to the scene of the hole. The hole stays open, because the jotting isn't the text.
- **Another question comes without a word about the one before.** Never the same twice in a row, not always the first in the book, and what was asked lately waits until everything else was.
- **"Don't ask about Tobin" holds for ever,** and is undone like any answer. A hole can only be passed over for now: the author made it.
- **Closing it keeps what is half written.** Without a letter it leaves nothing behind.
- **With nothing to ask it says so in one line,** and makes nothing up.

## Reading as pages

The author has seen pictures and may still change the name, the line below the pages and how they are turned. `View > Read as pages` shows the book as it would be printed, in the place of the writing page. No shortcut for now: ⇧⌘P is Page Setup in other apps.

- **Only for looking.** A double click on a word leads to that word on the writing page, with the caret behind it. On a title it leads to the title, on a hole to the hole.
- **It opens where they were writing,** with a thin line in the outer margin beside that paragraph. The line goes once they read on. Escape, "Back to writing" and the command itself lead back to the caret.
- **As large as fits, two pages side by side,** the first one alone on the right. Where two would be much smaller than one, there is one. Nobody scrolls inside a page. So "Bigger text" is off here.
- **Pages turn** with the arrows, space and ⇧space, Page Up and Down, a wheel, and two fingers, which can catch them on the way. Home and End go to the first and the last. At the end a page gives a little and comes back. With Reduce Motion they just change.
- **The sidebar turns to a chapter's pages,** and marks the one being read. That differs from the pinboard, where it leads to writing. What is on no page, such as a chapter under Not placed, is opened for writing by a click, and passed over with the arrow keys.
- **One line below the pages, only here:** the way back, where one is, and which pages these are. It is the same choice as for printing. Until the author chooses, it shows a book, and that isn't kept.
- **The whole book in small** comes with two fingers pinched together, or with a click on where one is. Escape goes one step back.
- **Holes stand in their brackets, as on paper.** Nobody is asked about them, because nothing leaves the app. Not placed, notes, labels and pinned things never appear.
- **What changes the book leads back or is off:** a new chapter and a search lead back, a new scene and text styles are off.
- **At night the pages are a light grey,** and the ground is dark.

## The board surface

Decided by the author, for the pinboard and all three boards.

- **The ground is plain.** No dots and no grid, so only what the author put there is to be seen.
- **Cards have the colour of their kind.** In dark mode they are a deep shade of it with light words, not the pastel itself.
- **Threads on the pinboard hang a little,** like thread between two pins.
- **Where a thread's words have no room, the thread makes a small loop,** like a real string with a curl in it. It is no symbol: one line of the same thickness and colour that crosses itself once. The words are never gone without a trace, and "the…" is never shown for them. Resting the pointer on the loop or picking the thread shows them all. When there is room again, the thread straightens and they come back.
- **All that fits is in sight,** also when a panel opens, the window gets smaller, somebody new is found, or everybody stands elsewhere because of a tie, an undo or another name. Whoever is picked stays as near as can be to where they were, and cards and view move together. Once the author has moved the view it is theirs, and isn't moved back, unless whoever is picked would leave it. “Show everybody” gives it back to the board.
- **Zoomed far out, a card shows the first name before a name is cut off,** if the book uses it.
- **What is picked has a ring** in the accent colour, with a narrow gap around the card.
- **One line shows where a card falls into line** with another while it is dragged. Between cards of one size there is only one each way, along the edge, so it doesn't run through the words.
- **The red X on someone who has died is softened** and lies behind the words, so the name can still be read.

## App icon

Chosen by the author. The master is `Design/icon.svg`: a page, three notes hanging over its edges, and red thread that dips only slightly between them. Every other version is made from it. Keep the positions of the notes and the tension of the thread.

## Open points

- **Should Find look in the notes too?** It doesn't, because there was no place where a note could be shown. Now there is, in "In my head". Still to decide: whether what was found there is listed apart from the book, and whether replacing may touch notes at all.
