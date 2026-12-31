# The memory: who and where

Status: finds people and places, without an interface. The code is in `Packages/StoryMemory`. Rules for the app are marked **App**.

## How it reads

1. The text is cut into pieces of a few paragraphs. A model is asked who and what is named in each. The question holds nothing but the piece, so an answer stays good until those words change.
   Apple's model is asked for plain lines ("person: Mr. Pell"), and once more about words that look like a name and were left out ("Winnie = Winifred"). See [How Apple's model is asked](#how-apples-model-is-asked).
2. Every suggestion is looked for in the text. What is not there is set aside.
3. Plain search finds every mention: paragraph, range and exact words.
4. Plain rules decide which names belong together. All of this is worked out again from the whole text each time, so a small change gives the same result as a first reading.
5. The author's answers are applied. They always win.

`MemoryReader.read` takes a `Project`, the answers and the cache of the last reading. It returns a `StoryRecord`, a report and the next cache. It never fails: without a model it uses the project's own items, the answers and older suggestions, and the report lists what was not read.

With `isAsking: false` it asks nothing and lists in `open` what is left, for whoever asks at their own pace. `Packages/StoryReading` does that for the app ([READING.md](READING.md)) and keeps the cache on this Mac.

**App:** show `report.unread` in plain words, and `report.unplacedAnswers` as answers to look at again.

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
- **Identities** come from the project's item, then the last reading, then the words themselves. Two that were one for a while each get their own back.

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
| Second, Apple's model | Same person | 7 | 0 | 4 | 4 |
| | Place inside place | 1 | 0 | 0 | 0 |
| | Single mentions | 44 | 2 | 4 | 0 |
| Second, Apple's model as first asked (typed answers) | Same person | 8 | 0 | 2 | 5 |
| | Place inside place | 0 | 0 | 0 | 1 |
| | Single mentions | 36 | 5 | 3 | 7 |
| Second, correct by hand | Same person | 10 | 0 | 3 | 2 |
| | Place inside place | 1 | 0 | 0 | 0 |
| | Single mentions | 44 | 3 | 2 | 0 |

The practice story scores the same both ways, 2, 0, 0, 3 and 0, 0, 0, 2.

With Apple's model two of 46 likely mentions are wrong: the girl Petra taken for the doctor Petra, and "the woman" for somebody. With typed answers it was five of 41.

The rules were changed twice after the second story was first scored, so it is no longer unseen. First, a word without a capital ("girl", from "the Vance girl") was no longer taken for a surname. Then certainty was left to the author, after other sentences showed the old rules certain and wrong. That moved one right mention to a question and corrected none.

## How Apple's model is asked

It used to fill in a typed answer. Then [Apple's stricter safety filter always runs](https://developer.apple.com/documentation/foundationmodels/improving-the-safety-of-generative-model-output), whatever the app asks for, and it stops ordinary dark fiction. Those passages were also reported as unreadable instead of refused. Now the model answers in plain lines, read strictly by code. A line of another shape is ignored, and words that are not in the passage are dropped.

Both ways were scored on 49 short invented passages, 38 of them dark: crime, war, grief. They were marked before the model read them, except for twelve it had read before. A name counts as whole when it is given as written, also if only as "the same person as".

| First score of each | Refused | Whole names | Cut | Missed | Only part of a name, or no name | Not in the text | Same person: found, missed | Time |
|---|--:|--:|--:|--:|--:|--:|--:|--:|
| First new set (23), typed | 3 | 82 | 1 | 22 | 38 | 4 | 9, 11 | 129 s |
| First new set, plain, one question | 0 | 81 | 1 | 23 | 2 | 0 | 3, 17 | 20 s |
| Second new set (14), typed | 1 | 51 | 2 | 17 | 11 | 1 | 9, 8 | 78 s |
| **Second new set, plain, two questions** | **0** | **61** | **2** | **7** | **6** | **0** | **8, 9** | **20 s** |

- **One plain question was not better on names,** only on refusals, noise and time. It left out short forms such as "Maud" and "Winnie". So code now looks for words that look like a name and are on no list, and asks about exactly those. That way was settled with the first set in sight, and the second set was kept for the last score.
- **Without the refused passage** the second set is closer: 51 whole names typed and 54 plain.
- **Same person is no better,** 8 found against 9.
- After that score one slip in the code was fixed: "Mrs. Strake" was asked about as two words. The recorded answers and the tests have this version: 62 whole names in the second set, and 100 of 105 in the first, which is no longer unseen.
- The model is no longer asked which place is inside another. It never gave one that was right in these stories, and the rules read it from the text.
- It still misses titles without a name ("the abbess", "the librarian"), pet names ("Nelly-bell") and "Pippa" for Philippa.

## What it cannot do yet

- **Two people with the same full name** are joined as likely when nothing in the text says there are two.
- **A nickname with a surname** ("Gus Fenn" for August Fenn) is not linked and not asked about.
- Title, date and containment rules know English only. In other languages changed name endings are not followed.
- Scene headings and cues in scripts are read like other text.
- Changing a very long run of short paragraphs can ask about more than one piece again.
