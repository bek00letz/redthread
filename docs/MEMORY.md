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
| Certain | The author said so. Or a first name follows its full name in the same chapter, in English, with nothing against it. Or a name is spelled the same in the chapter where it first appears. Or a plain sentence says one place is in another. |
| Likely | The best reading, shown as found. The same spelling in a later chapter is only likely, because two people can share a name. |
| Question | Nothing was joined. The author decides. |

- **A model alone never joins two names.** It can support a rule, lower its certainty, or become a question.
- **A second opinion never makes anything certain.** Draftline's engine can take that part later.
- **A title never decides who someone is.** "Mrs. Lee" beside Ann Lee is a question.
- **Two people may share a name.** `.mention(passage, is:)` with a new identity makes the second one. `.onlyOne(name)` says there is just one, and makes the clear mentions certain.
- **People in separate worlds are never joined.** Title pages, dedications, epigraphs, forewords, acknowledgements and notes are not read.
- **Identities** come from the project's item, then the last reading, then the words themselves.

**App:** when the author confirms someone, make a project item with the same identity, so it no longer depends on the cache.

## Scores

"Same person" counts the links between names in the answers. The second story was written before the code and scored once the code was committed. The agent that wrote the code also wrote that story, its marks and its answers, so it is a check, not proof. Every run shows the full tables.

| Story and suggestions | What | Certain, right / wrong | Likely, right / wrong | Question | Missing |
|---|---|--:|--:|--:|--:|
| Practice, Apple's model | Same person | 1 / 0 | 1 / 0 | 0 | 3 |
| | Place inside place | 0 / 0 | 0 / 0 | 0 | 2 |
| Practice, correct by hand | Same person | 1 / 0 | 2 / 0 | 2 | 0 |
| | Place inside place | 0 / 0 | 0 / 0 | 1 | 1 |
| Second, Apple's model | Same person | 1 / 0 | 7 / 1 | 2 | 5 |
| | Place inside place | 0 / 0 | 0 / 0 | 0 | 1 |
| | Single mentions | 17 / 0 | 20 / 6 | 2 | 7 |
| Second, correct by hand | Same person | 1 / 0 | 9 / 0 | 3 | 2 |
| | Place inside place | 1 / 0 | 0 / 0 | 0 | 0 |
| | Single mentions | 18 / 0 | 26 / 3 | 2 | 0 |

The same tests feed it suggestions that are badly wrong on purpose: everyone filed under one person, months listed as people, places inside each other at random. Nothing wrong became certain there either.

**After scoring, one mistake was mended:** a word without a capital ("girl", from "the Vance girl") was taken for a surname. With that, the second story with Apple's model has 7 / 0 likely links and 20 / 5 likely mentions. Nothing else changed.

## What it cannot do yet

- **Two people with the same full name** are joined as likely when nothing in the text says there are two. Inside one chapter that could even be certain, and wrong.
- **A nickname with a surname** ("Gus Fenn" for August Fenn) is not linked and not asked about.
- Title, date and containment rules know English only. In other languages first names reach likely at most, and changed name endings are not followed.
- Scene headings and cues in scripts are read like other text.
- Changing a very long run of short paragraphs can ask about more than one piece again.
