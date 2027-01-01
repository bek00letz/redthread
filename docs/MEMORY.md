# The memory: who and where

Status: finds people and places, without an interface. The code is in `Packages/StoryMemory`. Rules for the app are marked **App**.

## How it reads

1. Plain rules go through the whole book and suggest names. That takes seconds and needs no model. See [Rules first](#rules-first).
2. A model adds what they missed. The text is cut into pieces of a few paragraphs, and it is asked who and what is named in each. The question holds nothing but the piece, so an answer stays good until those words change.
   Apple's model is asked for plain lines ("person: Mr. Pell"), and once more about words that look like a name and were left out ("Winnie = Winifred"). See [How Apple's model is asked](#how-apples-model-is-asked).
3. Every suggestion is looked for in the text. What is not there is set aside.
4. Plain search finds every mention: paragraph, range and exact words.
5. Plain rules decide which names belong together. All of this is worked out again from the whole text each time, so a small change gives the same result as a first reading.
6. The author's answers are applied. They always win.

`MemoryReader.read` takes a `Project`, the answers and the cache of the last reading. It returns a `StoryRecord`, a report and the next cache. It never fails: without a model it uses the project's own items, the answers, older suggestions and what plain rules find, and the report lists what was not read.

With `isAsking: false` it asks nothing and lists in `open` what is left, for whoever asks at their own pace. `Packages/StoryReading` does that for the app ([READING.md](READING.md)) and keeps the cache on this Mac.

**App:** show `report.unread` in plain words. It lists what no model has read, also where the rules found somebody. Show `report.unplacedAnswers` as answers to look at again.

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
- **A title does say who someone is not.** Two titles that can't belong to one person never share a card: "Mr. John Vance" and "Mrs. John Vance", "Herr" and "Frau", and "Sir Robert" and Mr. Robert Vance. `TitleWords.swift` has the titles of each language and whom they speak of, and is the only place that does.
- **Two people may share a name.** The text can say so, or the author ([below](#several-with-one-name)).
- **People in separate worlds are never joined.** Title pages, dedications, epigraphs, forewords, acknowledgements and notes are not read.
- **Identities** come from the project's item, then the last reading, then the words themselves. Two that were one for a while each get their own back.

### Several with one name

| The text says | What happens |
|---|---|
| "There were two Toms" with "old Tom" somewhere, "the younger Mara", "Tom taught his grandson Tom", "her mother, also called Mara", "Tom Marsh Sr." and "Tom Marsh Jr.", "old Tom" and "young Tom" in one scene | Kept apart without asking |
| "His son Tom" and "his grandson Tom", "Sr.", "Jr." and "III", "three Toms" with an old and a young one | Three, kept apart without asking. The same for more |
| "There were two Toms" and no more, "the other Tom", "old Tom" and "young Tom" in different scenes | Asked: one person or two? |
| "There were three Toms" and only "old Tom" besides, "the third Tom" | Asked: one person or three? |
| "Old Tom" now and then, and "Tom" | Nothing. He may just be old. `StoryRecord.hints` keeps it, for when two facts about him don't fit |
| "Her grandson Tom" with no other Tom in that sentence | Nothing. That is how anybody comes into a story |

`Namesakes` is the one rule for who is meant where. The reading goes by it, and so does the list in which the author tells them apart.

- What stands beside a name counts for that place only. Of three, "old" is the one who alone is older than the others. If "young" may be two of them, it stays open.
- "His grandson" and "his grandfather" are the same two from either end. "His son" and "his grandson" are two, besides him.
- What the author said counts for the bare name in the same scene, then in the same chapter, as long as it is one person there.
- Someone who alone goes by the bare name has every place nobody else is named in. If both are called something else, those places stay open. They are on nobody's card, and `SharedName.rest` holds them.
- An answer is a `mention` for each place the author settled: with a new identity for the new person, and with the name for the one who had the card. The file format has nothing new for this. `only-one` joins them all again. To join two of three, the places of one become the other's.
- If the author knows of one more than the text does, those the text speaks of stay.
- `StoryRecord.whoIsNow` says who an identity kept in the project is in this reading. Everything that belongs to somebody goes by it.

**A kind may be unknown.** `StoryEntity.kind` is `.known(.person)`, `.known(.place)` or `.unknown`, and can't be compared with `.person` alone, so nobody can forget the third case. It is unknown when nothing shows what a name names, when the text is read both ways, and when the author pointed at words without saying what they name. The author is asked, and until then:

| Where | What an unknown one gets |
|---|---|
| Memory | Mentions, and its own card. Not joined by rules that hold only for people, and never inside a place or around one |
| Facts | None, because every fact is about a person or about a place. "She" nearby may mean it, so that stays open |
| Dates | An age beside it belongs to nobody |
| Renaming | Found and renamed whole. No first name or surname is suggested, and nothing is doubted for sounding like a place |
| `confirm` | Needs the kind from the author |

**App:** put the best supported cases first and let the author settle many at once. When the author confirms someone, make a project item with the same identity, so it no longer depends on the cache.

## Rules first

`NameFinder` looks for names by plain rules and with the Mac's own word tagger, always and in the whole book. No model, no network. So there is a list after seconds, also on an older Mac, with Apple Intelligence switched off, or while a model is still downloading. The model then reads passage by passage and adds names used once, nicknames, places, and what an unknown name is.

**What the rules found never goes because of a model.** It depends on the text alone.

| The model | What happens to a name the rules found |
|---|---|
| Names it too | Stays, now with both reasons, `modelSuggests` and `plainRules` |
| Says what an unknown one is | Gets that kind, and the question is gone |
| Leaves it out, or never read the passage | Nothing. Silence is no answer, so it is no question either |
| Takes a person for a place, or the other way round | The author is asked: person, place or neither? |
| Was asked about this very word, said "neither", and names it nowhere | The author is asked the same |
| Reads it longer or shorter: "Kelpie rock" for Kelpie, "Munich" for "Left Munich" | The same card under the better name. Shorter only if the first word always begins a sentence, or the model said that it is no name |

- **The card stays** through all of this, with its identity and its place in the list.
- **The author's answer beats both,** whether they agree or not. What was said about one name of somebody holds for all their names, and the question doesn't come back.
- **The model never sees the rules' list before it reads.** Its answer is its own, so that agreeing means something. Adding the rules' names to the second question, about words it left out, was tried on the texts seen before. It found nobody new and brought one slip, because that question already has every word with a capital inside a sentence. So it was left out.
- **What only the rules have read still counts as unread,** in `report.unread` and in `gaps`.

**It looks, then it chooses.** Looking counts how each word with a capital is used in a passage: inside a sentence or at its start, after "the", after "said", after "Mrs.", before "Road", after "in", above lines in a script. That is kept in the cache, so an unchanged passage is not looked at again. Choosing weighs the counts of the whole book, afresh each time.

| Kept | Left out |
|---|---|
| Used as a name more than once | The first word of a sentence, unless something else speaks for it |
| Once, but as only a name is: "said Mara", "Dr. Thole", "Sallow Road" | Days, months, feasts, peoples, titles alone, words with a number ("Room 12") |
| Once inside a sentence, if the Mac's tagger calls it a name | Headings, signs in capitals, families ("the Fenns") |

- **The rest goes to `report.passedOver`** and nowhere else: words seen once with nothing to speak for them. **App:** don't show them as found.
- **Nothing it finds is certain.** The reason is `plainRules`.
- **Where nothing shows if it is somebody or somewhere, it says so.** The kind is `.unknown` with the reason `kindUnknown`, and the author gets "person, place or neither?". The Mac's tagger often takes a person for a place, so its word never makes a place.

### Names of several words

"The Wardens of the North" is one name, and "Wardens" and "North" are none, unless they also stand alone in the book. Looking notes both, the whole and its halves. The whole book then decides.

| Written | What becomes of it |
|---|---|
| "The Wardens of the North" | One name. Once is enough if the book never writes "wardens" small, or if the words show a place. Otherwise twice |
| In quotation marks or italics of its own | One name, also once, also "the House in the Reeds" |
| "The Hound and the Kettle", "the House in the Reeds" without them | One name from the second time, if neither half comes alone. Otherwise two |
| "The Duke of Vell", "the King of Spain" | Somebody, each of them by themselves |
| "Tilda of Vell", "Captain Marsh of the Kelpie" | Tilda and Captain Marsh. Without "the" before it, it is a name and where they are from |
| "The Battle of Hastings", "the first of May", "Some of the Slovaks", a heading | No such name. The halves count as they would alone |

- **What it is, only the words show.** "We climbed the Wardens of the North" is a place. Several ("Daughters of the Ash") are never taken for one person, whatever they do. Otherwise the author is asked.
- **"The Wardens" alone** is another name of the same card, if only one name in the book begins like that.
- **What the author said about "Wardens" holds for the whole,** if it stands nowhere else or only as "the Wardens": the kind, the card, and also that it is no name. If two names begin like that, only the kind does.
- **A place the author knows** that stands only in "the Duke of Vell" stays a place, and the Duke isn't listed.
- **A rename changes the whole.** `NameWords` knows these names, and `NameParts` doesn't take them apart.
- **English only.** German writes every noun with a capital, and the languages with other small words weren't tried. There nothing is done.

| What the rules alone find | Better | Worse |
|---|---|---|
| *Pride and Prejudice*, *Sense and Sensibility* | No change | No change |
| *Dracula* | "Gulf of Finland" for "Gulf" and "Finland", "President of the Incorporated Law Society", "Jack Straw’s Castle" in quotation marks, and a heading less | Four more that are neither are asked about: "Arabian Nights", "Stabbing Woman" and "Ugly Duck", all in quotation marks, and the Latin name of a moth |
| *Treasure Island* | "Duke of Cumberland" for "Cumberland", the ship "Viceroy of the Indies" for "Viceroy", "Cape of the Woods" for "Cape", and a heading no longer a place | None |

| Sixteen invented passages, rules alone | People: right | missed | Places: right | asked | missed | No name: listed | asked |
|---|--:|--:|--:|--:|--:|--:|--:|
| Before | 16 | 4 | 3 | 0 | 6 | 3 | 10 |
| Now | 19 | 1 | 8 | 1 | 0 | 0 | 5 |

Those passages were written and marked before they were scored, but by the agent that wrote the rules. The tables below didn't change.

### How well

Counted is every way a name is written, once in each text. *Asked* means found, but the author has to say what it is. *No name* is what was listed and is a thing, part of a name or an ordinary word.

| Texts and who read them | People: right | asked | wrong kind | missed | Places: right | asked | wrong kind | missed | No name: listed | asked |
|---|--:|--:|--:|--:|--:|--:|--:|--:|--:|--:|
| Seen texts, rules alone | 168 | 32 | 0 | 30 | 57 | 18 | 3 | 10 | 1 | 2 |
| Seen texts, Apple's model alone | 204 | 18 | 0 | 8 | 85 | 0 | 1 | 2 | 20 | 1 |
| **Seen texts, rules and then the model** | **205** | **19** | **0** | **6** | **83** | **5** | **0** | **0** | **18** | **2** |
| Third set, rules alone | 33 | 6 | 0 | 10 | 8 | 8 | 1 | 3 | 4 | 0 |
| Third set, Apple's model alone | 42 | 6 | 0 | 1 | 18 | 0 | 0 | 2 | 13 | 1 |
| **Third set, rules and then the model** | **42** | **6** | **0** | **1** | **17** | **1** | **0** | **2** | **12** | **2** |

**What the rules first bring is a list within seconds, not better accuracy.** In the end it is about as good as the model alone: a few names fewer are missed, and a few more places are asked about, because the two don't agree on them.

**There is no unseen text left.** The third set is a story and 13 passages, written and marked before the finder. Its score for the rules alone was taken once, after the rules were committed. One rule came later, for "Room 12", and changed no figure. For rules and model together it counts as seen: that an extra word in front of a name goes when the model says it is no name ("the Beethoven Odile") was settled with this set in sight. The model alone has 42 people there instead of the 40 first published, because one passage, a script, was cut into parts that had never been recorded and so counted as refused. The same agent wrote the rules and the texts, so all of this is a check, not proof.

In the story of that set the rules alone found 15 of 16 people and all ten places, one of them as a person. In the short passages, where most names stand once, they missed 9 of 33 people.

The other texts are the second story, the 49 passages, three openings of novels in the public domain and a page in two alphabets. The rules were worked out on them, so those figures flatter the rules. `swift run -c release TryNames` prints every table and every slip.

In "Pride and Prejudice" (121,730 words) it finds the people and places a reader would list. It also takes Louisa and Clarke for places and lists "Regulars", "Commerce" and "Parsonage". It passes over Bath and Scarborough.

### Languages

| Language | Rules | What to expect |
|---|---|---|
| English | All | As in the tables |
| French, Spanish, Italian, Portuguese | Who speaks, titles, "in", streets | Tried on one invented page each, and a few passages of French and Spanish in the tables. Names used again were found there, those used once mostly become questions or are passed over |
| German | Like those, but a capital alone counts for nothing | People who speak or have a title. Most others are passed over, places above all |
| Any other with capitals (Dutch, Polish, Russian…) | Capitals inside a sentence only | A few names used again and again, mostly as questions. Changed endings make several names of one |
| Without capitals (Japanese, Arabic…) | None | Nothing |

### What it does not get

- Names used once with nothing to speak for them, and nicknames of any kind.
- Titles used as names ("the abbess"), and who "her father" is.
- "Ysolde of the Gate" as one name, and "the Angel of Death" once if the book also has an angel.
- A ship, a horse or a firm can be listed as somebody or as a question.
- On a Mac without word data it finds fewer: 128 people right instead of 168 in the texts seen before, and seven slips under *no name* instead of three.

## Scores

"Same person" counts the links between names in the answers. The second story was written before the code and scored once the code was committed. The agent that wrote the code also wrote that story, its marks and its answers, so it is a check, not proof. Plain rules went first in all of them but the typed answers. Every run shows the full tables.

There are no author answers in these, so nothing is certain. How many of the likely ones are right is what matters.

| Story and suggestions | What | Likely, right | Likely, wrong | Question | Missing |
|---|---|--:|--:|--:|--:|
| Practice, Apple's model | Same person | 2 | 0 | 0 | 3 |
| | Place inside place | 0 | 0 | 0 | 2 |
| Practice, correct by hand | Same person | 3 | 0 | 2 | 0 |
| | Place inside place | 0 | 0 | 1 | 1 |
| Second, Apple's model | Same person | 7 | 0 | 4 | 4 |
| | Place inside place | 1 | 0 | 0 | 0 |
| | Single mentions | 43 | 2 | 5 | 0 |
| Second, Apple's model as first asked (typed answers) | Same person | 8 | 0 | 2 | 5 |
| | Place inside place | 0 | 0 | 0 | 1 |
| | Single mentions | 36 | 5 | 3 | 7 |
| Second, correct by hand | Same person | 10 | 0 | 3 | 2 |
| | Place inside place | 1 | 0 | 0 | 0 |
| | Single mentions | 44 | 3 | 2 | 0 |

The practice story scores the same both ways, 2, 0, 0, 3 and 0, 0, 0, 2.

With Apple's model two of 45 likely mentions are wrong: the girl Petra taken for the doctor Petra, and "the woman" for somebody. With typed answers it was five of 41.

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

## Who may be one person

The memory goes by how names are written. `WhoIsWho` in `Packages/StoryFacts` goes over what it asks, because by then it is known whom the book calls "she" and who has a mother. It joins nothing. A question whose answer anybody can see is worse than none, so in doubt nothing is asked.

| Asked | Not asked |
|---|---|
| "Lizzy" and Elizabeth, "Gus Fenn" and August Fenn: a short form the table in `PersonName.swift` knows | They have different family names, or one sentence names both. "Elizabeth, called Lizzy" doesn't count |
| "Mr. Darrow" and Edmund Darrow | He and she, "Lady" and "Miss", "Miss" and "Mrs.", the wives of two men |
| "Darrow" alone, and whoever it was found to mean elsewhere | Named side by side ("Ann and Miss Lee"), or together in more than four sentences |
| "Miss de Bourgh" and "Miss De Bourgh" | "Mr. Lee" and Tom Lee, if Tom has a father in the book. "Mrs. Lee" and Ann, if there is a Miss Lee who may be Ann |
| "Mrs. Tobin Hale" and Tobin Hale, if nobody knows whether Tobin is she | "Eliza Crane" and "Betty", if nobody in the book is called Elizabeth and they share no family name |

**Whose name is it?** "Mrs. Charlotte Vance" is Charlotte. "Mrs. John Vance" is John's wife, because John is a man's name, or because the book has a "Mr. John Vance" or calls John Vance "he". She has a card of her own, and John is none of her names. Where that is unclear it is asked.

**A bare name** that several have goes by chapter to the only one who is written there with it. "Lydia" is no sign that "Wickham" is she, and whoever is only ever "Mrs. Vance" or "Sir John" isn't taken for Vance or John.

- More than three to choose from is no question. A name several share that stands only once is none either.
- `PersonName` also has a short list of first names that are nearly always a woman's or a man's. It counts only where neither a title nor the book shows it.
- "Colonel Fitzwilliam" is no longer joined to Fitzwilliam Darcy: such titles go with a family name.
- What a model said and names in two alphabets are asked as before.
- Two names in two alphabets that begin with the same three sounds are asked about too, if one is as short as a nickname: "Kate" and "Катя". They are never joined without the author. Of 40 such pairs the app knew 13 before and knows 30 now. In a book with ten first names in each alphabet, it asks wrongly about once in three books.

| Questions with a right answer among them, and without | Before | Now |
|---|--:|--:|
| "Pride and Prejudice", on which this was worked out | 15, 10 | 19, 1 |
| Eight invented stories, 63 passages and openings of three novels | 12, 10 | 12, 5 |

Of the second row the first score was not taken down apart, and three rules came after it, so it flatters too. The 15 and 10 were counted in the older, kinder way. The first novel that nobody had tried is in [READING.md](READING.md#who-is-who-in-a-whole-novel).

**Family.** What people are to each other, and when that is shown or asked, is in [FACTS.md](FACTS.md#who-is-what-to-whom).

## What it cannot do yet

- **Two people with the same name** are joined as likely when nothing in the text says there are two. The author can say so on the card.
- The words that tell people with one name apart are known in English only.
- **A nickname is never linked.** "Gus Fenn" and August Fenn are asked about, if the table of short forms has the name ([below](#who-may-be-one-person)). A nickname that comes from nothing in the name ("Stubbs") is not.
- Title, date and containment rules know English only. In other languages changed name endings are not followed.
- A model reads scene headings and cues in scripts like other text. Only the plain rules treat them apart.
- Changing a very long run of short paragraphs can ask about more than one piece again.
