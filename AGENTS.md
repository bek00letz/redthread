# Redthread

Redthread is a native Mac app for writing books. It builds its own record of the story (people, places, dates, open questions) from what the author writes. The name may still change: keep it out of code, identifiers and file types except in the one configuration file.

Read [docs/PRODUCT.md](docs/PRODUCT.md) before changing anything a person can see.

## The standing rule

**Everything we make together — apps, sites, scripts with UI, artifacts, dashboards, even CLI output — has to look and feel like something Apple shipped.**

This is not JUST about a visual style (not "make it white", not just "add Liquid Glass"). It's about the small details people never notice consciously but always feel. Before calling anything done, check it against this list:

### Feel
- Motion uses springs, not linear or default ease curves. Short (≈0.2–0.4s), interruptible, and it respects Reduce Motion.
- Every interaction answers back right away: press states, hover states, focus rings, haptics where the platform has them.
- Nothing jumps. Layout shifts, content popping in, and spinners that flash for 50ms are bugs. Use skeletons or fade-ins, and hold back loading indicators until a delay has passed.
- Sensible defaults so the first run already feels right. Fewer settings, not more.

### Look
- Typography does the hierarchy: the system font stack (SF Pro / -apple-system), tight tracking on large titles, a real type scale, tabular numbers where digits line up.
- Spacing sits on a consistent grid (4/8pt). Optical alignment wins over mathematical alignment when they disagree.
- Concentric corner radii (inner radius = outer radius − padding), continuous/squircle corners where possible.
- Restrained color: one accent, semantic colors, real dark mode (not inverted), hairline separators instead of heavy borders.
- Icons are SF Symbols, or match their weight and optical size.

### Care
- Empty states, error states, and edge cases get designed too, not left as defaults. Error messages are human, specific, and say what to do next.
- Copy is short and plain, in sentence case. No jargon, no exclamation marks.
- Accessibility is built in: Dynamic Type / scalable text, contrast, VoiceOver labels, keyboard navigation, hit targets of 44pt or more.
- Works at every size: phone width, narrow windows, huge screens. No horizontal scroll, no clipped text.
- Small touches nobody asked for: a correct app/tab icon, a sensible window title, remembered state, natural keyboard shortcuts, smart truncation.

When a tradeoff comes up between shipping fast and getting these details right, flag it instead of quietly dropping the detail.

## Framework, not patch

**Framework, not patch.** Fix the cause, not the symptom: a change that only makes one scenario look right isn't done, and say plainly when something is only a mitigation. Build for every case of its kind (every device, size, user and source), not the one on my desk: no hard-coded models, sizes, addresses or names. One source of truth, never a second path that does the same thing slightly differently. Pin the behaviour with tests. When a decision comes up, give the right long-term design, not the easy one.

## Promises to the author

- The app doesn't write the book for the author. Models read, take notes and, when asked, help with words already on the page: another word, or another way to put a passage. They never continue the text, fill an empty page or offer wording unasked. There is no "write this for me" control.
- Suggested wording is shown beside the original. Only the author can put it in the book.
- Nothing changes wording the author did not type without a preview, one undo for the whole change, and a restorable version from before.
- The app never sends the author's text anywhere unless they said yes to an online model for that book and service. Syncing their own files through iCloud Drive is their choice.
- Never ask the author to write the same thing twice.
- No accounts, analytics or telemetry.

## Nothing gets between the author and the page

- While someone types, nothing appears, moves, counts or changes colour outside their sentence, except when words are at risk.
- What isn't urgent waits for a pause, and leaves at the first letter.
- The app never opens a question, a card or a board by itself.
- A feature stays out of sight until it is first used.
- The writing window has five buttons and one line of text. Another permanent button has to be a good one, and the author decides whether it is.

The whole list is at the top of [docs/DESIGN.md](docs/DESIGN.md).

## Sizes on the Mac

Use standard Mac control sizes, with the whole row or button clickable. The 44pt minimum applies to touch, on iPad.

## This repository is public

- Never commit a real manuscript, a name or detail from one, personal information, a home folder path or a key. This includes commit messages, pull requests, screenshots and test data.
- Test text is either public domain, with its source noted, or invented for the test.

## Checks

- Builds, tests and lint run in GitHub Actions. Do not run the full suite on the author's Mac.
- Nothing run on the author's Mac shows a window, takes the keyboard or touches the clipboard. What needs that runs on GitHub. A place far outside the screens isn't enough: macOS moves such windows back.
- The engine comes from Draftline (MIT). Keep its licence and copyright notice.
- Redthread itself is GPL, version 3 or later. Anything added must have a licence that allows that, and be listed in THIRD-PARTY-NOTICES.md.
