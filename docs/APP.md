# The app

| Part | Owns | Knows nothing about |
|---|---|---|
| `Packages/ProjectCore` | The project, its file, text to and from AppKit | Windows, sessions |
| `Packages/ProjectSession` | One open project: every edit, undo, journal, saving in the background, recovery, versions, names in the sidebar. Also the library: which projects this Mac knows | Views |
| `Packages/StoryReading` | Reading the open project in the background: when, what is known from it, the answers, the cache on this Mac. See [READING.md](READING.md) | Views |
| `Packages/ProjectEditor` | The page for one section | Files, the sidebar |
| `App` | Windows, sidebar, menus, messages, which projects are open | How text is changed or saved |

## Rules

- **Every change goes through `ProjectSession.change`.** That is what puts it in undo, the journal and the file. A view never keeps its own copy of the text; it hears of every change through `observe`.
- **`KeyboardDesk` gives the keyboard back to where the author was writing,** when anything closes: a popover, a panel, a bar, or what stands in the page's place. That is the page, a title or a note, with the caret at the same letter. AppKit loses the keyboard when a field in a popover was done with typing, or when a view goes out of the window, and it selects all of a title it gives it back to. A view that goes calls `giveKeyboardBack`, and popovers need nothing. Something new to write in is a `PlaceToType` (`KeyboardTests`). **Nobody types where they can't look:** a hidden view with the keyboard counts as nobody, and before every key it goes to the nearest `KeyboardKeeper` around it that is seen, or to what is seen in the page's place. Whatever stands there is an `InPlaceOfPage`, and `PageHost.cover` gives it the keyboard. `SmallPanel` does the same for what it opens. So no button and no menu item has to remember it (`KeyboardDeskTests`). `PinboardTests.testOneLetterAfterEveryWayInAndOut` types a letter after every way in and out and compares the whole book. A new way belongs in its list. If the view that had it is hidden or taken out while the panel around it is still seen, the keyboard stays in the panel (`KeyboardKeeper`). A field that only let go of it is done, and leads back to the page. **A sheet leaves the keyboard alone:** a question, the print window and the window that saves are windows of their own, and when the last of them closes, whoever had the keyboard in the project has it still. Nothing may give it to the page then.
- **The + button only adds.** A new scene has its own button beside it, and what the book has already isn't there. The Section menu has everything, also the way to a part that exists.
- **`SmallPanel` is every popover:** the word count, the text styles, a footnote. One that fades out counts as closed, so a press on its button opens it again at once. Each opening has a popover of its own, because AppKit doesn't show a fading one again. The click that closes a panel doesn't open it again (`wasClosedByThisClick`). It hangs from an anchor nobody can hit, because AppKit eats a click on the view a popover hangs from. Don't ask `isShown`, and don't make an `NSPopover` anywhere else (`SmallPanelTests`).
- **Every window that stays open is a `KeyOrderWindow`.** AppKit works out the order for Tab once, when a window made in code comes up, so whatever came later, such as the line about models, a card or a question, could not be reached with the keyboard alone. Now it follows what is seen: in the inspector the pages, the line about models, the list, the question with its answers, and then the page, and with Shift the other way round (`KeyboardTests` in ModelPages). A view that says itself that it takes part has to say no while it is hidden.
- **A page that begins with typing uses `KeyboardStart`.** Asking once for the keyboard isn't enough: while a page changes, AppKit and SwiftUI hand it to the first thing that takes it, and with "Keyboard navigation" on in System Settings that is a link or a button. For its first second only a key or a click of the author moves it away. `TypingField` does it for pages made with SwiftUI, and `TargetBox` for the counts. A field in a `SmallPanel` that is all AppKit, such as the boards' own, needs neither: the panel gives it the keyboard at once and looks again when it is there. Never use `KeyboardStart` in the window of a book itself: `KeyboardDesk` looks after the keyboard there, and the two would pull at it. A page without a field says with `begins` which button has it, never the one that sends something (`KeyboardStartTests`, and `KeyboardTests` in ModelPages with the setting both ways).
- **`UndoDesk` decides who answers Undo and Redo.** Both menu items end there. In a text field they belong to the typing in that field, and with nothing left nothing happens: the book could change out of sight. A change to the book made from inside the field takes its turn among the typing, and a replacement can be taken back from any field while it is the latest change. Everywhere else the one with the keyboard answers, and in a sheet or popover the project it hangs on.
- **The editor's boundary is `SectionEditor`:** `show`, `place`, `reveal`, a few commands, and `onMove`. Everything behind it can be replaced.
- **`WritingAttention` is the one place that knows whether the author is writing or has turned to the app.** Each session has one (`ProjectSession.attention`), and `ProjectSession.change` tells it every letter, wherever it was typed. It says when they `began`, `settled` after four seconds of steady typing, `rested` after five seconds without a letter, and `turned` to the app. `WritingWatch` in ProjectEditor hears clicks, Escape, shortcuts that don't edit the words, menus, panels, sheets and the window. It doesn't listen to the pointer or to scrolling, because moving either is no turning (`WritingWatchTests`). In a build for testing it notes what it heard in the app's log. What else is about the app calls `turned` itself. Whatever would show itself, move or change around the words asks `allows` first, or waits for `rested` and `turned`. Never start a timer of your own for that (`WritingAttentionTests`).
- **`PageAlone` fades everything around the page,** if `PageAlone.isWanted`. It only listens to `WritingAttention`: `settled` starts it, `turned` ends it. So whatever turns to the app brings it back, and nothing needs to know of it. `needsApp` says when it may not start. There is no timer: only a letter can start it. A click on something faded is held back with all of its press (`WritingWatch.isUnseen`), and only counts as turning.
- **`Surroundings` does the fading.** It takes the largest views without a page in them, whatever AppKit has put there, and changes only their `alphaValue`. No list of views to keep up to date and no frame touched. AppKit still sends clicks to a view that isn't drawn, so `hides` says whether one would meet something unseen. Their tips are put aside until they are back (`SurroundingsTests`).
- **Full Keyboard Access can't be asked for.** It moves through a window without giving anything the keyboard. `ProjectWindow.noteWhoAsks` sees it asking for what is in the window. That brings everything back, and from then on nothing fades there.
- **Every text view is a `CheckedView`.** It holds back a mark of spelling or grammar while the author writes, and shows it with the pause. A mark that was there stays. Words the book knows are never marked (`session.knownWords`): its names, and what the author said to ignore. `BookReader` sets the names with every finished reading. A name that is there a single time counts too, unless it looks like a slip of another one (`StoryRecord.spellings`). Which forms are right is one rule, `OwnWords` in `ProjectModel`: each word of a name, possessives with either apostrophe, the plural, and capitals. Looking a word up costs nothing. **Ignore Spelling is the book's,** a decision in its file ([FORMAT.md](FORMAT.md#what-the-author-told-the-memory)) and one undo. Each view tells macOS the words of the book, and takes over what macOS has beyond them after its menu or the spelling panel was used. A right click on such a word has "Stop ignoring spelling" where Ignore Spelling was. Learn Spelling stays macOS's own dictionary. What the author switches in the Edit menu under Spelling and Substitutions is one set for the whole app (`TypingChoices`), for every view, now and after the next start. Until they switch something, System Settings has the say (`SpellingTests`).
- **The sidebar and the count are behind while the author writes** (`ProjectSplitController.projectDidChange`), and catch up when they rest or turn. Rows that come, go or move are there at once.
- **AppKit has no window to tell that a document was edited** (`ProjectDocument.windowControllers`), so it can't write "Edited" under the title. The document itself knows all of it, and saves and asks as always.
- **What is on the page equals the project** after every keystroke, also in the middle of composing a character. `RandomTypingTests` checks this through the real text view.
- **Nothing on the main thread waits for the disk** while someone writes.
- The name, the file type and identifiers come from `Config/Product.xcconfig`, through `App/Support/App.xcconfig` and Info.plist. Swift reads them in `Product`.
- **A build for testing is another app to macOS.** Debug has its own identifier, so its settings and unsaved work are never the author's, and it doesn't open their books. A rehearsal that starts fresh forgets the settings of earlier ones as well, so it is a first launch. `App/Checks/identity.sh` checks it. The identifier never changes once people have the app: their settings and unsaved work hang on it.

