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
- **Spelling is marked in a pause,** never while the word or the sentence is being written. The names of the book are never marked. What is switched off in the Edit menu stays off.
- **The word count and the names of untitled scenes** follow after five seconds of rest, or at once when the author turns to the app: a pointer that moves, a click, a menu. A row the author adds, moves or deletes is there at once, because they did that on purpose.
- **One bar above the page, and two kinds of message.** Words at risk come with the next pause and stay until it is solved. Only when words are being lost at that moment does a message come in the middle of a word. Everything else is news: it shows when the book is opened, or when the author turns to the app, and is gone for good at the first letter. The line being written stays where it is.

**"Show only the page while writing"** is an item in the View menu with a check mark, for the whole app and off until the author chooses it. Asked for by the author as an option.

- After a few seconds of steady typing the buttons, the title, the sidebar and the side panel fade out slowly. The page stays exactly where it is, and so does a second page with the line between them.
- They are back quickly when the pointer moves, at a click, when a menu, a panel or a sheet opens, when the keyboard goes somewhere else, and when another window is in front. A pause in typing is no reason, because that would flicker.
- What is faded still works: a click does what it always does.
- Words at risk are never faded, and bring everything back at once.
- Never with VoiceOver, Switch Control or Full Keyboard Access. With Reduce Motion it is a short cross-fade.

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
- **Paragraphs have a small gap between them while writing,** not a first-line indent. The printed page is a separate choice, made with the Pages view.

## Styles, moving and deleting

Decided by the author from pictures of the working app.

- **A quote has quotation marks,** besides being set in and slightly smaller. The app puts them there, in the style of the text's language. The author doesn't type them, and typing them anyway never doubles them. They are part of how a quote looks everywhere: on the page, printed and exported.
- **A letter** has a line down its side.
- **Moving is dragging.** There are no menu items for moving up, down or to Not placed, neither in the menu bar nor in the menu of a row. While something is dragged, Not placed is always there to drop it on, also when it is empty. ⌃⌘↑ and ⌃⌘↓ move the row that is marked in the sidebar up and down, from the sidebar and while writing. They were chosen because they mean nothing else in text. VoiceOver offers the same moves, because not everyone can drag.
- **Deleting doesn't ask first.** Undo brings everything back.

## Buttons for writing

Asked for by the author: everything that can be typed as a sign, such as `***`, also has a button. Nobody needs to know the signs. The arrangement is the coordinator's proposal.

- **Aa** in the toolbar opens the text styles, each shown the way it looks on the page, with bold and italic on top. The style the cursor is in is marked. It offers what the project's form offers, from the same list as the Format menu.
- **New scene** is a button of its own beside it, because it is used most.
- **+** adds parts of the book, and only that: no scene, which has its own button, and nothing the book has already. The Section menu has those.
- **The same panel opens at the cursor when called,** by a shortcut or from the right-click menu, and beside the selection if there is one. It adds "New scene". It is one panel opened in two places, never a second set of controls. It works with the arrow keys, Return and Escape, and leaves the cursor where it was.
- **It never opens by itself,** not even when text is selected. There is no "/" menu, because a slash is a character in a book.
- The shortcut is not decided. Until the author picks one it is ⌘/, defined in one place.
- Later the help with wording lives here too: "Another word", "Another way to say this".
- Pointing at a button shows its name and shortcut. In a narrow window the buttons stay, and the title gives way.

## In my head, and Where was I?

The coordinator's brief; the arrangement is a proposal the author can overrule.

