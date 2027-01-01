# Time in the story

Status: finds dates, ages and distances in time, works out a timeline, and shows what follows from a change. No interface yet. The code is in `Packages/StoryTime`. Rules for the app are marked **App**.

## How it reads

1. Plain rules look for words about time: dates and parts of dates, years, decades, centuries, seasons, weekdays, times of day, ages ("she was nine"), distances ("three years later"), "that winter". Each keeps its passage. What the words leave open stays open.
2. Each one is marked with who tells it: the story, the story looking back, a letter, somebody speaking, or a dream, tale, memory or plan.
3. Every distance is counted from something: the date after it ("three years after 1911"), a time in the same paragraph, or the point this chapter has reached. **Once a chapter steps back in time, or a new chapter begins, its day is a question.** Chapter order proves nothing. That such a chapter comes *after* the one before is another matter: see [Order without a day](#order-without-a-day).
4. A date above an entry, a letter or a scene ("3 May. Ulm.") is a **head**. Without a year it goes on from the head before it, across chapters too. So one year, written once, gives a whole diary its days.
5. Births follow from dates of birth and from ages at a known time.
6. The author's answers are applied. They always win.

When a paragraph steps back in time ("It was 2035. In the book it was 1740"), only a sentence that goes straight on, told the same way, is counted from there. Any later distance in it is a question, until a date catches up with the story.

Words are cut up by `StoryMemory`, which also says which sections are outside the story. There is no second copy of either.

No model takes part. In a language without rules nothing is found, and the reading says so.

```swift
let reading = TimeReader().read(project, record: memory.record, previous: lastReading)
let timeline = Timeline(reading, answers: answers)
let result = timeline.consequences(of: .anchor(in: world, to: StoryDate(1924)))
```

`previous` makes it read only the chapters that changed. A book of 108,000 words takes 2 to 5 seconds on a busy Mac without optimisation, one changed chapter under 0.1, and the timeline 0.04.

**App:** hand over the memory's record, or ages belong to nobody. Keep the last reading in memory. It is not stored.

## Order without a day

A date and an order are two things. "3 May" comes before "4 May" in any year, and "the next morning" comes after the scene before it on any day. **`Timeline.order` is the one place to ask**, and it speaks of scenes, not of words:

```swift
let order = timeline.order                  // worked out when asked, 2 ms for 226 scenes. Keep it with the timeline.
order.relation(of: one, to: other)          // .before, .sameDay, .after, or nil: the text doesn't say
order[one]?.days                            // only where a year is known
order[one]?.step                            // "three days later", and than which scene
order[one]?.words                           // the passage that says so
```

- A scene is a `SceneKey`: the section, and the scene in it or nil for what stands before the first one. Scenes that wait for a place and those not written yet are left out.
- `relation` compares how scenes **begin**, and follows every chain: if one comes before two and two before three, one comes before three. Nothing comes before itself.
- **The order of the book is never taken for the order of the story.** Two scenes that say nothing have no relation.
- Everything here is likely, and certain only where the author said what something is counted from. `.notADate` takes the words out.
- `step` is only an order and a distance. It gives no day, and the question "counted from where?" stays open on the timeline.

What is read, and nothing further in, because that may be about any time:

| Where | For example | What follows |
|---|---|---|
| Head of a scene, up to eight lines down | "3 May. Ulm.", "Hill House, 9 May.", "25 September, 6 o’clock." | A date. Also in quotation marks, as letters in a book often stand |
| | "Later", "Midnight", "10 p. m.", "Same day, noon" | After the entry before, on its day. On the next day if that one was later in its own |
| | "Ada’s diary, continued" | After the scene before, if that is among the same papers |
| First sentence | "The next morning", "three days later", "two years passed", "the following Tuesday" | After the scene before, with the distance if it is given |
| | "An hour later", "not long after this" | After the scene before |
| | "That night", "the same day" | The same day, and after for an evening or a night |
| | "Nine years earlier" | Before the scene before |
| Title of a scene or chapter | "1940", "London, 12 June", "Three days later" | As above, where the text itself says nothing. "1940" above "3 May" makes a full date |

**Dates without a year**

- On in the calendar: the same year. "3 January" after "28 December" is the next one.
- Back in the calendar: a diary doesn't go back, so eleven months may have passed or a page lies in the wrong place. No order.
- Back by up to 120 days **among other papers**, with a line such as "Letter, Tom Reed to Ada Hale" or "Dr. Hale’s diary" above: the same year, told by somebody else. Other papers are known by such a word, or by a line the book has more than once.

**No order is taken from** what somebody says, plans, promises or dreams ("They would leave the next morning"), what is counted from something else ("three days after the fire"), "this morning", "nine years ago", "that morning", and words after "who" or "until". Where a scene tells of weeks nobody counted ("they stayed for a week"), the next one comes after it, and how long after is left open.

**App:** sort by `relation`, and leave a scene without one where the author puts it. Show `words` as the reason. `days` and an order are different claims, so don't show a date for a scene that only has an order.

### Measured

Three novels, outside the repository. *Dracula* is cut at every head into 226 entries. An earlier count with fewer cuts had 157. Right and wrong for *Dracula* were counted by a script that reads the date above each entry and takes all to be one year, which the book bears out.

Why so little was found in *Dracula*:

| Cause | Entries |
|---|--:|
| A date without a year had no place, and no order either | 179 |
| of these, in letters in quotation marks, taken for speech | 28 |
| Counts from the entry before: "Later", "Same day", "10 p. m." | 35 |
| Goes on from the chapter before: "continued" | 6 |
| Only a weekday | 1 |
| Says nothing | 5 |

In *Treasure Island* the cause is the book: 31 of 34 chapters begin without a word about time. The other 3 lean on the chapter before, and so do 10 of 50 in *Sense and Sensibility* that are now read.

| | Before | Now |
|---|--:|--:|
| *Dracula*, entries with a place in the order | 0 of 226 | 221 of 226 |
| *Dracula*, entries related to the one before | 0 of 225 | 209 of 225 |
| *Dracula*, pairs of entries with an order or the same day | 0 | 22,678 of 25,425, none wrong |
| *Dracula*, entries with a day | 0 (1 of 157 in the earlier count) | 0. The book names no year |
| The same with "1893" written once, in the first entry | not measured | 211 of 226 |
| *Treasure Island*, chapters after the one before | 0 | 3 of 34 |
| *Sense and Sensibility* | 0 | 10 of 50 |
| *Pride and Prejudice*, measured only once most rules were written | 0 | 9 of 61 |

Read one by one against the text: 34 dates and 41 steps in *Dracula* and all 22 steps in the other three, 97 in all. All 97 give the right order. "3-4 October" is read as the 4th, which is half the truth. This was read by the agent that wrote the rules.

## What the states mean

**How sure** is as in [MEMORY.md](MEMORY.md): certain, likely or question. Only the author makes anything certain. A place on the timeline is as sure as the weakest thing it rests on.

**Where it is:**

| Place | Meaning |
|---|---|
| Exact | One day |
| Range | Some days, a month, a year or more |
| Only an order | After or before something, because the amount is open ("some weeks later") or the start is unknown |
| Unknown | The words don't say |

- A distance is no more exact than its unit. Years lead to a calendar year, months to a month, weeks to the seven days around, days to a day.
- A season covers its whole year, because seasons are the other way round in the south. Winter and summer reach into the next year.

**What it does when the story moves:** it moves with the story, it is real history and stays, or nobody can tell. The last is for dates beside a war or a coronation, in speech, or in a dream.

## The anchor and changes

- Each story world has one anchor: the first plain date told in the story, until the author chooses another.
- A move is always worked out from the words in the text, never added up. Moving there and back gives exactly what was there before.
- In memoir and nonfiction every date is real. Moving the anchor there corrects that one date and what is counted from it.

`consequences(of:)` gives four lists: what moves along, which passages need the author and why, what stays, and what can't be decided. It changes no text and offers no wording.

### Nothing that may be a date is dropped

Rules miss things, so the reading also keeps what looks like a date and wasn't understood, in `TimeReading.unread`. It is on no timeline and raises no question. Only when the anchor moves is it listed, as undecided, with the reason `mayBeADate`. In a memoir it is listed under what stays. That covers

- any number with four digits, or written in words, up to 100 years before or after anything on the timeline of that story world
- "'42", "the roaring twenties", and months such as "April had been cold".

A date without a year, or a decade, that was understood but has no place on the timeline is undecided too, with the reason `noYear`, or `said` in speech.

Words are named only if the move can make them wrong. A weekday alone never is. A month without a year is named only when the move isn't whole years. "Friday, 7 June" and "29 February" always are.

Left out, each with its reason in `otherUse`: a house ("1911 Mill Lane", also if the memory knows Mill Lane), an amount ("1900 people", "1850 metres", "1911%"), money ("paid 1850"), a label ("Room 1812", "Flight 2035"), and a number in a name the memory knows. After "in", "by", "before" and the like only money and measures are left out, because "by 2040 people had forgotten" can be read both ways.

**Still listed though it may be no date:** things counted that aren't in the word list ("2040 cars"), a street or people after "in" or "by", and numbers beside words the rules don't know. Answering `.notADate` removes one for good. Answering `.realHistory` or `.anchor` makes it a date. Seasons are not listed: "in winter" is as true in one year as in another.

**App:** when the move isn't whole years, fold `noYear` and `mayBeADate` together under one line with a count. *Pride and Prejudice* has 77 months, weekdays and decades without a year, so the list can be long.

**An answer is missing:** "this is a date, and it moves with the story". For a number that was not understood, the author can only say that it is real history, the anchor or no date. It waits for the screens, which decide where it is asked.

**App:** the lists are a look ahead. Once the author begins rewriting, the text is half old and half new, so keep the list of passages from before the first edit and tick them off.

## What it asks

An age that doesn't match a birth or another age, a weekday that isn't that date, a day that never was, arriving before leaving, and two dates the author called the same. It stays silent when

- somebody only says it, or it is dreamed, remembered or planned
- the age or the date without a year is counted from another paragraph, or from a distance in months or years
- the weekday is right in the old calendar and the date is before 1924, or the date is before 1753
- the ages are more than forty years apart, which is more likely two people with one name.

**App:** never call these errors. Show both passages, and let the author say it's meant that way (`.fits`).

## Scores

"First story" is the one the rules were made with. The second was written before any rule and scored once finding and the timeline were committed. The agent that wrote the code wrote both, with their marks, so this is a check, not proof. The people were named by hand; Apple's model has not been tried with these stories and will do worse. Every run shows the full tables.

| Story | What | Likely, right | Likely, wrong | Question | Missing |
|---|---|--:|--:|--:|--:|
| First | Words about time | 33 | 0 | 3 | 1 |
| | Place on the timeline | 27 | 0 | 1 | 0 |
| | Planted mistakes asked about | 2 | 0 | 0 | 1 |
| Second, first time | Words about time | 29 | 3 | 0 | 1 |
| | Place on the timeline | 24 | 0 | 2 | 2 |
| | Planted mistakes asked about | 2 | 0 | 0 | 1 |
| Second, now | Words about time | 30 | 2 | 0 | 1 |
| | Place on the timeline | 24 | 0 | 2 | 2 |
| | Planted mistakes asked about | 2 | 0 | 0 | 1 |
| Second, now, without the memory | Words about time | 26 | 2 | 3 | 2 |
| | Place on the timeline | 23 | 0 | 2 | 3 |
| | Planted mistakes asked about | 1 | 0 | 0 | 2 |

Nothing that only looks like a mistake was asked about (0 of 8).

**The second story is no longer unseen.** After its first score, one wrong mark of mine was corrected ("2 June" was marked with a year it doesn't have), and "half a century" is no longer read as a hundred years. Other rules changed after trying single sentences and *Pride and Prejudice*, and again after a review with sixteen passages by somebody else, whose misses are now tests. One of the two still wrong is a distance I forgot to mark.

**Other texts.** In *Pride and Prejudice* it finds over 200 words about time and asks nothing. In `Fixtures/Stories/cut-rope` it stays silent about both planted mistakes, because the age stands far from its owner and one date has no year. After one answer from the author it asks about the date.

## What it cannot do yet

- **It misses more than it gets wrong.** An age after a comma ("she stood there, thirty-four years old") is only a question. A bare year after a colon, "a Monday in April", "the 2036 elections" and "you were ten" are missed or half read. A missed year is still listed when the story moves; a missed age is not.
- **A decade in words has no place.** "Back in the nineties" is found, but which century is left open.
- "Half a year later" is only an order. "A year and a half later" is a stretch of 15 to 21 months.
- **Reported words count as speech,** so what a passport or a gravestone "said" is never compared.
- **A flashback without a sign** ("In the photo Ada was four") can put an age in the wrong year. It isn't asked about unless the date is in the same paragraph.
- Hours and minutes as distances give an order where a scene begins, and nothing elsewhere, and "8.35 p.m." with a full stop between the numbers is missed.
- Leaving and arriving count only with a place, a name nobody knows more about, or nothing before the date. "She left the house on 3 April" is no journey, so an arrival before it is not asked about.
- Dates in an invented calendar are not found. Distances and ages still work there. A year like 1200 in such a calendar is taken for ours until the author says it's no date. Decided for later: a switch for each story world that says its calendar is invented, so its years are never read as ours.
- Two people the memory joined by mistake can lead to a wrong question about age.
- **A card can't say that an age is somebody else's or was misread.** An age has no line on the card, so there is no "…" for it. The × on the question covers it, and the format and the timeline already know both answers.
- **Most novels say little about time where a chapter begins.** What leans on the chapter before without such a word ("When I had done breakfasting") has no order.
- **A year that comes late doesn't reach back.** Entries before the first one with a year keep their order and get no day.
- A title has no paragraph, so its date is on no timeline and isn't listed when the story moves. A year in a title gives days to the scenes of its chapter in `Timeline.order` only.
- "On Monday" gives an order only between two entries headed by weekdays. "It was the second week in May" gives none.
- Two threads told by turns, each with "the next morning", are taken to follow each other, because nothing in the words says otherwise. The author's answer `.distance` puts it right.
- English only. Another language is one more `TimeLanguage`: words and patterns, no code. Languages that don't put spaces between words would need more.

## How the answers are stored

As the decisions `time-anchor`, `real-history`, `not-a-date`, `counted-from`, `same-time`, `born` and `still-fits` ([FORMAT.md](FORMAT.md)). An age that is somebody else's is a `not-about`, and one that is nobody's a `misread`, as with any other fact.

`born` moves with the story, so accepting a new anchor must change it in the same undo: `project.moveBirths(with:in:)` does that ([READING.md](READING.md#answers)). The timeline itself is never stored.