## The sidebar

- **Scenes show only for the section being worked on.** What the author opens or closes by hand wins and is remembered (`Folding`). While the pointer or the keyboard is in the list nothing in it closes, so no row moves away from under the pointer.
- **The page gets its room first.** `PageLook.comfortableWidth` says how much that is at the chosen text size. If the sidebar no longer fits beside it, it goes away, and comes back when it fits (`SidebarFit`). Hiding it by hand is remembered, for every window. Going away for want of room never is.
- **`showOrHideSidebar` is the command,** in the menu and in the toolbar. AppKit's `toggleSidebar` is also answered by the window of an open popover, which says there is no sidebar and switches the button off. That button takes no other command, so the toolbar has its own.
- **`onceSidesAreThere` waits until the sides have stopped moving.** A popover doesn't open from a button that is still outside the window.
- **After a click in a list, `focusTextFromList` gives the page the keyboard.** The list takes it for itself once more when the click is done, so it is given twice. The same goes for a row dropped on a page. A click that must leave the keyboard where it is, as with Option, has to be declined in `acceptsFirstResponder`: AppKit asks that before `mouseDown`. A page in the panel that comes after a click in the one before gets it twice as well (`PeopleController.turn`). Otherwise a list out of sight would hold it.
- **Double-click, or Rename in a menu, names a row in place.** Return keeps the name, Escape doesn't. While someone types there, the list doesn't change under them.

## The inspector

- **`WindowFit` shares out the window.** The page comes first, as with the sidebar. Where only one side fits, the one asked for last stays, and the other is back when there is room. In a window too narrow for either, the one asked for is shown anyway at 190 points, half of the smallest window. AppKit would make the window grow for it, so both sides have `collapseBehavior = .useConstraints` and the page makes room.
- **A search only borrows the sidebar's place** (`WindowFit.lend` and `giveBack`). When it ends, both sides are as the author left them. If the panel takes the place of its list, the search ends, because nobody could see or close it.
- **`FoldingRow` is every line in a bar above the page.** Where the page is narrow, the buttons go below the field or the words. Nothing in a bar may hold its width more firmly than the window does, or the window grows.
- **Open or closed is remembered per project,** its width for all of them. It is closed at first. Only "In my head" comes back with the book (`rememberSides`). Any other page is opened by hand.
- **"In my head" is the scene's `note`.** Text outside every scene, such as a dedication, has the note of its section. Notes of what was joined into a scene stay in the file with what they belonged to. `HeadNotes.swift` puts them together, below the scene's own, and the first change makes them one. The panel, "Where was I?", the Word export and the comparison of versions all ask there, so no note is ever out of sight or left out (`HeadNoteTests`, and `joinedNotes` in `RoundTripTests`).
- **`JottingEditor` hands every letter to the project,** also in the middle of composing a character. There is nothing that could be lost or land on another scene when the caret moves on. Letters typed in one go are one undo, and Undo leads to the scene the note belongs to. A note counts no words.
- **What comes later about a scene goes on `ScenePage`,** below the note.

## Holes

- **`Hole` in ProjectCore is the one answer to what a hole is.** The page, the list, counting, reading, exporting and the menu ask it.
- **Whoever reads the story takes `textToRead`,** where a hole is as many stand-ins as it has characters, so positions stay the same. What the author searches, replaces or renames is `plainText`, with the holes in it.
- **`InlineStyle.isLook` tells looks from what only the app knows.** Styles shown to the author, compared between versions or written to a Word file go through it.
- **`updateHoles` brings the list and the way to it up to date,** only while the author looks at the app.
- **`afterHoles` is for everything that lets the book out.** Printing calls it too.

## People and places

- **`StoryCards` has every word on the list, the cards and the questions,** and decides what is on them. It is in the StoryReading package, knows no views, and is tested there (`CardTests`). The app only draws `CastList`, `StoryCard` and `ReadingWords`.
- **`PeopleController` has the one `BookReader` of the project** and is the only one that talks to it. A project that can only be looked at has none. It works out the list and the card at most four times a second, and only while the author looks at the app.
- **`SteadyList` is a list that changes while it is used.** It compares by identity, holds the row the author is at, and fills the others again in place. Another list that grows by itself should be one too.
- **Every list that Escape leaves is a `LeavableTable`, or asks `passesOnEscape` first.** AppKit looks for a row by the letters typed, and swallows an Escape that comes right after one.
- **`MarginScroll` keeps the width of its rows whether or not they scroll.** Every list is in one, also the sidebar. With scroll bars always shown, AppKit takes their room from the content, and all rows jump when a list gets longer.
- **Every answer goes through `keep`.** It lets the page finish a letter being composed first, so the letter and the answer are two undos.
- **Looking at a place is never a selection** (`Looking.swift`). `SectionEditor.look(at:)` marks words without taking the keyboard, and `home` keeps where the author last wrote. Every way the keyboard comes back to the page goes through `WritingView.becomeFirstResponder`: a click stays where it was made, anything else leads back home. `write(after:)` is for words the author wants to change, with the caret at their end. After a footnote closes, the caret is behind its number. Only a search selects what it found, and that isn’t selected again when the author comes back to the chapter. A passage in a footnote or a caption leads to the number or the picture it belongs to.
- **The panel changes only while `WritingAttention` allows `.onApp`,** and comes up to date when the author `turned`. Anything new in it has to go through `refresh`, which asks for this. An answer or its undo is no writing. While the author looks at the panel, a row that leads to another chapter leaves the card as it is.
- **The card is one sheet.** `SteadyList` takes a view to stand above its rows and scroll with them (`below:`), which says itself how high it is. Taking the keyboard never scrolls it away.
- **Whose name is on the page is `PeopleController.name(at:)`,** for the menu of a right click, ⌃⌘C and "Rename everywhere…" alike. What a right click is most likely for goes on top (`SectionEditor.firstMenuItems`), the rest below Paste (`pageMenuItems`).
- **Whose card selected words may go on, and in which order,** is `CardChoices` in `StoryCards`.
- **`CardVisit` decides what a card may ask:** one question each time it is opened. It is in `StoryCards`, with its test.
- **Which card is open is remembered while the book is open,** and nowhere else.
- **`TellApartPage` stands in the place of the card** while the author tells people with one name apart. What it says is a `NamesakeList` from `StoryCards`. `PeopleController.separation` is what they said so far. It goes along with a new reading and is gone when they leave the page. It takes the keyboard when it opens, also from the page, because its numbers and Escape are keys.
- **A rehearsal reads without a language model,** so UI tests find the same people on every Mac (`PeopleTests`, sample `cast`).

## Two pages

