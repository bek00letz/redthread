# Trial: telling the app your idea

Run on 31 December 2026 on a Mac with an M1 Pro, macOS 27.2.1, using Apple's on-device model. The code is in `Packages/IdeaReader`. All forty ideas are invented, and what a good result would be was written down before the model saw them.

## Verdict

**Good enough to build on for short ideas, up to a paragraph or two, if the author looks at the result first. Not good enough for a long ramble.**

- **People:** good. About four in five were found, by their name or the author's words for them.
- **Places:** usable. About seven in ten were found.
- **Scenes:** a first draft. In short ideas most were found, but about one card in three is not a scene, or is a piece of one.
- **Order:** the model could not do it. It mostly guessed. Plain code that looks for words such as "before that" and "ends with" did better, so the order no longer comes from the model.
- **A long ramble** of about 1,070 words gave 25 "scenes" for 12, split in odd places, and missed 5 of the 12. Its chapters were every third scene and meant nothing. In the last version it finds 9 of the 12, among 27.
- **No word is made up.** Every word shown is a stretch of what the author said. The model can still be wrong *about* those words.

## Decided after the trial

- Only short tellings, up to about 300 words, and the app says so when one is longer (`isLong`).
- No chapters. The model is no longer asked for them.
- Scenes are a draft that is easy to join or discard.
- Romanian text is kept as it was told, with the reason.

## Scores

Found, wrong and missed, against the marks. Four ideas were kept aside until the way of asking was settled. Theirs is the fairest score, but it is a small one.

| Ideas | People | Places | Scenes | Order of the scenes found |
|---|--:|--:|--:|--:|
| Four kept aside | 9, 1, 3 | 2, 0, 2 | 8, 3, 4 | 2 of 4 pairs |
| Twelve short ones used while building | 21, 5, 5 | 16, 0, 5 | 24, 12, 4 | 19 of 19 pairs |
| The long ramble | 8, 4, 1 | 6, 1, 3 | 7, 18, 5 | 19 of 21 pairs |

These are the scores from before one last change. The model often copied the author's words correctly but gave the wrong piece number, so now the words decide. With that, scenes in the short ideas went from 24, 12, 4 to 25, 11, 3, and in the long one from 7, 18, 5 to 9, 18, 3. The ideas kept aside, no longer unseen by then, did not change. 

### Six ideas told by somebody else

Another reader tried six ideas of their own on the finished version. They were marked first and are now in the tests. This is the fairest score here:

| Version | People | Places | Scenes | Order |
|---|--:|--:|--:|--:|
| As it was | 13, 2, 3 | 8, 0, 0 | 10, 8, 2 | 6 of 6 pairs |
| After the fixes below | 13, 0, 3 | 8, 0, 0 | 10, 5, 2 | 6 of 6 pairs |

The second row is flattering, because the fixes were made for what these ideas showed. They are plain rules, and the model is asked the same as before:

- **Titles** begin and end where a sentence or a part of one does, never inside "doesn't" or after "Mr". Where the author's sentence goes on, the app adds an ellipsis, the only thing it ever adds. Before, they were cut anywhere: "Pim doesn", "the lock museum in Harrow Lane where the".
- **Nobody**, someone and they are not people, and neither is the kid in "when you were a kid".
- **Only a mood** gives no cards and no scenes. The reading says that nothing concrete was told, and every word is kept.
- **"Her granddaughter Pim"** is one card. With a comma, as in "a boy, Jory", it is a question, because a comma may also be a list.
- **"Two acts, one room"** describes the play and is no scene.

"Before that, when they were kids, there was the storm" is a scene the model missed. It is shown under left over.

With these rules the ideas kept aside score the same, the short ones have 2 wrong people instead of 5, and the long one has 2 instead of 4. The tests hold this last version.

### Moods

An author may well begin with one: "Something about forgiveness. Quiet, funny in places, short chapters. Maybe letters." The model found four people in that one, two of them "funny" and "short". Asked who is in a story, it finds somebody. So it is now asked a second time, about each word it found: somebody, a place, or neither. A card needs both answers. That costs about a second.

