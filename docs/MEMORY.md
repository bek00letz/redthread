# The memory: who and where

Status: finds people and places, without an interface. The code is in `Packages/StoryMemory`. Rules for the app are marked **App**.

## How it reads

1. The text is cut into pieces of a few paragraphs. A model is asked who and what is named in each. The question holds nothing but the piece, so an answer stays good until those words change.
2. Every suggestion is looked for in the text. What is not there is set aside.
3. Plain search finds every mention: paragraph, range and exact words.
4. Plain rules decide which names belong together. All of this is worked out again from the whole text each time, so a small change gives the same result as a first reading.
5. The author's answers are applied. They always win.

`MemoryReader.read` takes a `Project`, the answers and the cache of the last reading. It returns a `StoryRecord`, a report and the next cache. It never fails: without a model it uses the project's own items, the answers and older suggestions, and the report lists what was not read.

**App:** keep the cache on this Mac, never in the project. Show `report.unread` in plain words, and `report.unplacedAnswers` as answers to look at again.

## What the three states mean

| State | Meaning |
|---|---|
| Certain | The author said so, in an answer or in an item of the project. Nothing else is ever certain. |
| Likely | The best reading of the text, shown as found and never as fact. |
| Question | Nothing was joined. The author decides. |

- **Only the author makes anything certain.** Whether two uses of a name mean one person depends on what the text means, and no rule or model can settle that. `Judgement` has no way to build a certain one except `.author`.
- **The reasons say how strong a likely one is.** `usedInSameChapter` (the first name follows the full name) and `wholeSentence` ("Larkhouse stood in Upper Sallow.") are the strongest. `sameSpelling` alone, in a later chapter, is weaker.
- **An item settles its names and its kind,** not every use of those names in the text. `.onlyOne(name)` and `.same` settle the mentions too.
- **Those answers leave out what looks like something else,** and it stays a question: a name after "the" or "a" ("the Marta"), right before a common noun ("Rose petals"), a possible ordinary word or date, or part of a longer name. The Mac's own word tagger tells nouns from verbs and is sometimes wrong, so a few plain mentions stay questions too. These signs are English, so in other languages the answers make mentions likely, not certain.
- **A model alone never joins two names.** It can support a rule, lower its certainty, or become a question.
- **A second opinion can support or question a link.** Draftline's engine can take that part later.
- **A title never decides who someone is.** "Mrs. Lee" beside Ann Lee is a question.
- **Two people may share a name.** `.mention(passage, is:)` with a new identity makes the second one.
- **People in separate worlds are never joined.** Title pages, dedications, epigraphs, forewords, acknowledgements and notes are not read.
- **Identities** come from the project's item, then the last reading, then the words themselves.

**App:** put the best supported cases first and let the author settle many at once. When the author confirms someone, make a project item with the same identity, so it no longer depends on the cache.

## Scores

"Same person" counts the links between names in the answers. The second story was written before the code and scored once the code was committed. The agent that wrote the code also wrote that story, its marks and its answers, so it is a check, not proof. Every run shows the full tables.

There are no author answers in these, so nothing is certain. How many of the likely ones are right is what matters.

| Story and suggestions | What | Likely, right | Likely, wrong | Question | Missing |
|---|---|--:|--:|--:|--:|
| Practice, Apple's model | Same person | 2 | 0 | 0 | 3 |
| | Place inside place | 0 | 0 | 0 | 2 |
| Practice, correct by hand | Same person | 3 | 0 | 2 | 0 |
| | Place inside place | 0 | 0 | 1 | 1 |
| Second, Apple's model | Same person | 8 | 0 | 2 | 5 |
| | Place inside place | 0 | 0 | 0 | 1 |
| | Single mentions | 36 | 5 | 3 | 7 |
| Second, correct by hand | Same person | 10 | 0 | 3 | 2 |
| | Place inside place | 1 | 0 | 0 | 0 |
| | Single mentions | 44 | 3 | 2 | 0 |

With Apple's model about one likely mention in eight is wrong: the baby taken for the great-grandfather he was named after, the girl Petra for the doctor Petra, and "the house" and "the station" for named places.

The rules were changed twice after the second story was first scored, so it is no longer unseen. First, a word without a capital ("girl", from "the Vance girl") was no longer taken for a surname. Then certainty was left to the author, after other sentences showed the old rules certain and wrong. That moved one right mention to a question and corrected none.

## What it cannot do yet

- **Two people with the same full name** are joined as likely when nothing in the text says there are two.
- **A nickname with a surname** ("Gus Fenn" for August Fenn) is not linked and not asked about.
- Title, date and containment rules know English only. In other languages changed name endings are not followed.
- Scene headings and cues in scripts are read like other text.
- Changing a very long run of short paragraphs can ask about more than one piece again.