- **The second page is another `SectionEditor`.** `PagesController`, in the ProjectEditor package, holds the two and knows nothing of the window. `ProjectSplitController.editor` is always `writing`, the page with the keyboard or the one that had it last. Commands, the sidebar, find, the word count and the inspector ask only for that, and need to know nothing of a second one.
- **The keyboard decides.** `KeyboardDesk` tells where it went. If that is on the other page, `turn(to:)` makes that one `writing`. Undo leads to the page that shows the chapter it happened in, and else takes the page with the keyboard there.
- **When its chapter goes, the second page shows the nearest one,** and its own again once that is back, by an undo or because its file arrived. It doesn't once the author chose another chapter for it or writes there. If all chapters go and some come back, `openPages` puts both pages where they were.
- **`WindowFit` gives the room,** as it does for the sides. Both pages have `comfortableWidth` or there is only one. Opening a second page lets the inspector go first, then the sidebar. A side asked for after that stays, and the second page waits (`newer`). What waits keeps its editor, so it comes back as it was.
- **What is read or written stays where it is on screen.** `SectionEditor.keepingLine` holds one line through all steps of a change: that of the caret on the page being written on, the top one on the other. It is chosen anew only once somebody scrolls or goes elsewhere, so a window made narrower and wider again ends where it began.
- **A change is laid into the other page letter by letter.** `ShownText.update` exchanges only what differs, so the caret and the held line stay on their words. Where nothing differs it does nothing, which is why a letter in one chapter costs the page with another nothing but its drawing.
- **What was typed is what AppKit said it would replace** (`shouldChangeText`). The text storage reports more than that, for example all letters an accent could belong to, and between two equal letters the words alone don't tell which is new.
- **A selection never holds the last line break,** because nothing there could be typed over or deleted. `WritingView` keeps to that whenever a selection is set. `PageLayout` does when a text gets shorter, whoever made it so, because AppKit then moves only a selection the change touches. Every `WritingView` therefore needs a `PageLayout`.
- **With the same chapter on both sides, words are there at once and lines a moment later.** The words of the other page are exchanged with every letter, so copying, finding and reading aloud always have those of the project. Placing the lines above the ones in view costs time, up to 29 ms in a chapter of 20,000 words. If nothing in view changes, that waits until the hands rest (`updateBeside`). Whoever draws, points, scrolls or asks where a line is places them first (`placeLines`). So must anything new that measures lines on a page.
- **Room below the last line** (`roomBelow`) lets it be written in the middle of the window. It is never so much that the last lines could be scrolled out of sight, however low the window or large the text.
- **The pages are laid out once, at their final width, and then slide.** So no line breaks anew along the way.
- **What takes the writing's place** (older versions, looking over a Word file) replaces the whole split view, and both pages are there when it goes.
- **Remembered per project** in `WindowMemory`: `place` is the page being written on, `second` the other one, also when it was closed, and `leftShare` where the line between them stands.

## Where was I?

- **Seven days after the last writing,** `ProjectSession.absence` has the day, and the bar above the page says it. It is looked at when a project opens and when its window comes to the front. Writing ends it, and so do its button and the close button, for that absence. `DayWords` names the day, as in the writing history. A book never written in here has none.
- **The project knows days and chapters, not scenes.** So which scenes were worked on, and where in them, is kept on this Mac in `WindowMemory.recent`, twelve at most.
- **With two Macs,** each knows the scenes written on it. For a chapter with newer writing from the other Mac there is only what the file says: the chapter and the day. Then the chapter is named, and the end of its last written scene has to do. Days on which only a note was written on the other Mac are not known.
- **`lastPlaces` finds scenes where they are now:** moved, joined or set aside. Deleted ones are left out. The sentences are cut out of the text as it is, never put into other words.
- For a later format: the day and the last place of each scene, in the writing history. Then every Mac would know the same.

## Adding, naming, moving

- **The form decides what is offered.** `ProjectForm.offers` says what can be added and where it belongs, `elements` how text can look and what Return leads to. `WritingMenu` only shows them. A new form is a new row in the table.
- **`Moves` is the one answer to what may go where,** for dragging, for the keyboard, for VoiceOver and for the line drawn while dragging. It counts places without the thing being moved.
- **Rows are dragged.** No menu lists moves. While something is dragged, Not placed is there even when it is empty, always last, so no row moves. A closed row opens when something that fits inside is held over it.
- **Control, Command and an arrow move the marked row one step,** from the list and while writing (`RowStep`, `ProjectWindow`). Steps of one row right after each other are one undo, and none if they lead back to the start.
- **VoiceOver gets the moves as actions of the row.**
- **`Project.setLoose` takes out the paragraphs themselves** and only splits one of which a part stays. Nothing is copied, so footnotes, pictures, looks and decisions go along without more ado.
- **Words dragged to the list go to Not placed,** wherever they are over it. The drop changes the project itself, so the page tells AppKit that nothing was moved (`isDragDone`). Otherwise it would delete the selection once more.
- **The author stays with their words.** After a move or a deletion the caret is behind the same letter, and its line stays where it is on screen.
- **Deleting asks nothing.** Undo says what comes back. Deleting a part leaves its chapters.

## Scripts

What is meant is in [SCRIPTS.md](SCRIPTS.md).

- **Capitals and brackets are drawn over the stored words** (`ShownText`), as quotation marks are. Nothing reads them back from the page.
- **Tab, signs and names go through the project** like Return: `Project.turnLine`, `sign(before:in:)` and `ScriptOffers`. The page only asks, and an ordinary Tab is what is left when they say no.
- **What is offered is drawn, never put in the text** (`ScriptLines.swift`), so it can't be selected, saved or undone. It is worked out only once the cursor has come to rest after a letter.
- **`KindRow` is the quiet line of an empty project.** The File menu and that line call the same `ProjectSession.setForm`.

## Buttons

- **Everything that can be typed as a sign has a button.** Aa opens the text styles (`StylesController`), New scene is a button of its own, + adds sections.
- **The styles behind Aa are items of the Format menu,** made by the same functions in `WritingMenu`, and the page answers for their state as it does for the menu. How each looks comes from `PageLook.sample`.
- **A menu with nothing in it doesn't open.** AppKit would show a small white dot. Lists ask `NSMenu.unlessEmpty` in `menu(for:)`, and buttons open theirs with `NSMenu.open(_:below:)`.
- **The same panel opens at the cursor,** by its command or from the menu of a right click, with New scene in it. `StylesController.toggle` takes where to open it, and nothing else differs. It never opens by itself.
- **Its shortcut is not decided.** Only `WritingMenu.showStyles` knows it.
- **No button takes words away.** With words selected, New scene begins with them.
- **What a button says when pointed at comes from its menu item** (`MainMenu.tip`), so a changed shortcut is changed in one place.
- **In a narrow window the title gives way,** not the buttons. AppKit would do the opposite, so `TitleRoom` tries the
  title at each width and hides it if a button would have to go. With the inspector open the buttons of the page stay
  over the page for as long as they fit there.

## Footnotes and pictures

- **Each is one character in the text,** U+FFFC, and `PageElement` is what is seen of it. So selecting, deleting, copying and undo need no rules of their own.
- **A long word makes a title smaller before it breaks** (`PageTitle.fit`). The size is the largest at which the longest word fits on a line, and never less than that of the text. Titles of ordinary words always have the full size, so it doesn't change while they are typed. A word too long even then is hyphenated by the rules of the chapter's language.
- **A chapter's number is not said twice.** Titles such as “Chapter 1: The lamp”, “IV” or “Prologue” say which part they are, so the small line above them stays empty; its place is kept and nothing moves. `HeadingWords` in ProjectModel decides, for the page as for finding chapters in a Word file. On the page the line is `SectionRole.lineAboveTitle`, which printed pages use too, so it is what the book will say. In lists, `SectionNames.beside` and `full` are the only way to put a name next to a title. The title itself is never changed, and where the two numbers differ only the author's shows.
- **A footnote's number is counted, never saved,** through the whole book in reading order. `SectionEditor` keeps the count of each section.
- **`NoteEditor` writes a footnote with the same view as the page.** Every change goes through the session, so undo is the project's.
- **`PictureShelf` reads pictures away from the main thread** and keeps them no larger than a page needs. A picture that can't be read, and what a newer version made, say so in their place and are saved untouched.
- **VoiceOver finds each beside the text, and in it.** Both are the `ElementCell` that draws it, handed out by AppKit, which knows its place. The cell says what it is and does what a click does. Nothing of ours stands beside it, or everything would be said twice.
- **Views that stand on the page go there through `WritingView.put`,** never `addSubview`. A text view hides its subviews from VoiceOver, so `put` is what lets it find the title and the line of kinds. Words only for the eye say so with `isSpoken`. What is only drawn, such as the dots between scenes, is said in `spokenLines`. While the page answers, it asks those views nothing about accessibility: a question one of them doesn't support stays behind in AppKit as an error, and the whole answer is thrown away. `ScriptTests.testWhatIsFoundOnThePage` reads what arrives in another program, and everything new on the page belongs in it.
- **Deleting a picture never asks and never removes its file.** That happens only in `ProjectSession.removePictures`, for "Remove from all versions…" and File ▸ "Free up space…", or by itself after 30 days without any use. All three end in `ProjectPackage.picturesToLeaveOut`; [FORMAT.md](FORMAT.md) says what counts. The file comes first and the open text after, so a removal that fails changes nothing. Never delete a file from `assets/` anywhere else, and never add a second check for what is still on its way: `ProjectPackage.isToCome` is the only one.
- **A picture that is pasted stays in memory until a save that was begun after it is done,** also if the file has it already. A save under way could be taking it out just then (`settled` in `ProjectPackage`).
- **Whoever saves a copy of the project says what Undo needs** (`picturesInUndo`, set by `snapshot`). Without it no picture goes.
- **A removed picture says "This picture was removed"** where it was, with its caption, in versions and after going back or undoing. `PictureShelf.isRemoved` asks the file each time, so there is nothing to keep up to date. One that is only missing says that it can't be read. `WordReport.file(of:from:)` tells the two apart for whatever takes pictures elsewhere, and a paste hands `PastedText.removed` to `ProjectSession.change`.