Ten moods were marked before the change. Three of them hold one person, place or creature. Six more, one with a postman, were marked after it and scored once.

| Ideas | People | Places | Scenes | Left as words |
|---|--:|--:|--:|--:|
| Ten moods, before | 2, 23, 0 | 2, 3, 0 | 0, 21, 0 | 8 of 38 |
| Ten moods, after | 2, 1, 0 | 2, 0, 0 | 0, 3, 0 | 33 of 38 |
| **Six unseen ones, after** | **1, 0, 0** | **0, 0, 0** | **1, 0, 0** | **25 of 27** |

- **All twelve pure moods stay words,** also the two in French.
- **The other ideas lose almost nothing:** one place in the long ramble, a truck. Two wrong cards went too: a hotel listed as a person, and a wrong place in the ramble.
- **The Mac's word tagger was no help with people.** It takes "Quiet" for a name and "Something" for a noun. It is used for one thing: a piece without a verb, and without anyone or any place on a card, is no scene.
- **Not every Mac can tell verbs in every language.** macOS fetches the word data for a language when it wants to, and has none for most. Without it the tagger may call every word a noun, so it is asked first about words whose kind is known (`KnownWord` in `Packages/StoryMemory`). If it doesn't know those, or the language can't be told, this rule drops nothing, so there may be a scene too many. Without the data, pure moods in English and French still stay words. The tests use what one Mac's tagger said, so the scores are the same everywhere.
- Still wrong: "All I know is there's a beekeeper" is shown as a scene, and "old horse" and "horse" are two cards.

One idea is in Romanian, which Apple's model does not support. The app says so and keeps the text.

- **Order:** one wrong pair in the ideas kept aside was shown as sure. Most ideas were told in order, so leaving scenes as they were told is already right most of the time.
- **Left over:** 14 of 97 pieces in the short ideas, 5 of 43 in those kept aside, 32 of 150 in the long one. Mostly asides, but sometimes something that matters, such as "he gets a call from his brother".
- **Time:** 3 to 8 seconds for a short idea and 78 seconds for the long one, with other work running (a load of 5 to 7 on 10 cores).
- **The same every time:** three runs gave exactly the same answers, because the likeliest answer is always taken. Allowed to vary, three more runs kept 84 to 92% of the people, 93 to 100% of the places and 72 to 87% of the scenes in the short ideas, and 40 to 60% of the scenes in the long one.

## What got past the checks

No invented words did, in any run. The model tried: it added "her neighbour", "the owner" and "no idea what the fish is", and code threw them out.

Wrong claims about real words did get through:

- Before the second question, "fish" as a place and "hotel" as a person. The marks were lenient about the fish, so the scores don't count it. Both are gone now.
- Of two people called Matei, the young one got a card and the old one none. Two Annas became one card, with a question whether they are two.
- One person on two cards: "Teodora Winn" and "jugde", with a question whether they are one.
- "Not decided yet" on things that were decided: 4 of 7 in the long ramble.

## Three examples

**Good.** What went in:

> I keep seeing this old woman who rents out umbrellas at a train station. She never tells anyone her name. A man in a good coat rents one on a dry day and she knows, she just knows, he isn't going to bring it back. A week later it's returned by a boy she has never seen before, and there's a letter rolled up inside it.

What came out:

- **People:** old woman, man, boy. **Place:** train station.
- **Scene 1, "A man in a good coat rents one…":** A man in a good coat rents one on a dry day and she knows, she just knows,
- **Scene 2, "A week later it's returned…":** A week later it's returned by a boy she has never seen before, and there's a letter rolled up inside it.
- Nothing left over. Nobody was given a name.

**Told out of order.** What went in:

> It ends with Delphine burning the recipe book on the beach, I know that much. The middle is the competition, she wins it with a soup that isn't hers. Oh, and before that, way before, she's nineteen and washing dishes in Madame Roux's kitchen and she copies the recipes out at night. And right after the competition Madame Roux turns up at the restaurant and orders the soup and says nothing.

What came out:

