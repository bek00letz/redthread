# The Scenes board

Status: decided by the author, and built except for the author's own moves. A line is a person and a stop is a scene. It is called Scenes and not Plot, because it shows who is where with whom, and that isn't what a book is about. Storylines get a board of their own, which is only proposed: [STORYLINES.md](STORYLINES.md). The pictures the author chose from are `built-plot-*.png`, kept outside the repository, and the book in them is invented.

What is decided is in [DESIGN.md](DESIGN.md#three-boards-not-one): one entry "Board" with a switch, lines like a subway map, chapters from left to right, drawn from the book and not by the author.

## The three choices, and why

### What is a line?

| Way | Good | Bad |
|---|---|---|
| **A person** (`1-people`). **Chosen** | Every stop can be shown in the book. Nothing is guessed, so it stays calm while the book grows | It shows who is where, not what it is about. A storyline about a letter has no line of its own |
| People who share most of their scenes (`3-groups`) | Fewer lines, closer to a storyline | The app decides what a storyline is. In *Pride and Prejudice* one setting puts 12 of the 16 main people on one line, and a stricter one makes five lines |
| The author's labels (`4-labels`) | The author's own words for their storylines | Empty until every scene has a label. A scene has one label, so lines never meet. Many labels say "needs work" |

Labels are where Storylines begins. Threads on the pinboard are no lines here, because the app takes nothing from there for the story.

### What is a stop?

- **A scene, under the name of its chapter** (`1-people`). Chosen: two people in the same chapter may never have met.
- **A chapter** (`5-chapters-as-stops`). Calmer, but Merrow and Ilse seem to meet there, and in the book they never do.

A book too long for scenes opens with chapters as stops, and shows its scenes when the author comes closer.

### In which order?

- **As it is told** (`6-time-as-told`). Chosen. A scene that `StoryTime` is sure goes back says so above its stop, such as "Nine years earlier".
- **As it happened** (`7-time-as-lived`). Chapters are torn apart, and most scenes of most books have no certain date.

## How it is found

Plain rules, no model. It uses what is already read, and keeps nothing of its own.

- **Somebody is in a scene** if the story itself names them there twice, or tells once that they do something: "In the morning Ilse walked down to Vell." Having, being, not doing and living somewhere are not enough, and neither is a "he" or "she". Speech, letters, dreams and memories don't count, so who is only talked about has no stop. Where the reading isn't sure who is meant, there is no stop, and the question stays on the card.
- **Lines meet** where two people are in the same scene. This doesn't claim that they speak to each other.
- **Who gets a line:** whoever is in two scenes or more, at most eight at first. The others are one row, "41 more people", and picking one brings out their line. If there is only one, the row says "Show Perrin Quill" and does that at once.
- **The red line** is whoever is in the most scenes, if that is at least half of them. Otherwise there is none.
- **A line is dashed** where somebody is away for long: a fifth of the book, but never less than five stops nor more than ten. If one of those scenes isn't certain, it isn't dashed.
- **A short bar ends a line** that stops in an earlier chapter than the book does.

Tried on *Pride and Prejudice*, with each chapter as one scene: 48 people are named twice in some chapter, 30 of them in three or more. Mr. Collins is away for 21 chapters, Lady Catherine for 18. Some people still have two lines because the book gives them two names, which the author can already set right on the card.

**A book told by "I" has a line for its narrator.** It is "The narrator" until the book or the author says who that is, and then it is the line of that person. A chapter of which nobody can say who tells it has no stop on any narrator's line.

## Every kind of book

| Book | What is seen |
|---|---|
| Nothing found yet (`12-nothing`) | "No lines yet", and one sentence on when they begin |
| 5 scenes (`8-five-scenes`) | Two or three lines, nothing marked |
| 40 scenes (`9-forty-scenes`) | All of it at once, chapters by number. Who misses one or two scenes stays beside the others, so the lines don't jump |
| 300 scenes (`10-three-hundred-scenes`) | Chapters as stops, everything in one window. Somebody is in a chapter if they are in two of its scenes |
| A script (`13-script`) | The headings name the stops. Whoever speaks or is named in the action is there |
| Loose scenes (`11-not-placed`) | Apart, behind the end, with dashed stops. They fill no gap and end no line until they have a place |

## What makes writing easier

- **Who has been forgotten.** "Away for 8 scenes" stands on the line. A click shows the last words before and the first words after.
- **Who never meets** (`2-people-picked`). Pick somebody, and the others say "2 scenes in common" or "Never together".
- **What ends too early.** A line with a bar stops before the book does. That can be exactly right.
- **The way to the page.** A click on a stop opens its words, and from there the scene. A click on a name opens the card.

It says what is there, never what should be. No warning colours, no list of things to finish, nothing comes up by itself, and nothing is ever asked or left blank to fill in.

## What the author can change

- Drag a name up or down. Only that is kept, in the book.
- "Make this the red line", for a book whose hero isn't the one seen most.
- Hide a line, or bring one out from the others.
- "Put in order" forgets all of it. Each of these is one undo.

A scene is never moved here. That stays in the sidebar, where the chapters are.

Keyboard and VoiceOver as on People: up and down goes from line to line, left and right from stop to stop, Return opens the words, Escape leads back. VoiceOver says "Greta Holm, scene 4, At the sea wall, with Tobin and Ilse". A line is never told by its colour alone: picked, the others step back.

## Where the building stands

It can be tried: "Board" in the sidebar, and "Scenes" in the switch at its top. Its window tests are compiled, and have not run yet.

**Built:**

- `BookReading.scenes()`: the one answer to who is in a scene. In a scene is whoever speaks or does something in it, or is named by the story twice and once as themselves. What people say, write, dream or remember brings nobody. In a script the action decides, and a voice-over brings nobody. Where a name may be somebody else's, nobody is said to be away.
- The package `ScenesBoard`. `ScenesCast` says who has a line and what the stops are, `ScenesLayout` where the lines go and knows nothing of a book, and `ScenesBoardController` is the page. All of it is worked out from the reading, only while it is seen, and nothing is stored in the book.
- `StoryBoards` holds the boards and the switch. The window remembers which one was seen last, and where. "Go to other board" in the View menu, ⌥⌘B, does the same from the keyboard.
- The words of a stop or of an absence are on the same paper as on People (`TiePaper`).
- Where the cards are out of sight, the names stand at the left edge.

**Different from the plan above:** a long book changes from chapters to scenes with "Show scenes" in the menu of the ground, not when the author comes closer. That holds until the board is closed.

**Missing:**

- The author's moves. Where a row stands fits the decision `stands-at` with a board called "scenes". The red line and hiding need a decision kind of their own, which then also belongs in `isForReading`, in FORMAT.md and in the tests with older versions. Whoever is brought out from the others is there only until the board is closed.

## The narrator

`Narration` in StoryFacts is the one place that decides which parts of the book are told by "I", and by whom. The board, the cards, the facts and the ties ask it.

- **Who is the "I"?** A chapter needs enough "I", "me" and "my" outside speech. With a few, nobody can say: it may be mostly a letter, very short, or a thought in a chapter told by "she". The numbers and where they come from stand beside them in the code. Where speech has no marks, or the language has no word list, nothing is said either.
- **One narrator for the book,** unless the book speaks against it. Chapters told by "she" don't matter. Against it speak a title with a name or a role, as in "told by the doctor", the heading of a letter or a diary, and a narrator who is somebody else in another chapter. Then each stands apart, and after an interruption it goes back to the first one.
- **The book may say who it is:** by a title, by "My name is Ilse", or because somebody is spoken to by name again and again where the "I" answers. For that they have to be answered for at least twice, three times as often as anybody else, and never be named as somebody else in those chapters.
- **All that is said of the "I" belongs to one person,** in every chapter they tell.
- **The author has the last word,** on the card: "This is…", "Somebody else is the narrator…" and "Somebody else tells Chapter 16". The last is there when they work in that chapter. Nothing of it is ever asked. FORMAT.md says how the answers are kept (`told-by`, `told-apart`) and what becomes of them when chapters are split, joined, moved or deleted.
- **"I" is never a name.** It is in no entity, so renaming can't reach it.

Tried on two novels told by "I". In *Treasure Island* Jim Hawkins is found as the one who tells 31 chapters, and somebody without a name tells chapters 16 to 18, as the titles say. In *Dracula* seven people tell, and of 29 parts nobody is claimed to.

**Not there yet:** saying it of a single scene, which the format already allows. "We" as a narrator.

## Following somebody on their card

"In the book" on a card has the scenes of `BookReading.follow(_:)`, which is made of `scenes()` alone: the book's words, the chapter, where it is and who is there, and a long absence between them. The last three up to where the author works are shown, and the rest on request. ⌘G goes from scene to scene. How it looks is in DESIGN.md.

**Left to do:**

- Run the full suites of ProjectCore, ProjectSession, StoryMemory, StoryFacts, StoryReading, Renaming, ScenesBoard, PeopleBoard and AskMe once more.
- The check with older builds and the window tests run on GitHub. The window tests for the narrator and for the scenes on a card are built but have never run.
- "Her father" brings nobody into a scene yet.
- **Who tells a chapter, chosen from the chapter itself.** A right click on a chapter in the sidebar has "Told by": the people of the book, somebody new by name, and "Let the app work it out". It says who the app thinks it is now, and whether the author said so. Several chapters can be set at once, also those without text yet. Nothing asks for it. It is kept as `told-by` and `told-apart`, as on the card, and everything else follows through `Narration`. One undo each. To pin: three narrators in turn, a narrator who is also somebody in another one's chapter, an empty chapter, and moving, splitting, renaming and joining.
