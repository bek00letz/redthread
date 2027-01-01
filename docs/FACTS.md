# What a card says

Status: finds what the book says about its people and places, two facts that don't fit, and every passage that speaks of a fact. No interface yet. The code is in `Packages/StoryFacts`. Rules for the app are marked **App**.

The rules alone find between a quarter and a half of what a careful reader would. A model that reads whole chapters can add to that, if the author wants one. What it shows is mostly right, and it never says that anything is missing from the book.

## How it reads

1. The memory says who and where is in the story, and `StoryTime` says what is speech, a letter, a dream or a memory. There is no second copy of either.
2. Plain rules cut out short phrases that say how somebody is: "had red hair", "was the harbour master", "lived above the chandlery", "smelled of tar".
3. The rules decide whose it is. **If that isn't certain, it is a question and never a statement.** "Tom looked at Mara. Her hair was red" is a question until the book has shown that Mara is a "she". What belongs to somebody without a name is nobody's: "Greta combed her daughter's black hair" says only that Greta has a daughter. "Greta had her mother's green eyes" is about Greta.
4. The rules decide how it is said: by the story, or by somebody.
5. Where the words themselves don't show what kind of fact it is ("carried a pocket watch"), Apple's on-device model names the kind. It sees only the phrase, one at a time.
6. The author's answers are applied. They always win.

```swift
let reading = await FactReader(sorter: PhraseAsker(AppleModel())).read(
    project, record: memory.record, timeline: timeline, answers: answers, cache: cache, previous: lastReading
)
reading.facts(about: .item(mara))   // her card
reading.notFound(about: mill)       // look, light, sound, smell
reading.pairs                       // two that don't seem to fit
reading.echoes(of: fact)            // every passage that speaks of it
```

`previous` makes it read only the chapters that changed, and `cache` keeps the model's answers, so the same phrase is never asked about twice. The result is exactly that of a first reading. *Pride and Prejudice* takes about 2 seconds, one changed chapter 0.2. The model takes under a second for a phrase, and the practice stories need about ten each. A phrase it hasn't answered after twenty seconds is left for another time.

`Packages/StoryReading` keeps the cache on this Mac and the last reading in memory ([READING.md](READING.md)).

### Why Apple's model doesn't suggest the facts

That was the first plan. Asked to list what a passage says about its people, Apple's model gave most facts to the wrong person or the wrong sentence, repeated itself, listed events as facts, and found almost nothing about places. Checking its words against the book doesn't help when the words are there and the person is wrong. It is good at one small thing: saying what kind of thing a short phrase is. So that is all it does, and it can't invent anything, because no word of its own is ever shown. A reader that concludes something is another matter, and [has its own rules](#what-another-reader-concludes).

The price is that only sentences built in ways the rules know are read. So another model can be asked, one that was tried and is good enough.

### What a model that reads whole chapters finds

