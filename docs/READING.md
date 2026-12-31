# Reading in the background

Status: works without an interface. The code is in `Packages/StoryReading`. It puts together what [MEMORY.md](MEMORY.md), [FACTS.md](FACTS.md) and [DATES.md](DATES.md) describe. Rules for the app are marked **App**.

```swift
let reader = BookReader(session, model: .apple)   // one for each open project
reader.observe(self) { change in … }              // .reading or .progress
reader.reading?.entity(id)                        // who, with names and mentions
reader.reading?.facts(about: id)
reader.questions(about: id)
reader.place(of: passage)                         // where these words are now
try reader.answer(question, .yes)
```

It listens to the session and closes with it. **App:** make one for a project that is open to be written in, never for an older version or a trial copy.

## When

- **After a pause of two seconds** in typing, and up to four more in a long book. Titles, notes, labels and targets start nothing.
- **Every key stops the model at once.** The question under way is lost and asked again later. Plain code that is already running ends its step away from the main thread.
- **An answer from the author is read at once,** because they are looking at the card.
- **The chapter the author is in comes first,** then its neighbours. New answers go into a result after five seconds or more, so that working out never takes more than about a tenth of the time.
- **The model waits** in Low Power Mode, below 20 percent of battery without a cable, and when the Mac is hot. What plain rules can find about names already known, facts and dates is still found, after a longer pause.
- It goes on where it stopped after quitting. Closing waits for no reading.

## One result

`BookReading` holds people, places, facts, dates, questions and gaps from one state of the text, together with that text. It never changes; the next one replaces it whole.

- **Words are followed by comparing** the text that was read with the text now. That holds for undo, replacing everywhere, splitting, joining and moved chapters. `place(of:)` gives the passage now, or none if the words are gone or nobody can tell which ones they are, and says whether the paragraph changed since. **App:** then show the line a little paler, never as an error.
- **A card stays.** `order` keeps everyone where they were and puts new ones where the story has them. If two turn out to be one, `entity` leads from either identity to the one that remains, and undoing gives both their own back.
- **App:** while `reading` is nil, show nothing or a placeholder, not "nobody found".

## Progress

`progress` is nil unless the whole takes half a minute or more, so a changed scene never shows it. It gives a share, chapters read, a guess at the time left, and the reason if it is waiting. The share never goes back. `pause` and `resume` hold for the project on this Mac.

Plain rules without a model take seconds and show no progress.

## Who reads

`reading.model` is one value: ready, none, not on this Mac, switched off, still downloading, busy, doesn't know the language, or not answering. With anything but "ready" the plain search goes on alone and the text not read is in `gaps`.

**Without a model plain rules look for names** and find fewer than a model does ([MEMORY.md](MEMORY.md#without-a-model)). That text stays in `gaps`, and a model reads it as soon as there is one. The rules speak only where no model will: none, not on this Mac, switched off, still downloading, a language it doesn't know, a passage it refused, or one it failed at twice, until the next launch. While one is ready, busy, late, paused or waiting for power, only the names it has read are shown. When a model arrives, names from the rules stay until it has read every passage they are in. Dates are found all the same.

A model is a value of `ReadingModel`: something that names, something that sorts phrases, and its state. Another model is another value. `secondOpinion` is the place for the engine. Neither is built.

What the model refuses is not asked again until the words or the model change. What fails is asked a second time, and what fails twice waits for the next launch. After three failures in a row it rests for a minute.

## Answers

`answer` is the one place that keeps them, as decisions in the project, each one undo. The question is gone at once and back after an undo. `question.replies` lists what can be kept. **App:** offer only those, and Later. Without any, the only thing to offer is a look at the passage.

| Question | Replies | Kept as |
|---|---|---|
| Are these two one? | yes, no | `same-thing`, `different-things` |
| Is "her father" him? | yes | `mention`, for these words only |
| Which of these? | one of them, none | `same-thing`, `different-things` |
| Person, place or neither? | each | `is-a`, `not-a-name` |
| Is everyone called this one person? | yes. For two people, `separate` | `only-one`, `mention` |
| Is this place inside that one? | yes, no | `inside`, `not-inside` |
| Whose is this? | says nothing about anyone | `misread` |
| Two facts, or two dates, that don't fit | both are right | `still-fits` |

`later` is remembered until the project closes. `confirm(_:as:)` makes somebody an item of the project under the same identity, as the person or place the author says it is. `reading.lostAnswers` are answers whose words are gone; **App:** ask, and take them back with `forget`.

### What the format has no place for

For the author to decide. All fit as decisions of new kinds, in a minor version.

| Answer | Proposal |
|---|---|
| "It is Mara's", and a fact the author points at | `fact`: one passage, the person or place as subject, the kind in `answer` |
| "Not hers" | `not-about`: one passage, the person or place as subject |
| "Her father" is not him | `not-about`, the same |
| Not now | `later`: the question's passages and subjects, what was asked in `answer`, and a new field for the day it may come back |
| Not this one | `never-ask`: the same without a day |
| A distance is counted from there | `counted-from`: two passages |
| The date the story hangs on, real history, no date, the same time, born | As in [DATES.md](DATES.md) |

`misread` and `still-fits` are already among the kinds in `ProjectCore`, but [FORMAT.md](FORMAT.md) doesn't describe them. This is their first use, so their meaning has to be written there before a release.

## The file on this Mac

One file for each project in `Readings`, with a version. It holds names, words that look like one and how often each is used how, the identity each was given, one word for the kind of each phrase, and fingerprints of passages. No sentences. A damaged file, or one of another version or project, is read again from nothing.

It goes when the project is thrown away, with a name or without. Taking a project off the library's list leaves it, like the caret's place, because that can be undone.

## Measured

An invented book of 154,549 words in 40 chapters, optimised build, on an Apple silicon Mac. Every run on GitHub shows its own table (`swift run -c release TryReading measure`).

| What | Measured |
|---|--:|
| Longest turn of the main thread, typing while it reads | 0.4 to 3.6 ms in seven runs |
| The same, typing with no reading | 0.2 to 1.1 ms |
| First reading without a model, names by plain rules | 6 s |
| The same, longest turn of the main thread while typing | 0.3 ms |
| First reading with a model that takes no time | 10 to 12 s |
| Opening it again | 5 to 7 s |
| From the last key to the new result, with all pauses | 8 s |
| Memory | 113 to 144 MB |
| File on this Mac | 1.5 MB |

A turn lasts from the main thread waking up until it has nothing left to do. It leaves out how long macOS takes to wake it. Seen from another thread, with that included, single waits of 16 and 19 ms came up while reading, and of 8 ms with no reading at all.

Apple's model took about two seconds for a passage of a short invented story. The long book has 909 passages, so its first reading should take half an hour or more. That was not tried.

## What it cannot do yet

- **Working out a long book again costs over a second of processor time after each pause,** mostly comparing names with the whole text.
- A chapter that is cut, and pasted only after a pause, is read by the model again.
- Whether macOS slows the reading down while the app is hidden was not tried.
