# Reading in the background

Status: the app shows it as the list and the cards of people and places (see [APP.md](APP.md#people-and-places)). The code is in `Packages/StoryReading`. It puts together what [MEMORY.md](MEMORY.md), [FACTS.md](FACTS.md) and [DATES.md](DATES.md) describe. Rules for the app are marked **App**.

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
- **The model waits** in Low Power Mode, below 20 percent of battery without a cable, and when the Mac is hot. What plain rules can find about names, facts and dates is still found, after a longer pause.
- It goes on where it stopped after quitting. Closing waits for no reading.

## One result

`BookReading` holds people, places, facts, dates, questions and gaps from one state of the text, together with that text. It never changes; the next one replaces it whole.

- **Words are followed by comparing** the text that was read with the text now. That holds for undo, replacing everywhere, splitting, joining and moved chapters. `place(of:)` gives the passage now, or none if the words are gone or nobody can tell which ones they are, and says whether the paragraph changed since. **App:** then show the line a little paler, never as an error.
- **A card stays.** `order` keeps everyone where they were and puts new ones where the story has them. If two turn out to be one, `entity` leads from either identity to the one that remains, and undoing gives both their own back.
- **App:** while `reading` is nil, show nothing or a placeholder, not "nobody found".

## Progress

`progress` is nil unless the whole takes half a minute or more, so a changed scene never shows it. It gives a share, chapters read, a guess at the time left, and the reason if it is waiting. The share never goes back. `pause` and `resume` hold for the project on this Mac.

Plain rules take seconds and show no progress.

## Who reads

**Plain rules come first, a model adds to them.** The first result has the names the rules find in the whole book ([MEMORY.md](MEMORY.md#rules-first)), the dates and the facts. A model then reads passage by passage and adds what they missed. Once everybody is known, it may read whole chapters for who is what to whom and for what the text says about people and places. Each of the three (`ReadingJob`) may have a model of its own, and goes on when another's can't be asked. Nobody who is shown goes because of what it says or leaves out, and everyone keeps their card and their place in the list.

`reading.model` is one value: ready, none, not on this Mac, switched off, still downloading, busy, doesn't know the language, or not answering. It changes nothing about what the rules find. `gaps` lists what no model has read as it is now, also where the rules found somebody.

A model is a value of `ReadingModel`: something that names, something that sorts phrases, something that reads chapters for ties and for facts, its state, and the line in which the reading waits for its turn. `ReadingModel(_:)` makes one from any `SharedModel` ([MODELS.md](MODELS.md#6-under-it)). Apple's is there from the start, and only for names. All open books share its line, so it has one question at a time, and what the author asks for themselves goes first. `secondOpinion` is the place for the engine, which isn't built.

What the model refuses is not asked again until the words or the model change. What fails is asked a second time, and what fails twice waits for the next launch. After three failures in a row it rests for a minute.

## Answers

`answer` is the one place that keeps them, as decisions in the project, each one undo. The question is gone at once and back after an undo. `question.replies` lists what can be answered. **App:** offer only those.

| Question | Replies | Kept as |
|---|---|---|
| Are these two one? | yes, no | `same-thing`, `different-things` |
| Is "her father" him? | yes, no, for these words only | `mention`, `not-about` |
| Which of these? | one of them, none | `same-thing`, `different-things` |
| Person, place or neither? | each | `is-a`, `not-a-name` |
| Is everyone called this one person? | yes. For several people the app opens the list below, and nothing is kept before that | `only-one`, `mention` |
| Which Tom is this? | each of them | `mention` |
| Is this place inside that one? | yes, no | `inside`, `not-inside` |
| Is she his sister? | yes, no. "Don't ask this" holds for everything the two may be to each other | `related`, `not-related` |
| Whose is this? | one of them, not theirs, says nothing about anyone | `fact`, `not-about`, `misread` |
| Two facts that don't fit | both are right | `still-fits` |
| Dates or ages that don't fit | that's how it should be, or one of them is no date | `still-fits`, `not-a-date` |
| Counted from where? | each place it may be, or it is no time | `counted-from`, `not-a-date` |
| Any of them | don't ask this | `never-ask` |

- **"Not now" is no answer.** Nothing is kept, and the question stays. A `later` from an older book still counts until its day.
- **About a conclusion** the same answers are kept as `concluded-fact`, `concluded-not-about`, `concluded-misread` and `concluded-still-fits`, and only end what was asked about that conclusion ([FACTS.md](FACTS.md#what-another-reader-concludes)).
- **A fact that is wrong ends its questions.** `keep` takes several answers as one undo, for a line on a card that stands for several places. After `not-about` or `misread`, two facts or dates that rested on those words are no longer asked about, before the next reading too.
- **`reader.reading.spellings`** has the names in the book word by word, for a spelling checker. `OwnWords` knows their forms, such as possessives and plurals. Only sure ones: the author's, or those written the same way more than once. It is worked out with the reading, so looking a word up costs nothing. `BookReader` hands them to the session (`KnownWords`), and every text view asks there.
- **Without being asked** the author can say all of this too, with `keep`: a fact they point at, the date the story hangs on, real history, two things at the same time, a birth. The passages are of the text as it is now.
- **When the story moves,** call `project.moveBirths(with:in:)` in the same change that gives the anchor its new date. The births the author gave move along, and one undo takes back both.
- A later answer replaces what it contradicts.
- `confirm(_:as:)` makes somebody an item of the project under the same identity, as the person or place the author says it is. Only an item can have pins, so whoever pins something to somebody confirms them in the same undo. An item that was told apart from another with the same name has only the places the author showed: the name alone stays the other one's.
- `reader.lostAnswers` are answers that said something and whose words are gone from the text. `move(_:to:)` puts one on other words, `forget` lets it go, each as one undo. If the words come back, the answer holds again by itself. A fact about somebody nobody finds any more is one too, with `gone == nil`, once the model has read everything. Words in a chapter this Mac can't open are not called gone. A no is never listed: with its words gone it has nothing left to say.

## Telling people with one name apart

`reader.separation(of:)` has every place of the name and who is meant there, filled in by the same rule the next reading goes by ([MEMORY.md](MEMORY.md#several-with-one-name)). `say(person, at:)` settles one place or a whole chapter, and the others nearby follow. One number more than there are people is somebody new, so there can be any number. `reader.keep(separation)` keeps only what the author said and what the guesses rest on, as one undo. If the book is read again meanwhile, `goingOn` takes along what they said so far.

`reader.join` makes two of them one, or all, as one undo. It takes back only the answers that told them apart. Everything else said about either of them goes to the one who is left. `Project.handOver` in `Separation.swift` is the one place where that happens, so whatever else can belong to somebody has to change hands there too. If they are items of the project, the items are joined with `joinItems`, and their notes and what is pinned to them follow. Telling people apart moves nothing: whoever had the card keeps everything, and whoever is new begins with nothing.

**Who comes before what.** If two facts or ages don't fit and the text has a sign that there may be two, or it isn't clear who is meant, "one person or two?" is asked in their place, or three if the text says three. Only after "one person" does the contradiction come. With no sign at all the contradiction is asked, and a right click on its sentences says "This is two people…", like the "…" on the card.

## Never asked twice

An answer settles its question, and so does "don't ask this". One rule in `SettledQuestions` decides whether a question is the one that was settled. In doubt it is not asked.

**A question about names** (are these one, what is this, is it inside) goes by the names in their story world, wherever they are written. Editing the text changes nothing. A rename takes the answer along. If somebody gets another name besides, the old one still counts.

**A question about words** goes by their place and by what was asked about them:

| What happened to the words | |
|---|---|
| Changed a little or a lot | Not asked again, as long as one letter of the old words is left |
| Replaced as a whole or retyped | Not asked about what stands in the same place, nor about words in that paragraph of which half are the same |
| Moved | Not asked again, with a whole paragraph or chapter, or cut and pasted |
| Split into two paragraphs | Not asked again about either half |
| Something written before or after them | Not asked again |
| Deleted, and something else written elsewhere | That is new and may be asked |
| Copied | The copy may be asked about. It is another place in the story |
| The same words somewhere else | May be asked |

- "Don't ask this" about words holds only while those words stay as they are. Changed, they are another question. Moving them or writing around them changes nothing.
- "Not his" holds for him only. The question stays for the others it may be.
- "Both are right" holds as long as both passages do.
- A question about "her father" is settled for that chapter.
- **"Don't ask about Tobin"** is a `never-ask` of its own, with `tell-more` as what was asked. It settles only that he isn't offered in [Ask me something](DESIGN.md#ask-me-something) (`BookReader.leaveAlone`). His card and every other question stay.
- If one is split twice, or its words are typed again in another paragraph, it may be asked once more.
- Moving the words within a footnote is not followed closely yet.

## The file on this Mac

One file for each project in `Readings`, with a version. It holds names, words that look like one and how often each is used how, the identity each was given, one word for the kind of each phrase, who a model tied to whom with the place of the words, and fingerprints of passages. No sentences. A damaged file, or one of another version or project, is read again from nothing.

It goes when the project is thrown away, with a name or without. Taking a project off the library's list leaves it, like the caret's place, because that can be undone.

## Who is who in a whole novel

`Tools/WhoIsWho/run.py novel.txt` lets the app read a novel with the rules alone and compares what it would ask with the right answers in `Tools/WhoIsWho/answers`. It takes a file as Project Gutenberg gives it. The answers are written from knowledge of the novel before anybody has seen what the app says of it, and are not changed to suit it. Only where the novel itself proves one wrong is it corrected.

A question is right if yes would be, for the names on both cards as they are. A card with two people on it is right about nobody.

| Right, wrong | Who is who | Family | Cards with two people |
|---|--:|--:|--:|
| *Sense and Sensibility*, **read for the first time** | **7, 6** | **2, 3** | **7** |
| The same, after its mistakes were looked at | 11, 3 | 7, 0 | 1 |
| *Pride and Prejudice*, with which the rules were made, before that | 17, 3 | 6, 0 | 3 |
| The same, after | 19, 1 | 6, 0 | 1 |

The first row is the honest one. From then on that novel counts as seen, so how good the rules are now, only another one can say. Before a card with two people counted as wrong, the first and the third row were 10 and 3, and 20 and 0. Four of the seven in the second row are wives by name, which nobody is asked about.

A name that two people have flatters still: "Is Mr. Ferrars Mr. Robert Ferrars?" is right by the names, though the book mostly means his brother. What is left wrong there is a boy called Harry who may be Henry, a family name alone, and a servant called Thomas on the card of Thomas Palmer.

**Who is what to whom** is measured by `Tools/WhoIsWho/ties.py novel.txt`, with the same answers. It counts apart what is shown, what is only asked, and what is missed. With the name of a model behind it, that model reads as well: `ties.py novel.txt apple`. That takes long and is only ever run by hand. The numbers are in [FACTS.md](FACTS.md#who-is-what-to-whom).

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
