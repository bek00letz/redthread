# Rename everywhere

Status: in the app, as a list in the sidebar's place. The rules are in `Packages/Renaming`, the list and its words in `RenameList` (`StoryCards`), and the change itself is `Project.rename` in `Packages/ProjectCore`. Rules for the app are marked **App**. How the window works is in [APP.md](APP.md).

## How it works

1. `NewName(for:to:)` takes someone from the memory and their new full name, and suggests what each other name becomes: first name, surname, with a title. A nickname is kept, because only the author knows what becomes of it. A name of theirs that isn't in that list is put to the author without new words. A new name of one word says nothing about the surname, so that is kept too.
2. `Renamer.plan` looks for every form in every text: paragraphs, footnotes, captions, picture descriptions, titles, the author's name, notes, the pinboard, card names and the author's answers. It changes nothing.
3. The plan has three groups, the author's own notes, and a list of what the new name breaks nearby.
4. `plan.apply(entries, to:)` makes the change with the entries the author ticked, all or none. It refuses if the project is no longer the one the plan was made for.

**App:** let the author change every line of the suggested names before the plan is made. Say which nicknames are kept. `ProjectSession.rename` applies the list as one `largeChange`, which saves a version first and makes one undo. If it refuses, the list catches up and shows what is new before anything changes.

## The three groups

| Group | Meaning |
|---|---|
| Sure | The author settled that these words mean this person, and nothing beside them could make them another name. Also the name on its own card. |
| Look at these | Everything else that could be it, with the reasons. |
| Left alone | Seen, and it can't be this person, or the author settled it otherwise. With the reason. |

- **The memory alone never makes a short name sure.** What it finds likely is put to the author. Until they have answered `.onlyOne`, `.same` or `.mention` for "Marta", its places in the text wait for them.
- **A first name with its surname is that person,** without being asked, unless somebody else has the whole name or something beside it speaks against it: "the Marta Vance", "another Marta Vance", "Marta Vance Street".
- **One question instead of many.** The app plans as if everyone called "Marta" were this one (`settled`). What is sure for nothing else has the reason `.everyone`, and the list holds it back behind one question: "Is “Marta” always Marta Vance?" Places with a reason of their own are asked one by one.
- **The whole book counts, not only the sentence** (`Shown`). If a name speaks, nods or is "herself" at least five times and is never a place or a thing anywhere, then "a letter came from Marta" is from her, and the tagger's guess that she is a town doesn't count. One "lived in Marta" or "the ferry Marta" anywhere, and every such place is asked about again.
- **"Everyone called Paris is one person" says which person, not that every Paris is a person.** So a name goes to "look at these" when the words beside it can point to a place ("went to", "left", "in", "the streets of") or a saying ("Jack of all trades"), or when the Mac's own tagger takes it for a place, there or in a short sentence that says nothing of one.
- **What the memory thinks never leaves a place out.** "Bo Vance" is put to the author until they have a card for Bo. "Aunt Marta" and "Mr. Vance" are put to them until they have said who is meant, because a title doesn't say.
- **A wife who goes by her husband's name** ("Mrs. John Vance") may or may not go along when John gets another name, so every such place is asked about, also once the author said that every "John" is he. When she gets another name, "John" isn't one of hers. What counts as a title comes from the reading (`StoryRecord.titleWords`), in the language of the book.
- **Titles and descriptions** are not read by the memory. A short name in them is sure only if the author said that everyone with this name is one person.
- **The title page** goes along with the title: what is sure in one is sure in the other. What the pages repeat, such as the title at the top of each, comes from there. Whoever wrote the book may have a name from it, so those places are always put to the author, and a "Marta" inside a longer name of theirs is left alone.
- **The author's own notes** are a group of their own (`ownNotes`), ticked from the start unless something in them speaks against it. What they jotted down for a question and the words on a thread of the pinboard are among them.
- **A name in a hole** is judged like other words nobody reads: the author's word and the words around it decide.
- **The card goes along,** and so do the author's answers. Somebody without a card of their own is known by their names, so a "Brandt" the author kept may take over the old identity. `whoIsNow` then goes by the full name.
- **A quote** is always put to the author. It may be a letter from the story, where the old name would be a mistake nobody sees, or somebody else's words.
- **Pointing at the words settles who is meant,** also after "the" or in italics. It doesn't settle how a name across two lines or with half a word in bold is written.
- **"Look at these" holds:** a name at the end of a phrase with "the", "a" or a word like them ("a good Christian", "no Marta"), before a common noun, beside another word with a capital, in italics or quotation marks by itself, after "aboard", "in" or "called", beside words that say what it is ("the ferry, Marta") or tell people apart ("old Marta"), with a hyphen, joined to another word, across two lines, or spaced otherwise. Also "the Vances", "M. Vance", "Mrs. Vance", a name of theirs the author wasn't asked about, and any name someone else has too.
- **"Left alone" holds:** "Rosemary", "she rose", "5 May", "J. Vance" when no name of theirs begins with J, "Vance Street" when the memory has it as a place, a longer name the author has a card for, a mention the author settled as someone else, a name the author keeps, front and back matter except the title page, and other worlds.

**App:** tick "sure" from the start and nothing else. Show each entry in its sentence with the old and the new words, and say why it is there in plain words. Let the author write other words for one entry (`entry.new`). An entry with `new == nil` needs words before it can be ticked. What is left alone isn't listed. A small line at the end says that older versions keep the old name, and which chapters can't be read right now.