- **People:** Delphine, Madame Roux. **Places:** beach, kitchen. The restaurant is missing.
- **Scene 1:** "washing dishes in Madame Roux's kitchen" (you said "before that")
- **Scene 2:** "she wins it with a soup that isn't hers"
- **Scene 3:** "she copies the recipes out at night" (place unsure, and it is wrong: it belongs with scene 1)
- **Scene 4:** "after the competition Madame Roux turns up at the restaurant"
- **Scene 5:** "It ends with Delphine burning the recipe book…" (you said "ends with")
- **Left over:** Oh, and before that,

**Bad.** Dictated, and one of the four kept aside. What went in:

> so um a woman who translates for the deep sea miners gets sent down herself because the interpreter down there stopped answering and when she gets there hes fine hes just sitting there and he says he didnt stop answering you stopped asking and then uh oh yeah before she goes down her ex husband brings her their daughters drawing of a fish and that fish is real its down there she sees it at the end

What came out:

- **People:** woman, ex husband, daughters. The interpreter is missing.
- **Place:** deep sea.
- **Scene 1:** "a woman who translates…"
- **Scene 2:** "that fish is real its down there she sees it…" (you said "at the end"). It holds both the drawing, which comes first of all, and the ending, and it is shown as sure.
- The meeting with the interpreter is not a scene. Its words are only under "perhaps also" on the woman's card, so they don't count as left over either.

## How it works

1. **Cut.** Plain code cuts the text into numbered pieces that together are exactly the text.
2. **Ask.** The model lists people, places, what happens, and what the author says is undecided, each with the numbers of its pieces. It gets about 300 words at a time.
   Then it is asked what each person and place it found is: somebody, a place or neither.
3. **Look up.** Every word it sends back is looked for in the text. A small slip in spelling is allowed, and the author's spelling is what shows. What is not there is dropped. A title is one unbroken stretch of the author's words, between two natural breaks. If none is close to what the model wrote, it is the opening words.
4. **Order.** Scenes stay as told. One moves only on words such as "before that", and those words are shown. This knows English and French only.
5. **Left over.** Whatever is on no card is worked out last, so nothing can be lost.
6. **Telling more later.** A new card that shares a name with an old one, or whose title is among its words, becomes a question. Nothing is joined. Tried on two ideas: four of the six that should have been asked about were, the other two never got a card, and one question was needless. The model was tried for this too and suggested wrong pairs, so it is no longer asked.

A card keeps apart the pieces that hold its name, found by plain search, and those the model only thinks belong to it. Read by eye, the second kind is mostly right for people in short ideas and useless in the long one.

## Ways of asking

Twelve short ideas in a language the model reads, before the four kept aside.

| Way | Not answered | Time | What went wrong |
|---|--:|--:|---|
| Everything in one question, typed answer | 2 | 100 s | Sixteen things that are not scenes |
| One question for each kind, typed answers | 3 | 125 s | Seventeen things that are not scenes, order guessed |
| Every piece labelled, typed answer | 0 | 120 s | Whole stories put into one scene |
| **One question for each kind, plain lines** | **0** | **55 s** | Used here, after five rounds of changes |

The typed ways also left parts of the long ramble unanswered. In a typed answer the system fills in a form, and there [Apple's stricter safety filter always applies](https://developer.apple.com/documentation/foundationmodels/improving-the-safety-of-generative-model-output). It stopped harmless ideas with a burnt recipe book, burnt bread rolls and a lost child in them, as "may contain unsafe content". Asked for plain lines, it stopped none. The first three ways are in this branch's first commit.

## Limits

- One AI agent wrote the first eighteen ideas, their marks and the code, and marked the rest. It knew the four ideas kept aside, although the model had not read them.
- The words for the order were chosen after all the ideas were written, so that score is flattering.
- The longest idea was about 1,070 words, not 2,000. Only a test with a stand-in model covers 2,000.
- The rules for titles and people know English and French. In other languages only punctuation ends a title.
- One idea in French. One Mac and one version of the system. A new version may answer differently, and the recorded answers in the tests would not show it.

## A larger model

It would have to do better on the long ramble (whole scenes), the dictated idea, the two people with one name, and the narrator of a memoir, who never got a card. `IdeaAsker` asks any `LanguageModel`, so the same ideas, checks and scores can be used for another one.