- **The inspector is the panel at the right,** in the colour of the sidebar. ⌥⌘I or its button shows it. For now it has one thing: "In my head", with the name of the scene below, and one free text.
- **It can't be taken for the book.** The page is paper with the book's letters. The note is on the tint, in the letters of the Mac, a little smaller. Empty, it says "What you picture here. It stays out of the book."
- ⌥⌘→ goes into the note, as ⌥⌘← goes to the sidebar. Escape goes back to the page. Opening the panel leaves the cursor where it is.
- **The sidebar has no sign for a scene with a note.** A row already has a label and the sign for not written. One more on some rows would make the others look unfinished, and a note is not a task. It shows as soon as the author is in the scene.
- **After a week away, one line above the page** says when they last wrote, with the button "Where was I?". It says a date and not how long that is, and it never opens anything by itself. It slides away with the first letter or once its button is pressed, because the panel says the same from then on. The View menu brings the list back at any time. The words being read stay where they are.
- **"Where was I?" takes the place of the note** and lists three scenes at most: the name, the author's last sentences in the book's letters, and their note in the Mac's. A click goes there to write. The arrow keys only look, and Return goes there to write. "In my head" at the top, or Escape, leads back.
- No summary, praise, counts or streaks.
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
- The Word or Pages document is never changed. The list of what didn't come across can be read and copied.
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

- **Facts first.** Short labelled facts, each with its chapter. Clicking one goes to its sentence.
- **In your head** is a part of the same card, for what the author knows and has not written. Each note says whether it is on the page yet.
- **Doubt is a question on the card,** with Yes, No, "Not now" and "Not this one". It never interrupts writing.
- **Not now** puts a question off, and it may come back after seven days (agreed with the author). **Not this one** means it is never asked again. Undo takes either back.
- **A contradiction shows both sentences.** The author says one is wrong, or both are right.
- A place card adds look, sound, smell and what has not been described, and shows what it is inside of and what it holds.
- A place can change during the story. The card shows it as it is at the point being worked on.
- Later, with pictures: the author can put their own sketch, floor plan or photo on a place card.

## Three boards, not one

Decided by the author. One Board entry in the sidebar, with a switch at the top. Each board answers one question, so each picture stays simple.

- **People: who are they to each other?** A family tree, with a different line for ties that aren't family. Family lines always show; other ties show for the person who is picked. Someone implied but never named, such as a father, keeps an open place. Someone who has died is marked with a red X through the box and when it happened. The tree shows the point in the story being worked on, so the X appears only from that chapter. If the dead turn up later, their card has the question, for whenever the author opens it: it may be a flashback, a ghost, or a death the author knows is false. A cast without families is grouped by the scenes people share.
- **Plot: what is going on, and when?** Like a subway map. Chapters run left to right, the main plot is the red thread, and subplots are lines that join it, leave it and cross. An end that ties into nothing is something to finish. A line that goes quiet for a long time is marked.
- **Map: where is everything?** Placed from what the sentences say about distance and direction. Two exact statements fix a place, vague ones only suggest an area, and the drawing shows which. Statements that can't all be true are shown together. The author can move anything by hand, and that wins. A sparse map may mean the setting isn't described yet, or that the reading missed it, so it never blames the author.

## The board surface

Decided by the author, for the pinboard and all three boards.

- **The ground is plain.** No dots and no grid, so only what the author put there is to be seen.
- **Cards have the colour of their kind.** In dark mode they are a deep shade of it with light words, not the pastel itself.
- **Threads on the pinboard hang a little,** like thread between two pins.
- **What is picked has a ring** in the accent colour, with a narrow gap around the card.
- **One line shows where a card falls into line** with another while it is dragged. Between cards of one size there is only one each way, along the edge, so it doesn't run through the words.
- **The red X on someone who has died is softened** and lies behind the words, so the name can still be read.

## App icon

Chosen by the author. The master is `Design/icon.svg`: a page, three notes hanging over its edges, and red thread that dips only slightly between them. Every other version is made from it. Keep the positions of the notes and the tension of the thread.

## Open points

- **Should Find look in the notes too?** It doesn't, because there was no place where a note could be shown. Now there is, in "In my head". Still to decide: whether what was found there is listed apart from the book, and whether replacing may touch notes at all.
