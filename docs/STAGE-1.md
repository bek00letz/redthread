# Stage 1: a place to write

The goal: someone could comfortably begin a real book in it, and trust it.

Starts when the project format (stage 0) passes its checks. Behaviour comes from [FLOW-REVIEW.md](FLOW-REVIEW.md), colour from [DESIGN.md](DESIGN.md). Don't show buttons for things that don't exist yet.

## What it includes

| Part | Behaviour |
|---|---|
| **Opening** | First launch opens an untitled project with the cursor ready. Later launches reopen at the exact line. A library shows every project it knows; the files stay ordinary files. |
| **Sidebar** | Front matter, parts, chapters, scenes, back matter, Not placed. Dragging moves the text, with one undo. |
| **Write** | One chapter at a time, scenes flowing together. Bold, italic, scene breaks, headings, quotes, letters, verse, and text marked as another language. |
| **Section menu** | Adds a part, chapter, scene, or front and back matter in its proper place, with the cursor in it. |
| **In my head** | One free note per scene, in the inspector. |
| **Where was I?** | After a week away: last scenes touched, the author's last sentences and their notes. Their own words, no model. |
| **Find and replace** | The whole project, with a preview and one undo. |
| **Labels** | The author's own labels on scenes, in the sidebar and as a filter. |
| **Words** | Counts, optional targets, and a quiet history of what was written when. |
| **Side by side** | Read one chapter while writing another. |
| **Versions** | Named whole-project versions, compared and restored. One is saved before any large change. |
| **Word** | Import with an honest list of what didn't come across. Export as a way out. |

Not in this stage: people and places, Board, Timeline, Pages, pictures, EPUB, models.

## Lanes

No two lanes write to the same files. A goes first because B needs a window to live in. C can run beside both.

A's first piece is **the first window**: open a project, see its chapters, type in one, and trust the save. It includes a plain editor, so the author can judge the window and typing speed can be measured. B takes the editor over from there.

| Lane | Owns | Done when |
|---|---|---|
| **A. App and files** | App target, windows, library, sidebar, saving, versions, recovery | Killing the app while typing loses at most the last few seconds. Moved, missing, damaged and newer-version files are each explained. |
| **B. Writing** | Editor, Section menu, inspector, find and replace, Where was I? | Typing stays smooth in a chapter of 20,000 words. What is on screen always matches what is saved. |
| **C. Word** | Import and export package | Tracked changes, footnotes, tables, links, pictures, blank-line scene breaks and non-English style names are each kept or listed as lost. Nothing is dropped silently. |

## Every screen

- Empty, loading, error and very long states are designed, not left over.
- Works in a narrow window, with VoiceOver, by keyboard alone, with larger text, Reduce Motion and Increase Contrast.
- Light and dark. Both are checked on GitHub with screenshots of invented text.

## Reviews

1. **The author sees the Write window before lane B builds the rest of it.**
2. **flow-critic** walks the journeys once they can be used.
3. **break-it** attacks saving, import, undo and recovery.
4. **framework-review** before stage 2 builds on any of it.