## Letters being composed

An accent, Japanese, Chinese or Korean is composed in steps, and macOS keeps the letter open until it is done.

- **Every step is in the project at once,** on the page, in a title, in a footnote and in the note about a scene. So nothing hangs on how a view closes. For titles, `PageTitle` has a field editor of its own, because a field tells nobody about these steps.
- **Whatever changes the project finishes the letter first.** `ProjectSession.beforeChanges` is the one place: edits, several edits together, Undo, Redo, another state of the file, and the check before closing or quitting all pass it. No command has to remember. The view that is typed in does nothing there, so its own steps go on. A new view that is typed in registers there. Without it macOS closes the letter in the text and nobody tells the input method, which then goes on with words that are no longer its own.

## Copying and pasting

Words never disappear without a word, however they arrive.

- **`Clipboard` is the one way in and out,** for paste, drag and drop, the page, a footnote and the note about a scene. It takes the richest of what is offered that has something in it: our own, Word, rich text with pictures, rich text, a web page, a picture, plain text. `PastedText` in WordFiles reads what comes from elsewhere.
- **What comes from outside the book is in the writing history as brought in.** `Clipboard.comesFrom` knows by the book's identity in our own type, and `ProjectSession.change(broughtIn:)` counts it, also as part of a drag. Whoever says nothing is not counted.
- **Pictures travel with their files.** Our own type holds the text and the bytes of its pictures, so they arrive in another book also after the first one is closed. The files on the clipboard are without their hidden details, because any app can read them there. While the app is open, another book gets the original all the same (`CopiedPictures`), and a book that has the picture keeps its own. `ProjectSession.change(bringing:)` puts them into the book in the same step, once, however often they are pasted. Undo leaves the file for Redo.
- **A picture that leaves the app says nothing about where, when, by whom and with what it was taken** (`OutgoingPicture` in ProjectFile). That holds for copying, dragging, Quick Look on the pinboard and Word. On paper, in a PDF and in an EPUB pictures are drawn anew, so nothing comes along. Only what is needed to show a picture is taken over, and the picture itself is never compressed again. In the book the file stays as it was added. A PDF from the pinboard is a document of its own and goes as it is. `WaysOutTests` tries every way out, so a new one belongs there.
- **What can't come along is said in one quiet line** above the page (`WordReport.leftBehind`), for example "2 comments didn’t come across. They’re still in the original."
- **Where a note can't be a note, its words stand in square brackets** (`withNotesInBrackets`). That is so for a note pasted into a footnote, for the note about a scene, for Paste and match style, and for the text other apps get from us. Where a picture can't be one, its caption stands there, or else its description.
- **A footnote takes everything:** pictures stay pictures, headings, quotes and scenes become ordinary paragraphs (`Fragment.insideNote`). Titles and notes of whole scenes are named instead, because they are not part of the text.
- **Paste and match style takes the plain text the other app offers,** which has its own way with lists and tables. If words are missing in it, it takes them from the richer text.

## Labels

- **A row's labels come with it in `ContentsItem`,** and the first is the one that shows. A storyline is a label as well: `Project.setStoryline` and `setEnd` in `ProjectModel/Storylines.swift` are the only way a scene gets on one or off it, for the sidebar and the board alike. The mark stands in room no title uses, so names line up.
- **`KindColor.mark` in ProjectEditor makes every colour a mark that can be seen,** on whatever it stands on. The pastels, the author's own colours and one from a newer version all go through it. `Pastel` is the one list of colours to choose from, for board kinds too.
- **Until a book uses labels they are behind one item, "Label",** in a row's menu and in the Section menu. `Project.usesLabels` says so: something has a label, or the author changed the list. From then on each label is an item of its own there, and the filter at the bottom of the sidebar and its rows in the View menu are there too. The names and colours are edited in `LabelEditor`.
- **Showing only one label is a way of looking,** so it is never saved. Every row in it is open, and what the author opened or closed before comes back afterwards. Nothing can be moved meanwhile, because a place between two rows would not say what is hidden there.

## Counting words

- **`WordCounter` counts away from the main thread,** once the hands rest, and reads only the paragraphs that changed.
- **`WordLine` has the words** at the bottom of the sidebar. What the author is in is called by its own name, in every form: this chapter, this act, the prologue.
- **The panel behind the count shows numbers.** A target turns into a box with a click (`WordsModel.typing`), over the number, so nothing moves. The panel never opens with the keyboard in a box.
- **A change has to say that it is writing** (`isWriting`), or it isn't counted for the day. FORMAT.md says what counts: typing, dictating and deleting. `WhatCountsTests` and `WritingDayTests` pin it.
- **The day comes from `ProjectSession.clock`,** so tests can cross midnight and time zones.

## Quotes

- **`QuotationMarks` in ProjectCore is the one answer to which marks go where.** The page and Word files use it, and printing will. The marks of each language come from the system; how they go over several paragraphs is in `QuotationStyle`.
- **They are drawn, never part of the text,** so they can't be selected, found, counted or saved. The opening mark hangs in the space a quote is set in by.
- **Marks the author typed win.** `QuotationMarks` adds only the half that is missing.

## The library

- **A view of the files, never a second copy.** `ProjectLibrary` reads each file and keeps what it saw. Losing it loses only the list.
- **Looking changes nothing.** No journal is claimed, no file repaired, nothing downloaded.
- **An entry is a file, not a project.** Two files can be the same project; both show, with where they are.
- **It is told about every open and every save** (`note`), because a save puts a new folder at the address. That is also how it knows whether the file was last worked on here.
- **Its words are in `LibraryProject.words` and `LibraryFailure.words`,** next to the states they describe, so a new state cannot be shown without any. `InventedText.everyLibraryState` has one of each, for tests and pictures.
- **`LibraryListController` shows them, `LibraryCommands` acts on them.** The menu of a row and VoiceOver offer the same list, `offers`. Only "Move to the Trash" touches a file, and only that asks first. Taking off the list can be undone.
- **A file only in iCloud is fetched before it is opened** (`download`), because AppKit reads a document on the main thread.
- **"Find it" goes through `find`,** which refuses any project but the missing one.
- The window goes away once a project is open. It comes with ⇧⌘L, from the Dock, and by itself when the app has nothing else to show.

## Word files