`FactAsker` gives it a chapter, the people and the places named there, and the kinds from `KindRow`, all but ties, which are [a question of their own](#who-is-what-to-whom). It answers in lines: name, kind, words, and who it is if the sentence doesn't say. Then plain code decides (`SaidFactCache.keep`, `FactReader.add`):

- **The words have to be in the text,** the name on the list, and the kind one that people or places have.
- **"He", "she" and "I" are somebody only if the book shows who:** the model has to copy other words of the passage that have the name in them. Without these the line is dropped.
- **It goes the same way as everything `ReadFacts` hands in.** Whether the story says it or somebody in it, and whether it was already past, comes from the rules. What is dreamed, asked, supposed or denied is left out, also where the model leaves out the "not".
- **What both found is one fact,** and it is the rules'. Where the rules ask whose it is, or know only "I", the model's answer settles it, also if it is somebody the rules never thought of, such as a stranger who says his name later. Only if the author said that it isn't theirs, it doesn't. Where the rules are sure that it is somebody else's, the model is wrong.
- **Never more than likely.** Two that don't fit are found with the same tables, and "misread" and corrections hold for every model.
- **The age** has no kind here. `StoryTime` reads it. How old somebody looks is looks.

A chapter is cut, kept and asked about again exactly as for ties (`BookPart`). The answers on this Mac hold names, kinds and fingerprints, and no words of the book.

**Measured only with a reader that is always right,** because no model may be asked here. It says what is marked in the practice stories, which shows what the checks let through of what is right, and not how good a model is:

| Story | Right, the rules alone | With the reader | Question | Missing |
|---|--:|--:|--:|--:|
| First | 35 | 66 | 2 | 9 |
| Second | 21 | 65 | 4 | 10 |

Nothing was given to the wrong person, and there was no false alarm. Missing are mostly ties, which it isn't asked for, and words whose speaker the book doesn't name.

## What a fact holds

- The author's own words, the whole sentence, and where they are. Never a summary.
- **A conclusion, if somebody else read more out of the words than they say:** "short" from "took her boots from the rack for children". It never stands without the words. The rules here conclude nothing.
- A kind. People: looks, body, work, ties, belongings, habits, origin, home. Places: what it is, inside of, holds, look, light, sound, smell. Kinds are rows in a table (`KindRow.standard`). A new one is a new row, and the model is asked about it without new instructions.
- **How it is said:** told by the story, or said by somebody, with who if that is clear. Letters, claims ("people said that") and what somebody thought or believed count as said. Dreams, conditions, questions, comparisons and what is not so are left out.
- Whether it was already past there ("had been a baker").
- The last date on the timeline before it in the same chapter, if there is one.
- **How sure:** likely or question, as in [MEMORY.md](MEMORY.md). Only the author makes anything certain.

**App:**

- Show the words as a quotation, with a way to the passage. Put "says Pip" beside what is only said. Never mix the two.
- Questions stand apart from the card, worded as questions: "Whose hair is this?"
- When `report.isComplete` is false, say that some phrases couldn't be sorted yet, and offer them (`report.unsorted`).
- The narrator who says "I" has a card for each chapter, because nothing proves that it is the same person throughout.

## Two that don't fit

A question about two sentences, never an error. Only these are compared, because only here can one person not have both: the colour of the eyes, the colour of hair, beard and moustache, and which side a scar, limp, tattoo or birthmark is on.

It stays silent when

- somebody only says one of them, or it is already past, or the person isn't certain
- the two can be the same colour ("hazel" and "green")
- the words say that it holds only then or there ("green in the lamplight", "black with anger")
- a paragraph with this person speaks of a change: dyed, a wig, the hairdresser, lenses. Words that can mean much else, such as "turned" or "gone", count only in a sentence that also names the hair
- the hair has turned grey or white, which comes with time
- it says "one green eye".

Birthplaces, jobs and heights are not compared. "Born in Ulm" and "born in Bavaria" can both be true, and the rules can't know that. Apple's model isn't asked, because a wrong alarm costs more than a miss.

**App:** show both sentences, and let the author say that both are right (`.bothRight`). It isn't asked again.

## Not found about a place

`notFound(about:)` names which of look, light, sound and smell the reading found nothing about. If a word nearby hints at one of them, it is left out. It still names some that the book does describe, in words the rules don't know.

**App:** say "Nothing found about smell", never "missing" or "not described yet". Don't offer to write it.

## Places the book spends time in

`isSomebodyThere(_:)` says whether the book spends time in a place: the story itself tells that somebody is there, comes there or leaves it, or a scene heading names it. Speech, dreams, what is told as long past, and where somebody lives don't count. It misses more than it gets wrong: in *Pride and Prejudice* it finds Netherfield, Longbourn, Rosings, Hunsford and Meryton, and none of the towns that are only spoken of.

## When the author changes a fact

`echoes(of:)` lists every sentence that speaks of the same thing about the same one, also in speech, dreams and comparisons, and says which may be about somebody else. It works by the words: for "green eyes" it finds every sentence with this person and "eye", and misses "she blinked, green as glass". It changes no text and offers no wording.

## Scores

The first story is the one the rules were made with. The second was written and marked before any of the code and scored once the rules were committed. The agent that wrote the code wrote both, with their marks, so this is a check, not proof. The people and places were named by hand, except where it says so. Every run on GitHub shows the full tables.

"Whose" counts the facts found in marked words. "Pairs" are planted contradictions: one in the first story, two in the second.

| Story | What | Shown, right | Shown, wrong | Question | Missing |
|---|---|--:|--:|--:|--:|
| First | Facts | 39 | 1 | 9 | 29 |
| | Whose | 44 | 0 | 10 | |
| | Pairs | 1 | 0 | | 0 |
| | Nothing found | 6 | 3 | | 4 |
| First, without the model | Facts | 35 | 1 | 9 | 33 |
| | Whose | 40 | 0 | 10 | |
| **Second, first time** | Facts | 18 | 6 | 15 | 46 |
| | Whose | 29 | 1 | 16 | |
| | Pairs | 0 | 0 | | 2 |
| | Nothing found | 4 | 1 | | 3 |
| Second, first time, without the model | Facts | 17 | 5 | 13 | 49 |
| | Whose | 26 | 1 | 14 | |
| Second, now | Facts | 21 | 3 | 15 | 43 |
| | Whose | 31 | 0 | 16 | |
| | Pairs | 0 | 0 | | 2 |
| | Nothing found | 4 | 1 | | 3 |
| Second, now, without the model | Facts | 20 | 1 | 13 | 46 |
| | Whose | 27 | 0 | 14 | |
| First, names by Apple's model too | Facts | 35 | 2 | 5 | 37 |
| | Whose | 38 | 0 | 6 | |
| | Pairs | 1 | 0 | | 0 |
| | Nothing found | 0 | 1 | | 8 |
| Second, names by Apple's model too | Facts | 17 | 3 | 11 | 51 |
| | Whose | 26 | 0 | 12 | |
| | Pairs | 0 | 0 | | 2 |
| | Nothing found | 1 | 0 | | 6 |

The last two are one run by hand on macOS 27.2, with the memory reading the names itself and no answers from the author. The way the memory asks has changed since, and should do better. No test repeats them. Rooms suffer most, because the model overlooks many of them, and a place the memory doesn't know has no card.

No false alarm in either story (0 of 20 that only look like contradictions), nor in *Pride and Prejudice*.

**The second story is no longer unseen.** Its first score showed causes that were then fixed: a letter's "he" given to the woman it was written to, "he sang when he thought they were asleep" taken as a claim, "did not always know" losing its "not", and "small and dark, with grey eyes" read only halfway. The rules changed again after trying some seventy single sentences, and once more after a second agent tried a hundred others. What that agent found is now in the single sentences. The last change moved no number in the tables, and nothing was tuned to the second story again.

**Two more kinds of sentences** are read since the first chapter of a real book: several describing words with commas ("her narrow, freckled, slightly crooked face"), and what a sentence about one person ends with ("He stood there for a while; a short, broad man"). The second only after a verb that does nothing to anybody, such as "stood" or "waited", and with nobody else in the sentence. No number in the tables moved, and in *Pride and Prejudice* the same 118 facts and questions came out as before.

**Both planted pairs in the second story are still missed.** In one the brown eyes belong to a "she" who may be either of two women, so it is a question. The other needs counting: two fingers missing on one hand, three left on the other.

**What got past the checks and is shown as a fact:**

- "To Mara, Tom was a thief" and "Tom's story was that he was a baker". There is no verb of saying in them.
- "Tom was a doctor in the play". The words "in the play" are shown, but it counts as his work.
- "Oskar was a new man" counts as looks.
- "He was still flat", about singing. The model calls it looks.
- "I kept the tin", said once in passing, is a belonging.
- "Josefa came from Lisbon, or said she did" is shown as Josefa's word. It was marked as a question.

A test holds both stories at no false alarm and no fact given to the wrong person, and nothing is ever certain without the author. It does not hold them at no wrong fact: the three and one above are shown as likely.

## What it cannot do yet

- **It misses more than it finds.** Most of all: what is said to "you" ("You had red hair"), sentences that turn around ("Below the dome was the library"), facts told by events ("she had sold tickets"), and what stands without a verb ("From Vell"). Beside a name it reads only what words can show: "Hanna, a retired judge, poured", "tall and thin, Oskar stooped". "Hanna, a nurse on the night ward, sat" is passed over, because "Hanna, a nurse behind her chair, sat" is about two people.
- After "everyone but" or "all the men but" nothing is read about the one named, not even in "nobody but Oskar had blue eyes".
- A nickname the memory hasn't joined to its name has a card of its own, until the author answers the memory's question.
- People with one name share a card if nothing in the text shows that there are several, and may look like a contradiction. With any sign of it the author is asked first whether they are one ([READING.md](READING.md#telling-people-with-one-name-apart)).
- A fact from a place where it isn't clear who of several with one name is meant is on no card.
- After a dream, a photograph or a memory, the rest of the paragraph is read as part of it and left out.
- **English only.** Another language is one more `FactLanguage`, which is a table of words and no code, as long as the language puts who before the verb and describing words before the thing. Others need more. It also needs a `TimeLanguage`. In a language without a table nothing is read, and `report.unknownLanguages` says so.

## Who is what to whom

A `Tie` is two people, what the first is to the second, and every place that says so. `reading.ties` has them all, from the rules and from a model.

| Where it comes from | Example | What the author sees |
|---|---|---|
| The very name | "Mrs. John Vance" | On both cards |
| The story says it plainly in one place | "her elder brother Tobin", "Tom was Ilse's cousin" | On both cards, with the sentence |
| Somebody says or writes it, or it is how they call each other | "“She is my cousin,” said Tom", "her dear brother Tobin" | A question |
| Two halves | "her husband" on one card, "his wife" on the other, one family name | A question |
| A model | Any words it says prove it | A question |

- **The list is short:** married, engaged, parent, siblings, other family, friends, works for, enemies. Any other word is kept as it is, such as "godfather". The rules find family only.
- **The same tie from two places is one tie with two quotes,** also if the rules found one and a model the other.
- **Two that contradict each other are both kept.** Her brother here and her cousin there: both are on the card, and the author is asked which fits. Two people are only one thing to each other in their family, but may be friends or enemies besides.
- **Halves are asked with care:** married only with "Mr." and "Mrs.", and never while one of them may be somebody else. Whoever is "Mrs." has her name from her husband, so nobody of that name is asked about as her sister or her mother.
- **A wrong tie that is shown is worse than ten that are asked.** A brother may be a friend or an in-law and an uncle a neighbour, so only a plain statement counts: nothing before the word but which one he is, such as "elder", "only" or "tall". Once the story itself says it plainly anywhere, the tie is shown with every place.
- What is dreamed, asked, denied or supposed ties nobody.
- **The author's yes or no** is kept in the book with who it is about and the words ([FORMAT.md](FORMAT.md)). It holds for every model, follows a rename, and goes along when two people are joined.

**A model** reads chapter by chapter, after names and phrases. It gets the text and the people known to be in it, and answers in lines: who, what, whom, and the words. A line counts only if both are people from that list and the words stand in the passage, which `Quote` checks. That shows the words are real, not that they prove the tie, so it is never more than a question.

In a script the model gets each cue as "Mara:", so it knows who says the lines below it, and a part that begins inside a speech takes the cue along. A quote still has to stand in the text itself.

A chapter too long for the model is read in parts that overlap by up to three paragraphs. Where a part ends follows from the words, so after a change only the parts around it are asked again. The answers are kept on this Mac by fingerprint, without a sentence.

**Apple's model isn't asked** until somebody has measured it (`Job.canBeApples`). One the author added is asked if it passed the try-out.

**Measured** with `Tools/WhoIsWho/ties.py`, the rules alone. Both novels had been seen before.

| Right, wrong | Shown | Asked | Missed |
|---|--:|--:|--:|
| *Sense and Sensibility* | 4, 0 | 4, 0 | 36 |
| The same, before only plain statements were shown | 5, 0 | 3, 0 | 36 |
| *Pride and Prejudice* | 0, 0 | 7, 1 | 41 |
| The same, before | 1, 1 | 6, 0 | 41 |

- One more is asked in the first novel, and the answers can't tell whether it is right: Lucy Steele as a relative of Mrs. Jennings. It was shown before.
- The wrong one is Elizabeth as Wickham's sister, from "his dear sister Elizabeth". She is his sister-in-law. The rule was made after seeing it.
- "His sister Elizabeth", said by the story of an in-law, would still be shown.
- Missed are only ties between people who have a card. Nearly everything is missed, and that is what a model is for.

## What another reader concludes

`ReadFacts` is where somebody else who read the book hands in what they found: facts, with or without a conclusion, and pairs that can't both be true. `BookReader` takes one as `source`. Nothing is connected to that yet. It is asked at every reading and must answer at once, with what it knows already. What a model says about whole chapters goes the same way, without a conclusion.

- **Every word is looked up in the book.** If the quoted words aren't there, there is no fact. Whether the story says it or somebody in it is found out here as well, and what is only dreamed, asked or supposed is left out.
- **Two conclusions from one sentence are two facts. The same conclusion from two sentences is one row** with two places, also if the two were sorted under different kinds. The first one's kind counts. "Short" and "small" are two conclusions: nobody here knows that they mean the same.
- **A pair** needs both quotes, the same person or place, and the story's own word on both sides. Two people who disagree prove nothing. The same two conclusions are one question, however many sentences lead to them.
- **Conclusions are also compared by the rules,** with the same tables as the words: "brown eyes" against "green eyes". "Tall" against "short" is in no table, so that has to come as a pair.
- **An answer names the conclusion** and leaves everything else from the same words alone. One the author confirmed stands from then on without the other reader.

## Decided for now

For the author to review:

- The cards are built on this, although it misses much. The author can add a fact by pointing at the words (`.fact`).
- **App:** "Nothing found" about places is held back until the memory finds rooms better.
- The narrator's "I" is one person for each chapter.

## How the answers are stored

As the decisions `fact`, `not-about`, `misread` and `still-fits`, and about a conclusion as the same with `concluded-` in front ([FORMAT.md](FORMAT.md)). [READING.md](READING.md#never-asked-twice) says how long they hold.

An answer is found again at its place, or wherever its paragraph still has the words once. If the words are gone it is listed in `report.unplacedAnswers` and not dropped. **App:** ask about those. The facts themselves are never stored.
