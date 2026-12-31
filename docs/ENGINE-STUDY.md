# Feasibility: native Mac app on Draftline's Go engine

**Verdict: feasible, if Go is only an analysis, checking and export engine and never owns the manuscript.**

## Recommendations
1. Swift owns the document, editor, saving, versions, rename, dates, models and keys. Go receives text and returns results. It gets no file paths, keys or network.
2. Build Go once as a static library (c-archive). On the Mac, host it in a small XPC service inside the app. On a later iPad version, link the same library in-process.
3. Use our own document package. Treat `.draftline` as import/export only.
4. Write rename and date shifting ourselves. The engine has neither, but its findings are useful evidence.
5. Bring upstream in with `git subtree`, unmodified, with our code in one new folder.
6. Run Swift jobs on GitHub's `xcode-27` runner and Go tests on Linux. Fake Apple's model there.

**How to read this:** "Verified" means I read the code or the cited page. Nothing was built or run. Paths are relative to Draftline's `wails/` folder (`int/` = `internal/`).

## 1. Keep, drop, replace

| Decision | Packages |
|---|---|
| **Keep** | indexing, entityresolution, plotwalk, dialogue, continuity, storysearch, storytimeline, styleinspect, lingua, lexicon, plaintext, types, lint, export, ziputil; `book` for `.draftline` import/export only |
| **Keep for English only** | speller. It bundles only US, GB, CA and AU, and an unknown language silently becomes US English (`int/speller/dict.go:16-18`, `:53-56`). Use the system spell checker for other languages. |
| **Replace natively** | backup, fsutil, booklock, instancelock, worktree (document system); ai (Swift adapters); readaloud (system speech); coverart (ImageIO); logging |
| **Drop** | platform, plugins, the Claude/Codex command-line drivers, updater, setup, file association |