- **Every file is opened in one place,** `DocumentController`, whether it comes from the menu, the Dock, the Finder or the library. A project becomes a document. Anything else goes to `WordOpener`, one file at a time, and is only ever read.
- **Files from other writing apps can be chosen too,** so the app can say how to get a Word file out of them. In grey they would say nothing. `WordFileError` has the words, with a menu path only where it is certain.
- **Pages documents open the same way.** Pages makes a Word copy of them first ([WORD.md](WORD.md#pages-documents)). So do Fountain files, without Pages. `BookSource` has every word that differs between them, and travels with the book into its report. The window that shows the wait says what Pages is doing, and after 20 seconds offers to show Pages, in case it has a question.
- **Quitting** first closes what Pages has open for the app, for five seconds at most.
- **Looking over works on a copy** (`Arrangement`), before the book exists and after the author has written in it. Every step is one of the project's own changes on the text as it is, so words written since simply go along. Nothing is worked out again from the file.
- **On an open book the copy is taken over by `ProjectSession.adopt`:** a version first, one undo, nothing counted as written. If the book changed in the meantime it refuses and says so.
- **`Arrangement.offers` is the one list of what can be done with a row.** The buttons, the keyboard and VoiceOver all use it.
- **Joining and splitting never cost a word.** A title that came from the file goes back into the text as a heading when there is no place for it, and blank lines come back. A test joins, splits and moves at random and compares every word.
- **What came with the file is kept in `Arrivals`,** by project: the report, and why each chapter and scene begins where it does. It is written before the book is. The report is a file of its own, so damage to the rest can't cost its words. It stays after the bar is put away, and goes only with a book that is thrown away before it has a name.
- **Quitting while looking over** keeps a new book as it is arranged then. On an open book, what was arranged and not yet taken over is dropped.
- **Private things are off at every export,** whatever was chosen the last time.

## Versions

- **Anything that changes much at once goes through `ProjectSession.largeChange`:** a rename, an import, replacing everywhere, a restore. It saves a version first, or changes nothing. It is asked for in a task, and whoever closes the list or presses Escape before the change is made cancels that task: nothing changes, and a save that is under way ends without a version. Only one that was in the file by then stays.
- **`ProjectSession.saveFile` belongs to the document,** so AppKit knows of the saves versions need. Copies are written in the order they were handed over (`ProjectDocument.leaving`), and each save hears only about its own.

- **An older version is drawn by the page itself.** `ProjectSession(lookingAt:)` has no file and no journal and refuses every change, so `SectionEditor` shows it like any chapter. There is no second renderer.
- **`MarkedSection` is one chapter with both texts in it.** It is an ordinary section plus the ranges that were cut and added, only to look at. Only `look(atBoth:)` puts it into a project, the one that is looked at, so footnotes and copying are about what is on the page. Never put it into the author's.
- **Pictures of an older version come from the open project's file** (`packageOfPictures`), read-only like everything else there. What is no letter gets its own mark (`ChangeLook.draw`), because the looks of text mean nothing to it.
- **`WritingDays` makes the list of days out of the writing history,** in one pass and away from the main thread. It decides what a day is made of, written and brought in: joined chapters count for the one they are part of now, and everything deleted since is one line. `DayWords` names the days in the author's language and calendar. The history itself is only read. `WordsPanel` shows it in the popover of the word count, `HistoryListController` draws it, and every row has the same height, so ten years are there at once.
- **Looking is not writing.** A session that looks has a writing history of its own that stays empty, and bringing something back is a `largeChange`, which never counts. The word count belongs to the writing and goes out of sight with it; a version says its own number of words beside its name.
- **The marks are drawn** (`ChangeMarks`), so nothing that is copied carries them. Where a cut and an added stretch meet there is room, made with spacing and never with a character, so every position stays true. Colour is never the only sign, and VoiceOver hears "cut" and "added".
- **`ListRowView` draws the chosen row** in the library and in the list of versions, with the colours of `RowLook`, like the sidebar. A list with the system's own selection would put white words on lavender.
- **`ToolbarButton.make` makes every button in a toolbar.** A button that only shows its words has no name for VoiceOver. It takes a name, a tip, an action and whether it is the main button.
- **One label speaks for a whole row,** and says all of it (`RowWords`, `SpokenLabel`, `SidebarLabel`). The view of the row is no element itself: it would lie over the row, and nothing that points at the row could reach it.
- **Whether a label or a picture is spoken is decided by its cell** (`isSpoken`, `speakAsHeading`). AppKit ignores `setAccessibilityElement(false)` on the view of a control, and `true` makes it an element without a kind.
- **What lies over a list stays out of drags.** Don't register it for any type, and AppKit gives the drag to the list behind it. AppKit scrolls only where nothing lies over the list, so the list scrolls itself beyond that (`DropOutline.scrollPastTheEdge`).
- **A list never takes drags itself. The frame it stands in does** (`MarginScroll.takeDrops`, `Packages/ListDrops`). When something is let go, AppKit looks which view is under the pointer and refuses the drop if it is another than the one it last asked, and while the pointer is held still it doesn't look. The end of a list can scroll past the pointer, and the row would be lost. A list whose rows are dragged is a `DropOutline`: it asks again whenever it moved, also in the moment of letting go, and counts what is held beyond its rows as held at the first or the last. While something else stands in the sidebar's place, such as the list for a new name, nothing lands in either: a row held since before flies back (`DropClip`). `DropTests` lets go at every moment, off screen, with a stand-in that does what AppKit does (`Hand`).
- **A view that passes dragging messages on names each one the other view answers.** Calling one it doesn't answer ends the app.
- **`VersionFailure(error)` turns any error into words about versions.** Don't cast to it yourself: that made the compiler crash in Release.
- **Footnotes on a marked page are numbered by `MarkedSection`.** One that is still there has the number it has now, a cut one keeps its old number, crossed out.
- **Looking back stands in the window in place of the writing** (`VersionsController`). The writing keeps its page behind it, which is why leaving returns to the same line.
- **Every failure and every kind of change has its words in `VersionWords`.** A new one does not compile without them.

## Find and replace

- **`BookFinder` searches the author's text, never what the page shows.** It works away from the main thread, keeps every section ready, and reads only the ones that changed. Quotation marks the app draws and the numbers of footnotes can't be found.
- **`FindPattern` is the one answer to what matches.** Curly and straight quotation marks are the same, and so are curly and straight apostrophes, accents typed as one character or as two, and spaces that don't break. «These» are only found as themselves. A plain letter finds the accented one, an accented letter only itself. `FindTests` compares it with a slow, plain search over random text.
- **What isn't searched:** descriptions of pictures and what was kept of joined scenes, because none of it could be shown. Notes aren't either, for now (open points in `DESIGN.md`).
- **`BookSearch` holds what is looked for, what was found and where the author is.** The bar and the list both show it, so they can't disagree. When the project changes, the current place and what was unticked go along with the text.
- **Without a decision there is no `ReplacePlan`.** An empty field is none: the author types new words or ticks “Remove the words” (`BookSearch.isRemoving`).
- **`ReplacePlan` is the preview and the order.** The list draws its sentences from it, and `ProjectSession.replaceAll` does exactly it, through `Project.rename`: every paragraph has to read as it did in the preview, or nothing changes. It is a `largeChange`, so a version is saved first and it doesn't count as writing.
- **The bar isn't AppKit's `NSTextFinder`.** That compares letters in its own way, sees the text of one view, and replaces by typing into it. Titles, footnotes, the look of what is replaced and the version from before would all be missing.
- **A search ends when something else takes the writing's place** (`ProjectSplitController.putAway`): older versions, or looking over chapters and scenes.
- **`FoundMarks` draws the frames.** They follow an edit until the search has caught up, and only frames that changed are drawn again. The colour behind the words is opaque: see-through, it took most of the time a page takes to draw.
- **The words come from the pasteboard every Mac app shares for finding,** and go there when the author goes on to the next one, as in Apple's apps.

## Where things are kept

Inside the app's own container, never in the project: writing not yet saved (`Journals`), which files the author said yes to sending (`Files`, only numbers), projects without a name (`Drafts`), what is known about the Word file a book came from (`Arrivals`), the caret, the rows opened or closed by hand, whether the inspector is open and with which card, and the scenes worked on last (`Places`), the library's list (`Library`), what was found by reading each book (`Readings`), the parts the author kept while a newer one may still come (`Kept`), and which files were open (`Open.json`). Damaged journals are kept whole in `Set aside`. `WorkFolders.forgetUnnamed` is the one place that removes what is kept about a project without a name, so anything new kept about one is added there. Which of it may go, and when, is in [FORMAT.md](FORMAT.md#what-may-be-removed-and-when).

## Closing and quitting

- **Quitting asks nothing.** `Departure.prepare` makes every project safe, and `Departure.close` closes them only if all are. In between nothing can be written.
- **AppKit would ask about projects without a name.** While it looks for something to ask, `ProjectDocument` says that nothing was edited (`ProjectApplication.isLookingForQuestions`). What it knows stays true, because AppKit can also decide not to quit, for example with a sheet open. Never clear the change count for this.
- **What the project refuses isn't on the page either,** a letter, a paste or a drop, on the page, in a footnote or in a note about a scene. A move is a paste and a deletion: if one half is refused, `ProjectSession.drag` takes the other back. While the app looks whether everything is safe, nothing can be written, and the caret stays where it was. Letters being composed are in the project at once. They are finished before the app looks (`beforeChanges`), so they are saved like any other.
- **Closing goes through `ProjectDocument.canClose`.** Only there is it known that the author was asked and chose "Delete". Any other way to close keeps the project.
- **A save begins in the call that asks for it.** No `await` and no `Task` before `super.save`. AppKit keeps the main thread waiting for it while a window closes, and doesn't let in a save that comes back later: the app stops for good. What has to be done first, like the journal, is waited for in `writeSafely`, and must not need the main thread. Whatever has to end on the main thread gets there with `continueAsynchronousWorkOnMainThread`. `testABookThatSavedItselfCloses` and `testClosingTwiceAtOnceCloses` hold this.
- **Whoever keeps files of their own about a project** tidies up in `ProjectSession.beforeClosing`. The author's words are safe by then, so closing waits a second at most and goes on without them.
- **A message that offers a way out has to offer one that works then.** "Save a copy…" works with the file gone, changed, damaged or in the Trash.

## When something goes wrong

| What happens | What the author sees |
|---|---|
| Crash or power cut | The same line, with everything up to about a second before. A bar offers the last save, until something is written. |
| File changed on another Mac while there is unsaved writing here | Two projects: the file, and the writing from here |
| File moved or renamed | Nothing. It is followed. |
| File gone | What this Mac still has, as a project without a name. If that is nothing, its row in the library, with "Find it…" |
| File deleted while it is open, or replaced by another project, with everything saved | The window goes on. When it is closed, the book is a project without a name |
| Unsaved writing for a file on a drive that is away | Its row in the library says so and opens a copy. The writing comes back in the file with the drive |
| Unsaved writing for a file that was moved aside | A bar in the window of the file that stands there now, and a row in the library. Both open a copy |
| File in the Trash while it is open | A bar that says so and offers a copy |
| A chapter had not arrived from iCloud Drive | A bar that says a part can’t be read. It is taken in with the next save after it arrives |
| A chapter of a book that is open was changed on another Mac and has not arrived | It stays on the page as this Mac last had it, and a bar says so and offers "Keep what is here". The new one follows by itself. Until then a save leaves that chapter alone in the file. If the author writes in it, the file can't be saved, and the bar says why, with the same way out. It is the same after the book was closed or the app was gone |
| The older chapter is still in the file, and the list already announces a newer one | The older one is shown, and a bar says that it may not be the latest. Everything else is as in the row above. If this Mac had read the announced one before, it is an ordinary chapter and nobody has to do anything |
| The newer chapter comes after the author chose to keep what is here | It is shown, a bar says so, and what they kept is under Older versions, with everything they wrote in it since |
| A chapter's file is missing or empty for good | A bar that says a part can’t be read. The author brings the chapter back from an older version, and it is an ordinary one from then on |
| Several of these at once, as in a backup copied during a save | One bar after the other, so none hides the one with something to do |
| Unsaved writing that can't be read, or has no room | The project opens without it, and a bar says that it is kept |
| Neither the file nor this Mac can take the writing | A bar that stays, and quitting is refused |
| Newer format, or a damaged file | Opened for reading, with the reason |
| A picture can't be removed for certain, because something can't be read or waiting writing needs it, or the file can't be saved | Nothing changes, and a sheet says which of these it is |
| The author removes a picture while another part of the project may still arrive | It is removed. The panel says before that such a part would show the note as well |
| Saving fails | With the next pause, a bar that stays until it works, with one thing to do |

## Rename everywhere

- **It is opened from the card's “…”, a right click on the name, and Edit, Find.** The last one is about the name the caret is in, or else about the open card. There is no button for it.
- **`RenameController` keeps the list, `RenameList` has every word on it.** The list stands where a search in the project stands, and only one of the two is open.
- **The places are found once for each new name,** beside the writing and one at a time. Answers use the same plan again, so they show at once.
- **While somebody writes, the list stays as it is.** It catches up when they rest. An answer holds where its sentence still reads the same (`RenameDraft.follow`).
- **Nothing changes that wasn't shown.** If the button is pressed before the list has caught up, it catches up first. If something is new then, that is said and nothing changes (`RenameList.hasNews`).
- **Nothing is passed over.** After a change, every place where the book has them by a name has the new one, or is in the list with the old one: as a place to look at, or in a line such as “Tilly stays as it is in 12 places.” Nothing else is any different. `NothingMissedTests` tries that with hundreds of made-up books.
- **Words around a name are not the name.** “Old Marta” becomes “Old Wilma”. Which words those are, in each language, is in one place (`TitleWords`, by way of `NameWords` and `NameParts`), and reading and renaming both go by it. A name above somebody's lines may be typed without capitals, since the page shows it in capitals anyway.
- **A change is taken back by closing the list or opening another** until it is made (`RenameTurn`). After that the other list stays, and goes on with whoever it is about, also if they were just renamed (`RenameDraft.follow`).
- **While the list is open, the card asks nothing** (`CardPage.isAsking`).
- **If somebody has the new name already,** the list asks first whether they are the same. If not, the change keeps which of the two is meant where, as with people told apart.
- **The card stays with whoever was renamed.** The reading knows people by their names, so the card looks for them under the new name, and after an undo under the old one. The next reading waits two to six seconds after the last letter, and half a minute more on a low battery, so until then the last one says the names the text has (`BookReader.expect`).

## Messages

One bar above the page, one message at a time (`MessageQueue`, tested without a window). `Message` has to say its kind, or it doesn't compile. The most important comes first, in the order of `ProjectWindowController.refreshMessages`.

| Kind | When it comes | When it goes |
|---|---|---|
| `losing` | At once, in the middle of a word | With the first pause after it is solved |
| `risk` | At opening, or with the next pause | With the first pause after it is solved, or when the author closes it |
| `news` | At opening, or once the author turns to the app | At the first letter, for good |

| Message | Kind |
|---|---|
| The journal can't be written | `losing` |
| Neither the file nor this Mac can take the writing | `losing` |
| A save failed, and this Mac still has the words | `risk` |
| Can't be saved yet, because a newer one of a part the author wrote in may be on its way | `risk` |
| In the Trash | `risk` |
| For reading only | `risk` |
| Unsaved writing that can't be read now, has no room or is damaged | `risk` |
| A part that is missing or damaged | `risk` |
| A part that hasn't arrived, or may not be the latest: without "Keep what is here" nobody can write in it | `risk` |
| Unsaved writing for another file, which waits in the library too | `news` |
| Why this window opened: kept apart, the file is missing, a copy of unsaved writing | `news` |
| The latest writing is back after a crash | `news`. Any change to the book ends it too, because "Go back to last save" would undo that as well |
| A newer part has arrived after all | `news` |
| Text is under Not placed, or something else changed the file | `news` |
| You last wrote here on this day | `news` |
| What a Word or Pages document brought along | `news`, and only the first time the book is opened |
| A PDF or an e-book was saved with something missing, or couldn't be saved | `risk` |
| Pages are being printed or saved, after a second | `news`, until it is done |
| Replaced, renamed or removed, a version is saved, chapters and scenes are changed, a file is smaller, a picture is gone, exported, words went on a card that isn't open, something wasn't pasted, no room for a second page | `news`, for six seconds from when it is seen |

A bar that leaves at the first letter leaves its room behind until the author turns to the app (`MessageBarController.isEmpty`). At the top of a chapter the page would move up otherwise, with the line being written.

## The board surface

`Packages/BoardSurface` is the one surface for the pinboard and the three boards. It knows nothing of books, people or files. The pinboard and the boards of people and of scenes use it.

- **The owner has the truth.** It gives `BoardView` everything there is with `show`, and hears through `BoardOwner` what the author's hand did. A finished move or a held arrow key is one `didMove`, so one undo. The owner calls `show` before it returns. If it doesn't, things glide back.
- **The board does nothing by itself.** It never opens, moves or arranges anything. A double click, Return and Delete only ask.
- **`Plain` is arithmetic without a view:** the camera, the routes of threads, lining up, what is under the pointer. It is tested without a window.
- **`Canvas` keeps the picture it drew last** and draws only the strip that came into sight or the part that changed. While the zoom changes it scales that picture, and the sharp one is drawn a little in every frame once the fingers rest, then fades in. Many things that move together slide over the rest as one picture (`Flock`). So no frame draws a large board anew while anything moves. Whatever changes how something looks has to say so with `renew`. Tests compare each of these with a picture drawn anew.
- **Who says what is in sight is `BoardView.sight`.** Until the author moves the view, the board does: whatever changes around it (`lookAround`) or on it (`followArrangement`), all that fits stays in sight, and nothing moves that doesn't have to. It looks for where things belong, not for where they are seen on their way there. `reveal` isn't the author moving the view. After they did, it is their view, and follows only whoever they are busy with. `show` is told what somebody who has another identity now is called (`current`), so they glide there like everybody else. Only that one is remembered (`chosenViewport`, `open(at:)`). What is picked never ends up under a panel in either.
- **What lies over a board is read by the board itself,** from the safe area. AppKit lays nothing out again when only that changes, so the hidden `FreeSpace` tells of it.
- **Scrolling is Apple's,** with an empty view in the scroll view and the canvas behind it. The zoom is ours, because the canvas has to know it at every moment.
- **Larger text is seen from closer by.** `textSize` says what actual size is, so cards, the room between them and their words grow together, and positions stay as the author made them. The app has to set it from its own text size: macOS tells its text size setting only to Apple's apps.
- **A thread that only passes a card** has a gap on both sides of it, so it isn't taken for tied. From the keyboard, T starts a thread at what is picked; `Keys.swift` lists every key.
- **Colours come from the owner:** `kind.color.chosen` for a card, `PageColor.line` as the accent. `CardColors` works out the words that can be read on them. The rest of the look is in `BoardLook`, as decided in [DESIGN.md](DESIGN.md#the-board-surface).
- **One thing at a time can be worked in with a real view** (`work(on:with:)`), such as a note being written. Everything else is drawn.
- **The words of a thread stay between the things around them** (`Plan.words`): beside the middle if that is taken, shorter if there is too little room. Where less than half of them fits, or where they are too small to read, the thread itself has a loop (`Loop`), on the thread or pulled out from between two cards, never under one (`Plan.placeOfLoop`). Looking for that place is slow on a large board, so a loop is remembered until something moves near it, and `place` and `settleWords` together say what has to be drawn again. That is only the stretch around the loop and its words, never the whole thread: a long one can reach across the window. It goes only when the thread is too small to be picked. The words come back a little later than they went, so nothing flickers at the limit. Resting on the loop or picking the thread says all of them, in front of everything. A new way to hide words has to go through `Plan.loop`.
- **Words that must never be cut** say so with `BoardThread.keepsWords`, as every line on the board of people does. They stand on their line, or whole above or below it where that is too short, on no card and on no other words (`WholeWords`). Where names are too small to read there are none.
- **A board with only one kind of thing** leaves the kind off its cards (`BoardCard.showsKind`). VoiceOver still says it.
- **What may be made larger or smaller says so with `BoardThing.sizing`.** The board keeps the proportions and the corner across, and asks the owner once (`didSize`), by hand and from the keyboard.
- **A name that has no room far out becomes `BoardCard.shortName`,** if the owner knows one. The board never shortens a name to a part of its own choice.
- **`swift run -c release -Xswiftc -enable-testing MeasureBoard`** measures it with 1,000 things and 1,500 threads. `BOARD_PICTURES=folder swift test` keeps pictures of it.

## The board of people

`Packages/PeopleBoard` draws the people of a book from its reading. It knows a reader, and nothing of windows. `App/Sources/Board.swift` is its place in the window, behind the entry "Board", which comes with the first words of the story. How it is meant is in [DESIGN.md](DESIGN.md#four-boards-not-one).

- **`PeopleCast` is who is there and what they are to each other,** made new from each reading and kept nowhere. It has only ties that the cards show as well. What is only suggested is no line: the card on the board says that there is a question.
- **`PeopleLayout` is where everybody would stand if nobody had moved anybody.** A family hangs down from its oldest, the first husband or wife in the same row and each further one below the children of the one before, so no line crosses a card. Friends and the like stand at the side of whom they have to do with. Whoever has no tie stands apart below, who appears most first.
- **`PeoplePlaces` changes as little as it can.** The author's places come first (`stands-at` in the book), then where people stood before (`WindowMemory.stood`, only on this Mac), and only who is new gets a place. One thing moves by itself: whoever stood among the strangers goes to their own once the book says what they are to somebody. "Put in order" forgets both.
- **`PeopleLines` works the lines out from where people stand now.** Children hang from the line between their parents (`BoardThread.End.knot`). A line between two says everything they are to each other, and has a question mark if that can't all be so.
- **`BookReading.openPlaces` are those without a name,** such as "Isolde’s father", as long as nobody with a name is that.
- **Setting a tie right is the card's own answer** (`FamilyAnswer`, through `BookReader.keep`), so there is one place in the file and one undo. "That’s not right" stands below the sentence a line says. A thread drawn from one to another, or begun with T, opens a short menu (`Tying.swift`) and is itself never kept.
- **Whoever got another name while something was open is still meant.** `PeopleBoardController.current` goes by `BookReading.current`, for a menu, a paper, a thread being drawn and what is picked. `closed()` lets go of what was picked, as on the pinboard.
- **What a model supposes is no line, whichever model it is.** It is a question on the card until the author says yes.
- **Every board counts scenes, and by one rule** (`SharedScenes`, from `BookReading.scenes()`). "In 4 scenes", "2 scenes in common" and "Never together" come from there, also where the stops of Scenes are chapters. Whoever is named and in no scene is "Mentioned 3 times". A new board takes its numbers and words from the same place.
- **It is worked out only while it can be seen.** Closed, it only follows new names, so that everybody is found where they stood.
- **`BOARD_PICTURES=folder swift test`** keeps pictures of it.

## The board of scenes

`Packages/ScenesBoard` draws who is where, from `BookReading.scenes()` and nothing else. What it means is in [SCENES.md](SCENES.md). `StoryBoards` in it is the page the boards share, with the switch: a new board is a new `Kind` there, and `App/Sources/Board.swift` needs to know nothing of it.

- **`ScenesCast` is who has a line, and what the stops are.** `ScenesLayout` gets only numbers from it, and says where every line goes and where it is broken. A new rule about who is there belongs in `scenes()`, never here.
- **Nothing on it can be moved yet,** and nothing of it is in the book. `WindowMemory` keeps which board was open and where the author looked.
- **Headings are drawings with `isDecoration`.** They can't be picked, and VoiceOver hears their words with the stop below them. `BoardContents.isInOrder` makes it read the people first and then the stops.
- **Whoever is picked is followed** (`followed`): the others step back (`LineColors`), and the arrow keys stay on that line.

The storylines are in the same package. `StorylinesBook` is the book as the sidebar lists it (`Contents`), with lengths from `WordCounter` and labels from the project. `StorylinesLayout` says where everything stands for the room there is, and knows no views. `StorylinesController` is the page. It needs no reading: that only adds words about time, such as "Nine years earlier". Nothing of the layout is saved, and the window only remembers where the author looked.

## The pinboard

`Packages/PinboardPage` is the pinboard of a book. It knows a session, and nothing of windows, of the page or of how people are found. `App/Sources/Pinboard.swift` is its place in the window. How it is meant is in [DESIGN.md](DESIGN.md#the-pinboard).

- **`PinboardDesk` is the one place where something is pinned, given to somebody or taken off,** whoever asks: the board, a card in the panel, a row of the sidebar. It works whether the board is open or not. `addNote` is for the author's own words from elsewhere in the app, never for words the app made.
- **`PinboardGuide` is what the desk asks the app:** whom something can belong to, to make somebody the reading found part of the book (in the same undo as the pin), to open a card or a scene, and for a person's first name, which is the one the memory found in the book.
- **Pictures are read as sharp as their size on the board needs** (`PinPictures.edges`), and the one before stays until the next is there.
- **`IncomingReader` reads what is dropped or pasted.** Nothing is fetched from the internet. Words come before a picture of them. Somebody dragged from a list carries the identity of their book, and is a stranger in every other.
- **`TakingView` stands for somebody,** such as a card in the panel: it answers with a ring before it takes anything. A note in it takes words for itself and passes files and pictures on (`JottingEditor.pass`). `OwnPinsView` shows what belongs to them. Its notes are those of the board, not copies.
- **A note on a card is written in its place** (`OwnPinsView.write`), with the editor of the board's notes. It is over when the keyboard goes elsewhere, with Escape, or with a click on empty ground. `JottingEditor.onGrow` tells when it needs another line. A new one is a `NewNoteView`, as under "Ask me something", so somebody only the reading found is in the book with the first letter.
- **It stands over the page, which is only hidden,** so going back finds everything as it was. `PageHost` in `ProjectEditor` is the one way in and out for whatever does so, the pinboard, the board, the question and the book as pages alike, and `PageCover.swift` ties it to the rest of the window. `PageHostTests` goes at random between all of them, at any moment of a fade, and looks after each step whether exactly the right one is there, with the keyboard. Something new that stands there belongs in its list. Whoever leads the author to somewhere on the page calls `showPage` first. `focusText` goes to where they work, the page or the board. What is about the book as a whole leaves it open, whichever it is: printing, exporting, and adding a title page, which makes itself from title and author.
- **What the sidebar lists is what can be pinned.** A chapter whose only scene isn't listed is meant as a whole. Beside a scene the panel shows what belongs to it and to its chapter.
- **Renaming someone** offers the author's own notes as a group of their own (`RenamePlan.ownNotes`), only if there are any, with the words on threads. Clippings, links and PDFs are never changed. Choosing a pinned note in the list shows it on the board.
- **`BOARD_PICTURES=folder swift test`** keeps pictures of it, light and dark, narrow and empty.

## Ask me something

`Packages/AskMe` is the one question from the author's own book and the note below it. `App/Sources/Asking.swift` is its place in the window, and the one command in the View menu. How it is meant is in [DESIGN.md](DESIGN.md#ask-me-something).

- **A `QuestionSource` finds questions of one kind.** For each it gives an identity that stays the same, the question, the exact words that raised it (`Passage`), the section they stand in, whom a note belongs to, and who may be refused. A new kind, such as a model that wonders about things nobody explained, is one more source and changes nothing else. A question without words in the book that raised it can't be made.
- **It stays the same question until the author is done with it** (`AskMeController.closed`). Older versions or a minimised window only hide it, and whoever goes to its sentence finds it again. A hole there is offered as from the list of holes; other words get the caret behind them.
- **A new name everywhere doesn't end a question.** `AskMeController.renamed` keeps it the same one, with the new name in it and in the note that was begun. An identity can go with the old name, so after the next reading the question looks up who that is now (`QuestionSource.readAgain`).
- **`NextQuestion` is the only one who chooses.** Each source has the same chance. What was asked lately is in `WindowMemory.asked`, on this Mac only and without the words.
- **Who is little known** is decided by the reading (`BookReader.littleKnown`): named in four paragraphs or more, in at least two scenes, at most one thing on their card, nothing the author wrote about them. A place only counts if somebody is there in the story (`FactReading.isSomebodyThere`), so a city that is only named never comes up.
- **`NewNoteView` writes a new note from anywhere in the app.** The first letter pins it, and brings whoever it belongs to into the book in the same undo (`JottingEditor.beforeNew`).
- **The sentence below the question** is a `QuotedSentence`. Every hole in it is one sign while it is cut out, so a question mark inside a hole doesn't end the sentence, and it is shown as an empty gap in `HoleLook.tint`. VoiceOver says "a hole". If nothing else is in the sentence, it is the one before it in the same scene, or only the chapter.

## Models

`Packages/ModelPages` has the pages about language models, and [MODELS.md](MODELS.md) says how they work. In the app they have three places: `ModelReading` (who reads this book, the strip above the list of people, and the sheets), the page Models in Settings, and `OnlineParts`.

- **`OnlineParts` is the only place that makes the real helper's line and the real keychain's keys.** There is one `Models` for all open books. A rehearsal gets one without either and without choices from another time.
- **`ModelReading` makes the book's reader,** so that it has the right models from the start, and hands it others when the author chooses others.
- **The strip changes only with the list,** through `PeopleController.refresh`, so nothing moves while the author writes. It isn't made before a model is added.

## Reading as pages

`Packages/ReadingPages` shows the pages of `PrintedPages` in the place of the writing page. `App/Sources/Reading.swift` is its place in the window, with its name and the one command in the View menu. How it is meant is in [DESIGN.md](DESIGN.md#reading-as-pages).

- **Each part that may still change is a file of its own:** the line below the pages (`ReadingStrip`), how pages move (`Turning`, which knows nothing of views), what lies side by side and how large (`Openings`), the pages (`OpenBookView`), the whole book in small (`WholeBookView`).
- **`Typesetting` lays the book out in the background and keeps it while it is right.** A second visit shows it at once. The first change to the text lets go of it, on another thread. Leaving stops the work. While the author reads, a change is laid out anew and the pages stay until the new ones are there, at the same words.
- **`PageInk` draws, on a thread of its own,** and only the pages in view, the next ones and those before (`PageImages`). Leaving lets go of all of them. Nothing here hands Core Graphics a closure: it would call it on a thread of its own, and one that belongs to the main actor ends the app.
- **Where someone reads** is `ReadingController.place`. The sidebar marks it, and "Next chapter" goes by it. What is under In my head stays with the scene they write.
- **A double click** becomes a `BookPlace` and goes to `write(at:)`, which ends where a click on a quoted sentence does. Both clicks have to be on the pages: the first one of two in the whole book only opens them. `ClickTests` clicks on every part of the ground, the pages and the whole book.
- **`PageHost` alone gives it the keyboard and fades it in.** Only pages that take longer than that fade in by themselves, on the empty ground.
- **`READING_PICTURES=folder swift test`** keeps pictures of it. `MEASURE_READING=1 swift test -c release -Xswiftc -enable-testing --filter MeasureTests` measures it with 100,000 and 300,000 words.

## Checks

`.github/workflows/packages.yml` tests every other package a change can affect, all on one Mac. `Tools/PackageChecks/choose.py` works out which, from the Package.swift files, so a new package needs no workflow of its own.

The ids in the Xcode project are written by hand, and git merges two branches that took the same one without a word. `Tools/PackageChecks/xcode_project.py` finds that, what a merge lost, and a package the app imports and doesn't link.

With ProjectCore, `Tools/OlderBuild/run.py` also checks that the builds people have can go on with books from this one. When a build is installed anywhere, its commit goes into `Tools/OlderBuild/builds.txt`.

`.github/workflows/app.yml` tests ProjectSession and ProjectEditor, measures speed in an optimised build, uses the real sandboxed app, takes pictures of it, and kills it while it is typing (`App/Checks/kill-while-typing.sh`).

On anybody's own Mac, ProjectEditor's tests can't put a window on the screen, take the keyboard or reach the clipboard: the target `OffScreen` sees to that by being linked, and a test that needs a screen says `.needsScreen`, runs on GitHub and is skipped elsewhere. `Tools/PackageChecks/off_screen.py` fails when any other package test or tool makes or shows a window, or uses the real clipboard.

A closure written in code of the main actor belongs to it, and Swift ends the app when the system calls it on another thread. `Tools/PackageChecks/called_by_system.py` asks the compiler which closures those are, follows each to the system function it goes to, and fails unless that function is known to call back on the main thread. The remedy is `{ @Sendable ... in }`. It doesn't see closures that are kept in a property first, or on which queue a `DispatchWorkItem` runs.
