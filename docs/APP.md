# The app

| Part | Owns | Knows nothing about |
|---|---|---|
| `Packages/ProjectCore` | The project, its file, text to and from AppKit | Windows, sessions |
| `Packages/ProjectSession` | One open project: every edit, undo, journal, saving in the background, recovery, versions, names in the sidebar. Also the library: which projects this Mac knows | Views |
| `Packages/ProjectEditor` | The page for one section | Files, the sidebar |
| `App` | Windows, sidebar, menus, messages, which projects are open | How text is changed or saved |

## Rules

- **Every change goes through `ProjectSession.change`.** That is what puts it in undo, the journal and the file. A view never keeps its own copy of the text; it hears of every change through `observe`.
- **The editor's boundary is `SectionEditor`:** `show`, `place`, `reveal`, a few commands, and `onMove`. Everything behind it can be replaced.
- **What is on the page equals the project** after every keystroke, also in the middle of composing a character. `RandomTypingTests` checks this through the real text view.
- **Nothing on the main thread waits for the disk** while someone writes.
- The name, the file type and identifiers come from `Config/Product.xcconfig`, through `App/Support/App.xcconfig` and Info.plist. Swift reads them in `Product`.

## The sidebar

- **Scenes show only for the section being worked on.** What the author opens or closes by hand wins and is remembered (`Folding`). While the pointer or the keyboard is in the list nothing in it closes, so no row moves away from under the pointer.
- **The page gets its room first.** `PageLook.comfortableWidth` says how much that is at the chosen text size. If the sidebar no longer fits beside it, it goes away, and comes back when it fits (`SidebarFit`). Hiding it by hand is remembered.
- **Double-click, or Rename in a menu, names a row in place.** Return keeps the name, Escape doesn't. While someone types there, the list doesn't change under them.

## Adding, naming, moving

- **The form decides what is offered.** `ProjectForm.offers` says what can be added and where it belongs, `elements` how text can look and what Return leads to. `WritingMenu` only shows them. A new form is a new row in the table.
- **`Moves` is the one answer to what may go where,** for dragging, for the keyboard, for VoiceOver and for the line drawn while dragging. It counts places without the thing being moved.
- **Rows are dragged.** No menu lists moves. While something is dragged, Not placed is there even when it is empty, always last, so no row moves. A closed row opens when something that fits inside is held over it.
- **Control, Command and an arrow move the marked row one step,** from the list and while writing (`RowStep`, `ProjectWindow`). Steps of one row right after each other are one undo, and none if they lead back to the start.
- **VoiceOver gets the moves as actions of the row.**
- **The author stays with their words.** After a move or a deletion the caret is behind the same letter, and its line stays where it is on screen.
- **Deleting asks nothing.** Undo says what comes back. Deleting a part leaves its chapters.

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

## Versions

- **Anything that changes much at once goes through `ProjectSession.largeChange`:** a rename, an import, replacing everywhere, a restore. It saves a version first, or changes nothing.
- **`ProjectSession.saveFile` belongs to the document,** so AppKit knows of the saves versions need. Copies are written in the order they were handed over (`ProjectDocument.leaving`), and each save hears only about its own.

- **An older version is drawn by the page itself.** `ProjectSession(lookingAt:)` has no file and no journal and refuses every change, so `SectionEditor` shows it like any chapter. There is no second renderer.
- **`MarkedSection` is one chapter with both texts in it.** It is an ordinary section plus the ranges that were cut and added, only to look at. Never put it into a project.
- **The marks are looks of the layout** (`ChangeMarks`), never attributes of the text, so nothing that is copied carries them. Colour is never the only sign, and VoiceOver hears "cut" and "added".
- **Looking back stands in the window in place of the writing** (`VersionsController`). The writing keeps its page behind it, which is why leaving returns to the same line.
- **Every failure and every kind of change has its words in `VersionWords`.** A new one does not compile without them.

## Where things are kept

Inside the app's own container, never in the project: writing not yet saved (`Journals`), projects without a name (`Drafts`), the caret and the rows opened or closed by hand (`Places`), the library's list (`Library`), and which files were open (`Open.json`).

## When something goes wrong

| What happens | What the author sees |
|---|---|
| Crash or power cut | The same line, with everything up to about a second before. A bar offers the last save. |
| File changed on another Mac while there is unsaved writing here | Two projects: the file, and the writing from here |
| File moved or renamed | Nothing. It is followed. |
| File gone | What this Mac still has, as a project without a name. If that is nothing, its row in the library, with "Find it…" |
| Newer format, or a damaged file | Opened for reading, with the reason |
| Saving fails | A bar that stays until it works, with one thing to do |

## Checks

`.github/workflows/app.yml` tests the packages, measures speed in an optimised build, uses the real sandboxed app, takes pictures of it, and kills it while it is typing (`App/Checks/kill-while-typing.sh`).
