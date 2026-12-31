# Time in the story

Status: finds dates, ages and distances in time, works out a timeline, and shows what follows from a change. No interface yet. The code is in `Packages/StoryTime`. Rules for the app are marked **App**.

## How it reads

1. Plain rules look for words about time: dates and parts of dates, years, decades, centuries, seasons, weekdays, times of day, ages ("she was nine"), distances ("three years later"), "that winter". Each keeps its passage. What the words leave open stays open.
2. Each one is marked with who tells it: the story, the story looking back, a letter, somebody speaking, or a dream, tale, memory or plan.
3. Every distance is counted from something: the date after it ("three years after 1911"), a time in the same paragraph, or the point this chapter has reached. **Once a chapter steps back in time, or a new chapter begins, it is a question.** Chapter order proves nothing.
4. Births follow from dates of birth and from ages at a known time.
5. The author's answers are applied. They always win.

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
| | Planted mistakes asked about | 3 | 0 | 0 | 0 |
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
- Hours and minutes as distances are not looked for, and "8.35 p.m." with a full stop between the numbers is missed.
- Leaving and arriving count only with a place, a name nobody knows more about, or nothing before the date. "She left the house on 3 April" is no journey, so an arrival before it is not asked about.
- Dates in an invented calendar are not found. Distances and ages still work there. A year like 1200 in such a calendar is taken for ours until the author says it's no date. Decided for later: a switch for each story world that says its calendar is invented, so its years are never read as ours.
- Two people the memory joined by mistake can lead to a wrong question about age.
- English only. Another language is one more `TimeLanguage`: words and patterns, no code. Languages that don't put spaces between words would need more.

## How the answers would be stored

On paper only. Each is a decision of a new kind in `decisions.json`, as a minor version, so it follows its words, is undone, and is kept in versions.

| Kind | Holds |
|---|---|
| `time-anchor`, `real-history`, `not-a-date` | One passage |
| `counted-from` | Two passages: the distance, then what it is counted from |
| `same-time` | Two passages |
| `born` | The person as subject, the date in `answer` as `1902`, `1902-05` or `1902-05-01`, the world, and a new field `real` |
| `still-fits` (exists) | The passages that are meant to differ |

An older program keeps and moves all of these without knowing them. Take care: `born` moves with the story, so accepting a new anchor must change it in the same undo. The timeline itself is never stored.
