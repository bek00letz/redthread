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

- **Somebody is in a scene** if the story itself names them there at least twice. Speech, letters, dreams and memories don't count, so who is only talked about has no stop. Where the reading isn't sure who is meant, there is no stop, and the question stays on the card.
- **Lines meet** where two people are in the same scene. This doesn't claim that they speak to each other.
- **Who gets a line:** whoever is in two scenes or more, at most eight at first. The others are one row, "41 more people", and picking one brings out their line.
- **The red line** is whoever is in the most scenes, if that is at least half of them. Otherwise there is none.
- **A line is dashed** where somebody is away for long: a fifth of the book, but never less than five stops nor more than ten. If one of those scenes isn't certain, it isn't dashed.
- **A short bar ends a line** that stops in an earlier chapter than the book does.

Tried on *Pride and Prejudice*, with each chapter as one scene: 48 people are named twice in some chapter, 30 of them in three or more. Mr. Collins is away for 21 chapters, Lady Catherine for 18. Some people still have two lines because the book gives them two names, which the author can already set right on the card.

**What it can't know yet:** the "I" of a book is somebody new in each chapter for the reading. Until that is solved, a book told by "I" has no line for its narrator.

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

- `BookReading.scenes()`: the one answer to who is in a scene. In a scene is whoever speaks in it, or is named by the story twice and once as themselves. What people say, write, dream or remember brings nobody. In a script the action decides, and a voice-over brings nobody. Where a name may be somebody else's, nobody is said to be away.
- The package `ScenesBoard`. `ScenesCast` says who has a line and what the stops are, `ScenesLayout` where the lines go and knows nothing of a book, and `ScenesBoardController` is the page. All of it is worked out from the reading, only while it is seen, and nothing is stored in the book.
- `StoryBoards` holds the boards and the switch. The window remembers which one was seen last, and where. "Go to other board" in the View menu, ⌥⌘B, does the same from the keyboard.
- The words of a stop or of an absence are on the same paper as on People (`TiePaper`).
- Where the cards are out of sight, the names stand at the left edge.

**Different from the plan above:** a long book changes from chapters to scenes with "Show scenes" in the menu of the ground, not when the author comes closer. That holds until the board is closed.

**Missing:**

- The author's moves. Where a row stands fits the decision `stands-at` with a board called "scenes". The red line and hiding need a decision kind of their own, which then also belongs in `isForReading`, in FORMAT.md and in the tests with older versions. Whoever is brought out from the others is there only until the board is closed.
- People counts chapters in which two are named. Scenes counts scenes they are in. The two numbers differ, and should be explained or made one.

## The narrator, open

Agreed, and nothing of it is built. Today `Who.narrator` holds for one section only.

1. One place decides, after StoryTime, which chapters are told by "I" and which of them have one narrator. The board only asks it.
2. One narrator for the book, unless the book speaks against it. Chapters told by "she" don't matter. Against it speak: a title with a name, a role or words like "continued by", the heading of a letter or a diary, and the narrator of one chapter being named as somebody else in another. Then each stands apart, and after an interruption it goes back to the first one. Where a narrator changes without any heading, only what the facts give for certain counts.
3. "My name is Tobin" makes it likely who it is. Otherwise line and card say "The narrator".
4. On that card the author can say "This is…" and "Somebody else tells this chapter". Once each, one undo, never asked for.
5. "I" is never a name, so renaming doesn't touch it. It must not get into `entity.mentions`.

**To settle while building:**

- How many "I", "me" and "my" outside speech make a narrator. Seen so far, for 1,000 words: 57 and 44 in two chapters told by "I", at most 11 in invented stories, none in two novels told by "she". In between, no claim. The reasons have to be written down: a short chapter, one that is mostly a letter, one that changes between "I" and "she".
- Speech with dashes or without any marks would count as telling. Look at what StoryTime does there, and make no claim where it can't tell. The same for languages without a word list, which today is every one but English.
- The answer is meant to be kept as the decision `mention` on one "I". Test what happens when that sentence is deleted or rewritten, when the chapter is moved or split, and when the book goes back to a version. It must not be lost in silence. If `mention` can't do that, ask before the format changes.
- "We" as a narrator is left out.

The order: 1 to 3 with the line on Scenes, then the card with 4, then the facts of all chapters on that card. *Treasure Island* and *Dracula* may be used for measuring. They lie outside the repository and stay there. In *Treasure Island* the doctor tells chapters 16 to 18, and the titles say so by role; chapter 19 goes back to the first narrator.
