# Scripts

A proposal for screenplays and stage plays. Nothing of it is built, and the author hasn't seen it yet.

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
- **Signs somebody already knows work too, and nobody needs them:** "int." or "ext." at the start of an action makes a scene heading, and "(" at the start of a line makes an aside.
- **The names on screen are plain:** Scene heading, Action, Name, Line, Aside, Transition, instead of cue, dialogue and parenthetical.
- **No new button.** Aa and the list at the cursor already show what a form offers. "New scene" is there too, and begins with a heading.

**Names and places are offered inside the line, in grey behind the cursor,** with a small "tab" after them. Tab or a click takes one. Typing goes on over it, and Return leaves what was typed. So nothing is ever put in by itself, and nothing appears outside the sentence.

- In an empty name it is whoever spoke before the last one in this scene. After letters it is the likeliest name that begins so: first those in this scene, then those in the book.
- In a heading it is the places of the book, after "int." or "ext.", and behind the dash the times of day this script uses.
- A new name is just typed. It is offered from then on.

**Putting a mistake right:** Aa, the list at the cursor or ⌥⌘0 to 6 change what a line is, and never its words. If "Ilse" becomes a name, the action right below becomes her line, in the same undo. If a name becomes something else, her line follows it.

**In every script a scene heading begins a scene.** Making one splits the scene there. The sidebar then lists the scenes by their headings, which it does already for scenes without a title. In a novel a heading splits nothing, because a page of script stays inside its chapter.

## What is there already

- **The file needs nothing new, and its number stays.** All seven kinds of paragraph, both forms, the cast list and the acts have been in it from the start. `InventedText.play` uses a scene heading, a stage direction, names and lines. The builds people have know them all as well. There, names show as they were typed and Return keeps its old order.
- **How pages look needs nothing either.** `pages` says how large. The form says what kind.
- **Capitals and the round brackets of an aside are shown and not stored,** like the marks of a quote. The file says "Ansgar", the page ANSGAR. A trial with the page's own text system drew them that way with the words unchanged. A letter that would become two, such as "ß", stays as it is.
- **The reading already goes by names and headings.** A trial with rules alone, without a model, on an invented screenplay found every speaker, the places Ferry and Marrow End with somebody there, and that "I have green eyes" is what Ilse says.
- **Not read yet:** day and night in a heading, and the setting of a stage play, which is a sentence and no name. Who is in a scene could be certain from the names above the lines, and is still a finding like any other.
- **Missing in the app:** a way to say that a project is a screenplay. Every new one is a novel.

## Pages

Screenplay, checked against several guides:

- Courier, 12 points, 54 lines. Text begins 1.5 inches from the left, lines at 2.5, names at 3.7. Asides are at 3.1 here. The guides differ on that.
- The number stands at the top right with a full stop, and not on the first page.
- **A4 where paper is A4, US Letter in the United States, with the same block of text on both.** So a page breaks at the same word everywhere and stays about a minute. A trial had the same lines on both. This is our own answer: British writers are said to use A4, and some change to US Letter for American readers.
- **In the first version:** a name never stands alone at the foot of a page, and a long speech breaks after a sentence with (MORE) and (CONT'D). They belong to the page and never to the text.
- **Later:** scene numbers, locked pages, two people speaking at once. (CONT'D) when somebody goes on after an action is a matter of taste, so the author types it.

Stage play:

- **There is no single convention.** The Dramatists Guild shows several layouts and calls them guidelines. The proposal is its modern one: Times, names in the middle, settings and directions in the right half, lines across the page.
- Act and scene numbers are worked out from the order, like those of chapters.
- **Not sure:** what British theatres expect, and how other countries set scripts.

## A script inside a novel, and a book that changes

- What Return and Tab do belongs to the kind of paragraph and not to the form. Today a name in a novel is followed by another name.
- The styles of a novel get one more row, "Script". It makes the paragraph an action, and from there everything is as above. In a novel, Return in an empty action goes back to body text.
- On book pages it is set in the letters of the book. Script pages belong to scripts.
- **Changing the form changes no word.** Paragraphs of a novel stay paragraphs, and stand on script pages like action. Nothing is guessed into names and lines. It is one item in the File menu, and one quiet line on a page that is still empty.

## Fountain and Final Draft

- **Fountain is plain text with published rules.** A trial wrote and read 20,000 random scripts, with letters that Fountain itself uses, and every line came back with its kind and its words. It had no bold or italic words yet.
- **What Fountain can't hold:** a line that stands in round brackets as a whole comes back as an aside, and a line without a name above it as action. Stage directions, settings and body text come back as what a screenplay calls them, unless the author says it is a play. Footnotes, pictures and languages have no place in it. Labels, notes, targets and pinned things stay in the project anyway.
- **Coming in,** words are kept as they are, capitals too. Notes, sections and synopses of the file are listed before anything is made, like everything a Word file has that we can't take.
- **Final Draft's file is readable (XML), but we found no description of it by its maker.** We can test that ours is well formed, that it comes back the same, and that we read files other people made. **That Final Draft opens it can only be shown by somebody who has it.** So it comes after Fountain, and isn't offered before that.

## The same everywhere

| Part | What changes |
|---|---|
| Search | Nothing. "Ansgar" finds the name above the lines. |
| Rename | Nothing for stored names. Names in capitals from other apps are handled already. "(V.O.)" stays. |
| Cards | What somebody says is known without guessing. |
| Holes | Square brackets are one, also in a name: "[who?]". Round ones never. A direction or an aside that stands in square brackets as a whole is none, as today. |
| Print, PDF, Read as pages | Script pages, with a choice of paper only. |
| Word | Has a style for each kind already. It needs the capitals and brackets of the page. |
| EPUB | Works for a play. Not offered for a screenplay. |
| Copying, VoiceOver | Other apps get what the page shows. VoiceOver says what a line is, and reads the name as a name and not letter by letter. |

## Order

1. **Writing and pages.** Say that a project is a screenplay or a stage play, Return and Tab, names and places offered, mistakes, headings that begin scenes, both kinds of pages with (MORE).
2. **Fountain,** in and out.
3. **A script inside a novel.**
4. **What the reading can still learn:** times of day, who is in a scene.
5. **Final Draft,** once somebody can open a file.
6. Scene numbers, two people at once, cast lists made from the book.

**Costly to change later,** because books will be written that way: capitals and brackets that aren't stored, and the rule that a heading begins a scene. Everything else, keys, words and looks, is a table.
