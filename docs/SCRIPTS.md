# Scripts

Screenplays and stage plays. **Built: writing, pages, Fountain files and a page of script in a novel**, the first three parts of the [order](#order). The author has seen pictures of it and decided the two costly things: capitals and the brackets of an aside are shown and not stored, and in a script every scene heading begins a scene. Everything else is a proposal they can overrule. What isn't built yet says so.

## Saying what a project is

- **File ▸ Kind of project** has Novel, Screenplay and Stage play. A project that is something else, such as a memoir, finds that there too.
- **On a page that is still empty** a quiet line has the same three. It is only there while the whole project has no word, goes with the first letter and doesn't come back while somebody writes. It belongs to the page: while the pinboard, a question or the pages to read stand there, it is away with it, and it is back with it afterwards.
- **It changes no word, and one undo takes it back.** So it does it at once and asks nothing. A chapter becomes a script or an act and comes back as a chapter. What a screenplay calls action is a stage direction in a play, and the other way. Paragraphs stay paragraphs, and nothing is guessed into names and lines.
- **Going back gives back what was there,** also days later. A novel with pages of script in it gets scenes at their headings in a screenplay, and its stage directions become action. Made a novel again, those breaks go and the directions are directions. What the author changed in between stays as they changed it: another kind of line, a scene with a title or a note, or one that is on the pinboard. What that needs is in the project ([FORMAT.md](FORMAT.md#what-it-was-before)).
- **One script is called "Script".** Only a series counts them.

## Writing a scene

**Return goes on to what usually comes next. Tab is for the other likely thing.** An empty line and Return leads out of a conversation, as it leads out of a list elsewhere.

| In a | Return leads to | Return while it is empty | Tab while it is empty |
|---|---|---|---|
| Scene heading | Action | Action | |
| Action | Action | Action | Name |
| Name | Line | Action | Action |
| Line | Name | Action | Aside |
| Aside | Line | Line | Line |
| Transition | Scene heading | Action | |

- In a stage play "action" is a stage direction and "scene heading" is the setting. Everything else is the same.
- **Signs somebody already knows work too, and nobody needs them:** "int.", "ext.", "i/e." or "int/ext." at the start of an action makes a scene heading, and "(" at the start of a line makes an aside. They work as well where a name is waiting. A sign is an undo of its own, so one undo leaves what was typed.
- **Tab stays an ordinary tab** in a line that has words, in an empty heading or transition, and in the text of a book. Control-Tab leaves the page, as always.
- **In the middle of a heading or a name, Return** makes the rest what would come next.
- **The ")" somebody types at the end of an aside** is taken as the one the page already shows.
- **The names on screen are plain:** Scene heading, Action, Name, Line, Aside, Transition, instead of cue, dialogue and parenthetical.
- **No new button.** Aa and the list at the cursor already show what a form offers. "New scene" is there too, and begins with a heading.

**Names and places are offered inside the line, in grey behind the cursor,** with a small "tab" after them, and only while somebody types. Tab or a click takes one. Typing goes on over it, and Return leaves what was typed. So nothing is ever put in by itself, and nothing appears outside the sentence.

- In an empty name it is whoever spoke before the last one in this scene. After letters it is the likeliest name that begins so: first those in this scene, then those in the book.
- In a heading it is the places of the book, after "int." or "ext.", and behind the dash the times of day this script uses.
- A new name is just typed. It is offered from then on.
- Everything offered comes from the lines of this script, never from what the app found out.
- While a letter is still being composed nothing is offered and no sign is looked for.
- **macOS corrects no name and no heading,** if it corrects spelling at all. Nobody has heard of most names, and their capitals are there already.

**Putting a mistake right:** Aa, the list at the cursor or ⌥⌘0 to 6 change what a line is, and never its words. If "Ilse" becomes a name, the action right below becomes her line, in the same undo. If a name becomes something else, her line follows it.

**In every script a scene heading begins a scene.** Making one splits the scene there. The sidebar then lists the scenes by their headings, which it does already for scenes without a title. A line that is a heading no longer joins its scene to the one above, unless that scene has a title, a note or a label of its own. In a novel a heading splits nothing ([below](#a-script-inside-a-novel)).

## Why it was built this way

- **The file needed nothing new, and its number stays.** All seven kinds of paragraph, both forms, the cast list and the acts have been in it from the start. `InventedText.play` uses a scene heading, a stage direction, names and lines. The builds people have know them all as well. There, names show as they were typed and Return keeps its old order. `OlderBuildTests` has such a build write in both.
- **How pages look needed nothing either.** `pages` says how large. The form says what kind.
- **Capitals and the round brackets of an aside are shown and not stored,** like the marks of a quote. The file says "Ansgar", the page ANSGAR. `ProjectForm.marks(around:in:)` and `capitals` are the one answer to both, for the page, paper, e-books, Word and copying. A letter that would become two, such as "ß", stays as it is. Brackets somebody typed are never doubled.
- **The reading already goes by names and headings.** A trial with rules alone, without a model, on an invented screenplay found every speaker, the places Ferry and Marrow End with somebody there, and that "I have green eyes" is what Ilse says.
- **Not read yet:** day and night in a heading, and the setting of a stage play, which is a sentence and no name. Who is in a scene could be certain from the names above the lines, and is still a finding like any other.
- **Which key leads where is a table** in `Form.swift`. `Script.swift` has what follows for the lines around, and `ScriptOffers.swift` what is offered. A book without a script passes through none of it: `NovelUnchangedTests`, `NovelFileUnchangedTests` and `NovelPagesUnchangedTests` compare its files, its Word file and its pages with what the builds before made, to the byte.

## Pages

Screenplay, checked against several guides:

- Courier, 12 points, 54 lines. Text begins 1.5 inches from the left, lines at 2.5, names at 3.7. Asides are at 3.1 here. The guides differ on that.
- The number stands at the top right with a full stop, and not on the first page.
- **A4 where paper is A4, US Letter in the United States, with the same block of text on both.** So a page breaks at the same word everywhere and stays about a minute. The tests have the same lines on both. This is our own answer: British writers are said to use A4, and some change to US Letter for American readers.
- **A name never stands alone at the foot of a page,** and a transition never at the top of one. A long speech breaks after a sentence, with at least two lines on each side, and with (MORE) and (CONT'D). They belong to the page and never to the text. In other languages than English only the name comes again, because the app has no words of its own there yet.
- **On other paper** a script page keeps its size, and gets smaller only where it wouldn't fit.
- **Later:** scene numbers, locked pages, two people speaking at once. (CONT'D) when somebody goes on after an action is a matter of taste, so the author types it.

Stage play:

- **There is no single convention.** The Dramatists Guild shows several layouts and calls them guidelines. Ours is its modern one: Times, names in the middle, settings and directions in the right half, lines across the page. The first page has its number.
- Act and scene numbers are worked out from the order, like those of chapters. "Scene 2" stands only in an act that has several, and not where the author's own line says it.
- A speech goes on over the page as in a screenplay.
- **Not sure:** what British theatres expect, and how other countries set scripts.

## A script inside a novel

A diary written like a film, a scene somebody acts out. The same in every form that is no script.

- **The styles have one more row, "Script".** It makes the paragraph an action, and from there Return, Tab, signs, names and places are those of a [screenplay](#writing-a-scene). An empty name, an empty action, and Return leads back to the text of the book.
- **What the keys do belongs to the kind of paragraph and not to the form.** `ProjectForm.passage` is the table, and a test compares it with that of a screenplay. In the text itself "int." is a word and Tab is a Tab.
- **The other rows are there only while the cursor is in such a page:** Scene heading, Name, Line, Aside and Transition, so that a mistake can be put right. They have no shortcut, because they aren't always there. This is the coordinator's to overrule.
- **A name takes the action right below as its line, and never the text of the book.**
- **It is set like a screenplay.** A stage direction pasted from a play stays one.

| Part | What it does with it |
|---|---|
| Scene heading | Begins no scene. The page of script stays inside its chapter, and scenes are where the author parted them. |
| Pages, PDF, Read as pages | In the letters and between the edges of the book, or of the manuscript. Names in capitals, asides in brackets. No (MORE): that belongs to script pages. |
| Word | The styles of a script, with the capitals in the style. It comes back as it was typed. |
| EPUB | Like the pages, in whatever letters the reader chose. |
| Fountain | Not offered. The rest of the book has no place there. |
| Reading for names | Goes by the kind of paragraph, as in a script: who speaks is known, and a heading is a place. |
| Rename | "Jonas" is a name like any other, and the page shows the new one in capitals. |
| Search, copying, VoiceOver | As in a script. VoiceOver also says "script" for an action, because it isn't the text of the book. |
| Kind of project | Made a screenplay or a play, its headings begin scenes there, and action and stage direction become what that form has. |
| An older build | Opens it, keeps every line what it is, and saves the same bytes. It shows names as they were typed and has no row for them. |

## Fountain and Final Draft

**Fountain is built.** It is plain text with [published rules](https://fountain.io/syntax/). `Fountain.swift` in `Packages/WordFiles` says what a line is, and both writing and reading ask it.

- **Coming in goes the way of a Word file:** the same question, the same view for looking over, the same list of what didn't come across, before anything is made ([WORD.md](WORD.md)). It becomes a screenplay. Whoever has a play says so with File ▸ Kind of project.
- **Listed there, with their words:** notes, synopses, passages set aside, scene numbers, section headings, and lines of the title page the rules don't know. Two people speaking at once follow each other. Sung and centered lines become ordinary ones.
- **How the letters are written is found out,** because a text file doesn't say (`PlainText`). UTF-8, UTF-16 and UTF-32 have rules. One broken place there is shown as � and listed, and every other letter is read as it was meant. Files of old Macs and Windows have no rules: the way is taken in which the fewest words come out wrong, and the list asks the author to look through the accents once.
- **A section heading that names an act** ("# Act Two") begins an act, because the app has those. Every other one is only listed.
- **A title page with more on it than title and name** becomes a page of its own, in its own words.
- **In a script a scene can't be joined with the one above while looking over,** if it begins with a heading. The next letter would only part them again.
- **Going out,** File ▸ Export ▸ Fountain is there only in a script. Words are those of the project: "Ansgar" goes out as "@Ansgar", so it comes back as it was. Fountain's signs for forcing a line (`!`, `@`, `.`, `>`) stand only where a line would be taken for something else.
- **Bold, italics and underline** go out and in. A sign that is only a letter has a backslash in front. The rules name that for `*` and `_`. For `[[`, `/*`, `~`, `^`, `#`, `<` and a full stop it is our own answer, needed very rarely. Another app may show the backslash there, but it loses nothing.
- **What Fountain can't hold:** a line that stands in round brackets as a whole comes back as an aside, and a line without a name above it as action. A line broken inside a speech comes back as two lines, and one inside a heading or a name as a space. Body text and quotes become action. A scene without a heading goes on from the one above. Footnotes, pictures, languages, links and other looks have no place in it, and the app says so after saving if footnotes or pictures were left out. Labels, notes, targets and pinned things stay in the project anyway.
- **Which files these are:** those that end in `.fountain` or in the older `.spmd`. The rules name no type for them, so every app has its own, and the Finder goes by that of whichever app is on the Mac. Redthread takes the types of Highland and of Beat, and declares one itself for a Mac without them. All of it is in `BookSource`, and a test compares `Info.plist` with that. The rules allow `.txt` as well. Here that stays a text, because it could be anything.
- **Checked** with 2,000 random scripts of each kind, full of Fountain's own signs and looks that begin anywhere, which come back letter by letter. Another 2,000 files with signs in the wrong places lose no word: each is in the project or in the list.
- **Not checked:** no other app has opened one of our files yet, and we have read none made by another app.

**Final Draft is not built.**

- **Final Draft's file is readable (XML), but we found no description of it by its maker.** We can test that ours is well formed, that it comes back the same, and that we read files other people made. **That Final Draft opens it can only be shown by somebody who has it.** So it comes after Fountain, and isn't offered before that.

## The same everywhere

| Part | How it is |
|---|---|
| Search | Nothing. "Ansgar" finds the name above the lines. |
| Rename | Nothing. The page shows the new name in capitals. Names in capitals from other apps are handled already. "(V.O.)" stays. |
| Cards | What somebody says is known without guessing. |
| Holes | Square brackets are one, also in a name: "[who?]". Round ones never. A direction or an aside that stands in square brackets as a whole is none, as today. |
| Print, PDF, Read as pages | Script pages, with a choice of paper only. |
| Word | A style for each kind. The capitals belong to the style and the brackets have a mark, so both are gone again when the file comes back. No "* * *" before a scene that begins with its heading. It isn't set as script pages: that is what PDF is for. |
| EPUB | Works for a play. Not offered for a screenplay. |
| Copying | Other apps get what the page shows. Pasted into a script again, it is what was typed. |
| VoiceOver | Says what a line is, and reads the name as a name and not letter by letter. What is offered is said quietly, with "Tab to take", and again as the help of the page. The line on an empty page is a group of radio buttons below the text. |

## Order

1. **Writing and pages. Built.** Say that a project is a screenplay or a stage play, Return and Tab, names and places offered, mistakes, headings that begin scenes, both kinds of pages with (MORE).
2. **Fountain,** in and out. **Built.**
3. **A script inside a novel. Built.**
4. **What the reading can still learn:** times of day, who is in a scene.
5. **Final Draft,** once somebody can open a file.
6. Scene numbers, two people at once, cast lists made from the book.

**Costly to change later,** because books will be written that way: capitals and brackets that aren't stored, and the rule that a heading begins a scene. Everything else, keys, words and looks, is a table.
