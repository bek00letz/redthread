# The Storylines board

Status: the overview of the fourth round is being built, on the branch `stage11/storylines`. See [Left to do](#left-to-do). The rest is a proposal.

## Left to do

- [x] What the book keeps: labels as storylines, several on a scene, where one comes out. In `ProjectModel/Storylines.swift`, described in [FORMAT.md](FORMAT.md#labels), and tried with every build in `Tools/OlderBuild/builds.txt`.
- [x] The same for a row of the sidebar: `ProjectSession/Storylines.swift`. A storyline is beside the other label there.
- [x] The layout, as a type without views: `ScenesBoard/StorylinesBook.swift` and `StorylinesLayout.swift`.
- [x] The board itself: `StorylinesController.swift`, with drawings, mouse, keyboard, naming in place and the third place in the switch.
- [x] Pictures of it, and what they showed mended: a novel is seen as a whole at first, and nothing moves while a name is written.
- [x] The Board entry also for a book without people, as soon as something is written.
- [ ] Window tests: written in `App/UITests/BoardTests.swift`, and not run yet. They only run on GitHub.
- [ ] DESIGN.md and APP.md.

The pictures of the proposals are `built-storylines-*.png`, each light and dark, kept outside the repository, and the book in them is invented. **The newest proposal is the [fourth round](#fourth-round-two-places), at the end of this page.** The rounds before it are kept for their reasons and measurements.

The author's words: "something more akin to the research board where you can move, tie strings to stuff, explain things", for what comes "from inside to the outside", and "more like Cluedo, less like Ludo". Scenes shows who is where, and the app draws it. **Storylines shows what the author means, and the author arranges it.**

## The shape

**A storyline is a question with its pieces around it** (`3-as-a-question`), not a row of scenes (`2-as-a-row`).

- In the middle stands what it is about, in the author's words: "Whose boat is it?" It can stay empty. Then the name of the label stands there, and nothing asks for more.
- Around it lie scenes, people, places and yellow notes. A thing, such as the brass key, is a note, because the app only knows people and places.
- A thin line in the colour of the storyline says what belongs to it. A scene can belong to several, and has a line to each.
- The line to a scene can say one thing more: **"It comes out here".** All that is said below about who can know rests on it.
- Red strings are the author's own, as on the pinboard, with a few words if they like. A plain one claims nothing.

Both ways were drawn with 80 cards and 120 lines and strings. Rows became a tangle, because the strings cross every row between. Around questions they stay short, and the names can still be read with everything in one window (`6-eighty-cards`).

**For a book that isn't a mystery:**

| Book | What works better |
|---|---|
| Family story | The question: "Why don't the brothers speak?", "Will they sell the house?" |
| Comedy | The question, and above all who can know. Mistakes and disguises live on it |
| A journey, an adventure, a life from childhood on | The row. What matters there is what comes next, and a question in the middle is often invented for the board |

So the question is the shape, and **the row isn't lost: whoever picks a storyline gets its scenes in the order of the book, as a list beside the board** (`7-following-one`).

## How it starts

The first time, the empty board shows the book's labels: "Which labels are storylines?" (`1-first-opening`). The author's own are ticked. "Needs work" and "Done", which come with every book, are not. The app knows those two for certain. One that got another name is the author's own. One click, and the scenes lie around the names of their labels.

The other way, showing every label until "Not a storyline" takes it away, needs no click. But "Needs work" and "Done" are on most scenes of most books, so the first look would mostly be scenes that have nothing to do with each other. **Recommended: the choice.** It stands in the board and is no window in front of it, and can be changed later from the menu.

Without labels there is one sentence, and a double-click writes the first card.

## Who can know (`4-who-can-know`)

People against questions, after a chapter the author chooses.

- **The reader** has read it once a scene in which it comes out is behind them.
- **"Was there"** is somebody who is in such a scene, by the same facts as on Scenes. It is never "knows". A dash only means that the app found nothing.
- **"Was there before, told in chapter 18"** is for a scene the book itself places earlier for certain.
- **Yellow is the author's word:** "Knows" or "Doesn't know", set with a click and always stronger.

It opens from the list beside a picked storyline, which already says who was there for that one question. Escape leads back.

## What can be noticed

Only about what the author has said, and only seen by who looks.

| What | How it shows |
|---|---|
| A question that comes out nowhere | "Not told yet" below it, on the page and in the list |
| Somebody knows it, and was never there | "Knows" stands where "Was there" would. They may have been told in between, so it is no mistake |
| A clue told after the answer | It stands under "Told after that" in the list |
| Another order than drawn (`5-another-order`) | A small question mark on the arrow, the same as on People. The only sign on the board itself |

**What needs a model:** whether somebody speaks as if they knew, whether a scene gives anything away, and whether somebody was told outside the scenes marked. Later, and only when asked. What a note or the words on a string mean is never judged.

## The arrow

One kind is enough: **"Comes before", in the book.** The author draws boat, garage, dock. If the book has the dock first, the arrow has its question mark, and a click says "In the book, the dock comes before the garage", with "Show in the book" and "It’s meant that way". It is a plain comparison of scenes and always right. It also goes through notes in between. Arrows in a circle say so on the one drawn last. A flashback gets the sign once, and "It’s meant that way" ends it for these two scenes.

The app moves neither scenes nor cards by itself. Once they fit, the sign is gone.

## Left out, and why

- **"Sets up".** Its only check is that one scene is told before another, which is "Comes before". Whether a clue comes before its answer is seen from "It comes out here", without drawing anything.
- **"Leads to".** It could only be checked where the book has certain dates for both scenes, and most books have few. A plain string with "because he saw her" says more. It can come later without changing anything here.
- **Areas.** The pieces around a question are one already, and move with it. What belongs to no question can be picked and moved together.
- **Notes hidden on cards.** A scene has its note already, and the panel shows it. The words on a string can be long. They are cut on the board and whole when it is picked.
- **Arranging by the app** after the first time, and any count of what is open.

## What happens to a scene

| | |
|---|---|
| Moved | Orders and "who can know" are worked out anew. The card stays |
| Split | The card and "It comes out here" stay with the first half |
| Joined | One card with the lines of both. Undo brings back two |
| Set loose | A dashed card, "Not placed". It has no order and no reader yet |
| Deleted | A yellow note with its last name. Undo makes it the scene again |
| Not written yet | A yellow note. "Write this scene" makes a loose scene and puts the cursor in it, and the words of the note stay as the scene's note |

## Several storylines for one scene

**Several labels for a scene, in the whole app.** Storylines kept only on this board would be a second list with the same names, and the two would drift apart.

- The book's file already holds a list of labels for each scene, so its format doesn't change. Older versions show the first and keep the rest, until the author chooses another label there.
- Choosing a label in the sidebar replaces it, as today. Dropping a scene on a second question adds one.
- The sidebar keeps its one mark, for the first. Pointing at it names them all, and the filter finds each.
- It also lets a scene be "Needs work" and part of a storyline at once, which is impossible today.

## Where it belongs, and what is there already

Behind the one entry "Board": People, Scenes, Storylines, later Map. No new button. Before there is a label in use or a card, it is only in the View menu, like the pinboard.

The surface, the cards, strings with words, notes, undo, keyboard and VoiceOver are those of the pinboard. New are the question, its lines, "It comes out here", the page and the arrow. It is kept in a part of its own in the book, because an older version would show these cards on the pinboard.

## For the author to decide

1. Is the question with its pieces the right shape, with the row only as a list?
2. Is "was there" useful as it is, or too careful?
3. May a scene have several labels everywhere?

## Third round

Eight pictures exist, `built-storylines-time-1` to `-8`. Nobody has decided on them yet. What is measured is said so below. The rest is thought and not tried.

The author's words: "it shouldn't be 'required' from the writer", "you need to be able to follow who, why, where, when and how", "the real-time order of events, and then separately, the order in which they show up in the book", and that the questions make it "harder to see gaps in the story that should be filled, temporal inconsistencies, flow". Then: "if you realized from the board that the plot is missing something or stuff would work better reordered, you could swap things around and the app could try to let you know that you're still owing your book the flip in the actual text", and "paired with a quality llm and maybe an mcp it can both provide the biggest visual feedback you can get and act as an editor".

### Two ways to look at the same cards

"By question" is the shape above. "By time" is new. One set of cards and strings. The boards are at the top in colour. This switch is small, grey and at the bottom left, so that the two aren't confused.

**By time was asked for as two rails**, as it happened above and in the book below, with a line for each scene. Drawn (`1`), a mystery of 13 scenes has 15 crossings and a book of 60 scenes that goes back and forth has 508. It is a tangle.

**Recommended instead: rows** (`2`, `3`). To the right is the book, downwards is time. Told straight, the scenes go down like stairs. A scene from earlier stands higher up. Nothing crosses, at 60 scenes either.

- **When isn't known for most scenes.** Such a scene stands dashed in the row of the one told before it. Dragging it up or down is the author's answer to "when". If the text says something else, the card has a small question mark, with "Show in the text" and "It’s right here". The author's word stands.
- **Gaps are seen, never announced:** an empty stretch of time ("Nine years"), somebody "Away for 12 scenes", a yellow card not written yet, square brackets in a scene, a question behind the end of the book under "Not told yet".
- **Who, where and when** come from the scene. **Why and how** are only the author's, as words on a string or a note. Picking a person, a place or a question makes the rest step back (`5`).
- **Easy to put in place** (`6`): beside a picked question is a search field. Scenes with the word are listed with their sentence, and one click adds one. Plain search, only there, never by itself.

**Measured: the first look is often empty.** In *Treasure Island* StoryTime gives none of 34 chapters a certain day, and 2 begin with words about time. In *Dracula* 99 of 157 entries begin with one, mostly a date, but only 1 gets a day, because no year is given. So a book with few words about time shows one long row (`4`), and By time is the first look only where at least two times were found. Dates without a year should get an order of their own in StoryTime before this is built.

### Trying another order (`7`)

Moving a card sideways is a plan. The book stays as it is. The card stands where the author wants it, a dashed place shows where the book has it, and an arrow above the chapters joins the two. Dragging back or one undo ends it.

- "Move it in the book" does it for a whole scene or chapter, through the same move as the sidebar, with one undo. Part of a scene only the author can move.
- Whoever makes the move in the sidebar has fulfilled the plan, and it is gone.
- Open: what a plan does when the scene is split, joined or deleted, and where it is stored.

### What the text still owes (`8`)

Seen on the board and in the panel of a scene that is concerned. Never on the page, as a count, or at opening. Each place has the words, "Show" and "It’s fine", and is also settled by changing the text.

| Rule | There already | Worth it? |
|---|---|---|
| Words that count from the scene before ("The next morning") | StoryTime finds them | **Yes.** 3 of 34 chapters of *Treasure Island* begin with one, and all 3 are right. But most openings lean on the chapter before in ways no rule sees |
| "Comes before" no longer holds | The plain comparison above | Yes, always right |
| Somebody the author says knows it, before it comes out | The author's own word | Yes, always right |
| Dates that run backwards | StoryTime, where a year is known | Yes, but rare. None in *Treasure Island* |
| Somebody named before they are introduced | Names and facts, not the introduction itself | **Not like this.** See below |

Measured for all 561 pairs of chapters that could change places: 0.3 places with leaning words each, but 4.9 people "named earlier than before", up to 20 places in all. Only 0.3 of those people are ones where the reading finds who they are at the first naming. Many aren't people ("Jolly Roger"), or are one person under two names. This was with a list of names and no model, so a real reading joins names better. For two neighbouring chapters it is 0.2 and 0.6, and in 16 of 33 pairs nothing is found.

Picture 8 needs two corrections. The reasons have to name the scene that really comes before. And about Tobin it may only say what the author said, without a quote, because the app can't know what a sentence gives away.

### With a model

Only with a button, and only for the book and the service the author agreed to. It gets the questions, who was there, the author's why and how, and the scenes that belong. So it can compare what the author means with what the text does: "You say it comes out here, but the scene only hints at it."

- Everything it says is a remark with the words it rests on, and plain search checks that they are there. It never puts anything on the board.
- The same for an assistant from outside: it may read the board and leave remarks, and never change text or cards.
- A guess, not measured: a question with five scenes of 2,000 words and the board are about 11,000 words. *Treasure Island* has about 70,000.

### In which order

1. **The smallest version worth having, without a model:** By question, started from labels, with the search beside it.
2. By time in rows, with the author's answers to "when". First StoryTime has to order dates without a year.
3. Trying an order, and "Move it in the book".
4. What the text owes, with the rules marked Yes.
5. Remarks from a model, then the door for an assistant.

### Doubts

- Rows need some words about time, or some work by the author. For a book told straight they show little that Scenes doesn't.
- Trying an order could come first on Scenes or in the sidebar. It doesn't need the rest of this board.
- A plan that is never carried out stays as a debt. It must be easy to forget.

### For the author to decide

1. Rows instead of two rails?
2. By question first, or By time?
3. Is trying an order worth more than the questions, and should it come first?

## Fourth round: two places

Status: a proposal, with pictures. Nothing is built. It replaces the recommendations of the rounds above. What was measured there still holds. The pictures are `round-4-*.png`, each light and dark, kept outside the repository. The book in them is invented, and made with three faults: it is front heavy, one storyline never ends, and one stretch is a tangle.

The author's words: "on the one hand to have like a war map where you can strategize and on the other hand to have a clean (yet detailed) overview of the entire storyline arcs to determine if your story is too weak, or too convoluted, if things tie off or you have loose ends". These are two kinds of work, and round 3 wanted one surface to do both.

### The overview (`1-overview`)

It draws itself. Nobody has to arrange anything, and nothing in it can be messy.

- **The book goes down, as in the sidebar and on the page.** Each chapter is a block as tall as its text is long, with its words beside it. Names stay readable, also those of very short chapters, which to the right would be a few points wide.
- **Beside it each storyline is a line,** with a dot at every scene that is about it. The names stand like stairs, so none is cut and the lines can be close together.
- **Time is a word at its scene,** such as "Nine years earlier". The heading "As told" changes it to "As it happened", where the book says enough about time.

| The author wants to know | What they see |
|---|---|
| Is it front or back heavy? | Three tall blocks at the top, thin slices at the end |
| Does everything tie off? | A tick where a storyline comes out. One that doesn't runs on to "Still open", below the book, beside what the author meant to do about it |
| Is one away for long? | The line becomes dots, by the rule of the Scenes board |
| Is it too convoluted? | A scene about several storylines joins them with a bar. Many bars close together are a tangle |

It shows and never grades: no colour of alarm, no score. Whether a storyline is *weak* can't be seen from dots. Only a model can say something about that, and only when asked.

### The plan (`2-plan`)

It is the war map: the author's own wall, as messy as they like, and the app never tidies it. It has the questions with their scenes around them, as in the first round, with people, yellow notes and red threads. A coloured line only says that a scene is in that storyline. A thread is a thread, and there is no other kind. Words that don't fit are a small loop.

It is only what the author brought there. Bringing a storyline brings its scenes.

### How they are connected (`6-overview-with-the-plan`)

**Both show the same storylines and scenes. The overview shows what is wrong, and the plan is where the author works out what to do.**

- Whatever is picked in one is picked in the other. So the loose end is one click and the switch away from the wall where it can be thought about.
- A scene put to a question in the plan gets its dot in the overview, and the other way round. It is the scene's label, so the sidebar knows it too.
- An idea from the plan that gets a place in the book ("in chapter 9") stands in the overview as a yellow line between the chapters. It has no height, because it has no text.
- **A scene is moved in the overview, and that is only tried.** Its words go with it. So the author sees whether the book is less front heavy and the end ties off before anything is changed.
- Below the book stands what the text still owes: "Move “The envelope”" does it, with one undo, and "Write …" makes the scene and puts the cursor in it. What no longer fits after a move, such as "The next morning", is said there too.

### Why this and not round 3

- **Round 3 made time an axis.** Most books say little about time, so most of the grid was empty and the first look was one long row. As a word it costs nothing where it is missing.
- **It showed every scene equally wide,** so nobody could see that a book is front heavy.
- **Its rows were times, not storylines.** To see whether one ties off, the author had to pick it and follow it. Here all are seen together.
- **It needed work before it showed anything.** Here the blocks, names, lengths and words about time are there from the first chapter on. Only the storylines are the author's.
- **Novelists do it this way on paper.** [J. K. Rowling's sheet for *Order of the Phoenix*](https://www.openculture.com/2014/07/j-k-rowling-plotted-harry-potter-with-a-hand-drawn-spreadsheet.html) goes by chapter and keeps the subplots apart.

What it gives up: the two orders of time side by side in one picture, and the arrow "Comes before", because an order is now tried where the order is seen.

### Decided on the way, and why

- **The overview is what opens first.** It has something to show without any work. The plan is empty until the author begins.
- **The switch is small and at the bottom left,** and only there while Storylines is open. The window gets no button.
- **A narrow window** (`3-overview-narrow`) drops the names of the scenes and moves the lines together. All three faults can still be seen.
- **One storyline** (`4-one-storyline`) is one line, and its silent middle shows. No storyline at all leaves the blocks.
- **An empty book** (`5-empty`) has two sentences and one button, which leads to the plan.

### What the author has to do

Nothing for the blocks. For a storyline: a name, one click for each scene about it, and one for where it comes out. A label that is used already brings its scenes. Searching for words can offer scenes, but it finds words and not questions: in *Treasure Island* "chart" or "map" is in 17 of 34 chapters. So this stays the real price.

### Doubts

- **Long books aren't drawn yet.** With names, about 25 chapters fit in a window of this size. Beyond that it has to scroll, or show blocks without names when seen whole.
- **A chapter too short for its own name is drawn a little taller than it is.** In the picture 400 and 500 words look the same. The number beside it is exact.
- **More than about ten storylines** need a way to put some aside.
- Nobody has tried it with a real book. *Treasure Island* would be a good one.

### In which order

1. The overview with blocks, names, lengths and storylines from labels. It is useful alone.
2. Several labels for a scene, "It comes out here", and "Still open". Without several labels there are no bars, and so no tangle to see.
3. The plan, with the surface of the pinboard.
4. Trying a move, and what the text owes.
