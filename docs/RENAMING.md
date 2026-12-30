# Rename everywhere

Status: plans and applies a new name, without an interface. The code is in `Packages/Renaming`, and the change itself is `Project.rename` in `Packages/ProjectCore`. Rules for the app are marked **App**.

## How it works

1. `NewName(for:to:)` takes someone from the memory and their new full name, and suggests what each other name becomes: first name, surname, with a title. A nickname is kept, because only the author knows what becomes of it. A new name of one word says nothing about the surname, so that is kept too.
2. `Renamer.plan` looks for every form in every text: paragraphs, footnotes, captions, picture descriptions, titles, notes, card names and the author's answers. It changes nothing.
3. The plan has three groups and a list of what the new name breaks nearby.
4. `plan.apply(entries, to:)` makes the change with the entries the author ticked, all or none. It refuses if the project is no longer the one the plan was made for.

**App:** let the author change every line of the suggested names before the plan is made. Say which nicknames are kept. Call `apply` inside `ProjectSession.largeChange`, which saves a version first and makes one undo. If it refuses, make a new plan and say that the text changed meanwhile.

## The three groups

| Group | Meaning |
|---|---|
| Sure | The author settled that these words mean this person, and nothing beside them could make them another name. Also the name on its own card. |
| Look at these | Everything else that could be it, with the reasons. |
| Left alone | Seen, and not it or not to be touched, with the reason. |

- **The memory alone never makes anything sure.** What it finds likely is put to the author. Until the author has answered `.onlyOne`, `.same` or `.mention` for a name, all its places in the text are under "look at these".
- **Titles, notes and descriptions** are not read by the memory. They are sure only if the author said that everyone with this name is one person.
- **Pointing at the words settles who is meant,** also after "the" or in italics. It doesn't settle how a name across two lines or with half a word in bold is written.
- **"Look at these" holds:** a name after "the" or "a", before a common noun, beside another word with a capital, in italics or quotation marks by itself, after "aboard" or "called", with a hyphen, joined to another word, across two lines, or spaced otherwise. Also "the Vances", "M. Vance", "Mrs. Vance", and any name someone else has too.
- **"Left alone" holds:** "Rosemary", "she rose", "5 May", "Bo Vance", "Vance Street", someone else's mention, a name the author keeps, front and back matter, and other worlds.

**App:** tick "sure" from the start and nothing else. Show each entry in its sentence with the old and the new words, and say why it is there in plain words. Let the author write other words for one entry (`entry.new`). An entry with `new == nil` needs words before it can be ticked. "Left alone" can stay closed, with its number.

## The new words

- "Marta's" becomes "Edda's" with the same kind of apostrophe, and "James'" becomes "Vera's". "MARTA" becomes "EDDA".
- Only the words that differ are replaced, so italics, a line break and what stands between two names stay as they are. New words take the marks of the first letter they replace.
- Renaming there and back gives exactly the project from before. The one exception is a name with marks that begin or end inside a word: the new word has other letters, so there is nowhere to put them. It is always under "look at these". Undo brings it back.
- **Pronouns are never changed.**

## Nearby

Listed, never changed: "a" before a vowel, a line about letters or spelling, a spelled-out name, initials, a name at the end of a line of verse or beside "rhymes", the same word without a capital close by, "namesake" and words like it, names that were in alphabetical order, someone else with the same or nearly the same name, and a new name that is already in the text.

**App:** show these after the change is chosen, as things to look at, each leading to its place. They have no tick.

## Languages

A language is a value of `RenameLanguage`, not more code. English is the only one filled in. In Romanian, Russian, German and others where names take endings, nothing in the text is ever sure, and a changed form such as "Martei" is listed without new words. The same holds for a language the table doesn't have.

## Scores

SCORES

## What it cannot do yet

- A nickname the project doesn't know, and a misspelled name ("Matra"), are not found.
- The signs that a name is something else are lists of English words and the Mac's own word tagger. What they miss is sure only where the author also said that everyone with this name is one person.
- Rhymes are only noticed at the end of a line of verse or beside the word "rhyme". Plays on a name are only noticed when the same word stands close by.