Verified:
- **Keyring:** it isn't an internal package. It is used in `app.go`, `settings.go` and `aiproviders.go`. On macOS it runs `/usr/bin/security` ([source](https://raw.githubusercontent.com/zalando/go-keyring/master/keyring_darwin.go)). Use Keychain directly.
- **AI:** Draftline's prompts are for rewriting prose, which conflicts with our "never writes prose" promise. Don't carry them over. *(The promise was later eased: see "Help with wording" in [PRODUCT.md](PRODUCT.md). These prompts still don't fit it.)*
- **worktree:** no Go file imports it, so the desktop app doesn't use this crash-recovery design. It is good reference material (`int/worktree/worktree.go:47-57`).

**Logic to extract from `wails/*.go`:**
- Analysis order and cache reuse: `analysis.go:22-93`, `entityIDsStable` at `:95`. This matters most.
- Worker and memory budget: `analysis_budget.go:44-69`.
- EPUB clean-up (`import_sanitize.go`, no Wails calls) and section routing (`import.go:404-466`).
- Edition and cover logic in `snapshot.go`, `cover.go`, `wrap.go`, later.
- The rule for merging late results into a book edited meanwhile is in TypeScript: `frontend/src/store/analysisGraft.ts:19-42`. Reimplement it in Swift.

**Rewrite Word import; do not reuse it** (`import.go:590-716`, verified):
- It reads only bold, italic and underline, from paragraphs directly in the body.
- Footnotes, pictures, tables, links and line breaks have no handling.
- Text is inserted into HTML without escaping (`:657`), so a literal `<` can corrupt a passage.
- EPUB import deliberately drops pictures (`import_sanitize.go`, `droppedElements`).

## 2. How Swift talks to Go

| | Library inside the app | Bundled command-line helper | Port to Swift | **Library in an XPC service** |
|---|---|---|---|---|
| Crash | Takes the editor down | Isolated | n/a | Isolated |
| Memory | Go heap stays in the app | Freed on exit | Best | Freed on exit |
| iPad | Works | Not possible | Works | Same library, in-process |
| Signing | Simplest | Extra signed program | Simplest | Extra signed target, normal in Xcode |
| Cost | Low | Medium | ~20k+ lines, loses upstream | Medium |

**Why isolate it:** the analysis starts worker goroutines with no panic recovery (`int/indexing/nlp.go:49`, `evidence.go:249`). In Go, an unrecovered panic in any goroutine ends the whole process. Go also installs its own handlers for crash signals in this build mode ([os/signal](https://pkg.go.dev/os/signal)).

**Other gains:**
- With no network entitlement, the service cannot send the manuscript anywhere.
- Go can be tested alone on Linux.
- Xcode's debugger is weak on Go (assumption), so log requests by ID and make them replayable. Never log text.

**Speed:** upstream reports about 5.3 s for 70,700 words with 4 workers on a 12-thread Windows PC (`docs/backend/ANALYSIS-PERFORMANCE.md`). I found no memory figure.

**Smallest boundary.** Three C functions: `call(bytes) → bytes`, `cancel(requestID)`, `free(pointer)`. Payloads are versioned JSON.

| Operation | In | Out |
|---|---|---|
| `info` | – | engine version, protocol version, languages |
| `analyze` | book snapshot, author decisions, prior cache | people, places, facts, dialogue, warnings, new cache |
| `check` | changed blocks, language, book words | issues |
| `suggest` | word, language | suggestions |
| `export` | book snapshot, options, assets | EPUB / DOCX / PDF bytes |
| `readDraftline` / `writeDraftline` | bytes / snapshot | snapshot plus loss report / bytes |

```
Snapshot { protocol, bookID, revision, language, sections[] }
Section  { id, role, title, blocks[] }
Block    { id, sceneID, kind, language, text, marks[] }
Span     { sectionID, blockID, start16, length16, quote }
Finding  { kind, subject, value, spans[], confidence, rule }
```

- **Positions:** the engine mostly returns byte offsets into tag-stripped chapter text (`int/types/plotwalk.go:21`); lint already uses UTF-16. Our Go adapter should convert everything to block ID plus UTF-16.
- **Stale results:** Swift discards any span whose `quote` no longer matches.

## 3. Manuscript format

**Use our own package; do not extend `.draftline`.** Verified reasons:
- **Extra data is destroyed on save.** Each save rebuilds the ZIP and carries over only `history/` and `editions/` (`int/book/save.go:391`, `history.go:32`, `:172-174`).
- **Some damaged data is lost silently.** If the story bible, analysis, beat sheet, foreshadowing, knowledge or cast JSON won't parse, it is ignored on open (`open.go:200-256`). The next save writes over it. Planner and editions refuse correctly.
- **A failed backup doesn't stop the save** (`save.go:307-310`).
- **Scenes have no IDs.** They are counted from markers like `* * *` (`int/indexing/scenes.go:24`), and planner cards link by scene number (`int/types/book.go:174-179`).
- **The content model is too small.** Export knows paragraph, heading, quote, list, code and scene break (`int/export/document.go`). It has no inline pictures, footnotes or language tags. Drop caps are a whole-book export option.

**Proposed package:**
```
Project package/
  book.json            order, parts, chapters, scene IDs, metadata, format version
  sections/<id>.json   blocks and marks (the source of truth)
  notes.json  decisions.json  board.json
  assets/<hash>.<ext>  originals, never recompressed
```

- **Analysis** lives in the app's cache, because it can be rebuilt. Author decisions live in the document.
- **Pictures, footnotes, drop caps and language** are real block or mark types.
- **Scene IDs** belong to scene objects. Splitting, merging and pasting need explicit rules so IDs are never duplicated.
- **Unknown data** is kept and written back. A newer major version opens read-only.

**Editor:** the block model is the truth; AppKit's attributed text is only a view of it. Never use AppKit's HTML importer or exporter for storage. For `.draftline` import, write a strict parser for its known tags. Keep the original file untouched and list anything not understood.

**Safety:**
- Use Apple's document system for autosave, Versions and iCloud coordination.
- Keep a small journal of recent edits on the Mac for crash recovery.
- Save a named version before any whole-book change.
- Read back and validate every save before it replaces the old one.
- Show both versions on an iCloud conflict; never auto-merge prose.

**Trade-off:** a package is a folder outside Apple's world, so some sync and mail services mishandle it. Offer "Export a single-file copy".

## 4. Language limits, rename and dates

**Assumes English or A–Z (verified):**
- Eye colour, hair and age patterns need `[A-Z][A-Za-z…]` names: `int/indexing/text.go:80-82`.
- Speech tags: `int/dialogue/attribution.go:33-35`. Grammar: `int/lint/grammar.go:446`, `:489`.
- Typo matching compares bytes, so one accented letter can count as two edits: `int/entityresolution/levenshtein.go:18-19`, `:71-81`.
- Places, movement, time and knowledge are English word lists: `int/plotwalk/lexicons.go`.
- Dialogue recognises only `“ ”`, `« »` and `"`: `int/dialogue/quotescan.go:14`. Single quotes, `„ ”` and dash dialogue are missed.
- Skipped section titles are English: `int/indexing/text.go:35-50`.
- Names need an upper- and a lowercase letter (`int/indexing/mentions.go:398`). All-caps names and scripts without case are never found.
- No Unicode normalisation in `internal/`. Names with separate accent marks can split.
- Go's `\b` is A–Z only, so patterns using it can miss names ending in an accented letter.

Accented and Cyrillic capitals do pass the basic name test, but the language model behind it is English.

**What blocks a safe rename:**
- There is no rename function.
- Offsets don't map back to the formatted text, and headings are removed first (`int/plaintext/plaintext.go:30-37`).
- Only detected mentions are listed. Lowercase, all-caps, headings and skipped sections are missing.
- IDs depend on position (`m-chapter-sequence`, `mentions.go:535`; `entity-N`, `resolver.go:508`). "These are different people" decisions are stored by those IDs (`int/types/entities.go:62-66`, `indexer.go:59`), so editing can attach them to the wrong mention.

**Rename design:** Swift searches every block, title, note and caption itself. Engine evidence then sorts hits into *sure*, *ask me* and *leave alone*. A hit only one side found always goes to *ask me*. Apply as one undo, after a saved version.

**What blocks date shifting:**
- The engine finds clock times, day parts and phrases like "two days later" as text (`int/plotwalk/timefacts.go`). Another pattern spots years 19xx/20xx and weekdays (`int/indexing/evidence.go:38`).
- No calendar dates are calculated. The timeline says it never guesses one (`int/types/storytimeline.go:10-12`), and `StoryDay` is defined but never filled.

Build our own model: one anchor, linked distances, fixed real events, each tied to a passage. Preview dependent changes; never rewrite automatically.

## 5. Source, updates, licence

- **Method:** `git subtree` of the whole repo at `Engine/draftline`, pinned to a commit. This allows one pull request across Swift and Go.
- **Our Go code** must sit inside the upstream module, for example `Engine/draftline/wails/bridge/`. Go blocks outside code from importing `internal/`, and the module is just named `draftline`, so it can't be fetched normally.
- **Discipline:** don't edit upstream files unless unavoidable; list any patch in one file. Offer general fixes upstream. Take updates monthly, gated by golden tests on public-domain text.
- **Churn:** in the 60 days before the clone, `dialogue` (53 file changes) and `plotwalk` (41) moved most; `book` had 5. Expect findings to change between updates.
- **Licence:** MIT; keep `LICENSE` and show it in an acknowledgements screen. Also carry the SCOWL dictionary notices, the font licences (OFL) and Go module notices; I didn't check each module's licence.
- **Watch:** `regional.json` may later gain Wiktionary entries under a share-alike licence. It has none now. Check on each update.
- Don't reuse Draftline's name or icons.

## 6. GitHub Actions (checked 30 Dec 2026)

- **Images:** macOS 26 and 15 (Apple silicon and Intel), plus `xcode-27` (Apple silicon). `macos-latest` is macOS 26. There is no `macos-27` label. [Image list](https://github.com/actions/runner-images)
- **`xcode-27`:** runs macOS 27.0.1 with Xcode 27.0–27.3 and macOS SDKs 27.0, 27.2 and 27.3. The default is **27.1**, so select a version explicitly. Go 1.25–1.27 is cached; Draftline needs 1.25. [Image contents](https://raw.githubusercontent.com/actions/runner-images/main/images/macos/xcode-27-arm64-Readme.md), [generally available since 15 Oct](https://blog.github.com/changelog/2026-10-15-xcode-27-runner-image-generally-available/)
- **OS gap:** the runner is on 27.0.1, so tests can't rely on behaviour added in later 27.x releases.
- **Cost:** `xcode-27` is listed as a standard runner, and those are "free and unlimited on public repositories". It has 3 cores and 7 GB. [Runner reference](https://docs.github.com/en/actions/reference/runners/github-hosted-runners). `-xlarge` runners [are billed](https://docs.github.com/en/billing/concepts/product-billing/github-actions).
- **Limits:** 5 macOS jobs at once on Free, Pro and Team; 6 hours per job. [Limits](https://docs.github.com/en/actions/reference/limits)
- **Apple's model:** code should compile there, but don't expect it to run. Mac virtual machines report on-device models as unavailable as of 27.3 ([Eclectic Light, 23 Dec](https://eclecticlight.co/2026/12/23/is-ai-coming-to-macos-virtual-machines/)). I found no GitHub statement, so applying this to its runners is an inference.
- **So:** put models behind a `StoryReader` protocol. Fake good answers, bad answers, refusals, cancellation and Apple's [three unavailable reasons](https://developer.apple.com/documentation/foundationmodels/systemlanguagemodel/availability-swift.enum/unavailablereason.md). Run a small real-model check by hand on a Mac.

## 7. Five biggest risks

| Risk | Cheapest experiment |
|---|---|
| **1. The editor loses or alters text** | No interface: random edits (split, merge, paste, undo, emoji, accents, footnotes, pictures) through model → AppKit text → model → disk. Require identical results over thousands of runs in CI. |
| **2. Save, crash or iCloud damages a book** | Tiny document app. Kill it at each save step in CI. Then one manual two-device iCloud conflict test. |
| **3. Go inside XPC fails on signing, memory or cancelling** | CI job: build the library, wrap it in a sandboxed service, analyse a public-domain novel, record time and peak memory, force a panic, confirm the app survives. Notarisation needs the user's Apple Developer account. |
| **4. Findings are too weak to trust**, especially with other languages or invented names | Hand-mark three public-domain chapters plus an invented mixed-language one. Measure missed and wrong names before designing People and Places around them. |
| **5. Rename or date changes touch the wrong passage** | Dry run only: an invented 20-page text with nicknames, possessives, a shared surname, a name that is also a word, and linked dates. Pass = nothing wrong in *sure* and every miss shown in *ask me*. |

**Order:** 1 and 3 first, in parallel; they decide the architecture. Then 2, before anyone writes a real book in it.

## Still open
- **For the user:** Mac App Store, direct download, or both? The design suits either, but sandbox and signing setup should start right.
- **PDF export:** upstream's can't place pictures inside chapters. For the Pages view, I'd plan native page layout and use Go for EPUB and Word, both of which need extending for pictures and footnotes. **Decided otherwise since:** Word, PDF and EPUB are all made in the app, see [PAGES.md](PAGES.md).
- **Not verified:** real memory use, the Go build on `xcode-27`, the iPad build, and Apple's current helper-signing text (that page didn't load).