## The new words

- "Marta's" becomes "Edda's" with the same kind of apostrophe, and "James'" becomes "Vera's". "MARTA" becomes "EDDA".
- Only the words that differ are replaced, so italics, a line break and what stands between two names stay as they are. New words take the marks of the first letter they replace.
- Renaming there and back gives exactly the project from before. The one exception is a name with marks that begin or end inside a word: the new word has other letters, so there is nowhere to put them. It is always under "look at these". Undo brings it back.
- **Pronouns are never changed.**

## Nearby

Listed, never changed: "a" before a vowel, a line about letters or spelling, a spelled-out name, initials, a name at the end of a line of verse or beside "rhymes", the same word without a capital close by, a letter by itself ("with an a"), "namesake" and words like it, names that were in alphabetical order, someone else with the same or nearly the same name, and a new name that is already in the text.

**App:** "May no longer fit", closed, after everything that changes. Each leads to its place, and none has a tick.

## Languages

A language is a value of `RenameLanguage`, not more code. English is the only one filled in. In Romanian, Russian, German and others where names take endings, nothing in the text is ever sure, and a changed form such as "Martei" is listed without new words. The same holds for a language the table doesn't have.

The rules need the Mac's own word data to tell people from places, and a Mac may lack it for a language. The plan asks a few words with known answers first (`KnownWord` in `Packages/StoryMemory`, shared with everything else that asks about words). If one comes back wrong, nothing in the text is sure unless the author points at it, and the reason is `noWordData`. **App:** say it plainly: "This Mac can't tell people from places in this language yet."

## Scores

The first story was used to make the rules. The second was written before the code and scored once the code was committed. The agent that wrote the code also wrote both stories and their marks, so this is a check, not proof. In both, the author has settled the first name; in the first story also the full name.

| Story | What | Sure | Look at these | Left alone | Not listed |
|---|---|--:|--:|--:|--:|
| First | Should change (23) | 14 | 9 | 0 | 0 |
| | Only the author knows (6) | 0 | 6 | 0 | 0 |
| | Must not change (9) | 0 | 5 | 1 | 3 |
| Second, first score | Should change (21) | 9 | 11 | 1 | 0 |
| | Only the author knows (3) | 0 | 3 | 0 | 0 |
| | Must not change (12) | 0 | 5 | 6 | 1 |
| Second, now | Should change (21) | 12 | 9 | 0 | 0 |
| | Only the author knows (3) | 0 | 3 | 0 | 0 |
| | Must not change (12) | 0 | 5 | 6 | 1 |

**No wrong change is sure** in either, and a test keeps it so. "Not listed" is right where the name isn't there, as in "Martha". Of the things a new name breaks, all 7 and all 4 that were marked are listed, with two more in the first and one in the second.

The second story is no longer unseen. Its first score showed "Miss Hale" left alone, because the memory took it for someone else. A name that differs only by a title is now put to the author. After that, about 65 single sentences were tried, and signs such as "another Marta", "Marta the elder" and "the ferry, Marta" were added. Then a reviewer's own sentences showed "Paris left Paris" as sure and "Aunt Marta" left alone, and the rules about places, sayings and what the memory thinks were made. "A good Christian" was found the same way.

**How much is asked.** Measured on *Pride and Prejudice* (public domain, the copy in `Engine/Fixtures`), after the author said that everyone with this first name is this person. `AskingTests` prints the table. Family members who only have the surname are not counted.

| Name | Places | Asked before | Asked now | Now, in 100 |
|---|--:|--:|--:|--:|
| Elizabeth | 634 | 67 | 21 | 3 |
| Jane | 292 | 37 | 9 | 3 |
| Charlotte | 85 | 77 | 11 | 13 |
| Lydia | 170 | 168 | 11 | 6 |
| Georgiana | 15 | 14 | 14 | 93 |

Before, the tagger's word that a name is a place was enough to ask, and it says so of most Lydias. Now the whole book counts: a name that speaks, nods or cries out at least five times, and is nowhere used as a place or a thing, is somebody. Words right beside the name still count each time. All 309 places that became sure were read one by one, and each is the right person. Georgiana never speaks, and the Mac knows a place by her name, so each of her places is still asked about. Less than that isn't safe: a town by that name would look the same.

## What it cannot do yet

- A name in a label, such as "Marta's chapters", keeps the old name.
- A nickname the project doesn't know, and a misspelled name ("Matra"), are not found.
- The signs that a name is something else are lists of English words and the Mac's own word tagger. What they miss is sure only where the author also said that everyone with this name is one person.
- A name that is also a well-known place is asked about at every place, until the book shows five times that it is somebody.
- **A place can still be sure in one case:** the author settled the name, the tagger doesn't know it as a place, and nothing beside it says so. "Chelsea is expensive" and "Devon has red cliffs" are such cases. Of 59 names that are both, tried by themselves, the tagger knew about 40. It also takes about 8 of 61 ordinary names, such as Ida and Olga, for places, and those are always put to the author.
- 9 of the 21 places that should change in the second story were put to the author, most because the memory was not certain of them. In a long book that is a long list.
- Rhymes are only noticed at the end of a line of verse or beside the word "rhyme". Plays on a name are only noticed when the same word stands close by.
