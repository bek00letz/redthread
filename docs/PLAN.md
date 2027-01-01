# Plan

Status: agreed in outline. The name is Redthread. It lives in `Config/Product.xcconfig` and nowhere in code.

## Architecture

- **The Mac app owns the book:** editing, saving, versions, rename, dates, models and keys.
- **Draftline's engine is an assistant.** It gets text and returns findings and spelling issues. It gets no file paths, keys or network, and runs in its own process so a crash there cannot take the editor down.
- **The book is our own document format**, with permanent identities for scenes, people and places. `.draftline` is import and export only.
- **Everything that leaves the app is made in the app:** Word files, printing, PDF and EPUB. The engine's own exports have no footnotes, no pictures inside chapters and no languages. Paper, PDF and the Pages view share one layout, in `Packages/PrintedPages`.
- **Only a small helper beside the app can reach the network.** It sends one question at a time, and only for a book and service the author said yes to ([MODELS.md](MODELS.md)). The app itself has no network.
- **Models sit behind one protocol**, with fakes in tests, because Apple's model is not expected to run on GitHub's machines.

## Stages

Each stage ends with checks passing on GitHub and a review. Nothing moves on while a data-safety test fails.

| Stage | What it delivers | Done when |
|---|---|---|
| 0. Proof | No interface. A book survives editing, saving and reopening. The engine runs safely beside the app. | Thousands of random edits come back identical, for every form listed in the brief. A forced engine crash leaves the app running. Time and memory are measured on a public-domain novel. |
| 1. A place to write | Write, sidebar, sections and scenes, "Where was I?", versions, Word in and out, find and replace, scene labels, word counts and targets, writing history, two pages side by side | Crash and sync tests pass. Word import lists everything it could not bring over. break-it finds nothing that loses text. |
| 2. The memory | People and places, corrections, rename everywhere, Loose ends, Scenes, Apple's model, questions worth asking | On marked test chapters, no wrong change is ever listed as sure. |
| 3. The book | Pictures, sketches, the pinboard, Pages, EPUB and print | Pages and the printed file match. Everything pinned is still there after moving to another Mac. |
| 4. The bigger picture | Timeline and dates, changed facts, Board, story shapes, help with wording, online and local models, a door for outside assistants | Nothing is sent online without a yes for that book and that service. An outside assistant cannot change the book's text, and suggested wording goes in only when the author uses it. |
| 5. Beyond one novel | Script formatting (screenplay, stage play), series | A script has the page layout its readers expect. A person shared by two books is one person, and each book still opens alone. |

## Who does what

- **Coordinator:** plan, briefs, decisions, merging, and checking results against this file.
- **Builders:** one per separate set of files, never two in the same files.
- **flow-critic:** before each stage is built, and again once it can be used.
- **break-it:** at the end of each stage.
- **framework-review:** after stages 1 and 2, before the next builds on them.

## Order of work

Two or three builders at a time. Nobody's own screen is used: whatever needs a window runs on GitHub's machines. Rounds overlap the stages, but a stage still ends only when its own checks and reviews pass.

| Round | Builder 1 | Builder 2 | No screen |
|---|---|---|---|
| 1 | Writing tools, labels, word counts | Library, versions, recovery | The memory: who and where. File format additions once the first window is merged. |
| 2 | People and place cards, questions | Rename everywhere, Loose ends | Dates. A trial of telling it your idea, with invented ideas and the Mac's own model. |
| 3 | The board surface and pinboard | Pages, EPUB and print, Read as pages | Ask me something, holes, loose scenes |
| 4 | Script formatting | The model connection: one door, then online models, then local ones | Family ties. Changed facts |
| 5 | People board, then Scenes, Storylines and Map | Telling it your idea, help with wording | The door for outside assistants |
| 6 | Story shapes | What real writing turns up | Series |

- **The model connection comes before the boards that draw themselves.** A family tree is only as good as the ties somebody read from the book, and rules alone miss most of them.
- **One board surface.** Pan, zoom, drag and thread are built once, for the pinboard and all three boards.
- **One owner of the file format at a time.** Additions are gathered into one change instead of arriving from every lane.
- **Small pieces.** One builder per piece, with a short brief that names the files to read. The builder of a piece also fixes it.
- **No waiting on test machines.** A builder pushes one combined change and hands in. The coordinator checks the result.
- **The author sees every new screen** before the next one builds on it.

## Decided

- A place to write comes first, the story memory second. The memory can read what was written before it existed.
- Book tools are three toolbar menus, not an always-open palette. Cheap to change.
- Spelling in languages Draftline does not cover uses the Mac's own checker.
- The Pages view is for looking. Double-click a word to edit it in Write. May be revisited.
- Write shows one chapter at a time, its scenes flowing together.
- Books are ordinary files, and the app also has a library that shows them. The library is a view of the files, never a second copy. A moved or missing file is found again or explained, not dropped.
- The document format fits every form in the brief from the start. Long prose is built first; other forms get their own stage once it is comfortable to use.
- The app is never built around one model. Every job asks through one door ([MODELS.md](MODELS.md)). One model does everything until the author picks another for a job, and changing it is quick.
- No product name in code, identifiers or file types beyond one configuration file, so choosing a name later is one change.

- Online models come before models on this Mac. One yes counts for a book and a service, a button starts the reading, and the app shows the amount of text and not money.
- Labels, word targets, script formatting, a pinboard and series are part of the product, decided by the author after comparing with Scrivener and Plottr. See "Added after comparing" in [PRODUCT.md](PRODUCT.md). Working with other people is not.
- Everything stage 5 needs from the file format is checked before stage 2 stores people, so a person can later be shared between books without changing old files.

## What stage 0 showed about the engine

Measured on GitHub's machines. Four short hand-marked passages, marked by one reader, so treat the accuracy figures as rough.

- **Safe to run beside the app.** Repeated forced crashes leave the app running, and the service has no network or file access.
- **Not reliable about who is who.** Reading a whole novel made identity worse, and wrong answers were marked as accepted. It rarely finds places, and is English only.
- **So the engine is a source of clues, not the authority.** The app owns identities. A language model does the reading, the engine's findings support or question it, and uncertain cases go to the author.
- Reading again takes 6 to 7 seconds even for one changed paragraph, so it runs in the background after a pause.
- **Apple's on-device model was tried on the same passages.** It finds places, which the engine does not, and still confuses people. See [READING-TEST.md](READING-TEST.md).
- **The method, whichever model is used:** the model suggests, plain search finds every mention, the engine gives a second opinion, and the author settles what is unclear.
- Apple's cloud model becomes another choice behind the same protocol once developers' access allows it. Nothing waits for it.
- Later: check that a crash report cannot contain the author's text.
